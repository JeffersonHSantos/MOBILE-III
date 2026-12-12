import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../utils/number_parser.dart';
import '../../../widgets/app_ui.dart';
class PricingSectionCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final Widget child;

  const PricingSectionCard({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    this.trailing,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    final cardColor = Theme.of(context).cardColor;
    final onSurface = Theme.of(context).colorScheme.onSurface;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: cardColor,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Theme.of(context).dividerColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: context.appTint(AppColors.primary),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(icon, color: context.appPrimary, size: 18),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: onSurface,
                      ),
                    ),
                    if (subtitle != null)
                      Text(
                        subtitle!,
                        style: TextStyle(
                          fontSize: 12,
                          color: onSurface.withValues(alpha: 0.55),
                        ),
                      ),
                  ],
                ),
              ),
              ?trailing,
            ],
          ),
          const SizedBox(height: 14),
          child,
        ],
      ),
    );
  }
}

class PricingResponsivePair extends StatelessWidget {
  final bool isCompact;
  final Widget first;
  final Widget second;
  final int firstFlex;
  final int secondFlex;

  const PricingResponsivePair({
    super.key,
    required this.isCompact,
    required this.first,
    required this.second,
    this.firstFlex = 1,
    this.secondFlex = 1,
  });

  @override
  Widget build(BuildContext context) {
    if (isCompact) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          first,
          const SizedBox(height: 10),
          second,
        ],
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(flex: firstFlex, child: first),
        const SizedBox(width: 12),
        Expanded(flex: secondFlex, child: second),
      ],
    );
  }
}

class PricingZoomCompRow extends StatelessWidget {
  final Color dotColor;
  final String label;
  final String value;

  const PricingZoomCompRow({
    super.key,
    required this.dotColor,
    required this.label,
    required this.value,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: Row(
              children: [
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(color: dotColor, shape: BoxShape.circle),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    label,
                    style: const TextStyle(
                      color: Color(0xFFE2E8F0),
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
          Text(
            value,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 13.5,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

class PricingDetalhamentoVisualCard extends StatelessWidget {
  final double total;
  final double material;
  final double energia;
  final double desgaste;
  final double manutencao;
  final double lucro;
  final NumberFormat currencyFormat;

  const PricingDetalhamentoVisualCard({
    super.key,
    required this.total,
    required this.material,
    required this.energia,
    required this.desgaste,
    required this.manutencao,
    required this.lucro,
    required this.currencyFormat,
  });

  @override
  Widget build(BuildContext context) {
    final safeTotal = total > 0 ? total : 1.0;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFF0F172A),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFF1E293B)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Row(
            children: [
              Icon(Icons.bar_chart_rounded, color: Color(0xFFA855F7), size: 17),
              SizedBox(width: 6),
              Text(
                'DETALHAMENTO VISUAL',
                style: TextStyle(
                  color: Color(0xFFCBD5E1),
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.8,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          PricingVisualBarItem(
            label: 'MATERIAL',
            amount: material,
            pct: (material / safeTotal).clamp(0.0, 1.0),
            color: const Color(0xFF3B82F6),
            currencyFormat: currencyFormat,
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: PricingVisualBarItem(
                  label: 'ENERGIA',
                  amount: energia,
                  pct: (energia / safeTotal).clamp(0.0, 1.0),
                  color: const Color(0xFFF59E0B),
                  currencyFormat: currencyFormat,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: PricingVisualBarItem(
                  label: 'DESGASTE',
                  amount: desgaste,
                  pct: (desgaste / safeTotal).clamp(0.0, 1.0),
                  color: const Color(0xFFD946EF),
                  currencyFormat: currencyFormat,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          PricingVisualBarItem(
            label: 'MANUTENÇÃO',
            amount: manutencao,
            pct: (manutencao / safeTotal).clamp(0.0, 1.0),
            color: const Color(0xFFEAB308),
            currencyFormat: currencyFormat,
          ),
          const SizedBox(height: 10),
          PricingVisualBarItem(
            label: 'LUCRO LÍQUIDO',
            amount: lucro,
            pct: (lucro / safeTotal).clamp(0.0, 1.0),
            color: const Color(0xFF10B981),
            currencyFormat: currencyFormat,
          ),
        ],
      ),
    );
  }
}

class PricingVisualBarItem extends StatelessWidget {
  final String label;
  final double amount;
  final double pct;
  final Color color;
  final NumberFormat currencyFormat;

  const PricingVisualBarItem({
    super.key,
    required this.label,
    required this.amount,
    required this.pct,
    required this.color,
    required this.currencyFormat,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              label,
              style: const TextStyle(
                color: Color(0xFF94A3B8),
                fontSize: 10,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.5,
              ),
            ),
            Flexible(
              child: Text(
                '${currencyFormat.format(amount)} (${(pct * 100).toStringAsFixed(1)}%)',
                style: TextStyle(
                  color: color,
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                ),
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
        const SizedBox(height: 5),
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: LinearProgressIndicator(
            value: pct,
            minHeight: 5,
            backgroundColor: const Color(0xFF1E293B),
            color: color,
          ),
        ),
      ],
    );
  }
}

class PricingPercentSliderField extends StatelessWidget {
  final Key? inputKey;
  final String label;
  final String prefixSign;
  final double value;
  final TextEditingController controller;
  final double sliderMin;
  final double sliderMax;
  final int sliderDivisions;
  final double maxManualValue;
  final Color accentColor;
  final ValueChanged<double> onChangedFromSlider;
  final ValueChanged<double> onChangedFromText;

  const PricingPercentSliderField({
    super.key,
    this.inputKey,
    required this.label,
    this.prefixSign = '',
    required this.value,
    required this.controller,
    required this.sliderMin,
    required this.sliderMax,
    required this.sliderDivisions,
    required this.maxManualValue,
    required this.accentColor,
    required this.onChangedFromSlider,
    required this.onChangedFromText,
  });

  @override
  Widget build(BuildContext context) {
    final sliderValue = value.clamp(sliderMin, sliderMax).toDouble();
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHighest.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Theme.of(context).dividerColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 12,
                    color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.75),
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 8),
              SizedBox(
                width: 84,
                child: TextField(
                  key: inputKey,
                  controller: controller,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  textAlign: TextAlign.right,
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 13.5,
                    color: accentColor,
                  ),
                  decoration: InputDecoration(
                    isDense: true,
                    prefixText: prefixSign.isEmpty ? null : prefixSign,
                    prefixStyle: TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 13,
                      color: accentColor,
                    ),
                    suffixText: '%',
                    suffixStyle: TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 13,
                      color: accentColor,
                    ),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                    filled: true,
                    fillColor: isDark
                        ? Colors.black.withValues(alpha: 0.25)
                        : Colors.white.withValues(alpha: 0.9),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                      borderSide: BorderSide(color: accentColor.withValues(alpha: 0.45)),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                      borderSide: BorderSide(color: accentColor, width: 1.6),
                    ),
                  ),
                  onChanged: (raw) {
                    final parsed = NumberParser.tryParseDouble(raw);
                    if (parsed != null) {
                      onChangedFromText(parsed.clamp(0.0, maxManualValue).toDouble());
                    } else if (raw.trim().isEmpty) {
                      onChangedFromText(0.0);
                    }
                  },
                ),
              ),
            ],
          ),
          Slider(
            value: sliderValue,
            min: sliderMin,
            max: sliderMax,
            divisions: sliderDivisions,
            activeColor: accentColor,
            onChanged: onChangedFromSlider,
          ),
        ],
      ),
    );
  }
}

class PricingCommercialPriceChip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const PricingCommercialPriceChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: selected
              ? const Color(0xFFA855F7).withValues(alpha: 0.35)
              : Colors.white.withValues(alpha: 0.05),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: selected
                ? const Color(0xFFD8B4FE)
                : const Color(0xFF475569),
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: selected ? Colors.white : const Color(0xFFCBD5E1),
            fontSize: 11.5,
            fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
          ),
        ),
      ),
    );
  }
}

class PricingTechBadge extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool highlight;
  final bool warning;

  const PricingTechBadge({
    super.key,
    required this.icon,
    required this.label,
    this.highlight = false,
    this.warning = false,
  });

  @override
  Widget build(BuildContext context) {
    final Color color;
    if (warning) {
      color = const Color(0xFFD97706);
    } else if (highlight) {
      color = const Color(0xFF0284C7);
    } else {
      color = const Color(0xFF4F46E5);
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: color),
          const SizedBox(width: 4),
          Text(
            label,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: Theme.of(context).colorScheme.onSurface,
            ),
          ),
        ],
      ),
    );
  }
}
