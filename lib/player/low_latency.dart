import 'package:media_kit/media_kit.dart';

/// Faster start and shorter delay of a live HLS stream. Call before player.open().
/// [startIndex]: -1 = newest segment (fastest, riskier on bad Wi-Fi), -2 = compromise, -3 = ffmpeg default.
///
/// Do not add `untimed`, `fflags=+nobuffer`, `profile=low-latency` or a tiny `demuxer-max-bytes`:
/// the stream has only three 2 s segments, and without a buffer playback stalls every few seconds.
Future<void> applyLiveLowLatency(Player player, {int startIndex = -2}) async {
  final p = player.platform;
  if (p is! NativePlayer) return;

  await p.setProperty(
    'demuxer-lavf-o',
    ['live_start_index=$startIndex', 'http_persistent=1', 'multiple_requests=1'].join(','),
  );
}

/// Decoder settings for old TV SoCs; phones keep media_kit's own choice.
Future<void> applyTvDecoding(Player player) async {
  final p = player.platform;
  if (p is! NativePlayer) return;
  await p.setProperty('vd-lavc-threads', '2');
  await p.setProperty('hwdec', 'mediacodec-copy');
}
