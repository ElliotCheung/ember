import 'dart:async';

import 'package:fluent_ui/fluent_ui.dart';

import '../../hub.dart';
import '../../hw/cooling.dart';
import '../../hw/monitor.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/fan_art.dart';
import '../widgets/kit.dart';
import '../widgets/stale_note.dart';

/// Fan behaviour and processor power. Both are a choice between presets
/// that the firmware itself supplies. The fans can also be held at one
/// level, in percent; Ember has no curve editor.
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
            'this NUC\'s firmware, and a fixed fan level when you want one.',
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
            ? [
                // Still reading, or read and got no answer: never a ring
                // that turns for good.
                if (hub.coolingProblem == null || hub.busy)
                  const Center(child: ProgressRing())
                else
                  Notice(
                    key: const ValueKey('cooling-unread'),
                    title: const Text(
                      'Ember could not read this computer\'s fans and power.',
                    ),
                    content: Text(hub.coolingProblem!),
                    icon: AppIcons.warning,
                    tone: ChipTone.warn,
                    action: Button(
                      key: const ValueKey('cooling-read-again'),
                      onPressed: () => unawaited(hub.refresh()),
                      child: const Text('Read again'),
                    ),
                  ),
              ]
            : [
                if (hub.coolingProblem != null) ...[
                  Notice(
                    key: const ValueKey('cooling-unread'),
                    title: const Text(
                      'Ember could not read the fans and power again. What '
                      'is below is as it was last read.',
                    ),
                    content: Text(hub.coolingProblem!),
                    icon: AppIcons.warning,
                    tone: ChipTone.warn,
                  ),
                  const SizedBox(height: 12),
                ],
                StaleNote(hub),
                if (hub.lastChoice case final last?) ...[
                  _lastChoice(context, state, last),
                  const SizedBox(height: 12),
                ],
                // A new reading builds these numbers again, not the page.
                ValueListenableBuilder<Reading>(
                  valueListenable: hub.readingNow,
                  builder: (context, reading, _) =>
                      _live(context, state, reading),
                ),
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

  /// The computer is on other settings than were last chosen here, as after
  /// a restart. Ember says so and offers them; it never applies them itself.
  Widget _lastChoice(
    BuildContext context,
    CoolingState state,
    LastChoice last,
  ) {
    final mode = state.activeMode;
    final now = [
      if (hub.choices?.fanChoice != null && !state.fixedSpeed)
        mode == null
            ? 'the fans follow none of the firmware\'s modes'
            : 'the fans are on ${fanModeName(mode)}',
      if (hub.choices?.powerChoice != null)
        switch (state.activeProfile) {
          null => 'processor power matches no preset',
          final profile => 'processor power is on ${profile.label}',
        },
    ].join(' and ');
    return Notice(
      key: const ValueKey('last-choice'),
      title: const Text(
        'This NUC is not on the settings you last chose in Ember.',
      ),
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Now $now.'
            '${last.possible ? ' You last chose ${last.names}.' : ''} '
            'A restart does this: the NUC starts from its BIOS settings.'
            '${last.gone.isEmpty ? '' : ' You also chose ${last.gone.join(' and ')}, which the firmware no longer '
                      'lists the way it did, so Ember does not offer it.'}',
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (last.possible)
                Button(
                  key: const ValueKey('last-choice-put-back'),
                  onPressed: hub.busy ? null : () => _putBack(context, last),
                  child: Text('Put ${last.names} back'),
                ),
              Button(
                key: const ValueKey('last-choice-forget'),
                onPressed: hub.busy ? null : hub.forgetLastChoice,
                child: const Text('Forget'),
              ),
            ],
          ),
        ],
      ),
      icon: AppIcons.info,
    );
  }

  Future<void> _putBack(BuildContext context, LastChoice last) async {
    final problem = await hub.putLastChoiceBack();
    if (!context.mounted) return;
    if (problem != null) {
      showLastingProblem(
        context,
        'Your last settings were not all put back',
        help: problem,
        details: hub.tries.detailsOf(problem),
      );
    } else {
      showToast(context, 'Back on ${last.names}');
    }
  }

  Widget _live(BuildContext context, CoolingState state, Reading reading) {
    final fans = reading.fans.isNotEmpty ? reading.fans : state.fans;
    final temps = reading.temperatures ?? state.temperatures;
    final level = state.fanLevel;
    final tiles = [
      for (final fan in fans)
        PictureStat(
          picture: FanSketch(rpm: fan.rpm, held: state.fixedSpeed),
          label: fan.name,
          value: '${fan.rpm}',
          unit: 'rpm',
          note: level != null
              ? 'Held at $level %'
              : fan.rpm == 0
              ? 'Standing still'
              : null,
        ),
      if (temps != null) ...[
        if (temps.cpu > 0)
          PictureStat(
            picture: ThermoSketch(celsius: temps.cpu),
            label: 'Processor',
            value: '${temps.cpu}',
            unit: '°C',
          ),
        if (temps.dgpu > 0)
          PictureStat(
            picture: ThermoSketch(celsius: temps.dgpu),
            label: 'Graphics card',
            value: '${temps.dgpu}',
            unit: '°C',
          ),
      ] else ...[
        for (final gpu in reading.gpus)
          if (gpu.celsius != null)
            PictureStat(
              picture: ThermoSketch(celsius: gpu.celsius!),
              label: gpu.name,
              value: '${gpu.celsius}',
              unit: '°C',
            ),
        if (reading.zone != null)
          PictureStat(
            picture: ThermoSketch(celsius: reading.zone!.round()),
            label: 'Warmest thermal zone',
            value: reading.zone!.toStringAsFixed(0),
            unit: '°C',
            note: 'As Windows reports it',
          ),
      ],
    ];
    if (tiles.isEmpty) return const SizedBox.shrink();
    return TileGrid(minWidth: 230, children: tiles);
  }

  List<Widget> _fans(BuildContext context, CoolingState state) {
    final block = state.fanBlock;
    final held = state.fixedSpeed;
    final guard = hub.guard;
    return [
      const SectionTitle(
        'Fan mode',
        note:
            'Ember hands the fan controller the firmware\'s own preset, '
            'unchanged, and reads it back. After a restart the NUC starts '
            'from its BIOS setting again.',
      ),
      if (block != null && state.elevated) ...[
        Notice(title: Text(block), icon: AppIcons.info),
        const SizedBox(height: 12),
      ],
      if (guard != null) ...[
        Notice(
          key: const ValueKey('fan-guard'),
          title: Text(
            '${guard.blind ? 'Ember could no longer read the temperature at '
                      '${_clock(guard.at)}' : 'Ember read ${guard.celsius} °C at ${_clock(guard.at)}'} '
            '${guard.problem == null ? 'and put the fans back on automatic.' : 'and tried to put the fans back on automatic, but could '
                      'not: ${guard.problem}. It tries again at every reading.'}',
          ),
          icon: AppIcons.warning,
          tone: ChipTone.warn,
          action: Button(
            key: const ValueKey('fan-guard-ok'),
            onPressed: hub.dismissGuard,
            child: const Text('Got it'),
          ),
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
                leading: Breeze(
                  strength: mode + 1,
                  selected: !held && state.activeMode == mode,
                ),
                selected: !held && state.activeMode == mode,
                chips: [
                  if (!held && state.activeMode == mode)
                    const StatusChip(
                      'Running now',
                      tone: ChipTone.ok,
                      icon: AppIcons.check,
                    ),
                  if (state.biosMode == mode) const StatusChip('BIOS setting'),
                ],
                onPressed:
                    block != null ||
                        hub.busy ||
                        (!held && state.activeMode == mode)
                    ? null
                    : () => _chooseFan(context, mode),
              ),
          ],
        ),
      if (state.modes.isNotEmpty && held)
        Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Text(
            'The fans are held at a fixed level, so no mode is running. '
            'Choosing one lets go of the level.',
            key: const ValueKey('fan-held-note'),
            style: context.caption,
          ),
        )
      else if (state.modes.isNotEmpty &&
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
      if (state.modes.isNotEmpty) ...[
        const SectionTitle(
          'Fan level',
          note:
              'The controller takes a share of full speed, in percent, not a '
              'number of turns a minute. The speed that comes of it shows at '
              'the top of this page.',
        ),
        _FanLevel(hub: hub, state: state),
      ],
    ];
  }

  static String _clock(DateTime at) =>
      '${at.hour.toString().padLeft(2, '0')}:'
      '${at.minute.toString().padLeft(2, '0')}';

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
        Notice(title: Text(block), icon: AppIcons.info),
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
      builder: (context) => PaperDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          Button(
            autofocus: true,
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
      barrierColor: dialogScrim,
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
      showLastingProblem(
        context,
        'The fan mode did not change',
        help: problem,
        details: hub.tries.detailsOf(problem),
      );
    } else {
      showToast(context, 'The fans are on $name');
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
      showLastingProblem(
        context,
        'Processor power did not change',
        help: problem,
        details: hub.tries.detailsOf(problem),
      );
    } else {
      showToast(context, 'Processor power is on ${profile.label}');
    }
  }
}

/// Holding the fans at one level: a slider, the hold and the way back.
class _FanLevel extends StatefulWidget {
  final Hub hub;
  final CoolingState state;
  const _FanLevel({required this.hub, required this.state});

  @override
  State<_FanLevel> createState() => _FanLevelState();
}

class _FanLevelState extends State<_FanLevel> {
  late int _percent = widget.state.fanLevel ?? 60;

  @override
  void didUpdateWidget(_FanLevel old) {
    super.didUpdateWidget(old);
    final now = widget.state.fanLevel;
    if (now != null && now != old.state.fanLevel) _percent = now;
  }

  Future<void> _hold() async {
    final hub = widget.hub;
    final percent = _percent;
    final guarded = hub.reading.hottest != null;
    final yes =
        hub.confirmedHold ||
        await showDialog<bool>(
              context: context,
              builder: (context) => PaperDialog(
                title: Text('Hold the fans at $percent %?'),
                content: Text(
                  'Every fan will run at $percent % of its full speed '
                  'whatever the temperature. The fans no longer speed up '
                  'when the NUC gets hot, so under heavy work it can run '
                  'hotter than it would on a fan mode.\n\n'
                  '${guarded ? 'While Ember is open it goes back to '
                            'automatic if it reads ${Hub.guardCelsius} °C or '
                            'more. With Ember closed, nothing does that.' : 'Ember cannot read a temperature on this computer right '
                            'now, so nothing will go back to automatic for '
                            'you.'}\n\n'
                  'Ember asks the fan controller through Intel\'s NUC '
                  'Performance Driver and reads the level back. Choosing a '
                  'fan mode or restarting the computer undoes it.',
                  style: context.body,
                ),
                actions: [
                  Button(
                    autofocus: true,
                    onPressed: () => Navigator.pop(context, false),
                    child: const Text('Cancel'),
                  ),
                  FilledButton(
                    key: const ValueKey('confirm-hold'),
                    onPressed: () => Navigator.pop(context, true),
                    child: Text('Hold at $percent %'),
                  ),
                ],
              ),
              barrierColor: dialogScrim,
            ) ==
            true;
    if (!yes || !mounted) return;
    hub.confirmedHold = true;
    final problem = await hub.holdFans(percent);
    if (!mounted) return;
    if (problem != null) {
      showLastingProblem(
        context,
        'The fans are not held',
        help: problem,
        details: hub.tries.detailsOf(problem),
      );
    } else {
      showToast(context, 'The fans are held at $percent %');
    }
  }

  Future<void> _release() async {
    final hub = widget.hub;
    final problem = await hub.releaseFans();
    if (!mounted) return;
    if (problem != null) {
      showLastingProblem(
        context,
        'The fans are still held',
        help: problem,
        details: hub.tries.detailsOf(problem),
      );
    } else {
      final mode = hub.cooling?.activeMode;
      showToast(
        context,
        mode == null
            ? 'The fans are automatic again'
            : 'The fans are automatic again, on ${fanModeNames[mode]}',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final hub = widget.hub, state = widget.state;
    final block = state.fanBlock;
    final level = state.fanLevel;
    final free = block == null && !hub.busy;
    final rest = state.restMode;
    return Panel(
      key: const ValueKey('fan-level'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  level != null
                      ? 'Held at $level %'
                      : state.fixedSpeed
                      ? 'A fan is held at a fixed level'
                      : 'Automatic',
                  key: const ValueKey('fan-level-now'),
                  style: context.bodyStrong,
                ),
              ),
              if (state.fixedSpeed)
                const StatusChip(
                  'Not following temperature',
                  tone: ChipTone.warn,
                  icon: AppIcons.warning,
                ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            state.fixedSpeed
                ? 'The fans stay at this level however warm the NUC gets, '
                      'until you go back to automatic.'
                : 'The fans follow the mode above. Pick a level to hold them '
                      'at one speed instead.',
            style: context.caption,
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Text('$fanLevelFloor', style: context.caption),
              const SizedBox(width: 4),
              Expanded(
                child: HandSlider(
                  key: const ValueKey('fan-level-slider'),
                  value: _percent,
                  min: fanLevelFloor,
                  max: fanLevelCeiling,
                  unit: 'percent',
                  onChanged: free ? (v) => setState(() => _percent = v) : null,
                ),
              ),
              const SizedBox(width: 4),
              Text('$fanLevelCeiling', style: context.caption),
              const SizedBox(width: 14),
              SizedBox(
                width: 74,
                child: Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(text: '$_percent', style: context.serif(26)),
                      TextSpan(text: ' %', style: context.bodySecondary),
                    ],
                  ),
                  key: const ValueKey('fan-level-pick'),
                  textAlign: TextAlign.end,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton(
                key: const ValueKey('fan-hold'),
                onPressed: free && _percent != level ? _hold : null,
                child: Text('Hold at $_percent %'),
              ),
              Button(
                key: const ValueKey('fan-release'),
                onPressed: free && state.fixedSpeed && rest != null
                    ? _release
                    : null,
                child: const Text('Back to automatic'),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            'While a level is held and Ember is open, Ember goes back to '
            'automatic if it reads ${Hub.guardCelsius} °C or more, or if it '
            'can no longer read the temperature. With Ember closed, nothing '
            'does that.',
            style: context.caption,
          ),
        ],
      ),
    );
  }
}
