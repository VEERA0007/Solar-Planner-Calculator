import 'dart:math' as math;

/// A point on the ground plane (metres) or in a photo (pixels).
class Vec2 {
  final double x;
  final double y;
  const Vec2(this.x, this.y);

  Vec2 operator -(Vec2 o) => Vec2(x - o.x, y - o.y);
  double get length => math.sqrt(x * x + y * y);

  @override
  bool operator ==(Object other) => other is Vec2 && other.x == x && other.y == y;
  @override
  int get hashCode => Object.hash(x, y);
  @override
  String toString() => 'Vec2($x, $y)';
}

/// A point in 3D space, metres. z is height above ground.
class Vec3 {
  final double x;
  final double y;
  final double z;
  const Vec3(this.x, this.y, this.z);
}

/// Converts photo pixels to metres from one reference length: the user taps both ends of an
/// edge of known size (for example a wall) and types its length. The photo should be taken
/// straight-on, with the reference edge on the roof plane, so the scale is even across the roof.
class PhotoScale {
  final Vec2 a;
  final Vec2 b;
  final double lengthM;

  PhotoScale({required this.a, required this.b, required this.lengthM}) {
    if (lengthM <= 0) throw ArgumentError.value(lengthM, 'lengthM', 'must be greater than zero');
    if ((b - a).length < 2) throw ArgumentError('The two reference points are too close together');
  }

  double get pixelsPerMetre => (b - a).length / lengthM;

  Vec2 toMetres(Vec2 px) => Vec2(px.x / pixelsPerMetre, px.y / pixelsPerMetre);
}

/// Roof outline traced by tapping its corners on the photo, in order around the roof.
class RoofTrace {
  final List<Vec2> cornersPx;
  final PhotoScale scale;

  RoofTrace({required this.cornersPx, required this.scale}) {
    if (cornersPx.length < 3) throw ArgumentError('A roof needs at least 3 corners');
  }

  /// Corners in metres, origin at the photo's top-left corner.
  List<Vec2> get footprintM => cornersPx.map(scale.toMetres).toList();

  double get areaM2 => polygonArea(footprintM).abs();

  double get perimeterM {
    final p = footprintM;
    var total = 0.0;
    for (var i = 0; i < p.length; i++) {
      total += (p[(i + 1) % p.length] - p[i]).length;
    }
    return total;
  }

  /// False when two edges cross each other, which means the corners were tapped out of order.
  bool get isSimple => !polygonSelfIntersects(footprintM);
}

/// The roof as a solid: its footprint lifted to a flat top at [heightM].
class RoofSolid {
  final List<Vec2> footprint;
  final double heightM;

  const RoofSolid({required this.footprint, required this.heightM});

  List<Vec3> get topFace => footprint.map((v) => Vec3(v.x, v.y, heightM)).toList();
  List<Vec3> get baseFace => footprint.map((v) => Vec3(v.x, v.y, 0)).toList();

  /// Walls are the quads between base and top, one per edge.
  List<List<Vec3>> get walls {
    final out = <List<Vec3>>[];
    for (var i = 0; i < footprint.length; i++) {
      final a = footprint[i];
      final b = footprint[(i + 1) % footprint.length];
      out.add([Vec3(a.x, a.y, 0), Vec3(b.x, b.y, 0), Vec3(b.x, b.y, heightM), Vec3(a.x, a.y, heightM)]);
    }
    return out;
  }
}

/// Shoelace formula. Positive when the corners run counter-clockwise.
double polygonArea(List<Vec2> p) {
  var s = 0.0;
  for (var i = 0; i < p.length; i++) {
    final a = p[i];
    final b = p[(i + 1) % p.length];
    s += a.x * b.y - b.x * a.y;
  }
  return s / 2;
}

double _cross(Vec2 o, Vec2 a, Vec2 b) => (a.x - o.x) * (b.y - o.y) - (a.y - o.y) * (b.x - o.x);

bool _segmentsCross(Vec2 p1, Vec2 p2, Vec2 q1, Vec2 q2) {
  final d1 = _cross(q1, q2, p1);
  final d2 = _cross(q1, q2, p2);
  final d3 = _cross(p1, p2, q1);
  final d4 = _cross(p1, p2, q2);
  return ((d1 > 0 && d2 < 0) || (d1 < 0 && d2 > 0)) && ((d3 > 0 && d4 < 0) || (d3 < 0 && d4 > 0));
}

/// True when any two non-adjacent edges of the polygon cross.
bool polygonSelfIntersects(List<Vec2> p) {
  final n = p.length;
  for (var i = 0; i < n; i++) {
    for (var j = i + 2; j < n; j++) {
      if (i == 0 && j == n - 1) continue; // these two edges share a corner
      if (_segmentsCross(p[i], p[(i + 1) % n], p[j], p[(j + 1) % n])) return true;
    }
  }
  return false;
}

bool _pointInTriangle(Vec2 p, Vec2 a, Vec2 b, Vec2 c) {
  final d1 = _cross(a, b, p);
  final d2 = _cross(b, c, p);
  final d3 = _cross(c, a, p);
  final hasNeg = d1 < 0 || d2 < 0 || d3 < 0;
  final hasPos = d1 > 0 || d2 > 0 || d3 > 0;
  return !(hasNeg && hasPos);
}

/// Splits a simple polygon (any shape, convex or not) into triangles by ear clipping.
/// Returns index triples into [poly]. Empty when the polygon has fewer than 3 corners.
List<List<int>> triangulate(List<Vec2> poly) {
  final n = poly.length;
  if (n < 3) return [];
  // Ear clipping works on counter-clockwise order; the indices still point at the original corners.
  final idx = List<int>.generate(n, (i) => polygonArea(poly) > 0 ? i : n - 1 - i);
  final tris = <List<int>>[];
  var guard = 0;
  while (idx.length > 3 && guard++ < n * n) {
    var clipped = false;
    for (var i = 0; i < idx.length; i++) {
      final ia = idx[(i - 1 + idx.length) % idx.length];
      final ib = idx[i];
      final ic = idx[(i + 1) % idx.length];
      final a = poly[ia];
      final b = poly[ib];
      final c = poly[ic];
      if (_cross(a, b, c) <= 0) continue; // reflex corner: not an ear
      var blocked = false;
      for (final j in idx) {
        if (j == ia || j == ib || j == ic) continue;
        if (_pointInTriangle(poly[j], a, b, c)) {
          blocked = true;
          break;
        }
      }
      if (blocked) continue;
      tris.add([ia, ib, ic]);
      idx.removeAt(i);
      clipped = true;
      break;
    }
    if (!clipped) break; // self-intersecting input: stop rather than loop
  }
  if (idx.length == 3) tris.add([idx[0], idx[1], idx[2]]);
  return tris;
}
