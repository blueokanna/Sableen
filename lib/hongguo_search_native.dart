import 'package:flutter/foundation.dart';

import 'hongguo_session.dart';
import 'native_stream.dart';
import 'src/rust/api/discovery.dart';
import 'src/rust/api/hongguo.dart';

/// One page of the signed App keyword index. The native client registers the
/// same anonymous installation used for playback, so a search before the first
/// playback does not create a second identity.
Future<PublicSearch> searchHongguoApp(String query) async {
  if (kIsWeb) throw UnsupportedError('App search is native only');
  final route = await systemMediaRoute(hongguoOrigin);
  final result = await hongguoSession.run<HongguoSearch>(
    (profile) => searchHongguo(
      profileJson: profile,
      query: query,
      proxyRoute: route,
    ).timeout(const Duration(seconds: 15)),
    (value) => value.profileJson,
  );
  return decodePublicSearch(json: result.resultsJson);
}
