import 'dart:io';

import 'package:better_player/better_player.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'better_player_mock_controller.dart';

const String _masterPlaylist = '''
#EXTM3U
#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="aud",NAME="English",LANGUAGE="en",DEFAULT=YES,URI="audio_en.m3u8"
#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="aud",NAME="Polish",LANGUAGE="pl",URI="audio_pl.m3u8"
#EXT-X-MEDIA:TYPE=SUBTITLES,GROUP-ID="subs",NAME="English subtitles",LANGUAGE="en",URI="subs_en.m3u8"
#EXT-X-STREAM-INF:BANDWIDTH=800000,RESOLUTION=640x360,AUDIO="aud",SUBTITLES="subs"
video_360.m3u8
#EXT-X-STREAM-INF:BANDWIDTH=1600000,RESOLUTION=1280x720,AUDIO="aud",SUBTITLES="subs"
video_720.m3u8
''';

const String _subtitlesPlaylist = '''
#EXTM3U
#EXT-X-TARGETDURATION:10
#EXTINF:10.0,
subs_0.vtt
#EXT-X-ENDLIST
''';

/// Serves HLS playlists. /slow/master.m3u8 is delayed, so another data source
/// can be set up while it's loading. /broken/master.m3u8 is delayed as well,
/// then the connection is dropped, so loading of the playlist fails.
class _PlaylistServer {
  static const Duration slowDelay = Duration(milliseconds: 500);
  late HttpServer _server;

  String url(String path) => "http://127.0.0.1:${_server.port}/$path";

  Future<void> start() async {
    _server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    _server.listen((HttpRequest request) async {
      final path = request.uri.path;
      if (path == "/slow/master.m3u8") {
        await Future<void>.delayed(slowDelay);
      }
      if (path == "/broken/master.m3u8") {
        await Future<void>.delayed(slowDelay);
        final socket =
            await request.response.detachSocket(writeHeaders: false);
        socket.destroy();
        return;
      }
      final body = path.endsWith("master.m3u8")
          ? _masterPlaylist
          : path.contains("subs_en.m3u8")
              ? _subtitlesPlaylist
              : "";
      request.response.write(body);
      await request.response.close();
    });
  }

  Future<void> stop() => _server.close(force: true);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final server = _PlaylistServer();

  setUpAll(() async {
    // Flutter test binding fakes every HTTP request with status 400.
    HttpOverrides.global = null;
    await server.start();
  });

  tearDownAll(() => server.stop());

  setUp(() {
    // Platform side: like the native player, a new setDataSource replaces the
    // previous one, so only the latest one gets "initialized" event.
    // (MockMethodChannel sends it only once per texture, so a data source set
    // up again would never initialize.)
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final latestSetDataSource = <Object?, int>{};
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
          final textureId =
              (methodCall.arguments as Map<Object?, Object?>)["textureId"];
          final call = latestSetDataSource[textureId] =
              (latestSetDataSource[textureId] ?? 0) + 1;
          Future<void>.delayed(const Duration(milliseconds: 20), () {
            if (latestSetDataSource[textureId] != call) {
              return;
            }
            messenger.handlePlatformMessage(
              "better_player_channel/videoEvents$textureId",
              const StandardMethodCodec()
                  .encodeSuccessEnvelope(<String, dynamic>{
                "event": "initialized",
                "height": 720.0,
                "width": 1280.0,
                "duration": 100,
              }),
              (ByteData? data) {},
            );
          });
          return null;
        default:
          return <String, String>{};
      }
    });
  });

  BetterPlayerDataSource hlsDataSource(String url) =>
      BetterPlayerDataSource.network(url,
          useAsmsSubtitles: true,
          useAsmsTracks: true,
          useAsmsAudioTracks: true);

  Future<void> waitForSlowPlaylist() => Future<void>.delayed(
      _PlaylistServer.slowDelay + const Duration(milliseconds: 500));

  List<String?> subtitleNames(BetterPlayerController controller) =>
      controller.betterPlayerSubtitlesSourceList
          .map((source) => source.type == BetterPlayerSubtitlesSourceType.none
              ? "none"
              : source.name)
          .toList();

  group("HLS data source race", () {
    test("HLS master playlist is applied (sanity check of test setup)",
        () async {
      final controller =
          BetterPlayerMockController(const BetterPlayerConfiguration());
      await controller
          .setupDataSource(hlsDataSource(server.url("slow/master.m3u8")));
      await waitForSlowPlaylist();

      expect(subtitleNames(controller), ["English subtitles", "none"]);
      expect(controller.betterPlayerAsmsAudioTracks?.length, 2);
      // Two variants plus default ("auto") track.
      expect(controller.betterPlayerAsmsTracks.length, 3);
    });

    test("previous HLS source doesn't leak into next non-HLS source", () async {
      final controller =
          BetterPlayerMockController(const BetterPlayerConfiguration());
      controller
          .setupDataSource(hlsDataSource(server.url("slow/master.m3u8")))
          .ignore();
      await controller.setupDataSource(
          BetterPlayerDataSource.network(server.url("video.mp4")));
      await waitForSlowPlaylist();

      expect(subtitleNames(controller), ["none"]);
      expect(controller.betterPlayerAsmsAudioTracks ?? [], isEmpty);
      expect(controller.betterPlayerAsmsTracks, isEmpty);
    });

    test("previous HLS source doesn't leak into next HLS source", () async {
      final controller =
          BetterPlayerMockController(const BetterPlayerConfiguration());
      controller
          .setupDataSource(hlsDataSource(server.url("slow/master.m3u8")))
          .ignore();
      await controller.setupDataSource(
          BetterPlayerDataSource.network(server.url("fast/master.m3u8")));
      await waitForSlowPlaylist();

      // Second source doesn't use ASMS subtitles, tracks nor audio tracks.
      expect(subtitleNames(controller), ["none"]);
      expect(controller.betterPlayerAsmsAudioTracks ?? [], isEmpty);
      expect(controller.betterPlayerAsmsTracks, isEmpty);
    });

    test("failed playlist load of previous source doesn't affect next source",
        () async {
      final controller =
          BetterPlayerMockController(const BetterPlayerConfiguration());
      controller
          .setupDataSource(hlsDataSource(server.url("broken/master.m3u8")))
          .ignore();
      await controller
          .setupDataSource(hlsDataSource(server.url("fast/master.m3u8")));
      await waitForSlowPlaylist();

      // Subtitles of the next source are set up once (single "none").
      expect(subtitleNames(controller), ["English subtitles", "none"]);
      expect(controller.betterPlayerAsmsAudioTracks?.length, 2);
    });

    test("same data source set up twice adds subtitles once", () async {
      final controller =
          BetterPlayerMockController(const BetterPlayerConfiguration());
      final dataSource = hlsDataSource(server.url("slow/master.m3u8"));
      controller.setupDataSource(dataSource).ignore();
      await controller.setupDataSource(dataSource);
      await waitForSlowPlaylist();

      expect(subtitleNames(controller), ["English subtitles", "none"]);
    });

    test("audio tracks of previous source are cleared", () async {
      final controller =
          BetterPlayerMockController(const BetterPlayerConfiguration());
      await controller
          .setupDataSource(hlsDataSource(server.url("fast/master.m3u8")));
      await waitForSlowPlaylist();
      expect(controller.betterPlayerAsmsAudioTracks?.length, 2);

      await controller.setupDataSource(
          BetterPlayerDataSource.network(server.url("video.mp4")));

      expect(controller.betterPlayerAsmsAudioTracks ?? [], isEmpty);
      expect(controller.betterPlayerAsmsAudioTrack, null);
    });
  });
}
