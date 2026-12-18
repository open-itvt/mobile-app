import 'dart:io';

import 'package:device_info_plus/device_info_plus.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

/// Creates the video output for [player]. Await it before opening a stream.
///
/// Android emulators cannot create mpv's OpenGL context: sound plays and the screen stays
/// black. There the decoder draws straight to the surface instead. Real devices keep the
/// defaults.
Future<VideoController> createVideoOutput(Player player) async {
  final emulator = await isAndroidEmulator();
  final video = VideoController(
    player,
    configuration: emulator
        ? const VideoControllerConfiguration(vo: 'mediacodec_embed', hwdec: 'mediacodec')
        : const VideoControllerConfiguration(),
  );
  await video.platform.future;
  return video;
}

Future<bool> isAndroidEmulator() async =>
    Platform.isAndroid && !(await DeviceInfoPlugin().androidInfo).isPhysicalDevice;
