import 'package:media_kit/media_kit.dart';

Future<void> openPlayerMedia(Player player, Media media, {required bool play}) =>
    player.open(media, play: play);
