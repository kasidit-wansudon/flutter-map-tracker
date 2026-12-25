import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import '../tracking/fix.dart';

typedef Connect = WebSocketChannel Function(Uri uri);

/// Whoever knows the key may send, whoever knows the code may watch. The code
/// is a hash of the key, so it does not give the key away, and the relay can
/// check the key without accounts and without storing anything.
class ShareKey {
  ShareKey() : key = _random();

  final String key;

  late final String code = codeOf(key);

  static String codeOf(String key) =>
      sha256.convert(utf8.encode(key)).toString().substring(0, 32);

  static String _random() {
    final random = Random.secure();
    return base64Url.encode([for (var i = 0; i < 24; i++) random.nextInt(256)]);
  }
}

final _codePattern = RegExp(r'^[0-9a-f]{32}$');

/// Takes the code out of what somebody pasted, a link or the bare code.
String? parseCode(String input) {
  final text = input.trim();
  final code = Uri.tryParse(text)?.queryParameters['follow'] ?? text;
  return _codePattern.hasMatch(code) ? code : null;
}

/// A connection that comes back by itself.
abstract class _LiveLink {
  _LiveLink(Uri relay, String code, this._connect)
    : _uri = relay.resolve('api/v1/live/$code');

  final Uri _uri;
  final Connect _connect;

  final online = ValueNotifier(false);

  WebSocketChannel? _channel;
  Timer? _retry, _watchdog;
  int _failures = 0;
  bool _closed = false;

  void onOpen(WebSocketSink sink) {}
  void onMessage(Object? json);

  /// Whether this message means that the connection can be used.
  bool isWelcome(Object? json);

  void _open() {
    if (_closed) return;
    final channel = _channel = _connect(_uri);
    // `ready` and the stream both report a failed connection.
    channel.ready.then((_) {
      if (_channel == channel) onOpen(channel.sink);
    }, onError: (_) {});
    channel.stream.listen(
      (data) {
        if (_channel != channel) return;
        _watch(channel);
        final Object? json;
        try {
          json = jsonDecode(data as String);
        } on FormatException {
          return; // not from our relay
        }
        if (isWelcome(json)) {
          _failures = 0;
          online.value = true;
        }
        onMessage(json);
      },
      onError: (_) {},
      onDone: () => _lost(channel),
    );
    _watch(channel);
  }

  /// A phone that changes from Wi-Fi to mobile data keeps a connection that is
  /// dead but does not say so. The relay speaks every 20 seconds; after 45 of
  /// silence it is gone.
  void _watch(WebSocketChannel channel) {
    _watchdog?.cancel();
    _watchdog = Timer(const Duration(seconds: 45), () {
      channel.sink.close();
      _lost(channel);
    });
  }

  void _lost(WebSocketChannel channel) {
    if (_channel != channel || _closed) return;
    _channel = null;
    _watchdog?.cancel();
    online.value = false;
    // 1, 2, 4 … 30 seconds, shifted a little so that the followers do not all
    // come back in the same moment after the relay was restarted.
    final seconds = min(30, 1 << min(_failures++, 5));
    final shift = Random().nextInt(500);
    _retry = Timer(Duration(seconds: seconds, milliseconds: shift), _open);
  }

  void close() {
    if (_closed) return;
    _closed = true;
    _retry?.cancel();
    _watchdog?.cancel();
    _channel?.sink.close();
    _channel = null;
    online.dispose();
  }
}

/// Sends the own position. Without a connection only the newest one is kept:
/// followers want to know where somebody is, not where he was.
class LiveSender extends _LiveLink {
  LiveSender(
    Uri relay,
    this.share, {
    Connect connect = WebSocketChannel.connect,
  }) : super(relay, share.code, connect) {
    _open();
  }

  final ShareKey share;
  Fix? _newest;

  @override
  void onOpen(WebSocketSink sink) => sink.add(jsonEncode({'key': share.key}));

  /// Before the relay has checked the key it takes no positions.
  @override
  bool isWelcome(Object? json) => json is Map && json['ok'] == true;

  @override
  void onMessage(Object? json) {
    if (!isWelcome(json)) return;
    if (_newest case final fix?) _channel?.sink.add(jsonEncode(fix));
  }

  void send(Fix fix) {
    _newest = fix;
    if (online.value) _channel?.sink.add(jsonEncode(fix));
  }

  /// Tells the followers that this was all, then closes.
  void stop() {
    if (online.value) _channel?.sink.add('{"end":true}');
    close();
  }
}

/// Watches somebody else's position.
class LiveFollower extends _LiveLink {
  LiveFollower(
    Uri relay,
    this.code, {
    Connect connect = WebSocketChannel.connect,
  }) : super(relay, code, connect) {
    _open();
  }

  final String code;
  final position = ValueNotifier<Fix?>(null);
  final ended = ValueNotifier(false);

  @override
  bool isWelcome(Object? json) => true;

  @override
  void onMessage(Object? json) {
    if (json case {'end': true}) {
      ended.value = true;
      _closed = true; // nothing more will come, do not connect again
      _watchdog?.cancel();
      _channel?.sink.close();
    } else if (Fix.fromJson(json) case final fix?) {
      // After a new connection the relay repeats its last position.
      final known = position.value;
      if (known == null || fix.time.isAfter(known.time)) position.value = fix;
    }
  }

  void dispose() {
    _closed ? online.dispose() : close();
    position.dispose();
    ended.dispose();
  }
}
