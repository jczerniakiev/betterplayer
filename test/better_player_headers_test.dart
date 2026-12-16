import 'package:better_player/better_player.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'better_player_mock_controller.dart';
import 'better_player_test_utils.dart';
import 'mock_method_channel.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final MockMethodChannel mockMethodChannel = MockMethodChannel();
  Map<Object?, Object?>? sentHeaders;

  setUp(() {
    sentHeaders = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(mockMethodChannel.channel,
            (MethodCall methodCall) {
      if (methodCall.method == "setDataSource") {
        final arguments = methodCall.arguments as Map<Object?, Object?>;
        final dataSource = arguments["dataSource"] as Map<Object?, Object?>;
        sentHeaders = dataSource["headers"] as Map<Object?, Object?>?;
      }
      return mockMethodChannel.handle(methodCall);
    });
  });

  BetterPlayerDataSource tokenDataSource(Map<String, String>? headers) =>
      BetterPlayerDataSource.network(
        BetterPlayerTestUtils.forBiggerBlazesUrl,
        headers: headers,
        drmConfiguration: BetterPlayerDrmConfiguration(
          drmType: BetterPlayerDrmType.token,
          token: "Bearer test-token",
        ),
      );

  group("Data source headers", () {
    test("token DRM with const headers sets up data source", () async {
      final controller =
          BetterPlayerMockController(const BetterPlayerConfiguration());
      await controller
          .setupDataSource(tokenDataSource(const {"X-Test": "value"}));
      expect(sentHeaders, {
        "X-Test": "value",
        "Authorization": "Bearer test-token",
      });
    });

    test("token DRM doesn't modify data source headers", () async {
      final controller =
          BetterPlayerMockController(const BetterPlayerConfiguration());
      final headers = <String, String>{"X-Test": "value"};
      await controller.setupDataSource(tokenDataSource(headers));
      expect(headers, {"X-Test": "value"});
      expect(controller.betterPlayerDataSource!.headers, {"X-Test": "value"});
      expect(sentHeaders?["Authorization"], "Bearer test-token");
    });

    test("token DRM without headers sends only Authorization", () async {
      final controller =
          BetterPlayerMockController(const BetterPlayerConfiguration());
      await controller.setupDataSource(tokenDataSource(null));
      expect(sentHeaders, {"Authorization": "Bearer test-token"});
    });

    test("headers without DRM are sent unchanged", () async {
      final controller =
          BetterPlayerMockController(const BetterPlayerConfiguration());
      await controller.setupDataSource(BetterPlayerDataSource.network(
        BetterPlayerTestUtils.forBiggerBlazesUrl,
        headers: const {"X-Test": "value"},
      ));
      expect(sentHeaders, {"X-Test": "value"});
    });
  });
}
