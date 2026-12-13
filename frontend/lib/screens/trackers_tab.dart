import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import '../models/models.dart';
import '../services/api_client.dart';
import '../services/step_counter_service.dart';
import '../theme/app_theme.dart';

class TrackersTab extends StatefulWidget {
  final ApiClient api;
  final String selectedDate;
  final TrackerDailyState? state;
  final VoidCallback onChanged;
  final Future<void> Function()? onRefresh;
  final StepCounterController? stepController;
  final VoidCallback? onBackToToday;

  const TrackersTab({
    super.key,
    required this.api,
    required this.selectedDate,
    required this.state,
    required this.onChanged,
    this.onRefresh,
    this.stepController,
    this.onBackToToday,
  });

  @override
  State<TrackersTab> createState() => _TrackersTabState();
}

class _TrackersTabState extends State<TrackersTab> {
  final ImagePicker _picker = ImagePicker();
  Timer? _ticker;
  int _selectedFastHours = 16;
  List<ProgressPhoto> _photos = [];
  bool _uploadingPhoto = false;

  @override
  void initState() {
    super.initState();
    _loadPhotos();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (widget.state?.activeFasting != null && mounted) {
        setState(() {});
      }
    });
  }

  Future<void> _loadPhotos() async {
    try {
      final list = await widget.api.getProgressPhotos();
      if (mounted) setState(() => _photos = list);
    } catch (_) {}
  }

  Future<void> _addProgressPhoto(ImageSource source, TrackerDailyState t) async {
    try {
      final picked = await _picker.pickImage(
        source: source,
        maxWidth: 960,
        imageQuality: 78,
        requestFullMetadata: false,
      );
      if (picked == null) return;
      final bytes = await picked.readAsBytes();
      final noteCtrl = TextEditingController();
      final wCtrl = TextEditingController(text: t.currentWeightKg.toStringAsFixed(1));
      if (!mounted) return;
      final save = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Save Progress Photo'),
          content: SizedBox(
            width: 340,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: Image.memory(bytes, height: 160, width: 340, fit: BoxFit.cover),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: wCtrl,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(labelText: 'Weight (kg)'),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: noteCtrl,
                    decoration: const InputDecoration(labelText: 'Note (e.g. Week 2 morning check-in)'),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Save Photo')),
          ],
        ),
      );
      if (save != true) {
        noteCtrl.dispose();
        wCtrl.dispose();
        return;
      }
      setState(() => _uploadingPhoto = true);
      await widget.api.uploadProgressPhoto(
        imageBase64: base64Encode(bytes),
        diaryDate: widget.selectedDate,
        weightKg: double.tryParse(wCtrl.text),
        note: noteCtrl.text.trim(),
      );
      noteCtrl.dispose();
      wCtrl.dispose();
      await _loadPhotos();
      widget.onChanged();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Photo upload failed: $e')));
      }
    } finally {
      if (mounted) setState(() => _uploadingPhoto = false);
    }
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  String _formatDuration(Duration d) {
    final abs = d.isNegative ? Duration.zero : d;
    final h = abs.inHours.toString().padLeft(2, '0');
    final m = (abs.inMinutes % 60).toString().padLeft(2, '0');
    final s = (abs.inSeconds % 60).toString().padLeft(2, '0');
    return '$h:$m:$s';
  }

  Future<void> _promptWeight(TrackerDailyState t) async {
    final ctrl = TextEditingController(text: t.currentWeightKg.toStringAsFixed(1));
    final targetCtrl = TextEditingController(text: t.targetWeightKg.toStringAsFixed(1));
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Log Weight & Target'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(controller: ctrl, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'Current Weight (kg)')),
            const SizedBox(height: 10),
            TextField(controller: targetCtrl, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'Target Weight (kg)')),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Save')),
        ],
      ),
    );
    if (ok == true) {
      final w = double.tryParse(ctrl.text);
      final tg = double.tryParse(targetCtrl.text);
      if (w != null && w > 0) {
        await widget.api.logWeight(date: widget.selectedDate, weightKg: w, targetWeightKg: tg);
        widget.onChanged();
      }
    }
  }

  Future<void> _promptSleep(TrackerDailyState t) async {
    final hrsCtrl = TextEditingController(text: (t.sleepHours > 0 ? t.sleepHours : 7.5).toStringAsFixed(1));
    String quality = t.sleepQuality;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: const Text('Log Sleep'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(controller: hrsCtrl, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'Hours Slept')),
              const SizedBox(height: 10),
              DropdownButtonFormField<String>(
                initialValue: quality,
                decoration: const InputDecoration(labelText: 'Quality'),
                items: const [
                  DropdownMenuItem(value: 'Great', child: Text('Great')),
                  DropdownMenuItem(value: 'Good', child: Text('Good')),
                  DropdownMenuItem(value: 'Fair', child: Text('Fair')),
                  DropdownMenuItem(value: 'Poor', child: Text('Poor')),
                ],
                onChanged: (v) => setD(() => quality = v ?? 'Good'),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Save')),
          ],
        ),
      ),
    );
    if (ok == true) {
      final h = double.tryParse(hrsCtrl.text);
      if (h != null && h >= 0 && h <= 24) {
        await widget.api.logSleep(date: widget.selectedDate, durationHours: h, quality: quality);
        widget.onChanged();
      }
    }
  }

  bool get _isToday =>
      widget.selectedDate == DateTime.now().toIso8601String().substring(0, 10);

  Future<void> _applyManualStepDelta(TrackerDailyState t, int delta) async {
    final nextSteps = math.max(0, t.steps + delta);
    await widget.api.updateSteps(date: widget.selectedDate, deltaSteps: delta);
    if (_isToday) {
      await widget.stepController?.onManualStepsUpdated(newTodaySteps: nextSteps);
    }
    widget.onChanged();
  }

  Future<void> _promptSteps(TrackerDailyState t) async {
    final ctrl = TextEditingController(text: t.steps.toString());
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Set Steps'),
        content: TextField(controller: ctrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Total Steps Today')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Save')),
        ],
      ),
    );
    if (ok == true) {
      final s = int.tryParse(ctrl.text);
      if (s != null && s >= 0) {
        await widget.api.updateSteps(date: widget.selectedDate, steps: s);
        if (_isToday) {
          await widget.stepController?.onManualStepsUpdated(newTodaySteps: s);
        }
        widget.onChanged();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.state;
    if (t == null) {
      return const Center(child: CircularProgressIndicator());
    }
    final cs = Theme.of(context).colorScheme;

    final cards = <Widget>[
      if (!_isToday)
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: cs.secondaryContainer.withValues(alpha: 0.55),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            children: [
              Icon(Icons.auto_awesome, size: 16, color: cs.secondary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Editing trackers for past date: ${widget.selectedDate}',
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                ),
              ),
              if (widget.onBackToToday != null)
                TextButton(
                  style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
                  onPressed: widget.onBackToToday,
                  child: const Text('Today'),
                ),
            ],
          ),
        ),
      _buildWaterCard(t, cs),
      _buildFastingCard(t, cs),
      _buildStepsCard(t, cs),
      _buildWeightCard(t, cs),
      _buildSleepCard(t, cs),
      _buildProgressPhotosCard(t, cs),
    ];

    return RefreshIndicator(
      onRefresh: () async {
        if (widget.onRefresh != null) {
          await widget.onRefresh!();
        } else {
          widget.onChanged();
        }
      },
      child: LayoutBuilder(
        builder: (context, constraints) {
          final cols = constraints.maxWidth >= 900 ? 2 : 1;
          if (cols == 1) {
            return ListView.separated(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 108),
              itemCount: cards.length,
              separatorBuilder: (_, _) => const SizedBox(height: 12),
              itemBuilder: (_, i) => cards[i],
            );
          }
          return SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 108),
            child: Wrap(
              spacing: 14,
              runSpacing: 14,
              children: cards
                  .map((c) => SizedBox(width: (constraints.maxWidth - 46) / 2, child: c))
                  .toList(),
            ),
          );
        },
      ),
    );
  }

  Widget _buildWaterCard(TrackerDailyState t, ColorScheme cs) {
    final pct = t.waterGoalMl > 0 ? (t.waterMl / t.waterGoalMl).clamp(0.0, 1.0) : 0.0;
    final glasses = (t.waterMl / 250.0).toStringAsFixed(1);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.water_drop_rounded, color: Colors.blue.shade500),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text('Water Tracker', overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                ),
                const SizedBox(width: 8),
                Text('${t.waterMl} / ${t.waterGoalMl} ml', style: const TextStyle(fontWeight: FontWeight.w700)),
              ],
            ),
            const SizedBox(height: 8),
            LinearProgressIndicator(value: pct, minHeight: 8, borderRadius: BorderRadius.circular(6)),
            const SizedBox(height: 8),
            Text('$glasses glasses (250 ml each)', style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              children: [
                FilledButton.tonalIcon(
                  onPressed: () async {
                    await widget.api.updateWater(date: widget.selectedDate, deltaMl: 250);
                    widget.onChanged();
                  },
                  icon: const Icon(Icons.add, size: 16),
                  label: const Text('250 ml'),
                ),
                FilledButton.tonalIcon(
                  onPressed: () async {
                    await widget.api.updateWater(date: widget.selectedDate, deltaMl: 500);
                    widget.onChanged();
                  },
                  icon: const Icon(Icons.add, size: 16),
                  label: const Text('500 ml'),
                ),
                OutlinedButton(
                  onPressed: t.waterMl <= 0
                      ? null
                      : () async {
                          await widget.api.updateWater(date: widget.selectedDate, deltaMl: -250);
                          widget.onChanged();
                        },
                  child: const Text('-250 ml'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFastingCard(TrackerDailyState t, ColorScheme cs) {
    final active = t.activeFasting;
    final elapsed = active != null ? DateTime.now().difference(active.startedAt) : Duration.zero;
    final remaining = active != null ? active.targetEndAt.difference(DateTime.now()) : Duration.zero;
    final progress = active != null
        ? (elapsed.inSeconds / (active.fastingHours * 3600)).clamp(0.0, 1.0)
        : 0.0;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.timer_outlined, color: cs.primary),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text('Intermittent Fasting', overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                ),
                if (active != null) ...[
                  const SizedBox(width: 8),
                  Chip(label: Text(active.planName), visualDensity: VisualDensity.compact),
                ],
              ],
            ),
            const SizedBox(height: 10),
            if (active != null) ...[
              LinearProgressIndicator(value: progress, minHeight: 8, borderRadius: BorderRadius.circular(6)),
              const SizedBox(height: 10),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(_formatDuration(elapsed), style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: cs.primary)),
                      Text('Elapsed', style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant)),
                    ],
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(_formatDuration(remaining), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                      Text('Remaining', style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant)),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: () async {
                    await widget.api.endFasting();
                    widget.onChanged();
                  },
                  child: const Text('End Fast'),
                ),
              ),
            ] else ...[
              Wrap(
                spacing: 6,
                children: [12, 14, 16, 18, 20]
                    .map(
                      (h) => ChoiceChip(
                        label: Text('$h:${24 - h}'),
                        selected: _selectedFastHours == h,
                        onSelected: (_) => setState(() => _selectedFastHours = h),
                      ),
                    )
                    .toList(),
              ),
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: () async {
                    await widget.api.startFasting(
                      planName: '$_selectedFastHours:${24 - _selectedFastHours}',
                      fastingHours: _selectedFastHours,
                    );
                    widget.onChanged();
                  },
                  icon: const Icon(Icons.play_arrow),
                  label: Text('Start $_selectedFastHours:${24 - _selectedFastHours} Fast'),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildStepsCard(TrackerDailyState t, ColorScheme cs) {
    final controller = widget.stepController;
    if (controller == null) {
      return _buildStepsCardContent(t, cs, null);
    }
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) => _buildStepsCardContent(t, cs, controller),
    );
  }

  Widget _buildStepsCardContent(
    TrackerDailyState t,
    ColorScheme cs,
    StepCounterController? sc,
  ) {
    final pct = t.stepsGoal > 0 ? (t.steps / t.stepsGoal).clamp(0.0, 1.0) : 0.0;
    final syncedAt = sc?.lastSyncedAt;
    final syncedTimeLabel = syncedAt == null
        ? null
        : '${syncedAt.hour.toString().padLeft(2, '0')}:${syncedAt.minute.toString().padLeft(2, '0')}';

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.directions_walk, color: cs.secondary),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text('Steps Tracker', overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                ),
                const SizedBox(width: 8),
                Text('${t.steps} / ${t.stepsGoal}', style: const TextStyle(fontWeight: FontWeight.w700)),
              ],
            ),
            const SizedBox(height: 8),
            LinearProgressIndicator(value: pct, minHeight: 8, borderRadius: BorderRadius.circular(6)),
            const SizedBox(height: 8),
            Text(
              '${t.stepsDistanceKm.toStringAsFixed(2)} km · -${t.stepsCaloriesBurned.toStringAsFixed(0)} kcal burned',
              style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
            ),
            if (sc != null && sc.supported) ...[
              const SizedBox(height: 10),
              if (sc.isActive)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  decoration: BoxDecoration(
                    color: Theme.of(context).brightness == Brightness.dark
                        ? MensuraTokens.surfaceMutedDark
                        : MensuraTokens.surfaceMutedLight,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: Theme.of(context).brightness == Brightness.dark
                          ? MensuraTokens.borderDark
                          : MensuraTokens.borderLight,
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.sensors, size: 16, color: cs.secondary),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          syncedTimeLabel != null
                              ? 'Phone step counter active · Synced $syncedTimeLabel'
                              : 'Phone step counter active',
                          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: cs.onSurface),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Sync phone steps now',
                        visualDensity: VisualDensity.compact,
                        onPressed: sc.syncing || !_isToday
                            ? null
                            : () => sc.syncNow(existingTodaySteps: t.steps),
                        icon: sc.syncing
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              )
                            : const Icon(Icons.sync, size: 18),
                      ),
                      TextButton(
                        style: TextButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                        ),
                        onPressed: () => sc.setPaused(true),
                        child: const Text('Pause'),
                      ),
                    ],
                  ),
                )
              else if (sc.paused)
                Wrap(
                  spacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      'Phone step auto-sync paused',
                      style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                    ),
                    FilledButton.tonalIcon(
                      onPressed: () => sc.setPaused(
                        false,
                        existingTodaySteps: _isToday ? t.steps : 0,
                      ),
                      icon: const Icon(Icons.play_arrow, size: 16),
                      label: const Text('Resume Auto-Sync'),
                    ),
                  ],
                )
              else
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      sc.statusMessage ??
                          'Connect your phone step sensor to track steps automatically.',
                      style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 8,
                      children: [
                        FilledButton.tonalIcon(
                          onPressed: sc.permanentlyDenied
                              ? () => sc.openSettings()
                              : () => sc.requestPermissionAndStart(
                                    existingTodaySteps: _isToday ? t.steps : 0,
                                  ),
                          icon: Icon(
                            sc.permanentlyDenied ? Icons.settings : Icons.sensors,
                            size: 16,
                          ),
                          label: Text(
                            sc.permanentlyDenied
                                ? 'Open Settings'
                                : 'Sync Phone Steps',
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              if (sc.statusMessage != null && sc.isActive) ...[
                const SizedBox(height: 4),
                Text(
                  sc.statusMessage!,
                  style: TextStyle(fontSize: 11, color: cs.error),
                ),
              ],
            ],
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              children: [
                FilledButton.tonal(
                  onPressed: () => _applyManualStepDelta(t, 1000),
                  child: const Text('+1,000'),
                ),
                FilledButton.tonal(
                  onPressed: () => _applyManualStepDelta(t, 2500),
                  child: const Text('+2,500'),
                ),
                OutlinedButton(
                  onPressed: () => _promptSteps(t),
                  child: const Text('Set Steps'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildWeightCard(TrackerDailyState t, ColorScheme cs) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.monitor_weight_outlined, color: cs.primary),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text('Weight & BMI', overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                ),
                TextButton(onPressed: () => _promptWeight(t), child: const Text('Update')),
              ],
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 12,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              alignment: WrapAlignment.spaceBetween,
              children: [
                Text('${t.currentWeightKg.toStringAsFixed(1)} kg', style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
                Chip(label: Text('BMI ${t.bmi.toStringAsFixed(1)}')),
                Text('Target ${t.targetWeightKg.toStringAsFixed(1)} kg', style: TextStyle(color: cs.onSurfaceVariant)),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSleepCard(TrackerDailyState t, ColorScheme cs) {
    final pct = t.sleepGoalHours > 0 ? (t.sleepHours / t.sleepGoalHours).clamp(0.0, 1.0) : 0.0;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.bedtime_outlined, color: Colors.indigo.shade400),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text('Sleep Tracker', overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                ),
                TextButton(onPressed: () => _promptSleep(t), child: const Text('Log Sleep')),
              ],
            ),
            const SizedBox(height: 6),
            LinearProgressIndicator(value: pct, minHeight: 8, borderRadius: BorderRadius.circular(6)),
            const SizedBox(height: 8),
            Text(
              '${t.sleepHours.toStringAsFixed(1)} / ${t.sleepGoalHours.toStringAsFixed(1)} hrs · Quality: ${t.sleepQuality}',
              style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildProgressPhotosCard(TrackerDailyState t, ColorScheme cs) {
    final earliest = _photos.length >= 2 ? _photos.last : null;
    final latest = _photos.isNotEmpty ? _photos.first : null;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.photo_camera_front_outlined, color: cs.primary),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text('Daily Progress Photos', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                ),
                Text('${_photos.length} saved', style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              'Track daily physique changes & compare your Day 1 vs latest progress.',
              style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (!kIsWeb)
                  FilledButton.icon(
                    onPressed: _uploadingPhoto ? null : () => _addProgressPhoto(ImageSource.camera, t),
                    icon: const Icon(Icons.photo_camera, size: 18),
                    label: const Text('Take Daily Photo'),
                  ),
                FilledButton.tonalIcon(
                  onPressed: _uploadingPhoto ? null : () => _addProgressPhoto(ImageSource.gallery, t),
                  icon: const Icon(Icons.add_photo_alternate_outlined, size: 18),
                  label: Text(kIsWeb ? 'Upload Progress Photo' : 'Gallery'),
                ),
              ],
            ),
            if (_uploadingPhoto) ...[
              const SizedBox(height: 8),
              const LinearProgressIndicator(minHeight: 2),
            ],
            if (earliest != null && latest != null) ...[
              const SizedBox(height: 12),
              const Text('Transformation Comparison', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(child: _photoComparisonTile('First (${earliest.diaryDate})', earliest, cs)),
                  const SizedBox(width: 10),
                  Expanded(child: _photoComparisonTile('Latest (${latest.diaryDate})', latest, cs)),
                ],
              ),
            ],
            if (_photos.isNotEmpty) ...[
              const SizedBox(height: 12),
              SizedBox(
                height: 104,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: _photos.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 8),
                  itemBuilder: (_, idx) {
                    final p = _photos[idx];
                    final bytes = base64Decode(p.imageBase64);
                    return GestureDetector(
                      onTap: () => showDialog(
                        context: context,
                        builder: (ctx) => AlertDialog(
                          title: Text('${p.diaryDate}${p.weightKg != null ? ' · ${p.weightKg!.toStringAsFixed(1)} kg' : ''}'),
                          content: SizedBox(
                            width: 340,
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(12),
                                  child: Image.memory(bytes, height: 260, width: 340, fit: BoxFit.contain),
                                ),
                                if (p.note.isNotEmpty) ...[
                                  const SizedBox(height: 8),
                                  Text(p.note),
                                ],
                              ],
                            ),
                          ),
                          actions: [
                            TextButton(
                              onPressed: () async {
                                await widget.api.deleteProgressPhoto(p.id);
                                if (ctx.mounted) Navigator.pop(ctx);
                                await _loadPhotos();
                                widget.onChanged();
                              },
                              child: const Text('Delete'),
                            ),
                            FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close')),
                          ],
                        ),
                      ),
                      child: SizedBox(
                        width: 86,
                        child: Column(
                          children: [
                            ClipRRect(
                              borderRadius: BorderRadius.circular(12),
                              child: Image.memory(bytes, width: 86, height: 78, fit: BoxFit.cover),
                            ),
                            const SizedBox(height: 2),
                            Text(p.diaryDate.substring(5), style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600)),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _photoComparisonTile(String label, ProgressPhoto p, ColorScheme cs) {
    final bytes = base64Decode(p.imageBase64);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: Image.memory(bytes, height: 120, width: double.infinity, fit: BoxFit.cover),
        ),
        const SizedBox(height: 4),
        Text(label, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700)),
        if (p.weightKg != null)
          Text('${p.weightKg!.toStringAsFixed(1)} kg', style: TextStyle(fontSize: 11, color: cs.primary)),
      ],
    );
  }
}
