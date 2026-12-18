import 'package:itvt_dev/config/locale.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';
import 'package:itvt_dev/tv/app.dart';
import 'package:itvt_dev/config/player_config.dart';

// Note: Intro sound is now handled at the native Android level in MainActivity.kt
// for immediate playback upon app launch.

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();
  PlayerConfig.tvUseMediaKit = true;
  FocusManager.instance.highlightStrategy = FocusHighlightStrategy.alwaysTouch;
  runApp(const _SplashApp());
}

/// Native-feel splash screen shown while app initializes.
/// Shows "iTVT" on black background, then makes way for [TvApp].
///
/// TvApp replaces the splash app instead of being pushed inside it. With one MaterialApp nested in
/// another, dialogs open on the outer navigator while pop() closes screens of the inner one.
class _SplashApp extends StatefulWidget {
  const _SplashApp();

  @override
  State<_SplashApp> createState() => _SplashAppState();
}

class _SplashAppState extends State<_SplashApp> {
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    // Keep splash for a moment to sync with native transition
    Future.delayed(const Duration(milliseconds: 1500), () {
      if (mounted) setState(() => _ready = true);
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_ready) return const TvApp();
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        scaffoldBackgroundColor: const Color(0xFF000000),
      ),
      home: const _SplashScreen(),
    );
  }
}

class _SplashScreen extends StatelessWidget {
  const _SplashScreen();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF000000),
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'iTVT',
              style: TextStyle(
                color: Colors.white,
                fontSize: 80,
                fontWeight: FontWeight.bold,
                letterSpacing: 4,
              ),
            ),
            const SizedBox(height: 24),
            // no LocaleProvider yet on the splash screen, so read the saved language directly
            FutureBuilder<String>(
              future: getSavedLocale(),
              builder: (_, lang) => Text(
                lang.hasData ? tr('loading', locale: lang.data) : '',
                style: const TextStyle(
                  color: Color(0xFF666666),
                  fontSize: 24,
                  fontWeight: FontWeight.w300,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
