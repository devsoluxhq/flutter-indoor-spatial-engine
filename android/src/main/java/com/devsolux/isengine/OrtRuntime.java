package com.devsolux.isengine;

import ai.onnxruntime.OrtEnvironment;
import ai.onnxruntime.OrtException;
import ai.onnxruntime.OrtSession;

final class OrtRuntime implements AutoCloseable {
  private static final String ENVIRONMENT_NAME = "indoor_spatial_engine";

  private final OrtSession.SessionOptions options;
  private final OrtSession session;
  final String providerStatus;
  final String version;

  private OrtRuntime(
      OrtSession.SessionOptions options,
      OrtSession session,
      String providerStatus,
      String version) {
    this.options = options;
    this.session = session;
    this.providerStatus = providerStatus;
    this.version = version;
  }

  /** The version of the ONNX Runtime native library that is actually loaded. */
  static String loadedVersion() {
    return OrtEnvironment.getEnvironment(ENVIRONMENT_NAME).getVersion();
  }

  static OrtRuntime create(
      ModelArtifactValidator.ValidatedArtifact artifact,
      RuntimeConfig.ProviderFailurePolicy policy)
      throws ModelArtifactValidator.ValidationException {
    final OrtEnvironment environment = OrtEnvironment.getEnvironment(ENVIRONMENT_NAME);
    OrtSession.SessionOptions options = new OrtSession.SessionOptions();
    String status = "nnapi";
    try {
      options.addNnapi();
    } catch (OrtException exception) {
      options.close();
      if (policy != RuntimeConfig.ProviderFailurePolicy.ALLOW_CPU_ONLY) {
        throw new ModelArtifactValidator.ValidationException(
            "executionProviderInitializationFailed",
            "Unable to register the NNAPI execution provider.",
            exception);
      }
      options = new OrtSession.SessionOptions();
      status = "cpuOnlyAfterNnapiInitializationFailure";
    }
    try {
      final OrtSession session =
          environment.createSession(artifact.modelFile.getAbsolutePath(), options);
      return new OrtRuntime(options, session, status, environment.getVersion());
    } catch (OrtException exception) {
      options.close();
      throw new ModelArtifactValidator.ValidationException(
          "modelInitializationFailed", "Unable to create the ONNX Runtime session.", exception);
    }
  }

  @Override
  public void close() {
    try {
      session.close();
    } catch (OrtException exception) {
      throw new IllegalStateException("Failed to release the ONNX Runtime session.", exception);
    } finally {
      options.close();
    }
    // OrtEnvironment is process-global and is intentionally not closed here.
  }
}
