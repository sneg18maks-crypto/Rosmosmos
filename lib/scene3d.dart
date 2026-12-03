import 'dart:math';
import 'package:flutter/material.dart';
import 'models.dart';

/// 3D-траектория: один палец — вращение, два — масштаб, двойной тап — сброс.
class Scene3D extends StatefulWidget {
  const Scene3D({super.key, required this.pts});
  final List<TPoint> pts;

  @override
  State<Scene3D> createState() => _Scene3DState();
}

class _Scene3DState extends State<Scene3D> {
  double yaw = 0.8, pitch = 0.5, zoom = 1, _z0 = 1;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onDoubleTap: () => setState(() {
        yaw = 0.8;
        pitch = 0.5;
        zoom = 1;
      }),
      onScaleStart: (_) => _z0 = zoom,
      onScaleUpdate: (d) => setState(() {
        if (d.pointerCount > 1) {
          zoom = (_z0 / d.scale).clamp(0.2, 5.0);
        } else {
          yaw += d.focalPointDelta.dx * 0.01;
          pitch = (pitch + d.focalPointDelta.dy * 0.01).clamp(-1.4, 1.4);
        }
      }),
      child: ClipRect(
        child: CustomPaint(
          painter: _ScenePainter(widget.pts, yaw, pitch, zoom),
          size: Size.infinite,
          child: widget.pts.isEmpty
              ? Center(
                  child: Text('Ждём данные траектории',
                      style: TextStyle(color: C.mute)))
              : null,
        ),
      ),
    );
  }
}

class _ScenePainter extends CustomPainter {
  _ScenePainter(this.pts, this.yaw, this.pitch, this.zoom);
  final List<TPoint> pts;
  final double yaw, pitch, zoom;

  static double _nice(double x) {
    if (x <= 0) return 1;
    final p = pow(10, (log(x) / ln10).floor()).toDouble();
    final r = x / p;
    final m = r < 1.5 ? 1 : r < 3.5 ? 2 : r < 7.5 ? 5 : 10;
    return m * p;
  }

  @override
  void paint(Canvas canvas, Size size) {
    double minX = -50, maxX = 50, minY = 0, maxY = 100, minZ = -50, maxZ = 50;
    if (pts.isNotEmpty) {
      minX = minY = minZ = 1e18;
      maxX = maxY = maxZ = -1e18;
      for (final p in pts) {
        final y = p.altitude / 100;
        minX = min(minX, p.dx);
        maxX = max(maxX, p.dx);
        minY = min(minY, y);
        maxY = max(maxY, y);
        minZ = min(minZ, p.dy);
        maxZ = max(maxZ, p.dy);
      }
    }
    final cx = (minX + maxX) / 2, cy = (minY + maxY) / 2, cz = (minZ + maxZ) / 2;
    final span = max(60.0, max(maxX - minX, max(maxY - minY, maxZ - minZ)));
    final dist = span * 2.2 * zoom;
    final f = min(size.width, size.height) / (2 * tan(25 * pi / 180));
    final ox = size.width / 2, oy = size.height / 2;
    final cyw = cos(yaw), syw = sin(yaw), cp = cos(pitch), sp = sin(pitch);

    Offset? proj(double x, double y, double z) {
      final vx = x - cx, vy = y - cy, vz = z - cz;
      final x1 = vx * cyw - vz * syw;
      final z1 = vx * syw + vz * cyw;
      final y2 = vy * cp + z1 * sp;
      final z2 = -vy * sp + z1 * cp;
      final depth = dist + z2;
      if (depth < dist * 0.05) return null;
      return Offset(ox + f * x1 / depth, oy - f * y2 / depth);
    }

    // сетка на уровне земли
    final grid = Paint()
      ..color = C.grid
      ..strokeWidth = 1;
    final half = span * 1.2;
    final step = _nice(half / 4);
    void seg(Paint p, double x1, double y1, double z1, double x2, double y2,
        double z2) {
      final a = proj(x1, y1, z1), b = proj(x2, y2, z2);
      if (a != null && b != null) canvas.drawLine(a, b, p);
    }

    for (var x = (cx - half) ~/ step * step; x <= cx + half; x += step) {
      seg(grid, x, 0, cz - half, x, 0, cz + half);
    }
    for (var z = (cz - half) ~/ step * step; z <= cz + half; z += step) {
      seg(grid, cx - half, 0, z, cx + half, 0, z);
    }
    if (pts.isEmpty) return;

    // траектория
    final path = Path();
    var started = false;
    for (final p in pts) {
      final o = proj(p.dx, p.altitude / 100, p.dy);
      if (o == null) continue;
      if (!started) {
        path.moveTo(o.dx, o.dy);
        started = true;
      } else {
        path.lineTo(o.dx, o.dy);
      }
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = C.acc
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeJoin = StrokeJoin.round,
    );

    // метки: старт, последняя точка и её проекция на землю
    final first = pts.first, lastP = pts.last;
    final s0 = proj(first.dx, first.altitude / 100, first.dy);
    final s1 = proj(lastP.dx, lastP.altitude / 100, lastP.dy);
    final g1 = proj(lastP.dx, 0, lastP.dy);
    if (s1 != null && g1 != null) {
      canvas.drawLine(
          s1,
          g1,
          Paint()
            ..color = C.mute
            ..strokeWidth = 1);
    }
    if (s0 != null) canvas.drawCircle(s0, 4, Paint()..color = C.ink);
    if (s1 != null) canvas.drawCircle(s1, 5, Paint()..color = C.ok);
  }

  @override
  bool shouldRepaint(covariant _ScenePainter old) => true;
}
