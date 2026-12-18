/// iTVT's own VOD (assets-vod.itvt.xyz), listed by /api/vod next to the Odysee items.
/// An item is ours when its `url` is the web player, https://assets-vod.itvt.xyz/player?v=<slug>.
const localVodHost = 'assets-vod.itvt.xyz';

bool isLocalVod(String url) => Uri.tryParse(url)?.host == localVodHost;

/// What the native player opens: the list of qualities (720p / 480p / 240p).
String localVodStreamUrl(String pageUrl) {
  final uri = Uri.parse(pageUrl);
  final slug = uri.queryParameters['v'] ?? (uri.pathSegments.length > 1 ? uri.pathSegments[1] : '');
  return 'https://$localVodHost/vod/${Uri.encodeComponent(slug)}/master.m3u8';
}

/// Both kinds of film the VOD player knows.
bool isVodUrl(String url) => url.contains('odysee.com/') || isLocalVod(url);

/// Short share link; ids that are too short to shorten are used whole.
String vodShareLink(String id) => 'https://app.itvt.xyz/vod/'
    '${id.length > 10 ? '${id.substring(0, 6)}${id.substring(id.length - 4)}' : id}';
