/// Endpoints for the "request" actions the TV context menus need (owner request 2026-11-28:
/// request the missing parts of a collection / of series seasons). Pure so the mapping is testable.
String collectionRequestPath(int collectionId) =>
    '/api/collections/$collectionId/search';

String seasonRequestPath(int seriesId, int seasonNumber) =>
    '/api/series/$seriesId/seasons/$seasonNumber/request';

String missingSeasonsRequestPath(int seriesId) =>
    '/api/series/$seriesId/request-missing-seasons';

String similarTitlesPath({required bool series, required int id}) =>
    series ? '/api/series/$id/similar' : '/api/movies/$id/similar';
