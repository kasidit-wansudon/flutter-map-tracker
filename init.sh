#!/bin/bash
# init.sh — Scaffold Flutter map tracker project
set -e
echo "Scaffolding flutter-map-tracker..."
mkdir -p lib/features/map/bloc
mkdir -p lib/features/map/pages
mkdir -p lib/features/tracking/services
mkdir -p lib/features/routes/models
mkdir -p lib/features/geofence
mkdir -p lib/core/location
mkdir -p lib/core/websocket
mkdir -p test

cat > pubspec.yaml << 'EOF'
name: flutter_map_tracker
description: Flutter real-time location tracking app
version: 1.0.0+1
environment:
  sdk: ">=3.4.0 <4.0.0"
  flutter: ">=3.22.0"
dependencies:
  flutter:
    sdk: flutter
  google_maps_flutter: ^2.6.1
  geolocator: ^11.0.0
  flutter_bloc: ^8.1.6
  web_socket_channel: ^2.4.0
  hive_flutter: ^1.1.0
  dio: ^5.4.3
dev_dependencies:
  flutter_test:
    sdk: flutter
flutter:
  uses-material-design: true
EOF

cat > .gitignore << 'EOF'
.dart_tool/
build/
.flutter-plugins
android/app/google-services.json
ios/Runner/GoogleService-Info.plist
.env
EOF

echo "✅ flutter-map-tracker scaffold complete!"
