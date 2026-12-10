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
    duration: TheaterMotion.duration(context, Durations.short4),
    curve: TheaterMotion.enter,
    builder: (context, opacity, child) => opacity == 0 && !visible
        ? const SizedBox.shrink()
        : IgnorePointer(
            ignoring: !visible,
            child: ExcludeFocus(
              excluding: !visible,
              child: ExcludeSemantics(
                excluding: !visible,
                child: Transform.translate(
                  offset: Offset(0, 6 * (1 - opacity)),
                  child: Opacity(opacity: opacity, child: child),
                ),
              ),
            ),
          ),
    child: Stack(
      fit: StackFit.expand,
      children: [
        IgnorePointer(
          child: Align(
            alignment: Alignment.topCenter,
            child: SizedBox(
              height: 168,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Colors.black.withValues(alpha: .62),
                      Colors.black.withValues(alpha: 0),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
        IgnorePointer(
          child: Align(
            alignment: Alignment.bottomCenter,
            child: SizedBox(
              height: 280,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.bottomCenter,
                    end: Alignment.topCenter,
                    colors: [
                      Colors.black.withValues(alpha: .68),
                      Colors.black.withValues(alpha: 0),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
        SafeArea(
          minimum: const EdgeInsets.fromLTRB(8, 8, 8, 14),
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
                    style:
                        (compact
                                ? theme.textTheme.titleMedium
                                : theme.textTheme.titleLarge)
                            ?.copyWith(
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
                      end: 8,
                      top: 64,
                      bottom: constraints.maxHeight * .38,
                      child: Align(
                        alignment: Alignment.centerRight,
                        child: SingleChildScrollView(
                          primary: false,
                          child: _ActionRail(actions: actions),
                        ),
                      ),
                    ),
                  Align(
                    alignment: Alignment.bottomCenter,
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        maxWidth: 560,
                        maxHeight:
                            constraints.maxHeight * (sideActions ? .4 : .54),
                      ),
                      child: Card.filled(
                        color: theme.colorScheme.surfaceContainerHigh
                            .withValues(
                              alpha: MediaQuery.highContrastOf(context)
                                  ? 1
                                  : .92,
                            ),
                        elevation: 0,
                        clipBehavior: Clip.hardEdge,
                        child: Padding(
                          padding: const EdgeInsetsDirectional.fromSTEB(
                            14,
                            10,
                            14,
                            6,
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
      ],
    ),
  );
}

class _ActionRail extends StatelessWidget {
  const _ActionRail({required this.actions});

  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surfaceContainerHigh.withValues(alpha: .76),
        borderRadius: BorderRadius.circular(26),
        border: Border.all(color: colors.outlineVariant.withValues(alpha: .38)),
        boxShadow: [
          BoxShadow(
            color: colors.shadow.withValues(alpha: .22),
            blurRadius: 18,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Padding(
        padding: const EdgeInsets.all(3),
        child: IconButtonTheme(
          data: const IconButtonThemeData(
            style: ButtonStyle(
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              visualDensity: VisualDensity.compact,
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final action in actions)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: action,
                ),
            ],
          ),
        ),
      ),
    );
  }
}
