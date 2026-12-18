import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:itvt_dev/tv/home_screen.dart';
import 'package:itvt_dev/services/api_service.dart';
import 'package:itvt_dev/config/locale.dart';
import 'package:itvt_dev/config/player_config.dart';
import 'package:itvt_dev/services/channels.dart';
import 'package:itvt_dev/services/deep_link.dart';
import 'package:itvt_dev/tv/pairing/pairing_manager.dart';

class TvApp extends StatefulWidget {
  const TvApp({super.key});

  @override
  State<TvApp> createState() => _TvAppState();
}

class _TvAppState extends State<TvApp> {
  static const _deepLinkChannel = MethodChannel('itvt/deep_link');
  final _navigatorKey = GlobalKey<NavigatorState>();

  @override
  void initState() {
    super.initState();
    PairingManager().setNavigatorKey(_navigatorKey);
    PairingManager().startServer();
    _checkInitialDeepLink();
    _deepLinkChannel.setMethodCallHandler((call) async {
      if (call.method == "onLink" && call.arguments is String) {
        _handleDeepLink(call.arguments as String);
      }
    });
  }

  Future<void> _checkInitialDeepLink() async {
    try {
      final link = await _deepLinkChannel.invokeMethod<String>('getInitialLink');
      if (link != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) => _handleDeepLink(link));
      }
    } catch (_) {}
  }

  String? _extractId(Uri parsed, String prefix) {
    if (parsed.scheme == 'itvt' && parsed.host == prefix) {
      return parsed.pathSegments.isNotEmpty ? parsed.pathSegments.first : null;
    }
    if (parsed.scheme == 'https' && parsed.host == 'app.itvt.xyz') {
      if (parsed.pathSegments.length >= 2 && parsed.pathSegments[0] == prefix) {
        return parsed.pathSegments[1];
      }
    }
    return null;
  }

  void _handleDeepLink(String uri) {
    final parsed = Uri.tryParse(uri);
    if (parsed == null) return;
    final navContext = _navigatorKey.currentContext;
    if (navContext == null) return;

    // itvt://open?path=/live/<slug>; other paths just leave the app on its home screen.
    if (parsed.scheme == 'itvt' && parsed.host == 'open') {
      final route = parseDeepLink(parsed);
      if (route is LiveRoute) _openLive(route.channel);
      return;
    }

    final vodId = _extractId(parsed, 'vod');
    if (vodId != null) {
      if (vodId.length == 10) {
        ApiService.getVod().then((data) {
          if (!mounted) return;
          final items = data['items'] as List;
          for (final item in items) {
            final id = item['id'] as String;
            if (id.startsWith(vodId.substring(0, 6)) && id.endsWith(vodId.substring(6))) {
              _navigatorKey.currentState?.push(MaterialPageRoute(builder: (_) => const HomeScreen()));
              return;
            }
          }
        });
      } else {
        ApiService.getVodDetail(vodId).then((item) {
          if (!mounted) return;
          _navigatorKey.currentState?.push(MaterialPageRoute(builder: (_) => const HomeScreen()));
        }).catchError((_) {});
      }
      return;
    }

    final chHash = _extractId(parsed, 'ch');
    if (chHash != null) {
      final slugMap = <String, String>{'demo': 'demo', 'itvt': 'itvt'};
      final slug = slugMap[chHash];
      if (slug != null) {
        final url = slug == 'demo' ? PlayerConfig.demoUrl : "https://video-itv.itvt.xyz/live/$slug/index.m3u8";
        Navigator.of(navContext).push(MaterialPageRoute(
          builder: (_) => HomeScreen(initialChannelUrl: url, initialChannelName: slug == 'demo' ? 'Demo' : 'iTVT'),
        ));
        return;
      }
      ApiService.getChannels().then((channels) {
        if (!mounted) return;
        for (final ch in channels) {
          final id = ch['id'] as String?;
          if (id != null && id.startsWith(chHash)) {
            _navigatorKey.currentState?.push(MaterialPageRoute(
              builder: (_) => HomeScreen(
                initialChannelUrl: streamUrlFor(ch),
                initialChannelName: ch['name'] ?? 'Channel',
              ),
            ));
            return;
          }
        }
      });
    }
  }

  Future<void> _openLive(String? channel) async {
    final channels = (await loadChannelList()).channels;
    if (!mounted) return;
    final wanted = channel?.toLowerCase();
    final ch = channels.firstWhere(
      (c) => [c['slug'], c['id'], c['name']].any((v) => v?.toString().toLowerCase() == wanted),
      orElse: () => channels.first,
    );
    _navigatorKey.currentState?.push(MaterialPageRoute(
      builder: (_) => HomeScreen(
        initialChannelUrl: ch['url'] as String,
        initialChannelName: (ch['name'] ?? 'iTVT').toString(),
      ),
    ));
  }

  @override
  void dispose() {
    PairingManager().stopServer();
    super.dispose();
  }

  static final _focusFrame = ButtonStyle(
    side: WidgetStateProperty.resolveWith(
      (states) => states.contains(WidgetState.focused) ? const BorderSide(color: Color(0xE6FFFFFF), width: 2.5) : null,
    ),
    shape: WidgetStatePropertyAll(RoundedRectangleBorder(borderRadius: BorderRadius.circular(8))),
    padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 14, vertical: 10)),
  );

  @override
  Widget build(BuildContext context) {
    return LocaleProvider(
      child: MaterialApp(
      navigatorKey: _navigatorKey,
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        scaffoldBackgroundColor: const Color(0xFF0F0F0F),
        colorScheme: const ColorScheme.dark(
          primary: Color(0xFFF1F1F1),
          secondary: Color(0xFF0A84FF),
          surface: Color(0xFF1C1C1E),
        ),
        // Focus highlight — transparent (Builder in TvFocusable handles it)
        focusColor: const Color(0x00000000),
        highlightColor: const Color(0x00000000),
        splashColor: const Color(0x00000000),
        hoverColor: const Color(0x00000000),
        useMaterial3: false,
        // Dialog buttons (Cancel, Save, Watch channel…) get the same focus frame as TvFocusable
        textButtonTheme: TextButtonThemeData(style: _focusFrame),
        elevatedButtonTheme: ElevatedButtonThemeData(style: _focusFrame),
        outlinedButtonTheme: OutlinedButtonThemeData(style: _focusFrame),
        filledButtonTheme: FilledButtonThemeData(style: _focusFrame),
      ),
      home: const HomeScreen(),
    ),
    );
  }
}
