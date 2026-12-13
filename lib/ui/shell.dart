import 'dart:async';
import 'dart:io';

import 'package:fluent_ui/fluent_ui.dart';
import 'package:flutter/services.dart';

import '../app_settings.dart';
import '../hub.dart';
import '../version.dart';
import 'pages/cooling_page.dart';
import 'pages/lights_page.dart';
import 'pages/monitor_page.dart';
import 'pages/report_page.dart';
import 'pages/screen_page.dart';
import 'theme.dart';
import 'widgets/common.dart';
import 'widgets/kit.dart';

enum ShellPage { cooling, lights, monitor, screen, report }

String _pageName(ShellPage page) => switch (page) {
  ShellPage.cooling => 'Cooling',
  ShellPage.lights => 'Lights',
  ShellPage.monitor => 'Monitor',
  ShellPage.screen => 'USB screen',
  ShellPage.report => 'Hardware report',
};

IconData _pageIcon(ShellPage page) => switch (page) {
  ShellPage.cooling => AppIcons.cooling,
  ShellPage.lights => AppIcons.lights,
  ShellPage.monitor => AppIcons.monitor,
  ShellPage.screen => AppIcons.screen,
  ShellPage.report => AppIcons.report,
};

/// The window: a sidebar of places, and the page for the chosen one.
class AppShell extends StatefulWidget {
  final Hub hub;
  final AppSettings settings;
  const AppShell({super.key, required this.hub, required this.settings});

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  ShellPage _page = ShellPage.cooling;

  /// The sidebar beside the page in a wide window, and over it in a narrow
  /// one.
  bool _sidebarOpen = true, _sidebarOverlay = false;

  Hub get _hub => widget.hub;
  bool get _wide => MediaQuery.sizeOf(context).width >= 900;

  @override
  void initState() {
    super.initState();
    _watch();
  }

  @override
  void dispose() {
    _hub.watching = false;
    super.dispose();
  }

  /// Live numbers are only polled while a page that shows them is open.
  void _watch() =>
      _hub.watching = _page != ShellPage.lights && _page != ShellPage.report;

  void _go(ShellPage page) {
    setState(() {
      _page = page;
      _sidebarOverlay = false;
    });
    _watch();
  }

  void _search() => showCommandPalette(
    context,
    items: _paletteItems(),
    placeholder: 'Search places and actions',
  );

  Future<void> _refresh() async {
    await _hub.refresh();
    if (mounted) showToast(context, 'Read this computer again');
  }

  void _restartAsAdministrator() {
    if (_hub.restartElevated()) exit(0);
    if (_hub.demo) return;
    showProblem(
      context,
      'Windows did not start Ember as administrator',
      help:
          'Close Ember, then right-click ember.exe and choose '
          'Run as administrator.',
    );
  }

  void _openSettings() => showSettingsDialog(
    context,
    panes: [
      SettingsPane(
        label: 'Appearance',
        icon: AppIcons.appearance,
        builder: (context) => ListenableBuilder(
          listenable: widget.settings,
          builder: (context, _) => SettingRow(
            title: 'Theme',
            description: 'System follows the Windows setting',
            last: true,
            control: SizedBox(
              width: 240,
              child: Segmented<ThemeChoice>(
                keyPrefix: 'theme',
                items: const [
                  (ThemeChoice.system, 'System'),
                  (ThemeChoice.light, 'Light'),
                  (ThemeChoice.dark, 'Dark'),
                ],
                selected: widget.settings.theme,
                onChanged: (value) => widget.settings.theme = value,
              ),
            ),
          ),
        ),
      ),
      SettingsPane(
        label: 'About',
        icon: AppIcons.info,
        builder: (context) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: const [
            SettingRow(title: 'Ember', description: 'Version $appVersion'),
            SettingRow(
              title: 'What it touches',
              description:
                  'The NUC\'s own firmware interface for the lights, and '
                  'Intel\'s NUC Performance Driver for fan and power '
                  'presets. It installs no driver, runs no background '
                  'service, and changes nothing until you choose something.',
            ),
            SettingRow(
              title: 'Not an Intel or ASUS product',
              description:
                  'Ember is an independent replacement for the retired NUC '
                  'Software Studio.',
              last: true,
            ),
          ],
        ),
      ),
    ],
  );

  List<PaletteItem> _paletteItems() {
    final wide = _wide;
    final shown = wide ? _sidebarOpen : _sidebarOverlay;
    return [
      for (final page in ShellPage.values)
        PaletteItem(
          group: 'Go to',
          icon: _pageIcon(page),
          label: _pageName(page),
          keywords: switch (page) {
            ShellPage.cooling => 'fan fans power processor quiet cool watts',
            ShellPage.lights => 'led light colour color skull brightness',
            ShellPage.monitor => 'temperature load memory drives graphics',
            ShellPage.screen => 'display remote headless serial mini monitor',
            ShellPage.report => 'firmware driver diagnose copy',
          },
          onRun: () => _go(page),
        ),
      PaletteItem(
        group: 'Actions',
        icon: AppIcons.refresh,
        label: 'Read this computer again',
        keywords: 'refresh reload',
        onRun: () => unawaited(_refresh()),
      ),
      if (!_hub.elevated)
        PaletteItem(
          group: 'Actions',
          icon: AppIcons.admin,
          label: 'Restart as administrator',
          onRun: _restartAsAdministrator,
        ),
      PaletteItem(
        group: 'Actions',
        icon: AppIcons.search,
        label: shown ? 'Hide the sidebar' : 'Show the sidebar',
        detail: 'Ctrl B',
        onRun: () => setState(
          () => wide ? _sidebarOpen = !shown : _sidebarOverlay = !shown,
        ),
      ),
      PaletteItem(
        group: 'Actions',
        icon: AppIcons.settings,
        label: 'Settings',
        detail: 'Ctrl ,',
        keywords: 'theme dark light about version',
        onRun: _openSettings,
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final wide = _wide;
    final docked = wide && _sidebarOpen;
    final overlay = !wide && _sidebarOverlay;
    void toggleSidebar() => setState(
      () => wide
          ? _sidebarOpen = !_sidebarOpen
          : _sidebarOverlay = !_sidebarOverlay,
    );
    return ShortcutScope(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyK, control: true): _search,
        const SingleActivator(LogicalKeyboardKey.keyB, control: true):
            toggleSidebar,
        const SingleActivator(LogicalKeyboardKey.comma, control: true):
            _openSettings,
        if (overlay)
          const SingleActivator(LogicalKeyboardKey.escape): () =>
              setState(() => _sidebarOverlay = false),
      },
      child: ColoredBox(
        color: context.chrome,
        child: Stack(
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (docked) _sidebar(context, docked: true),
                Expanded(
                  child: ColoredBox(
                    color: context.pageFill,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (!docked) _topStrip(context, toggleSidebar),
                        ListenableBuilder(
                          listenable: _hub,
                          builder: (context, _) => _banners(context),
                        ),
                        Expanded(
                          child: switch (_page) {
                            ShellPage.cooling => CoolingPage(hub: _hub),
                            ShellPage.lights => LightsPage(hub: _hub),
                            ShellPage.monitor => MonitorPage(hub: _hub),
                            ShellPage.screen => ScreenPage(
                              hub: _hub,
                              settings: widget.settings,
                            ),
                            ShellPage.report => ReportPage(hub: _hub),
                          },
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            if (overlay) ...[
              // Light dismiss, as for a NavigationView overlay pane.
              Positioned.fill(
                child: GestureDetector(
                  onTap: () => setState(() => _sidebarOverlay = false),
                  child: const ColoredBox(color: Color(0x00000000)),
                ),
              ),
              Positioned(
                left: 0,
                top: 0,
                bottom: 0,
                child: _overlaySurface(
                  context,
                  _sidebar(context, docked: false),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  /// What the person should know before reading any page: that this is a
  /// pretend computer, or that Windows is holding the hardware back.
  Widget _banners(BuildContext context) {
    final notices = [
      if (_hub.demo)
        const Notice(
          key: ValueKey('demo-banner'),
          'Demo mode. This is a pretend NUC, so nothing here touches your '
          'computer.',
          icon: AppIcons.info,
          tone: ChipTone.accent,
        ),
      if (!_hub.elevated)
        Notice(
          key: const ValueKey('admin-banner'),
          'Windows only lets an administrator reach the firmware and the '
          'fans. Until then Ember shows what Windows itself reports.',
          icon: AppIcons.admin_needed,
          tone: ChipTone.warn,
          action: Button(
            onPressed: _restartAsAdministrator,
            child: const Text('Restart as administrator'),
          ),
        ),
    ];
    if (notices.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (i, notice) in notices.indexed) ...[
            if (i > 0) const SizedBox(height: 8),
            notice,
          ],
        ],
      ),
    );
  }

  /// Above the page while the sidebar is shut: the way back to it, where
  /// you are, and search.
  Widget _topStrip(BuildContext context, VoidCallback toggle) => SizedBox(
    height: 44,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Row(
        children: [
          SidebarToggle(
            key: const ValueKey('sidebar-toggle'),
            onPressed: toggle,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              _pageName(_page),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: context.bodyStrong,
            ),
          ),
          Tooltip(
            message: 'Search (Ctrl+K)',
            child: IconButton(
              icon: const Icon(AppIcons.search, size: 16),
              onPressed: _search,
            ),
          ),
        ],
      ),
    ),
  );

  Widget _sidebar(BuildContext context, {required bool docked}) => AppSidebar(
    name: 'Ember',
    mark: const AssetImage('images/mark.png'),
    onCollapse: () =>
        setState(() => docked ? _sidebarOpen = false : _sidebarOverlay = false),
    top: [
      SideRow(
        'Search',
        key: const ValueKey('side-search'),
        icon: AppIcons.search,
        trailing: const Kbd('Ctrl K'),
        onPressed: _search,
      ),
      for (final page in ShellPage.values)
        SideRow(
          _pageName(page),
          key: ValueKey('side-${page.name}'),
          icon: _pageIcon(page),
          selected: _page == page,
          onPressed: () => _go(page),
        ),
    ],
    body: const SizedBox.shrink(),
    foot: [
      SideRow(
        'Settings',
        key: const ValueKey('side-settings'),
        icon: AppIcons.settings,
        trailing: const Kbd('Ctrl ,'),
        onPressed: _openSettings,
      ),
    ],
  );

  /// An overlay pane: a solid surface, a stroke and the flyout shadow.
  Widget _overlaySurface(BuildContext context, Widget child) => Container(
    decoration: BoxDecoration(
      color: context.res.solidBackgroundFillColorQuarternary,
      border: Border.all(color: context.res.surfaceStrokeColorFlyout),
      borderRadius: const BorderRadius.only(
        topRight: Radius.circular(Metrics.overlay),
        bottomRight: Radius.circular(Metrics.overlay),
      ),
      boxShadow: [
        BoxShadow(
          color: Color(context.dark ? 0x66000000 : 0x24000000),
          blurRadius: 32,
          offset: const Offset(0, 8),
        ),
      ],
    ),
    clipBehavior: Clip.antiAlias,
    child: child,
  );
}

/// Shown in place of the app when its hardware helper could not load.
class StartupProblem extends StatelessWidget {
  final String details;
  const StartupProblem(this.details, {super.key});

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: context.pageFill,
    child: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(AppIcons.warning, size: 28, color: context.warn),
              const SizedBox(height: 12),
              Text('Ember could not start', style: context.serif(24)),
              const SizedBox(height: 8),
              Text(
                'The part of Ember that talks to this computer did not load. '
                'Keep ember.exe together with the files it came with, in the '
                'same folder, and start it again. To look around without the '
                'hardware, start it with --demo.',
                style: context.body,
              ),
              const SizedBox(height: 16),
              SelectableText(details, style: context.mono),
            ],
          ),
        ),
      ),
    ),
  );
}
