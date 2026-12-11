package com.devsolux.isengine;

import android.Manifest;
import android.app.Activity;
import android.app.Application;
import android.content.pm.PackageManager;
import io.flutter.embedding.engine.plugins.FlutterPlugin;
import io.flutter.embedding.engine.plugins.activity.ActivityAware;
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding;
import io.flutter.plugin.common.EventChannel;
import io.flutter.plugin.common.MethodCall;
import io.flutter.plugin.common.MethodChannel;
import io.flutter.plugin.common.PluginRegistry;
import java.util.Map;

public final class IndoorSpatialEnginePlugin
    implements FlutterPlugin,
        MethodChannel.MethodCallHandler,
        EventChannel.StreamHandler,
        ActivityAware,
        PluginRegistry.RequestPermissionsResultListener,
        Application.ActivityLifecycleCallbacks {

  private static final int CAMERA_PERMISSION_REQUEST = 0x1A51;

  private MethodChannel methodChannel;
  private EventChannel eventChannel;
  private EventChannel.EventSink eventSink;
  private FlutterPluginBinding pluginBinding;
  private ActivityPluginBinding activityBinding;
  private Activity activity;
  private EngineRuntime runtime;
  private MethodChannel.Result pendingPermissionResult;
  private Map<String, Object> pendingInitializeArguments;
  private boolean resumeAfterLifecyclePause;

  @Override
  public void onAttachedToEngine(FlutterPluginBinding binding) {
    pluginBinding = binding;
    methodChannel = new MethodChannel(
        binding.getBinaryMessenger(), "com.devsolux.isengine/indoor_spatial_engine");
    eventChannel = new EventChannel(
        binding.getBinaryMessenger(), "com.devsolux.isengine/indoor_spatial_engine/events");
    methodChannel.setMethodCallHandler(this);
    eventChannel.setStreamHandler(this);
    runtime = new EngineRuntime(
        binding.getApplicationContext(), binding.getFlutterAssets(), this::emit);
    ((Application) binding.getApplicationContext())
        .registerActivityLifecycleCallbacks(this);
  }

  @Override
  public void onDetachedFromEngine(FlutterPluginBinding binding) {
    ((Application) binding.getApplicationContext())
        .unregisterActivityLifecycleCallbacks(this);
    if (runtime != null) {
      runtime.close();
      runtime = null;
    }
    methodChannel.setMethodCallHandler(null);
    eventChannel.setStreamHandler(null);
    methodChannel = null;
    eventChannel = null;
    eventSink = null;
    pluginBinding = null;
  }

  @Override
  @SuppressWarnings("unchecked")
  public void onMethodCall(MethodCall call, MethodChannel.Result result) {
    try {
      switch (call.method) {
        case "initialize":
          if (!(call.arguments instanceof Map)) {
            result.error("modelContractMismatch", "Initialization arguments must be a map.", null);
            return;
          }
          final Map<String, Object> arguments = (Map<String, Object>) call.arguments;
          initializeWithPermission(arguments, result);
          return;
        case "start":
          requireRuntime().start();
          result.success(null);
          return;
        case "stop":
          requireRuntime().stop();
          result.success(null);
          return;
        case "dispose":
          requireRuntime().close();
          result.success(null);
          return;
        default:
          result.notImplemented();
      }
    } catch (ModelArtifactValidator.ValidationException exception) {
      result.error(exception.code, exception.getMessage(), null);
    } catch (Exception exception) {
      result.error("internalError", exception.getMessage(), null);
    }
  }

  private void initializeWithPermission(
      Map<String, Object> arguments,
      MethodChannel.Result result)
      throws Exception {
    final Activity currentActivity = activity;
    if (currentActivity == null) {
      result.error("arUnavailable", "No foreground Activity is attached.", null);
      return;
    }
    if (currentActivity.checkSelfPermission(Manifest.permission.CAMERA)
        == PackageManager.PERMISSION_GRANTED) {
      requireRuntime().initialize(arguments);
      result.success(null);
      return;
    }
    if (pendingPermissionResult != null) {
      result.error("internalError", "A camera permission request is already pending.", null);
      return;
    }
    pendingPermissionResult = result;
    pendingInitializeArguments = arguments;
    currentActivity.requestPermissions(
        new String[] {Manifest.permission.CAMERA}, CAMERA_PERMISSION_REQUEST);
  }

  private EngineRuntime requireRuntime() {
    if (runtime == null) {
      throw new IllegalStateException("Plugin is detached from the Flutter engine.");
    }
    return runtime;
  }

  private void emit(Map<String, Object> event) {
    final Activity currentActivity = activity;
    if (currentActivity != null) {
      currentActivity.runOnUiThread(() -> {
        if (eventSink != null) {
          eventSink.success(event);
        }
      });
    }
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
    detachActivity();
  }

  @Override
  public void onReattachedToActivityForConfigChanges(ActivityPluginBinding binding) {
    onAttachedToActivity(binding);
  }

  @Override
  public void onDetachedFromActivity() {
    detachActivity();
  }

  private void detachActivity() {
    if (activityBinding != null) {
      activityBinding.removeRequestPermissionsResultListener(this);
    }
    activityBinding = null;
    activity = null;
  }

  @Override
  public boolean onRequestPermissionsResult(
      int requestCode,
      String[] permissions,
      int[] grantResults) {
    if (requestCode != CAMERA_PERMISSION_REQUEST || pendingPermissionResult == null) {
      return false;
    }
    final MethodChannel.Result result = pendingPermissionResult;
    final Map<String, Object> arguments = pendingInitializeArguments;
    pendingPermissionResult = null;
    pendingInitializeArguments = null;
    if (grantResults.length == 0 || grantResults[0] != PackageManager.PERMISSION_GRANTED) {
      result.error("cameraPermissionDenied", "Camera permission was denied.", null);
      return true;
    }
    try {
      requireRuntime().initialize(arguments);
      result.success(null);
    } catch (ModelArtifactValidator.ValidationException exception) {
      result.error(exception.code, exception.getMessage(), null);
    } catch (Exception exception) {
      result.error("internalError", exception.getMessage(), null);
    }
    return true;
  }

  @Override
  public void onActivityPaused(Activity pausedActivity) {
    if (pausedActivity == activity && runtime != null && runtime.isRunning()) {
      resumeAfterLifecyclePause = true;
      runtime.stop();
    }
  }

  @Override
  public void onActivityResumed(Activity resumedActivity) {
    if (resumedActivity == activity && resumeAfterLifecyclePause && runtime != null) {
      resumeAfterLifecyclePause = false;
      try {
        runtime.start();
      } catch (Exception exception) {
        final java.util.HashMap<String, Object> event = new java.util.HashMap<>();
        event.put("type", "loss");
        event.put("reason", "sessionRestarted");
        event.put("message", exception.toString());
        emit(event);
      }
    }
  }

  @Override public void onActivityCreated(Activity activity, android.os.Bundle state) {}
  @Override public void onActivityStarted(Activity activity) {}
  @Override public void onActivitySaveInstanceState(Activity activity, android.os.Bundle state) {}
  @Override public void onActivityStopped(Activity activity) {}
  @Override public void onActivityDestroyed(Activity activity) {}
}
