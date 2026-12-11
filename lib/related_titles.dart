import 'dart:math';

import 'search.dart';
import 'season_identity.dart';
import 'src/rust/api/library.dart';

/// Prefer another series with shared genres or title fragments. Within that
/// pool, exhaust unseen titles before recycling the least recently played one.
Iterable<Drama> relatedTitles({
  required Drama from,
  required Iterable<Drama> candidates,
  required Map<String, int> historyRank,
  required int Function(Drama) sessionRank,
  required Random random,
}) sync* {
  final tags = from.tags.toSet();
  final title = from.seasonIdentity.key;
  final scored =
      [
        for (final drama in candidates)
          (
            drama: drama,
            recent: sessionRank(drama),
            affinity:
                2 * drama.tags.toSet().intersection(tags).length +
                diceSimilarity(title, drama.seasonIdentity.key),
            rank: historyRank[drama.id] ?? historyRank.length,
          ),
      ]..sort((a, b) {
        if ((a.affinity > 0) != (b.affinity > 0)) {
          return a.affinity > 0 ? -1 : 1;
        }
        final recency = a.recent.compareTo(b.recent);
        if (recency != 0) return recency;
        final affinity = b.affinity.compareTo(a.affinity);
        return affinity == 0 ? a.rank.compareTo(b.rank) : affinity;
      });
  while (scored.isNotEmpty) {
    final first = scored.first;
    final count = scored
        .take(4)
        .takeWhile(
          (s) => s.recent == first.recent && s.affinity >= first.affinity * .6,
        )
        .length;
    yield scored.removeAt(random.nextInt(count)).drama;
  }
}
