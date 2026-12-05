import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:go_drop/core/config/app_config.dart';

/// Settings > About shows AppConfig.appVersion; the store shows pubspec's version. They
/// drifted before (About said 1.0.0 on a 1.0.3 build).
void main() {
  test('the version shown in the app matches pubspec.yaml', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    final match =
        RegExp(r'^version:\s*([0-9]+\.[0-9]+\.[0-9]+)\+', multiLine: true).firstMatch(pubspec);
    expect(match, isNotNull, reason: 'pubspec.yaml has no version line');
    expect(AppConfig.appVersion, match!.group(1));
  });
}
