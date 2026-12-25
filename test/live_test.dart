import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_map_tracker/live/live.dart';
import 'package:flutter_map_tracker/tracking/fix.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import '../bin/live_relay.dart';
import 'fakes.dart';
import 'walk.dart';

/// These tests use the real relay and real connections, on this computer.
void main() {
  late LiveRelay relay;
  late Uri uri;
  final share = ShareKey();

  Future<void> startRelay({
    int port = 0,
    Duration keepFor = const Duration(minutes: 1),
    int maxShares = 1000,
  }) async {
    relay = await LiveRelay.start(
      InternetAddress.loopbackIPv4,
      port,
      keepFor: keepFor,
      maxShares: maxShares,
    );
    uri = Uri.parse('ws://127.0.0.1:${relay.port}/');
  }

  setUp(startRelay);
  tearDown(() => relay.close());

  LiveSender sender() {
    final it = LiveSender(uri, share);
    addTearDown(it.close);
    return it;
  }

  LiveFollower follower([String? code]) {
    final it = LiveFollower(uri, code ?? share.code);
    addTearDown(it.dispose);
    return it;
  }

  Future<WebSocket> raw([String? code]) async {
    final socket = await WebSocket.connect(
      '${uri}api/v1/live/${code ?? share.code}',
    );
    addTearDown(socket.close);
    return socket;
  }

  test('followers get the position, also those who come later', () async {
    final early = follower();
    await until(early.online, (online) => online);
    final from = sender()..send(at(1, north: 10));
    await until(early.position, (fix) => fix != null);
    from.send(at(2, north: 20));
    await until(early.position, (fix) => fix!.time == at(2).time);

    final late = follower();
    await until(late.position, (fix) => fix != null);
    expect(late.position.value!.point, at(2, north: 20).point);
    expect(late.position.value!.accuracy, 5);
  });

  test('positions wait until the relay has accepted the key', () async {
    var connections = 0;
    final from = LiveSender(
      uri,
      share,
      connect: (uri) {
        connections++;
        return WebSocketChannel.connect(uri);
      },
    );
    addTearDown(from.close);
    for (var i = 0; i < 20; i++) {
      from.send(at(i));
      await Future<void>.delayed(const Duration(milliseconds: 1));
    }
    final watching = follower();
    await until(watching.position, (fix) => fix?.time == at(19).time);
    expect(connections, 1, reason: 'the relay closed the first one');
  });

  test('stopping tells the followers and forgets the position', () async {
    final watching = follower();
    final from = sender()..send(at(1));
    await until(watching.position, (fix) => fix != null);
    from.stop();
    await until(watching.ended, (ended) => ended);
    expect(relay.shares, 0);

    final tooLate = follower();
    await until(tooLate.online, (online) => online);
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(tooLate.position.value, isNull);
  });

  test('the code is not enough to send', () async {
    final watching = follower();
    sender().send(at(1));
    await until(watching.position, (fix) => fix != null);
    for (final attempt in [
      jsonEncode(at(5, north: 5000)),
      '{"end":true}',
      jsonEncode({'key': share.code}),
      jsonEncode({'key': ''}),
      '[]',
      'x',
    ]) {
      final intruder = await raw();
      intruder.add(attempt);
      await intruder.drain<void>();
      expect(intruder.closeCode, 4003, reason: attempt);
    }
    expect(watching.position.value!.time, at(1).time);
    expect(watching.ended.value, isFalse);
  });

  test(
    'the sender can only send positions, and followers see nothing else',
    () async {
      Future<WebSocket> trusted() async =>
          (await raw())..add(jsonEncode({'key': share.key}));

      for (final wrong in [
        '{"lat":91,"lng":0,"acc":1,"t":1}',
        '{"lat":"1","lng":0,"acc":1,"t":1}',
        '{"lat":1,"lng":0,"acc":1e999,"t":1}', // infinite, not JSON again
        '{"lat":1,"lng":0,"acc":1,"t":1,"note":"${'x' * 600}"}',
      ]) {
        final socket = await trusted();
        socket.add(wrong);
        await socket.drain<void>();
        expect(socket.closeCode, 4000, reason: wrong);
      }
      final socket = await trusted();
      socket.add('{"lat":1.5,"lng":2,"acc":3,"t":4,"name":"secret"}');
      final seen = await (await raw()).firstWhere((m) => '$m'.contains('lat'));
      expect(jsonDecode('$seen'), {'lat': 1.5, 'lng': 2, 'acc': 3, 't': 4});
    },
  );

  test('both sides come back after the relay was restarted', () async {
    final watching = follower();
    final from = sender()..send(at(1));
    await until(watching.position, (fix) => fix != null);

    final port = relay.port;
    await relay.close();
    await until(from.online, (online) => !online);
    from
      ..send(at(2))
      ..send(at(3, north: 30)); // only the newest is worth sending later
    await startRelay(port: port);
    await until(watching.position, (fix) => fix!.time == at(3).time);
    expect(watching.position.value!.point, at(3, north: 30).point);
  });

  test('a second connection of the sender replaces the first', () async {
    final first = await raw();
    first.add(jsonEncode({'key': share.key}));
    final second = await raw();
    second.add(jsonEncode({'key': share.key}));
    await first.drain<void>();
    expect(first.closeCode, 4001);
    second.add(jsonEncode(at(9)));
    final watching = follower();
    await until(watching.position, (fix) => fix != null);
  });

  test('phones that vanish in the middle do not stop the relay', () async {
    for (var i = 0; i < 30; i++) {
      final socket = await raw();
      socket
        ..add(jsonEncode({'key': share.key}))
        ..add(jsonEncode(at(i)));
      unawaited(socket.close());
    }
    final watching = follower();
    sender().send(at(100));
    await until(watching.position, (fix) => fix?.time == at(100).time);
  });

  test('a full share still lets its sender in, but nobody else', () async {
    for (var i = 0; i < LiveRelay.maxFollowers; i++) {
      await raw();
    }
    final from = sender()..send(at(1));
    await until(from.online, (online) => online);

    final oneTooMany = await raw();
    await oneTooMany.drain<void>();
    expect(oneTooMany.closeCode, 4008);
    expect(from.online.value, isTrue);
  });

  test('a full relay refuses new shares and keeps the old ones', () async {
    await relay.close();
    await startRelay(maxShares: 1);
    final watching = follower();
    await until(watching.online, (online) => online);
    await expectLater(raw(ShareKey().code), throwsA(isA<WebSocketException>()));
    sender().send(at(1));
    await until(watching.position, (fix) => fix != null);
  });

  test('the position of a sender who vanished is forgotten in time', () async {
    await relay.close();
    await startRelay(keepFor: const Duration(milliseconds: 200));
    final watching = follower();
    final from = sender()..send(at(1));
    await until(watching.position, (fix) => fix != null);
    from.close(); // without saying that this was all
    await until(watching.ended, (ended) => ended);
    expect(relay.shares, 0);
  });

  test('somebody who stands still keeps sharing', () async {
    // A browser reports no position as long as nothing changes.
    await relay.close();
    await startRelay(keepFor: const Duration(milliseconds: 200));
    final watching = follower();
    final from = sender()..send(at(1));
    await until(watching.position, (fix) => fix != null);
    await Future<void>.delayed(const Duration(milliseconds: 500));
    expect(watching.ended.value, isFalse);
    from.send(at(2, north: 20));
    await until(watching.position, (fix) => fix!.time == at(2).time);
  });

  test('a sender who comes back in time goes on', () async {
    await relay.close();
    await startRelay(keepFor: const Duration(milliseconds: 400));
    final watching = follower();
    final first = sender()..send(at(1));
    await until(watching.position, (fix) => fix != null);
    first.close();
    await Future<void>.delayed(const Duration(milliseconds: 100));
    final second = sender();
    await until(second.online, (online) => online);
    await Future<void>.delayed(const Duration(milliseconds: 600));
    expect(watching.ended.value, isFalse);
    second.send(at(3));
    await until(watching.position, (fix) => fix!.time == at(3).time);
  });

  test(
    'a follower never goes back in time, and stays away after the end',
    () async {
      var connections = 0;
      final watching = LiveFollower(
        uri,
        share.code,
        connect: (uri) {
          connections++;
          return WebSocketChannel.connect(uri);
        },
      );
      addTearDown(watching.dispose);
      final from = sender()..send(at(5));
      await until(watching.position, (fix) => fix != null);
      from
        ..send(at(3, north: 90))
        ..stop();
      await until(watching.ended, (ended) => ended);
      expect(watching.position.value!.time, at(5).time);
      await Future<void>.delayed(const Duration(seconds: 2));
      expect(connections, 1);
    },
  );

  test('no other path answers', () async {
    final client = HttpClient();
    addTearDown(client.close);
    for (final path in ['', 'api/v1/live/abc', 'api/v1/live/${share.code}']) {
      final request = await client.getUrl(
        uri.replace(scheme: 'http', path: path),
      );
      expect((await request.close()).statusCode, 404, reason: path);
    }
  });

  test('silence for 45 seconds means a new connection, later and later', () {
    fakeAsync((async) {
      final starts = <int>[];
      final link = LiveFollower(
        uri,
        share.code,
        connect: (_) {
          starts.add(async.elapsed.inSeconds);
          return DeadChannel();
        },
      );
      async.elapse(const Duration(minutes: 10));
      final pauses = [
        for (var i = 1; i < starts.length; i++) starts[i] - starts[i - 1] - 45,
      ];
      for (final (i, expected) in [1, 2, 4, 8, 16, 30, 30].indexed) {
        expect(pauses[i], inInclusiveRange(expected, expected + 1));
      }
      link.dispose();
      final before = starts.length;
      async.elapse(const Duration(minutes: 10));
      expect(starts, hasLength(before));
    });
  });

  test('codes', () {
    final other = ShareKey();
    expect(other.code, isNot(share.code));
    expect(share.key, isNot(contains(share.code)));
    expect(parseCode(' ${share.code}\n'), share.code);
    expect(parseCode('https://x.test/map/?follow=${share.code}'), share.code);
    for (final wrong in [
      '',
      'https://x.test/',
      '${share.code}0',
      '../../admin',
    ]) {
      expect(parseCode(wrong), isNull, reason: wrong);
    }
  });

  test('a position from the network has to be a place on earth', () {
    expect(Fix.fromJson({'lat': 1, 'lng': 2, 'acc': 3, 't': 4})?.accuracy, 3);
    for (final wrong in [
      null,
      <String, Object>{},
      {'lat': 90.1, 'lng': 2, 'acc': 3, 't': 4},
      {'lat': 1, 'lng': -181, 'acc': 3, 't': 4},
      {'lat': double.nan, 'lng': 2, 'acc': 3, 't': 4},
      {'lat': 1, 'lng': 2, 'acc': -1, 't': 4},
      {'lat': 1, 'lng': 2, 'acc': 3, 't': 1 << 62},
    ]) {
      expect(Fix.fromJson(wrong), isNull, reason: '$wrong');
    }
  });
}
