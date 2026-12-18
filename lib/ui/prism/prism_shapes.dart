import 'package:material_ui/material_ui.dart';

/// The top edge of a sheet as a row of triangles: a zigzag.
class ZigzagTopBorder extends OutlinedBorder {
  const ZigzagTopBorder({super.side, this.tooth = 22, this.depth = 12});
  final double tooth;
  final double depth;

  Path _path(Rect r) {
    final p = Path()..moveTo(r.left, r.top + depth);
    final n = (r.width / tooth).ceil();
    final step = r.width / n;
    for (var i = 0; i < n; i++) {
      final x = r.left + i * step;
      p
        ..lineTo(x + step / 2, r.top)
        ..lineTo(x + step, r.top + depth);
    }
    return p
      ..lineTo(r.right, r.bottom)
      ..lineTo(r.left, r.bottom)
      ..close();
  }

  @override
  EdgeInsetsGeometry get dimensions => EdgeInsets.only(top: depth);

  @override
  Path getInnerPath(Rect rect, {TextDirection? textDirection}) => _path(rect);

  @override
  Path getOuterPath(Rect rect, {TextDirection? textDirection}) => _path(rect);

  @override
  void paint(Canvas canvas, Rect rect, {TextDirection? textDirection}) {}

  @override
  ShapeBorder scale(double t) =>
      ZigzagTopBorder(side: side.scale(t), tooth: tooth * t, depth: depth * t);

  @override
  OutlinedBorder copyWith({BorderSide? side}) =>
      ZigzagTopBorder(side: side ?? this.side, tooth: tooth, depth: depth);
}

/// A slider handle shaped like a triangle pointing up.
class TriangleThumb extends SliderComponentShape {
  const TriangleThumb({this.size = 22});
  final double size;

  @override
  Size getPreferredSize(bool isEnabled, bool isDiscrete) => Size.square(size);

  @override
  void paint(
    PaintingContext context,
    Offset center, {
    required Animation<double> activationAnimation,
    required Animation<double> enableAnimation,
    required bool isDiscrete,
    required TextPainter labelPainter,
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required TextDirection textDirection,
    required double value,
    required double textScaleFactor,
    required Size sizeWithOverflow,
  }) {
    final h = size * 0.866;
    final path = Path()
      ..moveTo(center.dx, center.dy - h * 2 / 3)
      ..lineTo(center.dx + size / 2, center.dy + h / 3)
      ..lineTo(center.dx - size / 2, center.dy + h / 3)
      ..close();
    context.canvas.drawPath(
      path,
      Paint()..color = sliderTheme.thumbColor ?? const Color(0xFFFFFFFF),
    );
  }
}

/// Triangle shapes for the whole app while Prism is the theme: sheets with a
/// zigzag top and triangle slider handles.
ThemeData prismShapes(ThemeData t) => t.copyWith(
  bottomSheetTheme: t.bottomSheetTheme.copyWith(
    shape: const ZigzagTopBorder(),
    clipBehavior: Clip.antiAlias,
  ),
  sliderTheme: t.sliderTheme.copyWith(
    thumbShape: const TriangleThumb(),
    overlayShape: SliderComponentShape.noOverlay,
  ),
);
