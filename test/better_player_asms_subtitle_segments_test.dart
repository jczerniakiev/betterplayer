import 'dart:io';

import 'package:better_player/better_player.dart';
import 'package:flutter_test/flutter_test.dart';

import 'better_player_mock_controller.dart';
import 'better_player_test_utils.dart';
import 'mock_method_channel.dart';

const Duration _segmentDuration = Duration(seconds: 10);
const int _segmentsCount = 30;

/// Serves segment `seg<i>.vtt` with one cue at the start of the segment and
/// records requested segment indexes.
class _SegmentServer {
  late HttpServer _server;
  final List<int> requested = [];
  Duration delay = Duration.zero;

  String url(int index) => "http://127.0.0.1:${_server.port}/seg$index.vtt";

  Future<void> start() async {
    _server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    _server.listen((HttpRequest request) async {
      final match = RegExp(r"^/seg(\d+)\.vtt$").firstMatch(request.uri.path);
      final index = int.parse(match!.group(1)!);
      requested.add(index);
      await Future<void>.delayed(delay);
      request.response.write(_vtt(index));
      await request.response.close();
    });
  }

  Future<void> stop() => _server.close(force: true);

  static String _vtt(int index) {
    final start = _segmentDuration * index;
    final end = start + const Duration(seconds: 1);
    return "WEBVTT\n\n${_time(start)} --> ${_time(end)}\nsegment $index\n\n";
  }

  static String _time(Duration duration) =>
      "${duration.inHours.toString().padLeft(2, "0")}:"
      "${(duration.inMinutes % 60).toString().padLeft(2, "0")}:"
      "${(duration.inSeconds % 60).toString().padLeft(2, "0")}.000";
}

/// Throws from [headers] on first access. Headers are read inside
/// `_loadAsmsSubtitlesSegments`, so it's a way to fail one segments load
/// (network errors are swallowed by subtitles factory, so they can't).
class _ThrowingOnceSubtitlesSource extends BetterPlayerSubtitlesSource {
  _ThrowingOnceSubtitlesSource({
    super.type,
    super.asmsIsSegmented,
    super.asmsSegmentsTime,
    super.asmsSegments,
  });

  bool _thrown = false;

  @override
  Map<String, String>? get headers {
    if (!_thrown) {
      _thrown = true;
      throw StateError("injected failure");
    }
    return super.headers;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final MockMethodChannel mockMethodChannel = MockMethodChannel();
  final server = _SegmentServer();

  late BetterPlayerMockController controller;

  setUpAll(() async {
    // Flutter test binding fakes every HTTP request with status 400.
    HttpOverrides.global = null;
    await server.start();
  });

  tearDownAll(() => server.stop());

  setUp(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          mockMethodChannel.channel,
          mockMethodChannel.handle,
        );
    server.requested.clear();
    server.delay = Duration.zero;
    controller = BetterPlayerMockController(const BetterPlayerConfiguration());
    await controller.setupDataSource(
      BetterPlayerDataSource.network(BetterPlayerTestUtils.forBiggerBlazesUrl),
    );
  });

  List<BetterPlayerAsmsSubtitleSegment> segments() => List.generate(
    _segmentsCount,
    (index) => BetterPlayerAsmsSubtitleSegment(
      _segmentDuration * index,
      _segmentDuration * (index + 1),
      server.url(index),
    ),
  );

  BetterPlayerSubtitlesSource segmentedSource() => BetterPlayerSubtitlesSource(
    type: BetterPlayerSubtitlesSourceType.network,
    asmsIsSegmented: true,
    asmsSegmentsTime: _segmentDuration.inMilliseconds,
    asmsSegments: segments(),
  );

  /// Video player value change triggers segments load for its position.
  void setPosition(Duration position) {
    final videoPlayerController = controller.videoPlayerController!;
    videoPlayerController.value = videoPlayerController.value.copyWith(
      position: position,
    );
  }

  Future<void> waitForLoad() =>
      Future<void>.delayed(server.delay + const Duration(milliseconds: 300));

  List<String> subtitleTexts() => controller.subtitlesLines
      .expand((line) => line.texts ?? <String>[])
      .toList();

  group("ASMS subtitle segments", () {
    test("segment containing position 0 is loaded", () async {
      await controller.setupSubtitleSource(segmentedSource());
      setPosition(Duration.zero);
      await waitForLoad();

      // Load window is 5 segments long: (position; position + 5 * 10 s).
      expect(server.requested, [0, 1, 2, 3]);
      expect(subtitleTexts(), contains("segment 0"));
    });

    test("segment containing position after seek is loaded", () async {
      await controller.setupSubtitleSource(segmentedSource());
      setPosition(const Duration(seconds: 155));
      await waitForLoad();

      expect(server.requested.first, 15);
      expect(subtitleTexts(), contains("segment 15"));
    });

    test("segments load again after failed load", () async {
      await controller.setupSubtitleSource(
        _ThrowingOnceSubtitlesSource(
          type: BetterPlayerSubtitlesSourceType.network,
          asmsIsSegmented: true,
          asmsSegmentsTime: _segmentDuration.inMilliseconds,
          asmsSegments: segments(),
        ),
      );
      setPosition(Duration.zero);
      await waitForLoad();
      expect(server.requested, isEmpty);

      setPosition(Duration.zero);
      await waitForLoad();

      expect(server.requested, [0, 1, 2, 3]);
      expect(subtitleTexts(), contains("segment 0"));
    });

    test("segments aren't loaded twice while load is in progress", () async {
      server.delay = const Duration(milliseconds: 100);
      await controller.setupSubtitleSource(segmentedSource());
      setPosition(Duration.zero);
      // Changes during pending load must neither start another load nor
      // unlock loading for the next change.
      setPosition(Duration.zero);
      setPosition(Duration.zero);
      await Future<void>.delayed(const Duration(milliseconds: 800));

      expect(server.requested, [0, 1, 2, 3]);
    });
  });
}
