import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

class PlaybackShortcuts extends StatelessWidget {
  const PlaybackShortcuts({
    super.key,
    required this.onToggle,
    required this.onEpisode,
    required this.onSeek,
    required this.child,
    this.enabled = true,
    this.onFullscreen,
    this.onPicker,
    this.onControls,
  });

  final VoidCallback onToggle;
  final ValueChanged<int> onEpisode;
  final ValueChanged<int> onSeek;
  final Widget child;
  final bool enabled;
  final VoidCallback? onFullscreen;
  final VoidCallback? onPicker;
  final VoidCallback? onControls;

  @override
  Widget build(BuildContext context) => Focus(
    autofocus: true,
    includeSemantics: false,
    onKeyEvent: (_, event) {
      final keyboard = HardwareKeyboard.instance;
      if (!enabled ||
          ModalRoute.of(context)?.isCurrent == false ||
          keyboard.isAltPressed ||
          keyboard.isControlPressed ||
          keyboard.isMetaPressed ||
          keyboard.isShiftPressed ||
          event is! KeyDownEvent && event is! KeyRepeatEvent) {
        return KeyEventResult.ignored;
      }
      switch (event.logicalKey) {
        case LogicalKeyboardKey.space:
        case LogicalKeyboardKey.keyK:
          if (event is KeyDownEvent) onToggle();
        case LogicalKeyboardKey.arrowUp:
        case LogicalKeyboardKey.pageUp:
          if (event is KeyDownEvent) onEpisode(-1);
        case LogicalKeyboardKey.arrowDown:
        case LogicalKeyboardKey.pageDown:
          if (event is KeyDownEvent) onEpisode(1);
        case LogicalKeyboardKey.keyF:
          if (onFullscreen == null) return KeyEventResult.ignored;
          if (event is KeyDownEvent) onFullscreen!();
        case LogicalKeyboardKey.keyJ:
          if (onPicker == null) return KeyEventResult.ignored;
          if (event is KeyDownEvent) onPicker!();
        case LogicalKeyboardKey.keyC:
          if (onControls == null) return KeyEventResult.ignored;
          if (event is KeyDownEvent) onControls!();
        case LogicalKeyboardKey.arrowLeft:
          onSeek(-10000);
        case LogicalKeyboardKey.arrowRight:
          onSeek(10000);
        default:
          return KeyEventResult.ignored;
      }
      return KeyEventResult.handled;
    },
    child: child,
  );
}
