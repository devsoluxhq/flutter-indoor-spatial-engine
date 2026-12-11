package com.devsolux.isengine;

import android.content.Context;
import io.flutter.embedding.engine.plugins.FlutterPlugin;
import java.io.ByteArrayOutputStream;
import java.io.File;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.nio.charset.StandardCharsets;
import java.nio.file.AtomicMoveNotSupportedException;
import java.nio.file.Files;
import java.nio.file.StandardCopyOption;
import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;
import java.util.Locale;
import org.json.JSONException;
import org.json.JSONObject;

/**
 * Validates converter metadata, the semantic model contract, and the model bytes, then installs
 * the verified model into private storage. Cheap checks run before the model is copied.
 */
final class ModelArtifactValidator {
  static final String RUNTIME_ADAPTER = "lingbot_pose_v1";

  static final class ValidatedArtifact {
    final File modelFile;
    final JSONObject contract;
    final String sha256;

    ValidatedArtifact(File modelFile, JSONObject contract, String sha256) {
      this.modelFile = modelFile;
      this.contract = contract;
      this.sha256 = sha256;
    }
  }

  static final class ValidationException extends Exception {
    final String code;

    ValidationException(String code, String message) {
      super(message);
      this.code = code;
    }

    ValidationException(String code, String message, Throwable cause) {
      super(message, cause);
      this.code = code;
    }
  }

  private ModelArtifactValidator() {}

  static ValidatedArtifact validate(
      Context context, FlutterPlugin.FlutterAssets flutterAssets, RuntimeConfig config)
      throws ValidationException {
    if (!config.expectedSha256.matches("[0-9a-f]{64}")) {
      throw new ValidationException(
          "modelIntegrityFailed",
          "Expected model SHA-256 must be exactly 64 hexadecimal characters.");
    }
    try {
      final JSONObject converterMetadata =
          readJsonAsset(
              context, flutterAssets, config.converterMetadataAssetPath, "modelMetadataMissing");
      final JSONObject contract =
          readJsonAsset(
              context, flutterAssets, config.contractAssetPath, "modelContractMismatch");

      requireEquals(
          "modelIntegrityFailed",
          "converter metadata SHA-256",
          config.expectedSha256,
          requiredString(converterMetadata, "output_sha256").toLowerCase(Locale.ROOT));
      requireEquals(
          "modelRuntimeVersionMismatch",
          "ONNX Runtime version",
          config.expectedOnnxRuntimeVersion,
          requiredString(converterMetadata, "onnxruntime_version"));
      requireEquals(
          "modelRuntimeVersionMismatch",
          "requested ONNX Runtime version",
          config.expectedOnnxRuntimeVersion,
          requiredString(converterMetadata, "requested_onnxruntime_version"));

      requireEquals(
          "modelVersionMismatch",
          "model id",
          config.expectedModelId,
          requiredString(contract, "model_id"));
      requireEquals(
          "modelVersionMismatch",
          "model version",
          config.expectedModelVersion,
          requiredString(contract, "model_version"));
      requireIntEquals(
          "input contract version",
          config.inputContractVersion,
          requiredPositiveInt(contract, "input_contract_version"));
      requireIntEquals(
          "output contract version",
          config.outputContractVersion,
          requiredPositiveInt(contract, "output_contract_version"));
      requireIntEquals(
          "state contract version",
          config.stateContractVersion,
          requiredPositiveInt(contract, "state_contract_version"));
      requireIntEquals(
          "preprocessing contract version",
          config.preprocessingContractVersion,
          requiredPositiveInt(contract, "preprocessing_contract_version"));
      requiredString(contract, "coordinate_semantics");
      requiredString(contract, "scale_semantics");
      requireEquals(
          "modelContractMismatch",
          "runtime adapter",
          RUNTIME_ADAPTER,
          requiredString(contract, "runtime_adapter"));

      // Only a fully validated artifact may replace the installed known-good model.
      final File modelFile =
          installVerifiedAssetToPrivateFile(
              context, flutterAssets, config.modelAssetPath, config.expectedSha256);
      return new ValidatedArtifact(modelFile, contract, config.expectedSha256);
    } catch (JSONException exception) {
      throw new ValidationException(
          "modelContractMismatch",
          "Invalid model metadata/contract: " + exception.getMessage(),
          exception);
    } catch (IOException exception) {
      throw new ValidationException(
          "modelMissing", "Unable to install the bundled model artifact.", exception);
    } catch (NoSuchAlgorithmException exception) {
      throw new ValidationException(
          "internalError", "SHA-256 is unavailable on this runtime.", exception);
    }
  }

  private static JSONObject readJsonAsset(
      Context context,
      FlutterPlugin.FlutterAssets flutterAssets,
      String assetPath,
      String errorCode)
      throws ValidationException {
    final String key = flutterAssets.getAssetFilePathByName(assetPath);
    try (InputStream stream = context.getAssets().open(key)) {
      final ByteArrayOutputStream buffer = new ByteArrayOutputStream();
      final byte[] chunk = new byte[8192];
      int read;
      while ((read = stream.read(chunk)) != -1) {
        buffer.write(chunk, 0, read);
      }
      return new JSONObject(buffer.toString(StandardCharsets.UTF_8.name()));
    } catch (IOException | JSONException exception) {
      throw new ValidationException(errorCode, "Unable to read asset: " + assetPath, exception);
    }
  }

  /** Copies the asset and hashes the same bytes in one pass, then installs it atomically. */
  private static File installVerifiedAssetToPrivateFile(
      Context context,
      FlutterPlugin.FlutterAssets flutterAssets,
      String assetPath,
      String expectedSha256)
      throws IOException, NoSuchAlgorithmException, ValidationException {
    final String key = flutterAssets.getAssetFilePathByName(assetPath);
    final File directory = new File(context.getFilesDir(), "indoor_spatial_engine/models");
    if (!directory.isDirectory() && !directory.mkdirs()) {
      throw new IOException("Unable to create the model directory.");
    }
    final File destination = new File(directory, "model.ort");
    final File temporary = new File(directory, "model.ort.tmp");
    final MessageDigest digest = MessageDigest.getInstance("SHA-256");
    try (InputStream input = context.getAssets().open(key);
        FileOutputStream output = new FileOutputStream(temporary, false)) {
      final byte[] buffer = new byte[1024 * 1024];
      int read;
      while ((read = input.read(buffer)) != -1) {
        digest.update(buffer, 0, read);
        output.write(buffer, 0, read);
      }
      output.getFD().sync();
    } catch (IOException exception) {
      Files.deleteIfExists(temporary.toPath());
      throw new ValidationException("modelMissing", "Unable to copy the model asset.", exception);
    }

    final String actualSha256 = hex(digest.digest());
    if (!expectedSha256.equals(actualSha256)) {
      Files.deleteIfExists(temporary.toPath());
      throw new ValidationException(
          "modelIntegrityFailed",
          "Model SHA-256 mismatch. Expected " + expectedSha256 + ", got " + actualSha256 + ".");
    }

    try {
      Files.move(
          temporary.toPath(),
          destination.toPath(),
          StandardCopyOption.ATOMIC_MOVE,
          StandardCopyOption.REPLACE_EXISTING);
    } catch (AtomicMoveNotSupportedException exception) {
      Files.deleteIfExists(temporary.toPath());
      throw new IOException(
          "Atomic model installation is not supported by the private model directory.",
          exception);
    }
    return destination;
  }

  private static String hex(byte[] bytes) {
    final StringBuilder builder = new StringBuilder(bytes.length * 2);
    for (byte value : bytes) {
      builder.append(Character.forDigit((value >> 4) & 0xF, 16));
      builder.append(Character.forDigit(value & 0xF, 16));
    }
    return builder.toString();
  }

  /** A JSON string value; org.json's getString() would silently coerce numbers and booleans. */
  private static String requiredString(JSONObject json, String key) throws JSONException {
    if (!(json.opt(key) instanceof String value) || value.trim().isEmpty()) {
      throw new JSONException("Missing or non-string field: " + key);
    }
    return value;
  }

  /** A JSON integer; org.json's getInt() would silently truncate 1.5 or parse "1". */
  private static int requiredPositiveInt(JSONObject json, String key) throws JSONException {
    if (!(json.opt(key) instanceof Integer value) || value <= 0) {
      throw new JSONException("Missing or non-integer field: " + key);
    }
    return value;
  }

  private static void requireEquals(String code, String label, String expected, String actual)
      throws ValidationException {
    if (!expected.equals(actual)) {
      throw new ValidationException(
          code, label + " mismatch. Expected " + expected + ", got " + actual + ".");
    }
  }

  private static void requireIntEquals(String label, int expected, int actual)
      throws ValidationException {
    if (expected != actual) {
      throw new ValidationException(
          "modelContractMismatch",
          label + " mismatch. Expected " + expected + ", got " + actual + ".");
    }
  }
}
