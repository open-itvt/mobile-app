/// URL of the shared web player (open-itvt/web-player, deployed at player-itv.itvt.xyz) for WebViews.
/// "/" picks the channel itself (last watched, else first from /api/channels). Old
/// "/channels/<slug>" links still work (they redirect to "/?channel=<slug>").
const webPlayerOrigin = 'https://player-itv.itvt.xyz';

Uri webPlayerUrl({
  String? channel, // id, slug or name; case-insensitive
  String? accentHex, // e.g. 'A81414' (red) — default player accent is blue
  bool embedLayout = false, // ?layout=embed: plain player even on a portrait phone
  bool controls = true, // false = no UI (player driven by postMessage)
  bool muted = false,
}) {
  final q = <String, String>{
    if (channel != null && channel.isNotEmpty) 'channel': channel,
    if (accentHex != null && accentHex.isNotEmpty) 'accent': accentHex.replaceFirst('#', ''),
    if (embedLayout) 'layout': 'embed',
    if (!controls) 'controls': 'false',
    if (muted) 'muted': '1',
  };
  return Uri.parse(webPlayerOrigin).replace(path: '/', queryParameters: q.isEmpty ? null : q);
}

/// postMessage payloads understood by the player (send as JSON to the WebView).
const playerPlay = {'type': 'play'};
const playerPause = {'type': 'pause'};
Map<String, Object> playerChannel(String slug) => {'type': 'channel', 'slug': slug};
Map<String, Object> playerSeek(double seconds) => {'type': 'seek', 'time': seconds};
Map<String, Object> playerFullscreen(bool on) => {'type': 'fullscreen', 'active': on};
// The player posts back {source:'itv-player', type:'state', channel, playing, live, quality}.
