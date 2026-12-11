package com.devsolux.isengine;

import android.content.Context;
import com.google.ar.core.ArCoreApk;
import io.flutter.embedding.engine.plugins.FlutterPlugin;
import java.util.HashMap;
import java.util.Map;
import org.json.JSONObject;

final class EngineRuntime implements AutoCloseable {
  interface EventEmitter {
    void emit(Map<String, Object> event);
  }

  private final Context context;
  private final FlutterPlugin.FlutterAssets flutterAssets;
  private final EventEmitter emitter;

  private RuntimeConfig config;
  private ModelArtifactValidator.ValidatedArtifact artifact;
  private OrtRuntime ortRuntime;
  private ArCoreSessionController arController;
  private boolean initialized;
  private boolean running;
  private int arSessionEpoch;

  EngineRuntime(
      Context context,
      FlutterPlugin.FlutterAssets flutterAssets,
      EventEmitter emitter) {
    this.context = context;
    this.flutterAssets = flutterAssets;
    this.emitter = emitter;
  }

  synchronized void initialize(Map<String, Object> arguments) throws Exception {
    if (initialized) {
      return;
    }
    config = RuntimeConfig.fromMap(arguments);
    if (!OrtRuntime.VERSION.equals(config.expectedOnnxRuntimeVersion)) {
      throw new ModelArtifactValidator.ValidationException(
          "modelRuntimeVersionMismatch",
          "Package runtime is ONNX Runtime " + OrtRuntime.VERSION
              + " but model expects " + config.expectedOnnxRuntimeVersion + ".");
    }
    final ArCoreApk.Availability availability =
        ArCoreApk.getInstance().checkAvailability(context);
    if (availability.isUnsupported()) {
      throw new ModelArtifactValidator.ValidationException(
          "unsupportedDevice", "ARCore is not supported on this device.");
    }
    if (availability.isTransient()) {
      throw new ModelArtifactValidator.ValidationException(
          "arUnavailable", "ARCore availability is temporarily unknown.");
    }

    artifact = ModelArtifactValidator.validate(context, flutterAssets, config);
    try {
      ortRuntime = OrtRuntime.create(artifact, config.providerFailurePolicy);
    } catch (Exception exception) {
      throw new ModelArtifactValidator.ValidationException(
          "executionProviderInitializationFailed",
          "Unable to create ONNX Runtime session with NNAPI policy.",
          exception);
    }

    final JSONObject contract = artifact.contract;
    final String adapter = contract.optString("runtime_adapter", "");
    if (!"lingbot_pose_v1".equals(adapter)) {
      closeOrtOnly();
      throw new ModelArtifactValidator.ValidationException(
          "modelContractMismatch",
          "This package requires runtime_adapter=lingbot_pose_v1.");
    }

    // The uploaded sources do not contain the LingBot tensor/preprocessing/state/output
    // contract required to implement inference without guessing. The artifact and
    // ONNX Runtime session have been validated above; fail closed before claiming
    // localization readiness.
    closeOrtOnly();
    throw new ModelArtifactValidator.ValidationException(
        "modelContractMismatch",
        "The verified LingBot input/output/state/preprocessing contract is not present in the uploaded sources, "
            + "so the native inference adapter is intentionally disabled. Add the validated contract/fixtures "
            + "before enabling production inference.");

    // Unreachable until the verified model adapter is implemented.
    // initialized = true;
  }

  synchronized void start() throws Exception {
    if (!initialized) {
      throw new IllegalStateException("Engine must be initialized before start().");
    }
    if (running) {
      return;
    }
    arSessionEpoch += 1;
    arController = new ArCoreSessionController(context, emitter::emit, arSessionEpoch);
    try {
      arController.start();
      running = true;
      emitDiagnostics("running");
    } catch (Exception exception) {
      arController.close();
      arController = null;
      throw new ModelArtifactValidator.ValidationException(
          "arSessionInitializationFailed",
          "Unable to start the ARCore session.",
          exception);
    }
  }

  synchronized void stop() {
    if (!running && arController == null) {
      return;
    }
    if (arController != null) {
      arController.stop();
      arController = null;
    }
    running = false;
    emitDiagnostics("stopped");
  }

  synchronized boolean isRunning() {
    return running;
  }

  private void emitDiagnostics(String state) {
    if (artifact == null || config == null) {
      return;
    }
    final Map<String, Object> event = new HashMap<>();
    event.put("type", "diagnostics");
    event.put("platform", "android");
    event.put("arCapability", "ARCore");
    event.put("modelVersion", config.expectedModelVersion);
    event.put("modelSha256", artifact.sha256);
    event.put("onnxRuntimeVersion", OrtRuntime.VERSION);
    event.put("preferredExecutionProvider", "NNAPI");
    event.put("arSessionEpoch", arSessionEpoch);
    event.put(
        "providerInitialization",
        ortRuntime == null ? state : ortRuntime.providerStatus);
    emitter.emit(event);
  }

  private void closeOrtOnly() {
    if (ortRuntime != null) {
      ortRuntime.close();
      ortRuntime = null;
    }
  }

  @Override
  public synchronized void close() {
    stop();
    closeOrtOnly();
    initialized = false;
    artifact = null;
    config = null;
  }
}
