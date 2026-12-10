import 'dart:math' show cos, pi, sin;

import 'package:flutter/material.dart';

import '../theme.dart';

class PrintedScriptureCard extends StatelessWidget {
  final String reference;
  final String body;

  const PrintedScriptureCard({
    super.key,
    required this.reference,
    required this.body,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(DP.radius),
        boxShadow: [
          BoxShadow(
            color: DP.navy.withValues(alpha: .12),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: AspectRatio(
        aspectRatio: 488 / 612,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth;
            final height = constraints.maxHeight;
            final verseFontSize = (17.5 * (105 / body.length.clamp(105, 220)))
                .clamp(12.5, 17.5)
                .toDouble();
            return Stack(
              fit: StackFit.expand,
              children: [
                const CustomPaint(painter: _PrintedCardBackdropPainter()),
                Positioned(
                  top: height * .145,
                  left: width * .13,
                  right: width * .13,
                  height: height * .075,
                  child: Image.asset(
                    'assets/images/splash_logo.png',
                    fit: BoxFit.contain,
                  ),
                ),
                Positioned(
                  top: height * .395,
                  left: width * .075,
                  right: width * .075,
                  height: height * .25,
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      SelectableText(
                        body.toUpperCase(),
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: const Color(0xFF252525),
                          fontSize: verseFontSize,
                          height: 1.15,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        reference,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: const Color(0xFF252525),
                          fontSize: (width * .031).clamp(10, 13).toDouble(),
                          height: 1.15,
                        ),
                      ),
                    ],
                  ),
                ),
                Positioned(
                  bottom: height * .095,
                  left: width * .12,
                  right: width * .12,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: width * .09,
                        height: width * .09,
                        color: DP.navy2,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'PURE FIRE',
                        style: TextStyle(
                          color: DP.navy2,
                          fontSize: width * .037,
                          height: 1,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      Text(
                        'MIRACLE MINISTRIES',
                        style: TextStyle(
                          color: DP.navy2,
                          fontSize: width * .022,
                          height: 1.1,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        'I N T E R N A T I O N A L',
                        style: TextStyle(
                          color: DP.gold,
                          fontSize: width * .016,
                          height: 1.2,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _PrintedCardBackdropPainter extends CustomPainter {
  const _PrintedCardBackdropPainter();

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(
        Offset.zero & size, Paint()..color = const Color(0xFFFCF9F6));

    final rayCenter = Offset(size.width / 2, size.height * 1.04);
    final rayPaint = Paint()
      ..color = const Color(0x18C8AFA0)
      ..strokeWidth = .8;
    for (var i = 0; i <= 36; i++) {
      final angle = -pi + .18 + (pi - .36) * i / 36;
      final end = rayCenter +
          Offset(
            cos(angle) * size.height * 1.15,
            sin(angle) * size.height * 1.15,
          );
      canvas.drawLine(rayCenter, end, rayPaint);
    }

    Path wave(double offset) => Path()
      ..moveTo(0, size.height * (.80 + offset))
      ..cubicTo(
        size.width * .20,
        size.height * (.77 + offset),
        size.width * .22,
        size.height * (.96 + offset),
        size.width * .5,
        size.height * (.94 + offset),
      )
      ..cubicTo(
        size.width * .78,
        size.height * (.92 + offset),
        size.width * .80,
        size.height * (.78 + offset),
        size.width,
        size.height * (.82 + offset),
      );

    final waveFill = wave(0)
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();
    canvas.drawPath(
      waveFill,
      Paint()..color = const Color(0xFFDCEEF4).withValues(alpha: .72),
    );
    for (var i = 0; i < 7; i++) {
      canvas.drawPath(
        wave(i * .018),
        Paint()
          ..color = i.isEven ? const Color(0xFFE9F5F7) : const Color(0xFFF5E8EB)
          ..style = PaintingStyle.stroke
          ..strokeWidth = size.width * .012,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _PrintedCardBackdropPainter oldDelegate) =>
      false;
}
