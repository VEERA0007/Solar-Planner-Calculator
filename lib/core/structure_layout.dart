import 'dart:math' as math;

import '../ui/solar_analysis_engine.dart';
import 'site_model.dart';

/// One panel position on the roof, centre and size in metres.
class PanelSlot {
  final double cx;
  final double cy;
  final double widthM; // across the row (collector width)
  final double lengthM; // along the row
  const PanelSlot({required this.cx, required this.cy, required this.widthM, required this.lengthM});
}

/// A mounting-structure row: one line of panels sharing a rail set.
class StructureRow {
  final double cy;
  final List<PanelSlot> panels;
  const StructureRow({required this.cy, required this.panels});
}

/// The full layout: rows, their pitch and the panel count.
class StructureLayout {
  final List<StructureRow> rows;
  final double pitchM;
  const StructureLayout({required this.rows, required this.pitchM});

  int get panelCount => rows.fold(0, (sum, r) => sum + r.panels.length);

  double kWp(double wattPerPanel) => panelCount * wattPerPanel / 1000.0;
}

/// Ray-casting point-in-polygon test.
bool pointInPolygon(Vec2 p, List<Vec2> poly) {
  var inside = false;
  for (var i = 0, j = poly.length - 1; i < poly.length; j = i++) {
    final a = poly[i];
    final b = poly[j];
    final crosses = (a.y > p.y) != (b.y > p.y);
    if (crosses && p.x < (b.x - a.x) * (p.y - a.y) / (b.y - a.y) + a.x) inside = !inside;
  }
  return inside;
}

/// Shortest distance from [p] to any edge of the polygon.
double distanceToBoundary(Vec2 p, List<Vec2> poly) {
  var best = double.infinity;
  for (var i = 0; i < poly.length; i++) {
    final a = poly[i];
    final b = poly[(i + 1) % poly.length];
    final ab = b - a;
    final ap = p - a;
    final len2 = ab.x * ab.x + ab.y * ab.y;
    var t = len2 == 0 ? 0.0 : (ap.x * ab.x + ap.y * ab.y) / len2;
    t = t.clamp(0.0, 1.0).toDouble();
    final closest = Vec2(a.x + ab.x * t, a.y + ab.y * t);
    final d = (p - closest).length;
    if (d < best) best = d;
  }
  return best;
}

/// Lays panels out in rows on a roof.
///
/// [roofM] are the roof corners in metres, with x east and y north, centred on (0,0) (the same
/// frame the shading engine uses). [obstacles] use that same frame. A panel is kept only when
/// its corners are inside the roof, clear of the edge by [setbackM], and unshaded at every
/// design sun position (winter morning, noon and afternoon).
StructureLayout layoutStructure({
  required List<Vec2> roofM,
  required double lat,
  required double tiltDeg,
  required double setbackM,
  required double mmsClearanceM,
  required List<RoofObstacle> obstacles,
  double panelWidthM = 1.13,
  double panelLengthM = 2.28,
}) {
  final pitch = SolarAnalysisEngine.recommendedRowPitchM(lat: lat, tiltDeg: tiltDeg, collectorWidthM: panelWidthM);

  // Design sun: winter-solstice altitude at about 09:30 / 14:30, sampled at three azimuths.
  final winterNoonAlt = (90.0 - (lat.abs() + 23.44)).clamp(12.0, 80.0).toDouble();
  final designAlt = (winterNoonAlt * 0.72).clamp(10.0, 65.0).toDouble();
  const designAz = [120.0, 180.0, 240.0];

  bool slotOk(double cx, double cy) {
    final hw = panelWidthM / 2;
    final hl = panelLengthM / 2;
    final corners = [
      Vec2(cx - hl, cy - hw),
      Vec2(cx + hl, cy - hw),
      Vec2(cx + hl, cy + hw),
      Vec2(cx - hl, cy + hw),
    ];
    for (final c in corners) {
      if (!pointInPolygon(c, roofM)) return false;
      if (distanceToBoundary(c, roofM) < setbackM) return false;
    }
    for (final az in designAz) {
      if (SolarAnalysisEngine.isPointShaded(
        px: cx,
        py: cy,
        sunAlt: designAlt,
        sunAz: az,
        mmsClearanceM: mmsClearanceM,
        obstacles: obstacles,
      )) {
        return false;
      }
    }
    return true;
  }

  var minX = double.infinity, maxX = -double.infinity, minY = double.infinity, maxY = -double.infinity;
  for (final v in roofM) {
    minX = math.min(minX, v.x);
    maxX = math.max(maxX, v.x);
    minY = math.min(minY, v.y);
    maxY = math.max(maxY, v.y);
  }

  final rows = <StructureRow>[];
  for (var cy = minY + pitch / 2; cy <= maxY - pitch / 2 + 1e-9; cy += pitch) {
    final panels = <PanelSlot>[];
    for (var x = minX + panelLengthM / 2; x <= maxX - panelLengthM / 2 + 1e-9; x += panelLengthM) {
      if (slotOk(x, cy)) {
        panels.add(PanelSlot(cx: x, cy: cy, widthM: panelWidthM, lengthM: panelLengthM));
      }
    }
    if (panels.isNotEmpty) rows.add(StructureRow(cy: cy, panels: panels));
  }
  return StructureLayout(rows: rows, pitchM: pitch);
}
