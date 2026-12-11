package com.devsolux.isengine;

import android.content.Context;
import com.google.ar.core.ArCoreApk;
import io.flutter.embedding.engine.plugins.FlutterPlugin;
import java.util.HashMap;
import java.util.Map;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.TimeoutException;

/** Owns the validated model runtime and the ARCore session. All methods run on one thread. */
final class EngineRuntime implements AutoCloseable {
  interface EventEmitter {
    void emit(Map<String, Object> event);
  }

  private static final long AR_AVAILABILITY_TIMEOUT_SECONDS = 10;

  private final Context context;
  private final FlutterPlugin.FlutterAssets flutterAssets;
  private final EventEmitter emitter;

  private RuntimeConfig config;
  private ModelArtifactValidator.ValidatedArtifact artifact;
  private OrtRuntime ortRuntime;
  private ArCoreSessionController arController;
  private boolean initialized;
  private boolean running;
  private boolean resumeOnHostResume;
  private int arSessionEpoch;

  EngineRuntime(
      Context context, FlutterPlugin.FlutterAssets flutterAssets, EventEmitter emitter) {
    this.context = context;
    this.flutterAssets = flutterAssets;
    this.emitter = emitter;
  }

  synchronized void initialize(Map<?, ?> arguments) throws Exception {
    // Always start from a clean state: after a Dart hot restart the native runtime may still
    // hold a previous configuration.
    close();

    final RuntimeConfig parsedConfig = RuntimeConfig.fromMap(arguments);
    final String loadedOrtVersion = OrtRuntime.loadedVersion();
    if (!loadedOrtVersion.equals(parsedConfig.expectedOnnxRuntimeVersion)) {
      throw new ModelArtifactValidator.ValidationException(
          "modelRuntimeVersionMismatch",
          "Loaded ONNX Runtime is "
              + loadedOrtVersion
              + " but the model expects "
              + parsedConfig.expectedOnnxRuntimeVersion
              + ".");
    }
    requireArCoreInstalled();

    final ModelArtifactValidator.ValidatedArtifact validated =
        ModelArtifactValidator.validate(context, flutterAssets, parsedConfig);
    final OrtRuntime ort = OrtRuntime.create(validated, parsedConfig.providerFailurePolicy);

    // The verified LingBot tensor/preprocessing/state/output contract is not part of this
    // repository, so the native inference adapter stays disabled. The artifact, contract, and
    // ONNX Runtime session are validated above; fail closed instead of claiming readiness. A
    // verified adapter assigns config, artifact, and ortRuntime and sets initialized here.
    ort.close();
    throw new ModelArtifactValidator.ValidationException(
        "modelContractMismatch",
        "The verified LingBot input/output/state/preprocessing contract is not present, so the "
            + "native inference adapter is intentionally disabled. Add the validated "
            + "contract/fixtures before enabling production inference.");
  }

  private void requireArCoreInstalled() throws Exception {
    // checkAvailability() can return the transient UNKNOWN_CHECKING state on first use;
    // checkAvailabilityAsync() reports a settled result.
    final CompletableFuture<ArCoreApk.Availability> pending = new CompletableFuture<>();
    ArCoreApk.getInstance().checkAvailabilityAsync(context, pending::complete);
    final ArCoreApk.Availability availability;
    try {
      availability = pending.get(AR_AVAILABILITY_TIMEOUT_SECONDS, TimeUnit.SECONDS);
    } catch (TimeoutException exception) {
      throw new ModelArtifactValidator.ValidationException(
          "arUnavailable", "Timed out while checking ARCore availability.", exception);
    }
    if (availability.isUnsupported()) {
      throw new ModelArtifactValidator.ValidationException(
          "unsupportedDevice", "ARCore is not supported on this device.");
    }
    if (availability != ArCoreApk.Availability.SUPPORTED_INSTALLED) {
      throw new ModelArtifactValidator.ValidationException(
          "arUnavailable",
          "Google Play Services for AR is not ready on this device (" + availability + ").");
    }
  }

  synchronized void start() throws Exception {
    if (!initialized) {
      throw new IllegalStateException("Engine must be initialized before start().");
    }
    resumeOnHostResume = false;
    startSession();
  }

  synchronized void stop() {
    resumeOnHostResume = false;
    stopSession();
  }

  /** Stops AR while the host Activity is paused and reports the loss immediately. */
  synchronized void pauseForHost() {
    if (!running) {
      return;
    }
    stopSession();
    resumeOnHostResume = true;
    emitLoss("arTrackingLost", "ARCore paused with the host Activity.");
  }

  /** Restarts AR with a new session epoch after a host pause. */
  synchronized void resumeForHost() {
    if (!resumeOnHostResume) {
      return;
    }
    resumeOnHostResume = false;
    try {
      startSession();
    } catch (Exception exception) {
      emitLoss("arTrackingLost", "Unable to resume ARCore: " + exception.getMessage());
    }
  }

  private void startSession() throws Exception {
    if (running) {
      return;
    }
    arSessionEpoch += 1;
    final ArCoreSessionController controller =
        new ArCoreSessionController(context, emitter::emit, arSessionEpoch);
    try {
      controller.start();
    } catch (Exception exception) {
      controller.close();
      throw new ModelArtifactValidator.ValidationException(
          "arSessionInitializationFailed", "Unable to start the ARCore session.", exception);
    }
    arController = controller;
    running = true;
    emitDiagnostics();
  }

  private void stopSession() {
    if (!running && arController == null) {
      return;
    }
    if (arController != null) {
      arController.close();
      arController = null;
    }
    running = false;
    emitDiagnostics();
  }

  private void emitLoss(String reason, String message) {
    emitter.emit(lossEvent(reason, message));
  }

  static Map<String, Object> lossEvent(String reason, String message) {
    final Map<String, Object> event = new HashMap<>();
    event.put("type", "loss");
    event.put("reason", reason);
    event.put("message", message);
    return event;
  }

  private void emitDiagnostics() {
    if (artifact == null || config == null || ortRuntime == null) {
      return;
    }
    final Map<String, Object> event = new HashMap<>();
    event.put("type", "diagnostics");
    event.put("platform", "android");
    event.put("arCapability", "ARCore");
    event.put("modelVersion", config.expectedModelVersion);
    event.put("modelSha256", artifact.sha256);
    event.put("onnxRuntimeVersion", ortRuntime.version);
    event.put("preferredExecutionProvider", "NNAPI");
    event.put("arSessionEpoch", arSessionEpoch);
    event.put("providerInitialization", ortRuntime.providerStatus);
    emitter.emit(event);
  }

  @Override
  public synchronized void close() {
    resumeOnHostResume = false;
    stopSession();
    if (ortRuntime != null) {
      ortRuntime.close();
      ortRuntime = null;
    }
    initialized = false;
    artifact = null;
    config = null;
  }
}
