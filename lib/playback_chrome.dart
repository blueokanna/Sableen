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
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w700,
                  height: 1.15,
                ),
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
          // Keep portrait actions within thumb reach without covering the
          // metadata or transport. Short landscape viewports use a top row.
          final sideActions =
              compact &&
              constraints.maxHeight > 550 &&
              MediaQuery.textScalerOf(context).scale(16) <= 20;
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
                        if (!sideActions)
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
              if (sideActions)
                PositionedDirectional(
                  end: 0,
                  top: 0,
                  bottom: constraints.maxHeight * .42,
                  child: Align(
                    alignment: Alignment.bottomRight,
                    child: SingleChildScrollView(
                      primary: false,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: actions,
                      ),
                    ),
                  ),
                ),
              Align(
                alignment: Alignment.bottomCenter,
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: 720,
                    maxHeight:
                        constraints.maxHeight * (sideActions ? .42 : .58),
                  ),
                  child: Card.filled(
                    color: theme.colorScheme.surfaceContainerHigh.withValues(
                      alpha: MediaQuery.highContrastOf(context) ? 1 : .94,
                    ),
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
