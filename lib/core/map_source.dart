import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

/// Free satellite imagery for the roof map. No account or key is needed for any of them.
///  - esri:    Esri World Imagery
///  - clarity: Esri World Imagery (Clarity), newer and sharper in many areas
///  - auto:    checks both at the site and uses whichever has real imagery at the deeper zoom
enum MapSourceKind { auto, esri, clarity }

const _tileBase = {
  MapSourceKind.esri: 'https://server.arcgisonline.com/ArcGIS/rest/services/World_Imagery/MapServer/tile',
  MapSourceKind.clarity: 'https://clarity.maptiles.arcgis.com/arcgis/rest/services/World_Imagery/MapServer/tile',
};

/// Tile URL template for flutter_map. [MapSourceKind.auto] must be resolved to a real source first.
String imageryUrlTemplate(MapSourceKind kind) => '${_tileBase[kind == MapSourceKind.auto ? MapSourceKind.esri : kind]}/{z}/{y}/{x}';

/// Place names and boundaries, drawn on top of the imagery when the user switches labels on.
const labelsUrlTemplate = 'https://server.arcgisonline.com/ArcGIS/rest/services/Reference/World_Boundaries_and_Places/MapServer/tile/{z}/{y}/{x}';

/// The user's map choices, saved on the phone.
class MapSourceConfig {
  final MapSourceKind kind;
  final bool labels;
  const MapSourceConfig({this.kind = MapSourceKind.auto, this.labels = false});

  static Future<MapSourceConfig> load() async {
    try {
      final p = await SharedPreferences.getInstance();
      final saved = p.getString('map_source');
      final kind = switch (saved) {
        'esri' => MapSourceKind.esri,
        'clarity' => MapSourceKind.clarity,
        _ => MapSourceKind.auto, // includes the old 'mapbox' setting
      };
      return MapSourceConfig(kind: kind, labels: p.getBool('map_labels') ?? false);
    } catch (_) {
      return const MapSourceConfig();
    }
  }

  Future<void> save() async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.setString('map_source', kind.name);
      await p.setBool('map_labels', labels);
    } catch (_) {}
  }
}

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
/// Returns the deepest zoom (20 down to 16) with real imagery at the point, or 17 when it can't
/// tell. The map then enlarges that level instead of showing grey tiles.
Future<int> bestNativeZoom(MapSourceKind kind, double lat, double lon) async {
  final base = _tileBase[kind == MapSourceKind.auto ? MapSourceKind.esri : kind]!;

  Future<Uint8List?> fetch(int z, int x, int y) async {
    try {
      final r = await http.get(Uri.parse('$base/$z/$y/$x'), headers: _ua).timeout(const Duration(seconds: 6));
      return r.statusCode == 200 ? r.bodyBytes : null;
    } catch (_) {
      return null;
    }
  }

  for (final z in const [20, 19, 18, 17, 16]) {
    final t = tileXY(lat, lon, z);
    final site = await fetch(z, t.x, t.y);
    if (site == null) continue;
    final placeholder = await fetch(z, 0, 0);
    if (placeholder == null) return 17;
    if (!listEquals(site, placeholder)) return z;
  }
  return 17;
}
