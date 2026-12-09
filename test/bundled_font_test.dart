import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('every weight of the app font loads from the bundled files', () async {
    // As in main.dart: a missing file fails instead of downloading.
    GoogleFonts.config.allowRuntimeFetching = false;
    addTearDown(() => GoogleFonts.config.allowRuntimeFetching = true);
    // The weights the app uses: 400–800 are bundled; 900 falls back to
    // ExtraBold (800), the font's heaviest.
    for (final weight in FontWeight.values.where((w) => w.value >= 400)) {
      GoogleFonts.plusJakartaSans(fontWeight: weight);
    }
    await GoogleFonts.pendingFonts();
  }, timeout: const Timeout(Duration(seconds: 30)));
}
