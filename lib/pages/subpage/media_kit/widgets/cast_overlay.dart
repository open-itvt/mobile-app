import 'package:itvt_dev/config/locale.dart';
import 'package:flutter/material.dart';
import '../../remote_control_page.dart';
import '../cast_controller.dart';

class CastOverlay extends StatelessWidget {
  final CastController controller;
  final VoidCallback? onStop;
  const CastOverlay({super.key, required this.controller, this.onStop});

  @override
  Widget build(BuildContext context) {
    if (!controller.isCasting) return const SizedBox.shrink();

    return Positioned.fill(
      child: Container(
        color: Colors.black.withOpacity(0.9),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              controller.isKodiDevice ? Icons.devices_other : Icons.cast_connected, 
              color: controller.isKodiDevice ? Colors.orange : Colors.blue, 
              size: 48
            ),
            const SizedBox(height: 8),
            Text(
              '${t(context, 'casting_to')} ${controller.castingDeviceName}',
              style: const TextStyle(color: Colors.white, fontSize: 16),
            ),
            const SizedBox(height: 24),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                IconButton(
                  icon: const Icon(Icons.replay_10, color: Colors.white, size: 32),
                  onPressed: () => controller.seek(-10),
                ),
                const SizedBox(width: 20),
                IconButton(
                  icon: Icon(
                    controller.isPlaying ? Icons.pause_circle_filled : Icons.play_circle_filled,
                    color: Colors.white,
                    size: 48,
                  ),
                  onPressed: controller.togglePlayPause,
                ),
                const SizedBox(width: 20),
                IconButton(
                  icon: const Icon(Icons.forward_10, color: Colors.white, size: 32),
                  onPressed: () => controller.seek(10),
                ),
              ],
            ),
            if (controller.isKodiDevice) ...[
              const SizedBox(height: 20),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  IconButton(
                    icon: const Icon(Icons.volume_down, color: Colors.white70),
                    onPressed: () => controller.setVolume(-0.05),
                  ),
                  Container(
                    width: 150,
                    child: Slider(
                      value: controller.kodiVolumeLevel.toDouble(),
                      min: 0,
                      max: 100,
                      activeColor: Colors.orange,
                      onChanged: (v) => controller.setVolume((v - controller.kodiVolumeLevel) / 100),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.volume_up, color: Colors.white70),
                    onPressed: () => controller.setVolume(0.05),
                  ),
                ],
              ),
              Text('${t(context, 'kodi_volume')}: ${controller.kodiVolumeLevel}%', style: const TextStyle(color: Colors.white54, fontSize: 12)),
            ],
            if (controller.isCastingToApp) ...[
              const SizedBox(height: 24),
              ElevatedButton.icon(
                onPressed: () {
                  Navigator.of(context).push(
                    MaterialPageRoute(builder: (context) => const RemoteControlPage()),
                  );
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.blueAccent,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
                ),
                icon: const Icon(Icons.settings_remote),
                label: Text(t(context, 'show_remote')),
              ),
            ],
            const SizedBox(height: 32),
            ElevatedButton.icon(
              onPressed: onStop ?? controller.stopCasting,
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.red,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
              ),
              icon: const Icon(Icons.stop),
              label: Text(t(context, 'stop_casting')),
            ),
          ],
        ),
      ),
    );
  }
}
