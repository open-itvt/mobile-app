// Dart side of "wake on cast" (WakeService.kt).

import 'dart:convert';

import 'package:flutter/services.dart';

class TvWake {
  static const _channel = MethodChannel('itvt/wake');

  /// The cast that started the app: the `value` of its open_url command, or null.
  static Future<Map<String, dynamic>?> takePending() async {
    try {
      final json = await _channel.invokeMethod<String>('takePending');
      return json == null ? null : jsonDecode(json) as Map<String, dynamic>;
    } catch (_) {
      return null; // a build without the service
    }
  }

  /// Called when something new waits in [takePending] while the app already runs
  /// (a scheduled programme).
  static void onPending(void Function() handler) {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'onPending') handler();
    });
  }

  /// Shows the app (and turns the screen on) when a cast arrives while it is in the background.
  /// True if it was not on screen.
  static Future<bool> bringToFront() async {
    try {
      return await _channel.invokeMethod<bool>('bringToFront') ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Closes the app; it keeps waiting for casts.
  static Future<void> close() async {
    try {
      await _channel.invokeMethod<void>('close');
    } catch (_) {}
  }

  /// False on Android 10+ until the user allows "display over other apps".
  static Future<bool> allowed() async {
    try {
      return await _channel.invokeMethod<bool>('allowed') ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Opens the system screen for that permission. False if the TV has none.
  static Future<bool> openPermissionSettings() async {
    try {
      return await _channel.invokeMethod<bool>('openPermissionSettings') ?? false;
    } catch (_) {
      return false;
    }
  }
}
