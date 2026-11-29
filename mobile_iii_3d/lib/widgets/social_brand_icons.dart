import 'package:flutter/material.dart';

/// Ícone vetorial oficial do Google ("G" em 4 cores).
class GoogleBrandIcon extends StatelessWidget {
  final double size;

  const GoogleBrandIcon({super.key, this.size = 20});

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: Size.square(size),
      painter: _GoogleLogoPainter(),
    );
  }
}

class _GoogleLogoPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width / 24.0;
    canvas.save();
    canvas.scale(s, s);

    // Azul (barra direita e arco inferior direito)
    final bluePaint = Paint()..color = const Color(0xFF4285F4);
    final bluePath = Path()
      ..moveTo(23.745, 12.27)
      ..cubicTo(23.745, 11.48, 23.675, 10.73, 23.555, 10.0)
      ..lineTo(12.255, 10.0)
      ..lineTo(12.255, 14.51)
      ..lineTo(18.725, 14.51)
      ..cubicTo(18.435, 15.99, 17.585, 17.24, 16.325, 18.09)
      ..lineTo(16.325, 21.09)
      ..lineTo(20.185, 21.09)
      ..cubicTo(22.445, 19.01, 23.745, 15.92, 23.745, 12.27)
      ..close();
    canvas.drawPath(bluePath, bluePaint);

    // Verde (arco inferior esquerdo)
    final greenPaint = Paint()..color = const Color(0xFF34A853);
    final greenPath = Path()
      ..moveTo(12.255, 24.0)
      ..cubicTo(15.495, 24.0, 18.205, 22.92, 20.185, 21.09)
      ..lineTo(16.325, 18.09)
      ..cubicTo(15.245, 18.81, 13.875, 19.25, 12.255, 19.25)
      ..cubicTo(9.125, 19.25, 6.475, 17.14, 5.525, 14.29)
      ..lineTo(1.545, 14.29)
      ..lineTo(1.545, 17.38)
      ..cubicTo(3.515, 21.3, 7.565, 24.0, 12.255, 24.0)
      ..close();
    canvas.drawPath(greenPath, greenPaint);

    // Amarelo (arco esquerdo)
    final yellowPaint = Paint()..color = const Color(0xFFFBBC05);
    final yellowPath = Path()
      ..moveTo(5.525, 14.29)
      ..cubicTo(5.275, 13.57, 5.145, 12.8, 5.145, 12.0)
      ..cubicTo(5.145, 11.2, 5.275, 10.43, 5.525, 9.71)
      ..lineTo(5.525, 6.62)
      ..lineTo(1.545, 6.62)
      ..cubicTo(0.735, 8.24, 0.255, 10.06, 0.255, 12.0)
      ..cubicTo(0.255, 13.94, 0.735, 15.76, 1.545, 17.38)
      ..lineTo(5.525, 14.29)
      ..close();
    canvas.drawPath(yellowPath, yellowPaint);

    // Vermelho (arco superior)
    final redPaint = Paint()..color = const Color(0xFFEA4335);
    final redPath = Path()
      ..moveTo(12.255, 4.75)
      ..cubicTo(14.025, 4.75, 15.605, 5.36, 16.855, 6.55)
      ..lineTo(20.275, 3.13)
      ..cubicTo(18.205, 1.19, 15.495, 0.0, 12.255, 0.0)
      ..cubicTo(7.565, 0.0, 3.515, 2.7, 1.545, 6.62)
      ..lineTo(5.525, 9.71)
      ..cubicTo(6.475, 6.86, 9.125, 4.75, 12.255, 4.75)
      ..close();
    canvas.drawPath(redPath, redPaint);

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// Ícone vetorial oficial da Apple.
class AppleBrandIcon extends StatelessWidget {
  final double size;
  final Color color;

  const AppleBrandIcon({
    super.key,
    this.size = 20,
    this.color = const Color(0xFF111827),
  });

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: Size.square(size),
      painter: _AppleLogoPainter(color),
    );
  }
}

class _AppleLogoPainter extends CustomPainter {
  final Color color;

  _AppleLogoPainter(this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width / 24.0;
    canvas.save();
    canvas.scale(s, s);

    final paint = Paint()..color = color;

    // Corpo da maçã
    final body = Path()
      ..moveTo(18.71, 19.5)
      ..cubicTo(17.88, 20.74, 17.0, 21.95, 15.66, 21.97)
      ..cubicTo(14.32, 22.0, 13.89, 21.18, 12.37, 21.18)
      ..cubicTo(10.84, 21.18, 10.37, 21.95, 9.1, 22.0)
      ..cubicTo(7.79, 22.05, 6.8, 20.68, 5.96, 19.47)
      ..cubicTo(4.25, 17.0, 2.94, 12.45, 4.7, 9.39)
      ..cubicTo(5.57, 7.87, 7.13, 6.91, 8.82, 6.88)
      ..cubicTo(10.1, 6.86, 11.32, 7.75, 12.1, 7.75)
      ..cubicTo(12.89, 7.75, 14.37, 6.68, 15.92, 6.84)
      ..cubicTo(16.57, 6.87, 18.39, 7.1, 19.56, 8.82)
      ..cubicTo(19.47, 8.88, 17.39, 10.1, 17.41, 12.63)
      ..cubicTo(17.44, 15.65, 20.06, 16.66, 20.09, 16.67)
      ..cubicTo(20.06, 16.74, 19.67, 18.11, 18.71, 19.5)
      ..close();

    // Folha
    final leaf = Path()
      ..moveTo(15.03, 4.86)
      ..cubicTo(15.72, 4.02, 16.19, 2.86, 16.06, 1.7)
      ..cubicTo(15.06, 1.74, 13.85, 2.37, 13.13, 3.21)
      ..cubicTo(12.49, 3.95, 11.93, 5.13, 12.08, 6.26)
      ..cubicTo(13.2, 6.35, 14.34, 5.7, 15.03, 4.86)
      ..close();

    canvas.drawPath(body, paint);
    canvas.drawPath(leaf, paint);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _AppleLogoPainter oldDelegate) =>
      oldDelegate.color != color;
}

/// Ícone vetorial oficial do GitHub (Octocat).
class GitHubBrandIcon extends StatelessWidget {
  final double size;
  final Color color;

  const GitHubBrandIcon({
    super.key,
    this.size = 20,
    this.color = const Color(0xFF181717),
  });

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: Size.square(size),
      painter: _GitHubLogoPainter(color),
    );
  }
}

class _GitHubLogoPainter extends CustomPainter {
  final Color color;

  _GitHubLogoPainter(this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width / 24.0;
    canvas.save();
    canvas.scale(s, s);

    final paint = Paint()..color = color;
    final path = Path()
      ..moveTo(12.0, 0.297)
      ..cubicTo(5.37, 0.297, 0.0, 5.67, 0.0, 12.297)
      ..cubicTo(0.0, 17.6, 3.438, 22.097, 8.205, 23.682)
      ..cubicTo(8.805, 23.795, 9.025, 23.424, 9.025, 23.105)
      ..cubicTo(9.025, 22.82, 9.015, 22.065, 9.01, 21.065)
      ..cubicTo(5.672, 21.789, 4.968, 19.455, 4.968, 19.455)
      ..cubicTo(4.422, 18.07, 3.633, 17.7, 3.633, 17.7)
      ..cubicTo(2.546, 16.956, 3.717, 16.971, 3.717, 16.971)
      ..cubicTo(4.922, 17.055, 5.555, 18.207, 5.555, 18.207)
      ..cubicTo(6.625, 20.042, 8.364, 19.512, 9.05, 19.205)
      ..cubicTo(9.158, 18.429, 9.467, 17.9, 9.81, 17.6)
      ..cubicTo(7.145, 17.3, 4.344, 16.268, 4.344, 11.67)
      ..cubicTo(4.344, 10.36, 4.809, 9.29, 5.579, 8.45)
      ..cubicTo(5.444, 8.147, 5.039, 6.927, 5.684, 5.274)
      ..cubicTo(5.684, 5.274, 6.689, 4.952, 8.984, 6.504)
      ..cubicTo(9.944, 6.237, 10.964, 6.105, 11.984, 6.098)
      ..cubicTo(13.004, 6.105, 14.024, 6.237, 14.984, 6.504)
      ..cubicTo(17.264, 4.952, 18.269, 5.274, 18.269, 5.274)
      ..cubicTo(18.914, 6.927, 18.509, 8.147, 18.389, 8.45)
      ..cubicTo(19.154, 9.29, 19.619, 10.36, 19.619, 11.67)
      ..cubicTo(19.619, 16.28, 16.814, 17.295, 14.144, 17.59)
      ..cubicTo(14.564, 17.95, 14.954, 18.686, 14.954, 19.81)
      ..cubicTo(14.954, 21.416, 14.939, 22.706, 14.939, 23.096)
      ..cubicTo(14.939, 23.411, 15.149, 23.786, 15.764, 23.666)
      ..cubicTo(20.565, 22.092, 24.0, 17.592, 24.0, 12.297)
      ..cubicTo(24.0, 5.67, 18.627, 0.297, 12.0, 0.297)
      ..close();

    canvas.drawPath(path, paint);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _GitHubLogoPainter oldDelegate) =>
      oldDelegate.color != color;
}
