import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'design.dart';
import 'src/rust/api/library.dart';

typedef EpisodeChoice = ({Drama season, int index});

class EpisodePicker extends StatefulWidget {
  const EpisodePicker({
    super.key,
    required this.drama,
    this.current,
    this.seasons = const [],
    this.selectSeasonFirst = false,
  });

  final Drama drama;
  final int? current;
  final List<Drama> seasons;
  final bool selectSeasonFirst;

  @override
  State<EpisodePicker> createState() => _EpisodePickerState();
}

class _EpisodePickerState extends State<EpisodePicker> {
  static const pageSize = 15;
  late Drama season = widget.drama;
  List<Episode> get episodes => season.episodes;
  List<String> get published =>
      season.publishedIds ?? [for (final episode in episodes) episode.id];
  int? get current => season.id == widget.drama.id ? widget.current : null;
  late int group = _currentGroup();
  late bool choosingSeason =
      widget.selectSeasonFirst && widget.seasons.length > 1;
  bool choosingGroup = false;

  int _currentGroup() {
    final index = current;
    return index == null
        ? 0
        : math.max(0, published.indexOf(episodes[index].id)) ~/ pageSize;
  }

  @override
  Widget build(BuildContext context) {
    final order = published;
    final files = {for (final (i, episode) in episodes.indexed) episode.id: i};
    final start = group * pageSize;
    final selected = current;
    String range(int i) =>
        '${i * pageSize + 1}–${math.min((i + 1) * pageSize, order.length)}';
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ListTile(
          title: Text(
            choosingSeason ? '系列全季' : season.title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          subtitle: choosingSeason
              ? null
              : Text(
                  [
                    if (season.episodeCount case final count?) '全 $count 集',
                    '正片 ${episodes.length} 集',
                  ].join(' · '),
                ),
          trailing: choosingSeason || order.length <= pageSize
              ? null
              : TextButton.icon(
                  onPressed: () =>
                      setState(() => choosingGroup = !choosingGroup),
                  iconAlignment: IconAlignment.end,
                  icon: Icon(
                    choosingGroup ? Icons.expand_less : Icons.expand_more,
                  ),
                  label: Text(range(group)),
                ),
        ),
        if (widget.seasons.length > 1)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: Padding(
              padding: const EdgeInsetsDirectional.only(start: 12),
              child: TextButton.icon(
                onPressed: () =>
                    setState(() => choosingSeason = !choosingSeason),
                icon: const Icon(Icons.collections_bookmark_outlined),
                label: Text(
                  choosingSeason
                      ? context.zh('返回选集', '返回選集')
                      : '第 ${season.seasonNumber} 季 · 系列全季',
                ),
              ),
            ),
          ),
        Flexible(
          child: choosingSeason
              ? ListView.builder(
                  key: const ValueKey('seasons'),
                  shrinkWrap: true,
                  itemCount: widget.seasons.length,
                  itemBuilder: (context, index) {
                    final next = widget.seasons[index];
                    return ListTile(
                      selected: next.id == season.id,
                      leading: Icon(
                        next.id == season.id
                            ? Icons.check_rounded
                            : Icons.video_library_outlined,
                      ),
                      title: Text('第 ${next.seasonNumber} 季 · ${next.title}'),
                      subtitle: Text(
                        '正片 ${next.episodes.length} / ${next.episodeCount ?? next.episodes.length} 集',
                      ),
                      onTap: () => setState(() {
                        season = next;
                        group = _currentGroup();
                        choosingGroup = false;
                        choosingSeason = false;
                      }),
                    );
                  },
                )
              : choosingGroup
              ? GridView.builder(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 8,
                  ),
                  gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                    maxCrossAxisExtent: 140,
                    mainAxisExtent: 48,
                    crossAxisSpacing: 4,
                    mainAxisSpacing: 4,
                  ),
                  shrinkWrap: true,
                  itemCount: (order.length + pageSize - 1) ~/ pageSize,
                  itemBuilder: (context, i) => OutlinedButton(
                    onPressed: () => setState(() {
                      group = i;
                      choosingGroup = false;
                    }),
                    child: Text(range(i)),
                  ),
                )
              : ListView.builder(
                  key: ValueKey((season.id, group)),
                  shrinkWrap: true,
                  itemCount: math.min(pageSize, order.length - start),
                  itemBuilder: (context, row) {
                    final index = files[order[start + row]];
                    return ListTile(
                      enabled: index != null,
                      selected: index != null && index == selected,
                      leading: Icon(
                        index == null
                            ? Icons.list_alt_outlined
                            : index == selected
                            ? Icons.play_arrow_rounded
                            : Icons.play_circle_outline,
                      ),
                      title: Text(
                        index == null
                            ? '第${start + row + 1}集'
                            : episodes[index].title,
                      ),
                      trailing: index == null
                          ? Text(context.zh('暂无正片', '暫無正片'))
                          : null,
                      onTap: index == null
                          ? null
                          : () => Navigator.pop(context, (
                              season: season,
                              index: index,
                            )),
                    );
                  },
                ),
        ),
      ],
    );
  }
}
