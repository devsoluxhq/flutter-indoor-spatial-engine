package com.devsolux.isengine;

import java.util.Locale;
import java.util.Map;

/** Runtime/model configuration decoded from the Dart side. Rejects anything malformed. */
final class RuntimeConfig {
  enum ProviderFailurePolicy {
    FAIL_CLOSED,
    ALLOW_CPU_ONLY
  }

  final String modelAssetPath;
  final String converterMetadataAssetPath;
  final String contractAssetPath;
  final String expectedModelId;
  final String expectedModelVersion;
  final String expectedSha256;
  final String expectedOnnxRuntimeVersion;
  final int inputContractVersion;
  final int outputContractVersion;
  final int stateContractVersion;
  final int preprocessingContractVersion;
  final ProviderFailurePolicy providerFailurePolicy;

  private RuntimeConfig(Map<?, ?> model, ProviderFailurePolicy providerFailurePolicy) {
    this.modelAssetPath = string(model, "modelAssetPath");
    this.converterMetadataAssetPath = string(model, "converterMetadataAssetPath");
    this.contractAssetPath = string(model, "contractAssetPath");
    this.expectedModelId = string(model, "expectedModelId");
    this.expectedModelVersion = string(model, "expectedModelVersion");
    this.expectedSha256 = string(model, "expectedSha256").toLowerCase(Locale.ROOT);
    this.expectedOnnxRuntimeVersion = string(model, "expectedOnnxRuntimeVersion");
    this.inputContractVersion = positiveInteger(model, "inputContractVersion");
    this.outputContractVersion = positiveInteger(model, "outputContractVersion");
    this.stateContractVersion = positiveInteger(model, "stateContractVersion");
    this.preprocessingContractVersion = positiveInteger(model, "preprocessingContractVersion");
    this.providerFailurePolicy = providerFailurePolicy;
  }

  static RuntimeConfig fromMap(Map<?, ?> root) throws ModelArtifactValidator.ValidationException {
    try {
      if (!(root.get("model") instanceof Map<?, ?> model)) {
        throw new IllegalArgumentException("Missing model configuration.");
      }
      final ProviderFailurePolicy policy =
          switch (string(root, "providerFailurePolicy")) {
            case "failClosed" -> ProviderFailurePolicy.FAIL_CLOSED;
            case "allowCpuOnly" -> ProviderFailurePolicy.ALLOW_CPU_ONLY;
            default -> throw new IllegalArgumentException("Invalid providerFailurePolicy.");
          };
      return new RuntimeConfig(model, policy);
    } catch (IllegalArgumentException exception) {
      throw new ModelArtifactValidator.ValidationException(
          "modelContractMismatch",
          "Invalid runtime/model configuration: " + exception.getMessage(),
          exception);
    }
  }

  private static String string(Map<?, ?> map, String key) {
    if (!(map.get(key) instanceof String value) || value.trim().isEmpty()) {
      throw new IllegalArgumentException("Missing or invalid field: " + key);
    }
    return value;
  }

  private static int positiveInteger(Map<?, ?> map, String key) {
    // Dart ints arrive as Integer when they fit in 32 bits; anything else is invalid here.
    if (!(map.get(key) instanceof Integer value) || value <= 0) {
      throw new IllegalArgumentException("Missing or invalid positive integer: " + key);
    }
    return value;
  }
}
