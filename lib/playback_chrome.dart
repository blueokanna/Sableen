import 'package:material_ui/material_ui.dart';

import 'design.dart';

/// Positions the playback controls in the current video viewport.
class PlaybackChrome extends StatelessWidget {
  const PlaybackChrome({
    super.key,
    required this.visible,
    required this.back,
    required this.actions,
    required this.title,
    required this.episode,
    required this.settings,
    required this.transport,
  });

  final bool visible;
  final Widget back;
  final List<Widget> actions;
  final String title;
  final String episode;
  final List<Widget> settings;
  final Widget transport;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(end: visible ? 1 : 0),
    duration: motion(context),
    curve: fluidCurve,
    builder: (context, opacity, child) => opacity == 0 && !visible
        ? const SizedBox.shrink()
        : IgnorePointer(
            ignoring: !visible,
            child: ExcludeFocus(
              excluding: !visible,
              child: ExcludeSemantics(
                excluding: !visible,
                child: Opacity(opacity: opacity, child: child),
              ),
            ),
          ),
    child: SafeArea(
      minimum: const EdgeInsets.all(8),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final compact = constraints.maxWidth < 600;
          final theme = Theme.of(context);
          final titleBlock = Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                title,
                maxLines: compact ? 2 : 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleMedium,
              ),
              Text(
                episode,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          );
          final options = Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            alignment: WrapAlignment.end,
            spacing: 2,
            children: settings,
          );
          return Stack(
            children: [
              Align(
                alignment: Alignment.topCenter,
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: 920,
                    maxHeight: constraints.maxHeight * .41,
                  ),
                  child: SingleChildScrollView(
                    primary: false,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        back,
                        Expanded(
                          child: Wrap(
                            alignment: WrapAlignment.end,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            spacing: 4,
                            children: actions,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              Align(
                alignment: Alignment.bottomCenter,
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: 720,
                    maxHeight: constraints.maxHeight * .58,
                  ),
                  child: Card.filled(
                    clipBehavior: Clip.hardEdge,
                    child: Padding(
                      padding: const EdgeInsetsDirectional.fromSTEB(
                        12,
                        8,
                        12,
                        4,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Flexible(
                            child: SingleChildScrollView(
                              primary: false,
                              child: compact
                                  ? Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.stretch,
                                      children: [titleBlock, options],
                                    )
                                  : Row(
                                      children: [
                                        Expanded(child: titleBlock),
                                        ConstrainedBox(
                                          constraints: const BoxConstraints(
                                            maxWidth: 360,
                                          ),
                                          child: options,
                                        ),
                                      ],
                                    ),
                            ),
                          ),
                          transport,
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    ),
  );
}
