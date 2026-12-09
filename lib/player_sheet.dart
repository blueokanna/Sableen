import 'package:material_ui/material_ui.dart';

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
      useSafeArea: true,
      scrollControlDisabledMaxHeightRatio: sidePanel ? .75 : 9 / 16,
      showDragHandle: true,
      builder: (context) => SafeArea(top: false, child: builder(context)),
    );
  }
  if (wide) {
    return showDialog<T>(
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
  // The Navigator overlay is outside the locally rotated player on locked phones.
  return showDialog<T>(
    context: context,
    builder: (context) => RotatedBox(
      quarterTurns: MediaQuery.orientationOf(context) == Orientation.portrait
          ? 1
          : 0,
      child: Dialog(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: builder(context),
        ),
      ),
    ),
  );
}
