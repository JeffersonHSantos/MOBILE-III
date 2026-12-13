import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:intl/intl.dart' hide TextDirection;
import 'app_ui.dart';

class MonthlyCashFlowPoint {
  final String label; // ex: "Jul", "Ago"
  final double entradas;
  final double saidas;

  const MonthlyCashFlowPoint({
    required this.label,
    required this.entradas,
    required this.saidas,
  });
}

class CategorySlice {
  final String label;
  final double value;
  final Color color;

  const CategorySlice({
    required this.label,
    required this.value,
    required this.color,
  });
}

/// Gráfico de barras agrupadas interativo (Entradas x Saídas) dos últimos 6 meses — zero dependências externas.
class MonthlyCashFlowChartCard extends StatefulWidget {
  final List<MonthlyCashFlowPoint> points;
  final NumberFormat currencyFormat;

  const MonthlyCashFlowChartCard({
    super.key,
    required this.points,
    required this.currencyFormat,
  });

  @override
  State<MonthlyCashFlowChartCard> createState() => _MonthlyCashFlowChartCardState();
}

class _MonthlyCashFlowChartCardState extends State<MonthlyCashFlowChartCard> {
  int? _selectedIndex;

  @override
  Widget build(BuildContext context) {
    final points = widget.points;
    final currencyFormat = widget.currencyFormat;
    final maxVal = points.fold<double>(
      0.0,
      (m, p) => math.max(m, math.max(p.entradas, p.saidas)),
    );
    final selectedPoint = (_selectedIndex != null &&
            _selectedIndex! >= 0 &&
            _selectedIndex! < points.length)
        ? points[_selectedIndex!]
        : null;

    return Card(
      key: const Key('chart_fluxo_mensal'),
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(7),
                  decoration: BoxDecoration(
                    color: context.appTint(AppColors.primary),
                    borderRadius: BorderRadius.circular(9),
                  ),
                  child: Icon(Icons.bar_chart_rounded, size: 18, color: context.appPrimary),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Fluxo Mensal (Últimos 6 Meses)',
                        style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      Text(
                        'Toque em um mês para ver o detalhe de entradas e saídas',
                        style: TextStyle(fontSize: 11.5, color: context.appTextSecondary),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            const Wrap(
              spacing: 14,
              runSpacing: 6,
              children: [
                _LegendDot(color: AppColors.success, label: 'Entradas'),
                _LegendDot(color: AppColors.danger, label: 'Saídas / Perdas'),
              ],
            ),
            if (selectedPoint != null) ...[
              const SizedBox(height: 10),
              Container(
                key: const Key('chart_mes_detalhe_pill'),
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: context.appSurfaceAlt,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: context.appBorder),
                ),
                child: Wrap(
                  spacing: 10,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      selectedPoint.label,
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 12,
                        color: context.appPrimary,
                      ),
                    ),
                    Text(
                      '+${currencyFormat.format(selectedPoint.entradas)}',
                      style: tabularStyle(
                        const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: AppColors.success,
                        ),
                      ),
                    ),
                    Text(
                      '-${currencyFormat.format(selectedPoint.saidas)}',
                      style: tabularStyle(
                        const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: AppColors.danger,
                        ),
                      ),
                    ),
                    Text(
                      'Saldo: ${currencyFormat.format(selectedPoint.entradas - selectedPoint.saidas)}',
                      style: tabularStyle(
                        TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          color: context.appTextPrimary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 14),
            if (maxVal <= 0)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 28),
                child: Center(
                  child: Text(
                    'Sem movimentações suficientes para montar o gráfico mensal.',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 12.5, color: context.appTextSecondary),
                  ),
                ),
              )
            else ...[
              LayoutBuilder(
                builder: (ctx, box) => GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTapUp: (details) {
                    if (points.isEmpty || box.maxWidth <= 0) return;
                    final idx = (details.localPosition.dx / (box.maxWidth / points.length))
                        .floor()
                        .clamp(0, points.length - 1);
                    setState(() {
                      _selectedIndex = _selectedIndex == idx ? null : idx;
                    });
                  },
                  child: SizedBox(
                    height: 160,
                    width: double.infinity,
                    child: CustomPaint(
                      painter: _BarChartPainter(
                        points: points,
                        maxVal: maxVal,
                        gridColor: context.appBorder,
                        labelColor: context.appTextSecondary,
                        selectedIndex: _selectedIndex,
                        highlightBg: context.appTint(AppColors.primary, lightAlpha: 0.08, darkAlpha: 0.16),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Pico mensal: ${currencyFormat.format(maxVal)}',
                    style: tabularStyle(
                      TextStyle(fontSize: 11.5, color: context.appTextSecondary, fontWeight: FontWeight.w600),
                    ),
                  ),
                  Text(
                    'Saldo 6m: ${currencyFormat.format(points.fold<double>(0, (s, p) => s + p.entradas - p.saidas))}',
                    style: tabularStyle(
                      TextStyle(fontSize: 11.5, color: context.appPrimary, fontWeight: FontWeight.w700),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _BarChartPainter extends CustomPainter {
  final List<MonthlyCashFlowPoint> points;
  final double maxVal;
  final Color gridColor;
  final Color labelColor;
  final int? selectedIndex;
  final Color highlightBg;

  _BarChartPainter({
    required this.points,
    required this.maxVal,
    required this.gridColor,
    required this.labelColor,
    this.selectedIndex,
    this.highlightBg = const Color(0x144F46E5),
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (points.isEmpty || maxVal <= 0) return;

    const bottomPad = 24.0;
    const topPad = 8.0;
    final chartHeight = math.max(10.0, size.height - bottomPad - topPad);

    // Linhas horizontais de referência (3 linhas)
    final gridPaint = Paint()
      ..color = gridColor
      ..strokeWidth = 1;
    for (int i = 0; i <= 3; i++) {
      final y = topPad + (chartHeight / 3) * i;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }

    final slotWidth = size.width / points.length;
    final barWidth = math.min(18.0, math.max(6.0, slotWidth * 0.28));
    final barGap = math.min(5.0, slotWidth * 0.08);

    final inPaint = Paint()..color = AppColors.success;
    final outPaint = Paint()..color = AppColors.danger;

    for (int i = 0; i < points.length; i++) {
      final p = points[i];
      final centerX = slotWidth * i + slotWidth / 2;

      if (selectedIndex == i) {
        final bgRect = RRect.fromRectAndRadius(
          Rect.fromLTWH(slotWidth * i + 3, topPad, slotWidth - 6, chartHeight + bottomPad - 2),
          const Radius.circular(8),
        );
        canvas.drawRRect(bgRect, Paint()..color = highlightBg);
      }

      final inH = (p.entradas / maxVal).clamp(0.0, 1.0) * chartHeight;
      final outH = (p.saidas / maxVal).clamp(0.0, 1.0) * chartHeight;

      if (inH > 0) {
        final rect = RRect.fromRectAndCorners(
          Rect.fromLTWH(
            centerX - barWidth - barGap / 2,
            topPad + chartHeight - math.max(3.0, inH),
            barWidth,
            math.max(3.0, inH),
          ),
          topLeft: const Radius.circular(5),
          topRight: const Radius.circular(5),
        );
        canvas.drawRRect(rect, inPaint);
      }

      if (outH > 0) {
        final rect = RRect.fromRectAndCorners(
          Rect.fromLTWH(
            centerX + barGap / 2,
            topPad + chartHeight - math.max(3.0, outH),
            barWidth,
            math.max(3.0, outH),
          ),
          topLeft: const Radius.circular(5),
          topRight: const Radius.circular(5),
        );
        canvas.drawRRect(rect, outPaint);
      }

      // Label do mês
      final tp = TextPainter(
        text: TextSpan(
          text: p.label,
          style: TextStyle(
            color: selectedIndex == i ? AppColors.primary : labelColor,
            fontSize: 11,
            fontWeight: selectedIndex == i ? FontWeight.w800 : FontWeight.w600,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(
        canvas,
        Offset(centerX - tp.width / 2, topPad + chartHeight + 6),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _BarChartPainter oldDelegate) {
    return oldDelegate.points != points ||
        oldDelegate.maxVal != maxVal ||
        oldDelegate.gridColor != gridColor ||
        oldDelegate.selectedIndex != selectedIndex;
  }
}

/// Gráfico Donut (rosca) por categoria de movimentação.
class CategoryDonutChartCard extends StatelessWidget {
  final String title;
  final String subtitle;
  final List<CategorySlice> slices;
  final NumberFormat currencyFormat;
  final Widget? filterBar;

  const CategoryDonutChartCard({
    super.key,
    required this.title,
    required this.subtitle,
    required this.slices,
    required this.currencyFormat,
    this.filterBar,
  });

  List<CategorySlice> _compactSlices() {
    if (slices.length <= 5) return slices;
    final top = slices.take(4).toList();
    final rest = slices.skip(4).fold<double>(0.0, (sum, s) => sum + s.value);
    if (rest > 0) {
      top.add(CategorySlice(label: 'Outras', value: rest, color: const Color(0xFF94A3B8)));
    }
    return top;
  }

  @override
  Widget build(BuildContext context) {
    final compacted = _compactSlices();
    final total = compacted.fold<double>(0.0, (s, item) => s + item.value);

    return Card(
      key: const Key('chart_categorias_donut'),
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(7),
                  decoration: BoxDecoration(
                    color: context.appTint(AppColors.cyan),
                    borderRadius: BorderRadius.circular(9),
                  ),
                  child: const Icon(Icons.donut_large_rounded, size: 18, color: AppColors.cyan),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      Text(
                        subtitle,
                        style: TextStyle(fontSize: 11.5, color: context.appTextSecondary),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
              ],
            ),
            if (filterBar != null) ...[
              const SizedBox(height: 10),
              filterBar!,
            ],
            const SizedBox(height: 14),
            if (total <= 0 || compacted.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 28),
                child: Center(
                  child: Text(
                    'Sem lançamentos no período selecionado.',
                    style: TextStyle(fontSize: 12.5, color: context.appTextSecondary),
                  ),
                ),
              )
            else
              Row(
                children: [
                  SizedBox(
                    width: 118,
                    height: 118,
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        CustomPaint(
                          size: const Size(118, 118),
                          painter: _DonutPainter(
                            slices: compacted,
                            total: total,
                            trackColor: context.appSurfaceAlt,
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.all(22),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                'Total',
                                style: TextStyle(fontSize: 10, color: context.appTextSecondary),
                              ),
                              FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(
                                  currencyFormat.format(total),
                                  style: tabularStyle(
                                    TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w800,
                                      color: context.appTextPrimary,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: compacted.map((s) {
                        final pct = (s.value / total * 100).toStringAsFixed(0);
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 7),
                          child: Row(
                            children: [
                              Container(
                                width: 10,
                                height: 10,
                                decoration: BoxDecoration(
                                  color: s.color,
                                  borderRadius: BorderRadius.circular(3),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  s.label,
                                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              Text(
                                '$pct% • ${currencyFormat.format(s.value)}',
                                style: tabularStyle(
                                  TextStyle(
                                    fontSize: 11.5,
                                    color: context.appTextSecondary,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        );
                      }).toList(),
                    ),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

class _DonutPainter extends CustomPainter {
  final List<CategorySlice> slices;
  final double total;
  final Color trackColor;

  _DonutPainter({
    required this.slices,
    required this.total,
    required this.trackColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    const strokeWidth = 17.0;
    final radius = (math.min(size.width, size.height) - strokeWidth) / 2;
    final rect = Rect.fromCircle(center: center, radius: radius);

    final trackPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..color = trackColor;
    canvas.drawCircle(center, radius, trackPaint);

    double startAngle = -math.pi / 2;
    for (final s in slices) {
      if (s.value <= 0) continue;
      final sweep = (s.value / total) * math.pi * 2;
      final paint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth
        ..strokeCap = StrokeCap.butt
        ..color = s.color;
      canvas.drawArc(rect, startAngle, math.max(0.04, sweep - 0.03), false, paint);
      startAngle += sweep;
    }
  }

  @override
  bool shouldRepaint(covariant _DonutPainter oldDelegate) {
    return oldDelegate.slices != slices || oldDelegate.total != total;
  }
}

class _LegendDot extends StatelessWidget {
  final Color color;
  final String label;

  const _LegendDot({required this.color, required this.label});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(3)),
        ),
        const SizedBox(width: 6),
        Text(
          label,
          style: TextStyle(fontSize: 12, color: context.appTextSecondary, fontWeight: FontWeight.w600),
        ),
      ],
    );
  }
}
