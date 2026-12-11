import 'search.dart';
import 'src/rust/api/library.dart';

final _suffix = RegExp(
  r'[（(\s]*第?([1-9][0-9]{0,2}|[一二三四五六七八九]?十[一二三四五六七八九]?|[一二三四五六七八九])[季部][）)\s]*$',
);
const _digits = '零一二三四五六七八九';
final _names = Expando<({String base, String key, int number})>();

extension SeasonIdentity on Drama {
  ({String base, String key, int number}) get seasonIdentity {
    final cached = _names[this];
    if (cached != null) return cached;
    final match = _suffix.firstMatch(title);
    final base = (match == null ? title : title.substring(0, match.start))
        .trim();
    final label = match?.group(1);
    int number(String label) {
      final decimal = int.tryParse(label);
      if (decimal != null) return decimal;
      final parts = label.split('十');
      if (parts.length == 1) return _digits.indexOf(label);
      return 10 * (parts.first.isEmpty ? 1 : _digits.indexOf(parts.first)) +
          (parts.last.isEmpty ? 0 : _digits.indexOf(parts.last));
    }

    return _names[this] = (
      base: base,
      key: normalizeSearchText(base),
      number: seasonNumber ?? (label == null ? 1 : number(label)),
    );
  }

  bool sharesSeries(Drama other) {
    if (id == other.id) return true;
    if (seriesGroup != null && other.seriesGroup != null) {
      return seriesGroup == other.seriesGroup;
    }
    final key = seasonIdentity.key;
    return key.isNotEmpty && key == other.seasonIdentity.key;
  }
}
