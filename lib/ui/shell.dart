import 'dart:async';
import 'dart:io';

import 'package:fluent_ui/fluent_ui.dart';
import 'package:flutter/services.dart';

import '../app_settings.dart';
import '../hub.dart';
import '../version.dart';
import 'page_memory.dart';
import 'pages/cooling_page.dart';
import 'pages/lights_page.dart';
import 'pages/monitor_page.dart';
import 'pages/report_page.dart';
import 'pages/screen_page.dart';
import 'theme.dart';
import 'widgets/common.dart';

enum ShellPage { cooling, lights, monitor, screen, report }

String _pageName(ShellPage page) => switch (page) {
  ShellPage.cooling => 'Cooling',
  ShellPage.lights => 'Lights',
  ShellPage.monitor => 'Monitor',
  ShellPage.screen => 'USB screen',
  ShellPage.report => 'Hardware report',
};

const _pageKeys = [
  (ShellPage.cooling, LogicalKeyboardKey.digit1),
  (ShellPage.lights, LogicalKeyboardKey.digit2),
  (ShellPage.monitor, LogicalKeyboardKey.digit3),
  (ShellPage.screen, LogicalKeyboardKey.digit4),
  (ShellPage.report, LogicalKeyboardKey.digit5),
];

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
  final _memory = PageMemory();

  /// Whether the sidebar is there: a choice in it puts it away again where it
  /// lies over the page.
  final _side = SidebarState();

  Hub get _hub => widget.hub;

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
      _side.putAway();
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
    showLastingProblem(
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
          builder: (context, _) => ThemeSetting(
            description: 'System follows the Windows setting',
            last: true,
            value: widget.settings.theme,
            onChanged: (value) => widget.settings.theme = value,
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
    final shown = _side.shown;
    return [
      for (final page in ShellPage.values)
        PaletteItem(
          group: 'Go to',
          icon: _pageIcon(page),
          label: _pageName(page),
          detail: AppKeys.name('Ctrl ${page.index + 1}'),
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
        detail: AppKeys.name('Ctrl B'),
        onRun: _side.toggle,
      ),
      PaletteItem(
        group: 'Actions',
        icon: AppIcons.settings,
        label: 'Settings',
        detail: AppKeys.name('Ctrl ,'),
        keywords: 'theme dark light about version',
        onRun: _openSettings,
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    return PaperWindow(
      state: _side,
      sidebar: _sidebar,
      title: _pageName(_page),
      onSearch: _search,
      onSettings: _openSettings,
      notices: [
        ListenableBuilder(
          listenable: _hub,
          builder: (context, _) => _banners(context),
        ),
      ],
      edge: true,
      page: switch (_page) {
        ShellPage.cooling => CoolingPage(hub: _hub),
        ShellPage.lights => LightsPage(hub: _hub, memory: _memory),
        ShellPage.monitor => MonitorPage(hub: _hub),
        ShellPage.screen => ScreenPage(hub: _hub, settings: widget.settings),
        ShellPage.report => ReportPage(hub: _hub, memory: _memory),
      },
      shortcuts: {
        // Ctrl+1 to Ctrl+5: the pages, in the sidebar's order.
        for (final (page, key) in _pageKeys)
          AppKeys.command(key): () => _go(page),
      },
    );
  }

  /// What the person should know before reading any page: that this is a
  /// pretend computer, or that Windows is holding the hardware back.
  Widget _banners(BuildContext context) {
    final notices = [
      if (_hub.demo)
        const Notice(
          key: ValueKey('demo-banner'),
          title: Text(
            'Demo mode. This is a pretend NUC, so nothing here touches your '
            'computer.',
          ),
          icon: AppIcons.info,
          tone: ChipTone.accent,
        ),
      if (!_hub.elevated)
        Notice(
          key: const ValueKey('admin-banner'),
          title: Text(
            'Windows only lets an administrator reach the firmware and the '
            'fans. Until then Ember shows what Windows itself reports.',
          ),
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

  Widget _sidebar(BuildContext context, VoidCallback hide) => AppSidebar(
    name: 'Ember',
    mark: const AssetImage('images/mark.png'),
    onCollapse: hide,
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
          tooltip: AppKeys.name('${_pageName(page)} (Ctrl+${page.index + 1})'),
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
}
