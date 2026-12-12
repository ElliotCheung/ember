import 'dart:async';

import 'package:fluent_ui/fluent_ui.dart';

import '../../hub.dart';
import '../../hw/cooling.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/kit.dart';

/// Fan behaviour and processor power. Both are a choice between presets
/// that the firmware itself supplies; Ember has no curve editor and no
/// fixed fan speed.
class CoolingPage extends StatelessWidget {
  final Hub hub;
  const CoolingPage({super.key, required this.hub});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: hub,
    builder: (context, _) {
      final state = hub.cooling;
      return PageFrame(
        title: 'Cooling',
        lead:
            'Fan behaviour and processor power, from the presets built into '
            'this NUC\'s firmware.',
        actions: [
          Tooltip(
            message: 'Read this computer again',
            child: IconButton(
              key: const ValueKey('cooling-refresh'),
              icon: const Icon(AppIcons.refresh, size: 16),
              onPressed: hub.busy ? null : () => unawaited(hub.refresh()),
            ),
          ),
        ],
        children: state == null
            ? const [Center(child: ProgressRing())]
            : [
                _live(context, state),
                ..._fans(context, state),
                ..._power(context, state),
                if (state.problems.isNotEmpty) ...[
                  const SectionTitle('Could not be read'),
                  for (final entry in state.problems.entries)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Text(
                        '${entry.key}: ${entry.value}',
                        style: context.caption,
                      ),
                    ),
                ],
              ],
      );
    },
  );

  Widget _live(BuildContext context, CoolingState state) {
    final reading = hub.reading;
    final fans = reading.fans.isNotEmpty ? reading.fans : state.fans;
    final temps = reading.temperatures ?? state.temperatures;
    final tiles = [
      for (final fan in fans)
        Stat(
          label: fan.name,
          value: '${fan.rpm}',
          unit: 'rpm',
          icon: AppIcons.cooling,
        ),
      if (temps != null) ...[
        if (temps.cpu > 0)
          Stat(
            label: 'Processor',
            value: '${temps.cpu}',
            unit: '°C',
            icon: AppIcons.temperature,
          ),
        if (temps.dgpu > 0)
          Stat(
            label: 'Graphics card',
            value: '${temps.dgpu}',
            unit: '°C',
            icon: AppIcons.temperature,
          ),
      ] else ...[
        for (final gpu in reading.gpus)
          if (gpu.celsius != null)
            Stat(
              label: gpu.name,
              value: '${gpu.celsius}',
              unit: '°C',
              icon: AppIcons.temperature,
            ),
        if (reading.zone != null)
          Stat(
            label: 'Warmest thermal zone',
            value: reading.zone!.toStringAsFixed(0),
            unit: '°C',
            note: 'As Windows reports it',
            icon: AppIcons.temperature,
          ),
      ],
    ];
    if (tiles.isEmpty) return const SizedBox.shrink();
    return TileGrid(minWidth: 180, children: tiles);
  }

  List<Widget> _fans(BuildContext context, CoolingState state) {
    final block = state.fanBlock;
    return [
      const SectionTitle(
        'Fan mode',
        note:
            'Ember hands the fan controller the firmware\'s own preset, '
            'unchanged, and reads it back. After a restart the NUC starts '
            'from its BIOS setting again.',
      ),
      if (block != null && state.elevated) ...[
        Notice(block, icon: AppIcons.info),
        const SizedBox(height: 12),
      ],
      if (state.fixedSpeed) ...[
        const Notice(
          'Another program has pinned a fan to a fixed speed. Choosing a '
          'mode here puts the firmware\'s curve back.',
          icon: AppIcons.warning,
          tone: ChipTone.warn,
        ),
        const SizedBox(height: 12),
      ],
      if (state.modes.isNotEmpty)
        TileGrid(
          children: [
            for (final mode in state.modes)
              ChoiceCard(
                key: ValueKey('fan-mode-$mode'),
                title: fanModeNames[mode],
                note: fanModeNotes[mode],
                icon: const [
                  AppIcons.quiet,
                  AppIcons.balanced,
                  AppIcons.cool,
                ][mode],
                selected: state.activeMode == mode,
                chips: [
                  if (state.activeMode == mode)
                    const StatusChip(
                      'Running now',
                      tone: ChipTone.ok,
                      icon: AppIcons.check,
                    ),
                  if (state.biosMode == mode) const StatusChip('BIOS setting'),
                ],
                onPressed: block != null || hub.busy || state.activeMode == mode
                    ? null
                    : () => _chooseFan(context, mode),
              ),
          ],
        ),
      if (state.modes.isNotEmpty &&
          state.activeMode == null &&
          state.table != null)
        Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Text(
            'The fan curve in use now matches none of these presets, so none '
            'is marked as running.',
            style: context.caption,
          ),
        ),
    ];
  }

  List<Widget> _power(BuildContext context, CoolingState state) {
    final block = state.powerBlock;
    final limit = state.limit;
    final active = state.activeProfile;
    return [
      const SectionTitle(
        'Processor power',
        note:
            'How much power the processor may draw: steadily, and in short '
            'bursts. The processor forgets this at every restart and starts '
            'from the BIOS setting.',
      ),
      if (block != null && state.elevated) ...[
        Notice(block, icon: AppIcons.info),
        const SizedBox(height: 12),
      ],
      if (state.profiles.isNotEmpty)
        TileGrid(
          children: [
            for (final profile in state.profiles)
              ChoiceCard(
                key: ValueKey('power-${profile.name}'),
                title: profile.label,
                note:
                    '${profile.pl1} W steady, ${profile.pl2} W in bursts of '
                    'up to ${profile.tau} s',
                icon: switch (profile.name.toUpperCase()) {
                  'MAX PERFORMANCE' => AppIcons.performance,
                  'LOW POWER' => AppIcons.quiet,
                  _ => AppIcons.balanced,
                },
                selected: identical(active, profile),
                chips: [
                  if (identical(active, profile))
                    const StatusChip(
                      'Running now',
                      tone: ChipTone.ok,
                      icon: AppIcons.check,
                    ),
                  if (profile.biosDefault) const StatusChip('BIOS setting'),
                ],
                onPressed:
                    block != null || hub.busy || identical(active, profile)
                    ? null
                    : () => _choosePower(context, profile),
              ),
          ],
        ),
      if (limit != null)
        Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Text(
            'The processor is set to ${limit.pl1} W steady and ${limit.pl2} W '
            'in bursts${limit.tau == null ? '' : ' of up to ${limit.tau} s'}'
            '${active == null && state.profiles.isNotEmpty ? ', which matches none of these presets' : ''}.',
            key: const ValueKey('power-now'),
            style: context.caption,
          ),
        ),
    ];
  }

  /// The first fan or power change of a run is confirmed; later ones go
  /// straight through.
  Future<bool> _confirm(
    BuildContext context, {
    required String title,
    required String body,
    required String action,
  }) async {
    if (hub.confirmedCooling) return true;
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => ContentDialog(
        title: Text(title, style: context.serif(20)),
        content: Text(body, style: context.body),
        actions: [
          Button(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: const ValueKey('confirm-cooling'),
            onPressed: () => Navigator.pop(context, true),
            child: Text(action),
          ),
        ],
      ),
    );
    if (yes == true) hub.confirmedCooling = true;
    return yes == true;
  }

  Future<void> _chooseFan(BuildContext context, int mode) async {
    final name = fanModeNames[mode];
    final ok = await _confirm(
      context,
      title: 'Switch the fans to $name?',
      body:
          'Ember sends the firmware\'s own $name preset to the fan '
          'controller through Intel\'s NUC Performance Driver, then reads it '
          'back. Keep an eye on the temperatures on this page for a few '
          'minutes afterwards. Restarting the computer undoes it.',
      action: 'Switch to $name',
    );
    if (!ok || !context.mounted) return;
    final problem = await hub.chooseFanMode(mode);
    if (!context.mounted) return;
    if (problem != null) {
      showProblem(context, 'The fan mode did not change', help: problem);
    } else if (hub.cooling?.activeMode == mode) {
      showToast(context, 'The fans are on $name');
    } else {
      showProblem(
        context,
        'The fan controller did not take $name',
        help:
            'Ember sent the preset, but the curve it read back is not that '
            'one. Nothing else was changed.',
      );
    }
  }

  Future<void> _choosePower(BuildContext context, PowerProfile profile) async {
    final ok = await _confirm(
      context,
      title: 'Switch processor power to ${profile.label}?',
      body:
          'Ember sets the processor to ${profile.pl1} W steady and '
          '${profile.pl2} W in bursts, the firmware\'s own ${profile.label} '
          'figures, then reads them back. Restarting the computer undoes it.',
      action: 'Switch to ${profile.label}',
    );
    if (!ok || !context.mounted) return;
    final problem = await hub.choosePower(profile.name);
    if (!context.mounted) return;
    if (problem != null) {
      showProblem(context, 'Processor power did not change', help: problem);
    } else {
      showToast(context, 'Processor power is on ${profile.label}');
    }
  }
}
