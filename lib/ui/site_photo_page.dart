import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:printing/printing.dart';
import 'package:share_plus/share_plus.dart';

import '../core/dxf_writer.dart';
import '../core/site_model.dart';
import '../core/structure_layout.dart';
import 'pdf_site_drawing.dart';
import 'solar_analysis_engine.dart';
import 'theme.dart';

/// Returned to the Solar Analysis tab when the user accepts the photo roof.
class PhotoRoofResult {
  final double areaM2;
  final double lengthM; // east-west extent
  final double widthM; // north-south extent
  final List<Vec2> footprintCentred;
  const PhotoRoofResult({
    required this.areaM2,
    required this.lengthM,
    required this.widthM,
    required this.footprintCentred,
  });
}

/// Site photo to roof model: pick a photo, mark one known length, tap the roof corners,
/// then lay out panels on a structure and export the drawing for AutoCAD.
class SitePhotoPage extends StatefulWidget {
  final double lat;
  final List<RoofObstacle> obstacles;
  const SitePhotoPage({super.key, required this.lat, required this.obstacles});

  @override
  State<SitePhotoPage> createState() => _SitePhotoPageState();
}

enum _Step { photo, reference, corners, result }

class _SitePhotoPageState extends State<SitePhotoPage> {
  Uint8List? _bytes;
  ui.Image? _image;
  _Step _step = _Step.photo;

  // Taps are stored as fractions of the photo (0..1), so they don't depend on screen size.
  final List<Vec2> _refTaps = [];
  double? _refLengthM;
  final List<Vec2> _cornerTaps = [];

  double _tiltDeg = 10;
  double _setbackM = 0.5;
  double _mmsM = 0.3;
  double _roofHeightM = 6;
  static const double _panelW = 1.13;
  static const double _panelL = 2.28;
  static const double _wattPerPanel = 580;

  RoofTrace? _roof;
  List<Vec2> _roofCentred = const [];
  StructureLayout? _layout;

  Future<void> _pickPhoto(ImageSource source) async {
    final file = await ImagePicker().pickImage(source: source, imageQuality: 90, maxWidth: 2400);
    if (file == null) return;
    final bytes = await file.readAsBytes();
    final codec = await ui.instantiateImageCodec(bytes);
    final frame = await codec.getNextFrame();
    if (!mounted) return;
    setState(() {
      _bytes = bytes;
      _image = frame.image;
      _refTaps.clear();
      _cornerTaps.clear();
      _refLengthM = null;
      _roof = null;
      _layout = null;
      _step = _Step.reference;
    });
  }

  void _onTapPhoto(Vec2 frac) {
    switch (_step) {
      case _Step.reference:
        if (_refTaps.length >= 2) return;
        setState(() => _refTaps.add(frac));
        if (_refTaps.length == 2) _askReferenceLength();
      case _Step.corners:
        setState(() => _cornerTaps.add(frac));
      case _Step.photo:
      case _Step.result:
        break;
    }
  }

  Future<void> _askReferenceLength() async {
    final controller = TextEditingController(text: '5');
    final value = await showDialog<double>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Known length'),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Enter the real length of the line you just marked (for example a wall or a parapet), in metres.'),
          const SizedBox(height: 12),
          TextField(
            controller: controller,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(labelText: 'Length (m)', border: OutlineInputBorder()),
          ),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, double.tryParse(controller.text.trim())),
            child: const Text('Set scale'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (!mounted) return;
    if (value == null || value <= 0) {
      setState(() => _refTaps.clear());
      return;
    }
    setState(() {
      _refLengthM = value;
      _step = _Step.corners;
    });
  }

  void _finishRoof() {
    final img = _image;
    final length = _refLengthM;
    if (img == null || length == null || _refTaps.length < 2 || _cornerTaps.length < 3) return;
    try {
      Vec2 px(Vec2 f) => Vec2(f.x * img.width, f.y * img.height);
      final scale = PhotoScale(a: px(_refTaps[0]), b: px(_refTaps[1]), lengthM: length);
      final roof = RoofTrace(cornersPx: _cornerTaps.map(px).toList(), scale: scale);
      if (!roof.isSimple) {
        _snack('The corners cross each other. Undo the last corner and tap the roof edge in order.');
        return;
      }
      final metres = roof.footprintM;
      final cx = (metres.map((v) => v.x).reduce((a, b) => a < b ? a : b) + metres.map((v) => v.x).reduce((a, b) => a > b ? a : b)) / 2;
      final cy = (metres.map((v) => v.y).reduce((a, b) => a < b ? a : b) + metres.map((v) => v.y).reduce((a, b) => a > b ? a : b)) / 2;
      final centred = metres.map((v) => Vec2(v.x - cx, v.y - cy)).toList();
      final layout = _buildLayout(centred);
      setState(() {
        _roof = roof;
        _roofCentred = centred;
        _layout = layout;
        _step = _Step.result;
      });
    } on ArgumentError catch (e) {
      _snack(e.message?.toString() ?? 'Check the scale points and the length.');
    }
  }

  StructureLayout _buildLayout(List<Vec2> centred) => layoutStructure(
        roofM: centred,
        lat: widget.lat,
        tiltDeg: _tiltDeg,
        setbackM: _setbackM,
        mmsClearanceM: _mmsM,
        obstacles: widget.obstacles,
        panelWidthM: _panelW,
        panelLengthM: _panelL,
      );

  void _rerunLayout() {
    if (_roofCentred.isEmpty) return;
    setState(() => _layout = _buildLayout(_roofCentred));
  }

  void _useRoof() {
    final roof = _roof;
    if (roof == null || _roofCentred.isEmpty) return;
    var minX = double.infinity, maxX = -double.infinity, minY = double.infinity, maxY = -double.infinity;
    for (final v in _roofCentred) {
      if (v.x < minX) minX = v.x;
      if (v.x > maxX) maxX = v.x;
      if (v.y < minY) minY = v.y;
      if (v.y > maxY) maxY = v.y;
    }
    Navigator.of(context).pop(PhotoRoofResult(
      areaM2: roof.areaM2,
      lengthM: maxX - minX,
      widthM: maxY - minY,
      footprintCentred: _roofCentred,
    ));
  }

  Future<void> _exportDxf() async {
    final layout = _layout;
    if (layout == null) return;
    final roof = RoofSolid(footprint: _roofCentred, heightM: _roofHeightM);
    final panels = [for (final r in layout.rows) ...r.panels];
    final dxf = layoutToDxf(roof, panels, layout.rows);
    await Share.shareXFiles(
      [XFile.fromData(utf8.encode(dxf), mimeType: 'application/dxf', name: 'site_layout.dxf')],
      fileNameOverrides: ['site_layout.dxf'],
    );
  }

  Future<void> _exportPdf() async {
    final layout = _layout;
    final roof = _roof;
    if (layout == null || roof == null) return;
    final bytes = await buildSiteDrawingPdf(
      roofCentred: _roofCentred,
      layout: layout,
      areaM2: roof.areaM2,
      kWp: layout.kWp(_wattPerPanel),
      tiltDeg: _tiltDeg,
      roofHeightM: _roofHeightM,
    );
    await Printing.sharePdf(bytes: bytes, filename: 'site_layout.pdf');
  }

  void _snack(String text) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  void _undo() {
    setState(() {
      if (_step == _Step.corners && _cornerTaps.isNotEmpty) {
        _cornerTaps.removeLast();
      } else if (_step == _Step.reference && _refTaps.isNotEmpty) {
        _refTaps.removeLast();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Site photo & structure')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            _stepHeader(),
            const SizedBox(height: 12),
            if (_step == _Step.photo) _photoPicker(),
            if (_step == _Step.reference || _step == _Step.corners) _photoCanvas(),
            if (_step == _Step.result) _resultView(),
          ],
        ),
      ),
    );
  }

  Widget _stepHeader() {
    final text = switch (_step) {
      _Step.photo => 'Take or choose a straight-on photo of the roof.',
      _Step.reference => 'Tap both ends of a known length on the photo (for example a wall). Then enter its length.',
      _Step.corners => 'Tap the roof corners in order, going around the roof. Tap "Finish roof" when done.',
      _Step.result => 'Roof area, panel layout and drawing export.',
    };
    return Text(text, style: TextStyle(color: C.mute, fontSize: 14, height: 1.35));
  }

  Widget _photoPicker() => Column(children: [
        FilledButton.icon(
          onPressed: () => _pickPhoto(ImageSource.camera),
          icon: const Icon(Icons.photo_camera_outlined),
          label: const Text('Take photo'),
        ),
        const SizedBox(height: 10),
        OutlinedButton.icon(
          onPressed: () => _pickPhoto(ImageSource.gallery),
          icon: const Icon(Icons.photo_library_outlined),
          label: const Text('Choose from gallery'),
        ),
      ]);

  Widget _photoCanvas() {
    final img = _image!;
    final ratio = img.height / img.width;
    final isCorners = _step == _Step.corners;
    return Column(children: [
      LayoutBuilder(builder: (context, c) {
        final w = c.maxWidth;
        final h = w * ratio;
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapUp: (d) => _onTapPhoto(Vec2(d.localPosition.dx / w, d.localPosition.dy / h)),
          child: Stack(children: [
            Image.memory(_bytes!, width: w, height: h, fit: BoxFit.fill),
            CustomPaint(
              size: Size(w, h),
              painter: _PhotoOverlayPainter(
                refTaps: _refTaps,
                cornerTaps: _cornerTaps,
                closed: isCorners && _cornerTaps.length >= 3,
              ),
            ),
          ]),
        );
      }),
      const SizedBox(height: 12),
      Wrap(spacing: 10, runSpacing: 10, children: [
        OutlinedButton.icon(onPressed: _undo, icon: const Icon(Icons.undo), label: const Text('Undo')),
        if (isCorners)
          FilledButton.icon(
            onPressed: _cornerTaps.length >= 3 ? _finishRoof : null,
            icon: const Icon(Icons.check),
            label: const Text('Finish roof'),
          ),
        TextButton(onPressed: () => _pickPhoto(ImageSource.gallery), child: const Text('Different photo')),
      ]),
    ]);
  }

  Widget _resultView() {
    final roof = _roof!;
    final layout = _layout!;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Wrap(spacing: 10, runSpacing: 10, children: [
        _stat('Roof area', '${roof.areaM2.toStringAsFixed(1)} m²'),
        _stat('Perimeter', '${roof.perimeterM.toStringAsFixed(1)} m'),
        _stat('Panels', '${layout.panelCount}'),
        _stat('System', '${layout.kWp(_wattPerPanel).toStringAsFixed(2)} kWp'),
        _stat('Row pitch', '${layout.pitchM.toStringAsFixed(2)} m'),
      ]),
      const SizedBox(height: 16),
      Container(
        height: 280,
        decoration: BoxDecoration(color: C.card, borderRadius: BorderRadius.circular(16), border: Border.all(color: C.line)),
        child: CustomPaint(painter: _PlanPainter(roof: _roofCentred, layout: layout), size: Size.infinite),
      ),
      const SizedBox(height: 16),
      _sliderRow('Tilt', '${_tiltDeg.toStringAsFixed(0)}°', _tiltDeg, 0, 35, (v) => setState(() => _tiltDeg = v), onEnd: _rerunLayout),
      _sliderRow('Edge setback', '${_setbackM.toStringAsFixed(1)} m', _setbackM, 0, 2, (v) => setState(() => _setbackM = v), onEnd: _rerunLayout),
      _sliderRow('Shadow clearance', '${_mmsM.toStringAsFixed(1)} m', _mmsM, 0, 1, (v) => setState(() => _mmsM = v), onEnd: _rerunLayout),
      _sliderRow('Roof height', '${_roofHeightM.toStringAsFixed(1)} m', _roofHeightM, 2, 20, (v) => setState(() => _roofHeightM = v)),
      const SizedBox(height: 12),
      Wrap(spacing: 10, runSpacing: 10, children: [
        FilledButton.icon(onPressed: _useRoof, icon: const Icon(Icons.check_circle_outline), label: const Text('Use this roof in analysis')),
        FilledButton.icon(onPressed: _exportDxf, icon: const Icon(Icons.ios_share), label: const Text('Export DXF for AutoCAD')),
        OutlinedButton.icon(onPressed: _exportPdf, icon: const Icon(Icons.picture_as_pdf_outlined), label: const Text('Export PDF drawing')),
        OutlinedButton.icon(
          onPressed: () => setState(() {
            _step = _Step.corners;
            _layout = null;
          }),
          icon: const Icon(Icons.edit_outlined),
          label: const Text('Redo corners'),
        ),
      ]),
    ]);
  }

  Widget _stat(String label, String value) => Container(
        width: 150,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: C.card, borderRadius: BorderRadius.circular(14), border: Border.all(color: C.line)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label, style: TextStyle(color: C.mute, fontSize: 12)),
          const SizedBox(height: 4),
          Text(value, style: TextStyle(color: C.text, fontSize: 16, fontWeight: FontWeight.w800)),
        ]),
      );

  Widget _sliderRow(String label, String valueText, double value, double min, double max, ValueChanged<double> onChanged,
      {VoidCallback? onEnd}) {
    return Row(children: [
      SizedBox(width: 130, child: Text(label, style: TextStyle(color: C.text, fontSize: 13))),
      Expanded(
        child: Slider(
          value: value.clamp(min, max),
          min: min,
          max: max,
          onChanged: onChanged,
          onChangeEnd: onEnd == null ? null : (_) => onEnd(),
        ),
      ),
      SizedBox(width: 64, child: Text(valueText, textAlign: TextAlign.right, style: TextStyle(color: C.text, fontWeight: FontWeight.w700))),
    ]);
  }
}

/// Draws the reference line and the roof outline over the photo. Taps are fractions of the photo.
class _PhotoOverlayPainter extends CustomPainter {
  final List<Vec2> refTaps;
  final List<Vec2> cornerTaps;
  final bool closed;
  _PhotoOverlayPainter({required this.refTaps, required this.cornerTaps, required this.closed});

  @override
  void paint(Canvas canvas, Size size) {
    Offset at(Vec2 f) => Offset(f.x * size.width, f.y * size.height);

    final blue = Paint()..color = const Color(0xFF0A84FF)..strokeWidth = 3;
    final dot = Paint()..color = const Color(0xFF0A84FF);
    if (refTaps.length == 2) {
      canvas.drawLine(at(refTaps[0]), at(refTaps[1]), blue);
    }
    for (final t in refTaps) {
      canvas.drawCircle(at(t), 6, dot);
    }

    final green = Paint()..color = const Color(0xFF22D39A)..strokeWidth = 2.5..style = PaintingStyle.stroke;
    final greenDot = Paint()..color = const Color(0xFF22D39A);
    for (var i = 0; i < cornerTaps.length; i++) {
      canvas.drawCircle(at(cornerTaps[i]), 5, greenDot);
      if (i > 0) canvas.drawLine(at(cornerTaps[i - 1]), at(cornerTaps[i]), green);
    }
    if (closed && cornerTaps.length >= 3) {
      canvas.drawLine(at(cornerTaps.last), at(cornerTaps.first), green);
    }
  }

  @override
  bool shouldRepaint(covariant _PhotoOverlayPainter old) =>
      old.refTaps.length != refTaps.length || old.cornerTaps.length != cornerTaps.length || old.closed != closed;
}

/// Top-down plan of the roof with its panel rows.
class _PlanPainter extends CustomPainter {
  final List<Vec2> roof;
  final StructureLayout layout;
  _PlanPainter({required this.roof, required this.layout});

  @override
  void paint(Canvas canvas, Size size) {
    if (roof.isEmpty) return;
    var minX = double.infinity, maxX = -double.infinity, minY = double.infinity, maxY = -double.infinity;
    for (final v in roof) {
      minX = v.x < minX ? v.x : minX;
      maxX = v.x > maxX ? v.x : maxX;
      minY = v.y < minY ? v.y : minY;
      maxY = v.y > maxY ? v.y : maxY;
    }
    const pad = 16.0;
    final scale = [(size.width - 2 * pad) / (maxX - minX), (size.height - 2 * pad) / (maxY - minY)].reduce((a, b) => a < b ? a : b);
    Offset map(double x, double y) => Offset(
          pad + (x - minX) * scale + (size.width - 2 * pad - (maxX - minX) * scale) / 2,
          size.height - (pad + (y - minY) * scale + (size.height - 2 * pad - (maxY - minY) * scale) / 2),
        );

    final path = Path();
    for (var i = 0; i < roof.length; i++) {
      final o = map(roof[i].x, roof[i].y);
      i == 0 ? path.moveTo(o.dx, o.dy) : path.lineTo(o.dx, o.dy);
    }
    path.close();
    canvas.drawPath(path, Paint()..color = const Color(0x332A84FF));
    canvas.drawPath(path, Paint()..color = const Color(0xFF0A84FF)..style = PaintingStyle.stroke..strokeWidth = 2);

    final panelFill = Paint()..color = const Color(0xFF22D39A).withValues(alpha: .7);
    for (final row in layout.rows) {
      for (final p in row.panels) {
        final a = map(p.cx - p.lengthM / 2, p.cy - p.widthM / 2);
        final b = map(p.cx + p.lengthM / 2, p.cy + p.widthM / 2);
        canvas.drawRect(Rect.fromPoints(a, b), panelFill);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _PlanPainter old) => old.roof != roof || old.layout != layout;
}
