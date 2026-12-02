import 'package:calculator/core/dxf_writer.dart';
import 'package:calculator/core/site_model.dart';
import 'package:calculator/core/structure_layout.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('DXF file has the sections AutoCAD needs and ends with EOF', () {
    final text = roofToDxf(const RoofSolid(
      footprint: [Vec2(0, 0), Vec2(10, 0), Vec2(10, 10), Vec2(0, 10)],
      heightM: 6,
    ));
    expect(text, contains('SECTION\n2\nHEADER'));
    expect(text, contains('SECTION\n2\nTABLES'));
    expect(text, contains('SECTION\n2\nENTITIES'));
    expect(text.trimRight().endsWith('EOF'), isTrue);
    expect(text, contains('ROOF_TOP'));
    expect(text, contains('ROOF_WALL'));
  });

  test('coordinates use a dot decimal separator and fixed precision', () {
    final w = DxfWriter()..line(const Vec3(1.5, 2, 3.25), const Vec3(0, 0, 0), layer: 'TEST');
    final text = w.build();
    expect(text, contains('10\n1.5000\n20\n2.0000\n30\n3.2500'));
    expect(text, contains('11\n0.0000\n21\n0.0000\n31\n0.0000'));
  });

  test('a triangle face repeats its last corner as the fourth', () {
    final w = DxfWriter()
      ..face(const [Vec3(0, 0, 0), Vec3(1, 0, 0), Vec3(0, 1, 0)], layer: 'F');
    final text = w.build();
    expect(text, contains('13\n0.0000\n23\n1.0000\n33\n0.0000'));
  });

  test('an L-shaped roof writes one top face per triangle', () {
    final text = roofToDxf(const RoofSolid(
      footprint: [Vec2(0, 0), Vec2(10, 0), Vec2(10, 5), Vec2(5, 5), Vec2(5, 10), Vec2(0, 10)],
      heightM: 4,
    ));
    final top = RegExp(r'3DFACE\n8\nROOF_TOP').allMatches(text).length;
    expect(top, 4);
  });

  test('layout DXF writes one panel face per panel and one rail per row', () {
    final roof = const RoofSolid(
      footprint: [Vec2(-10, -10), Vec2(10, -10), Vec2(10, 10), Vec2(-10, 10)],
      heightM: 6,
    );
    const panels = [
      PanelSlot(cx: 0, cy: 0, widthM: 1.1, lengthM: 2.3),
      PanelSlot(cx: 2.3, cy: 0, widthM: 1.1, lengthM: 2.3),
      PanelSlot(cx: 0, cy: 3, widthM: 1.1, lengthM: 2.3),
    ];
    final rows = [
      const StructureRow(cy: 0, panels: [panels[0], panels[1]]),
      const StructureRow(cy: 3, panels: [panels[2]]),
    ];
    final text = layoutToDxf(roof, panels, rows);
    expect(RegExp(r'3DFACE\n8\nPANELS').allMatches(text).length, 3);
    expect(RegExp(r'LINE\n8\nRAILS').allMatches(text).length, 2);
  });
}
