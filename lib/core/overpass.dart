import 'package:http/http.dart' as http;

/// Public Overpass servers, tried in order. The main server started refusing requests without a
/// proper User-Agent in 2026 (HTTP 406), and it is often busy, so the others are fallbacks.
const _endpoints = [
  'https://overpass-api.de/api/interpreter',
  'https://overpass.kumi.systems/api/interpreter',
  'https://overpass.private.coffee/api/interpreter',
];

const _headers = {
  'User-Agent': 'SolarPlannerCalculator/1.0 (+https://github.com/VEERA0007/Solar-Planner-Calculator)',
  'Accept': 'application/json',
};

/// Runs an Overpass query. Returns the first HTTP 200 response; if every server fails, returns the
/// last response received, or throws the last network error when none answered.
Future<http.Response> overpassQuery(String query, {Duration timeout = const Duration(seconds: 14)}) async {
  http.Response? last;
  Object? lastError;
  for (final url in _endpoints) {
    try {
      final resp = await http.post(Uri.parse(url), headers: _headers, body: {'data': query}).timeout(timeout);
      if (resp.statusCode == 200) return resp;
      last = resp;
    } catch (e) {
      lastError = e;
    }
  }
  if (last != null) return last;
  throw lastError ?? Exception('No Overpass server answered');
}
