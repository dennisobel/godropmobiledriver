import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

/// Poppins ships inside the app (assets/google_fonts/), so text never waits on a download and
/// still looks right offline.
void main() {
  const files = [
    'Poppins-Light.ttf', // 300
    'Poppins-Regular.ttf', // 400
    'Poppins-Italic.ttf', // 400 italic
    'Poppins-Medium.ttf', // 500
    'Poppins-SemiBold.ttf', // 600
    'Poppins-Bold.ttf', // 700
  ];

  testWidgets('the Poppins files are declared in the app bundle', (tester) async {
    final manifest = await AssetManifest.loadFromAssetBundle(rootBundle);
    final assets = manifest.listAssets();
    for (final file in files) {
      expect(assets, contains('assets/google_fonts/$file'), reason: '$file is not bundled');
    }
  });

  testWidgets('every weight the app uses loads from the bundle with downloads switched off', (tester) async {
    GoogleFonts.config.allowRuntimeFetching = false;
    addTearDown(() => GoogleFonts.config.allowRuntimeFetching = true);

    // pendingFonts completes when the fonts are loaded, and throws when one cannot be found.
    await tester.runAsync(() => GoogleFonts.pendingFonts([
          GoogleFonts.poppins(fontWeight: FontWeight.w300),
          GoogleFonts.poppins(),
          GoogleFonts.poppins(fontStyle: FontStyle.italic),
          GoogleFonts.poppins(fontWeight: FontWeight.w500),
          GoogleFonts.poppins(fontWeight: FontWeight.w600),
          GoogleFonts.poppins(fontWeight: FontWeight.w700),
        ]));
  });
}
