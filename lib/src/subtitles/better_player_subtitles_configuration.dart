// Flutter imports:
import 'package:material_ui/material_ui.dart';

///Configuration of subtitles - colors/padding/font. Used in
///BetterPlayerConfiguration.
class BetterPlayerSubtitlesConfiguration {
  ///Subtitle font size
  final double fontSize;

  ///Subtitle font color
  final Color fontColor;

  ///Enable outline (border) of the text
  final bool outlineEnabled;

  ///Color of the outline stroke
  final Color outlineColor;

  ///Outline stroke size
  final double outlineSize;

  ///Font family of the subtitle
  final String fontFamily;

  ///Left padding of the subtitle
  final double leftPadding;

  ///Right padding of the subtitle
  final double rightPadding;

  ///Bottom padding of the subtitle
  final double bottomPadding;

  ///Alignment of the subtitle
  final Alignment alignment;

  ///Background color of the subtitle
  final Color backgroundColor;

  ///Whether the built-in subtitles drawer renders. Set to false when a custom
  ///[BetterPlayerConfiguration.overlay] handles subtitles, to avoid rendering
  ///them twice.
  final bool enabled;

  ///iOS only. Whether the native player may render the subtitle/closed caption
  ///tracks of the video itself. Off by default, because on iOS the video is
  ///rendered by an AVPlayerLayer, which renders those tracks whenever the
  ///"Closed Captions + SDH" accessibility setting is on - drawing them on top
  ///of the ones drawn by better_player. Set to true to get back the system
  ///behaviour, e.g. when [enabled] is false and no custom overlay draws them.
  final bool nativeSubtitlesEnabled;

  const BetterPlayerSubtitlesConfiguration({
    this.fontSize = 14,
    this.fontColor = Colors.white,
    this.outlineEnabled = true,
    this.outlineColor = Colors.black,
    this.outlineSize = 2.0,
    this.fontFamily = "Roboto",
    this.leftPadding = 8.0,
    this.rightPadding = 8.0,
    this.bottomPadding = 20.0,
    this.alignment = Alignment.center,
    this.backgroundColor = Colors.transparent,
    this.enabled = true,
    this.nativeSubtitlesEnabled = false,
  });
}
