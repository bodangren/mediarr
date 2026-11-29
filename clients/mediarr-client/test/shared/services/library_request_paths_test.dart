import 'package:flutter_test/flutter_test.dart';
import 'package:mediarr_client/shared/services/library_request_paths.dart';

/// Owner request 2026-11-28: "request the missing parts of the collection" and "same for the
/// seasons in series" must reach the request endpoints from the TV context menus.
void main() {
  test('maps collection and season requests to their endpoints', () {
    expect(collectionRequestPath(3), '/api/collections/3/search');
    expect(seasonRequestPath(2, 4), '/api/series/2/seasons/4/request');
    expect(missingSeasonsRequestPath(2), '/api/series/2/request-missing-seasons');
  });

  test('maps similar-title lookups per media type', () {
    expect(similarTitlesPath(series: false, id: 7), '/api/movies/7/similar');
    expect(similarTitlesPath(series: true, id: 7), '/api/series/7/similar');
  });
}
