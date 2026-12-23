import 'dart:async';
import 'dart:isolate';
import 'dart:typed_data';

import 'link.dart';
import 'native_link.dart';
import 'turing.dart';

/// Where pictures go: one screen, kept up to date.
abstract class ScreenOutput {
  /// Finds the screen, if it is not found already. The answer names the
  /// size of picture it takes once there is one, and no size while there is
  /// none.
  Future<ScreenStatus> look();

  /// Shows [rgba] ([width] by [height], four bytes a pixel) and says how
  /// it went. When the screen found takes another size, nothing is sent
  /// and the answer names the size to draw for.
  Future<ScreenStatus> show(
    Uint8List rgba, {
    int width = panelWidth,
    int height = panelHeight,
    int brightness = 60,
    bool flipped = false,
  });

  /// Turns the screen dark and lets go of it.
  Future<void> close();
}

/// Sends from the calling isolate: for the pretend screen and the tests,
/// where nothing blocks.
class InlineOutput implements ScreenOutput {
  final ScreenFeed feed;
  InlineOutput(ScreenBus bus) : feed = ScreenFeed(bus);

  @override
  Future<ScreenStatus> look() async => feed.look();

  @override
  Future<ScreenStatus> show(
    Uint8List rgba, {
    int width = panelWidth,
    int height = panelHeight,
    int brightness = 60,
    bool flipped = false,
  }) async => feed.show(
    rgba,
    width: width,
    height: height,
    brightness: brightness,
    flipped: flipped,
  );

  @override
  Future<void> close() async => feed.close();
}

/// Sends from a second isolate that lives as long as the screen does. The
/// wire blocks while it is written to, a screen that has stopped listening
/// blocks for seconds, and the large screen's picture has to be packed
/// first; none of that should hold up the drawing.
class IsolateOutput implements ScreenOutput {
  SendPort? _to;
  Isolate? _isolate;
  final _answers = ReceivePort();
  final _waiting = <Completer<Object?>>[];
  bool _closed = false;

  Future<SendPort> _start() async {
    final existing = _to;
    if (existing != null) return existing;
    final ready = Completer<SendPort>();
    _answers.listen((message) {
      if (message is SendPort) {
        ready.complete(message);
      } else if (_waiting.isNotEmpty) {
        _waiting.removeAt(0).complete(message);
      }
    });
    _isolate = await Isolate.spawn(_serve, _answers.sendPort);
    return _to = await ready.future;
  }

  Future<Object?> _ask(List<Object?> message) async {
    final to = await _start();
    final answer = Completer<Object?>();
    _waiting.add(answer);
    to.send(message);
    return answer.future;
  }

  @override
  Future<ScreenStatus> look() async {
    if (_closed) return const ScreenStatus(ScreenState.looking);
    final answer = await _ask(['look']);
    return ScreenStatus.fromJson(answer as Map<Object?, Object?>);
  }

  @override
  Future<ScreenStatus> show(
    Uint8List rgba, {
    int width = panelWidth,
    int height = panelHeight,
    int brightness = 60,
    bool flipped = false,
  }) async {
    if (_closed) return const ScreenStatus(ScreenState.looking);
    final answer = await _ask([
      'show',
      TransferableTypedData.fromList([rgba]),
      brightness,
      flipped,
      width,
      height,
    ]);
    return ScreenStatus.fromJson(answer as Map<Object?, Object?>);
  }

  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    if (_to != null) {
      await _ask([
        'close',
      ]).timeout(const Duration(seconds: 5), onTimeout: () => null);
    }
    _isolate?.kill();
    _answers.close();
  }

  static void _serve(SendPort home) {
    final inbox = ReceivePort();
    home.send(inbox.sendPort);
    ScreenFeed? feed;
    inbox.listen((message) {
      final request = message as List<Object?>;
      if (request[0] == 'close') {
        feed?.close();
        home.send(null);
        inbox.close();
        return;
      }
      try {
        feed ??= ScreenFeed(NativeScreenBus());
        if (request[0] == 'look') {
          home.send(feed!.look().toJson());
          return;
        }
        final rgba = (request[1] as TransferableTypedData)
            .materialize()
            .asUint8List();
        home.send(
          feed!
              .show(
                rgba,
                width: request[4] as int,
                height: request[5] as int,
                brightness: request[2] as int,
                flipped: request[3] as bool,
              )
              .toJson(),
        );
      } on Object catch (error) {
        home.send(
          ScreenStatus(ScreenState.problem, problem: '$error').toJson(),
        );
      }
    });
  }
}
