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
    'WhatsNewBanner renders 3 concise emerald slides and completes flow',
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

      // Slide 1: Toggle + Player graphic & headline
      expect(find.text('มีอะไรใหม่บ้าง'), findsOneWidget);
      expect(find.text('เสียงแปลไทย'), findsOneWidget);
      expect(find.text('เพิ่มเสียงอ่านความหมายภาษาไทย'), findsOneWidget);

      // Next -> Slide 2: Tafsir tab graphic & headline
      await tester.tap(find.byKey(const ValueKey('whats_new_next_button')));
      await tester.pumpAndSettle();
      expect(find.text('ตัฟซีรฉบับใคร่ครวญ'), findsOneWidget);
      expect(find.text('Tazkirul Quran'), findsOneWidget);

      // Next -> Slide 3: Qari graphic & headline
      await tester.tap(find.byKey(const ValueKey('whats_new_next_button')));
      await tester.pumpAndSettle();
      expect(find.text('ตัวเลือกนักอ่านเพิ่มขึ้น'), findsOneWidget);
      expect(find.text('Dr. Ayman Sowaid'), findsOneWidget);
      expect(find.textContaining('Dr. Ayman Rushdi Sowaid'), findsOneWidget);
      expect(find.text('เริ่มใช้งาน'), findsOneWidget);

      // Finish dismisses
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

      expect(find.text('Thai Translation Audio Added'), findsOneWidget);
      expect(find.text('Skip'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('whats_new_skip_button')));
      await tester.pump();
      expect(skippedCount, 1);
    },
  );
}
