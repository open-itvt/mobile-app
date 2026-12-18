// Shared "something failed, try again" view for TV (D-pad friendly) and mobile.

import 'package:flutter/material.dart';
import 'package:itvt_dev/config/locale.dart';

/// One-line notice above a list that is showing fallback data because the API failed.
class ApiErrorBanner extends StatelessWidget {
  const ApiErrorBanner({super.key, required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Icon(Icons.cloud_off, size: 18, color: Colors.orangeAccent),
          const SizedBox(width: 8),
          Flexible(
            child: Text(t(context, 'channels_load_error'),
                style: const TextStyle(color: Colors.white70, fontSize: 13)),
          ),
          TextButton(onPressed: onRetry, child: Text(t(context, 'try_again'))),
        ],
      ),
    );
  }
}

class LoadErrorView extends StatelessWidget {
  const LoadErrorView({
    super.key,
    required this.message,
    required this.onRetry,
    this.details,
    this.actionLabel,
    this.onAction,
  });

  final String message;
  final String? details; // technical text, shown small
  final VoidCallback onRetry;

  /// A second button, shown first and focused, for a better way out than retrying.
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.cloud_off, size: 48),
          const SizedBox(height: 12),
          Text(message, textAlign: TextAlign.center),
          if (details != null) ...[
            const SizedBox(height: 6),
            Text(
              details!,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
          const SizedBox(height: 16),
          // autofocus so a TV remote can press OK immediately
          if (onAction != null) ...[
            FilledButton.icon(
              autofocus: true,
              onPressed: onAction,
              icon: const Icon(Icons.open_in_browser),
              label: Text(actionLabel!),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh),
              label: Text(t(context, 'try_again')),
            ),
          ] else
            FilledButton.icon(
              autofocus: true,
              onPressed: onRetry,
              icon: const Icon(Icons.refresh),
              label: Text(t(context, 'try_again')),
            ),
        ],
      ),
    );
  }
}
