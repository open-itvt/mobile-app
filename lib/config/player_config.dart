class PlayerConfig {
  /// Set by main_tv.dart. false (tv_nomedialib) keeps ExoPlayer + WebView on TV.
  static bool tvUseMediaKit = false;

  static const String demoUrl = "https://cdn.jwplayer.com/manifests/pZxWPRg4.m3u8";
  static const String itvtURl = "https://video-itv.itvt.xyz/live/itvt/index.m3u8";
  static const String itvtNowURl = "https://video-itv.itvt.xyz/live/itvt2/index.m3u8";

  // Konfiguracja bufora dla HLS/SRT (w milisekundach)
  // Zmniejszenie bufora redukuje opóźnienie (latency)
  static const int minBufferMs = 1000;
  static const int maxBufferMs = 2000;
  static const int bufferForPlaybackMs = 500;
  static const int bufferForPlaybackAfterRebufferMs = 1000;
}
