import 'dart:io';

import 'package:better_player/better_player.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'better_player_mock_controller.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late Directory temporaryDirectory;
  String? sentUri;
  // When true, platform reports an error instead of "initialized", like iOS
  // for a file AVPlayer can't open ("Cannot Open").
  bool failSetDataSource = false;

  setUp(() {
    temporaryDirectory = Directory.systemTemp.createTempSync("better_player");
    messenger.setMockMethodCallHandler(
        const MethodChannel("plugins.flutter.io/path_provider"),
        (MethodCall methodCall) async => temporaryDirectory.path);
    sentUri = null;
    failSetDataSource = false;
    // Platform side: "initialized" is sent after setDataSource.
    // (MockMethodChannel sends it as soon as the event channel is listened to,
    // which is before the file with bytes is written and setDataSource called.)
    int nextTextureId = 0;
    messenger
        .setMockMethodCallHandler(const MethodChannel("better_player_channel"),
            (MethodCall methodCall) async {
      switch (methodCall.method) {
        case "create":
          final textureId = nextTextureId++;
          messenger.setMockMethodCallHandler(
              MethodChannel("better_player_channel/videoEvents$textureId"),
              (MethodCall methodCall) async => null);
          return <String, dynamic>{"textureId": textureId};
        case "setDataSource":
          final arguments = methodCall.arguments as Map<Object?, Object?>;
          final dataSource = arguments["dataSource"] as Map<Object?, Object?>;
          sentUri = dataSource["uri"] as String?;
          const codec = StandardMethodCodec();
          Future.microtask(() => messenger.handlePlatformMessage(
                "better_player_channel/videoEvents${arguments["textureId"]}",
                failSetDataSource
                    ? codec.encodeErrorEnvelope(
                        code: "VideoError",
                        message: "Failed to load video: Cannot Open")
                    : codec.encodeSuccessEnvelope(<String, dynamic>{
                        "event": "initialized",
                        "height": 720.0,
                        "width": 1280.0,
                        "duration": 100,
                      }),
                (ByteData? data) {},
              ));
          return null;
        default:
          return <String, String>{};
      }
    });
  });

  tearDown(() => temporaryDirectory.deleteSync(recursive: true));

  List<String> createdFiles() => temporaryDirectory
      .listSync()
      .map((entity) => entity.uri.pathSegments.last)
      .toList();

  group("Memory data source", () {
    test("without videoExtension creates .temp file", () async {
      final controller =
          BetterPlayerMockController(const BetterPlayerConfiguration());
      await controller.setupDataSource(BetterPlayerDataSource.memory([1, 2]));

      expect(createdFiles(), [matches(r"^better_player_\d+\.temp$")]);
      expect(sentUri, endsWith(".temp"));
    });

    test("with videoExtension uses it", () async {
      final controller =
          BetterPlayerMockController(const BetterPlayerConfiguration());
      await controller.setupDataSource(
          BetterPlayerDataSource.memory([1, 2], videoExtension: "mp4"));

      expect(createdFiles(), [matches(r"^better_player_\d+\.mp4$")]);
      expect(sentUri, endsWith(".mp4"));
    });

    test("file is deleted on dispose", () async {
      final controller =
          BetterPlayerMockController(const BetterPlayerConfiguration());
      await controller.setupDataSource(BetterPlayerDataSource.memory([1, 2]));
      expect(createdFiles(), hasLength(1));

      controller.dispose();
      await Future<void>.delayed(const Duration(milliseconds: 50));

      expect(createdFiles(), isEmpty);
    });

    test("file is deleted on dispose when player fails to open it", () async {
      failSetDataSource = true;
      final controller =
          BetterPlayerMockController(const BetterPlayerConfiguration());
      await expectLater(
          controller.setupDataSource(BetterPlayerDataSource.memory([1, 2])),
          throwsA(isA<PlatformException>()));
      expect(createdFiles(), hasLength(1));

      controller.dispose();
      await Future<void>.delayed(const Duration(milliseconds: 50));

      expect(createdFiles(), isEmpty);
    });
  });
}
