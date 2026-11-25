import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:go_drop/core/app_guard.dart';

void main() {
  test('a silenced app prints nothing; an unsilenced one prints as before', () async {
    final printed = <String>[];
    await runZoned(
      () async {
        for (final silence in [true, false]) {
          final ran = Completer<void>();
          runGuarded(() async {
            print('silenced=$silence');
            ran.complete();
          }, silencePrints: silence);
          await ran.future;
        }
      },
      zoneSpecification: ZoneSpecification(
        print: (self, parent, zone, line) => printed.add(line),
      ),
    );
    expect(printed, ['silenced=false']);
  });
}
