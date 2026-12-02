import 'site_model.dart';
import 'structure_layout.dart';

/// Writes an ASCII DXF (AutoCAD R12 layout) with 3D faces and lines on named layers.
/// Units are metres. AutoCAD, and most CAD tools, open this format directly.
class DxfWriter {
  final StringBuffer _entities = StringBuffer();
  final Set<String> _layers = {'0'};

  String _n(double v) => v.toStringAsFixed(4); // always a dot as decimal separator

  void _layer(String name) => _layers.add(name);

  /// A 3D line segment.
  void line(Vec3 a, Vec3 b, {String layer = '0'}) {
    _layer(layer);
    _entities
      ..write('0\nLINE\n8\n$layer\n')
      ..write('10\n${_n(a.x)}\n20\n${_n(a.y)}\n30\n${_n(a.z)}\n')
      ..write('11\n${_n(b.x)}\n21\n${_n(b.y)}\n31\n${_n(b.z)}\n');
  }

  /// A planar face of 3 or 4 corners, e.g. a roof plane or a wall.
  void face(List<Vec3> corners, {String layer = '0'}) {
    assert(corners.length == 3 || corners.length == 4, 'a 3DFACE has 3 or 4 corners');
    _layer(layer);
    final c = corners.length == 3 ? [...corners, corners.last] : corners;
    _entities.write('0\n3DFACE\n8\n$layer\n');
    for (var i = 0; i < 4; i++) {
      final code = i; // corner codes: 10-13 for x, 20-23 for y, 30-33 for z
      _entities
        ..write('${10 + code}\n${_n(c[i].x)}\n')
        ..write('${20 + code}\n${_n(c[i].y)}\n')
        ..write('${30 + code}\n${_n(c[i].z)}\n');
    }
  }

  /// A closed flat outline at height [z], for plans and drawing sheets.
  void outline(List<Vec2> points, {double z = 0, String layer = '0'}) {
    for (var i = 0; i < points.length; i++) {
      final a = points[i];
      final b = points[(i + 1) % points.length];
      line(Vec3(a.x, a.y, z), Vec3(b.x, b.y, z), layer: layer);
    }
  }

  /// The complete DXF file as text.
  String build() {
    final out = StringBuffer()
      ..write('0\nSECTION\n2\nHEADER\n')
      ..write('9\n\$ACADVER\n1\nAC1009\n')
      ..write('9\n\$INSUNITS\n70\n6\n') // 6 = metres
      ..write('0\nENDSEC\n')
      ..write('0\nSECTION\n2\nTABLES\n')
      ..write('0\nTABLE\n2\nLAYER\n70\n${_layers.length}\n');
    for (final name in _layers) {
      out.write('0\nLAYER\n2\n$name\n70\n0\n62\n7\n6\nCONTINUOUS\n');
    }
    out
      ..write('0\nENDTAB\n0\nENDSEC\n')
      ..write('0\nSECTION\n2\nENTITIES\n')
      ..write(_entities.toString())
      ..write('0\nENDSEC\n0\nEOF\n');
    return out.toString();
  }
}

/// The roof solid as a DXF: roof top on layer ROOF_TOP, walls on ROOF_WALL, base outline on SITE.
String roofToDxf(RoofSolid roof) {
  final w = DxfWriter();
  final top = roof.topFace;
  for (final t in triangulate(roof.footprint)) {
    w.face([top[t[0]], top[t[1]], top[t[2]]], layer: 'ROOF_TOP');
  }
  for (final wall in roof.walls) {
    w.face(wall, layer: 'ROOF_WALL');
  }
  w.outline(roof.footprint, z: 0, layer: 'SITE');
  return w.build();
}

/// Roof, panels and rails as one DXF. Panels are flat rectangles on layer PANELS, lifted
/// [panelZ] metres above the roof top; each row's rail line is on layer RAILS.
String layoutToDxf(RoofSolid roof, List<PanelSlot> panelsByRow, List<StructureRow> rows, {double panelZ = 0.3}) {
  final w = DxfWriter();
  final top = roof.topFace;
  for (final t in triangulate(roof.footprint)) {
    w.face([top[t[0]], top[t[1]], top[t[2]]], layer: 'ROOF_TOP');
  }
  for (final wall in roof.walls) {
    w.face(wall, layer: 'ROOF_WALL');
  }
  w.outline(roof.footprint, z: 0, layer: 'SITE');
  final z = roof.heightM + panelZ;
  for (final p in panelsByRow) {
    final hl = p.lengthM / 2;
    final hw = p.widthM / 2;
    w.face([
      Vec3(p.cx - hl, p.cy - hw, z),
      Vec3(p.cx + hl, p.cy - hw, z),
      Vec3(p.cx + hl, p.cy + hw, z),
      Vec3(p.cx - hl, p.cy + hw, z),
    ], layer: 'PANELS');
  }
  for (final row in rows) {
    if (row.panels.isEmpty) continue;
    final first = row.panels.first;
    final last = row.panels.last;
    w.line(
      Vec3(first.cx - first.lengthM / 2, row.cy, z - panelZ / 2),
      Vec3(last.cx + last.lengthM / 2, row.cy, z - panelZ / 2),
      layer: 'RAILS',
    );
  }
  return w.build();
}
