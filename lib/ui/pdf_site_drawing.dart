import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../core/site_model.dart';
import '../core/structure_layout.dart';

/// A4 landscape drawing sheet: roof plan, panel rows and a title block.
Future<Uint8List> buildSiteDrawingPdf({
  required List<Vec2> roofCentred,
  required StructureLayout layout,
  required double areaM2,
  required double kWp,
  required double tiltDeg,
  required double roofHeightM,
}) async {
  final doc = pw.Document();
  final grey = PdfColor.fromInt(0xFF6B7280);
  final dark = PdfColor.fromInt(0xFF111827);

  doc.addPage(pw.Page(
    pageFormat: PdfPageFormat.a4.landscape,
    margin: const pw.EdgeInsets.all(28),
    build: (ctx) => pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
      pw.Text('Roof layout - plan view', style: pw.TextStyle(fontSize: 18, fontWeight: pw.FontWeight.bold, color: dark)),
      pw.SizedBox(height: 4),
      pw.Text(
        'Roof area ${areaM2.toStringAsFixed(1)} m2   |   Panels ${layout.panelCount}   |   '
        'System ${kWp.toStringAsFixed(2)} kWp   |   Tilt ${tiltDeg.toStringAsFixed(0)} deg   |   '
        'Row pitch ${layout.pitchM.toStringAsFixed(2)} m   |   Roof height ${roofHeightM.toStringAsFixed(1)} m',
        style: pw.TextStyle(fontSize: 10, color: grey),
      ),
      pw.SizedBox(height: 12),
      pw.SizedBox(
        width: 780,
        height: 380,
        child: pw.CustomPaint(
          painter: (canvas, size) => _paintPlan(canvas, size, roofCentred, layout),
        ),
      ),
      pw.SizedBox(height: 8),
      pw.Text(
        'Dimensions in metres, north up. The scale comes from one measured length on the site photo; '
        'verify the roof dimensions on site before ordering.',
        style: pw.TextStyle(fontSize: 8, color: grey),
      ),
    ]),
  ));
  return doc.save();
}

void _paintPlan(PdfGraphics canvas, PdfPoint size, List<Vec2> roof, StructureLayout layout) {
  if (roof.isEmpty) return;
  var minX = double.infinity, maxX = -double.infinity, minY = double.infinity, maxY = -double.infinity;
  for (final v in roof) {
    if (v.x < minX) minX = v.x;
    if (v.x > maxX) maxX = v.x;
    if (v.y < minY) minY = v.y;
    if (v.y > maxY) maxY = v.y;
  }
  final spanX = (maxX - minX) == 0 ? 1.0 : maxX - minX;
  final spanY = (maxY - minY) == 0 ? 1.0 : maxY - minY;
  const pad = 12.0;
  final scale = [
    (size.x - 2 * pad) / spanX,
    (size.y - 2 * pad) / spanY,
  ].reduce((a, b) => a < b ? a : b);
  final offX = (size.x - spanX * scale) / 2;
  final offY = (size.y - spanY * scale) / 2;
  PdfPoint map(double x, double y) => PdfPoint(offX + (x - minX) * scale, offY + (y - minY) * scale);

  // Roof outline
  canvas.setFillColor(PdfColor.fromInt(0x330A84FF));
  canvas.setStrokeColor(PdfColor.fromInt(0xFF0A84FF));
  canvas.setLineWidth(1.5);
  final first = map(roof.first.x, roof.first.y);
  canvas.moveTo(first.x, first.y);
  for (final v in roof.skip(1)) {
    final p = map(v.x, v.y);
    canvas.lineTo(p.x, p.y);
  }
  canvas.closePath();
  canvas.fillAndStrokePath();

  // Panels
  canvas.setFillColor(PdfColor.fromInt(0xFF22C55E));
  canvas.setStrokeColor(PdfColor.fromInt(0xFF15803D));
  canvas.setLineWidth(0.4);
  for (final row in layout.rows) {
    for (final p in row.panels) {
      final a = map(p.cx - p.lengthM / 2, p.cy - p.widthM / 2);
      final b = map(p.cx + p.lengthM / 2, p.cy + p.widthM / 2);
      canvas.drawRect(a.x, a.y, b.x - a.x, b.y - a.y);
    }
    canvas.fillAndStrokePath();
  }
}
