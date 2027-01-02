// lib/main.dart
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:just_audio_background/just_audio_background.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:firebase_core/firebase_core.dart';
import 'firebase_options.dart';
import 'providers/ble_remote_provider.dart';
import 'providers/progress_provider.dart';
import 'providers/settings_provider.dart';
import 'providers/notes_provider.dart';
import 'providers/stats_provider.dart';
import 'providers/local_reading_provider.dart';
import 'providers/mushaf_reading_provider.dart';
import 'providers/supabase_provider.dart';
import 'providers/thai_text_protection_provider.dart';
import 'providers/translation_manager_provider.dart';
import 'providers/mushaf_audio_provider.dart';
import 'providers/recitation_tracker_provider.dart';
import 'data/quran_repository.dart';
import 'screens/welcome_screen.dart';
import 'theme/app_theme.dart';
import 'services/background_download_service.dart';
import 'services/remote_content_service.dart';
import 'services/footnote_service.dart';
import 'services/in_app_purchase_service.dart';
import 'services/tafsir_book_sync_service.dart';
import 'services/ibn_kathir_audio_controller.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final repository = QuranRepository();

  runApp(
    ThaiQuranBootstrap(
      repository: repository,
      initialization: _initializeAppServices(),
    ),
  );
}



Future<void> _initializeAppServices() async {
  final footnoteFuture = FootnoteService().init();
  await RemoteContentService.instance.cleanOnAppUpgrade();
  await Firebase.initializeApp(
    options: DefaultFirebaseOptions.currentPlatform,
  );
  await AppTheme.prewarmFonts();

  await Supabase.initialize(
    url: 'https://atouicznofujiwqavxer.supabase.co',
    publishableKey: 'sb_publishable_B0aJ8hFUQz2-PLS6_jBkkg_rZcQ4F5y',
  );

  await _initializeAudioBackground();
  await initializeDownloadService();
  InAppPurchaseService().initialize();
  await footnoteFuture;
}

Future<void> _initializeAudioBackground() async {
  try {
    await JustAudioBackground.init(
      androidNotificationChannelId: 'com.thaiquran.app.channel.audio',
      androidNotificationChannelName: 'Audio playback',
      androidNotificationIcon: 'drawable/ic_notification',
      androidNotificationOngoing: true,
    );
  } catch (error) {
    debugPrint('Unable to initialize audio background service: $error');
  }
}

class ThaiQuranBootstrap extends StatelessWidget {
  final QuranRepository repository;
  final Future<void> initialization;

  const ThaiQuranBootstrap({
    super.key,
    required this.repository,
    required this.initialization,
  });

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<void>(
      future: initialization,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const _StartupScreen();
        }

        if (snapshot.hasError) {
          return _StartupErrorScreen(error: snapshot.error);
        }

        return MultiProvider(
          providers: [
            Provider<QuranRepository>.value(value: repository),
            ChangeNotifierProvider(create: (_) => BleRemoteProvider()),
            ChangeNotifierProvider(create: (_) => SupabaseProvider()),
            ChangeNotifierProvider(create: (_) => ProgressProvider()),
            ChangeNotifierProvider(create: (_) => SettingsProvider()),
            ChangeNotifierProvider(create: (_) => TranslationManagerProvider()),
            ChangeNotifierProvider(create: (_) => LocalReadingProvider()),
            ChangeNotifierProvider(create: (_) => MushafReadingProvider()),
            ChangeNotifierProvider(create: (_) => NotesProvider()),
            ChangeNotifierProvider(create: (_) => StatsProvider()),
            ChangeNotifierProvider(create: (_) => ThaiTextProtectionProvider()),
            ChangeNotifierProxyProvider<SettingsProvider, MushafAudioProvider>(
              create: (_) => MushafAudioProvider(),
              update: (_, settings, audio) =>
                  (audio ?? MushafAudioProvider())
                    ..syncReciterFromSettings(settings.reciterId)
                    ..syncThaiTranslationFromSettings(
                      settings.playThaiTranslationAudio,
                    ),
            ),
            ChangeNotifierProvider(create: (_) => RecitationTrackerProvider()),
            ChangeNotifierProvider(create: (_) => TafsirBookSyncService()),
            ChangeNotifierProxyProvider<TafsirBookSyncService,
                IbnKathirAudioController>(
              create: (_) => IbnKathirAudioController(),
              update: (_, sync, audio) =>
                  (audio ?? IbnKathirAudioController())..attachSyncService(sync),
            ),
          ],
          child: ThaiQuranApp(repository: repository),
        );
      },
    );
  }
}

class _StartupScreen extends StatelessWidget {
  const _StartupScreen();

  @override
  Widget build(BuildContext context) {
    final theme = AppTheme.toThemeData(isDark: false);

    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: theme,
      home: AnnotatedRegion<SystemUiOverlayStyle>(
        value: AppTheme.statusBarOverlayStyle(isDark: false),
        child: const WelcomeSplashCanvas(),
      ),
    );
  }
}

class _StartupErrorScreen extends StatelessWidget {
  final Object? error;

  const _StartupErrorScreen({required this.error});

  @override
  Widget build(BuildContext context) {
    final theme = AppTheme.toThemeData(isDark: false);
    final colorScheme = theme.colorScheme;

    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: theme,
      home: Scaffold(
        backgroundColor: colorScheme.surface,
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.warning_amber_rounded,
                  size: 48,
                  color: colorScheme.primary,
                ),
                const SizedBox(height: 16),
                Text(
                  'Unable to start Thai Quran',
                  style: theme.textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 8),
                Text(
                  '$error',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class ThaiQuranApp extends StatelessWidget {
  final QuranRepository repository;
  const ThaiQuranApp({super.key, required this.repository});

  @override
  Widget build(BuildContext context) {
    return Consumer<SettingsProvider>(
      builder: (context, settings, child) {
        final applyThaiWordBreakLocale =
            settings.languageCode == 'th' ||
            settings.effectiveLanguageCode == 'th';
        return MaterialApp(
          title: 'Thai Quran',
          debugShowCheckedModeBanner: false,

          // Connects your live app settings state directly into the theme engine
          themeMode: settings.flutterThemeMode,

          // Natively builds your beautiful Material 3 styles using your custom palette and translation language typography
          theme: AppTheme.toThemeData(
            isDark: false,
            palette: settings.themeColor,
            languageCode: settings.effectiveLanguageCode,
            applyThaiWordBreakLocale: applyThaiWordBreakLocale,
          ),
          darkTheme: AppTheme.toThemeData(
            isDark: true,
            palette: settings.themeColor,
            languageCode: settings.effectiveLanguageCode,
            applyThaiWordBreakLocale: applyThaiWordBreakLocale,
          ),

          builder: (context, child) {
            final isDark = Theme.of(context).brightness == Brightness.dark;
            return AnnotatedRegion<SystemUiOverlayStyle>(
              value: AppTheme.statusBarOverlayStyle(isDark: isDark),
              child: child ?? const SizedBox.shrink(),
            );
          },

          home: WelcomeScreen(repository: repository),
        );
      },
    );
  }
}
