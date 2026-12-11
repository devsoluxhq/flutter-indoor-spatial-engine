#!/bin/zsh
#
# convert_skyseg.zsh
#
# Production-oriented ONNX -> ONNX Runtime ORT-format conversion for Apple
# Silicon macOS. This script intentionally does NOT export PyTorch models,
# configure mobile execution providers, build mobile applications, or mutate
# model tensor shapes.
#
# The ONNX Runtime version is deliberately not guessed. Select the exact
# application/runtime-aligned version with either:
#
#   ORT_VERSION=1.x.y ./convert_skyseg.zsh
#
# or:
#
#   ./convert_skyseg.zsh --ort-version 1.x.y
#

emulate -R zsh
set -euo pipefail
IFS=$'\n\t'
umask 077

readonly SCRIPT_NAME="${0:t}"
readonly MIN_PYTHON_MAJOR=3
readonly MIN_PYTHON_MINOR=10

STAGE="startup"
CURRENT_OPERATION="initialization"
ERROR_REPORTED=0
TEMP_DIR=""
TEMP_ROOT=""
TEMP_OWNED=0
FINAL_SUCCESS=0

# Temporary output files created beside final artifacts so the final rename is
# atomic on the destination filesystem.
typeset -a ATOMIC_TEMP_FILES
ATOMIC_TEMP_FILES=()

# Sidecars already committed before the final .ort rename. These are rolled
# back on failure so a failed conversion does not leave a misleading artifact
# set. Existing files overwritten under --force are backed up first.
typeset -a ROLLBACK_DESTS
ROLLBACK_DESTS=()
typeset -a ROLLBACK_BACKUPS
ROLLBACK_BACKUPS=()

usage() {
  cat <<EOF
Usage:
  ${SCRIPT_NAME} [input.onnx] [output.ort]
  ${SCRIPT_NAME} --input input.onnx --output output.ort --ort-version <version> [options]

Defaults:
  input:   ./skyseg.onnx
  output:  <input-basename>.ort beside the input

Required version selection:
  --ort-version VERSION       Exact ONNX Runtime version, or set ORT_VERSION.

Optional dependency pinning:
  --onnx-version VERSION      Exact ONNX package version, or set ONNX_VERSION.
  --flatbuffers-version VER   Exact flatbuffers version, or set FLATBUFFERS_VERSION.

Artifact handling:
  --operator-config PATH      Destination for converter-generated reduced-op config.
                              By default it is saved beside the .ort model using
                              <output-stem>.<converter-config-name>.
  --force                     Explicitly replace existing generated artifacts.
  -h, --help                  Show this help.

Generated artifacts:
  <output>.ort                Portable ORT-format model.
  <output>.ort.sha256         SHA-256 for source ONNX and generated ORT.
  <output>.ort.metadata.json  Deterministic conversion metadata.
  <output>.ort.build-report.txt
                              Tool versions, ONNX inspection, mobile checker output,
                              converter capability check, and validation details.
  <output-stem>.required_operators*.config
                              Produced when the selected converter emits one.

Numerical regression extension point:
  This script intentionally does not fabricate inputs. If your repository has a
  contract-valid sky-segmentation fixture, add model-specific numerical parity
  validation immediately after the CPU ORT load-validation section, using the
  same real preprocessing and expected input names/dtypes/shapes as production.
EOF
}

stage() {
  STAGE="$1"
  CURRENT_OPERATION="$2"
  print -r -- "$3"
}

warn() {
  print -u2 -r -- "⚠️  $*"
}

die() {
  print -u2 -r -- "❌ ${STAGE}: $*"
  exit 1
}

unexpected_error() {
  local exit_code="$1"
  local line_number="$2"
  local operation="$3"

  if (( ERROR_REPORTED == 0 )); then
    ERROR_REPORTED=1
    print -u2 -r -- "❌ Unexpected failure"
    print -u2 -r -- "   stage:     ${STAGE}"
    print -u2 -r -- "   operation: ${operation}"
    print -u2 -r -- "   line:      ${line_number}"
    print -u2 -r -- "   exit code: ${exit_code}"
  fi
}

signal_exit() {
  local signal_name="$1"
  local exit_code="$2"
  print -u2 -r -- "❌ Interrupted by ${signal_name} during ${STAGE}."
  exit "$exit_code"
}

# Restore sidecars if conversion failed after one or more were committed but
# before the final ORT artifact was atomically installed.
rollback_committed_sidecars() {
  (( FINAL_SUCCESS == 0 )) || return 0

  local i dest backup restore_tmp
  for (( i=${#ROLLBACK_DESTS[@]}; i>=1; --i )); do
    dest="${ROLLBACK_DESTS[$i]}"
    backup="${ROLLBACK_BACKUPS[$i]}"

    if [[ -n "$backup" && -f "$backup" ]]; then
      restore_tmp="$(mktemp "${dest:h}/.${dest:t}.rollback.XXXXXX" 2>/dev/null)" || continue
      command cp -p "$backup" "$restore_tmp" 2>/dev/null || { command rm -f "$restore_tmp" 2>/dev/null || true; continue; }
      command mv -f "$restore_tmp" "$dest" 2>/dev/null || command rm -f "$restore_tmp" 2>/dev/null || true
    else
      command rm -f "$dest" 2>/dev/null || true
    fi
  done
}

cleanup() {
  local original_status=$?
  local file

  # Cleanup must never trigger the global error handler recursively.
  trap - ZERR 2>/dev/null || true

  rollback_committed_sidecars

  for file in "${ATOMIC_TEMP_FILES[@]}"; do
    [[ -n "$file" && -f "$file" ]] && command rm -f "$file" 2>/dev/null || true
  done

  if (( TEMP_OWNED == 1 )) && [[ -n "$TEMP_DIR" && -d "$TEMP_DIR" ]]; then
    # The recursive delete is allowed only for the exact mktemp namespace this
    # script created beneath the recorded temp root.
    if [[ -n "$TEMP_ROOT" \
          && "$TEMP_DIR" == "$TEMP_ROOT"/convert_skyseg.* \
          && "$TEMP_DIR" != "$TEMP_ROOT" \
          && "$TEMP_DIR" != "/" \
          && "$TEMP_DIR" != "$HOME" ]]; then
      command rm -rf "$TEMP_DIR" 2>/dev/null || true
    else
      print -u2 -r -- "⚠️  Refusing to clean unexpected temporary path: ${TEMP_DIR}"
    fi
  fi

  return "$original_status"
}

trap 'status=$?; unexpected_error "$status" "$LINENO" "$CURRENT_OPERATION"; exit "$status"' ZERR
trap 'cleanup' EXIT
trap 'signal_exit INT 130' INT
trap 'signal_exit TERM 143' TERM
trap 'signal_exit HUP 129' HUP

require_value() {
  local flag="$1"
  local value="${2:-}"
  [[ -n "$value" ]] || die "${flag} requires a value."
}

validate_version_string() {
  local label="$1"
  local version="$2"
  # Deliberately conservative: exact release/pre-release strings such as
  # 1.23.2, 1.24.0rc1, or 1.24.0.dev20260928 are accepted; shell metacharacters
  # and pip requirement operators are rejected.
  if ! print -r -- "$version" | LC_ALL=C command grep -Eq '^[0-9]+([.][0-9]+){1,3}([A-Za-z0-9.+-]*)?$'; then
    die "${label} must be an exact version string, not a version range: ${version}"
  fi
}

reject_ambiguous_path_chars() {
  local label="$1"
  local path="$2"
  if [[ "$path" == *$'\n'* || "$path" == *$'\r'* ]]; then
    die "${label} must not contain newline or carriage-return characters."
  fi
}

resolve_existing_file() {
  local path="$1"
  local dir="${path:h}"
  local base="${path:t}"
  local resolved_dir

  [[ -n "$dir" ]] || dir="."
  resolved_dir="$(cd "$dir" && pwd -P)" || return 1
  print -r -- "${resolved_dir}/${base}"
}

resolve_output_path() {
  local path="$1"
  local dir="${path:h}"
  local base="${path:t}"
  local resolved_dir

  [[ -n "$dir" ]] || dir="."
  [[ -d "$dir" ]] || die "Output directory does not exist: ${dir}"
  [[ -w "$dir" ]] || die "Output directory is not writable: ${dir}"
  resolved_dir="$(cd "$dir" && pwd -P)" || die "Unable to resolve output directory: ${dir}"
  print -r -- "${resolved_dir}/${base}"
}

ensure_replaceable_target() {
  local path="$1"
  local description="$2"
  local force="$3"

  if [[ -e "$path" || -L "$path" ]]; then
    (( force == 1 )) || die "${description} already exists: ${path}. Re-run with --force to replace generated artifacts."
    [[ -f "$path" && ! -L "$path" ]] || die "Refusing to replace non-regular ${description}: ${path}"
  fi
}

python_is_usable() {
  local candidate="$1"
  [[ -x "$candidate" ]] || return 1
  "$candidate" - <<'PY' >/dev/null 2>&1
import platform
import sys

ok_version = sys.version_info >= (3, 10)
ok_arch = platform.machine().lower() == "arm64"
raise SystemExit(0 if (ok_version and ok_arch) else 1)
PY
}

select_native_python() {
  local existing=""
  local brew_cmd=""
  local brew_python=""

  if command -v python3 >/dev/null 2>&1; then
    existing="$(command -v python3)"
    if python_is_usable "$existing"; then
      print -r -- "$existing"
      return 0
    fi
  fi

  if ! command -v brew >/dev/null 2>&1; then
    print -u2 -r -- "A native ARM64 Python >= ${MIN_PYTHON_MAJOR}.${MIN_PYTHON_MINOR} is required."
    print -u2 -r -- "No suitable Python was found and Homebrew is not installed."
    print -u2 -r -- "Install native Apple Silicon Homebrew manually from https://brew.sh/, then re-run this script."
    return 1
  fi

  brew_cmd="$(command -v brew)"
  CURRENT_OPERATION="installing/updating Homebrew Python"

  if "$brew_cmd" list --versions python >/dev/null 2>&1; then
    # Keep the scope limited to the Homebrew Python formula. If it is already
    # current, brew upgrade exits successfully without unrelated upgrades.
    "$brew_cmd" upgrade python >/dev/null 2>&1 || "$brew_cmd" install python >/dev/null 2>&1
  else
    "$brew_cmd" install python >/dev/null 2>&1
  fi

  brew_python="$("$brew_cmd" --prefix python)/bin/python3"
  if ! python_is_usable "$brew_python"; then
    print -u2 -r -- "Homebrew Python is still not a native ARM64 Python >= ${MIN_PYTHON_MAJOR}.${MIN_PYTHON_MINOR}: ${brew_python}"
    print -u2 -r -- "Verify that Homebrew itself is the native Apple Silicon installation and is not running through Rosetta."
    return 1
  fi

  print -r -- "$brew_python"
}

sha256_file() {
  local path="$1"
  command shasum -a 256 "$path" | command awk '{print $1}'
}

create_atomic_temp() {
  local destination="$1"
  local template="${destination:h}/.${destination:t}.tmp.XXXXXX"
  ATOMIC_PATH="$(mktemp "$template")" || die "Unable to create atomic temporary file beside: ${destination}"
  ATOMIC_TEMP_FILES+=("$ATOMIC_PATH")
}

prepare_atomic_copy() {
  local source="$1"
  local destination="$2"
  create_atomic_temp "$destination"
  command cp "$source" "$ATOMIC_PATH"
  command chmod 0644 "$ATOMIC_PATH"
  PREPARED_PATH="$ATOMIC_PATH"
}

commit_sidecar() {
  local prepared="$1"
  local destination="$2"
  local force="$3"
  local backup=""

  # Repeat the existence check immediately before commit to narrow races.
  if [[ -e "$destination" || -L "$destination" ]]; then
    (( force == 1 )) || die "Destination appeared during conversion and will not be overwritten: ${destination}"
    [[ -f "$destination" && ! -L "$destination" ]] || die "Refusing to replace non-regular generated artifact: ${destination}"
    backup="${TEMP_DIR}/rollback-${#ROLLBACK_DESTS[@]}-${destination:t}"
    command cp -p "$destination" "$backup"
  fi

  command mv -f "$prepared" "$destination"
  ROLLBACK_DESTS+=("$destination")
  ROLLBACK_BACKUPS+=("$backup")
}

commit_final_ort() {
  local prepared="$1"
  local destination="$2"
  local force="$3"

  # The ORT model is committed last. Until this rename succeeds, an existing
  # final model remains untouched and newly-created sidecars remain rollbackable.
  if [[ -e "$destination" || -L "$destination" ]]; then
    (( force == 1 )) || die "Output appeared during conversion and will not be overwritten: ${destination}"
    [[ -f "$destination" && ! -L "$destination" ]] || die "Refusing to replace non-regular output: ${destination}"
  fi

  command mv -f "$prepared" "$destination"
}

# --------------------------- Host validation -----------------------------

# Validate the host before any model inspection, dependency setup, or package
# installation. A Rosetta/x86_64 shell on Apple Silicon is rejected here.
stage "host validation" "validating macOS/ARM64 host" "🔎 Checking host"
[[ "$(uname -s)" == "Darwin" ]] || die "This converter supports macOS only; detected: $(uname -s)."
[[ "$(uname -m)" == "arm64" ]] || die "This converter must run natively on Apple Silicon arm64. Intel macOS and Rosetta/x86_64 shells are not supported; detected: $(uname -m)."

# ------------------------------ CLI parsing ------------------------------

INPUT_ARG=""
OUTPUT_ARG=""
ORT_VERSION="${ORT_VERSION:-}"
ONNX_VERSION="${ONNX_VERSION:-}"
FLATBUFFERS_VERSION="${FLATBUFFERS_VERSION:-}"
OPERATOR_CONFIG_ARG=""
FORCE=0
SHOW_HELP=0
typeset -a POSITIONAL
POSITIONAL=()

while (( $# > 0 )); do
  case "$1" in
    -h|--help)
      SHOW_HELP=1
      shift
      ;;
    --input)
      require_value "$1" "${2:-}"
      INPUT_ARG="$2"
      shift 2
      ;;
    --output)
      require_value "$1" "${2:-}"
      OUTPUT_ARG="$2"
      shift 2
      ;;
    --ort-version)
      require_value "$1" "${2:-}"
      ORT_VERSION="$2"
      shift 2
      ;;
    --onnx-version)
      require_value "$1" "${2:-}"
      ONNX_VERSION="$2"
      shift 2
      ;;
    --flatbuffers-version)
      require_value "$1" "${2:-}"
      FLATBUFFERS_VERSION="$2"
      shift 2
      ;;
    --operator-config)
      require_value "$1" "${2:-}"
      OPERATOR_CONFIG_ARG="$2"
      shift 2
      ;;
    --force)
      FORCE=1
      shift
      ;;
    --)
      shift
      while (( $# > 0 )); do
        POSITIONAL+=("$1")
        shift
      done
      ;;
    -*)
      die "Unknown argument: $1"
      ;;
    *)
      POSITIONAL+=("$1")
      shift
      ;;
  esac
done

if (( SHOW_HELP == 1 )); then
  usage
  exit 0
fi

(( ${#POSITIONAL[@]} <= 2 )) || die "Too many positional arguments."

if [[ -n "$INPUT_ARG" && ${#POSITIONAL[@]} -ge 1 ]]; then
  die "Specify the input either positionally or with --input, not both."
fi
if [[ -n "$OUTPUT_ARG" && ${#POSITIONAL[@]} -ge 2 ]]; then
  die "Specify the output either positionally or with --output, not both."
fi

if [[ -z "$INPUT_ARG" ]]; then
  INPUT_ARG="${POSITIONAL[1]:-./skyseg.onnx}"
fi
if [[ -z "$OUTPUT_ARG" && ${#POSITIONAL[@]} -ge 2 ]]; then
  OUTPUT_ARG="${POSITIONAL[2]}"
fi

reject_ambiguous_path_chars "Input path" "$INPUT_ARG"
[[ -z "$OUTPUT_ARG" ]] || reject_ambiguous_path_chars "Output path" "$OUTPUT_ARG"
[[ -z "$OPERATOR_CONFIG_ARG" ]] || reject_ambiguous_path_chars "Operator config path" "$OPERATOR_CONFIG_ARG"

# --------------------------- Input/output checks -------------------------

stage "input validation" "validating input and output paths" "🔎 Checking input"

[[ -e "$INPUT_ARG" ]] || die "Input model does not exist: ${INPUT_ARG}"
[[ -f "$INPUT_ARG" ]] || die "Input must be a regular file: ${INPUT_ARG}"
[[ -r "$INPUT_ARG" ]] || die "Input is not readable: ${INPUT_ARG}"
[[ -s "$INPUT_ARG" ]] || die "Input is empty: ${INPUT_ARG}"
[[ "$INPUT_ARG" == *.onnx ]] || die "Input must have the .onnx extension: ${INPUT_ARG}"

INPUT_MODEL="$(resolve_existing_file "$INPUT_ARG")" || die "Unable to resolve input path: ${INPUT_ARG}"

if [[ -z "$OUTPUT_ARG" ]]; then
  OUTPUT_ARG="${INPUT_MODEL%.onnx}.ort"
fi
[[ "$OUTPUT_ARG" == *.ort ]] || die "Output must have the .ort extension: ${OUTPUT_ARG}"
OUTPUT_MODEL="$(resolve_output_path "$OUTPUT_ARG")"

[[ "$OUTPUT_MODEL" != "$INPUT_MODEL" ]] || die "Output must not overwrite the input model."

[[ -n "$ORT_VERSION" ]] || die "No ONNX Runtime version selected. Use --ort-version VERSION or set ORT_VERSION."
validate_version_string "ORT_VERSION" "$ORT_VERSION"
[[ -z "$ONNX_VERSION" ]] || validate_version_string "ONNX_VERSION" "$ONNX_VERSION"
[[ -z "$FLATBUFFERS_VERSION" ]] || validate_version_string "FLATBUFFERS_VERSION" "$FLATBUFFERS_VERSION"

CHECKSUM_FILE="${OUTPUT_MODEL}.sha256"
METADATA_FILE="${OUTPUT_MODEL}.metadata.json"
BUILD_REPORT_FILE="${OUTPUT_MODEL}.build-report.txt"

ensure_replaceable_target "$OUTPUT_MODEL" "output model" "$FORCE"
ensure_replaceable_target "$CHECKSUM_FILE" "checksum file" "$FORCE"
ensure_replaceable_target "$METADATA_FILE" "metadata file" "$FORCE"
ensure_replaceable_target "$BUILD_REPORT_FILE" "build report" "$FORCE"

# --------------------------- Python selection ----------------------------

stage "python selection" "selecting native ARM64 Python" "🐍 Checking Python"
PYTHON_BIN="$(select_native_python)" || die "Unable to obtain a suitable native ARM64 Python."

# Verify again explicitly so the selected interpreter's architecture is part
# of the hard invariant, not merely a selection heuristic.
CURRENT_OPERATION="verifying selected Python architecture/version"
"$PYTHON_BIN" - <<'PY' || exit_code=$?
import platform
import sys

if sys.version_info < (3, 10):
    raise SystemExit(f"Python >= 3.10 required; got {sys.version.split()[0]}")
if platform.machine().lower() != "arm64":
    raise SystemExit(f"Native arm64 Python required; got {platform.machine()}")
print(f"Python {sys.version.split()[0]} ({platform.machine()})")
PY
if [[ -n "${exit_code:-}" ]]; then
  die "Selected Python failed native ARM64 validation: ${PYTHON_BIN}"
fi
unset exit_code 2>/dev/null || true

# ------------------------ Private temporary workspace --------------------

stage "temporary setup" "creating private temporary workspace" "📦 Creating isolated environment"
TEMP_ROOT="${TMPDIR:-/tmp}"
[[ "$TEMP_ROOT" == "/" ]] || TEMP_ROOT="${TEMP_ROOT%/}"
reject_ambiguous_path_chars "Temporary root" "$TEMP_ROOT"
[[ -d "$TEMP_ROOT" && -w "$TEMP_ROOT" ]] || die "Temporary root is unavailable: ${TEMP_ROOT}"
TEMP_DIR="$(mktemp -d "${TEMP_ROOT}/convert_skyseg.XXXXXX")" || die "Unable to create private temporary directory."
TEMP_OWNED=1

VENV_DIR="${TEMP_DIR}/.venv"
CONVERSION_DIR="${TEMP_DIR}/conversion"
STAGED_MODEL="${CONVERSION_DIR}/skyseg.onnx"
BUILD_REPORT_TMP="${TEMP_DIR}/build-report.txt"
ONNX_REPORT_JSON="${TEMP_DIR}/onnx-report.json"
CONVERTER_HELP_FILE="${TEMP_DIR}/converter-help.txt"
mkdir -p "$CONVERSION_DIR"
: > "$BUILD_REPORT_TMP"

{
  print -r -- "SkySeg ONNX -> ORT build report"
  print -r -- "source_model: ${INPUT_MODEL:t}"
  print -r -- "output_model: ${OUTPUT_MODEL:t}"
  print -r -- "requested_onnxruntime_version: ${ORT_VERSION}"
  print -r -- "optimization_style: Runtime"
  print -r -- "target_platform: arm"
  print -r -- ""
} >> "$BUILD_REPORT_TMP"

CURRENT_OPERATION="creating Python virtual environment"
"$PYTHON_BIN" -m venv "$VENV_DIR"
VENV_PYTHON="${VENV_DIR}/bin/python"
VENV_PIP="${VENV_DIR}/bin/pip"

# ---------------------------- Tool installation --------------------------

stage "dependency installation" "installing pinned conversion tooling" "🔧 Installing pinned tools"

typeset -a PIP_PACKAGES
PIP_PACKAGES=("onnxruntime==${ORT_VERSION}")
if [[ -n "$ONNX_VERSION" ]]; then
  PIP_PACKAGES+=("onnx==${ONNX_VERSION}")
else
  PIP_PACKAGES+=("onnx")
fi
if [[ -n "$FLATBUFFERS_VERSION" ]]; then
  PIP_PACKAGES+=("flatbuffers==${FLATBUFFERS_VERSION}")
else
  PIP_PACKAGES+=("flatbuffers")
fi

CURRENT_OPERATION="installing Python packages in private virtual environment"
if ! "$VENV_PYTHON" -m pip install --disable-pip-version-check --no-input --only-binary=:all: "${PIP_PACKAGES[@]}" >> "$BUILD_REPORT_TMP" 2>&1; then
  print -u2 -r -- "Dependency installation failed. Last pip output:"
  command tail -n 40 "$BUILD_REPORT_TMP" >&2 || true
  die "Unable to install conversion dependencies for ORT ${ORT_VERSION}."
fi

CURRENT_OPERATION="verifying installed dependency versions"
"$VENV_PYTHON" - "$ORT_VERSION" >> "$BUILD_REPORT_TMP" <<'PY'
import platform
import sys
import onnx
import onnxruntime as ort
import flatbuffers

requested = sys.argv[1]
print("\n=== Tool versions ===")
print(f"python={sys.version.split()[0]}")
print(f"python_arch={platform.machine()}")
print(f"onnx={onnx.__version__}")
print(f"onnxruntime={ort.__version__}")
print(f"flatbuffers={flatbuffers.__version__}")
if ort.__version__ != requested:
    raise SystemExit(
        f"Installed onnxruntime version {ort.__version__!r} does not exactly match requested {requested!r}"
    )
PY

# Print the same minimum version record required by the specification.
"$VENV_PYTHON" --version
"$VENV_PYTHON" -c 'import onnx; print(onnx.__version__)'
"$VENV_PYTHON" -c 'import onnxruntime; print(onnxruntime.__version__)'
"$VENV_PYTHON" -c 'import flatbuffers; print(flatbuffers.__version__)'

# -------------------------- ONNX structural validation -------------------

stage "ONNX validation" "validating and inspecting ONNX structure" "🧪 Validating ONNX"
CURRENT_OPERATION="loading and checking the ONNX model"

# Inspect with external tensor loading disabled first. This prevents an
# untrusted ONNX file from directing the script to read arbitrary external-data
# paths. This converter deliberately supports self-contained ONNX files only.
"$VENV_PYTHON" - "$INPUT_MODEL" "$ONNX_REPORT_JSON" 2>&1 <<'PY' | tee -a "$BUILD_REPORT_TMP"
import json
import sys
from pathlib import Path

import onnx
from onnx import TensorProto

model_path = Path(sys.argv[1])
report_path = Path(sys.argv[2])

model = onnx.load(str(model_path), load_external_data=False)

external_locations = []

def iter_tensor_protos(message):
    # Generic protobuf traversal catches initializers, sparse indices/values,
    # tensor attributes, and tensors nested in subgraphs without following any
    # external-data location.
    if isinstance(message, onnx.TensorProto):
        yield message
    for field, value in message.ListFields():
        if field.message_type is None:
            continue
        if field.label == field.LABEL_REPEATED:
            for item in value:
                if hasattr(item, "ListFields"):
                    yield from iter_tensor_protos(item)
        elif hasattr(value, "ListFields"):
            yield from iter_tensor_protos(value)

for tensor in iter_tensor_protos(model):
    if tensor.data_location == TensorProto.EXTERNAL:
        entries = {entry.key: entry.value for entry in tensor.external_data}
        external_locations.append(entries.get("location", "<unspecified>"))

if external_locations:
    unique = sorted(set(external_locations))
    raise SystemExit(
        "External tensor data is not supported by this single-file conversion script. "
        "Refusing to follow model-controlled external paths: " + ", ".join(unique)
    )

# Now perform the requested structural validation on the in-memory model.
onnx.checker.check_model(model)

initializer_names = {initializer.name for initializer in model.graph.initializer}

def dtype_name(value_info):
    if not value_info.type.HasField("tensor_type"):
        return "NON_TENSOR"
    tensor_type = value_info.type.tensor_type
    if tensor_type.elem_type == TensorProto.UNDEFINED:
        return "UNDEFINED"
    try:
        return TensorProto.DataType.Name(tensor_type.elem_type)
    except ValueError:
        return str(tensor_type.elem_type)


def dims(value_info):
    if not value_info.type.HasField("tensor_type"):
        return [], []
    tensor_type = value_info.type.tensor_type
    if not tensor_type.HasField("shape"):
        return [], []
    result = []
    dynamic = []
    for index, dim in enumerate(tensor_type.shape.dim):
        if dim.HasField("dim_value"):
            value = dim.dim_value
            result.append(value)
        elif dim.HasField("dim_param") and dim.dim_param:
            value = dim.dim_param
            result.append(value)
            dynamic.append({"axis": index, "symbol": dim.dim_param})
        else:
            result.append(None)
            dynamic.append({"axis": index, "symbol": None})
    return result, dynamic


def describe(value_info):
    shape, dynamic = dims(value_info)
    return {
        "name": value_info.name,
        "dtype": dtype_name(value_info),
        "shape": shape,
        "dynamic_dimensions": dynamic,
    }

inputs = [describe(v) for v in model.graph.input if v.name not in initializer_names]
outputs = [describe(v) for v in model.graph.output]
opsets = [
    {"domain": entry.domain or "ai.onnx", "version": entry.version}
    for entry in model.opset_import
]

dynamic_locations = []
for group_name, values in (("input", inputs), ("output", outputs)):
    for value in values:
        for dim in value["dynamic_dimensions"]:
            dynamic_locations.append(
                {
                    "kind": group_name,
                    "tensor": value["name"],
                    "axis": dim["axis"],
                    "symbol": dim["symbol"],
                }
            )

report = {
    "ir_version": model.ir_version,
    "opset_imports": opsets,
    "inputs": inputs,
    "outputs": outputs,
    "dynamic_dimensions": dynamic_locations,
}
report_path.write_text(json.dumps(report, indent=2, sort_keys=True) + "\n", encoding="utf-8")

print("=== ONNX structural validation ===")
print(f"IR version: {model.ir_version}")
print("Opsets:")
for entry in opsets:
    print(f"  - {entry['domain']}: {entry['version']}")
print("Inputs:")
for item in inputs:
    print(f"  - {item['name']}: dtype={item['dtype']} shape={item['shape']}")
print("Outputs:")
for item in outputs:
    print(f"  - {item['name']}: dtype={item['dtype']} shape={item['shape']}")
if dynamic_locations:
    print("Dynamic dimensions:")
    for item in dynamic_locations:
        symbol = item["symbol"] if item["symbol"] is not None else "<unspecified>"
        print(f"  - {item['kind']} {item['tensor']} axis {item['axis']}: {symbol}")
else:
    print("Dynamic dimensions: none")
PY

CURRENT_OPERATION="checking whether ONNX dimensions are dynamic"
if "$VENV_PYTHON" - "$ONNX_REPORT_JSON" <<'PY' >/dev/null 2>&1
import json
import sys
with open(sys.argv[1], "r", encoding="utf-8") as fh:
    report = json.load(fh)
raise SystemExit(0 if report.get("dynamic_dimensions") else 1)
PY
then
  warn "Dynamic dimensions detected. They are reported in the build report and will NOT be frozen or modified automatically."
fi

# ------------------------- Mobile suitability checker --------------------

stage "mobile suitability" "running official ORT mobile usability checker" "📱 Checking mobile suitability"
CURRENT_OPERATION="running onnxruntime mobile usability checker"
{
  print -r -- ""
  print -r -- "=== ONNX Runtime mobile usability checker ==="
} >> "$BUILD_REPORT_TMP"

# The checker reports suitability for ORT Mobile/CoreML/NNAPI, but its result is
# analysis only. It cannot prove provider partitioning or physical-device use.
"$VENV_PYTHON" -m onnxruntime.tools.check_onnx_model_mobile_usability "$INPUT_MODEL" 2>&1 | tee -a "$BUILD_REPORT_TMP"

# -------------------------- Converter capability check -------------------

stage "converter validation" "checking converter CLI capabilities" "🔎 Checking converter options"
CURRENT_OPERATION="reading converter --help"
"$VENV_PYTHON" -m onnxruntime.tools.convert_onnx_models_to_ort --help > "$CONVERTER_HELP_FILE" 2>&1
{
  print -r -- ""
  print -r -- "=== Converter --help ==="
  cat "$CONVERTER_HELP_FILE"
} >> "$BUILD_REPORT_TMP"

for required_option in --optimization_style --target_platform --enable_type_reduction; do
  command grep -Fq -- "$required_option" "$CONVERTER_HELP_FILE" || die "Pinned ORT ${ORT_VERSION} converter does not advertise required option ${required_option}. No compatibility behavior was guessed."
done
command grep -Fq -- "Runtime" "$CONVERTER_HELP_FILE" || die "Pinned ORT ${ORT_VERSION} converter does not advertise Runtime optimization style."
command grep -Fq -- "arm" "$CONVERTER_HELP_FILE" || die "Pinned ORT ${ORT_VERSION} converter does not advertise ARM target-platform support."

CURRENT_OPERATION="verifying flatbuffers import for type reduction"
"$VENV_PYTHON" -c 'import flatbuffers' || die "flatbuffers is required for --enable_type_reduction but could not be imported."

# ------------------------------ Staged conversion ------------------------

stage "conversion" "staging source ONNX in private workspace" "⚙️ Converting ONNX → ORT"
CURRENT_OPERATION="copying source model into private conversion workspace"
command cp "$INPUT_MODEL" "$STAGED_MODEL"

CURRENT_OPERATION="running official ONNX Runtime converter"
{
  print -r -- ""
  print -r -- "=== Conversion ==="
  print -r -- "command: python -m onnxruntime.tools.convert_onnx_models_to_ort --optimization_style Runtime --target_platform arm --enable_type_reduction <staged-model>"
} >> "$BUILD_REPORT_TMP"

(
  cd "$CONVERSION_DIR"
  "$VENV_PYTHON" -m onnxruntime.tools.convert_onnx_models_to_ort \
    --optimization_style Runtime \
    --target_platform arm \
    --enable_type_reduction \
    "$STAGED_MODEL"
) 2>&1 | tee -a "$BUILD_REPORT_TMP"

# Discover actual converter outputs instead of relying on a hard-coded name.
typeset -a GENERATED_ORTS
GENERATED_ORTS=()
while IFS= read -r discovered_path; do
  [[ -n "$discovered_path" ]] && GENERATED_ORTS+=("$discovered_path")
done < <(command find "$CONVERSION_DIR" -type f -name '*.ort' -print)
(( ${#GENERATED_ORTS[@]} == 1 )) || die "Expected exactly one generated .ort artifact; found ${#GENERATED_ORTS[@]}."
GENERATED_ORT="${GENERATED_ORTS[1]}"

# Preserve at most one of the known reduced-build configuration outputs.
typeset -a GENERATED_CONFIGS
GENERATED_CONFIGS=()
while IFS= read -r discovered_path; do
  [[ -n "$discovered_path" ]] && GENERATED_CONFIGS+=("$discovered_path")
done < <(command find "$CONVERSION_DIR" -type f \( -name 'required_operators.config' -o -name 'required_operators_and_types.config' \) -print)
(( ${#GENERATED_CONFIGS[@]} <= 1 )) || die "Converter produced multiple reduced-operator config files; output selection is ambiguous."
GENERATED_CONFIG="${GENERATED_CONFIGS[1]:-}"

if [[ -n "$GENERATED_CONFIG" ]]; then
  if [[ -n "$OPERATOR_CONFIG_ARG" ]]; then
    OPERATOR_CONFIG_FILE="$(resolve_output_path "$OPERATOR_CONFIG_ARG")"
  else
    OPERATOR_CONFIG_FILE="${OUTPUT_MODEL%.ort}.${GENERATED_CONFIG:t}"
  fi
  [[ "$OPERATOR_CONFIG_FILE" != "$INPUT_MODEL" ]] || die "Operator config path must not overwrite the input ONNX model."
  [[ "$OPERATOR_CONFIG_FILE" != "$OUTPUT_MODEL" ]] || die "Operator config path must differ from the ORT output."
  [[ "$OPERATOR_CONFIG_FILE" != "$CHECKSUM_FILE" ]] || die "Operator config path conflicts with the checksum artifact."
  [[ "$OPERATOR_CONFIG_FILE" != "$METADATA_FILE" ]] || die "Operator config path conflicts with the metadata artifact."
  [[ "$OPERATOR_CONFIG_FILE" != "$BUILD_REPORT_FILE" ]] || die "Operator config path conflicts with the build-report artifact."
  ensure_replaceable_target "$OPERATOR_CONFIG_FILE" "operator config" "$FORCE"
else
  OPERATOR_CONFIG_FILE=""
  warn "The pinned converter did not emit required_operators.config or required_operators_and_types.config."
fi

# ------------------------------ ORT validation ---------------------------

stage "ORT validation" "validating generated ORT artifact" "✅ Validating ORT"
CURRENT_OPERATION="checking generated ORT file properties"
[[ -f "$GENERATED_ORT" ]] || die "Generated ORT artifact is not a regular file: ${GENERATED_ORT}"
[[ -r "$GENERATED_ORT" ]] || die "Generated ORT artifact is not readable: ${GENERATED_ORT}"
[[ -s "$GENERATED_ORT" ]] || die "Generated ORT artifact is empty: ${GENERATED_ORT}"

SOURCE_SHA256="$(sha256_file "$INPUT_MODEL")"
OUTPUT_SHA256="$(sha256_file "$GENERATED_ORT")"
[[ "$SOURCE_SHA256" != "$OUTPUT_SHA256" ]] || die "Generated ORT artifact is byte-identical to the source ONNX model; refusing to publish it."

CURRENT_OPERATION="creating CPU validation session from generated ORT"
"$VENV_PYTHON" - "$GENERATED_ORT" 2>&1 <<'PY' | tee -a "$BUILD_REPORT_TMP"
import sys
import onnxruntime as ort

path = sys.argv[1]
session = ort.InferenceSession(path, providers=["CPUExecutionProvider"])
print("\n=== ORT load validation ===")
print("CPU validation session: OK")
print("session providers:", session.get_providers())
print("NOTE: This verifies artifact readability only; it does not prove CoreML/NNAPI execution, mobile performance, or numerical parity.")
PY

# ---------------------- Checksums, metadata, report ----------------------

stage "integrity" "preparing checksum sidecar" "🔐 Generating checksums"
create_atomic_temp "$CHECKSUM_FILE"
CHECKSUM_PREPARED="$ATOMIC_PATH"
printf '%s  %s\n%s  %s\n' \
  "$SOURCE_SHA256" "${INPUT_MODEL:t}" \
  "$OUTPUT_SHA256" "${OUTPUT_MODEL:t}" > "$CHECKSUM_PREPARED"
chmod 0644 "$CHECKSUM_PREPARED"

stage "metadata" "preparing deterministic conversion metadata" "📄 Writing metadata"
create_atomic_temp "$METADATA_FILE"
METADATA_PREPARED="$ATOMIC_PATH"
OPERATOR_CONFIG_METADATA_NAME=""
[[ -z "$OPERATOR_CONFIG_FILE" ]] || OPERATOR_CONFIG_METADATA_NAME="${OPERATOR_CONFIG_FILE:t}"
CURRENT_OPERATION="writing deterministic metadata JSON"
"$VENV_PYTHON" - \
  "$ONNX_REPORT_JSON" \
  "$METADATA_PREPARED" \
  "${INPUT_MODEL:t}" \
  "$SOURCE_SHA256" \
  "${OUTPUT_MODEL:t}" \
  "$OUTPUT_SHA256" \
  "$ORT_VERSION" \
  "$OPERATOR_CONFIG_METADATA_NAME" <<'PY'
import json
import sys
import onnx
import onnxruntime as ort
import flatbuffers

(
    report_path,
    destination,
    source_name,
    source_sha,
    output_name,
    output_sha,
    requested_ort_version,
    operator_config_name,
) = sys.argv[1:]

with open(report_path, "r", encoding="utf-8") as fh:
    onnx_report = json.load(fh)

metadata = {
    "source_model": source_name,
    "source_sha256": source_sha,
    "output_model": output_name,
    "output_sha256": output_sha,
    "onnxruntime_version": ort.__version__,
    "requested_onnxruntime_version": requested_ort_version,
    "onnx_version": onnx.__version__,
    "flatbuffers_version": flatbuffers.__version__,
    "optimization_style": "Runtime",
    "target_platform": "arm",
    "type_reduction": True,
    "ir_version": onnx_report.get("ir_version"),
    "opset_imports": onnx_report.get("opset_imports", []),
    "dynamic_dimensions_present": bool(onnx_report.get("dynamic_dimensions")),
}
if operator_config_name:
    metadata["operator_config"] = operator_config_name

with open(destination, "w", encoding="utf-8", newline="\n") as fh:
    json.dump(metadata, fh, indent=2, sort_keys=True)
    fh.write("\n")
PY
chmod 0644 "$METADATA_PREPARED"

# Add a concise, explicit production-validation boundary to the report.
cat >> "$BUILD_REPORT_TMP" <<'REPORT'

=== Validation boundary ===
The CPU session load above validates ORT artifact readability with the pinned desktop runtime only.
It does NOT prove CoreML execution, NNAPI execution, full provider graph offload, mobile performance,
or mobile numerical parity. Production validation still requires physical devices:
- iOS 26+ device: CoreML registration/use, partitioning, CPU fallback, latency, memory, correctness.
- Android API 26 device: CPU-only policy, latency, memory, correctness.
- Android API 27+ device: NNAPI registration/use, partitioning, CPU fallback, latency, memory, correctness.
Newer Android devices should also be tested because NNAPI driver/operator behavior varies by device and OS.
REPORT

prepare_atomic_copy "$BUILD_REPORT_TMP" "$BUILD_REPORT_FILE"
BUILD_REPORT_PREPARED="$PREPARED_PATH"

if [[ -n "$GENERATED_CONFIG" ]]; then
  prepare_atomic_copy "$GENERATED_CONFIG" "$OPERATOR_CONFIG_FILE"
  OPERATOR_CONFIG_PREPARED="$PREPARED_PATH"
else
  OPERATOR_CONFIG_PREPARED=""
fi

# Copy the validated model to a destination-filesystem temp file and verify that
# the copy still has the same digest before the atomic rename.
prepare_atomic_copy "$GENERATED_ORT" "$OUTPUT_MODEL"
ORT_PREPARED="$PREPARED_PATH"
CURRENT_OPERATION="verifying staged final ORT checksum"
[[ "$(sha256_file "$ORT_PREPARED")" == "$OUTPUT_SHA256" ]] || die "Atomic-staging copy of the ORT artifact failed checksum verification."

# ------------------------------- Atomic commit ---------------------------

STAGE="atomic commit"
CURRENT_OPERATION="committing generated sidecars"

# Preflight all known destinations immediately before commit.
ensure_replaceable_target "$CHECKSUM_FILE" "checksum file" "$FORCE"
ensure_replaceable_target "$METADATA_FILE" "metadata file" "$FORCE"
ensure_replaceable_target "$BUILD_REPORT_FILE" "build report" "$FORCE"
[[ -z "$OPERATOR_CONFIG_FILE" ]] || ensure_replaceable_target "$OPERATOR_CONFIG_FILE" "operator config" "$FORCE"
ensure_replaceable_target "$OUTPUT_MODEL" "output model" "$FORCE"

# Sidecars first; they can be rolled back if the final model rename fails.
commit_sidecar "$CHECKSUM_PREPARED" "$CHECKSUM_FILE" "$FORCE"
commit_sidecar "$METADATA_PREPARED" "$METADATA_FILE" "$FORCE"
commit_sidecar "$BUILD_REPORT_PREPARED" "$BUILD_REPORT_FILE" "$FORCE"
if [[ -n "$OPERATOR_CONFIG_PREPARED" ]]; then
  commit_sidecar "$OPERATOR_CONFIG_PREPARED" "$OPERATOR_CONFIG_FILE" "$FORCE"
fi

CURRENT_OPERATION="atomically committing final ORT model"
commit_final_ort "$ORT_PREPARED" "$OUTPUT_MODEL" "$FORCE"
FINAL_SUCCESS=1

# ------------------------------- Final summary ---------------------------

stage "complete" "printing final summary" "🎉 Done"
print -r -- "   ORT model:      ${OUTPUT_MODEL}"
print -r -- "   SHA-256 file:   ${CHECKSUM_FILE}"
print -r -- "   Metadata:       ${METADATA_FILE}"
print -r -- "   Build report:   ${BUILD_REPORT_FILE}"
if [[ -n "$OPERATOR_CONFIG_FILE" ]]; then
  print -r -- "   Operator config:${OPERATOR_CONFIG_FILE}"
  print -r -- "   Note: prebuilt ONNX Runtime mobile packages generally do not need this config at runtime; reduced/custom builds can use it to minimize kernels."
fi
print -r -- "   Source SHA-256: ${SOURCE_SHA256}"
print -r -- "   ORT SHA-256:    ${OUTPUT_SHA256}"
print -r -- "   ORT version:    ${ORT_VERSION}"
print -r -- ""
print -r -- "Production validation is still required on physical iOS 26+, Android API 26, and Android API 27+ devices."
print -r -- "Conversion does not enable CoreML or NNAPI and does not prove full hardware offload."
