# flutter-map-tracker

Records where you walk, tells you when you arrive at a place, and lets others
follow you live on a map. Flutter, OpenStreetMap, no account and no API key.

```bash
flutter pub get
flutter run -d chrome
```

Needs Flutter 3.47 or newer. On a computer without GPS press *Demo walk* and then
*Start route*: somebody walks round the lake of Lumphini Park in Bangkok.

## Live sharing

Sharing needs the small relay from [bin/live_relay.dart](bin/live_relay.dart).
Start it, and tell the app where it is:

```bash
dart run bin/live_relay.dart 8090
flutter run -d chrome --dart-define=RELAY_URL=ws://localhost:8090
```

*Live* then gives you a link (in a browser) or a code (in the Android app). Whoever
has it sees your position until you press *Stop sharing*. The next time you share,
it is a different one.

There are no accounts behind this. The phone makes up a random key; the code is
its SHA-256, cut to 32 characters. The relay gives positions to everybody who
knows the code, and takes them only from the one who can show the key. It keeps
the last position in memory and writes nothing to disk. It forgets the position when
sharing ends, or ten minutes after it has lost the sender. If you stop without a
connection the relay does not hear of it, and followers see your last position for
those ten minutes.

The protocol is one WebSocket at `/api/v1/live/<code>`:

| From | Message | Meaning |
|---|---|---|
| sender | `{"key":"…"}` | the first message; the relay answers `{"ok":true}` or closes with 4003 |
| sender | `{"lat":13.73,"lng":100.54,"acc":6,"t":1766650000000}` | a position, `t` in milliseconds |
| sender | `{"end":true}` | sharing is over |
| relay | the last two, to the followers | |
| relay | `{"alive":true}` | every 20 s; after 45 s of silence the app connects again |

Put the relay behind a proxy with TLS before you use it outside your own network,
and use `wss://`.

## Which positions count

A phone that lies on a table still reports a new position every second, a few metres
beside the last one. Added up, that is a long walk. `FixFilter` in
[lib/tracking/fix_filter.dart](lib/tracking/fix_filter.dart) decides:

| Position | Verdict |
|---|---|
| accuracy worse than 50 m (usual for a computer that only knows its Wi-Fi), or older than the last one | dropped |
| further away than 250 km/h would allow | dropped, unless three in a row agree; then the earlier one was wrong and the route goes on from here |
| nearer than its own accuracy, at least 5 m | shown on the map, not counted |
| after more than 2 minutes without a signal | starts a new line; the gap is neither drawn nor counted |
| anything else | a step of the route |

Places work in a similar way: you have arrived when the whole circle of uncertainty is
inside, and left when all of it is outside. Standing on the edge gives no messages.

Every point is written to disk (Hive) as it arrives. If the app is killed during a
route, it offers to go on or to end the route at its last point.

## Tests

```bash
flutter analyze
flutter test
```

The live tests run the real relay with real connections on your computer: intruders
without the key, a relay that restarts, phones that vanish in the middle of a
message, more than fifty followers. The GPS is a fake, also for refused permissions and lost
signals, and the map tests have no tiles.

## Limits

- Tried in a browser, with the demo walk and with positions set by the test tool.
  The Android app was built but never ran on a phone. There is no iOS project.
- It tracks while the app is open. There is no background service, and arrival
  messages appear in the app only, not as notifications.
- You can drive through a small place without a message, when no position falls
  into it.
- The map needs a network. The tiles come from openstreetmap.org, which is fine for
  trying it out; for an app with users, choose a provider in `map_page.dart` that
  allows it ([tile usage policy](https://operations.osmfoundation.org/policies/tiles/)).
- One relay holds 1000 shares with 50 followers each. It does not limit how fast
  somebody connects, and it sees that a message is too long only after it has
  received all of it.
- Routes stay on the device where they were recorded.
