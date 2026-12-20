import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:thai_quran_app/theme/app_theme.dart';
import 'package:thai_quran_app/widgets/whats_new_banner.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;

  test('shouldShowWhatsNewBanner only triggers once per release key', () async {
    SharedPreferences.setMockInitialValues({});

    expect(await shouldShowWhatsNewBanner(), isTrue);
    expect(await shouldShowWhatsNewBanner(), isFalse);
  });

  testWidgets(
    'WhatsNewBanner renders Audio Loop highlight slide and completes flow',
    (tester) async {
      var dismissedCount = 0;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: WhatsNewBanner(
              colors: AppThemeColors.teal(isDark: false),
              isThai: true,
              onDismiss: () => dismissedCount++,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('มีอะไรใหม่บ้าง'), findsOneWidget);
      expect(find.text('เล่นวนซ้ำ'), findsOneWidget);
      expect(find.text('เล่นต่อเนื่องรอบถัดไป'), findsOneWidget);
      expect(find.text('เล่นเสียงวนซ้ำและต่อเนื่องอัตโนมัติ'), findsOneWidget);
      expect(find.text('เริ่มใช้งาน'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('whats_new_next_button')));
      await tester.pump();
      expect(dismissedCount, 1);
    },
  );

  testWidgets(
    'WhatsNewBanner Skip button dismisses immediately and supports landscape',
    (tester) async {
      tester.view.physicalSize = const Size(840, 390);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      var skippedCount = 0;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: WhatsNewBanner(
              colors: AppThemeColors.teal(isDark: true),
              isThai: false,
              onDismiss: () => skippedCount++,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Smart Audio Loop Playback'), findsOneWidget);
      expect(find.text('Continue to next loop'), findsOneWidget);
      expect(find.text('Skip'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('whats_new_skip_button')));
      await tester.pump();
      expect(skippedCount, 1);
    },
  );
}
