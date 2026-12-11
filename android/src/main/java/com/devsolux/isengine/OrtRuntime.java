package com.devsolux.isengine;

import ai.onnxruntime.OrtEnvironment;
import ai.onnxruntime.OrtException;
import ai.onnxruntime.OrtSession;
import java.io.Closeable;

final class OrtRuntime implements Closeable {
  static final String VERSION = "1.30.0";

  private final OrtEnvironment environment;
  private final OrtSession.SessionOptions options;
  private final OrtSession session;
  final String providerStatus;

  private OrtRuntime(
      OrtEnvironment environment,
      OrtSession.SessionOptions options,
      OrtSession session,
      String providerStatus) {
    this.environment = environment;
    this.options = options;
    this.session = session;
    this.providerStatus = providerStatus;
  }

  static OrtRuntime create(
      ModelArtifactValidator.ValidatedArtifact artifact,
      RuntimeConfig.ProviderFailurePolicy policy)
      throws OrtException {
    final OrtEnvironment environment = OrtEnvironment.getEnvironment("indoor_spatial_engine");
    OrtSession.SessionOptions options = new OrtSession.SessionOptions();
    String status = "nnapi";
    try {
      options.addNnapi();
    } catch (OrtException exception) {
      options.close();
      if (policy != RuntimeConfig.ProviderFailurePolicy.ALLOW_CPU_ONLY) {
        throw exception;
      }
      options = new OrtSession.SessionOptions();
      status = "cpuOnlyAfterNnapiInitializationFailure";
    }
    final OrtSession session = environment.createSession(
        artifact.modelFile.getAbsolutePath(), options);
    return new OrtRuntime(environment, options, session, status);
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
