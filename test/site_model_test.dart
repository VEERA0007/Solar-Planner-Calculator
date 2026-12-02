import 'package:calculator/core/site_model.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // 200 px reference edge marked as 5 m gives 40 px per metre.
  final scale = PhotoScale(a: const Vec2(0, 0), b: const Vec2(200, 0), lengthM: 5);

  test('scale converts pixels to metres', () {
    expect(scale.pixelsPerMetre, closeTo(40, 1e-9));
    final m = scale.toMetres(const Vec2(400, 800));
    expect(m.x, closeTo(10, 1e-9));
    expect(m.y, closeTo(20, 1e-9));
  });

  test('a square roof of 400 px per side is 10 m by 10 m', () {
    final roof = RoofTrace(
      cornersPx: const [Vec2(0, 0), Vec2(400, 0), Vec2(400, 400), Vec2(0, 400)],
      scale: scale,
    );
    expect(roof.areaM2, closeTo(100, 1e-9));
    expect(roof.perimeterM, closeTo(40, 1e-9));
    expect(roof.isSimple, isTrue);
  });

  test('corners tapped out of order are reported as self-intersecting', () {
    // Bow-tie: the last two corners are swapped, so two edges cross.
    final roof = RoofTrace(
      cornersPx: const [Vec2(0, 0), Vec2(400, 400), Vec2(400, 0), Vec2(0, 400)],
      scale: scale,
    );
    expect(roof.isSimple, isFalse);
  });

  test('roof solid has a top face at the given height and one wall per edge', () {
    final solid = RoofSolid(
      footprint: const [Vec2(0, 0), Vec2(10, 0), Vec2(10, 10), Vec2(0, 10)],
      heightM: 6,
    );
    expect(solid.topFace.every((v) => v.z == 6), isTrue);
    expect(solid.baseFace.every((v) => v.z == 0), isTrue);
    expect(solid.walls.length, 4);
  });

  test('bad scale inputs are rejected', () {
    expect(() => PhotoScale(a: const Vec2(0, 0), b: const Vec2(200, 0), lengthM: 0), throwsArgumentError);
    expect(() => PhotoScale(a: const Vec2(0, 0), b: const Vec2(1, 0), lengthM: 5), throwsArgumentError);
    expect(
      () => RoofTrace(cornersPx: const [Vec2(0, 0), Vec2(1, 1)], scale: scale),
      throwsArgumentError,
    );
  });

  test('triangulation of an L-shaped roof covers its full area', () {
    // L shape, 10 m x 10 m with a 5 m x 5 m notch removed from one corner.
    final l = const [Vec2(0, 0), Vec2(10, 0), Vec2(10, 5), Vec2(5, 5), Vec2(5, 10), Vec2(0, 10)];
    final tris = triangulate(l);
    expect(tris.length, l.length - 2);
    var total = 0.0;
    for (final t in tris) {
      total += polygonArea([l[t[0]], l[t[1]], l[t[2]]]).abs();
    }
    expect(total, closeTo(polygonArea(l).abs(), 1e-9));
    expect(polygonArea(l).abs(), closeTo(75, 1e-9));
  });

  test('triangulation works for clockwise input too', () {
    final cw = const [Vec2(0, 0), Vec2(0, 10), Vec2(10, 10), Vec2(10, 0)];
    final tris = triangulate(cw);
    expect(tris.length, 2);
  });
}
