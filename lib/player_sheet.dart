import 'package:material_ui/material_ui.dart';

import 'design.dart';
import 'playback_window.dart';

Future<T?> showPlayerSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  required bool rotated,
  bool sidePanel = false,
}) {
  final wide = sidePanel && !rotated && MediaQuery.sizeOf(context).width >= 900;
  if (!rotated && !wide) {
    return showModalBottomSheet<T>(
      context: context,
      sheetAnimationStyle: TheaterMotion.panel(context),
      useSafeArea: true,
      scrollControlDisabledMaxHeightRatio: sidePanel ? .86 : 9 / 16,
      showDragHandle: true,
      builder: (context) => SafeArea(top: false, child: builder(context)),
    );
  }
  if (wide) {
    return showPlayerDialog<T>(
      context: context,
      builder: (context) => Dialog(
        alignment: AlignmentDirectional.centerEnd,
        insetPadding: const EdgeInsets.all(16),
        child: SizedBox(
          width: 440,
          height: MediaQuery.sizeOf(context).height * .85,
          child: builder(context),
        ),
      ),
    );
  }
  return showPlayerDialog<T>(
    context: context,
    rotated: true,
    builder: (context) => Dialog(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: Builder(builder: builder),
      ),
    ),
  );
}

/// Dialog routes are hosted outside the locally rotated video viewport.
Future<T?> showPlayerDialog<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool rotated = false,
}) {
  return showDialog<T>(
    context: context,
    animationStyle: TheaterMotion.panel(context),
    builder: (context) {
      final mediaQuery = MediaQuery.of(context);
      final rotate = rotated && mediaQuery.orientation == Orientation.portrait;
      if (!rotate) return builder(context);
      return RotatedBox(
        quarterTurns: 1,
        child: MediaQuery(
          data: clockwisePlaybackViewport(mediaQuery),
          child: Builder(builder: builder),
        ),
      );
    },
  );
}
