import 'package:fluent_ui/fluent_ui.dart';
import 'package:flutter/services.dart';

import '../../hub.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/kit.dart';

/// Everything the firmware and the drivers answer, as text. It only reads,
/// and it is what to copy when something on this computer does not match
/// what Ember expects.
class ReportPage extends StatefulWidget {
  final Hub hub;
  const ReportPage({super.key, required this.hub});

  @override
  State<ReportPage> createState() => _ReportPageState();
}

class _ReportPageState extends State<ReportPage> {
  String? _text;
  bool _reading = false;

  Future<void> _read() async {
    setState(() => _reading = true);
    String text;
    try {
      text = await widget.hub.report();
    } on Object catch (error) {
      text = 'The report could not be made: $error';
    }
    if (mounted) {
      setState(() {
        _text = text;
        _reading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) => PageFrame(
    title: 'Hardware report',
    lead:
        'A read-only list of what this computer\'s firmware and drivers '
        'answer. Making it changes nothing.',
    actions: [
      if (_text != null)
        Button(
          key: const ValueKey('report-copy'),
          onPressed: () async {
            await Clipboard.setData(ClipboardData(text: _text!));
            if (context.mounted) showToast(context, 'Copied the report');
          },
          child: const Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(AppIcons.copy, size: 14),
              SizedBox(width: 6),
              Text('Copy'),
            ],
          ),
        ),
      FilledButton(
        key: const ValueKey('report-read'),
        onPressed: _reading ? null : _read,
        child: Text(_text == null ? 'Read this computer' : 'Read again'),
      ),
    ],
    children: [
      if (_reading)
        const Center(child: ProgressRing())
      else if (_text == null)
        const Notice(
          title: Text(
            'Start here on a new computer. The report shows which lights, fan '
            'modes and power presets the firmware offers, and whether Ember '
            'can reach them.',
          ),
          icon: AppIcons.info,
        )
      else
        Panel(
          child: SelectableText(
            _text!,
            key: const ValueKey('report-text'),
            style: context.mono.copyWith(fontSize: 12.5, height: 1.45),
          ),
        ),
    ],
  );
}
