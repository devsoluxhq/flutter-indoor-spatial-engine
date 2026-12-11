package com.devsolux.isengine;

import android.content.Context;
import io.flutter.embedding.engine.plugins.FlutterPlugin;
import java.io.ByteArrayOutputStream;
import java.io.File;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.nio.file.AtomicMoveNotSupportedException;
import java.nio.file.Files;
import java.nio.file.StandardCopyOption;
import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;
import java.util.Locale;
import org.json.JSONException;
import org.json.JSONObject;

final class ModelArtifactValidator {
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
      Context context,
      FlutterPlugin.FlutterAssets flutterAssets,
      RuntimeConfig config)
      throws ValidationException {
    try {
      final JSONObject converterMetadata = readJsonAsset(
          context, flutterAssets, config.converterMetadataAssetPath, "modelMetadataMissing");
      final JSONObject contract = readJsonAsset(
          context, flutterAssets, config.contractAssetPath, "modelContractMismatch");
      if (!config.expectedSha256.matches("[0-9a-fA-F]{64}")) {
        throw new ValidationException(
            "modelIntegrityFailed", "Expected model SHA-256 must be exactly 64 hexadecimal characters.");
      }
      requireEquals(
          "modelIntegrityFailed",
          "converter metadata SHA-256",
          config.expectedSha256,
          requiredString(converterMetadata, "output_sha256"));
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
          "modelContractMismatch",
          "input contract version",
          config.inputContractVersion,
          contract.getInt("input_contract_version"));
      requireIntEquals(
          "modelContractMismatch",
          "output contract version",
          config.outputContractVersion,
          contract.getInt("output_contract_version"));
      requireIntEquals(
          "modelContractMismatch",
          "state contract version",
          config.stateContractVersion,
          contract.getInt("state_contract_version"));
      requireIntEquals(
          "modelContractMismatch",
          "preprocessing contract version",
          config.preprocessingContractVersion,
          contract.getInt("preprocessing_contract_version"));

      final String coordinateSemantics = requiredString(contract, "coordinate_semantics");
      final String scaleSemantics = requiredString(contract, "scale_semantics");
      if (coordinateSemantics.trim().isEmpty() || scaleSemantics.trim().isEmpty()) {
        throw new ValidationException(
            "modelContractMismatch", "Coordinate and scale semantics must be explicit.");
      }

      // Validate the full metadata + semantic contract before atomically replacing
      // any previously installed known-good model.
      final File modelFile = installVerifiedAssetToPrivateFile(
          context, flutterAssets, config.modelAssetPath, config.expectedSha256);
      final String sha256 = config.expectedSha256.toLowerCase(Locale.ROOT);
      return new ValidatedArtifact(modelFile, contract, sha256);
    } catch (ValidationException exception) {
      throw exception;
    } catch (JSONException exception) {
      throw new ValidationException(
          "modelContractMismatch", "Invalid model metadata/contract JSON.", exception);
    } catch (IOException exception) {
      throw new ValidationException(
          "modelMissing", "Unable to read the bundled model artifact.", exception);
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
      while ((read = stream.read(chunk)) >= 0) {
        if (read > 0) {
          buffer.write(chunk, 0, read);
        }
      }
      return new JSONObject(
          new String(buffer.toByteArray(), java.nio.charset.StandardCharsets.UTF_8));
    } catch (IOException | JSONException exception) {
      throw new ValidationException(errorCode, "Unable to read asset: " + assetPath, exception);
    }
  }

  private static File installVerifiedAssetToPrivateFile(
      Context context,
      FlutterPlugin.FlutterAssets flutterAssets,
      String assetPath,
      String expectedSha256)
      throws IOException, NoSuchAlgorithmException, ValidationException {
    final String key = flutterAssets.getAssetFilePathByName(assetPath);
    final File directory = new File(context.getFilesDir(), "indoor_spatial_engine/models");
    if (!directory.exists() && !directory.mkdirs()) {
      throw new IOException("Unable to create model directory.");
    }
    final File destination = new File(directory, "model.ort");
    final File temporary = new File(directory, "model.ort.tmp");
    try (InputStream input = context.getAssets().open(key);
        FileOutputStream output = new FileOutputStream(temporary, false)) {
      final byte[] buffer = new byte[1024 * 1024];
      int read;
      while ((read = input.read(buffer)) >= 0) {
        if (read > 0) {
          output.write(buffer, 0, read);
        }
      }
      output.getFD().sync();
    } catch (IOException exception) {
      Files.deleteIfExists(temporary.toPath());
      throw new ValidationException("modelMissing", "Unable to copy model asset.", exception);
    }

    final String temporarySha256;
    try {
      temporarySha256 = sha256(temporary);
    } catch (IOException | NoSuchAlgorithmException exception) {
      Files.deleteIfExists(temporary.toPath());
      throw exception;
    }
    if (!expectedSha256.equalsIgnoreCase(temporarySha256)) {
      Files.deleteIfExists(temporary.toPath());
      throw new ValidationException(
          "modelIntegrityFailed",
          "Model SHA-256 mismatch. Expected "
              + expectedSha256
              + ", got "
              + temporarySha256
              + ".");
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

  private static String sha256(File file)
      throws NoSuchAlgorithmException, IOException {
    final MessageDigest digest = MessageDigest.getInstance("SHA-256");
    try (InputStream input = new java.io.FileInputStream(file)) {
      final byte[] buffer = new byte[1024 * 1024];
      int read;
      while ((read = input.read(buffer)) >= 0) {
        if (read > 0) {
          digest.update(buffer, 0, read);
        }
      }
    }
    final StringBuilder builder = new StringBuilder(64);
    for (byte value : digest.digest()) {
      builder.append(String.format(Locale.ROOT, "%02x", value & 0xff));
    }
    return builder.toString();
  }

  private static String requiredString(JSONObject json, String key) throws JSONException {
    final String value = json.getString(key);
    if (value.trim().isEmpty()) {
      throw new JSONException("Empty field: " + key);
    }
    return value;
  }

  private static void requireEquals(
      String code, String label, String expected, String actual)
      throws ValidationException {
    if (!expected.equalsIgnoreCase(actual)) {
      throw new ValidationException(
          code, label + " mismatch. Expected " + expected + ", got " + actual + ".");
    }
  }

  private static void requireIntEquals(
      String code, String label, int expected, int actual)
      throws ValidationException {
    if (expected != actual) {
      throw new ValidationException(
          code, label + " mismatch. Expected " + expected + ", got " + actual + ".");
    }
  }
}
