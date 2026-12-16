import 'package:better_player/better_player.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'better_player_mock_controller.dart';
import 'better_player_test_utils.dart';
import 'mock_method_channel.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final MockMethodChannel mockMethodChannel = MockMethodChannel();

  late BetterPlayerMockController controller;
  late List<BetterPlayerEvent> exceptionEvents;
  late List<BetterPlayerEvent> seekEvents;

  BetterPlayerDataSource dataSource(String url) =>
      BetterPlayerDataSource.network(url);

  void setVideoPlayerValue(
      VideoPlayerValue Function(VideoPlayerValue value) update) {
    final videoPlayerController = controller.videoPlayerController!;
    videoPlayerController.value = update(videoPlayerController.value);
  }

  setUp(() {
    // MockMethodChannel sends "initialized" only once per texture (when its
    // event channel is listened to), so data source set up again (new source
    // or retry) would never initialize. Send it for every later setDataSource.
    final setDataSourceCalls = <Object?, int>{};
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(mockMethodChannel.channel,
        (MethodCall methodCall) async {
      final result = await mockMethodChannel.handle(methodCall);
      if (methodCall.method == "setDataSource") {
        final textureId =
            (methodCall.arguments as Map<Object?, Object?>)["textureId"];
        final calls = setDataSourceCalls[textureId] =
            (setDataSourceCalls[textureId] ?? 0) + 1;
        if (calls > 1) {
          Future.microtask(() => messenger.handlePlatformMessage(
                "better_player_channel/videoEvents$textureId",
                const StandardMethodCodec()
                    .encodeSuccessEnvelope(<String, dynamic>{
                  "event": "initialized",
                  "height": 720.0,
                  "width": 1280.0,
                  "duration": 100,
                }),
                (ByteData? data) {},
              ));
        }
      }
      return result;
    });
    controller = BetterPlayerMockController(const BetterPlayerConfiguration());
    exceptionEvents = [];
    seekEvents = [];
    controller.addEventsListener((event) {
      if (event.betterPlayerEventType == BetterPlayerEventType.exception) {
        exceptionEvents.add(event);
      }
      if (event.betterPlayerEventType == BetterPlayerEventType.seekTo) {
        seekEvents.add(event);
      }
    });
  });

  group("Exception events", () {
    test("error is reported once, not on every value change", () async {
      await controller.setupDataSource(
          dataSource(BetterPlayerTestUtils.forBiggerBlazesUrl));
      setVideoPlayerValue((value) => value.copyWith(errorDescription: "boom"));
      setVideoPlayerValue((value) => value.copyWith(volume: 0.5));
      setVideoPlayerValue((value) => value.copyWith(isBuffering: true));
      setVideoPlayerValue((value) =>
          value.copyWith(position: const Duration(milliseconds: 10)));
      controller.videoPlayerController!.refresh();

      expect(exceptionEvents.length, 1);
      expect(exceptionEvents.first.parameters!["exception"], "boom");
    });

    test("different error is reported again", () async {
      await controller.setupDataSource(
          dataSource(BetterPlayerTestUtils.forBiggerBlazesUrl));
      setVideoPlayerValue((value) => value.copyWith(errorDescription: "boom"));
      setVideoPlayerValue((value) => value.copyWith(errorDescription: "other"));

      expect(exceptionEvents.map((e) => e.parameters!["exception"]),
          ["boom", "other"]);
    });

    test("same error after setting up data source again is reported again",
        () async {
      await controller.setupDataSource(
          dataSource(BetterPlayerTestUtils.forBiggerBlazesUrl));
      setVideoPlayerValue((value) => value.copyWith(errorDescription: "boom"));
      await controller.setupDataSource(
          dataSource(BetterPlayerTestUtils.forBiggerBlazesUrl));
      setVideoPlayerValue((value) => value.copyWith(errorDescription: "boom"));

      expect(exceptionEvents.length, 2);
    });
  });

  group("Retry data source", () {
    test("retry seeks to position of error", () async {
      await controller.setupDataSource(
          dataSource(BetterPlayerTestUtils.forBiggerBlazesUrl));
      setVideoPlayerValue((value) => value.copyWith(
          position: const Duration(milliseconds: 50),
          errorDescription: "boom"));
      await controller.retryDataSource();

      expect(seekEvents.length, 1);
      expect(seekEvents.first.parameters!["duration"],
          const Duration(milliseconds: 50));
    });

    test("retry after data source change ignores error of previous source",
        () async {
      await controller.setupDataSource(
          dataSource(BetterPlayerTestUtils.forBiggerBlazesUrl));
      setVideoPlayerValue((value) => value.copyWith(
          position: const Duration(milliseconds: 50),
          errorDescription: "boom"));
      await controller.setupDataSource(
          dataSource(BetterPlayerTestUtils.bugBuckBunnyVideoUrl));
      await controller.retryDataSource();

      expect(seekEvents, isEmpty);
    });
  });
}
