/// iVOD opens the app with `itvt://open?path=<url-encoded site path>`
/// (vod/src/components/DeepLinkPrompt.vue). Paths it can send:
///   /live/<slug>  /live/   /vod/<program>/<part>  /category/<slug>  /category/g-<group>
///   /category/other  /category/all  /search?q=<text>  /download  (anything else -> home)
sealed class AppRoute {
  const AppRoute();
}

class LiveRoute extends AppRoute {
  /// null/empty = "/live/": open the last watched (or first) channel.
  final String? channel;
  const LiveRoute([this.channel]);
}

class VodRoute extends AppRoute {
  final String program;
  final int part;
  const VodRoute(this.program, this.part);
}

/// [slug] may be "g-<name>" (a sub-category built by groupCategories), "other" or "all".
class CategoryRoute extends AppRoute {
  final String slug;
  const CategoryRoute(this.slug);
}

class SearchRoute extends AppRoute {
  final String query;
  const SearchRoute(this.query);
}

class DownloadRoute extends AppRoute {
  const DownloadRoute();
}

class HomeRoute extends AppRoute {
  const HomeRoute();
}

AppRoute parseDeepLink(Uri uri) {
  final raw = uri.queryParameters['path'];
  if (raw == null || raw.isEmpty) return const HomeRoute();
  final target = Uri.tryParse(raw);
  if (target == null) return const HomeRoute();
  final seg = target.pathSegments.where((s) => s.isNotEmpty).toList();
  if (seg.isEmpty) return const HomeRoute();
  switch (seg[0]) {
    case 'live':
      return LiveRoute(seg.length > 1 ? seg[1] : null);
    case 'vod':
      if (seg.length >= 3) return VodRoute(seg[1], int.tryParse(seg[2]) ?? 0);
      return const HomeRoute();
    case 'category':
      return seg.length > 1 ? CategoryRoute(seg[1]) : const HomeRoute();
    case 'search':
      return SearchRoute(target.queryParameters['q'] ?? '');
    case 'download':
      return const DownloadRoute();
    default:
      return const HomeRoute();
  }
}

/// True when the /api/vod item with this [title] and [videoName] is iVOD's /vod/<program>/<part>.
/// Same rules as vod/src/services/odysee.ts (parseProgramName, slugify, extractPart).
bool matchesVodRoute(VodRoute route, String title, String videoName) {
  final part = int.tryParse(RegExp(r'#(\d+)').firstMatch(title)?.group(1) ?? '') ?? 0;
  var program = title.replaceFirst(RegExp(r'#\d+\s*\|\s*.*$'), '').trim();
  if (program.isEmpty) program = title;
  if (title.contains('Oliwier Stream') || videoName.startsWith('o.stream')) program = 'Oliwier Stream';
  final slug = program
      .toLowerCase()
      .replaceAll(RegExp(r'[^\w\s-]'), '')
      .replaceAll(RegExp(r'[\s_]+'), '-')
      .replaceAll(RegExp(r'^-+|-+$'), '');
  return slug == route.program && part == route.part;
}
