import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../providers/user_preferences_provider.dart';
import '../services/apple_health_shortcut_service.dart';

/// Displays step-by-step instructions to create a 3-action Apple Shortcut
/// that logs workouts from this PWA into Apple Health for $0 (no paid Apple
/// Developer account required).
class AppleHealthShortcutDialog extends StatelessWidget {
  final String shortcutName;

  const AppleHealthShortcutDialog({
    super.key,
    required this.shortcutName,
  });

  static Future<void> show(BuildContext context) {
    final name = UserPreferences().appleHealthShortcutName;
    return showDialog<void>(
      context: context,
      builder: (_) => AppleHealthShortcutDialog(shortcutName: name),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AlertDialog(
      title: const Row(
        children: [
          Icon(Icons.favorite, color: Colors.redAccent),
          SizedBox(width: 8),
          Expanded(child: Text('Apple Health Shortcut Setup')),
        ],
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Apple locks direct HealthKit access behind a \$99/yr developer account. '
              'Instead, you can create a tiny 3-step Apple Shortcut once on your iPhone to log finished workouts into Apple Health for free:',
              style: theme.textTheme.bodyMedium,
            ),
            const SizedBox(height: 14),
            _step(
              context,
              '1',
              'Open the Apple Shortcuts app → tap "+" to create a new shortcut and name it exactly:',
            ),
            Container(
              margin: const EdgeInsets.only(left: 28, top: 6, bottom: 10),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: theme.colorScheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(
                    child: Text(
                      shortcutName,
                      style: const TextStyle(
                        fontFamily: 'monospace',
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  IconButton(
                    icon: const Icon(Icons.copy, size: 18),
                    visualDensity: VisualDensity.compact,
                    tooltip: 'Copy shortcut name',
                    onPressed: () {
                      Clipboard.setData(ClipboardData(text: shortcutName));
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('Shortcut name copied to clipboard.'),
                        ),
                      );
                    },
                  ),
                ],
              ),
            ),
            _step(
              context,
              '2',
              'Add action: "Get Dictionary from Input" and set its input to "Shortcut Input".',
            ),
            const SizedBox(height: 8),
            _step(
              context,
              '3',
              'Add action: "Log Workout" (from Apple Health):\n'
                  '• Type: Traditional Strength Training\n'
                  '• Date: Dictionary → get Value for "start"\n'
                  '• Duration: Dictionary → get Value for "durationMinutes" (in minutes)',
            ),
            const SizedBox(height: 12),
            Text(
              'Payload keys sent by this app:\n'
              'start, end, durationMinutes, title, activity, exercises, sets',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Close'),
        ),
        FilledButton.icon(
          icon: const Icon(Icons.play_arrow),
          label: const Text('Test Shortcut'),
          onPressed: () async {
            final launched = await AppleHealthShortcutService.instance
                .sendTestWorkout(shortcutName: shortcutName);
            if (!context.mounted) return;
            if (!launched) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text(
                    'Could not open Apple Shortcuts. Run this from your iPhone.',
                  ),
                ),
              );
            }
          },
        ),
      ],
    );
  }

  Widget _step(BuildContext context, String number, String text) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        CircleAvatar(
          radius: 11,
          backgroundColor: Theme.of(context).colorScheme.primary,
          foregroundColor: Theme.of(context).colorScheme.onPrimary,
          child: Text(number, style: const TextStyle(fontSize: 12)),
        ),
        const SizedBox(width: 8),
        Expanded(child: Text(text)),
      ],
    );
  }
}
