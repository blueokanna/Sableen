import 'src/rust/api/library.dart';

/// Normalizes titles and queries for Chinese keyword matching: full-width and
/// half-width punctuation, spaces and case never affect the result.
String normalizeSearchText(String value) {
  var text = value.toLowerCase();
  text = text.replaceAll(RegExp(r'[\s\u3000]+'), '');
  text = text.replaceAll(
    RegExp(
      r"""[\u3001\u3002\uff01\uff0c\uff1a\uff1b\uff1f,.!?;:"“”‘’'（）()【】\[\]《》<>·—\-_/\\|~`]+""",
    ),
    '',
  );
  return text;
}

int? searchScore(
  String query,
  String title, {
  List<String> tags = const [],
  String? description,
}) {
  final q = normalizeSearchText(query);
  if (q.isEmpty) return null;
  final t = normalizeSearchText(title);
  if (t.isEmpty) return null;
  final tokens = query
      .trim()
      .split(RegExp(r'\s+'))
      .map(normalizeSearchText)
      .where((token) => token.isNotEmpty)
      .toList(growable: false);
  final tagText = normalizeSearchText(tags.join(' '));
  final detail = normalizeSearchText(description ?? '');
  bool includesAll(String value) =>
      tokens.isNotEmpty && tokens.every(value.contains);

  if (t == q) return 1000;
  if (t.startsWith(q)) {
    return 940 - (t.length - q.length).clamp(0, 80);
  }
  final index = t.indexOf(q);
  if (index >= 0) return 860 - index.clamp(0, 80);
  if (includesAll(t)) return 780;
  final gaps = orderedMatch(q, t);
  if (gaps != null) return 700 - gaps.clamp(0, 80);
  if (tagText.contains(q)) return 640;
  if (includesAll(tagText)) return 600;
  if (includesAll('$t$tagText$detail')) return 560;
  if (detail.contains(q)) return 420;
  if (includesAll(detail)) return 380;
  final similarity = diceSimilarity(q, t);
  if (similarity >= .42) return 300 + (similarity * 100).round();
  return null;
}

List<Drama> rankSearchResults(
  String query,
  Iterable<Drama> titles, {
  String? Function(Drama)? descriptionOf,
}) {
  final ranked = <(int, Drama)>[];
  final seen = <String>{};
  for (final drama in titles) {
    if (!seen.add(drama.id)) continue;
    final score = searchScore(
      query,
      drama.title,
      tags: drama.tags,
      description: descriptionOf?.call(drama),
    );
    if (score != null) ranked.add((score, drama));
  }
  ranked.sort((a, b) {
    final score = b.$1.compareTo(a.$1);
    if (score != 0) return score;
    final episodes = (b.$2.episodeCount ?? 0).compareTo(a.$2.episodeCount ?? 0);
    if (episodes != 0) return episodes;
    return a.$2.title.length.compareTo(b.$2.title.length);
  });
  return [for (final (_, drama) in ranked) drama];
}

int? orderedMatch(String needle, String haystack) {
  var cursor = 0;
  var gaps = 0;
  var previous = -1;
  for (final rune in needle.runes) {
    final at = haystack.indexOf(String.fromCharCode(rune), cursor);
    if (at < 0) return null;
    if (previous >= 0) gaps += at - previous - 1;
    previous = at;
    cursor = at + 1;
  }
  return gaps;
}

double diceSimilarity(String left, String right) {
  final a = titleBigrams(left);
  final b = titleBigrams(right);
  if (a.isEmpty || b.isEmpty) return 0;
  final shared = a.intersection(b).length;
  return 2 * shared / (a.length + b.length);
}

Set<String> titleBigrams(String value) {
  final runes = value.runes.toList(growable: false);
  if (runes.length < 2) return {value};
  return {
    for (var i = 0; i < runes.length - 1; i++)
      String.fromCharCodes(runes, i, i + 2),
  };
}
