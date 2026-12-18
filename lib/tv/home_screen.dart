import 'dart:async';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:itvt_dev/tv/theme.dart';
import 'package:itvt_dev/tv/channel_grid.dart';
import 'package:itvt_dev/tv/epg_screen.dart';
import 'package:itvt_dev/tv/player_screen.dart';
import 'package:itvt_dev/tv/multiview_screen.dart';
import 'package:itvt_dev/tv/widgets/tv_focusable.dart';
import 'package:itvt_dev/tv/pairing/pairing_manager.dart';
import 'package:itvt_dev/tv/widgets/vod_web_player.dart';
import 'package:itvt_dev/config/locale.dart';
import 'package:itvt_dev/widgets/language_picker.dart';
import 'package:itvt_dev/services/api_service.dart';
import 'package:itvt_dev/config/player_config.dart';
import 'package:itvt_dev/widgets/load_error_view.dart';
import 'package:itvt_dev/player/odysee_launch.dart';
import 'package:itvt_dev/tv/settings_screens.dart';
import 'package:itvt_dev/services/channels.dart';
import 'package:itvt_dev/services/local_vod.dart';

class HomeScreen extends StatefulWidget {
  final String? initialChannelUrl;
  final String? initialChannelName;
  const HomeScreen({super.key, this.initialChannelUrl, this.initialChannelName});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _selectedTab = 0;
  int _focusedSidebarIndex = -1;
  late Future<Map<String, dynamic>> _vodFuture;
  int? _vodYear;
  int? _vodMonth;
  late Future<List<dynamic>> _channelsHomeFuture;
  bool _isPaired = false;
  String? _pairedDeviceName;
  String _currentLocaleName = 'English';
  String _currentLocaleCode = 'pl';

  static const _navIcons = [
    (Icons.home_outlined, Icons.home),
    (Icons.live_tv_outlined, Icons.live_tv),
    (Icons.video_library_outlined, Icons.video_library),
    (Icons.tv_outlined, Icons.tv),
    (Icons.grid_view_outlined, Icons.grid_view),
  ];

  String _navLabel(int idx) {
    switch (idx) {
      case 0: return t(context, 'home');
      case 1: return t(context, 'live_tv');
      case 2: return t(context, 'vod');
      case 3: return t(context, 'tv_guide');
      case 4: return t(context, 'multiview');
      default: return '';
    }
  }

  @override
  void initState() {
    super.initState();
    _vodFuture = ApiService.getVod();
    _channelsHomeFuture = ApiService.getChannels();
    _checkPairing();
    getSavedLocale().then((code) {
      if (mounted) setState(() {
        _currentLocaleCode = code;
        _currentLocaleName = localeNames[code] ?? 'English';
      });
    });
    PairingManager().server.pairingStream.listen((paired) {
      if (mounted) {
        setState(() {
          _isPaired = paired;
        });
        if (paired) _checkPairing();
      }
    });
    PairingManager().setOpenUrlHandler((url, name, claimId, startAt) {
      if (!mounted) return;
      // whatever is playing now makes room, or both would be heard
      final home = ModalRoute.of(context);
      Navigator.of(context).popUntil((r) => r == home || r.isFirst);
      if (isVodUrl(url)) {
        _openVod(url, name, claimId, startAt);
      } else {
        _openPlayer(url, name);
      }
    });
    if (widget.initialChannelUrl != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _openPlayer(widget.initialChannelUrl!, widget.initialChannelName ?? t(context, 'channel_fallback'));
      });
    }
  }

  void _openPlayer(String url, String name) {
    Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => PlayerScreen(videoUrl: url, channelName: name),
    ));
  }

  void _openVod(String url, String name, String? claimId, [Duration? startAt]) {
    final native = PlayerConfig.tvUseMediaKit && isVodUrl(url);
    Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => native
          ? OdyseeVodPlayer(pageUrl: url, title: name, claimId: claimId, isTv: true, startAt: startAt)
          : VodWebPlayer(embedUrl: url, title: name),
    ));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Row(children: [
        _sidebar(),
        Expanded(child: _right()),
      ]),
    );
  }

  // ─── LEWY PANEL — YT TV STYLE ──────────────────────────

  Widget _sidebar() {
    return Container(
      width: 170,
      color: const Color(0xFF000000),
      child: Column(children: [
        const SizedBox(height: 18),
        _logo(),
        const SizedBox(height: 24),
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 7),
            child: Column(
              children: List.generate(_navIcons.length, (i) => _navItem(i, _navIcons[i].$1, _navIcons[i].$2, _navLabel(i))),
            ),
          ),
        ),
        _navItem(5, Icons.settings_outlined, Icons.settings, t(context, 'settings')),
        const SizedBox(height: 18),
      ]),
    );
  }

  Widget _logo() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 0, 14, 0),
      child: Row(children: [
        Container(
          width: 21, height: 21,
          decoration: BoxDecoration(
            color: const Color(0xFFFFFFFF),
            borderRadius: BorderRadius.circular(5),
          ),
          child: const Center(
            child: Icon(Icons.play_arrow_rounded,
                color: Colors.black, size: 14),
          ),
        ),
        const SizedBox(width: 8),
        const Text('iTVT', style: TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.bold)),
        const Spacer(),
        const Icon(Icons.notifications_outlined, color: Color(0xFFAAAAAA), size: 17),
      ]),
    );
  }

  Widget _navItem(int idx, IconData iconO, IconData iconF, String label) {
    final sel = _selectedTab == idx;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: TvFocusable(
        autofocus: idx == 0,
        onTap: () => setState(() => _selectedTab = idx),
        onFocusChange: (focused) {
          if (focused) setState(() => _focusedSidebarIndex = idx);
        },
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 9),
          decoration: BoxDecoration(
            color: sel ? const Color(0xFFF1F1F1) : Colors.transparent,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Row(children: [
            Icon(sel ? iconF : iconO,
                color: sel ? Colors.black : const Color(0xFFAAAAAA),
                size: 17),
            const SizedBox(width: 12),
            Text(label, style: TextStyle(
              color: sel ? Colors.black : const Color(0xFFAAAAAA),
              fontSize: 12,
              fontWeight: sel ? FontWeight.w600 : FontWeight.normal,
            )),
          ]),
        ),
      ),
    );
  }

  // ─── PRAWY PANEL ───────────────────────────────────────

  Widget _right() {
    return FocusTraversalGroup(
      child: Column(children: [
        _topBar(),
        Expanded(child: _page()),
      ]),
    );
  }

  void _showSearchDialog() {
    final searchController = TextEditingController();
    Timer? debounce;
    Future<Map<String, List<dynamic>>>? results;
    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) {
          return Dialog(
            backgroundColor: Colors.transparent,
            insetPadding: const EdgeInsets.symmetric(horizontal: 50, vertical: 30),
            child: Container(
              width: 600,
              decoration: BoxDecoration(
                color: TvTheme.sidebarBg,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: Colors.white10),
              ),
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.all(20),
                    child: Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: searchController,
                            autofocus: true,
                            style: const TextStyle(color: Colors.white, fontSize: 18),
                            decoration: InputDecoration(
                              hintText: t(context, 'search_hint'),
                              hintStyle: const TextStyle(color: Colors.white38),
                              prefixIcon: Icon(Icons.search, color: TvTheme.accent),
                              filled: true,
                              fillColor: TvTheme.searchBg,
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(30),
                                borderSide: BorderSide.none,
                              ),
                            ),
                            onChanged: (val) {
                              debounce?.cancel();
                              debounce = Timer(const Duration(milliseconds: 400), () {
                                if (!context.mounted) return;
                                // a block body: setState must not get the Future back
                                setDialogState(() {
                                  results = val.trim().isEmpty ? null : _performSearch(val.trim());
                                });
                              });
                            },
                          ),
                        ),
                        const SizedBox(width: 15),
                        TvFocusable(
                          onTap: () => Navigator.pop(ctx),
                          child: const Padding(
                            padding: EdgeInsets.all(10.0),
                            child: Icon(Icons.close, color: Colors.white, size: 28),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Divider(color: Colors.white10, height: 1),
                  Expanded(
                    child: results == null
                        ? Center(
                            child: Text(t(context, 'search_placeholder'),
                                style: const TextStyle(color: Colors.white38, fontSize: 16)),
                          )
                        : FutureBuilder<Map<String, List<dynamic>>>(
                            future: results,
                            builder: (context, snap) {
                              if (!snap.hasData && snap.connectionState == ConnectionState.waiting) {
                                return Center(child: CircularProgressIndicator(color: TvTheme.accent));
                              }
                              final channels = snap.data?['channels'] ?? [];
                              final vods = snap.data?['vods'] ?? [];

                              if (channels.isEmpty && vods.isEmpty) {
                                return Center(
                                    child: Text(t(context, 'no_results'),
                                        style: const TextStyle(color: Colors.white38, fontSize: 16)));
                              }

                              return ListView(
                                padding: const EdgeInsets.all(20),
                                children: [
                                  if (channels.isNotEmpty) ...[
                                    Text(t(context, 'channels_list').toUpperCase(),
                                        style: TextStyle(color: TvTheme.accent, fontWeight: FontWeight.bold, fontSize: 12)),
                                    const SizedBox(height: 10),
                                    ...channels.map((ch) => _searchResultItem(
                                          title: ch['name'] ?? t(context, 'channel_fallback'),
                                          subtitle: t(context, 'live_stream'),
                                          icon: Icons.live_tv,
                                          onTap: () {
                                            Navigator.pop(ctx);
                                            _openPlayer(_channelUrl(ch) ?? PlayerConfig.demoUrl, ch['name'] ?? t(context, 'channel_fallback'));
                                          },
                                        )),
                                    const SizedBox(height: 20),
                                  ],
                                  if (vods.isNotEmpty) ...[
                                    Text(t(context, 'vod_content'),
                                        style: TextStyle(color: TvTheme.accent, fontWeight: FontWeight.bold, fontSize: 12)),
                                    const SizedBox(height: 10),
                                    ...vods.map((v) => _searchResultItem(
                                          title: v['title'] ?? t(context, 'vod'),
                                          subtitle: t(context, 'video_on_demand'),
                                          icon: Icons.video_library,
                                          onTap: () {
                                            Navigator.pop(ctx);
                                            _openVod(v['url'] ?? '', v['title'] ?? t(context, 'vod'), v['id'] as String?);
                                          },
                                        )),
                                  ],
                                ],
                              );
                            },
                          ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    ).then((_) => debounce?.cancel());
  }

  Future<Map<String, List<dynamic>>> _performSearch(String query) async {
    final q = query.toLowerCase();
    
    // Search channels
    final allChannels = await ApiService.getChannels();
    final filteredChannels = allChannels.where((ch) {
      final name = (ch['name'] ?? '').toString().toLowerCase();
      return name.contains(q);
    }).toList();

    // Search VOD
    final vodData = await ApiService.getVod(query: query);
    final filteredVods = (vodData['items'] as List? ?? []);

    return {
      'channels': filteredChannels,
      'vods': filteredVods,
    };
  }

  Widget _searchResultItem({required String title, required String subtitle, required IconData icon, required VoidCallback onTap}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: TvFocusable(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.05),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Row(
            children: [
              Icon(icon, color: Colors.white70, size: 20),
              const SizedBox(width: 15),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w500)),
                    Text(subtitle, style: const TextStyle(color: Colors.white38, fontSize: 11)),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right, color: Colors.white24),
            ],
          ),
        ),
      ),
    );
  }

  Widget _topBar() {
    return Container(
      padding: const EdgeInsets.fromLTRB(24, 13, 24, 10),
      child: Row(children: [
        TvFocusable(
          onTap: _showSearchDialog,
          child: Container(
            width: 234, height: 31,
            decoration: BoxDecoration(
              color: const Color(0xFF222222),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Row(children: [
              const SizedBox(width: 10),
              const Icon(Icons.search, color: Color(0xFFAAAAAA), size: 14),
              const SizedBox(width: 7),
              Text(t(context, 'search_hint'),
                  style: const TextStyle(color: Color(0xFFAAAAAA), fontSize: 10)),
            ]),
          ),
        ),
        if (_selectedTab == 2)
          Expanded(child: _vodFilters())
        else
          const Spacer(),
        TvFocusable(
          onTap: () { /* TODO: profile */ },
          child: Container(
            width: 26, height: 26,
            decoration: const BoxDecoration(
              color: Color(0xFF0A84FF), shape: BoxShape.circle),
            child: Center(child: Text(t(context, 'profile_initial'),
                style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.bold))),
          ),
        ),
      ]),
    );
  }

  static DateTime? _releaseDate(Map item) {
    final ts = int.tryParse('${item['releaseTime']}');
    return ts == null ? null : DateTime.fromMillisecondsSinceEpoch(ts * 1000);
  }

  Widget _vodFilters() {
    return FutureBuilder<Map<String, dynamic>>(
      future: _vodFuture,
      builder: (ctx, snap) {
        final dates = ((snap.data?['items'] as List?) ?? [])
            .map((i) => _releaseDate(i as Map))
            .whereType<DateTime>()
            .toList();
        final years = {for (final d in dates) d.year}.toList()..sort((a, b) => b.compareTo(a));
        final months = {
          for (final d in dates)
            if (d.year == _vodYear) d.month
        }.toList()
          ..sort();
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.only(left: 10),
          child: Row(children: [
            _vodChip(t(context, 'all'), _vodYear == null, () {
              _vodYear = null;
              _vodMonth = null;
            }),
            for (final y in years)
              _vodChip('$y', _vodYear == y, () {
                _vodYear = y;
                _vodMonth = null;
              }),
            for (final m in months)
              _vodChip(t(context, 'month_$m'), _vodMonth == m, () {
                _vodMonth = _vodMonth == m ? null : m;
              }),
          ]),
        );
      },
    );
  }

  Widget _vodChip(String label, bool selected, VoidCallback select) {
    return Padding(
      padding: const EdgeInsets.only(left: 6),
      child: TvFocusable(
        onTap: () => setState(select),
        child: Container(
          height: 26,
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          decoration: BoxDecoration(
            color: selected ? const Color(0xFF0A84FF) : const Color(0xFF222222),
            borderRadius: BorderRadius.circular(16),
          ),
          child: Text(label, style: const TextStyle(color: Colors.white, fontSize: 10)),
        ),
      ),
    );
  }

  Widget _page() {
    switch (_selectedTab) {
      case 0: return _home();
      case 1: return ChannelGrid(onChannelTap: _openPlayer);
      case 2: return _vod();
      case 3: return EpgScreen(onChannelTap: _openPlayer);
      case 4: return const MultiviewScreen();
      case 5: return _settings();
      default: return const SizedBox();
    }
  }

  // ─── STRONA GŁÓWNA ─────────────────────────────────────

  Widget _home() {
    return FutureBuilder<List<dynamic>>(
      future: _channelsHomeFuture,
      builder: (ctx, snap) {
        String? heroName;
        String? heroUrl;
        if (snap.hasData && snap.data!.isNotEmpty) {
          heroName = snap.data![0]['name'] ?? t(context, 'live_channel');
          heroUrl = _channelUrl(snap.data![0]);
        }
        final isWaiting = snap.connectionState == ConnectionState.waiting && !snap.hasData;
        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 7, 24, 24),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            _sectionTitle(t(context, 'live_channels')),
            const SizedBox(height: 12),
            isWaiting
                ? const SizedBox(
                    height: 170,
                    child: Center(child: CircularProgressIndicator(color: Colors.white)),
                  )
                : _hero(heroName: heroName, heroUrl: heroUrl),
            const SizedBox(height: 24),
            _sectionTitle(t(context, 'popular_channels')),
            const SizedBox(height: 10),
            ChannelGrid(onChannelTap: _openPlayer),
          ]),
        );
      },
    );
  }

  String? _channelUrl(dynamic ch) => streamUrlFor(Map<String, dynamic>.from(ch as Map));

  Widget _sectionTitle(String t) {
    return Text(t,
        style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold));
  }

  Widget _hero({String? heroName, String? heroUrl}) {
    final displayName = heroName ?? t(context, 'itvt_vod');
    final subtitle = heroName != null ? t(context, 'watch_live_now') : t(context, 'live_tv_vod_multiview');
    final url = heroUrl ?? PlayerConfig.demoUrl;
    return TvFocusable(
      onTap: () => _openPlayer(url, displayName),
      child: Container(
        height: 170,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(10),
          gradient: LinearGradient(
            colors: [const Color(0xFF0A84FF).withValues(alpha: 0.3), const Color(0xFF1C1C1E)],
          ),
        ),
        child: Stack(children: [
          Positioned(left: 24, bottom: 20, child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(displayName,
                  style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.bold)),
              const SizedBox(height: 5),
              Text(subtitle,
                  style: const TextStyle(color: Color(0xFFAAAAAA), fontSize: 13)),
              const SizedBox(height: 13),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 9),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.95),
                  borderRadius: BorderRadius.circular(5),
                ),
                child: Text(heroName != null ? t(context, 'watch_now') : t(context, 'browse_channels'),
                    style: const TextStyle(color: Colors.black, fontSize: 12, fontWeight: FontWeight.w600)),
              ),
            ],
          )),
        ]),
      ),
    );
  }

  // ─── VOD ────────────────────────────────────────────────

  Widget _vod() {
    return FutureBuilder<Map<String, dynamic>>(
      future: _vodFuture,
      builder: (ctx, snap) {
        if (snap.hasError) {
          return LoadErrorView(
            message: t(context, 'failed_load_vod'),
            details: '${snap.error}',
            onRetry: () => setState(() {
              _vodFuture = ApiService.getVod();
            }),
          );
        }
        final items = ((snap.data?['items'] as List?) ?? []).where((i) {
                if (_vodYear == null) return true;
                final d = _releaseDate(i as Map);
                return d != null && d.year == _vodYear && (_vodMonth == null || d.month == _vodMonth);
              }).toList();
        if (snap.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator(color: Colors.white));
        }
        if (items.isEmpty) {
          return Center(
              child: Text(t(context, 'no_vod'),
                  style: const TextStyle(color: Color(0xFFAAAAAA), fontSize: 14)));
        }
        return GridView.builder(
          padding: const EdgeInsets.fromLTRB(24, 7, 24, 24),
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 4, mainAxisSpacing: 13, crossAxisSpacing: 13,
            childAspectRatio: 16 / 11,
          ),
          itemCount: items.length,
          itemBuilder: (ctx, i) {
            final item = items[i];
            final title = item['title'] as String? ?? t(context, 'vod');
            final url = item['url'] as String?;
            String? thumbUrl;
            if (item['thumbnail'] is String && (item['thumbnail'] as String).isNotEmpty) {
              final hash = (item['thumbnail'] as String).split('/').last;
              thumbUrl = ApiService.getThumbnailUrl(hash);
            }
            return TvFocusable(
              onTap: url != null
                  ? () => _openVod(url, title, item['id'] as String?)
                  : null,
              child: Container(
                decoration: BoxDecoration(
                  color: const Color(0xFF1C1C1E),
                  borderRadius: BorderRadius.circular(9),
                ),
                clipBehavior: Clip.antiAlias,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Stack(fit: StackFit.expand, children: [
                        thumbUrl != null
                          ? CachedNetworkImage(
                              imageUrl: thumbUrl,
                              width: double.infinity,
                              height: double.infinity,
                              fit: BoxFit.cover,
                              memCacheWidth: 400,
                              errorWidget: (_, __, ___) => _vodPlaceholder(),
                              placeholder: (_, __) => _vodPlaceholder(),
                            )
                          : _vodPlaceholder(),
                      ]),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(9, 7, 9, 9),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(title,
                              style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w500),
                              maxLines: 2, overflow: TextOverflow.ellipsis),
                          const SizedBox(height: 3),
                          if (item['releaseTime'] != null)
                            Text(
                              DateFormat('dd.MM.yyyy').format(
                                DateTime.fromMillisecondsSinceEpoch((item['releaseTime'] is int ? item['releaseTime'] : int.parse(item['releaseTime'].toString())) * 1000)
                              ),
                              style: const TextStyle(color: Color(0xFFAAAAAA), fontSize: 9),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  Widget _vodPlaceholder() {
    return const Center(
      child: Icon(Icons.play_circle_outline,
          color: Color(0xFFAAAAAA), size: 31),
    );
  }

  // ─── SETTINGS ───────────────────────────────────────────

  Future<void> _checkPairing() async {
    final paired = await PairingManager().server.isPaired();
    final name = await PairingManager().server.getPairedDeviceName();
    if (mounted) {
      setState(() {
        _isPaired = paired;
        _pairedDeviceName = name;
      });
    }
  }

  void _showPairingDialog() async {
    final code = await PairingManager().server.generateCode();
    final ip = await PairingManager().server.getIpAddress() ?? '0.0.0.0';
    if (!mounted) return;

    StreamSubscription<bool>? sub;
    sub = PairingManager().server.pairingStream.listen((paired) {
      if (paired && mounted) {
        sub?.cancel();
        Navigator.of(context).pop();
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Row(children: [
            const Icon(Icons.check_circle, color: Colors.greenAccent),
            const SizedBox(width: 12),
            Text(t(context, 'paired_ok'), style: const TextStyle(color: Colors.white, fontSize: 16)),
          ]),
          backgroundColor: const Color(0xFF1C1C1E),
          behavior: SnackBarBehavior.floating,
          width: 360,
          duration: const Duration(seconds: 4),
        ));
        _checkPairing();
      }
    });
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
          builder: (context, setDialogState) {
            return Dialog(
            backgroundColor: Colors.transparent,
            child: Container(
              width: 500,
              padding: const EdgeInsets.all(32),
              decoration: BoxDecoration(
                color: TvTheme.sidebarBg,
                borderRadius: BorderRadius.circular(24),
                border: Border.all(color: Colors.white10),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(t(context, 'pair_with_mobile'), 
                      style: const TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 24),
                  if (_isPaired) ...[
                    const Icon(Icons.check_circle, color: Colors.green, size: 64),
                    const SizedBox(height: 16),
                    Text('${t(context, 'connected')}: $_pairedDeviceName', 
                        style: const TextStyle(color: Colors.white70, fontSize: 18)),
                    const SizedBox(height: 32),
                    TvFocusable(
                      onTap: () async {
                        await PairingManager().server.unpair();
                        setDialogState(() {});
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 16),
                        decoration: BoxDecoration(color: Colors.red.withValues(alpha: 0.2), borderRadius: BorderRadius.circular(12)),
                        child: Text(t(context, 'unpair_device'), style: const TextStyle(color: Colors.redAccent)),
                      ),
                    ),
                  ] else ...[
                    Text(t(context, 'enter_code'), 
                        style: const TextStyle(color: Colors.white60, fontSize: 16)),
                    const SizedBox(height: 16),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 40, vertical: 20),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.05),
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Text(code, 
                          style: const TextStyle(color: TvTheme.accent, fontSize: 48, fontWeight: FontWeight.bold, letterSpacing: 8)),
                    ),
                    const SizedBox(height: 24),
                    Text(t(context, 'network_info').replaceAll('\$ip', ip), 
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: Colors.white24, fontSize: 12)),
                  ],
                  const SizedBox(height: 32),
                  TvFocusable(
                    onTap: () => Navigator.pop(ctx),
                      child: Padding(
                        padding: EdgeInsets.all(12.0),
                        child: Text(t(context, 'close'), style: const TextStyle(color: Colors.white38)),
                      ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    ).then((_) => sub?.cancel());
  }

  Future<void> _showLanguagePicker() async {
    final code = await showLanguagePicker(context);
    if (code != null && mounted) {
      await saveLocale(code);
      try {
        LocaleProvider.of(context).setLocale(code);
      } catch (_) {}
      setState(() {
        _currentLocaleCode = code;
        _currentLocaleName = localeNames[code] ?? 'English';
      });
    }
  }

  Widget _settings() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 7, 24, 24),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(t(context, 'settings'),
            style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold)),
        const SizedBox(height: 18),
        _settingsTile(Icons.cast, t(context, 'pairing_code'), _isPaired ? '${t(context, 'connected')} $_pairedDeviceName' : t(context, 'connect_from_mobile'), _showPairingDialog),
        _settingsTile(Icons.language, t(context, 'language'), _currentLocaleName, _showLanguagePicker),
        _settingsTile(Icons.tune, t(context, 'additional_settings'),
            '${t(context, 'low_latency')} · ${t(context, 'data_saver')} · Odysee',
            () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const TvAdditionalSettingsScreen()))),
        _settingsTile(Icons.info_outline, t(context, 'information'),
            '${t(context, 'privacy_policy')} · ${t(context, 'contact')} · ${t(context, 'website')}',
            () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const TvInfoScreen()))),
      ]),
    );
  }

  Widget _settingsTile(IconData icon, String title, String subtitle, VoidCallback onTap) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: TvFocusable(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(13),
          decoration: BoxDecoration(
            color: const Color(0xFF1C1C1E),
            borderRadius: BorderRadius.circular(9),
          ),
          child: Row(children: [
            Icon(icon, color: const Color(0xFFAAAAAA), size: 17),
            const SizedBox(width: 13),
            Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title,
                  style: const TextStyle(
                      color: Colors.white, fontSize: 12, fontWeight: FontWeight.w500)),
              const SizedBox(height: 3),
              Text(subtitle,
                  style: const TextStyle(color: Color(0xFFAAAAAA), fontSize: 10)),
            ]),
          ]),
        ),
      ),
    );
  }
}
