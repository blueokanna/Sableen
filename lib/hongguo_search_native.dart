import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'hongguo_playback.dart';
import 'native_stream.dart';
import 'src/rust/api/discovery.dart';
import 'src/rust/api/hongguo.dart';

({DateTime at, String value})? _route;
const _routeLifetime = Duration(seconds: 30);

Future<String> _searchRoute() async {
  final cached = _route;
  if (cached != null && DateTime.now().difference(cached.at) < _routeLifetime) {
    return cached.value;
  }
  final value = await systemMediaRoute(
    Uri.parse('https://api5-normal-sinfonlinea.fqnovel.com/'),
  );
  _route = (at: DateTime.now(), value: value);
  return value;
}

/// One page of the signed App keyword index. The native client registers the
/// same anonymous installation used for playback, so a search before the first
/// playback does not create a second identity.
Future<PublicSearch> searchHongguoApp(String query) async {
  if (kIsWeb) throw UnsupportedError('App search is native only');
  final store = SharedPreferencesAsync();
  final profile = await store.getString(hongguoProfileKey) ?? '';
  final route = await _searchRoute();
  final result = await searchHongguo(
    profileJson: profile,
    query: query,
    proxyRoute: route,
  ).timeout(const Duration(seconds: 15));
  try {
    await store.setString(hongguoProfileKey, result.profileJson);
  } on Exception {
    // The search result remains usable; a later request may register again.
  }
  return decodePublicSearch(json: result.resultsJson);
}
