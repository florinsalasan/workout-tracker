import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../providers/exercise_provider.dart';
import '../providers/history_provider.dart';
import '../services/backup_service.dart';

class BackupImportDialog extends StatefulWidget {
  final BackupService? backupService;

  const BackupImportDialog({super.key, this.backupService});

  static Future<void> show(
    BuildContext context, {
    BackupService? backupService,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => BackupImportDialog(backupService: backupService),
    );
  }

  @override
  State<BackupImportDialog> createState() => _BackupImportDialogState();
}

enum _BackupStep {
  initial,
  loading,
  preview,
  importing,
  complete,
  error,
}

class _BackupImportDialogState extends State<BackupImportDialog> {
  late final BackupService _service;
  _BackupStep _step = _BackupStep.initial;
  String? _fileName;
  String? _jsonContent;
  BackupPreview? _preview;
  BackupImportResult? _result;
  String? _errorMessage;
  BackupImportMode _mode = BackupImportMode.replace;

  @override
  void initState() {
    super.initState();
    _service = widget.backupService ?? BackupService();
  }

  Future<void> _pickBackupFile() async {
    try {
      final files = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['json'],
      );

      if (files.isEmpty) return;

      final file = files.first;
      setState(() {
        _fileName = file.name;
        _step = _BackupStep.loading;
        _errorMessage = null;
      });

      final content = await file.xFile.readAsString();

      final preview = _service.parseAndPreview(content);
      if (!mounted) return;
      setState(() {
        _jsonContent = content;
        _preview = preview;
        _step = _BackupStep.preview;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = e.toString().replaceFirst('FormatException: ', '');
        _step = _BackupStep.error;
      });
    }
  }

  Future<void> _runImport() async {
    final content = _jsonContent;
    if (content == null) return;

    setState(() {
      _step = _BackupStep.importing;
      _errorMessage = null;
    });

    try {
      final result = await _service.importFromJsonString(
        content,
        mode: _mode,
      );

      if (!mounted) return;

      // Refresh app providers so History, Templates, and Exercises update right away.
      HistoryProvider? historyProvider;
      ExerciseProvider? exerciseProvider;
      try {
        historyProvider = context.read<HistoryProvider>();
      } catch (_) {}
      try {
        exerciseProvider = context.read<ExerciseProvider>();
      } catch (_) {}

      if (historyProvider != null) {
        await historyProvider.loadTemplates();
        historyProvider.refreshHistory();
      }
      if (exerciseProvider != null) {
        await exerciseProvider.loadExercises();
      }

      if (!mounted) return;
      setState(() {
        _result = result;
        _step = _BackupStep.complete;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = 'Import failed: $e';
        _step = _BackupStep.error;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      decoration: BoxDecoration(
        color: colorScheme.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
      ),
      padding: EdgeInsets.only(
        left: 20,
        right: 20,
        top: 16,
        bottom: MediaQuery.of(context).viewInsets.bottom + 24,
      ),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 16),
                  decoration: BoxDecoration(
                    color: colorScheme.outlineVariant,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              Row(
                children: [
                  Icon(Icons.restore, color: colorScheme.primary),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Import Workout Backup',
                      style: Theme.of(context).textTheme.titleLarge?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              _buildBody(context),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBody(BuildContext context) {
    switch (_step) {
      case _BackupStep.initial:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Select a Workout Tracker .json backup exported from your other phone to restore your workouts, templates, custom exercises, body weight log, and settings.',
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
            ),
            const SizedBox(height: 20),
            FilledButton.icon(
              onPressed: _pickBackupFile,
              icon: const Icon(Icons.folder_open),
              label: const Text('Choose Backup File (.json)'),
            ),
          ],
        );

      case _BackupStep.loading:
      case _BackupStep.importing:
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 28),
          child: Column(
            children: [
              const CircularProgressIndicator(),
              const SizedBox(height: 16),
              Text(
                _step == _BackupStep.loading
                    ? 'Reading backup file...'
                    : 'Restoring workouts & rebuilding PRs...',
              ),
            ],
          ),
        );

      case _BackupStep.preview:
        final preview = _preview!;
        final exportedDateStr = preview.exportedAt != null
            ? DateFormat.yMMMd().add_jm().format(preview.exportedAt!.toLocal())
            : 'Unknown date';

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_fileName != null)
              Text(
                _fileName!,
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
              ),
            const SizedBox(height: 8),
            Card(
              elevation: 0,
              color: Theme.of(context).colorScheme.surfaceContainerHighest,
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _summaryRow('Exported', exportedDateStr),
                    _summaryRow('Workouts', '${preview.workoutCount}'),
                    _summaryRow('Templates', '${preview.templateCount}'),
                    _summaryRow(
                        'Custom Exercises', '${preview.customExerciseCount}'),
                    _summaryRow(
                        'Body Weight Entries', '${preview.bodyWeightLogCount}'),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 14),
            Text(
              'Import Mode',
              style: Theme.of(context)
                  .textTheme
                  .titleSmall
                  ?.copyWith(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 6),
            RadioGroup<BackupImportMode>(
              groupValue: _mode,
              onChanged: (val) {
                if (val != null) setState(() => _mode = val);
              },
              child: const Column(
                children: [
                  RadioListTile<BackupImportMode>(
                    value: BackupImportMode.replace,
                    contentPadding: EdgeInsets.zero,
                    title: Text('Replace all data'),
                    subtitle: Text(
                      'Best when migrating to a new phone. Replaces existing workouts, templates & settings.',
                    ),
                  ),
                  RadioListTile<BackupImportMode>(
                    value: BackupImportMode.merge,
                    contentPadding: EdgeInsets.zero,
                    title: Text('Merge with existing data'),
                    subtitle: Text(
                      'Keeps current workouts and skips duplicates from the backup.',
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: _pickBackupFile,
                    child: const Text('Choose Another'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton(
                    onPressed: _runImport,
                    child: Text(
                      _mode == BackupImportMode.replace
                          ? 'Replace & Restore'
                          : 'Merge Backup',
                    ),
                  ),
                ),
              ],
            ),
          ],
        );

      case _BackupStep.complete:
        final res = _result!;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Icon(Icons.check_circle, color: Colors.green, size: 48),
            const SizedBox(height: 12),
            Text(
              'Backup Imported!',
              textAlign: TextAlign.center,
              style: Theme.of(context)
                  .textTheme
                  .titleMedium
                  ?.copyWith(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 12),
            Card(
              elevation: 0,
              color: Theme.of(context).colorScheme.surfaceContainerHighest,
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  children: [
                    _summaryRow(
                      'Workouts imported',
                      '${res.workoutsImported}'
                          '${res.workoutsSkipped > 0 ? ' (${res.workoutsSkipped} skipped)' : ''}',
                    ),
                    _summaryRow(
                      'Templates imported',
                      '${res.templatesImported}'
                          '${res.templatesSkipped > 0 ? ' (${res.templatesSkipped} skipped)' : ''}',
                    ),
                    _summaryRow('Exercises added', '${res.exercisesAdded}'),
                    _summaryRow(
                      'Weight entries imported',
                      '${res.bodyWeightEntriesImported}',
                    ),
                    if (res.preferencesRestored)
                      _summaryRow('Profile settings', 'Restored'),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Done'),
            ),
          ],
        );

      case _BackupStep.error:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Icon(
              Icons.error_outline,
              color: Theme.of(context).colorScheme.error,
              size: 44,
            ),
            const SizedBox(height: 12),
            Text(
              _errorMessage ?? 'Could not import backup.',
              textAlign: TextAlign.center,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
            const SizedBox(height: 16),
            FilledButton.tonal(
              onPressed: _pickBackupFile,
              child: const Text('Try Another File'),
            ),
          ],
        );
    }
  }

  Widget _summaryRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label),
          Text(
            value,
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
        ],
      ),
    );
  }
}
