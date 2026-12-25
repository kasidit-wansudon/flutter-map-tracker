import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:stream_channel/stream_channel.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

class FakeGps extends GeolocatorPlatform with MockPlatformInterfaceMixin {
  bool enabled = true;
  var permission = LocationPermission.whileInUse;
  var answer = LocationPermission.whileInUse;
  int questions = 0;
  final streams = <StreamController<Position>>[];

  @override
  Future<bool> isLocationServiceEnabled() async => enabled;
  @override
  Future<LocationPermission> checkPermission() async => permission;
  @override
  Future<LocationPermission> requestPermission() async {
    questions++;
    return permission = answer;
  }

  @override
  Stream<Position> getPositionStream({LocationSettings? locationSettings}) {
    streams.add(StreamController());
    return streams.last.stream;
  }
}

Future<void> until<T>(
  ValueListenable<T> value,
  bool Function(T) reached,
) async {
  final done = Completer<void>();
  void check() {
    if (!done.isCompleted && reached(value.value)) done.complete();
  }

  value.addListener(check);
  check();
  try {
    await done.future.timeout(const Duration(seconds: 10));
  } finally {
    value.removeListener(check);
  }
}

/// Connected, as far as this side knows, but nothing ever arrives.
class DeadChannel with StreamChannelMixin<dynamic> implements WebSocketChannel {
  final _in = StreamController<dynamic>();
  final _out = StreamController<dynamic>();

  @override
  Future<void> get ready => Future.value();
  @override
  Stream<dynamic> get stream => _in.stream;
  @override
  late final WebSocketSink sink = _Sink(_out.sink);
  @override
  int? get closeCode => null;
  @override
  String? get closeReason => null;
  @override
  String? get protocol => null;
}

class _Sink implements WebSocketSink {
  _Sink(this._sink);

  final StreamSink<dynamic> _sink;

  @override
  void add(dynamic data) => _sink.add(data);
  @override
  void addError(Object error, [StackTrace? stackTrace]) {}
  @override
  Future<void> addStream(Stream<dynamic> stream) => _sink.addStream(stream);
  @override
  Future<void> close([int? closeCode, String? closeReason]) async {}
  @override
  Future<void> get done => _sink.done;
}

Position position(double latitude, {double accuracy = 7}) => Position(
  latitude: latitude,
  longitude: 100,
  timestamp: DateTime.now(),
  accuracy: accuracy,
  altitude: 0,
  altitudeAccuracy: 0,
  heading: 0,
  headingAccuracy: 0,
  speed: 0,
  speedAccuracy: 0,
);
