import 'dart:async';
import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

/// Starts the app with release-safe defaults. [body] is what `main` used to do; it runs inside
/// a zone, so `WidgetsFlutterBinding.ensureInitialized()` and `runApp` must both be in it.
///
/// - Release builds silence `print`. The app has hundreds of debug prints, many on the GPS and
///   socket paths that run every few seconds on a trip. In release they still built their
///   strings and wrote to the device log on every call: CPU and battery, and personal data
///   where any USB debugger can read it. Debug and profile builds keep every print.
/// - Errors nobody caught still reach the device log, through the root zone (not silenced).
/// - Outside debug, a widget that fails to build shows a short message instead of Flutter's
///   grey box. Debug keeps the red error screen.
void runGuarded(Future<void> Function() body, {bool silencePrints = kReleaseMode}) {
  runZonedGuarded<Future<void>>(
    () async {
      _installErrorHandlers();
      await body();
    },
    _report,
    zoneSpecification: silencePrints
        ? ZoneSpecification(print: (self, parent, zone, line) {})
        : null,
  );
}

void _report(Object error, StackTrace? stack) {
  Zone.root.print('Uncaught error: $error\n${stack ?? ''}');
}

void _installErrorHandlers() {
  if (kDebugMode) return;
  FlutterError.onError = (details) => _report(details.exception, details.stack);
  PlatformDispatcher.instance.onError = (error, stack) {
    _report(error, stack);
    return true;
  };
  ErrorWidget.builder = (details) => const _BuildErrorNotice();
}

class _BuildErrorNotice extends StatelessWidget {
  const _BuildErrorNotice();

  @override
  Widget build(BuildContext context) {
    return const Directionality(
      textDirection: TextDirection.ltr,
      child: Center(
        child: Padding(
          padding: EdgeInsets.all(16),
          child: Text(
            'Something went wrong showing this. Go back and try again.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 14, color: Color(0xFF6B7280)),
          ),
        ),
      ),
    );
  }
}
