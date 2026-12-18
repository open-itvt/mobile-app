import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:share_plus/share_plus.dart';
import 'package:itvt_dev/config/locale.dart';
import 'package:itvt_dev/services/api_service.dart';
import 'package:itvt_dev/services/local_vod.dart';
import 'package:itvt_dev/pages/subpage/media_kit_player_page.dart';

class VodTabPage extends StatefulWidget {
  final String? initialQuery;
  const VodTabPage({super.key, this.initialQuery});

  @override
  State<VodTabPage> createState() => _VodTabPageState();
}

class _VodTabPageState extends State<VodTabPage> {
  late Future<Map<String, dynamic>> _vodFuture;
  final TextEditingController _searchController = TextEditingController();

  List _allItems = [];
  List<int> _availableYears = [];
  Map<int, Set<int>> _monthsPerYear = {};
  int? _selectedYear;
  int? _selectedMonth;

  @override
  void initState() {
    super.initState();
    _searchController.text = widget.initialQuery ?? '';
    _vodFuture = ApiService.getVod(query: widget.initialQuery).then((data) {
      _cacheData(data);
      if (mounted) setState(() {});
      return data;
    });
  }

  void _onSearch() {
    setState(() {
      _selectedYear = null;
      _selectedMonth = null;
      // the list is drawn from _allItems, so the results have to replace it
      _vodFuture = ApiService.getVod(query: _searchController.text).then((data) {
        _cacheData(data);
        return data;
      });
    });
  }

  void _cacheData(Map<String, dynamic> data) {
    final items = data['items'] as List;
    _allItems = items;
    final years = <int>{};
    final monthsPerYear = <int, Set<int>>{};
    for (final item in items) {
      final ts = item['releaseTime'];
      if (ts != null) {
        final date = DateTime.fromMillisecondsSinceEpoch((ts as int) * 1000);
        years.add(date.year);
        monthsPerYear.putIfAbsent(date.year, () => {}).add(date.month);
      }
    }
    _availableYears = years.toList()..sort((a, b) => b.compareTo(a));
    _monthsPerYear = monthsPerYear;
  }

  List _getDisplayItems() {
    var filtered = _allItems;
    if (_selectedYear != null || _selectedMonth != null) {
      filtered = filtered.where((item) {
        final ts = item['releaseTime'];
        if (ts == null) return false;
        final date = DateTime.fromMillisecondsSinceEpoch((ts as int) * 1000);
        if (_selectedYear != null && date.year != _selectedYear) return false;
        if (_selectedMonth != null && date.month != _selectedMonth) {
          return false;
        }
        return true;
      }).toList();
    }
    return filtered;
  }

  String _formatDuration(int seconds) {
    if (seconds <= 0) return '';
    final h = seconds ~/ 3600;
    final m = (seconds % 3600) ~/ 60;
    final s = seconds % 60;
    if (h > 0) {
      return '${h}h ${m.toString().padLeft(2, '0')}m';
    }
    return '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  }

  String _formatReleaseTime(int timestamp) {
    final date = DateTime.fromMillisecondsSinceEpoch(timestamp * 1000);
    return DateFormat('dd.MM.yyyy').format(date);
  }

  String _toOdyseeUrl(String embedUrl) {
    return embedUrl.replaceFirst('/\$/', '/');
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16.0),
          child: Column(
            children: [
              const SizedBox(height: 8),
              _buildSearchBar(),
              const SizedBox(height: 8),
              _buildYearFilter(),
              const SizedBox(height: 12),
              Expanded(child: _buildVodList()),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSearchBar() {
    return TextField(
      controller: _searchController,
      style: const TextStyle(color: Colors.white),
      decoration: InputDecoration(
        hintText: t(context, 'search_movies_hint'),
        hintStyle: const TextStyle(color: Colors.grey),
        prefixIcon: const Icon(Icons.search, color: Colors.grey),
        filled: true,
        fillColor: const Color(0xFF1C1C1E),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide.none,
        ),
        suffixIcon: IconButton(
          icon: const Icon(Icons.clear, color: Colors.grey),
          onPressed: () {
            _searchController.clear();
            _onSearch();
          },
        ),
      ),
      onSubmitted: (_) => _onSearch(),
    );
  }

  Widget _buildYearFilter() {
    return Column(
      children: [
        SizedBox(
          height: 36,
          child: ListView(
            scrollDirection: Axis.horizontal,
            children: [
              _buildFilterChip(t(context, 'all'), null, _selectedYear == null),
              ..._availableYears.map((year) {
                final y = year;
                return _buildFilterChip(
                  y.toString(),
                  y,
                  _selectedYear == y,
                );
              }),
            ],
          ),
        ),
        if (_selectedYear != null) ...[
          const SizedBox(height: 6),
          _buildMonthFilterRow(),
        ],
      ],
    );
  }

  Widget _buildMonthFilterRow() {
    final months = _monthsPerYear[_selectedYear];
    if (months == null || months.isEmpty) return const SizedBox.shrink();
    final sorted = months.toList()..sort();
    return SizedBox(
      height: 36,
      child: ListView(
        scrollDirection: Axis.horizontal,
        children: [
          _buildMonthChip(t(context, 'all'), null, _selectedMonth == null),
          for (final m in sorted)
            _buildMonthChip(
              t(context, 'month_$m'),
              m,
              _selectedMonth == m,
            ),
        ],
      ),
    );
  }

  Widget _buildFilterChip(String label, int? value, bool selected) {
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: GestureDetector(
        onTap: () {
          setState(() {
            _selectedYear = value;
            _selectedMonth = null;
          });
        },
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
          decoration: BoxDecoration(
            color: selected ? Colors.lightBlue : const Color(0xFF1C1C1E),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: selected ? Colors.lightBlue : Colors.grey[700]!,
              width: 1,
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              color: selected ? Colors.white : Colors.grey[300],
              fontSize: 14,
              fontWeight: selected ? FontWeight.bold : FontWeight.normal,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildMonthChip(String label, int? value, bool selected) {
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: GestureDetector(
        onTap: () {
          setState(() {
            _selectedMonth = value;
          });
        },
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
          decoration: BoxDecoration(
            color: selected ? Colors.lightBlue : const Color(0xFF2C2C2E),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: selected ? Colors.lightBlue : Colors.grey[600]!,
              width: 1,
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              color: selected ? Colors.white : Colors.grey[400],
              fontSize: 13,
              fontWeight: selected ? FontWeight.bold : FontWeight.normal,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildVodList() {
    return FutureBuilder<Map<String, dynamic>>(
      future: _vodFuture,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator(color: Colors.lightBlue));
        } else if (snapshot.hasError) {
          return Center(child: Text(t(context, 'failed_load_vod'), style: const TextStyle(color: Colors.white)));
        } else if (!snapshot.hasData ||
            ((snapshot.data!['items'] as List).isEmpty)) {
          return Center(child: Text(t(context, 'no_movies'), style: const TextStyle(color: Colors.white)));
        }

        if (_allItems.isEmpty) {
          _cacheData(snapshot.data!);
        }

        final items = _getDisplayItems();
        if (items.isEmpty) {
          return Center(child: Text(t(context, 'no_movies_filter'), style: const TextStyle(color: Colors.white)));
        }

        final isLandscape = MediaQuery.of(context).orientation == Orientation.landscape;
        if (isLandscape) {
          return GridView.builder(
            padding: EdgeInsets.zero,
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
              mainAxisSpacing: 6,
              crossAxisSpacing: 6,
              childAspectRatio: 2.8,
            ),
            itemCount: items.length,
            itemBuilder: (context, index) {
              return _buildVodItem(items[index], compact: true);
            },
          );
        }

        return ListView.builder(
          padding: EdgeInsets.zero,
          itemCount: items.length,
          itemBuilder: (context, index) {
            return _buildVodItem(items[index]);
          },
        );
      },
    );
  }

  Widget _buildVodItem(dynamic item, {bool compact = false}) {
    return Container(
      margin: EdgeInsets.only(bottom: compact ? 0 : 16),
      decoration: BoxDecoration(
        color: const Color(0xFF1C1C1E),
        borderRadius: BorderRadius.circular(12),
      ),
      child: InkWell(
        onTap: () {
          final embedUrl = '${item['url'] ?? ''}';
          final odyseeUrl = _toOdyseeUrl(embedUrl);
          Navigator.of(context).push(
            MaterialPageRoute(
              builder: (context) => MediaKitPlayerPage(
                videoUrl: odyseeUrl,
                channelName: "${t(context, 'vod')} - ${item['title']}",
                vodEmbedUrl: embedUrl,
                vodId: item['id'] as String?,
              ),
            ),
          );
        },
        borderRadius: BorderRadius.circular(12),
        child: compact ? _buildCompactItem(item) : _buildPortraitItem(item),
      ),
    );
  }

  Widget _buildCompactItem(dynamic item) {
    final duration = item['duration'] ?? 0;
    final releaseTime = item['releaseTime'];
    return Column(
      children: [
        Expanded(
          flex: 2,
          child: ClipRRect(
            borderRadius: const BorderRadius.vertical(top: Radius.circular(12)),
            child: Stack(
              children: [
                CachedNetworkImage(
                  imageUrl: ApiService.getThumbnailUrl(
                    '${item['thumbnail'] ?? ''}'.split('/').last,
                  ),
                  width: double.infinity,
                  height: double.infinity,
                  fit: BoxFit.cover,
                  memCacheWidth: 400,
                  errorWidget: (context, url, error) => Container(
                    color: Colors.grey[900],
                    child: const Icon(Icons.video_library, color: Colors.white, size: 40),
                  ),
                ),
                Positioned(
                  top: 6,
                  right: 6,
                  child: GestureDetector(
                    onTap: () {
                      SharePlus.instance.share(ShareParams(text: vodShareLink(item['id'] as String)));
                    },
                    child: Container(
                      padding: const EdgeInsets.all(4),
                      decoration: const BoxDecoration(
                        color: Colors.black54,
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(Icons.share, color: Colors.white, size: 14),
                    ),
                  ),
                  ),
                ],
              ),
            ),
          ),
          Expanded(
            flex: 1,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(6, 6, 6, 4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item['title'] ?? '',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 13,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const Spacer(),
                Row(
                  children: [
                    if (duration > 0) ...[
                      const Icon(Icons.timer, color: Colors.grey, size: 12),
                      const SizedBox(width: 3),
                      Text(
                        _formatDuration(duration),
                        style: const TextStyle(color: Colors.grey, fontSize: 11),
                      ),
                      const SizedBox(width: 8),
                    ],
                    if (releaseTime != null) ...[
                      const Icon(Icons.calendar_today, color: Colors.grey, size: 12),
                      const SizedBox(width: 3),
                      Text(
                        _formatReleaseTime(releaseTime),
                        style: const TextStyle(color: Colors.grey, fontSize: 11),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildPortraitItem(dynamic item) {
    final duration = item['duration'] ?? 0;
    final releaseTime = item['releaseTime'];
    final description = item['description'] as String?;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ClipRRect(
          borderRadius: const BorderRadius.vertical(top: Radius.circular(12)),
          child: Stack(
            children: [
              CachedNetworkImage(
                imageUrl: ApiService.getThumbnailUrl(
                  '${item['thumbnail'] ?? ''}'.split('/').last,
                ),
                width: double.infinity,
                height: 200,
                fit: BoxFit.cover,
                memCacheWidth: 900,
                errorWidget: (context, url, error) => Container(
                  height: 200,
                  color: Colors.grey[900],
                  child: const Icon(Icons.video_library, color: Colors.white, size: 50),
                ),
              ),
              Positioned(
                top: 8,
                right: 8,
                child: GestureDetector(
                  onTap: () {
                    SharePlus.instance.share(ShareParams(text: vodShareLink(item['id'] as String)));
                  },
                  child: Container(
                    padding: const EdgeInsets.all(6),
                    decoration: const BoxDecoration(
                      color: Colors.black54,
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(Icons.share, color: Colors.white, size: 20),
                  ),
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.all(12.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                item['title'] ?? '',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                ),
              ),
              if (description != null && description.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(
                  description,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.grey, fontSize: 14),
                ),
              ],
              const SizedBox(height: 8),
              Row(
                children: [
                  if (duration > 0) ...[
                    const Icon(Icons.timer, color: Colors.grey, size: 16),
                    const SizedBox(width: 4),
                    Text(
                      _formatDuration(duration),
                      style: const TextStyle(color: Colors.grey, fontSize: 13),
                    ),
                    const SizedBox(width: 16),
                  ],
                  if (releaseTime != null) ...[
                    const Icon(Icons.calendar_today, color: Colors.grey, size: 16),
                    const SizedBox(width: 4),
                    Text(
                      _formatReleaseTime(releaseTime),
                      style: const TextStyle(color: Colors.grey, fontSize: 13),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}
