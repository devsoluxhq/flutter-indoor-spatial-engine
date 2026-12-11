import 'package:flutter/services.dart';

import '../runtime/indoor_spatial_engine_config.dart';
import 'native_event.dart';

abstract interface class IndoorSpatialPlatform {
  Stream<NativeEvent> get events;

  Future<void> initialize(IndoorSpatialEngineConfig config);
  Future<void> start();
  Future<void> stop();
  Future<void> dispose();
}

final class MethodChannelIndoorSpatialPlatform
    implements IndoorSpatialPlatform {
  MethodChannelIndoorSpatialPlatform({
    MethodChannel? methodChannel,
    EventChannel? eventChannel,
  }) : _methodChannel =
           methodChannel ??
           const MethodChannel('com.devsolux.isengine/indoor_spatial_engine'),
       _eventChannel =
           eventChannel ??
           const EventChannel(
             'com.devsolux.isengine/indoor_spatial_engine/events',
           );

  final MethodChannel _methodChannel;
  final EventChannel _eventChannel;

  // The native runtime exists once per Flutter engine, so only one platform
  // instance may drive it at a time.
  static MethodChannelIndoorSpatialPlatform? _owner;

  late final Stream<NativeEvent> _events = _eventChannel
      .receiveBroadcastStream()
      .map((Object? value) {
        if (value is! Map<Object?, Object?>) {
          throw const FormatException('Native event must be a map.');
        }
        return NativeEvent.fromMap(value);
      });

  @override
  Stream<NativeEvent> get events => _events;

  @override
  Future<void> initialize(IndoorSpatialEngineConfig config) async {
    final owner = _owner;
    if (owner != null && !identical(owner, this)) {
      throw StateError(
        'Another IndoorSpatialEngine owns the native runtime; dispose it '
        'before initializing a new one.',
      );
    }
    _owner = this;
    await _methodChannel.invokeMethod<void>('initialize', config.toMap());
  }

  @override
  Future<void> start() async {
    _requireOwnership();
    await _methodChannel.invokeMethod<void>('start');
  }

  @override
  Future<void> stop() async {
    _requireOwnership();
    await _methodChannel.invokeMethod<void>('stop');
  }

  @override
  Future<void> dispose() async {
    if (!identical(_owner, this)) {
      return;
    }
    try {
      await _methodChannel.invokeMethod<void>('dispose');
    } finally {
      _owner = null;
    }
  }

  void _requireOwnership() {
    if (!identical(_owner, this)) {
      throw StateError('This engine does not own the native runtime.');
    }
  }
}
