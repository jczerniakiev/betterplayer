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

  setUp(() {
    temporaryDirectory = Directory.systemTemp.createTempSync("better_player");
    messenger.setMockMethodCallHandler(
        const MethodChannel("plugins.flutter.io/path_provider"),
        (MethodCall methodCall) async => temporaryDirectory.path);
    sentUri = null;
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
          Future.microtask(() => messenger.handlePlatformMessage(
                "better_player_channel/videoEvents${arguments["textureId"]}",
                const StandardMethodCodec()
                    .encodeSuccessEnvelope(<String, dynamic>{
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
  });
}
