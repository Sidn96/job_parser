import 'package:flutter/material.dart';
import 'package:web/web.dart' as web;

import 'app/app.dart';
import 'data/demo_data.dart';
import 'data/extension_api.dart';
import 'data/radar_repository.dart';
import 'platform/chrome_api.dart';
import 'platform/chrome_extension_api.dart';

void main() {
  final ExtensionApi api = hasChromeExtensionApis
      ? ChromeExtensionApi()
      : demoExtensionApi(
          openTab: (url) => web.window.open(url, '_blank', 'noopener'));
  runApp(JobRadarApp(repository: RadarRepository(api)));
  // Swap the native HTML skeleton for Flutter once it has painted.
  WidgetsBinding.instance.addPostFrameCallback((_) => removeSkeleton());
}
