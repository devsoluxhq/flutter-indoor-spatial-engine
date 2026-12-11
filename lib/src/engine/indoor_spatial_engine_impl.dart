import 'dart:async';

import 'package:flutter/services.dart';

import '../diagnostics/spatial_diagnostics.dart';
import '../fusion/spatial_fusion_engine.dart';
import '../model/localization_reason.dart';
import '../model/localization_state.dart';
import '../platform/indoor_spatial_platform.dart';
import '../platform/native_event.dart';
import '../runtime/indoor_spatial_engine_config.dart';
import 'engine_lifecycle.dart';

/// Fail-closed indoor localization engine.
///
/// Combines native AR tracking (ARKit or ARCore) with geometry from a
/// verified ONNX Runtime model and publishes [LocalizationState]s on
/// [localization]. Only [Tracking.pose] is a usable pose.
///
/// [initialize], [start], [stop], and [dispose] run one at a time in call
/// order, so overlapping calls never race on the native runtime. Only one
/// engine can own the native runtime at a time; dispose it before creating
/// another.
final class IndoorSpatialEngine {
  /// Creates an engine for [config].
  ///
  /// [platform] replaces the native method-channel implementation and is
  /// intended for tests.
  IndoorSpatialEngine({required this.config, IndoorSpatialPlatform? platform})
    : _platform = platform ?? MethodChannelIndoorSpatialPlatform(),
      _fusion = SpatialFusionEngine(config.fusion);

  /// The immutable engine configuration.
  final IndoorSpatialEngineConfig config;
  final IndoorSpatialPlatform _platform;
  final SpatialFusionEngine _fusion;

  final StreamController<LocalizationState> _localization =
      StreamController<LocalizationState>.broadcast();
  final StreamController<SpatialDiagnostics> _diagnostics =
      StreamController<SpatialDiagnostics>.broadcast();

  StreamSubscription<NativeEvent>? _nativeSubscription;
  Future<void> _operations = Future<void>.value();
  EngineLifecycle _lifecycle = EngineLifecycle.created;
  LocalizationState _state = const Initializing();

  /// Localization states. Only [Tracking.pose] is a usable pose.
  Stream<LocalizationState> get localization => _localization.stream;

  /// Native runtime diagnostics.
  Stream<SpatialDiagnostics> get diagnostics => _diagnostics.stream;

  /// The most recent localization state.
  LocalizationState get currentState => _state;

  /// The current lifecycle phase.
  EngineLifecycle get lifecycle => _lifecycle;

  /// Validates the model artifact and prepares the native runtime.
  Future<void> initialize() => _run(_initialize);

  /// Starts AR tracking, initializing first when needed.
  Future<void> start() => _run(_start);

  /// Stops AR tracking. The state becomes [Lost] with
  /// [LocalizationLossReason.stopped] until fresh evidence arrives after the
  /// next [start].
  Future<void> stop() => _run(_stop);

  /// Releases the native runtime and closes both streams. The engine cannot
  /// be used afterwards.
  Future<void> dispose() {
    if (_lifecycle == EngineLifecycle.disposed) {
      return Future<void>.value();
    }
    return _enqueue(_dispose);
  }

  // Disposal is checked when the operation runs, so a call after (or queued
  // behind) dispose() fails through its Future instead of throwing.
  Future<void> _run(Future<void> Function() operation) => _enqueue(() {
    _ensureNotDisposed();
    return operation();
  });

  Future<void> _enqueue(Future<void> Function() operation) {
    final result = _operations.then((_) => operation());
    _operations = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }

  Future<void> _initialize() async {
    if (_lifecycle != EngineLifecycle.created) {
      return;
    }

    _emit(const Initializing());
    try {
      await _platform.initialize(config);
    } on Object catch (error) {
      _emit(_unavailableFrom(error));
      await _cleanupFailedInitialization();
      rethrow;
    }
    // Subscribe only once this engine owns the native runtime, so a rejected
    // engine never takes over another engine's event channel.
    _nativeSubscription = _platform.events.listen(
      _handleNativeEvent,
      onError: (Object error, StackTrace _) {
        _fusion.reset();
        _emit(
          Unavailable(
            reason: LocalizationUnavailableReason.internalError,
            message: 'Native event stream failed: $error',
          ),
        );
      },
    );
    _lifecycle = EngineLifecycle.initialized;
  }

  Future<void> _start() async {
    if (_lifecycle == EngineLifecycle.running) {
      return;
    }
    await _initialize();
    try {
      await _platform.start();
      _lifecycle = EngineLifecycle.running;
    } on Object catch (error) {
      _fusion.reset();
      _emit(_unavailableFrom(error));
      rethrow;
    }
  }

  Future<void> _stop() async {
    if (_lifecycle != EngineLifecycle.running) {
      return;
    }
    try {
      await _platform.stop();
      _lifecycle = EngineLifecycle.stopped;
    } finally {
      _emit(_fusion.invalidate(LocalizationLossReason.stopped));
    }
  }

  Future<void> _dispose() async {
    if (_lifecycle == EngineLifecycle.disposed) {
      return;
    }
    try {
      // Native dispose also stops a running AR session.
      await _platform.dispose();
    } finally {
      _lifecycle = EngineLifecycle.disposed;
      _fusion.reset();
      await _nativeSubscription?.cancel();
      _nativeSubscription = null;
      // Not awaited: a paused listener must not block disposal.
      unawaited(_localization.close());
      unawaited(_diagnostics.close());
    }
  }

  Future<void> _cleanupFailedInitialization() async {
    try {
      await _platform.dispose();
    } on Object {
      // Preserve the original initialization failure.
    }
    _fusion.reset();
  }

  void _handleNativeEvent(NativeEvent event) {
    if (_lifecycle == EngineLifecycle.disposed) {
      return;
    }
    // Evidence that arrives outside a running session is stale; the current
    // state already reports why localization is not available.
    final acceptsEvidence = _lifecycle == EngineLifecycle.running;
    switch (event) {
      case NativeArSampleEvent(:final sample):
        if (acceptsEvidence) {
          _emit(_fusion.addArSample(sample));
        }
      case NativeGeometryObservationEvent(:final observation):
        if (acceptsEvidence) {
          _emit(_fusion.addGeometryObservation(observation));
        }
      case NativeLossEvent(:final reason):
        if (acceptsEvidence) {
          _emit(_fusion.invalidate(reason));
        }
      case NativeUnavailableEvent(:final reason, :final message):
        _fusion.reset();
        _emit(Unavailable(reason: reason, message: message));
      case NativeDiagnosticsEvent(:final diagnostics):
        if (!_diagnostics.isClosed) {
          _diagnostics.add(diagnostics);
        }
    }
  }

  void _emit(LocalizationState state) {
    _state = state;
    if (!_localization.isClosed) {
      _localization.add(state);
    }
  }

  void _ensureNotDisposed() {
    if (_lifecycle == EngineLifecycle.disposed) {
      throw StateError('IndoorSpatialEngine has been disposed.');
    }
  }
}

Unavailable _unavailableFrom(Object error) => switch (error) {
  PlatformException(:final code, :final message) => Unavailable(
    reason: LocalizationUnavailableReason.values.firstWhere(
      (reason) => reason.name == code,
      orElse: () => LocalizationUnavailableReason.internalError,
    ),
    message: message,
  ),
  _ => Unavailable(
    reason: LocalizationUnavailableReason.internalError,
    message: error.toString(),
  ),
};
