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

final class IndoorSpatialEngine {
  IndoorSpatialEngine({required this.config, IndoorSpatialPlatform? platform})
    : _platform = platform ?? MethodChannelIndoorSpatialPlatform(),
      _fusion = SpatialFusionEngine(config.fusion);

  final IndoorSpatialEngineConfig config;
  final IndoorSpatialPlatform _platform;
  final SpatialFusionEngine _fusion;

  final StreamController<LocalizationState> _localization =
      StreamController<LocalizationState>.broadcast(sync: true);
  final StreamController<SpatialDiagnostics> _diagnostics =
      StreamController<SpatialDiagnostics>.broadcast(sync: true);

  StreamSubscription<NativeEvent>? _nativeSubscription;
  EngineLifecycle _lifecycle = EngineLifecycle.created;
  LocalizationState _state = const Initializing();

  Stream<LocalizationState> get localization => _localization.stream;
  Stream<SpatialDiagnostics> get diagnostics => _diagnostics.stream;
  LocalizationState get currentState => _state;
  EngineLifecycle get lifecycle => _lifecycle;

  Future<void> initialize() async {
    _ensureNotDisposed();
    if (_lifecycle != EngineLifecycle.created) {
      return;
    }

    _emit(const Initializing());
    _nativeSubscription = _platform.events.listen(
      _handleNativeEvent,
      onError: (Object error, StackTrace _) {
        _emit(
          Unavailable(
            reason: LocalizationUnavailableReason.internalError,
            message: 'Native event stream failed: $error',
          ),
        );
      },
    );

    try {
      await _platform.initialize(config);
      _lifecycle = EngineLifecycle.initialized;
    } on PlatformException catch (error) {
      _emit(
        Unavailable(
          reason: _unavailableReason(error.code),
          message: error.message,
        ),
      );
      await _cleanupFailedInitialization();
      rethrow;
    } catch (error) {
      _emit(
        Unavailable(
          reason: LocalizationUnavailableReason.internalError,
          message: error.toString(),
        ),
      );
      await _cleanupFailedInitialization();
      rethrow;
    }
  }

  Future<void> start() async {
    _ensureNotDisposed();
    if (_lifecycle == EngineLifecycle.running) {
      return;
    }
    if (_lifecycle == EngineLifecycle.created) {
      await initialize();
    }
    if (_lifecycle != EngineLifecycle.initialized &&
        _lifecycle != EngineLifecycle.stopped) {
      throw StateError('Engine cannot start from $_lifecycle.');
    }

    try {
      await _platform.start();
      _lifecycle = EngineLifecycle.running;
    } on PlatformException catch (error) {
      _emit(
        Unavailable(
          reason: _unavailableReason(error.code),
          message: error.message,
        ),
      );
      rethrow;
    }
  }

  Future<void> stop() async {
    _ensureNotDisposed();
    if (_lifecycle != EngineLifecycle.running) {
      return;
    }
    await _platform.stop();
    _lifecycle = EngineLifecycle.stopped;
  }

  Future<void> dispose() async {
    if (_lifecycle == EngineLifecycle.disposed) {
      return;
    }
    try {
      if (_lifecycle == EngineLifecycle.running) {
        await _platform.stop();
      }
      await _platform.dispose();
    } finally {
      _lifecycle = EngineLifecycle.disposed;
      _fusion.reset();
      await _nativeSubscription?.cancel();
      _nativeSubscription = null;
      await _localization.close();
      await _diagnostics.close();
    }
  }

  Future<void> _cleanupFailedInitialization() async {
    try {
      await _platform.dispose();
    } catch (_) {
      // Preserve the original initialization failure.
    }
    await _nativeSubscription?.cancel();
    _nativeSubscription = null;
    _fusion.reset();
  }

  void _handleNativeEvent(NativeEvent event) {
    if (_lifecycle == EngineLifecycle.disposed) {
      return;
    }
    switch (event) {
      case NativeArSampleEvent():
        _emit(_fusion.addArSample(event.sample));
      case NativeGeometryObservationEvent():
        _emit(_fusion.addGeometryObservation(event.observation));
      case NativeDiagnosticsEvent():
        if (!_diagnostics.isClosed) {
          _diagnostics.add(event.diagnostics);
        }
      case NativeUnavailableEvent():
        _emit(Unavailable(reason: event.reason, message: event.message));
      case NativeLossEvent():
        _emit(Lost(reason: event.reason));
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

LocalizationUnavailableReason _unavailableReason(String code) =>
    LocalizationUnavailableReason.values.firstWhere(
      (reason) => reason.name == code,
      orElse: () => LocalizationUnavailableReason.internalError,
    );
