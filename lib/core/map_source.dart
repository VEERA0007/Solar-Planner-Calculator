import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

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

/// True when the tile is Esri's grey "Map data not yet available" picture: nearly every pixel is a
/// flat light grey or white, which real imagery of buildings, roads or fields never is.
Future<bool> isPlaceholderTile(Uint8List bytes) async {
  try {
    const side = 64;
    final codec = await ui.instantiateImageCodec(bytes, targetWidth: side, targetHeight: side);
    final frame = await codec.getNextFrame();
    final data = await frame.image.toByteData(format: ui.ImageByteFormat.rawRgba);
    frame.image.dispose();
    if (data == null) return false;
    var neutral = 0;
    for (var i = 0; i < side * side; i++) {
      final r = data.getUint8(i * 4);
      final g = data.getUint8(i * 4 + 1);
      final b = data.getUint8(i * 4 + 2);
      final hi = math.max(r, math.max(g, b));
      final lo = math.min(r, math.min(g, b));
      if (hi - lo <= 8 && lo >= 170) neutral++;
    }
    return neutral / (side * side) > 0.9;
  } catch (_) {
    return false;
  }
}

/// Esri answers with a grey placeholder picture, not an error, where it has no close-up imagery.
/// This fetches the tile at the point for each zoom from 20 down to 13 and returns the deepest
/// zoom whose tile is a real picture, so the map enlarges that level instead of showing grey tiles.
/// Returns 14 when no level can be checked.
Future<int> bestNativeZoom(MapSourceKind kind, double lat, double lon) async {
  final base = _tileBase[kind == MapSourceKind.auto ? MapSourceKind.esri : kind]!;
  const levels = [20, 19, 18, 17, 16, 15, 14, 13];

  Future<bool> hasRealImagery(int z) async {
    final t = tileXY(lat, lon, z);
    try {
      final r = await http.get(Uri.parse('$base/$z/${t.y}/${t.x}'), headers: _ua).timeout(const Duration(seconds: 8));
      if (r.statusCode != 200 || r.bodyBytes.isEmpty) return false;
      return !await isPlaceholderTile(r.bodyBytes);
    } catch (_) {
      return false;
    }
  }

  final real = await Future.wait(levels.map(hasRealImagery));
  for (var i = 0; i < levels.length; i++) {
    if (real[i]) return levels[i];
  }
  return 14;
}
