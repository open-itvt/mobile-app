import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:media_kit/media_kit.dart';
import 'package:itvt_dev/config/locale.dart';
import 'package:itvt_dev/pages/channels_page.dart';
import 'package:itvt_dev/pages/epg_page.dart';
import 'package:itvt_dev/pages/vod_tab_page.dart';
import 'package:itvt_dev/pages/check_more_page.dart';
import 'package:itvt_dev/services/api_service.dart';
import 'package:itvt_dev/services/channels.dart';
import 'package:itvt_dev/services/deep_link.dart';
import 'package:itvt_dev/pages/subpage/media_kit_player_page.dart';
import 'package:itvt_dev/config/player_config.dart';

// add cast button overlay over cast window

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();
  runApp(const ItvtApp());
}

class ItvtApp extends StatefulWidget {
  const ItvtApp({super.key});

  @override
  State<ItvtApp> createState() => _ItvtAppState();
}

class _ItvtAppState extends State<ItvtApp> {
  static const _deepLinkChannel = MethodChannel('itvt/deep_link');
  final _navigatorKey = GlobalKey<NavigatorState>();

  int currentPageIndex = 0;

  final List<Widget> _pages = <Widget>[
    const ChannelsPage(),
    const EpgPage(),
    const VodTabPage(),
    const CheckMorePage(),
  ];

  @override
  void initState() {
    super.initState();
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
        WidgetsBinding.instance.addPostFrameCallback((_) {
          _handleDeepLink(link);
        });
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
    final navigator = Navigator.of(navContext);

    // iVOD: itvt://open?path=<site path>
    if (parsed.scheme == 'itvt' && parsed.host == 'open') {
      _handleOpenRoute(parseDeepLink(parsed), navigator);
      return;
    }

    final vodId = _extractId(parsed, 'vod');
    if (vodId != null) {
      _handleVodDeepLink(vodId, navigator);
      return;
    }

    final chHash = _extractId(parsed, 'ch');
    if (chHash != null) {
      _handleChannelDeepLink(chHash, navigator);
    }
  }

  void _openVodItem(Map<String, dynamic> item, String fullId, NavigatorState navigator) {
    final embedUrl = item['url'] as String?;
    if (embedUrl == null) return;
    final odyseeUrl = embedUrl.replaceFirst('/\$/', '/');
    navigator.popUntil((r) => r.isFirst); // or something already playing would be heard too
    navigator.push(
      MaterialPageRoute(
        builder: (context) => MediaKitPlayerPage(
          videoUrl: odyseeUrl,
          channelName: "VOD - ${item['title']}",
          vodEmbedUrl: embedUrl,
          vodId: fullId,
        ),
      ),
    );
  }

  void _showTab(int index, NavigatorState navigator, {String? vodQuery}) {
    navigator.popUntil((route) => route.isFirst);
    setState(() {
      if (vodQuery != null) {
        _pages[2] = VodTabPage(key: UniqueKey(), initialQuery: vodQuery);
      }
      currentPageIndex = index;
    });
  }

  Future<void> _handleOpenRoute(AppRoute route, NavigatorState navigator) async {
    switch (route) {
      case LiveRoute(:final channel):
        final channels = (await loadChannelList()).channels;
        if (!mounted) return;
        final wanted = channel?.toLowerCase();
        final ch = channels.firstWhere(
          (c) => [c['slug'], c['id'], c['name']].any((v) => v?.toString().toLowerCase() == wanted),
          orElse: () => channels.first,
        );
        navigator.push(
          MaterialPageRoute(
            builder: (context) => MediaKitPlayerPage(
              videoUrl: ch['url'] as String,
              channelName: (ch['name'] ?? 'iTVT').toString(),
            ),
          ),
        );
      case VodRoute():
        try {
          final items = (await ApiService.getVod())['items'] as List;
          if (!mounted) return;
          for (final item in items.cast<Map<String, dynamic>>()) {
            if (matchesVodRoute(route, '${item['title']}', '${item['name']}')) {
              _openVodItem(item, '${item['id']}', navigator);
              return;
            }
          }
        } catch (e) {
          debugPrint('Deep link VOD failed: $e');
          if (!mounted) return;
        }
        _showTab(2, navigator);
      case CategoryRoute():
        _showTab(2, navigator); // the app has no category screens
      case SearchRoute(:final query):
        _showTab(2, navigator, vodQuery: query);
      case DownloadRoute() || HomeRoute():
        _showTab(0, navigator);
    }
  }

  void _handleVodDeepLink(String raw, NavigatorState navigator) {
    if (raw.length == 10) {
      ApiService.getVod().then((data) {
        if (!mounted) return;
        final items = data['items'] as List;
        for (final item in items) {
          final id = item['id'] as String;
          if (id == raw) {
            _openVodItem(item, id, navigator);
            return;
          }
          if (id.startsWith(raw.substring(0, 6)) && id.endsWith(raw.substring(6))) {
            _openVodItem(item, id, navigator);
            return;
          }
        }
      });
    } else {
      ApiService.getVod().then((data) async {
        final listed = (data['items'] as List).cast<Map<String, dynamic>>().where((i) => i['id'] == raw).firstOrNull;
        final item = listed ?? await ApiService.getVodDetail(raw);
        if (!mounted) return;
        _openVodItem(item, raw, navigator);
      }).catchError((_) {});
    }
  }

  void _handleChannelDeepLink(String hash, NavigatorState navigator) {
    navigator.popUntil((r) => r.isFirst); // or a channel already playing would be heard too
    final slugMap = <String, String>{
      'demo': 'demo',
      'itvt': 'itvt',
    };

    final slug = slugMap[hash];
    if (slug != null) {
      final url = slug == 'demo'
          ? PlayerConfig.demoUrl
          : "https://video-itv.itvt.xyz/live/$slug/index.m3u8";
      navigator.push(
        MaterialPageRoute(
          builder: (context) => MediaKitPlayerPage(
            videoUrl: url,
            channelName: slug == 'demo' ? 'Demo' : 'iTVT',
          ),
        ),
      );
      return;
    }

    ApiService.getChannels().then((channels) {
      if (!mounted) return;
      for (final ch in channels) {
        final id = ch['id'] as String?;
        if (id != null && id.startsWith(hash)) {
          final channelUrl = streamUrlFor(ch);
          navigator.push(
            MaterialPageRoute(
              builder: (context) => MediaKitPlayerPage(
                videoUrl: channelUrl,
                channelName: ch['name'] ?? 'Channel',
              ),
            ),
          );
          return;
        }
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return LocaleProvider(
      child: MaterialApp(
      navigatorKey: _navigatorKey,
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        scaffoldBackgroundColor: Colors.black,
      ),
      home: Scaffold(
        body: SafeArea(
          child: OrientationBuilder(
            builder: (context, orientation) {
              return orientation == Orientation.landscape
                  ? _buildLandscapeLayout(context)
                  : _buildPortraitLayout(context);
            },
          ),
        ),
      ),
      ),
    );
  }

  Widget _buildPortraitLayout(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20.0, vertical: 10.0),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                "iTVT",
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 32,
                  fontWeight: FontWeight.bold,
                ),
              ),
              Row(
                children: [
                  _buildNavIcon(Icons.tv, 0, t(context, 'channels')),
                  const SizedBox(width: 20),
                  _buildNavIcon(Icons.menu_book_outlined, 1, t(context, 'tv_guide')),
                  const SizedBox(width: 20),
                  _buildNavIcon(Icons.video_library, 2, t(context, 'vod')),
                  const SizedBox(width: 20),
                  _buildNavIcon(Icons.more_vert, 3, t(context, 'other')),
                ],
              ),
            ],
          ),
        ),
        const Divider(color: Colors.white10, height: 1),
        Expanded(child: _pages[currentPageIndex]),
      ],
    );
  }

  Widget _buildLandscapeLayout(BuildContext context) {
    final leftItems = [
      _NavItem(t(context, 'channels'), Icons.tv, 0),
      _NavItem(t(context, 'tv_guide'), Icons.menu_book_outlined, 1),
    ];
    final rightItems = [
      _NavItem(t(context, 'vod'), Icons.video_library, 2),
      _NavItem(t(context, 'other'), Icons.more_vert, 3),
    ];

    Widget buildNavItem(_NavItem item) {
      final selected = currentPageIndex == item.index;
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: InkWell(
          onTap: () => setState(() => currentPageIndex = item.index),
          borderRadius: BorderRadius.circular(12),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            decoration: BoxDecoration(
              color: selected ? Colors.lightBlue.withValues(alpha: 0.2) : Colors.transparent,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(item.icon, color: selected ? Colors.lightBlue : Colors.grey, size: 24),
                const SizedBox(width: 8),
                Text(
                  item.label,
                  style: TextStyle(
                    color: selected ? Colors.lightBlue : Colors.grey,
                    fontSize: 15,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.normal,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Row(
            children: [
              ...leftItems.map(buildNavItem),
              const Spacer(),
              const Text("iTVT", style: TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.bold)),
              const Spacer(),
              ...rightItems.map(buildNavItem),
            ],
          ),
        ),
        const Divider(color: Colors.white10, height: 1),
        Expanded(child: _pages[currentPageIndex]),
      ],
    );
  }

  Widget _buildNavIcon(IconData icon, int index, String tooltip) {
    final isSelected = currentPageIndex == index;
    return IconButton(
      icon: Icon(
        icon,
        color: isSelected ? Colors.lightBlue : Colors.grey,
        size: 28,
      ),
      tooltip: tooltip,
      onPressed: () {
        setState(() {
          currentPageIndex = index;
        });
      },
    );
  }
}

class _NavItem {
  final String label;
  final IconData icon;
  final int index;
  _NavItem(this.label, this.icon, this.index);
}
