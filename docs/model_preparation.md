# External model preparation

Model conversion is intentionally outside the Flutter/mobile runtime.

## Supplied converter provenance

The implementation was designed against the user-supplied archive `skyseg-ort-converter.zip` without copying conversion logic into the mobile package.

| Artifact | SHA-256 |
|---|---|
| supplied converter ZIP | `739dd2b6bc07b33caf321db66027b4253876b9da906cc95a5421f645b152a402` |
| `convert_skyseg.zsh` | `cdd81f2613a14aa8666a516c362320dd8210e6dd497a35e965f85f722c7d7429` |
| `RUNTIME_CONFIGURATION.md` | `3f111073246863c40049757aca7ebf1019df56a123ec269aac772278ae437cb3` |

The repository keeps an unmodified copy of the converter script and its
runtime notes in `tool/` (same SHA-256 values). `tool/` and `docs/` are
not part of the published package. The converter is macOS/Apple-Silicon tooling. Do not invoke it from Gradle, Xcode build phases, Dart, or the mobile application.

## Pinned conversion/runtime version

This package pins ONNX Runtime `1.30.0` on both mobile platforms. Generate the ORT artifact with the same version:

```bash
cd /path/to/skyseg-ort-converter
ORT_VERSION=1.30.0 ./convert_skyseg.zsh \
  --input /absolute/path/to/verified-model.onnx \
  --output /absolute/path/to/lingbot.ort
```

The exact supported CLI is authoritative in the supplied converter's own `--help`; keep the converter archive immutable and checksum-verified in the external model build pipeline.

Expected converter outputs include:

```text
lingbot.ort
lingbot.ort.sha256
lingbot.ort.metadata.json
build report / optional operator configuration
```

The mobile validators specifically verify the generated metadata's `output_sha256` and `onnxruntime_version` against the application-approved values before creating the ORT session.

## Separate model semantic contract

The converter metadata is build provenance, not a model-semantic contract. A separately reviewed `lingbot.contract.json` is required. It must document the exact preprocessing, tensor, state, output, coordinate, and scale semantics. See `required_model_contract.template.json`.

Do not set `runtime_adapter` to `lingbot_pose_v1` merely to bypass validation. The native adapter remains intentionally disabled until the actual verified contract and golden fixtures are available and implemented.

## Distribution

The initial recommended strategy is a bundled immutable model asset:

```text
verified .ort + converter metadata + semantic contract
                    │
                    ▼
              Flutter assets
                    │
                    ▼
        native SHA/metadata validation
                    │
                    ▼
             ORT session creation
```

A remote model installer should only be added if model size requires it; it should be a separate, explicit feature with trusted immutable URLs, checksum verification, atomic replacement, and rollback to a known-good artifact.
