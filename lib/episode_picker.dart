import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'design.dart';
import 'episode_media.dart';
import 'hongguo_guest.dart';
import 'src/rust/api/discovery.dart';
import 'src/rust/api/library.dart';

typedef EpisodeChoice = ({Drama season, int index});

class EpisodePicker extends StatefulWidget {
  const EpisodePicker({
    super.key,
    required this.drama,
    this.current,
    this.seasons = const [],
    this.editionsFor,
    this.history = const [],
    this.guestPages = const HongguoGuestPages.empty(),
    this.descriptionFor,
    this.castFor,
    this.selectSeasonFirst = false,
  });

  final Drama drama;
  final int? current;
  final List<Drama> seasons;
  final List<Drama> Function(Drama)? editionsFor;
  final List<Progress> history;
  final HongguoGuestPages guestPages;
  final String? Function(Drama)? descriptionFor;
  final Future<List<PublicCastMember>> Function(Drama)? castFor;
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

  Future<void> _copyTitle() async {
    String message;
    try {
      await Clipboard.setData(ClipboardData(text: season.title));
      if (!mounted) return;
      message = context.zh('已复制剧名', '已複製劇名');
    } on PlatformException {
      if (!mounted) return;
      message = context.zh('无法访问剪贴板', '無法存取剪貼簿');
    }
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  void _showDetails(String? description) {
    final drama = season;
    final cast = widget.castFor?.call(drama);
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: SelectableText(drama.title),
        content: SizedBox(
          width: 420,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (description != null) SelectableText(description),
              if (cast != null)
                FutureBuilder<List<PublicCastMember>>(
                  future: cast,
                  builder: (context, snapshot) {
                    if (snapshot.hasError) {
                      return Text(context.zh('暂时无法读取演职员', '暫時無法讀取演職員'));
                    }
                    if (!snapshot.hasData) {
                      return const LinearProgressIndicator();
                    }
                    if (snapshot.requireData.isEmpty) {
                      return Text(context.zh('暂无公开演职员信息', '暫無公開演職員資料'));
                    }
                    return Column(
                      children: [
                        for (final person in snapshot.requireData)
                          ListTile(
                            contentPadding: EdgeInsets.zero,
                            title: Text(person.name),
                            subtitle: person.role.isEmpty
                                ? null
                                : Text(person.role),
                            trailing: const Icon(Icons.open_in_new_rounded),
                            onTap: () => openHongguoGuestPage(
                              context,
                              Uri.https(
                                'hongguoduanju.com',
                                '/character/${person.id}',
                              ),
                            ),
                          ),
                      ],
                    );
                  },
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(context.zh('关闭', '關閉')),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final order = published;
    final editions = widget.editionsFor?.call(season) ?? const <Drama>[];
    final files = {for (final (i, episode) in episodes.indexed) episode.id: i};
    final progressById = {
      for (final p in widget.history)
        if (p.drama == season.id) p.episode: p,
    };
    final start = group * pageSize;
    final selected = current;
    final description = widget.descriptionFor?.call(season);
    String range(int i) =>
        '${i * pageSize + 1}–${math.min((i + 1) * pageSize, order.length)}';
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ListTile(
          title: SelectableText(
            choosingSeason ? '系列全季' : season.title,
            maxLines: 2,
          ),
          subtitle: choosingSeason
              ? null
              : Text(
                  [
                    if (season.episodeCount case final count?) '全 $count 集',
                    '正片 ${season.fullEpisodes.length} 集',
                  ].join(' · '),
                ),
          trailing: choosingSeason
              ? null
              : Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (description != null || widget.castFor != null)
                      IconButton(
                        tooltip: context.zh('剧目简介', '劇目簡介'),
                        icon: const Icon(Icons.info_outline_rounded),
                        onPressed: () => _showDetails(description),
                      ),
                    IconButton(
                      tooltip: context.zh('复制剧名', '複製劇名'),
                      icon: const Icon(Icons.content_copy_rounded),
                      onPressed: _copyTitle,
                    ),
                    if (order.length > pageSize)
                      TextButton.icon(
                        onPressed: () =>
                            setState(() => choosingGroup = !choosingGroup),
                        iconAlignment: IconAlignment.end,
                        icon: Icon(
                          choosingGroup ? Icons.expand_less : Icons.expand_more,
                        ),
                        label: Text(range(group)),
                      ),
                  ],
                ),
        ),
        if (!choosingSeason && editions.length > 1)
          SegmentedButton<String>(
            segments: [
              for (final e in editions)
                ButtonSegment(
                  value: e.id,
                  label: Text(
                    '${e == editions.first ? context.zh('红果', '紅果') : 'FlickReels'} ${e.episodeCount} 集',
                  ),
                ),
            ],
            selected: {season.id},
            onSelectionChanged: (ids) => setState(() {
              season = editions.firstWhere((e) => e.id == ids.single);
              group = _currentGroup();
              choosingGroup = false;
            }),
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
                        '正片 ${next.fullEpisodes.length} / ${next.episodeCount ?? next.episodes.length} 集',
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
                    final id = order[start + row];
                    final index = files[id];
                    final page = widget.guestPages.episode(season.id, id);
                    final preview = index != null && episodes[index].isPreview;
                    final progress = progressById[id];
                    final hasProgress =
                        progress != null &&
                        index != null &&
                        !episodes[index].replacesShorterCut(progress) &&
                        !episodes[index].hasLongerHistory(progress);
                    final details = [
                      if (preview) '播放片段',
                      if (hasProgress)
                        progress.completed
                            ? '已看完'
                            : '${context.zh('续播', '續播')} ${playbackClock(progress.positionMs)}',
                    ];
                    final official = context.zh('官网观看', '官網觀看');
                    return ListTile(
                      enabled: index != null || page != null,
                      selected: index != null && index == selected,
                      leading: Icon(
                        index == null
                            ? page == null
                                  ? Icons.list_alt_outlined
                                  : Icons.open_in_new_rounded
                            : index == selected
                            ? Icons.play_arrow_rounded
                            : Icons.play_circle_outline,
                      ),
                      title: Text(
                        index == null
                            ? '第${start + row + 1}集'
                            : episodes[index].title,
                      ),
                      subtitle: details.isEmpty
                          ? null
                          : Text(details.join(' · ')),
                      trailing: index == null
                          ? Text(
                              page == null
                                  ? context.zh('暂无正片', '暫無正片')
                                  : official,
                            )
                          : page != null
                          ? IconButton(
                              tooltip: official,
                              icon: const Icon(Icons.open_in_new_rounded),
                              onPressed: () =>
                                  openHongguoGuestPage(context, page),
                            )
                          : null,
                      onTap: index == null
                          ? page == null
                                ? null
                                : () => openHongguoGuestPage(context, page)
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
