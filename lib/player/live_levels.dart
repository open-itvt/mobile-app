import 'package:http/http.dart' as http;

import '../services/channels.dart';

/// The quality levels of one of our live channels, height -> playlist, as its
/// `master.m3u8` lists them. The player opens only one of them (mpv would read all
/// before the first picture). Empty if the channel has no such list.
Future<Map<int, String>> liveLevels(String url) async {
  if (slugFromStreamUrl(url) == null || !url.endsWith('/index.m3u8')) return const {};
  try {
    final master = Uri.parse(url).resolve('master.m3u8');
    final response = await http.get(master).timeout(const Duration(seconds: 3));
    if (response.statusCode != 200) return const {};
    final levels = <int, String>{};
    int? height;
    for (final line in response.body.split('\n').map((l) => l.trim())) {
      if (line.startsWith('#EXT-X-STREAM-INF')) {
        height = int.tryParse(RegExp(r'RESOLUTION=\d+x(\d+)').firstMatch(line)?.group(1) ?? '');
      } else if (line.isNotEmpty && !line.startsWith('#') && height != null) {
        levels[height] = '${master.resolve(line)}';
        height = null;
      }
    }
    return levels;
  } catch (_) {
    return const {};
  }
}
