package com.devsolux.isengine;

import android.Manifest;
import android.app.Activity;
import android.app.Application;
import android.content.pm.PackageManager;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import io.flutter.embedding.engine.plugins.FlutterPlugin;
import io.flutter.embedding.engine.plugins.activity.ActivityAware;
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding;
import io.flutter.plugin.common.EventChannel;
import io.flutter.plugin.common.MethodCall;
import io.flutter.plugin.common.MethodChannel;
import io.flutter.plugin.common.PluginRegistry;
import java.util.Map;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.RejectedExecutionException;

/**
 * Flutter entry point. Runtime work (model hashing, ONNX Runtime and ARCore session control) runs
 * on one background thread so it never blocks the UI thread; replies and events are delivered on
 * the main thread as Flutter requires.
 */
public final class IndoorSpatialEnginePlugin
    implements FlutterPlugin,
        MethodChannel.MethodCallHandler,
        EventChannel.StreamHandler,
        ActivityAware,
        PluginRegistry.RequestPermissionsResultListener,
        Application.ActivityLifecycleCallbacks {

  private static final int CAMERA_PERMISSION_REQUEST = 0x1A51;

  private interface RuntimeTask {
    void run(EngineRuntime runtime) throws Exception;
  }

  private final Handler mainHandler = new Handler(Looper.getMainLooper());

  private Application application;
  private MethodChannel methodChannel;
  private EventChannel eventChannel;
  private EventChannel.EventSink eventSink;
  private ActivityPluginBinding activityBinding;
  private Activity activity;
  private ExecutorService executor;
  private EngineRuntime runtime;
  private MethodChannel.Result pendingPermissionResult;
  private Map<?, ?> pendingInitializeArguments;

  @Override
  public void onAttachedToEngine(FlutterPluginBinding binding) {
    application = (Application) binding.getApplicationContext();
    executor =
        Executors.newSingleThreadExecutor(task -> new Thread(task, "IndoorSpatialEngine-Runtime"));
    runtime = new EngineRuntime(application, binding.getFlutterAssets(), this::emit);
    methodChannel =
        new MethodChannel(
            binding.getBinaryMessenger(), "com.devsolux.isengine/indoor_spatial_engine");
    eventChannel =
        new EventChannel(
            binding.getBinaryMessenger(), "com.devsolux.isengine/indoor_spatial_engine/events");
    methodChannel.setMethodCallHandler(this);
    eventChannel.setStreamHandler(this);
    application.registerActivityLifecycleCallbacks(this);
  }

  @Override
  public void onDetachedFromEngine(FlutterPluginBinding binding) {
    application.unregisterActivityLifecycleCallbacks(this);
    methodChannel.setMethodCallHandler(null);
    eventChannel.setStreamHandler(null);
    failPendingPermission("The plugin detached before camera permission was resolved.");
    final EngineRuntime detachedRuntime = runtime;
    executor.execute(detachedRuntime::close);
    executor.shutdown();
    runtime = null;
    executor = null;
    methodChannel = null;
    eventChannel = null;
    eventSink = null;
    application = null;
  }

  @Override
  public void onMethodCall(MethodCall call, MethodChannel.Result result) {
    switch (call.method) {
      case "initialize" -> initialize(call.arguments, result);
      case "start" -> execute(result, EngineRuntime::start);
      case "stop" -> execute(result, EngineRuntime::stop);
      case "dispose" -> execute(result, EngineRuntime::close);
      default -> result.notImplemented();
    }
  }

  private void initialize(Object arguments, MethodChannel.Result result) {
    if (!(arguments instanceof Map<?, ?> map)) {
      result.error("modelContractMismatch", "Initialization arguments must be a map.", null);
      return;
    }
    final Activity currentActivity = activity;
    if (currentActivity == null) {
      result.error("arUnavailable", "No foreground Activity is attached.", null);
      return;
    }
    if (currentActivity.checkSelfPermission(Manifest.permission.CAMERA)
        == PackageManager.PERMISSION_GRANTED) {
      execute(result, engine -> engine.initialize(map));
      return;
    }
    if (pendingPermissionResult != null) {
      result.error("internalError", "A camera permission request is already pending.", null);
      return;
    }
    pendingPermissionResult = result;
    pendingInitializeArguments = map;
    currentActivity.requestPermissions(
        new String[] {Manifest.permission.CAMERA}, CAMERA_PERMISSION_REQUEST);
  }

  private void execute(MethodChannel.Result result, RuntimeTask task) {
    final EngineRuntime currentRuntime = runtime;
    final ExecutorService currentExecutor = executor;
    if (currentRuntime == null || currentExecutor == null) {
      result.error("internalError", "The plugin is detached from the Flutter engine.", null);
      return;
    }
    try {
      currentExecutor.execute(
          () -> {
            try {
              task.run(currentRuntime);
              mainHandler.post(() -> result.success(null));
            } catch (ModelArtifactValidator.ValidationException exception) {
              mainHandler.post(
                  () -> result.error(exception.code, exception.getMessage(), null));
            } catch (Exception | LinkageError exception) {
              mainHandler.post(
                  () -> result.error("internalError", String.valueOf(exception), null));
            }
          });
    } catch (RejectedExecutionException exception) {
      result.error("internalError", "The runtime executor has shut down.", null);
    }
  }

  private void submit(RuntimeTask task) {
    final EngineRuntime currentRuntime = runtime;
    final ExecutorService currentExecutor = executor;
    if (currentRuntime == null || currentExecutor == null) {
      return;
    }
    try {
      currentExecutor.execute(
          () -> {
            try {
              task.run(currentRuntime);
            } catch (Exception | LinkageError exception) {
              emitLoss("arTrackingLost", String.valueOf(exception));
            }
          });
    } catch (RejectedExecutionException ignored) {
      // Detached from the engine; the runtime is already being closed.
    }
  }

  private void emit(Map<String, Object> event) {
    mainHandler.post(
        () -> {
          final EventChannel.EventSink sink = eventSink;
          if (sink != null) {
            sink.success(event);
          }
        });
  }

  private void emitLoss(String reason, String message) {
    emit(EngineRuntime.lossEvent(reason, message));
  }

  @Override
  public void onListen(Object arguments, EventChannel.EventSink events) {
    eventSink = events;
  }

  @Override
  public void onCancel(Object arguments) {
    eventSink = null;
  }

  @Override
  public void onAttachedToActivity(ActivityPluginBinding binding) {
    activityBinding = binding;
    activity = binding.getActivity();
    binding.addRequestPermissionsResultListener(this);
  }

  @Override
  public void onDetachedFromActivityForConfigChanges() {
    // A pending permission request survives the configuration change: its result is delivered
    // to the recreated Activity, where this listener is registered again.
    detachActivity();
  }

  @Override
  public void onReattachedToActivityForConfigChanges(ActivityPluginBinding binding) {
    onAttachedToActivity(binding);
  }

  @Override
  public void onDetachedFromActivity() {
    detachActivity();
    failPendingPermission("The Activity detached before camera permission was resolved.");
  }

  private void detachActivity() {
    if (activityBinding != null) {
      activityBinding.removeRequestPermissionsResultListener(this);
    }
    activityBinding = null;
    activity = null;
  }

  private void failPendingPermission(String message) {
    final MethodChannel.Result result = pendingPermissionResult;
    pendingPermissionResult = null;
    pendingInitializeArguments = null;
    if (result != null) {
      result.error("arUnavailable", message, null);
    }
  }

  @Override
  public boolean onRequestPermissionsResult(
      int requestCode, String[] permissions, int[] grantResults) {
    if (requestCode != CAMERA_PERMISSION_REQUEST || pendingPermissionResult == null) {
      return false;
    }
    final MethodChannel.Result result = pendingPermissionResult;
    final Map<?, ?> arguments = pendingInitializeArguments;
    pendingPermissionResult = null;
    pendingInitializeArguments = null;
    if (grantResults.length == 0 || grantResults[0] != PackageManager.PERMISSION_GRANTED) {
      result.error("cameraPermissionDenied", "Camera permission was denied.", null);
      return true;
    }
    execute(result, engine -> engine.initialize(arguments));
    return true;
  }

  @Override
  public void onActivityPaused(Activity pausedActivity) {
    if (pausedActivity == activity) {
      submit(EngineRuntime::pauseForHost);
    }
  }

  @Override
  public void onActivityResumed(Activity resumedActivity) {
    if (resumedActivity == activity) {
      submit(EngineRuntime::resumeForHost);
    }
  }

  @Override
  public void onActivityCreated(Activity createdActivity, Bundle savedInstanceState) {}

  @Override
  public void onActivityStarted(Activity startedActivity) {}

  @Override
  public void onActivitySaveInstanceState(Activity savingActivity, Bundle outState) {}

  @Override
  public void onActivityStopped(Activity stoppedActivity) {}

  @Override
  public void onActivityDestroyed(Activity destroyedActivity) {}
}
