package com.devsolux.isengine;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertThrows;

import java.util.HashMap;
import java.util.Map;
import org.junit.Test;

public final class RuntimeConfigTest {
  private static Map<String, Object> validModel() {
    final Map<String, Object> model = new HashMap<>();
    model.put("modelAssetPath", "model.ort");
    model.put("converterMetadataAssetPath", "model.ort.metadata.json");
    model.put("contractAssetPath", "model.contract.json");
    model.put("expectedModelId", "fixture");
    model.put("expectedModelVersion", "1");
    model.put("expectedSha256", "ABCDEF0000000000000000000000000000000000000000000000000000000000");
    model.put("expectedOnnxRuntimeVersion", "1.30.0");
    model.put("inputContractVersion", 1);
    model.put("outputContractVersion", 1);
    model.put("stateContractVersion", 1);
    model.put("preprocessingContractVersion", 1);
    return model;
  }

  private static Map<String, Object> root(Map<String, Object> model, Object policy) {
    final Map<String, Object> root = new HashMap<>();
    root.put("model", model);
    root.put("providerFailurePolicy", policy);
    return root;
  }

  private static void assertRejected(Map<String, Object> root) {
    final ModelArtifactValidator.ValidationException exception =
        assertThrows(
            ModelArtifactValidator.ValidationException.class, () -> RuntimeConfig.fromMap(root));
    assertEquals("modelContractMismatch", exception.code);
  }

  @Test
  public void parsesValidConfigurationAndNormalizesHash() throws Exception {
    final RuntimeConfig config = RuntimeConfig.fromMap(root(validModel(), "allowCpuOnly"));

    assertEquals(RuntimeConfig.ProviderFailurePolicy.ALLOW_CPU_ONLY, config.providerFailurePolicy);
    assertEquals(
        "abcdef0000000000000000000000000000000000000000000000000000000000",
        config.expectedSha256);
    assertEquals(1, config.preprocessingContractVersion);
  }

  @Test
  public void rejectsUnknownProviderPolicy() {
    assertRejected(root(validModel(), "preferGpu"));
  }

  @Test
  public void rejectsMissingModel() {
    final Map<String, Object> root = new HashMap<>();
    root.put("providerFailurePolicy", "failClosed");
    assertRejected(root);
  }

  @Test
  public void rejectsBlankStrings() {
    final Map<String, Object> model = validModel();
    model.put("expectedModelId", "   ");
    assertRejected(root(model, "failClosed"));
  }

  @Test
  public void rejectsNonIntegerContractVersions() {
    final Map<String, Object> fractional = validModel();
    fractional.put("inputContractVersion", 1.5);
    assertRejected(root(fractional, "failClosed"));

    final Map<String, Object> textual = validModel();
    textual.put("outputContractVersion", "1");
    assertRejected(root(textual, "failClosed"));

    final Map<String, Object> zero = validModel();
    zero.put("stateContractVersion", 0);
    assertRejected(root(zero, "failClosed"));
  }
}
