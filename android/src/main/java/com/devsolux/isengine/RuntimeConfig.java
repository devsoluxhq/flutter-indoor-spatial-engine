package com.devsolux.isengine;

import java.util.Locale;
import java.util.Map;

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

  private RuntimeConfig(
      String modelAssetPath,
      String converterMetadataAssetPath,
      String contractAssetPath,
      String expectedModelId,
      String expectedModelVersion,
      String expectedSha256,
      String expectedOnnxRuntimeVersion,
      int inputContractVersion,
      int outputContractVersion,
      int stateContractVersion,
      int preprocessingContractVersion,
      ProviderFailurePolicy providerFailurePolicy) {
    this.modelAssetPath = modelAssetPath;
    this.converterMetadataAssetPath = converterMetadataAssetPath;
    this.contractAssetPath = contractAssetPath;
    this.expectedModelId = expectedModelId;
    this.expectedModelVersion = expectedModelVersion;
    this.expectedSha256 = expectedSha256.toLowerCase(Locale.ROOT);
    this.expectedOnnxRuntimeVersion = expectedOnnxRuntimeVersion;
    this.inputContractVersion = inputContractVersion;
    this.outputContractVersion = outputContractVersion;
    this.stateContractVersion = stateContractVersion;
    this.preprocessingContractVersion = preprocessingContractVersion;
    this.providerFailurePolicy = providerFailurePolicy;
  }

  @SuppressWarnings("unchecked")
  static RuntimeConfig fromMap(Map<String, Object> root)
      throws ModelArtifactValidator.ValidationException {
    try {
      final Object modelObject = root.get("model");
      if (!(modelObject instanceof Map)) {
        throw new IllegalArgumentException("Missing model configuration.");
      }
      final Map<String, Object> model = (Map<String, Object>) modelObject;
      final String policy = string(root, "providerFailurePolicy");
      final ProviderFailurePolicy parsedPolicy;
      if ("allowCpuOnly".equals(policy)) {
        parsedPolicy = ProviderFailurePolicy.ALLOW_CPU_ONLY;
      } else if ("failClosed".equals(policy)) {
        parsedPolicy = ProviderFailurePolicy.FAIL_CLOSED;
      } else {
        throw new IllegalArgumentException(
            "Invalid providerFailurePolicy: " + policy);
      }
      return new RuntimeConfig(
          string(model, "modelAssetPath"),
          string(model, "converterMetadataAssetPath"),
          string(model, "contractAssetPath"),
          string(model, "expectedModelId"),
          string(model, "expectedModelVersion"),
          string(model, "expectedSha256"),
          string(model, "expectedOnnxRuntimeVersion"),
          positiveInteger(model, "inputContractVersion"),
          positiveInteger(model, "outputContractVersion"),
          positiveInteger(model, "stateContractVersion"),
          positiveInteger(model, "preprocessingContractVersion"),
          parsedPolicy);
    } catch (IllegalArgumentException exception) {
      throw new ModelArtifactValidator.ValidationException(
          "modelContractMismatch",
          "Invalid runtime/model configuration: " + exception.getMessage(),
          exception);
    }
  }

  private static String string(Map<String, Object> map, String key) {
    final Object value = map.get(key);
    if (!(value instanceof String) || ((String) value).isEmpty()) {
      throw new IllegalArgumentException("Missing or invalid field: " + key);
    }
    return (String) value;
  }

  private static int positiveInteger(Map<String, Object> map, String key) {
    final Object value = map.get(key);
    if (!(value instanceof Number)) {
      throw new IllegalArgumentException("Missing or invalid field: " + key);
    }
    final int parsed = ((Number) value).intValue();
    if (parsed <= 0) {
      throw new IllegalArgumentException("Field must be positive: " + key);
    }
    return parsed;
  }
}
