import 'package:fluent_ui/fluent_ui.dart';

import '../../hub.dart';
import '../../hw/leds.dart';
import '../art_ink.dart';
import '../page_memory.dart';
import '../theme.dart';
import '../widgets/case_picture.dart';
import '../widgets/common.dart';

const _swatches = <(String, int)>[
  ('Clay', 0xC96A4B),
  ('Red', 0xFF0000),
  ('Orange', 0xFF6A00),
  ('Amber', 0xFFB000),
  ('Green', 0x00C853),
  ('Teal', 0x00BFA5),
  ('Blue', 0x0066FF),
  ('Violet', 0x7C4DFF),
  ('Pink', 0xFF4081),
  ('White', 0xFFFFFF),
];

/// The lights on the case: pick one, say what it shows, and shape how it
/// looks. Every change goes to the firmware at once and is read back.
class LightsPage extends StatefulWidget {
  final Hub hub;

  /// Where the picked light is kept while another page is open.
  final PageMemory? memory;
  const LightsPage({super.key, required this.hub, this.memory});

  @override
  State<LightsPage> createState() => _LightsPageState();
}

class _LightsPageState extends State<LightsPage> {
  late final PageMemory _memory = widget.memory ?? PageMemory();
  int? get _selected => _memory.light;
  set _selected(int? value) => _memory.light = value;
  String get _group => _memory.lightGroup;
  set _group(String value) => _memory.lightGroup = value;

  /// Slider values while they are being dragged, by firmware number.
  final _draft = <int, int>{};
  final _hex = TextEditingController();

  Hub get _hub => widget.hub;

  @override
  void dispose() {
    _hex.dispose();
    super.dispose();
  }

  Future<void> _do(
    Future<String?> action,
    String failure, [
    String? done,
  ]) async {
    final problem = await action;
    if (!mounted) return;
    setState(_draft.clear);
    if (problem != null) {
      showLastingProblem(
        context,
        failure,
        help: problem,
        details: _hub.tries.detailsOf(problem),
      );
    } else if (done != null) {
      showToast(context, done);
    }
  }

  void _change(LedZone zone, Map<int, int> values) =>
      _do(_hub.changeLight(zone, values), '${zone.name} did not change');

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _hub,
    builder: (context, _) {
      final state = _hub.leds;
      final zones = state?.zones ?? const <LedZone>[];
      final zone =
          zones.where((z) => z.type == _selected).firstOrNull ??
          zones.firstOrNull;
      return PaperPage(
        title: 'Lights',
        lead:
            'Each change shows on the computer straight away. Keep after '
            'restart asks the firmware to remember the lights as they are.',
        actions: zones.isEmpty
            ? const []
            : [
                if (_hub.canRelight)
                  Button(
                    key: const ValueKey('lights-back'),
                    onPressed: _hub.busy
                        ? null
                        : () => _do(
                            _hub.relight(),
                            'The lights did not all come back on',
                          ),
                    child: const Text('Turn back on'),
                  )
                else
                  Button(
                    key: const ValueKey('lights-off'),
                    onPressed: _hub.busy || _hub.lightsAreOff
                        ? null
                        : () => _do(
                            _hub.lightsOff(),
                            'The lights did not all turn off',
                          ),
                    child: const Text('Turn all off'),
                  ),
                FilledButton(
                  key: const ValueKey('lights-keep'),
                  onPressed: _hub.busy
                      ? null
                      : () => _do(
                          _hub.keepLights(),
                          'The firmware did not save the lights',
                          'Asked the firmware to keep these lights after a restart',
                        ),
                  child: const Text('Keep after restart'),
                ),
              ],
        children: [
          if (state == null)
            const Center(child: ProgressRing())
          else if (state.problem != null)
            Notice(title: Text(state.problem!), icon: AppIcons.info)
          else if (zones.isEmpty)
            const Notice(
              title: Text(
                'This computer\'s firmware lists no lights that software can '
                'set.',
              ),
              icon: AppIcons.info,
            )
          else ...[
            Panel(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
              child: Column(
                children: [
                  CasePicture(
                    zones: zones,
                    selected: zone!.type,
                    onSelect: (type) => setState(() {
                      _selected = type;
                      _draft.clear();
                    }),
                  ),
                  Text(
                    _caption(zones),
                    style: context.caption,
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            TileGrid(
              minWidth: 170,
              children: [
                for (final z in zones)
                  ChoiceCard(
                    key: ValueKey('zone-${z.type}'),
                    title: z.name,
                    note: z.indicator == null
                        ? 'Unknown setting'
                        : Indicator.name(z.indicator!),
                    leading: _Lamp(litColor(z, context.accent)),
                    selected: z.type == zone.type,
                    onPressed: () => setState(() {
                      _selected = z.type;
                      _draft.clear();
                    }),
                  ),
              ],
            ),
            const SizedBox(height: 16),
            _editor(context, zone),
          ],
        ],
      );
    },
  );

  /// The line under the drawing. A light with no known place on the case
  /// is named here and left out of the drawing, not put somewhere by guess.
  static String _caption(List<LedZone> zones) {
    const base = 'Each light as it is set now. Click one to change it.';
    final missing = [
      for (final z in zones)
        if (!CasePicture.places(z.type)) z.name,
    ];
    if (missing.isEmpty) return base;
    return '$base Not in the drawing, because Ember does not know where '
        '${missing.length == 1 ? 'it sits' : 'they sit'} on the case: '
        '${missing.join(', ')}.';
  }

  Widget _editor(BuildContext context, LedZone zone) {
    final indicator = zone.indicator;
    final groups = <String>[];
    for (final item in zone.items) {
      if (!groups.contains(item.group)) groups.add(item.group);
    }
    final group = groups.contains(_group) ? _group : groups.firstOrNull ?? '';
    final items = [
      for (final item in zone.items)
        if (item.group == group) item,
    ];
    int? indexOf(ItemKind kind) =>
        items.where((i) => i.kind == kind).firstOrNull?.index;
    final behavior = indexOf(ItemKind.behavior);
    final steady = behavior != null && (zone.values[behavior] ?? 0) == 0;
    final red = indexOf(ItemKind.red), green = indexOf(ItemKind.green);
    final blue = indexOf(ItemKind.blue);

    final rows = <Widget>[
      SettingRow(
        title: 'Shows',
        description: indicator != null
            ? Indicator.notes[indicator]
            : zone.rawIndicator == null
            ? 'The firmware does not say. Pick something to set it.'
            : 'The firmware gave an answer Ember does not know',
        control: SizedBox(
          width: 220,
          child: ComboBox<int>(
            key: const ValueKey('light-shows'),
            isExpanded: true,
            value: indicator,
            items: [
              for (final choice in zone.choices)
                ComboBoxItem(
                  value: choice,
                  child: Text(Indicator.name(choice)),
                ),
            ],
            onChanged: _hub.busy
                ? null
                : (value) {
                    if (value == null || value == indicator) return;
                    _do(
                      _hub.chooseIndicator(zone, value),
                      '${zone.name} did not change',
                    );
                  },
          ),
        ),
      ),
      if (groups.length > 1)
        SettingRow(
          title: 'Look',
          description: 'A separate look for each state of the computer',
          control: SizedBox(
            width: 340,
            child: Segmented<String>(
              keyPrefix: 'light-group',
              items: [for (final g in groups) (g, g)],
              selected: group,
              onChanged: (value) => setState(() {
                _group = value;
                _draft.clear();
              }),
            ),
          ),
        ),
      for (final item in items)
        ...switch (item.kind) {
          ItemKind.brightness => [
            if (zone.values.containsKey(item.index))
              _slider(zone, item, 'Brightness', null, (v) => '$v%')
            else
              SettingRow(
                title: 'Brightness',
                description:
                    'The firmware has none for ${Indicator.name(indicator!)}. '
                    'Power state in the Solid style is a steady light too, '
                    'and has one.',
              ),
          ],
          ItemKind.behavior => [
            _choice(zone, item, 'Style', behaviorNames, width: 340),
          ],
          ItemKind.frequency =>
            steady
                ? const <Widget>[]
                : [
                    _slider(
                      zone,
                      item,
                      'Speed',
                      'How quickly it breathes, pulses or strobes',
                      (v) => '$v',
                    ),
                  ],
          ItemKind.dualColor => [
            _choice(zone, item, 'Colour', [
              'Blue',
              zone.color == ColorKind.blueWhite ? 'White' : 'Amber',
            ]),
          ],
          ItemKind.driveBehavior => [
            _choice(
              zone,
              item,
              'On drive activity',
              driveBehaviorNames,
              width: 340,
            ),
          ],
          ItemKind.networkPort => [
            _choice(zone, item, 'Network port', networkPortNames, width: 300),
          ],
          ItemKind.limitScheme => [
            _choice(zone, item, 'Colours', limitSchemeNames, width: 260),
          ],
          ItemKind.red => [
            if (green != null && blue != null && !zone.greenToRed)
              _colour(context, zone, red!, green, blue),
          ],
          ItemKind.green || ItemKind.blue => const <Widget>[],
        },
    ];

    return Panel(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(zone.name, style: context.serif(20)),
          const SizedBox(height: 4),
          for (final (i, row) in rows.indexed)
            if (i == rows.length - 1 && row is SettingRow)
              SettingRow(
                title: row.title,
                description: row.description,
                control: row.control,
                last: true,
                child: row.child,
              )
            else
              row,
        ],
      ),
    );
  }

  Widget _slider(
    LedZone zone,
    ItemSpec item,
    String title,
    String? description,
    String Function(int) label,
  ) {
    final (low, high) = itemRange(item.kind);
    // Can be outside the range: a speed nobody has set is 0.
    final stored = zone.values[item.index];
    final value = _draft[item.index] ?? (stored ?? low).clamp(low, high);
    return SettingRow(
      title: title,
      description: description,
      control: SizedBox(
        width: 280,
        child: Row(
          children: [
            Expanded(
              // The one slider Ember has, as on Cooling and USB screen:
              // it moves with the hand and writes when the hand lets go.
              child: HandSlider(
                key: ValueKey('light-item-${item.index}'),
                min: low,
                max: high,
                value: value,
                say: (value) =>
                    title == 'Brightness' ? '$value percent' : '$value',
                onChanged: _hub.busy
                    ? null
                    : (v) => setState(() => _draft[item.index] = v),
                onChangeEnd: (next) {
                  if (next == stored) {
                    setState(() => _draft.remove(item.index));
                  } else {
                    _change(zone, {item.index: next});
                  }
                },
              ),
            ),
            SizedBox(
              width: 44,
              child: Text(
                label(value),
                textAlign: TextAlign.end,
                style: context.bodySecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _choice(
    LedZone zone,
    ItemSpec item,
    String title,
    List<String> names, {
    double width = 220,
  }) => SettingRow(
    title: title,
    description: zone.values.containsKey(item.index)
        ? null
        : 'Not set yet. The light may stay dark until you pick one.',
    control: SizedBox(
      width: width,
      child: Segmented<int>(
        keyPrefix: 'light-item-${item.index}',
        items: [for (final (i, name) in names.indexed) (i, name)],
        selected: zone.values[item.index] ?? -1,
        onChanged: _hub.busy
            ? null
            : (value) {
                if (value != zone.values[item.index]) {
                  _change(zone, {item.index: value});
                }
              },
      ),
    ),
  );

  Widget _colour(
    BuildContext context,
    LedZone zone,
    int red,
    int green,
    int blue,
  ) {
    final now =
        ((zone.values[red] ?? 0) << 16) |
        ((zone.values[green] ?? 0) << 8) |
        (zone.values[blue] ?? 0);
    void set(int rgb) {
      if (rgb == now) return;
      _change(zone, {
        red: (rgb >> 16) & 0xff,
        green: (rgb >> 8) & 0xff,
        blue: rgb & 0xff,
      });
    }

    final text = now.toRadixString(16).padLeft(6, '0').toUpperCase();
    if (!_hexFocused && _hex.text != text) _hex.text = text;
    return SettingRow(
      title: 'Colour',
      description: now == 0 ? 'Black keeps the light dark' : null,
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          for (final (name, rgb) in _swatches)
            Tooltip(
              message: name,
              child: Semantics(
                button: true,
                label: name,
                selected: rgb == now,
                child: HoverButton(
                  key: ValueKey('swatch-$name'),
                  onPressed: _hub.busy ? null : () => set(rgb),
                  builder: (context, states) => FocusBorder(
                    focused: states.isFocused,
                    child: Container(
                      width: 28,
                      height: 28,
                      decoration: BoxDecoration(
                        color: ArtInk.led(rgb),
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: rgb == now ? context.accent : context.stroke,
                          width: rgb == now ? 2.5 : 1,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          const SizedBox(width: 4),
          SizedBox(
            width: 112,
            child: Focus(
              onFocusChange: (focused) => _hexFocused = focused,
              child: TextBox(
                key: const ValueKey('light-hex'),
                controller: _hex,
                maxLength: 6,
                prefix: Padding(
                  padding: const EdgeInsets.only(left: 8),
                  child: Text('#', style: context.bodySecondary),
                ),
                style: context.mono,
                enabled: !_hub.busy,
                onSubmitted: (value) {
                  final rgb = int.tryParse(value.trim(), radix: 16);
                  if (rgb == null || value.trim().length != 6) {
                    showProblem(
                      context,
                      'That is not a colour',
                      help:
                          'Type six characters from 0 to 9 and A to F, '
                          'like C96A4B.',
                    );
                  } else {
                    set(rgb);
                  }
                },
              ),
            ),
          ),
        ],
      ),
    );
  }

  bool _hexFocused = false;
}

/// A small round lamp: the light's colour when lit, an empty ring when dark.
class _Lamp extends StatelessWidget {
  final Color? color;
  const _Lamp(this.color);
  @override
  Widget build(BuildContext context) => Container(
    width: 16,
    height: 16,
    decoration: BoxDecoration(
      color: color,
      shape: BoxShape.circle,
      border: Border.all(color: context.stroke),
    ),
  );
}
