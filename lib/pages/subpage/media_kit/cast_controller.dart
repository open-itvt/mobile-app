import 'dart:io';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:flutter_chrome_cast/flutter_chrome_cast.dart';
import 'package:media_cast_dlna/media_cast_dlna.dart';
import 'package:http/http.dart' as http;
import 'dart:convert';
import 'package:itvt_dev/services/pairing_service.dart';

class CastController extends ChangeNotifier {
  final Player player;
  final String videoUrl;
  final String channelName;

  /// VOD: the Odysee claim, and only the iTVT TV app as a target.
  final String? claimId;
  final bool appOnly;

  CastController({
    required this.player,
    required this.videoUrl,
    required this.channelName,
    this.claimId,
    this.appOnly = false,
  });

  final _dlnaApi = MediaCastDlnaApi();
  final List<DlnaDevice> _dlnaDevices = [];
  Timer? _dlnaPollTimer;
  bool _isDlnaSearching = false;
  bool _mounted = true;
  bool _isCasting = false;
  String _castingDeviceName = '';
  DeviceUdn? _currentDlnaUdn;
  bool _isKodiDevice = false;
  bool _isPlaying = false;
  double _kodiVolumeLevel = 0;
  Timer? _dlnaStateTimer;
  Timer? _appSyncTimer;
  bool _isCastingToApp = false;
  // right after a tap the TV may still report the old state
  DateTime _keepStateUntil = DateTime(0);
  // set while casting: the phone is silent and follows play/pause of the TV
  double? _volumeBeforeCast;
  bool _phonePlaying = true;
  Duration? _tvPosition; // VOD: how far the TV got, to continue there on the phone

  List<DlnaDevice> get currentDlnaDevices => List.unmodifiable(_dlnaDevices);
  Stream<List<DlnaDevice>>? get dlnaDevicesStream => null;
  bool get isDlnaSearching => _isDlnaSearching;
  bool get isCasting => _isCasting;
  bool get isCastingToApp => _isCastingToApp;
  String get castingDeviceName => _castingDeviceName;
  bool get isKodiDevice => _isKodiDevice;
  bool get isPlaying => _isPlaying;
  double get kodiVolumeLevel => _kodiVolumeLevel;

  @override
  void notifyListeners() {
    if (!_mounted) return;
    _syncPhonePlayer();
    super.notifyListeners();
  }

  void _syncPhonePlayer() {
    if (_isCasting) {
      if (_volumeBeforeCast == null) {
        _volumeBeforeCast = player.state.volume;
        _phonePlaying = player.state.playing;
        player.setVolume(0);
      }
      if (_phonePlaying != _isPlaying) {
        _phonePlaying = _isPlaying;
        _isPlaying ? player.play() : player.pause();
      }
    } else if (_volumeBeforeCast != null) {
      player.setVolume(_volumeBeforeCast!);
      _volumeBeforeCast = null;
      if (appOnly && _tvPosition != null) player.seek(_tvPosition!);
      _tvPosition = null;
      player.play();
    }
  }

  Future<void> init() async {
    if (Platform.isAndroid) {
      const appId = GoogleCastDiscoveryCriteria.kDefaultApplicationId;
      GoogleCastOptions? options;
      try {
        options = GoogleCastOptionsAndroid(appId: appId);
      } catch (_) {
        options = IOSGoogleCastOptions(GoogleCastDiscoveryCriteriaInitialize.initWithApplicationID(appId));
      }
      // Without Google Play services this throws; playback must keep working.
      try {
        await GoogleCastContext.instance.setSharedInstanceWithOptions(options);
        await GoogleCastDiscoveryManager.instance.startDiscovery();
      } catch (e) {
        debugPrint('Google Cast not available: $e');
      }
    }
    try {
      await _dlnaApi.initializeUpnpService();
    } catch (_) {}
  }

  void startDlnaSearch() {
    if (_isDlnaSearching) return;
    _isDlnaSearching = true;
    _dlnaDevices.clear();
    notifyListeners();

    if (Platform.isAndroid) {
      try {
        const channel = MethodChannel('itvt/permissions');
        channel.invokeMethod('requestLocation');
      } catch (_) {}
    }

    final options = DiscoveryOptions(
      searchTarget: SearchTarget(target: 'upnp:rootdevice'),
      timeout: DiscoveryTimeout(seconds: 5),
    );
    try {
      _dlnaApi.startDiscovery(options);
    } catch (_) {}

    _dlnaPollTimer?.cancel();
    _dlnaPollTimer = Timer.periodic(const Duration(seconds: 3), (_) async {
      _retryGetDevices();
    });

    Future.delayed(const Duration(seconds: 8), () {
      if (_mounted && _isDlnaSearching) {
        _isDlnaSearching = false;
        notifyListeners();
      }
    });
  }

  Future<void> _retryGetDevices() async {
    for (int attempt = 0; attempt < 3; attempt++) {
      try {
        final devices = await _dlnaApi.getDiscoveredDevices();
        _dlnaDevices
          ..clear()
          ..addAll(devices);
        if (_mounted) {
          _isDlnaSearching = false;
          notifyListeners();
        }
        return;
      } catch (_) {
        if (attempt < 2) await Future.delayed(const Duration(milliseconds: 500));
      }
    }
    if (_mounted) {
      _isDlnaSearching = false;
      notifyListeners();
    }
  }

  Future<void> connectAndCast(GoogleCastDevice device) async {
    try {
      await GoogleCastSessionManager.instance.startSessionWithDevice(device);
      final isAndroid = Platform.isAndroid;
      final mediaInfo = isAndroid
          ? GoogleCastMediaInformationAndroid(
              contentId: videoUrl,
              streamType: CastMediaStreamType.live,
              contentType: 'application/x-mpegurl',
              metadata: GoogleCastMovieMediaMetadata(
                title: channelName,
                subtitle: 'iTVT',
              ),
            )
          : GoogleCastMediaInformationIOS(
              contentId: videoUrl,
              streamType: CastMediaStreamType.live,
              contentType: 'application/x-mpegurl',
              metadata: GoogleCastMovieMediaMetadata(
                title: channelName,
                subtitle: 'iTVT',
              ),
            );
      await GoogleCastRemoteMediaClient.instance.loadMedia(mediaInfo);
      _isCasting = true;
      _isPlaying = true;
      _castingDeviceName = device.friendlyName;
      notifyListeners();
    } catch (_) {}
  }

  Future<void> castToDlna(DlnaDevice device) async {
    try {
      final url = Url(value: videoUrl);
      final metadata = VideoMetadata(title: channelName);
      await _dlnaApi.setMediaUri(device.udn, url, metadata);
      await _dlnaApi.play(device.udn);
      _isCasting = true;
      _castingDeviceName = device.friendlyName;
      _currentDlnaUdn = device.udn;
      _isKodiDevice = device.friendlyName.contains('Kodi') || device.friendlyName.contains('kodi');
      _isPlaying = true;
      _startDlnaStatePolling();
      notifyListeners();
    } catch (_) {}
  }

  Future<void> castToApp(String ip, String name) async {
    _tvPosition = null;
    final ok = await PairingService().sendCommand(
      'open_url',
      value: {
        'url': videoUrl,
        'name': channelName,
        if (claimId != null) 'claimId': claimId,
        // VOD continues on the TV where the phone is now (live has no such place)
        if (appOnly) 'position': player.state.position.inSeconds,
      },
    );
    if (!ok) return;

    _isCasting = true;
    _isCastingToApp = true;
    _castingDeviceName = name;
    _isPlaying = true;

    _startAppSyncPolling(ip);
    notifyListeners();
  }

  void _startAppSyncPolling(String ip) {
    _appSyncTimer?.cancel();
    // A TV that was switched off needs a while: the port is closed while the app starts and
    // "no player" is answered until the film opens. That must not end the cast on the phone.
    final wakeDeadline = DateTime.now().add(const Duration(seconds: 60));
    var seenPlayer = false;
    var misses = 0;
    bool givenUp() => seenPlayer ? ++misses >= 3 : DateTime.now().isAfter(wakeDeadline);
    _appSyncTimer = Timer.periodic(const Duration(seconds: 2), (timer) async {
      if (!_isCastingToApp) {
        timer.cancel();
        return;
      }
      try {
        final resp = await http.get(PairingService().statusUrl(ip)).timeout(const Duration(seconds: 1));
        
        if (resp.statusCode == 200) {
          final data = jsonDecode(resp.body);
          final active = data['playerActive'] as bool;
          final playing = data['playing']; // older TV versions do not send it
          final position = data['position'];
          // only the app itself sends a title; the service that waits for casts does not
          if (active && data is Map && data.containsKey('title')) {
            seenPlayer = true;
          }
          if (active) misses = 0;
          if (active && position is int) _tvPosition = Duration(seconds: position);
          if (active && playing is bool && playing != _isPlaying && DateTime.now().isAfter(_keepStateUntil)) {
            _isPlaying = playing;
            notifyListeners();
          }
          if (!active && _isCastingToApp && givenUp()) {
            // TV player was closed, stop casting UI on mobile
            _isCasting = false;
            _isCastingToApp = false;
            _castingDeviceName = '';
            timer.cancel();
            notifyListeners();
          }
        }
      } catch (_) {
        // If connection lost, stop casting
        if (!_isCastingToApp || !givenUp()) return;
        _isCasting = false;
        _isCastingToApp = false;
        _castingDeviceName = '';
        timer.cancel();
        notifyListeners();
      }
    });
  }

  Future<void> stopAppCast() async {
    _appSyncTimer?.cancel();
    await PairingService().sendCommand('stop');
    _isCasting = false;
    _isCastingToApp = false;
    _castingDeviceName = '';
    notifyListeners();
  }

  Future<void> stopCasting() async {
    _dlnaStateTimer?.cancel();
    if (_isCastingToApp) {
      await stopAppCast();
      return;
    }
    try {
      await GoogleCastRemoteMediaClient.instance.stop().catchError((_) {});
      await GoogleCastSessionManager.instance.endSessionAndStopCasting().catchError((_) {});
    } catch (_) {}
    try {
      if (_currentDlnaUdn != null) {
        await _dlnaApi.stop(_currentDlnaUdn!);
      }
    } catch (_) {}
    _isCasting = false;
    _castingDeviceName = '';
    _currentDlnaUdn = null;
    notifyListeners();
  }

  void setVolume(double delta) {
    final udn = _currentDlnaUdn;
    if (udn == null) return;
    try {
      final currentVol = _kodiVolumeLevel + delta * 100;
      final clamped = currentVol.clamp(0, 100).round();
      _dlnaApi.setVolume(udn, VolumeLevel(percentage: clamped));
      _kodiVolumeLevel = clamped.toDouble();
      notifyListeners();
    } catch (_) {}
  }

  void seek(int seconds) {
    if (_isCastingToApp) {
      // the TV app jumps 10 s per command
      PairingService().sendCommand(seconds < 0 ? 'seek_b' : 'seek_f');
      return;
    }
    final udn = _currentDlnaUdn;
    if (udn == null) {
      try {
        final currentPos = GoogleCastRemoteMediaClient.instance.playerPosition;
        if (currentPos > Duration.zero) {
          final status = GoogleCastRemoteMediaClient.instance.mediaStatus;
          if (status != null && status.mediaInformation != null) {
            final limit = status.mediaInformation!.duration! - const Duration(seconds: 3);
            final target = currentPos + Duration(seconds: seconds);
            if (target > limit) {
              GoogleCastRemoteMediaClient.instance.seek(GoogleCastMediaSeekOption(position: limit));
            } else {
              GoogleCastRemoteMediaClient.instance.seek(GoogleCastMediaSeekOption(position: target));
            }
          }
        }
      } catch (_) {}
      return;
    }
    try {
      _dlnaApi.getPlaybackInfo(udn).then((info) {
        final newPos = (info.position.seconds + seconds).clamp(0, info.duration.seconds);
        _dlnaApi.seek(udn, TimePosition(seconds: newPos));
      });
    } catch (_) {}
  }

  Future<void> _toggleOnApp() async {
    final play = !_isPlaying;
    _isPlaying = play;
    _keepStateUntil = DateTime.now().add(const Duration(seconds: 3));
    notifyListeners();
    if (!await PairingService().sendCommand(play ? 'play' : 'pause') && _mounted) {
      _isPlaying = !play; // the TV did not get it
      notifyListeners();
    }
  }

  void togglePlayPause() {
    if (_isCastingToApp) {
      _toggleOnApp();
      return;
    }
    final udn = _currentDlnaUdn;
    if (udn == null) {
      try {
        final status = GoogleCastRemoteMediaClient.instance.mediaStatus;
        _isPlaying = status != null && status.playerState == CastMediaPlayerState.paused;
        if (_isPlaying) {
          GoogleCastRemoteMediaClient.instance.play();
        } else {
          GoogleCastRemoteMediaClient.instance.pause();
        }
        notifyListeners();
      } catch (_) {}
      return;
    }
    try {
      if (_isPlaying) {
        _dlnaApi.pause(udn);
        _isPlaying = false;
      } else {
        _dlnaApi.play(udn);
        _isPlaying = true;
      }
      notifyListeners();
    } catch (_) {}
  }

  void _startDlnaStatePolling() {
    final udn = _currentDlnaUdn;
    if (udn == null) return;
    _dlnaStateTimer?.cancel();
    _dlnaStateTimer = Timer.periodic(const Duration(seconds: 3), (_) async {
      if (!_mounted || !_isCasting) {
        _dlnaStateTimer?.cancel();
        return;
      }
      try {
        final state = await _dlnaApi.getTransportState(udn);
        final playing = state == TransportState.playing;
        if (playing != _isPlaying) {
          _isPlaying = playing;
          notifyListeners();
        }
        final volInfo = await _dlnaApi.getVolumeInfo(udn);
        final vol = volInfo.level.percentage.toDouble();
        if (vol != _kodiVolumeLevel) {
          _kodiVolumeLevel = vol;
          notifyListeners();
        }
      } catch (_) {}
    });
  }

  void stopDlnaSearch() {
    _dlnaPollTimer?.cancel();
    _isDlnaSearching = false;
    try {
      _dlnaApi.stopDiscovery();
    } catch (_) {}
    notifyListeners();
  }

  @override
  void dispose() {
    _mounted = false;
    _dlnaStateTimer?.cancel();
    _appSyncTimer?.cancel();
    if (!appOnly) {
      GoogleCastDiscoveryManager.instance.stopDiscovery().catchError((Object e) {
        debugPrint('Google Cast stop failed: $e');
      });
      stopDlnaSearch();
      try {
        _dlnaApi.shutdownUpnpService();
      } catch (_) {}
    }
    super.dispose();
  }
}
