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
    'WhatsNewBanner renders Majeedi, Landscape, Pinch-to-Zoom, and Sarabun slides',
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

      // Slide 1: Mushaf Majeedi 15-Line
      expect(find.text('มีอะไรใหม่บ้าง'), findsOneWidget);
      expect(find.text('มะญีดี 15 บรรทัด'), findsOneWidget);
      expect(find.text('มุศหัฟมะญีดี 15 บรรทัด'), findsOneWidget);
      expect(find.text('ถัดไป'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('whats_new_next_button')));
      await tester.pumpAndSettle();
      expect(dismissedCount, 0);

      // Slide 2: Landscape Mode
      expect(find.text('โหมดแนวนอน'), findsOneWidget);
      expect(find.text('อ่านมุศหัฟแนวนอนเต็มตา'), findsOneWidget);
      expect(find.text('ถัดไป'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('whats_new_next_button')));
      await tester.pumpAndSettle();
      expect(dismissedCount, 0);

      // Slide 3: Pinch to Zoom
      expect(find.text('จีบนิ้วซูม'), findsOneWidget);
      expect(find.text('จีบนิ้วซูมหน้ามุศหัฟได้ 1×–3×'), findsOneWidget);
      expect(find.text('ถัดไป'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('whats_new_next_button')));
      await tester.pumpAndSettle();
      expect(dismissedCount, 0);

      // Slide 4: Sarabun Thai Reading Font
      expect(find.text('สารบรรณ (Sarabun)'), findsOneWidget);
      expect(find.text('ฟอนต์สารบรรณ (Sarabun)'), findsOneWidget);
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

      expect(find.text('Mushaf Majeedi · 15-Line'), findsOneWidget);
      expect(find.text('Majeedi 15-Line'), findsOneWidget);
      expect(find.text('Skip'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('whats_new_skip_button')));
      await tester.pump();
      expect(skippedCount, 1);
    },
  );
}
