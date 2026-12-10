import 'package:flutter_test/flutter_test.dart';
import 'package:sableen/search.dart';
import 'package:sableen/src/rust/api/library.dart';

Drama drama(String id, String title, {List<String> tags = const []}) =>
    Drama(id: id, title: title, tags: tags, episodes: const []);

void main() {
  test('A title prefix matches the rest of the title', () {
    final title = drama('1', '我只想当纨绔，却成一代权臣', tags: const ['古装']);
    expect(
      searchScore('我只想当纨绔', title.title, tags: title.tags),
      greaterThanOrEqualTo(900),
    );
    expect(rankSearchResults('我只想当纨绔', [title]), [title]);
  });

  test('Spacing and punctuation do not change the match', () {
    final title = drama('1', '我只想当纨绔，却成一代权臣');
    expect(
      searchScore(' 我只想 当纨绔 ', title.title, tags: title.tags),
      greaterThan(0),
    );
    expect(normalizeSearchText('我，只想。当纨绔！'), '我只想当纨绔');
  });

  test('Tags and multi-term queries are searched', () {
    final title = drama('1', '权臣归来', tags: const ['古装', '朝堂谋略']);
    expect(searchScore('古装', title.title, tags: title.tags), greaterThan(0));
    expect(searchScore('权臣 古装', title.title, tags: title.tags), greaterThan(0));
    expect(searchScore('权臣 漫剧', title.title, tags: title.tags), isNull);
  });

  test('Character order and near typos still rank the title', () {
    final title = drama('1', '我只想当纨绔，却成一代权臣');
    expect(orderedMatch('我当纨绔', title.title), isNotNull);
    expect(diceSimilarity('我只想当纨裤', title.title), greaterThan(.42));
    expect(searchScore('我只想当纨裤', title.title), greaterThan(0));
  });

  test('Exact titles rank before fuzzy candidates', () {
    final exact = drama('1', '我只想当纨绔，却成一代权臣');
    final related = drama('2', '谁说纨绔不能当状元');
    final ranked = rankSearchResults('我只想当纨绔，却成一代权臣', [related, exact]);
    expect(ranked.first, exact);
  });
}
