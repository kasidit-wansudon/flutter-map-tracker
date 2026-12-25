/// The relay for live sharing: passes positions from one sender to many
/// followers. It keeps the last position of each share in memory and writes
/// nothing down.
///
///     dart run bin/live_relay.dart 8090
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

Future<void> main(List<String> args) async {
  final port = args.isEmpty ? 8080 : int.parse(args.first);
  final relay = await LiveRelay.start(InternetAddress.anyIPv4, port);
  stdout.writeln('Relay on port ${relay.port}');
}

class _Share {
  WebSocket? sender;
  String? last;
  final followers = <WebSocket>{};
  Timer? expiry;
}

class LiveRelay {
  LiveRelay._(this._server, this.keepFor, this.maxShares) {
    _server.listen(_accept);
    // Browsers cannot see pings, so there is a message as well: silence means
    // that the connection is dead.
    _heartbeat = Timer.periodic(const Duration(seconds: 20), (_) {
      for (final share in _shares.values) {
        for (final socket in [...share.followers, ?share.sender]) {
          _send(socket, _alive);
        }
      }
    });
  }

  static Future<LiveRelay> start(
    InternetAddress address,
    int port, {
    Duration keepFor = const Duration(minutes: 10),
    int maxShares = 1000,
  }) async =>
      LiveRelay._(await HttpServer.bind(address, port), keepFor, maxShares);

  static const _alive = '{"alive":true}';
  static const maxFollowers = 50, maxMessage = 512;

  static final _path = RegExp(r'^/api/v1/live/([0-9a-f]{32})$');

  final HttpServer _server;
  final int maxShares;

  /// How long a share lives without its sender. He may be in a tunnel.
  final Duration keepFor;
  final _shares = <String, _Share>{};
  late final Timer _heartbeat;

  int get port => _server.port;
  int get shares => _shares.length;

  Future<void> close() async {
    _heartbeat.cancel();
    for (final share in _shares.values) {
      share.expiry?.cancel();
      for (final socket in [...share.followers, ?share.sender]) {
        unawaited(socket.close(WebSocketStatus.goingAway));
      }
    }
    _shares.clear();
    await _server.close(force: true);
  }

  Future<void> _accept(HttpRequest request) async {
    final code = _path.firstMatch(request.uri.path)?[1];
    if (code == null || !WebSocketTransformer.isUpgradeRequest(request)) {
      request.response.statusCode = HttpStatus.notFound;
      return request.response.close();
    }
    if (!_shares.containsKey(code) && _shares.length >= maxShares) {
      request.response.statusCode = HttpStatus.serviceUnavailable;
      return request.response.close();
    }
    final WebSocket socket;
    try {
      // Not compressed: a small message could unpack to a huge one.
      socket = await WebSocketTransformer.upgrade(
        request,
        compression: CompressionOptions.compressionOff,
      );
    } on Object {
      return;
    }
    // Finds dead connections: phones leave without saying goodbye.
    socket.pingInterval = const Duration(seconds: 20);

    // Everybody starts as a follower. The key turns one into the sender.
    final share = _shares.putIfAbsent(code, _Share.new);
    _send(socket, _alive);
    if (share.followers.length < maxFollowers) {
      share.followers.add(socket);
    } else {
      // Full, but this could be the sender coming back. He shows his key at
      // once.
      Timer(const Duration(seconds: 5), () {
        if (share.sender != socket) socket.close(4008, 'too many followers');
      });
    }
    if (share.last case final last?) _send(socket, last);
    socket.listen(
      (message) => _message(code, share, socket, message),
      onDone: () => _left(code, share, socket),
      onError: (_) {},
      cancelOnError: true,
    );
  }

  void _message(String code, _Share share, WebSocket socket, Object? message) {
    final json = message is String && message.length <= maxMessage
        ? _decode(message)
        : null;
    if (share.sender != socket) {
      final key = json?['key'];
      if (key is! String || !_opens(key, code)) {
        socket.close(4003, 'wrong key');
        share.followers.remove(socket);
        return;
      }
      // The same phone after it changed networks. Its old connection may look
      // alive for a while.
      share.sender?.close(4001, 'replaced');
      share.sender = socket;
      share.expiry?.cancel();
      share.followers.remove(socket);
      _send(socket, '{"ok":true}');
      return;
    }
    if (json?['end'] == true) {
      _end(code, share);
    } else if (_position(json) case final position?) {
      share.last = position;
      for (final follower in share.followers) {
        _send(follower, position);
      }
    } else {
      socket.close(4000, 'not a position');
    }
  }

  void _left(String code, _Share share, WebSocket socket) {
    share.followers.remove(socket);
    if (_shares[code] != share) return; // it has ended
    if (share.sender == socket) {
      share.sender = null;
      share.expiry = Timer(keepFor, () => _end(code, share));
    }
    if (share.sender == null && share.last == null && share.followers.isEmpty) {
      share.expiry?.cancel();
      _shares.remove(code);
    }
  }

  void _end(String code, _Share share) {
    share.expiry?.cancel();
    if (_shares[code] == share) _shares.remove(code);
    for (final follower in share.followers.toList()) {
      _send(follower, '{"end":true}');
      follower.close();
    }
    share.sender?.close();
  }

  /// A socket may be closed before its `onDone` says so. That must not end the
  /// relay for everybody.
  static void _send(WebSocket socket, String message) {
    try {
      socket.add(message);
    } on StateError {
      // `onDone` cleans up
    }
  }

  static bool _opens(String key, String code) =>
      '${sha256.convert(utf8.encode(key))}'.startsWith(code);

  static Map<String, Object?>? _decode(String message) {
    try {
      final json = jsonDecode(message);
      return json is Map<String, Object?> ? json : null;
    } on FormatException {
      return null;
    }
  }

  /// Written anew, so that followers get these four numbers and nothing else.
  static String? _position(Map<String, Object?>? json) => switch (json) {
    {
      'lat': final num lat,
      'lng': final num lng,
      'acc': final num acc,
      't': final int t,
    }
        // `1e999` is valid JSON, but infinity cannot be written again.
        when lat.abs() <= 90 && lng.abs() <= 180 && acc >= 0 && acc.isFinite =>
      jsonEncode({'lat': lat, 'lng': lng, 'acc': acc, 't': t}),
    _ => null,
  };
}
