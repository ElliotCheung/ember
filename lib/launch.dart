import 'dart:io';

/// Starts another copy of Ember with [arguments]: the desktop widget or the
/// USB screen's program from the window, or the window from the widget. Tests
/// put their own in here.
Future<void> Function(List<String> arguments) launchEmber = (arguments) =>
    Process.start(
      Platform.resolvedExecutable,
      arguments,
      mode: ProcessStartMode.detached,
    );
