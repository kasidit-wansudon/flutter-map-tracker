# flutter-map-tracker

Flutter real-time location tracking app with Google Maps integration, route recording, geofencing, and live location sharing.

## Features
- Real-time GPS location tracking
- Google Maps / Mapbox display
- Route recording and history
- Geofence alerts
- Live location sharing between users
- Offline maps caching
- Background location tracking

## Tech Stack
- Flutter 3.22+ / Dart 3.4+
- google_maps_flutter ^2.6
- geolocator ^11.0
- flutter_background_geolocation
- web_socket_channel (live sharing)
- Hive (offline cache)

## Database Schema

```sql
CREATE TABLE locations (
  id         BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
  user_id    BIGINT UNSIGNED NOT NULL,
  latitude   DECIMAL(10,8) NOT NULL,
  longitude  DECIMAL(11,8) NOT NULL,
  accuracy   FLOAT,
  altitude   FLOAT,
  recorded_at TIMESTAMP NOT NULL,
  INDEX idx_user_time (user_id, recorded_at)
);

CREATE TABLE routes (
  id          BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
  user_id     BIGINT UNSIGNED NOT NULL,
  name        VARCHAR(255),
  distance_km DECIMAL(10,3),
  duration_s  INT,
  started_at  TIMESTAMP NOT NULL,
  ended_at    TIMESTAMP
);

CREATE TABLE geofences (
  id         BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
  user_id    BIGINT UNSIGNED NOT NULL,
  name       VARCHAR(100) NOT NULL,
  latitude   DECIMAL(10,8) NOT NULL,
  longitude  DECIMAL(11,8) NOT NULL,
  radius_m   INT NOT NULL DEFAULT 100,
  is_active  TINYINT(1) DEFAULT 1
);
```

## API Reference

| Method | Endpoint | Description |
|--------|----------|-------------|
| POST | /api/v1/locations | Record location point |
| GET  | /api/v1/locations/history | Get location history |
| POST | /api/v1/routes | Start new route |
| PUT  | /api/v1/routes/:id/end | End route |
| GET  | /api/v1/routes | List routes |
| POST | /api/v1/geofences | Create geofence |
| GET  | /api/v1/live/:userId | Get live location (WebSocket) |

## Quick Start
```bash
./init.sh
flutter pub get && flutter run
```
