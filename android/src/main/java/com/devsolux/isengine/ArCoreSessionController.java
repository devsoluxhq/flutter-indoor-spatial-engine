package com.devsolux.isengine;

import android.content.Context;
import android.os.Handler;
import android.os.HandlerThread;
import com.google.ar.core.Camera;
import com.google.ar.core.Config;
import com.google.ar.core.Frame;
import com.google.ar.core.Pose;
import com.google.ar.core.Session;
import com.google.ar.core.TrackingState;
import java.util.Arrays;
import java.util.HashMap;
import java.util.Map;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;

final class ArCoreSessionController implements AutoCloseable {
  interface EventEmitter {
    void emit(Map<String, Object> event);
  }

  private final Context context;
  private final EventEmitter emitter;
  private HandlerThread thread;
  private Handler handler;
  private Session session;
  private volatile boolean running;
  private final int sessionEpoch;

  ArCoreSessionController(Context context, EventEmitter emitter, int sessionEpoch) {
    this.context = context;
    this.emitter = emitter;
    this.sessionEpoch = sessionEpoch;
  }

  synchronized void start() throws Exception {
    if (running) {
      return;
    }
    thread = new HandlerThread("IndoorSpatialEngine-ARCore");
    thread.start();
    handler = new Handler(thread.getLooper());
    final CountDownLatch started = new CountDownLatch(1);
    final Exception[] failure = new Exception[1];
    handler.post(() -> {
      Session created = null;
      try {
        created = new Session(context);
        final Config config = created.getConfig();
        config.setPlaneFindingMode(Config.PlaneFindingMode.DISABLED);
        config.setLightEstimationMode(Config.LightEstimationMode.DISABLED);
        config.setUpdateMode(Config.UpdateMode.BLOCKING);
        config.setTextureUpdateMode(Config.TextureUpdateMode.EXPOSE_HARDWARE_BUFFER);
        created.configure(config);
        created.resume();
        session = created;
        created = null;
        running = true;
        started.countDown();
        pumpFrame();
      } catch (Exception exception) {
        if (created != null) {
          created.close();
        }
        failure[0] = exception;
        started.countDown();
      }
    });
    if (!started.await(10, TimeUnit.SECONDS)) {
      // Queue teardown behind the still-running creation so a late session never keeps the
      // camera open.
      stop();
      throw new IllegalStateException("Timed out starting ARCore session.");
    }
    if (failure[0] != null) {
      stop();
      throw failure[0];
    }
  }

  private void pumpFrame() {
    final Handler currentHandler = handler;
    if (!running || currentHandler == null) {
      return;
    }
    currentHandler.post(() -> {
      if (!running || session == null) {
        return;
      }
      try {
        final Frame frame = session.update();
        final Camera camera = frame.getCamera();
        final Pose pose = camera.getPose();
        final float[] translation = new float[3];
        final float[] rotation = new float[4];
        pose.getTranslation(translation, 0);
        pose.getRotationQuaternion(rotation, 0);
        final long timestampUs = frame.getTimestamp() / 1000L;

        final Map<String, Object> poseMap = new HashMap<>();
        poseMap.put("position", Arrays.asList(
            (double) translation[0],
            (double) translation[1],
            (double) translation[2]));
        poseMap.put("orientation", Arrays.asList(
            (double) rotation[0],
            (double) rotation[1],
            (double) rotation[2],
            (double) rotation[3]));
        poseMap.put("timestampUs", timestampUs);
        poseMap.put("sessionEpoch", sessionEpoch);
        poseMap.put("frameId", "ar:" + sessionEpoch);

        final Map<String, Object> event = new HashMap<>();
        event.put("type", "arSample");
        event.put("pose", poseMap);
        event.put("trackingState", trackingState(camera.getTrackingState()));
        emitter.emit(event);
      } catch (Exception exception) {
        running = false;
        if (session != null) {
          try {
            session.pause();
          } catch (Exception ignored) {
            // The failed session is closed below.
          }
          session.close();
          session = null;
        }
        final Map<String, Object> event = new HashMap<>();
        event.put("type", "loss");
        event.put("reason", "arTrackingLost");
        event.put("message", exception.toString());
        emitter.emit(event);
        return;
      }
      pumpFrame();
    });
  }

  private static String trackingState(TrackingState state) {
    if (state == TrackingState.TRACKING) {
      return "tracking";
    }
    if (state == TrackingState.PAUSED) {
      return "limited";
    }
    return "stopped";
  }

  synchronized void stop() {
    running = false;
    final Handler currentHandler = handler;
    final HandlerThread currentThread = thread;
    if (currentHandler != null) {
      currentHandler.post(() -> {
        if (session != null) {
          try {
            session.pause();
          } catch (Exception ignored) {
            // Teardown is best-effort, then close.
          }
          session.close();
          session = null;
        }
      });
    }
    if (currentThread != null) {
      currentThread.quitSafely();
      try {
        currentThread.join(3000);
      } catch (InterruptedException exception) {
        Thread.currentThread().interrupt();
      }
    }
    handler = null;
    thread = null;
  }

  @Override
  public void close() {
    stop();
  }
}
