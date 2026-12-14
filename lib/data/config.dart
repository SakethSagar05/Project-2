// Remote Config: planner_enabled, stale_minutes, seasonal_theme.
// Defaults keep the app fully usable offline or before the first fetch.
import 'dart:async';

import 'package:firebase_remote_config/firebase_remote_config.dart';
import 'package:flutter/foundation.dart';

import '../logic/logic.dart' as logic;

final _rc = FirebaseRemoteConfig.instance;

/// Bumps whenever new values are activated, so screens can rebuild live.
final configVersion = ValueNotifier<int>(0);

Future<void> initRemoteConfig() async {
  await _rc.setDefaults(const {
    'planner_enabled': true,
    'stale_minutes': logic.staleMinutes,
    'seasonal_theme': 'default',
  });
  await _rc.setConfigSettings(RemoteConfigSettings(
    fetchTimeout: const Duration(seconds: 8),
    minimumFetchInterval: const Duration(minutes: 1),
  ));
  // Do not block startup on the network.
  unawaited(_rc.fetchAndActivate().then<void>((_) {
    configVersion.value++;
  }).catchError((Object _) {}));
  // Real-time updates: publishing in the console changes the app within seconds.
  _rc.onConfigUpdated.listen((_) async {
    await _rc.activate();
    configVersion.value++;
  }, onError: (_) {});
}

bool get plannerEnabled => _rc.getBool('planner_enabled');

int get staleMinutesConfig {
  final v = _rc.getInt('stale_minutes');
  return v < 1 ? logic.staleMinutes : (v > 240 ? 240 : v);
}

String get seasonalTheme => _rc.getString('seasonal_theme');
