import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'melodica_tab.dart';

/// Bespoke geometric vector icon for a [MelodicaTab] destination.
class MelodicaTabIcon extends StatelessWidget {
  /// Creates a [MelodicaTabIcon].
  const MelodicaTabIcon({
    required this.tab,
    required this.color,
    required this.isActive,
    this.size = 22,
    super.key,
  });

  /// Tab destination determining which icon shape is drawn.
  final MelodicaTab tab;

  /// Foreground stroke/fill color.
  final Color color;

  /// Whether this tab is currently active.
  final bool isActive;

  /// Square dimension of the icon in logical pixels.
  final double size;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _TabIconPainter(
          tab: tab,
          color: color,
          isActive: isActive,
        ),
      ),
    );
  }
}

/// Draws bespoke geometric vector icons for each [MelodicaTab].
class _TabIconPainter extends CustomPainter {
  /// Creates a [_TabIconPainter] for [tab].
  const _TabIconPainter({
    required this.tab,
    required this.color,
    required this.isActive,
  });

  final MelodicaTab tab;
  final Color color;
  final bool isActive;

  @override
  void paint(Canvas canvas, Size size) {
    final Paint strokePaint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = isActive ? 2.0 : 1.7
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final Paint fillPaint = Paint()
      ..color = color
      ..style = PaintingStyle.fill;

    switch (tab) {
      case MelodicaTab.library:
        _paintLibrary(canvas, size, strokePaint, fillPaint);
      case MelodicaTab.playlists:
        _paintPlaylists(canvas, size, strokePaint, fillPaint);
      case MelodicaTab.search:
        _paintSearch(canvas, size, strokePaint, fillPaint);
      case MelodicaTab.downloads:
        _paintDownloads(canvas, size, strokePaint, fillPaint);
    }
  }

  /// Paints a minimalist vinyl/disc icon with an inner spindle ring.
  void _paintLibrary(
    Canvas canvas,
    Size size,
    Paint strokePaint,
    Paint fillPaint,
  ) {
    final Offset center = Offset(size.width / 2, size.height * 0.54);
    final double outerRadius = size.width * 0.36;

    if (isActive) {
      canvas.drawCircle(
        center,
        outerRadius,
        Paint()
          ..color = color.withValues(alpha: 0.16)
          ..style = PaintingStyle.fill,
      );
    }

    canvas.drawCircle(center, outerRadius, strokePaint);
    canvas.drawCircle(center, size.width * 0.10, strokePaint);

    if (isActive) {
      canvas.drawCircle(center, size.width * 0.045, fillPaint);
    }

    // Subtle top shelf line suggesting a curated record sleeve stack.
    canvas.drawLine(
      Offset(size.width * 0.24, size.height * 0.10),
      Offset(size.width * 0.76, size.height * 0.10),
      strokePaint,
    );
  }

  /// Paints staggered queue bars paired with a crisp note dot.
  void _paintPlaylists(
    Canvas canvas,
    Size size,
    Paint strokePaint,
    Paint fillPaint,
  ) {
    final double left = size.width * 0.16;
    canvas.drawLine(
      Offset(left, size.height * 0.26),
      Offset(size.width * 0.82, size.height * 0.26),
      strokePaint,
    );
    canvas.drawLine(
      Offset(left, size.height * 0.50),
      Offset(size.width * 0.68, size.height * 0.50),
      strokePaint,
    );
    canvas.drawLine(
      Offset(left, size.height * 0.74),
      Offset(size.width * 0.50, size.height * 0.74),
      strokePaint,
    );

    final Offset dotCenter = Offset(size.width * 0.76, size.height * 0.72);
    canvas.drawCircle(
      dotCenter,
      size.width * 0.11,
      isActive ? fillPaint : strokePaint,
    );
  }

  /// Paints a geometric magnifying glass with a diagonal handle.
  void _paintSearch(
    Canvas canvas,
    Size size,
    Paint strokePaint,
    Paint fillPaint,
  ) {
    final Offset center = Offset(size.width * 0.44, size.height * 0.44);
    final double radius = size.width * 0.28;

    if (isActive) {
      canvas.drawCircle(
        center,
        radius,
        Paint()
          ..color = color.withValues(alpha: 0.16)
          ..style = PaintingStyle.fill,
      );
    }

    canvas.drawCircle(center, radius, strokePaint);

    final double offset = radius * math.cos(math.pi / 4);
    canvas.drawLine(
      Offset(center.dx + offset, center.dy + offset),
      Offset(size.width * 0.84, size.height * 0.84),
      strokePaint,
    );
  }

  /// Paints a downward arrow into a flat tray.
  void _paintDownloads(
    Canvas canvas,
    Size size,
    Paint strokePaint,
    Paint fillPaint,
  ) {
    final double midX = size.width * 0.50;

    // Vertical stem.
    canvas.drawLine(
      Offset(midX, size.height * 0.16),
      Offset(midX, size.height * 0.62),
      strokePaint,
    );

    // Arrowhead chevron.
    final Path chevron = Path()
      ..moveTo(size.width * 0.30, size.height * 0.44)
      ..lineTo(midX, size.height * 0.64)
      ..lineTo(size.width * 0.70, size.height * 0.44);
    canvas.drawPath(chevron, strokePaint);

    // Open tray base.
    final Path tray = Path()
      ..moveTo(size.width * 0.18, size.height * 0.70)
      ..lineTo(size.width * 0.18, size.height * 0.84)
      ..lineTo(size.width * 0.82, size.height * 0.84)
      ..lineTo(size.width * 0.82, size.height * 0.70);
    canvas.drawPath(tray, strokePaint);

    if (isActive) {
      canvas.drawCircle(
        Offset(midX, size.height * 0.16),
        1.5,
        fillPaint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _TabIconPainter oldDelegate) {
    return oldDelegate.tab != tab ||
        oldDelegate.color != color ||
        oldDelegate.isActive != isActive;
  }
}
