import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../providers/user_preferences_provider.dart';
import '../services/apple_health_shortcut_service.dart';
import '../services/backup_service.dart';
import '../services/db_helpers.dart';
import '../services/health_connect_service.dart';
import '../widgets/apple_health_shortcut_dialog.dart';
import '../widgets/backup_import_dialog.dart';
import '../widgets/sliver_layout.dart';
import '../widgets/strong_import_dialog.dart';

class ProfileScreen extends StatelessWidget {
  const ProfileScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider.value(
      value: UserPreferences(),
      child: CustomLayout(
        title: 'Profile and Settings',
        body: Consumer<UserPreferences>(
          builder: (context, userPreferences, child) {
            return SafeArea(
              child: ListView(
                children: [
                  _buildSettingsGroup(
                    context,
                    'Units',
                    [
                      _buildUnitSetting(
                        'Weight Units',
                        userPreferences.weightUnit,
                        (String? newValue) {
                          if (newValue != null) {
                            userPreferences.setWeightUnit(newValue);
                          }
                        },
                        ['kg', 'lbs'],
                      ),
                      const Divider(height: 1),
                      _buildUnitSetting(
                        'Height Units',
                        userPreferences.heightUnit,
                        (String? newValue) {
                          if (newValue != null) {
                            userPreferences.setHeightUnit(newValue);
                          }
                        },
                        ['cm', 'ft'],
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  _buildSettingsGroup(
                    context,
                    'Workout Tracking',
                    [
                      _buildUnitSetting(
                        'Intensity Metric',
                        userPreferences.intensityMode,
                        (String? newValue) {
                          if (newValue != null) {
                            userPreferences.setIntensityMode(newValue);
                          }
                        },
                        ['none', 'rpe', 'rir'],
                        labels: {
                          'none': 'Off',
                          'rpe': 'RPE',
                          'rir': 'RIR',
                        },
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  _buildSettingsGroup(
                    context,
                    'Personal Information',
                    [
                      _buildHeightDisplay(context, userPreferences),
                      const Divider(height: 1),
                      _buildWeightDisplay(context, userPreferences),
                    ],
                  ),
                  const SizedBox(height: 16),
                  if (AppleHealthShortcutService.isAppleShortcutPlatform)
                    _buildSettingsGroup(
                      context,
                      'Apple Health (Shortcuts)',
                      _buildAppleHealthShortcutItems(context, userPreferences),
                    )
                  else
                    _buildSettingsGroup(
                      context,
                      'Health Connect',
                      _buildHealthConnectItems(context, userPreferences),
                    ),
                  const SizedBox(height: 16),
                  _buildSettingsGroup(
                    context,
                    'Data & Migration',
                    [
                      ListTile(
                        leading: const Icon(Icons.file_download_outlined),
                        title: const Text('Export Backup (JSON)'),
                        subtitle: const Text(
                          'Save all workouts, templates, exercises, weight & settings',
                        ),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => _handleExportBackup(context),
                      ),
                      const Divider(height: 1),
                      ListTile(
                        leading: const Icon(Icons.restore),
                        title: const Text('Import Backup (JSON)'),
                        subtitle: const Text(
                          'Restore or merge a Workout Tracker JSON backup file',
                        ),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => BackupImportDialog.show(context),
                      ),
                      const Divider(height: 1),
                      ListTile(
                        leading: const Icon(Icons.file_upload_outlined),
                        title: const Text('Import from Strong'),
                        subtitle: const Text(
                          'Import workouts, sets, and exercise history from Strong CSV',
                        ),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => StrongImportDialog.show(context),
                      ),
                    ],
                  ),
                  const SizedBox(height: 24),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  List<Widget> _buildAppleHealthShortcutItems(
    BuildContext context,
    UserPreferences userPreferences,
  ) {
    final isEnabled = userPreferences.appleHealthShortcutEnabled;
    return [
      SwitchListTile(
        secondary: Icon(
          isEnabled ? Icons.favorite : Icons.favorite_border,
          color: isEnabled ? Colors.redAccent : null,
        ),
        title: const Text('Apple Health via Shortcuts'),
        subtitle: const Text(
          'Prompt to log finished workouts into Apple Health via Apple Shortcuts (no \$99 dev account needed)',
        ),
        value: isEnabled,
        onChanged: (value) {
          userPreferences.setAppleHealthShortcutEnabled(value);
        },
      ),
      const Divider(height: 1),
      ListTile(
        leading: const Icon(Icons.drive_file_rename_outline),
        title: const Text('Shortcut Name'),
        subtitle: Text(userPreferences.appleHealthShortcutName),
        trailing: const Icon(Icons.edit, size: 20, color: Colors.grey),
        onTap: () => _showShortcutNameDialog(context, userPreferences),
      ),
      const Divider(height: 1),
      ListTile(
        leading: const Icon(Icons.help_outline),
        title: const Text('Setup Guide & Test'),
        subtitle: const Text(
          '3-step instructions to create the Apple Shortcut on your iPhone',
        ),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => AppleHealthShortcutDialog.show(context),
      ),
    ];
  }

  void _showShortcutNameDialog(
    BuildContext context,
    UserPreferences userPreferences,
  ) {
    final controller = TextEditingController(
      text: userPreferences.appleHealthShortcutName,
    );
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Apple Shortcut Name'),
        content: TextField(
          controller: controller,
          decoration: const InputDecoration(
            labelText: 'Exact shortcut name in iOS Shortcuts',
            hintText: UserPreferences.defaultAppleHealthShortcutName,
            border: OutlineInputBorder(),
          ),
          autofocus: true,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              userPreferences.setAppleHealthShortcutName(controller.text);
              Navigator.pop(context);
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }

  Future<void> _handleExportBackup(BuildContext context) async {
    try {
      final saved = await BackupService().exportAndSaveBackup();
      if (!context.mounted) return;
      if (saved != null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              kIsWeb
                  ? 'Backup downloaded ($saved).'
                  : 'Backup saved successfully.',
            ),
          ),
        );
      }
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Failed to export backup: $e'),
        ),
      );
    }
  }

  List<Widget> _buildHealthConnectItems(
    BuildContext context,
    UserPreferences userPreferences,
  ) {
    final isConnected = userPreferences.healthConnectEnabled;

    return [
      ListTile(
        leading: Icon(
          isConnected ? Icons.favorite : Icons.favorite_border,
          color: isConnected ? Colors.green : null,
        ),
        title: const Text('Google Health Connect'),
        subtitle: Text(
          isConnected
              ? 'Connected • On-device sync active'
              : 'Sync workouts & body weight locally (no sign-in required)',
        ),
        trailing: isConnected
            ? OutlinedButton(
                onPressed: () =>
                    _handleDisconnectHealthConnect(context, userPreferences),
                child: const Text('Disconnect'),
              )
            : FilledButton.tonal(
                onPressed: () =>
                    _handleConnectHealthConnect(context, userPreferences),
                child: const Text('Connect'),
              ),
      ),
      const Divider(height: 1),
      SwitchListTile(
        secondary: const Icon(Icons.bolt_outlined),
        title: const Text('Auto-Sync Workouts & Weight'),
        subtitle: const Text(
          'Automatically write finished workouts and weight updates to Health Connect',
        ),
        value: isConnected && userPreferences.healthConnectAutoSync,
        onChanged: isConnected
            ? (bool value) {
                userPreferences.setHealthConnectAutoSync(value);
              }
            : null,
      ),
      if (isConnected) ...[
        const Divider(height: 1),
        ListTile(
          leading: const Icon(Icons.monitor_weight_outlined),
          title: const Text('Import Weight from Health Connect'),
          subtitle: const Text(
            'Read latest body weight from smart scales or fitness apps',
          ),
          trailing: const Icon(Icons.download_outlined),
          onTap: () => _handleImportWeight(context, userPreferences),
        ),
        const Divider(height: 1),
        ListTile(
          leading: const Icon(Icons.sync),
          title: const Text('Sync Past Workouts'),
          subtitle: const Text(
            'Export existing workout history to Health Connect',
          ),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => _handleSyncPastWorkouts(context),
        ),
      ],
    ];
  }

  Future<void> _handleConnectHealthConnect(
    BuildContext context,
    UserPreferences userPreferences,
  ) async {
    final service = HealthConnectService.instance;
    final availability = await service.checkAvailability();

    if (!context.mounted) return;

    if (availability == HealthConnectAvailability.notSupported) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Health Connect is only available on Android devices.',
          ),
        ),
      );
      return;
    }

    if (availability == HealthConnectAvailability.needsInstallOrUpdate) {
      await service.promptInstallHealthConnect();
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Please install or update Google Health Connect and try again.',
          ),
        ),
      );
      return;
    }

    final granted = await service.requestPermissions();
    if (!context.mounted) return;

    if (granted) {
      await userPreferences.setHealthConnectEnabled(true);
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Connected to Google Health Connect.'),
        ),
      );
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Health Connect permissions were not granted.',
          ),
        ),
      );
    }
  }

  Future<void> _handleDisconnectHealthConnect(
    BuildContext context,
    UserPreferences userPreferences,
  ) async {
    await HealthConnectService.instance.revokePermissions();
    await userPreferences.setHealthConnectEnabled(false);
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Disconnected from Google Health Connect.'),
      ),
    );
  }

  Future<void> _handleImportWeight(
    BuildContext context,
    UserPreferences userPreferences,
  ) async {
    final imported = await userPreferences.importWeightFromHealthConnect();
    if (!context.mounted) return;

    if (imported) {
      final formatted =
          '${userPreferences.displayWeight.toStringAsFixed(1)} ${userPreferences.weightUnit}';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Imported latest weight: $formatted'),
        ),
      );
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('No recent weight records found in Health Connect.'),
        ),
      );
    }
  }

  Future<void> _handleSyncPastWorkouts(BuildContext context) async {
    final workouts = await DatabaseHelper.instance.getAllCompletedWorkouts();
    if (!context.mounted) return;

    if (workouts.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('No completed workouts to sync.'),
        ),
      );
      return;
    }

    final syncedCount =
        await HealthConnectService.instance.syncPastWorkouts(workouts);
    if (!context.mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Synced $syncedCount of ${workouts.length} workout(s) to Health Connect.',
        ),
      ),
    );
  }

  Widget _buildSettingsGroup(BuildContext context, String title, List<Widget> children) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16.0, 16.0, 16.0, 8.0),
          child: Text(
            title,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.bold,
              color: Theme.of(context).colorScheme.primary,
            ),
          ),
        ),
        Card(
          margin: const EdgeInsets.symmetric(horizontal: 16.0),
          elevation: 0,
          shape: RoundedRectangleBorder(
            side: BorderSide(color: Colors.grey.withValues(alpha: 0.2)),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(
            children: children,
          ),
        ),
      ],
    );
  }

  Widget _buildUnitSetting(
    String title,
    String currentValue,
    void Function(String?) onChanged,
    List<String> options, {
    Map<String, String>? labels,
  }) {
    return ListTile(
      title: Text(title),
      trailing: SegmentedButton<String>(
        showSelectedIcon: false, 
        segments: options.map((String option) {
          final labelText = labels?[option] ?? option;
          return ButtonSegment<String>(
            value: option,
            label: Text(labelText),
          );
        }).toList(),
        selected: {currentValue},
        onSelectionChanged: (Set<String> newSelection) {
          onChanged(newSelection.first);
        },
        style: SegmentedButton.styleFrom(
          visualDensity: VisualDensity.compact,
        ),
      ),
    );
  }

  Widget _buildWeightDisplay(BuildContext context, UserPreferences userPreferences) {
    return ListTile(
      title: const Text('Weight'),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            '${userPreferences.displayWeight.toStringAsFixed(1)} ${userPreferences.weightUnit}',
            style: Theme.of(context).textTheme.bodyLarge,
          ),
          const SizedBox(width: 8),
          const Icon(Icons.edit, size: 20, color: Colors.grey),
        ],
      ),
      onTap: () => _showWeightDialog(context, userPreferences), 
    );
  }

  Widget _buildHeightDisplay(BuildContext context, UserPreferences userPreferences) {
    String displayHeight;
    if (userPreferences.heightUnit == 'cm') {
      displayHeight = '${userPreferences.displayHeight.toStringAsFixed(1)} cm';
    } else {
      final feet = (userPreferences.displayHeight / 12).floor();
      final inches = (userPreferences.displayHeight % 12).round();
      displayHeight = '$feet\' $inches"';
    }

    return ListTile(
      title: const Text('Height'),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            displayHeight,
            style: Theme.of(context).textTheme.bodyLarge,
          ),
          const SizedBox(width: 8),
          const Icon(Icons.edit, size: 20, color: Colors.grey),
        ],
      ),
      onTap: () => _showHeightDialog(context, userPreferences),
    );
  }

  void _showWeightDialog(BuildContext context, UserPreferences userPreferences) {
    final controller = TextEditingController(
      text: userPreferences.displayWeight > 0 ? userPreferences.displayWeight.toStringAsFixed(1) : '',
    );

    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Update Weight'),
        content: TextField(
          controller: controller,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(
            labelText: 'Weight',
            hintText: 'e.g., 190',
            suffixText: userPreferences.weightUnit,
            border: const OutlineInputBorder(),
          ),
          autofocus: true,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              final weight = double.tryParse(controller.text);
              if (weight != null) {
                userPreferences.saveWeightFromUI(weight); 
              }
              Navigator.pop(context);
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }

  void _showHeightDialog(BuildContext context, UserPreferences userPreferences) {
    final isCm = userPreferences.heightUnit == 'cm';
    
    final cmController = TextEditingController(
      text: userPreferences.displayHeight > 0 ? userPreferences.displayHeight.toStringAsFixed(1) : '',
    );
    
    final feet = (userPreferences.displayHeight / 12).floor();
    final inches = (userPreferences.displayHeight % 12).round();
    
    final ftController = TextEditingController(text: feet > 0 ? feet.toString() : '');
    final inController = TextEditingController(text: inches > 0 ? inches.toString() : '');

    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Update Height'),
        content: isCm 
          ? TextField(
              controller: cmController,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(
                labelText: 'Height',
                hintText: 'e.g., 180',
                suffixText: 'cm',
                border: OutlineInputBorder(),
              ),
              autofocus: true,
            )
          : Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: ftController,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Feet',
                      hintText: 'e.g., 6',
                      suffixText: 'ft',
                      border: OutlineInputBorder(),
                    ),
                    autofocus: true,
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: TextField(
                    controller: inController,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Inches',
                      hintText: 'e.g., 5',
                      suffixText: 'in',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
              ],
            ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              if (isCm) {
                final height = double.tryParse(cmController.text);
                if (height != null) userPreferences.saveHeightFromUI(height);
              } else {
                final f = int.tryParse(ftController.text) ?? 0;
                final i = int.tryParse(inController.text) ?? 0;
                userPreferences.saveHeightFromUI((f * 12 + i).toDouble());
              }
              Navigator.pop(context);
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }
}
