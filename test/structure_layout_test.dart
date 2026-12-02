import 'package:calculator/core/site_model.dart';
import 'package:calculator/core/structure_layout.dart';
import 'package:calculator/ui/solar_analysis_engine.dart';
import 'package:flutter_test/flutter_test.dart';

List<Vec2> square(double side) {
  final h = side / 2;
  return [Vec2(-h, -h), Vec2(h, -h), Vec2(h, h), Vec2(-h, h)];
}

void main() {
  test('point-in-polygon and boundary distance on a square', () {
    final sq = square(10);
    expect(pointInPolygon(const Vec2(0, 0), sq), isTrue);
    expect(pointInPolygon(const Vec2(6, 0), sq), isFalse);
    expect(distanceToBoundary(const Vec2(0, 0), sq), closeTo(5, 1e-9));
    expect(distanceToBoundary(const Vec2(4.5, 0), sq), closeTo(0.5, 1e-9));
  });

  test('open roof gets panels in several rows, all inside the roof', () {
    final roof = square(20);
    final layout = layoutStructure(
      roofM: roof,
      lat: 17.4,
      tiltDeg: 10,
      setbackM: 0.5,
      mmsClearanceM: 0.3,
      obstacles: const [],
    );
    expect(layout.rows.length, greaterThan(1));
    expect(layout.panelCount, greaterThan(0));
    for (final row in layout.rows) {
      for (final p in row.panels) {
        expect(distanceToBoundary(Vec2(p.cx, p.cy), roof), greaterThanOrEqualTo(0.5 - 1e-9));
      }
    }
    expect(layout.kWp(580), closeTo(layout.panelCount * 0.58, 1e-9));
  });

  test('a tall obstacle on the south side removes panels in its shadow', () {
    final roof = square(20);
    final open = layoutStructure(
      roofM: roof,
      lat: 17.4,
      tiltDeg: 10,
      setbackM: 0.5,
      mmsClearanceM: 0.3,
      obstacles: const [],
    );
    final shaded = layoutStructure(
      roofM: roof,
      lat: 17.4,
      tiltDeg: 10,
      setbackM: 0.5,
      mmsClearanceM: 0.3,
      obstacles: const [
        RoofObstacle(
          id: 't1',
          name: 'Water tank',
          type: 'tank',
          heightM: 6,
          widthM: 3,
          depthM: 3,
          distM: 6,
          bearingDeg: 180,
          fromOsm: false,
        ),
      ],
    );
    expect(shaded.panelCount, lessThan(open.panelCount));
  });
}
