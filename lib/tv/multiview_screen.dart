import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';
import 'package:itvt_dev/tv/theme.dart';
import 'package:itvt_dev/config/player_config.dart';
import 'package:itvt_dev/tv/widgets/tv_focusable.dart';
import 'package:itvt_dev/services/channels.dart';
import 'package:itvt_dev/config/locale.dart';

class MultiviewScreen extends StatefulWidget {
  const MultiviewScreen({super.key});

  @override
  State<MultiviewScreen> createState() => _MultiviewScreenState();
}

class _MultiviewScreenState extends State<MultiviewScreen> {
  List<_QuadrantState> _quadrants = [];
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _loadChannels();
  }

  Future<void> _loadChannels() async {
    try {
      // up to four real channels; the Demo stream is never shown here
      final channels = (await loadChannelList()).channels;
      final seenUrls = <String>{PlayerConfig.demoUrl};
      final list = [
        for (final ch in channels)
          if (ch['hash'] != 'demo' && seenUrls.add(ch['url'] as String)) ch,
      ].take(4).toList();

      if (mounted) {
        setState(() {
          _quadrants = list.map((c) => _QuadrantState(c['url'] as String, (c['name'] ?? 'iTVT').toString())).toList();
          _isLoading = false;
        });
        for (final q in _quadrants) {
          q.init(() => setState(() {}));
        }
      }
    } catch (_) {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  void dispose() {
    for (final q in _quadrants) {
      q.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return const Center(child: CircularProgressIndicator(color: Colors.white));
    }

    return FocusTraversalGroup(
      policy: WidgetOrderTraversalPolicy(),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(left: 16, top: 8, bottom: 16),
              child: Row(
                children: [
                  Text(
                    t(context, 'multiview_title'),
                    style: TextStyle(color: TvTheme.textPrimary, fontSize: 22, fontWeight: FontWeight.bold),
                  ),
                  const Spacer(),
                  IconButton(
                    icon: const Icon(Icons.refresh, color: Colors.white70),
                    onPressed: _loadChannels,
                  ),
                ],
              ),
            ),
            Expanded(
              child: GridView.count(
                crossAxisCount: 2,
                mainAxisSpacing: 8,
                crossAxisSpacing: 8,
                childAspectRatio: 16 / 9,
                children: _quadrants.map((q) => _QuadrantWidget(quadrant: q)).toList(),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _QuadrantState {
  VideoPlayerController? controller;
  final String url;
  final String name;
  bool available = true;

  _QuadrantState(this.url, this.name);

  void init(VoidCallback onUpdate) {
    controller = VideoPlayerController.networkUrl(Uri.parse(url));
    controller!.initialize().then((_) {
      onUpdate();
    }).catchError((_) {
      available = false;
      onUpdate();
    });
  }

  void dispose() {
    controller?.dispose();
  }
}

class _QuadrantWidget extends StatelessWidget {
  final _QuadrantState quadrant;

  const _QuadrantWidget({required this.quadrant});

  @override
  Widget build(BuildContext context) {
    return TvFocusable(
      onFocusChange: (focused) {
        if (focused && quadrant.available && quadrant.controller != null) {
          quadrant.controller?.play();
        }
      },
      child: Container(
        decoration: BoxDecoration(
          color: TvTheme.cardBg,
          borderRadius: BorderRadius.circular(12),
        ),
        clipBehavior: Clip.antiAlias,
        child: quadrant.available && quadrant.controller != null
            ? AnimatedBuilder(
                animation: quadrant.controller!,
                builder: (context, child) {
                  final isInit = quadrant.controller!.value.isInitialized;
                  return Stack(
                    children: [
                      if (isInit)
                        Center(
                          child: AspectRatio(
                            aspectRatio: quadrant.controller!.value.aspectRatio,
                            child: VideoPlayer(quadrant.controller!),
                          ),
                        ),
                      if (!isInit)
                        const Center(child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2)),
                      Positioned(
                        left: 8, bottom: 8,
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                          decoration: BoxDecoration(
                            color: Colors.black54,
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            quadrant.name,
                            style: const TextStyle(color: TvTheme.textPrimary, fontSize: 12),
                          ),
                        ),
                      ),
                    ],
                  );
                },
              )
            : Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.tv_off, color: TvTheme.textSecondary, size: 32),
                    const SizedBox(height: 8),
                    Text(
                      quadrant.name,
                      style: const TextStyle(color: TvTheme.textSecondary, fontSize: 14),
                    ),
                  ],
                ),
              ),
      ),
    );
  }
}
