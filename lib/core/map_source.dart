import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

enum MapSourceKind { esri, mapbox }

/// Which satellite imagery the roof map uses. Saved on the phone.
class MapSourceConfig {
  final MapSourceKind kind;
  final String mapboxToken;
  const MapSourceConfig({this.kind = MapSourceKind.esri, this.mapboxToken = ''});

  bool get mapboxReady => mapboxToken.trim().isNotEmpty;

  static Future<MapSourceConfig> load() async {
    try {
      final p = await SharedPreferences.getInstance();
      final token = p.getString('map_mapbox_token') ?? '';
      final wantsMapbox = p.getString('map_source') == 'mapbox';
      return MapSourceConfig(
        kind: wantsMapbox && token.trim().isNotEmpty ? MapSourceKind.mapbox : MapSourceKind.esri,
        mapboxToken: token,
      );
    } catch (_) {
      return const MapSourceConfig();
    }
  }

  Future<void> save() async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.setString('map_source', kind == MapSourceKind.mapbox ? 'mapbox' : 'esri');
      await p.setString('map_mapbox_token', mapboxToken.trim());
    } catch (_) {}
  }
}

const _esriBase = 'https://server.arcgisonline.com/ArcGIS/rest/services/World_Imagery/MapServer/tile';
const _ua = {'User-Agent': 'SolarPlannerCalculator/1.0 (+https://github.com/VEERA0007/Solar-Planner-Calculator)'};

/// Web-mercator tile column and row for a point.
({int x, int y}) tileXY(double lat, double lon, int z) {
  final n = math.pow(2, z).toDouble();
  final latRad = lat * math.pi / 180.0;
  final x = ((lon + 180.0) / 360.0 * n).floor();
  final y = ((1.0 - math.log(math.tan(latRad) + 1.0 / math.cos(latRad)) / math.pi) / 2.0 * n).floor();
  return (x: x.clamp(0, n.toInt() - 1), y: y.clamp(0, n.toInt() - 1));
}

/// Esri answers with a grey "Map data not yet available" picture, not an error, where it has no
/// close-up imagery. A tile from the far north at the same zoom is certainly that picture, so a
/// site tile identical to it means the zoom level has no real imagery there.
///
/// Returns the deepest zoom (19 down to 16) with real imagery at the point, or 17 when it can't
/// tell. The map then enlarges that level instead of showing grey tiles.
Future<int> esriBestNativeZoom(double lat, double lon) async {
  Future<Uint8List?> fetch(int z, int x, int y) async {
    try {
      final r = await http.get(Uri.parse('$_esriBase/$z/$y/$x'), headers: _ua).timeout(const Duration(seconds: 8));
      return r.statusCode == 200 ? r.bodyBytes : null;
    } catch (_) {
      return null;
    }
  }

  for (final z in const [19, 18, 17, 16]) {
    final t = tileXY(lat, lon, z);
    final site = await fetch(z, t.x, t.y);
    if (site == null) continue;
    final placeholder = await fetch(z, 0, 0);
    if (placeholder == null) return 17;
    if (!listEquals(site, placeholder)) return z;
  }
  return 17;
}
