import 'package:fluent_ui/fluent_ui.dart';

import '../../hub.dart';
import '../../hw/monitor.dart';
import '../../launch.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/kit.dart';
import '../widgets/stale_note.dart';

String _gb(int bytes) =>
    (bytes / (1 << 30)).toStringAsFixed(bytes >= 10 << 30 ? 0 : 1);

String _uptime(int seconds) {
  final days = seconds ~/ 86400, hours = seconds % 86400 ~/ 3600;
  final minutes = seconds % 3600 ~/ 60;
  if (days > 0) return '$days d $hours h';
  if (hours > 0) return '$hours h $minutes min';
  return '$minutes min';
}

/// What the computer is doing now. Everything here comes from Windows, the
/// graphics driver and Intel's own driver; nothing reads the processor
/// through a helper driver of Ember's own, because Ember has none.
class MonitorPage extends StatelessWidget {
  final Hub hub;
  const MonitorPage({super.key, required this.hub});

  @override
  Widget build(BuildContext context) {
    {
      return PageFrame(
        title: 'Monitor',
        lead: 'Load, temperatures, fans and space, read every two seconds.',
        actions: [
          Button(
            key: const ValueKey('monitor-widget'),
            onPressed: () async {
              try {
                await launchEmber(['--widget', if (hub.demo) '--demo']);
              } on Object catch (error) {
                if (context.mounted) {
                  showProblem(
                    context,
                    'The desktop widget did not open',
                    help: '$error',
                  );
                }
              }
            },
            child: const Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(AppIcons.widget, size: 16),
                SizedBox(width: 8),
                Text('Open desktop widget'),
              ],
            ),
          ),
        ],
        children: [
          StaleNote(hub),
          // A new reading builds the numbers again, not the page.
          ValueListenableBuilder<Reading>(
            valueListenable: hub.readingNow,
            builder: (context, r, _) => _numbers(context, r),
          ),
        ],
      );
    }
  }

  Widget _numbers(BuildContext context, Reading r) {
    final temps = r.temperatures;
    final used = r.memoryUsed;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TileGrid(
          children: [
            Stat(
              label: 'Processor load',
              icon: AppIcons.processor,
              value: r.cpuLoad == null ? '–' : r.cpuLoad!.toStringAsFixed(0),
              unit: '%',
              below: ValueListenableBuilder<List<double>>(
                valueListenable: hub.loadNow,
                builder: (context, load, _) => Sparkline(load),
              ),
            ),
            Stat(
              label: 'Memory in use',
              icon: AppIcons.memory,
              value: r.memoryTotal == null || r.memoryFree == null
                  ? '–'
                  : _gb(r.memoryTotal! - r.memoryFree!),
              unit: r.memoryTotal == null
                  ? null
                  : 'of ${_gb(r.memoryTotal!)} GB',
              below: Meter(used ?? 0, height: 6),
            ),
            if (temps != null && temps.cpu > 0)
              Stat(
                label: 'Processor temperature',
                icon: AppIcons.temperature,
                value: '${temps.cpu}',
                unit: '°C',
                note: 'From the NUC\'s own controller',
              )
            else if (r.zone != null)
              Stat(
                label: 'Warmest thermal zone',
                icon: AppIcons.temperature,
                value: r.zone!.toStringAsFixed(0),
                unit: '°C',
                note: 'As Windows reports it',
              ),
            for (final gpu in r.gpus) _gpu(gpu),
            if (temps != null && temps.dgpu > 0 && r.gpus.isEmpty)
              Stat(
                label: 'Graphics card temperature',
                icon: AppIcons.graphics,
                value: '${temps.dgpu}',
                unit: '°C',
              ),
            for (final fan in r.fans)
              Stat(
                label: fan.name,
                icon: AppIcons.cooling,
                value: '${fan.rpm}',
                unit: 'rpm',
              ),
            if (r.uptimeSeconds != null)
              Stat(
                label: 'Running for',
                icon: AppIcons.clock,
                value: _uptime(r.uptimeSeconds!),
              ),
          ],
        ),
        if (r.drives.isNotEmpty) ...[
          const SectionTitle('Drives'),
          Panel(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
            child: Column(
              children: [
                for (final (i, drive) in r.drives.indexed)
                  Container(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    decoration: BoxDecoration(
                      border: i == r.drives.length - 1
                          ? null
                          : Border(bottom: BorderSide(color: context.divider)),
                    ),
                    child: Row(
                      children: [
                        Icon(AppIcons.drives, size: 16, color: context.text2),
                        const SizedBox(width: 10),
                        SizedBox(
                          width: 48,
                          child: Text(drive.name, style: context.bodyStrong),
                        ),
                        Expanded(child: Meter(drive.used, height: 6)),
                        const SizedBox(width: 14),
                        SizedBox(
                          width: 170,
                          child: Text(
                            '${_gb(drive.free)} GB free of '
                            '${_gb(drive.total)} GB',
                            textAlign: TextAlign.end,
                            style: context.caption,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _gpu(GpuUse gpu) {
    final parts = [
      if (gpu.celsius != null) '${gpu.celsius} °C',
      if (gpu.memoryUsed != null && gpu.memoryTotal != null)
        '${_gb(gpu.memoryUsed!)} of ${_gb(gpu.memoryTotal!)} GB',
      if (gpu.watts != null) '${gpu.watts!.toStringAsFixed(0)} W',
      if (gpu.fanPercent != null) 'fan ${gpu.fanPercent}%',
    ];
    return Stat(
      label: gpu.name,
      icon: AppIcons.graphics,
      value: gpu.load == null ? '–' : '${gpu.load}',
      unit: '%',
      note: parts.isEmpty ? null : parts.join(' · '),
    );
  }
}
