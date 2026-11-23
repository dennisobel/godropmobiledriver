import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:permission_handler/permission_handler.dart';

import '../config/app_config.dart';
import 'background_location_service.dart';
import 'firebase_notification_service.dart';
import 'location_health_monitor.dart';
import 'notification_service.dart';
import 'simple_communication_log_service.dart';
import 'truck_h3_service.dart';

/// Everything that used to run before the first frame, moved to just after it.
///
/// Before, `main()` waited for Firebase, FCM (including an HTTP request registering the push
/// token), a second push SDK, background-location setup and several permission dialogs before
/// drawing anything, so a slow network or a waiting dialog meant a blank screen. Now only what
/// the first screen truly needs (storage, for restoring the session, and the HTTP client) runs
/// first; the rest starts once the app is on screen, in parallel where it can.
class AppStartup {
  AppStartup._();

  static final Completer<void> _ready = Completer<void>();
  static bool _begun = false;
  static bool _locationAsked = false;

  /// Completes when the services that start after the first frame are up (or have failed).
  /// Await it before touching Firebase.
  static Future<void> get servicesReady => _ready.future;

  /// Call right after `runApp`: starts the deferred services once the first frame is drawn.
  static void begin(Stopwatch sinceMain) {
    if (_begun) return;
    _begun = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _log('first frame drawn', sinceMain);
      unawaited(_run(sinceMain));
    });
  }

  static Future<void> _run(Stopwatch sinceMain) async {
    try {
      await _step('Firebase', () async {
        try {
          await Firebase.initializeApp();
        } catch (e) {
          debugPrint('❌ Failed to initialize Firebase: $e (the app continues without push)');
        }
      });

      // Independent of each other: start together.
      await Future.wait([
        _step('Communication log', SimpleCommunicationLogService.init),
        _step('Local notifications', NotificationService.init),
        _step('Background location', BackgroundLocationService.initialize),
        if (AppConfig.enableH3Tracking) _step('H3 tracking', TruckH3Service.initialize),
      ]);

      // After the local notifications, whose tap handler it replaces.
      await _step('Firebase Cloud Messaging', () async {
        try {
          await FirebaseNotificationService.init();
        } catch (e) {
          debugPrint('⚠️ Failed to initialize Firebase Cloud Messaging: $e');
        }
      });

      LocationHealthMonitor.startMonitoring();
      _log('background services ready', sinceMain);
    } catch (e) {
      debugPrint('⚠️ Startup services failed: $e');
    } finally {
      if (!_ready.isCompleted) _ready.complete();
    }
  }

  /// Ask for location once, after the app is on screen and the driver is signed in, not before
  /// the first frame. "Always" is what background tracking during a trip needs. Camera and
  /// contacts are asked for where they are used.
  static Future<void> askForLocation() async {
    if (_locationAsked) return;
    _locationAsked = true;
    try {
      await Permission.locationWhenInUse.request();
      await Permission.locationAlways.request();
    } catch (e) {
      debugPrint('⚠️ Location permission request failed: $e');
    }
  }

  static Future<void> _step(String name, Future<void> Function() body) async {
    final watch = Stopwatch()..start();
    try {
      await body();
    } finally {
      if (kDebugMode) debugPrint('⏱️ startup: $name took ${watch.elapsedMilliseconds} ms');
    }
  }

  static void _log(String what, Stopwatch sinceMain) {
    if (kDebugMode) debugPrint('⏱️ startup: $what ${sinceMain.elapsedMilliseconds} ms after main()');
  }
}
