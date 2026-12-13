import 'dart:math' as math;
import 'package:flutter/material.dart';

enum ColorPickerModel {
  palette,
  hex,
  rgb,
  hsl,
  cmyk,
}

class FilamentColorPreset {
  final String name;
  final String hex;

  const FilamentColorPreset(this.name, this.hex);
}

class FilamentColorUtils {
  static const List<FilamentColorPreset> presets = [
    FilamentColorPreset('Preto', '#111827'),
    FilamentColorPreset('Branco', '#FFFFFF'),
    FilamentColorPreset('Cinza', '#9CA3AF'),
    FilamentColorPreset('Prata / Silk Silver', '#C0C0C0'),
    FilamentColorPreset('Vermelho', '#FF0000'),
    FilamentColorPreset('Vinho', '#7F1D1D'),
    FilamentColorPreset('Rosa', '#EC008C'),
    FilamentColorPreset('Rosa Bebê', '#F9A8D4'),
    FilamentColorPreset('Laranja', '#F97316'),
    FilamentColorPreset('Amarelo', '#FACC15'),
    FilamentColorPreset('Dourado / Silk Gold', '#D4AF37'),
    FilamentColorPreset('Bege', '#F5F5DC'),
    FilamentColorPreset('Marrom Café', '#8B4513'),
    FilamentColorPreset('Terracota', '#B45309'),
    FilamentColorPreset('Verde-Natal', '#15803D'),
    FilamentColorPreset('Verde-Limão', '#84CC16'),
    FilamentColorPreset('Ciano', '#06B6D4'),
    FilamentColorPreset('Azul-Claro', '#38BDF8'),
    FilamentColorPreset('Azul', '#2563EB'),
    FilamentColorPreset('Azul-Marinho', '#1E3A8A'),
    FilamentColorPreset('Roxo', '#7C3AED'),
    FilamentColorPreset('Lilás', '#C084FC'),
    FilamentColorPreset('Natural / Translúcido', '#E5E7EB'),
    FilamentColorPreset('Cobre / Bronze', '#B87333'),
  ];

  /// Converte string HEX (#RGB, #RRGGBB, RRGGBB ou #AARRGGBB) em Color.
  static Color? tryParseHex(String? raw) {
    if (raw == null) return null;
    var cleaned = raw.trim().replaceAll('#', '').toUpperCase();
    if (cleaned.length == 3) {
      cleaned = cleaned.split('').map((c) => '$c$c').join();
    }
    if (cleaned.length == 6) {
      final parsed = int.tryParse('FF$cleaned', radix: 16);
      if (parsed != null) return Color(parsed);
    } else if (cleaned.length == 8) {
      final parsed = int.tryParse(cleaned, radix: 16);
      if (parsed != null) return Color(parsed);
    }
    return null;
  }

  static Color parseHex(String? raw, {Color fallback = const Color(0xFF111827)}) {
    return tryParseHex(raw) ?? fallback;
  }

  /// Retorna o código HEX canônico no formato #RRGGBB em maiúsculas.
  static String toHex(Color color) {
    final r = (color.r * 255.0).round().clamp(0, 255);
    final g = (color.g * 255.0).round().clamp(0, 255);
    final b = (color.b * 255.0).round().clamp(0, 255);
    return '#'
        '${r.toRadixString(16).padLeft(2, '0')}'
        '${g.toRadixString(16).padLeft(2, '0')}'
        '${b.toRadixString(16).padLeft(2, '0')}'
        .toUpperCase();
  }

  static int redChannel(Color c) => (c.r * 255.0).round().clamp(0, 255);
  static int greenChannel(Color c) => (c.g * 255.0).round().clamp(0, 255);
  static int blueChannel(Color c) => (c.b * 255.0).round().clamp(0, 255);

  static Color fromRgb(int r, int g, int b) {
    return Color.fromARGB(
      255,
      r.clamp(0, 255),
      g.clamp(0, 255),
      b.clamp(0, 255),
    );
  }

  static ({int h, int s, int l}) toHsl(Color color) {
    final hsl = HSLColor.fromColor(color);
    return (
      h: hsl.hue.round().clamp(0, 360),
      s: (hsl.saturation * 100.0).round().clamp(0, 100),
      l: (hsl.lightness * 100.0).round().clamp(0, 100),
    );
  }

  static Color fromHsl(double h, double sPercent, double lPercent) {
    return HSLColor.fromAHSL(
      1.0,
      h.clamp(0.0, 360.0) % 360.0,
      (sPercent / 100.0).clamp(0.0, 1.0),
      (lPercent / 100.0).clamp(0.0, 1.0),
    ).toColor();
  }

  static ({int c, int m, int y, int k}) toCmyk(Color color) {
    final r = color.r.clamp(0.0, 1.0);
    final g = color.g.clamp(0.0, 1.0);
    final b = color.b.clamp(0.0, 1.0);
    final k = 1.0 - math.max(r, math.max(g, b));
    if (k >= 0.9999) {
      return (c: 0, m: 0, y: 0, k: 100);
    }
    final c = (1.0 - r - k) / (1.0 - k);
    final m = (1.0 - g - k) / (1.0 - k);
    final y = (1.0 - b - k) / (1.0 - k);
    return (
      c: (c * 100.0).round().clamp(0, 100),
      m: (m * 100.0).round().clamp(0, 100),
      y: (y * 100.0).round().clamp(0, 100),
      k: (k * 100.0).round().clamp(0, 100),
    );
  }

  static Color fromCmyk(
    double cPercent,
    double mPercent,
    double yPercent,
    double kPercent,
  ) {
    final c = (cPercent / 100.0).clamp(0.0, 1.0);
    final m = (mPercent / 100.0).clamp(0.0, 1.0);
    final y = (yPercent / 100.0).clamp(0.0, 1.0);
    final k = (kPercent / 100.0).clamp(0.0, 1.0);
    final r = (255.0 * (1.0 - c) * (1.0 - k)).round().clamp(0, 255);
    final g = (255.0 * (1.0 - m) * (1.0 - k)).round().clamp(0, 255);
    final b = (255.0 * (1.0 - y) * (1.0 - k)).round().clamp(0, 255);
    return Color.fromARGB(255, r, g, b);
  }

  /// Distância euclidiana RGB (0 = idêntica, ~441.67 = preto vs branco).
  static double rgbDistance(Color a, Color b) {
    final dr = redChannel(a) - redChannel(b);
    final dg = greenChannel(a) - greenChannel(b);
    final db = blueChannel(a) - blueChannel(b);
    return math.sqrt((dr * dr) + (dg * dg) + (db * db));
  }

  /// Verifica se dois materiais pertencem à mesma família (ex: "PLA" casa com "PLA MATTE", "PLA BASIC", "PLA+").
  static bool materialsMatch(String stockMaterial, String slicerMaterial) {
    final s = stockMaterial.trim().toLowerCase();
    final p = slicerMaterial.trim().toLowerCase();
    if (s.isEmpty || p.isEmpty) return false;
    if (s == p) return true;
    final sBase = s.split(RegExp(r'[\s\-_/]+')).first.replaceAll('+', '');
    final pBase = p.split(RegExp(r'[\s\-_/]+')).first.replaceAll('+', '');
    return sBase.isNotEmpty && sBase == pBase;
  }

  /// Retorna o nome da cor preset mais próxima, caso esteja perto o bastante.
  static String? nearestPresetName(Color color, {double maxDistance = 55.0}) {
    FilamentColorPreset? best;
    double bestDist = double.infinity;
    for (final preset in presets) {
      final d = rgbDistance(color, parseHex(preset.hex));
      if (d < bestDist) {
        bestDist = d;
        best = preset;
      }
    }
    return (best != null && bestDist <= maxDistance) ? best.name : null;
  }

  static String _normalizeText(String input) {
    return input
        .toLowerCase()
        .replaceAll(RegExp(r'[áàâãä]'), 'a')
        .replaceAll(RegExp(r'[éèêë]'), 'e')
        .replaceAll(RegExp(r'[íìîï]'), 'i')
        .replaceAll(RegExp(r'[óòôõö]'), 'o')
        .replaceAll(RegExp(r'[úùûü]'), 'u')
        .replaceAll('ç', 'c')
        .replaceAll(RegExp(r'[^a-z0-9]+'), ' ')
        .trim();
  }

  /// Seleciona automaticamente a impressora cadastrada que melhor corresponde ao modelo do G-code.
  static Map<String, dynamic>? matchPrinter(
    List<Map<String, dynamic>> printers,
    String? slicerPrinterModel,
  ) {
    if (printers.isEmpty || slicerPrinterModel == null || slicerPrinterModel.trim().isEmpty) {
      return null;
    }
    final target = _normalizeText(slicerPrinterModel);
    if (target.isEmpty) return null;

    // 1. Correspondência exata normalizada
    for (final imp in printers) {
      final nome = _normalizeText((imp['nome'] ?? '').toString());
      if (nome == target) return imp;
    }

    // 2. Melhor correspondência por contenção/tokens (prioriza nome mais específico, ex: "A1 Mini" vs "A1")
    Map<String, dynamic>? best;
    int bestScore = 0;
    final targetTokens = target.split(' ').where((t) => t.isNotEmpty).toSet();

    for (final imp in printers) {
      final nome = _normalizeText((imp['nome'] ?? '').toString());
      if (nome.isEmpty) continue;
      final impTokens = nome.split(' ').where((t) => t.isNotEmpty).toSet();
      final common = targetTokens.intersection(impTokens).length;
      if (common == 0) continue;

      int score = common * 10;
      if (target.contains(nome) || nome.contains(target)) {
        score += 20 + nome.length;
      }
      // Penaliza se a impressora cadastrada tem palavras extras que não estão no modelo do fatiador (ex: "mini")
      final extraTokens = impTokens.difference(targetTokens).length;
      score -= extraTokens * 8;

      if (score > bestScore) {
        bestScore = score;
        best = imp;
      }
    }

    return bestScore >= 15 ? best : null;
  }

  /// Faz o casamento inteligente de um slot importado do fatiador (material, cor HEX, marca e perfil)
  /// com os carreteis cadastrados no estoque.
  static ({Map<String, dynamic>? filament, bool colorMatched}) matchStockFilament(
    List<Map<String, dynamic>> stock,
    String slicerMaterial,
    String slicerHex, {
    String? slicerVendor,
    String? slicerProfileName,
    double? slicerCostPerKg,
    double maxRgbDistance = 75.0,
  }) {
    if (stock.isEmpty) return (filament: null, colorMatched: false);

    final targetColor = tryParseHex(slicerHex);
    final normalizedTargetHex = targetColor != null ? toHex(targetColor) : '';
    final targetIsDark = targetColor != null && targetColor.computeLuminance() < 0.08;

    bool isDefaultUnsetColor(String hex) => hex == '#111827' && !targetIsDark;

    // 1. Casamento exato: família do material + HEX idêntico
    if (normalizedTargetHex.isNotEmpty) {
      for (final f in stock) {
        final fMat = (f['material'] ?? '').toString();
        final fColor = tryParseHex(f['corHex']?.toString());
        if (fColor == null) continue;
        final fHex = toHex(fColor);
        if (isDefaultUnsetColor(fHex)) continue;
        if (materialsMatch(fMat, slicerMaterial) && fHex == normalizedTargetHex) {
          return (filament: f, colorMatched: true);
        }
      }
    }

    // 2. Casamento por nome do perfil / fabricante do fatiador (ex: "ELEGOO PLA Matte BRANCO - 115,46")
    final profileNorm = _normalizeText(
      '${slicerProfileName ?? ''} ${slicerVendor ?? ''}',
    );
    if (profileNorm.isNotEmpty) {
      final profileTokens = profileNorm.split(' ').where((t) => t.length >= 2).toSet();
      Map<String, dynamic>? bestProfileMatch;
      int bestScore = 0;

      for (final f in stock) {
        final fMat = (f['material'] ?? '').toString();
        if (!materialsMatch(fMat, slicerMaterial)) continue;

        final corNorm = _normalizeText((f['corNome'] ?? '').toString());
        final marcaNorm = _normalizeText((f['marca'] ?? '').toString());
        final matNorm = _normalizeText(fMat);
        if (corNorm.isEmpty) continue;

        final corTokens = corNorm.split(' ').where((t) => t.length >= 3).toList();
        final corExactHit = profileNorm.contains(corNorm);
        final corTokenHit = corTokens.isNotEmpty &&
            corTokens.any((t) => profileTokens.contains(t));
        if (!corExactHit && !corTokenHit) continue;

        int score = corExactHit ? 5 : 3;
        if (marcaNorm.isNotEmpty &&
            (profileNorm.contains(marcaNorm) || profileTokens.contains(marcaNorm))) {
          score += 3;
        }
        // Bônus se subtipo do material também bate (ex: matte, basic, silk)
        final matSubTokens = matNorm.split(' ').skip(1).where((t) => t.length >= 2);
        for (final sub in matSubTokens) {
          if (profileTokens.contains(sub)) score += 2;
        }

        if (score > bestScore) {
          bestScore = score;
          bestProfileMatch = f;
        }
      }

      if (bestProfileMatch != null && bestScore >= 3) {
        return (filament: bestProfileMatch, colorMatched: true);
      }
    }

    // 3. Casamento aproximado: família do material + cor RGB mais próxima dentro do limiar
    if (targetColor != null) {
      Map<String, dynamic>? closest;
      double closestDist = double.infinity;
      for (final f in stock) {
        final fMat = (f['material'] ?? '').toString();
        final fColor = tryParseHex(f['corHex']?.toString());
        if (fColor == null || !materialsMatch(fMat, slicerMaterial)) continue;
        if (isDefaultUnsetColor(toHex(fColor))) continue;
        final d = rgbDistance(targetColor, fColor);
        if (d <= maxRgbDistance && d < closestDist) {
          closestDist = d;
          closest = f;
        }
      }
      if (closest != null) {
        return (filament: closest, colorMatched: true);
      }
    }

    // 4. HEX idêntico independente do subtipo de material
    if (normalizedTargetHex.isNotEmpty) {
      for (final f in stock) {
        final fColor = tryParseHex(f['corHex']?.toString());
        if (fColor == null) continue;
        final fHex = toHex(fColor);
        if (isDefaultUnsetColor(fHex)) continue;
        if (fHex == normalizedTargetHex) {
          return (filament: f, colorMatched: true);
        }
      }
    }

    // 5. Se o fatiador informou o preço real (filament_cost) e nenhum carretel do estoque casou,
    // retorna null para que a precificação use automaticamente o preço/kg do próprio fatiador.
    if (slicerCostPerKg != null && slicerCostPerKg > 0) {
      return (filament: null, colorMatched: false);
    }

    // 6. Fallback por família de material
    for (final f in stock) {
      final fMat = (f['material'] ?? '').toString();
      if (materialsMatch(fMat, slicerMaterial)) {
        return (filament: f, colorMatched: false);
      }
    }

    // 7. Último fallback: primeiro carretel do estoque
    return (filament: stock.first, colorMatched: false);
  }
}

/// Indicador visual reutilizável da cor do filamento (funciona bem inclusive para branco/cores claras).
class FilamentColorDot extends StatelessWidget {
  final String? hex;
  final double size;

  const FilamentColorDot({
    super.key,
    required this.hex,
    this.size = 22,
  });

  @override
  Widget build(BuildContext context) {
    final color = FilamentColorUtils.parseHex(hex);
    final isLight = color.computeLuminance() > 0.72;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: color,
        shape: BoxShape.circle,
        border: Border.all(
          color: isLight ? const Color(0xFF94A3B8) : Colors.black.withValues(alpha: 0.25),
          width: 1.5,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.08),
            blurRadius: 3,
            offset: const Offset(0, 1),
          ),
        ],
      ),
    );
  }
}

/// Campo interativo compacto para formulários de cadastro/edição de filamento.
/// Não utiliza TextFormField para manter compatibilidade com formulários existentes.
class FilamentColorField extends StatelessWidget {
  final String selectedHex;
  final ValueChanged<String> onColorChanged;
  final ValueChanged<String>? onSuggestedName;

  const FilamentColorField({
    super.key,
    required this.selectedHex,
    required this.onColorChanged,
    this.onSuggestedName,
  });

  @override
  Widget build(BuildContext context) {
    final color = FilamentColorUtils.parseHex(selectedHex);
    final hexLabel = FilamentColorUtils.toHex(color);
    final r = FilamentColorUtils.redChannel(color);
    final g = FilamentColorUtils.greenChannel(color);
    final b = FilamentColorUtils.blueChannel(color);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InkWell(
          key: const Key('btn_abrir_paleta_cor'),
          borderRadius: BorderRadius.circular(12),
          onTap: () async {
            final result = await showFilamentColorPickerDialog(
              context,
              initialHex: hexLabel,
            );
            if (result != null) {
              onColorChanged(result.hex);
              if (result.suggestedName != null && onSuggestedName != null) {
                onSuggestedName!(result.suggestedName!);
              }
            }
          },
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: isDark
                  ? Theme.of(context).colorScheme.surfaceContainerHighest.withValues(alpha: 0.4)
                  : (Theme.of(context).inputDecorationTheme.fillColor ?? const Color(0xFFEAE0D0)),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: Theme.of(context).dividerColor),
            ),
            child: Row(
              children: [
                FilamentColorDot(hex: hexLabel, size: 28),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Cor do Filamento (Paleta / HEX / RGB / HSL / CMYK)',
                        style: TextStyle(fontSize: 11, color: Color(0xFF64748B)),
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '$hexLabel  •  RGB($r, $g, $b)',
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 13,
                        ),
                      ),
                    ],
                  ),
                ),
                const Icon(Icons.palette_rounded, color: Color(0xFF4F46E5), size: 20),
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: FilamentColorUtils.presets.take(12).map((preset) {
            final isSelected = preset.hex.toUpperCase() == hexLabel;
            final presetColor = FilamentColorUtils.parseHex(preset.hex);
            final checkColor = presetColor.computeLuminance() > 0.55
                ? const Color(0xFF0F172A)
                : Colors.white;
            return Tooltip(
              message: '${preset.name} (${preset.hex})',
              child: InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: () {
                  onColorChanged(preset.hex);
                  onSuggestedName?.call(preset.name);
                },
                child: Container(
                  width: 24,
                  height: 24,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: presetColor,
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: isSelected
                          ? const Color(0xFF4F46E5)
                          : (presetColor.computeLuminance() > 0.72
                              ? const Color(0xFF94A3B8)
                              : Colors.black.withValues(alpha: 0.25)),
                      width: isSelected ? 2.4 : 1.2,
                    ),
                  ),
                  child: isSelected
                      ? Icon(Icons.check_rounded, size: 13, color: checkColor)
                      : null,
                ),
              ),
            );
          }).toList(),
        ),
      ],
    );
  }
}

class FilamentColorPickerResult {
  final String hex;
  final String? suggestedName;

  const FilamentColorPickerResult({
    required this.hex,
    this.suggestedName,
  });
}

/// Abre o diálogo completo de seleção de cor com:
/// - Quadrado visual HSV + barra de matiz (Hue)
/// - Modelos selecionáveis: Paleta, HEX, RGB, HSL e CMYK
Future<FilamentColorPickerResult?> showFilamentColorPickerDialog(
  BuildContext context, {
  required String initialHex,
}) {
  return showDialog<FilamentColorPickerResult>(
    context: context,
    builder: (ctx) => _FilamentColorPickerDialog(initialHex: initialHex),
  );
}

class _FilamentColorPickerDialog extends StatefulWidget {
  final String initialHex;

  const _FilamentColorPickerDialog({required this.initialHex});

  @override
  State<_FilamentColorPickerDialog> createState() => _FilamentColorPickerDialogState();
}

class _FilamentColorPickerDialogState extends State<_FilamentColorPickerDialog> {
  late HSVColor _hsv;
  ColorPickerModel _model = ColorPickerModel.palette;
  String? _selectedPresetName;

  late final TextEditingController _hexCtrl;
  late final TextEditingController _rCtrl;
  late final TextEditingController _gCtrl;
  late final TextEditingController _bCtrl;
  late final TextEditingController _hCtrl;
  late final TextEditingController _sCtrl;
  late final TextEditingController _lCtrl;
  late final TextEditingController _cCtrl;
  late final TextEditingController _mCtrl;
  late final TextEditingController _yCtrl;
  late final TextEditingController _kCtrl;

  @override
  void initState() {
    super.initState();
    final initial = FilamentColorUtils.parseHex(widget.initialHex);
    _hsv = HSVColor.fromColor(initial);
    _selectedPresetName = FilamentColorUtils.nearestPresetName(initial, maxDistance: 8);

    _hexCtrl = TextEditingController();
    _rCtrl = TextEditingController();
    _gCtrl = TextEditingController();
    _bCtrl = TextEditingController();
    _hCtrl = TextEditingController();
    _sCtrl = TextEditingController();
    _lCtrl = TextEditingController();
    _cCtrl = TextEditingController();
    _mCtrl = TextEditingController();
    _yCtrl = TextEditingController();
    _kCtrl = TextEditingController();

    _syncAllControllers(initial);
  }

  @override
  void dispose() {
    _hexCtrl.dispose();
    _rCtrl.dispose();
    _gCtrl.dispose();
    _bCtrl.dispose();
    _hCtrl.dispose();
    _sCtrl.dispose();
    _lCtrl.dispose();
    _cCtrl.dispose();
    _mCtrl.dispose();
    _yCtrl.dispose();
    _kCtrl.dispose();
    super.dispose();
  }

  Color get _currentColor => _hsv.toColor();

  void _syncAllControllers(Color color, {ColorPickerModel? skipModel}) {
    if (skipModel != ColorPickerModel.hex) {
      _hexCtrl.text = FilamentColorUtils.toHex(color);
    }
    if (skipModel != ColorPickerModel.rgb) {
      _rCtrl.text = FilamentColorUtils.redChannel(color).toString();
      _gCtrl.text = FilamentColorUtils.greenChannel(color).toString();
      _bCtrl.text = FilamentColorUtils.blueChannel(color).toString();
    }
    if (skipModel != ColorPickerModel.hsl) {
      final hsl = FilamentColorUtils.toHsl(color);
      _hCtrl.text = hsl.h.toString();
      _sCtrl.text = hsl.s.toString();
      _lCtrl.text = hsl.l.toString();
    }
    if (skipModel != ColorPickerModel.cmyk) {
      final cmyk = FilamentColorUtils.toCmyk(color);
      _cCtrl.text = cmyk.c.toString();
      _mCtrl.text = cmyk.m.toString();
      _yCtrl.text = cmyk.y.toString();
      _kCtrl.text = cmyk.k.toString();
    }
  }

  void _updateFromColor(
    Color color, {
    ColorPickerModel? skipModel,
    String? presetName,
  }) {
    setState(() {
      _hsv = HSVColor.fromColor(color);
      _selectedPresetName = presetName ?? FilamentColorUtils.nearestPresetName(color, maxDistance: 12);
      _syncAllControllers(color, skipModel: skipModel);
    });
  }

  void _updateFromHsv(HSVColor hsv) {
    final color = hsv.toColor();
    setState(() {
      _hsv = hsv;
      _selectedPresetName = FilamentColorUtils.nearestPresetName(color, maxDistance: 12);
      _syncAllControllers(color);
    });
  }

  void _applyRgbFromText() {
    final r = int.tryParse(_rCtrl.text.trim());
    final g = int.tryParse(_gCtrl.text.trim());
    final b = int.tryParse(_bCtrl.text.trim());
    if (r == null || g == null || b == null) return;
    _updateFromColor(
      FilamentColorUtils.fromRgb(r, g, b),
      skipModel: ColorPickerModel.rgb,
    );
  }

  void _applyHslFromText() {
    final h = double.tryParse(_hCtrl.text.trim().replaceAll(',', '.'));
    final s = double.tryParse(_sCtrl.text.trim().replaceAll(',', '.'));
    final l = double.tryParse(_lCtrl.text.trim().replaceAll(',', '.'));
    if (h == null || s == null || l == null) return;
    _updateFromColor(
      FilamentColorUtils.fromHsl(h, s, l),
      skipModel: ColorPickerModel.hsl,
    );
  }

  void _applyCmykFromText() {
    final c = double.tryParse(_cCtrl.text.trim().replaceAll(',', '.'));
    final m = double.tryParse(_mCtrl.text.trim().replaceAll(',', '.'));
    final y = double.tryParse(_yCtrl.text.trim().replaceAll(',', '.'));
    final k = double.tryParse(_kCtrl.text.trim().replaceAll(',', '.'));
    if (c == null || m == null || y == null || k == null) return;
    _updateFromColor(
      FilamentColorUtils.fromCmyk(c, m, y, k),
      skipModel: ColorPickerModel.cmyk,
    );
  }

  @override
  Widget build(BuildContext context) {
    final color = _currentColor;
    final hex = FilamentColorUtils.toHex(color);
    final r = FilamentColorUtils.redChannel(color);
    final g = FilamentColorUtils.greenChannel(color);
    final b = FilamentColorUtils.blueChannel(color);
    final hsl = FilamentColorUtils.toHsl(color);
    final cmyk = FilamentColorUtils.toCmyk(color);
    final previewTextColor =
        color.computeLuminance() > 0.55 ? const Color(0xFF0F172A) : Colors.white;

    return AlertDialog(
      title: const Row(
        children: [
          Icon(Icons.palette_rounded, color: Color(0xFF4F46E5)),
          SizedBox(width: 8),
          Expanded(child: Text('Selecionar Cor do Filamento')),
        ],
      ),
      content: SizedBox(
        width: 380,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // PREVIEW DA COR ATUAL
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                decoration: BoxDecoration(
                  color: color,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: color.computeLuminance() > 0.72
                        ? const Color(0xFF94A3B8)
                        : Colors.black.withValues(alpha: 0.2),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          hex,
                          style: TextStyle(
                            color: previewTextColor,
                            fontWeight: FontWeight.w900,
                            fontSize: 18,
                          ),
                        ),
                        if (_selectedPresetName != null)
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                            decoration: BoxDecoration(
                              color: previewTextColor.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Text(
                              _selectedPresetName!,
                              style: TextStyle(
                                color: previewTextColor,
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'RGB($r, $g, $b)  •  HSL(${hsl.h}°, ${hsl.s}%, ${hsl.l}%)',
                      style: TextStyle(
                        color: previewTextColor.withValues(alpha: 0.85),
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),

              // SELETOR VISUAL 2D (SATURAÇÃO / BRILHO) + BARRA HUE
              _SvColorBox(
                hsv: _hsv,
                onChanged: _updateFromHsv,
              ),
              const SizedBox(height: 10),
              _HueSliderBar(
                hue: _hsv.hue,
                onChanged: (hue) => _updateFromHsv(_hsv.withHue(hue)),
              ),
              const SizedBox(height: 12),

              // SELETOR DE MODELO DE COR
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  _ModelTabChip(
                    key: const Key('color_model_palette'),
                    label: 'Paleta',
                    selected: _model == ColorPickerModel.palette,
                    onTap: () => setState(() => _model = ColorPickerModel.palette),
                  ),
                  _ModelTabChip(
                    key: const Key('color_model_hex'),
                    label: 'HEX',
                    selected: _model == ColorPickerModel.hex,
                    onTap: () => setState(() => _model = ColorPickerModel.hex),
                  ),
                  _ModelTabChip(
                    key: const Key('color_model_rgb'),
                    label: 'RGB',
                    selected: _model == ColorPickerModel.rgb,
                    onTap: () => setState(() => _model = ColorPickerModel.rgb),
                  ),
                  _ModelTabChip(
                    key: const Key('color_model_hsl'),
                    label: 'HSL',
                    selected: _model == ColorPickerModel.hsl,
                    onTap: () => setState(() => _model = ColorPickerModel.hsl),
                  ),
                  _ModelTabChip(
                    key: const Key('color_model_cmyk'),
                    label: 'CMYK',
                    selected: _model == ColorPickerModel.cmyk,
                    onTap: () => setState(() => _model = ColorPickerModel.cmyk),
                  ),
                ],
              ),
              const SizedBox(height: 12),

              // CONTEÚDO DO MODELO SELECIONADO
              if (_model == ColorPickerModel.palette)
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: FilamentColorUtils.presets.map((preset) {
                    final presetColor = FilamentColorUtils.parseHex(preset.hex);
                    final isSelected = preset.hex.toUpperCase() == hex;
                    final checkColor = presetColor.computeLuminance() > 0.55
                        ? const Color(0xFF0F172A)
                        : Colors.white;
                    return Tooltip(
                      message: '${preset.name} (${preset.hex})',
                      child: InkWell(
                        key: Key('preset_${preset.hex}'),
                        borderRadius: BorderRadius.circular(18),
                        onTap: () => _updateFromColor(
                          presetColor,
                          presetName: preset.name,
                        ),
                        child: Container(
                          width: 34,
                          height: 34,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: presetColor,
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: isSelected
                                  ? const Color(0xFF4F46E5)
                                  : (presetColor.computeLuminance() > 0.72
                                      ? const Color(0xFF94A3B8)
                                      : Colors.black.withValues(alpha: 0.2)),
                              width: isSelected ? 2.6 : 1.2,
                            ),
                          ),
                          child: isSelected
                              ? Icon(Icons.check_rounded, size: 17, color: checkColor)
                              : null,
                        ),
                      ),
                    );
                  }).toList(),
                )
              else if (_model == ColorPickerModel.hex)
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TextField(
                      key: const Key('input_color_hex'),
                      controller: _hexCtrl,
                      textCapitalization: TextCapitalization.characters,
                      decoration: const InputDecoration(
                        labelText: 'Código HEX (ex: #FF0000 ou #F5F5DC)',
                        hintText: '#FFFFFF',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                      onChanged: (raw) {
                        final parsed = FilamentColorUtils.tryParseHex(raw);
                        if (parsed != null) {
                          _updateFromColor(parsed, skipModel: ColorPickerModel.hex);
                        }
                      },
                    ),
                    const SizedBox(height: 6),
                    const Text(
                      'Dica: você pode colar o código HEX exatamente como aparece no Bambu Studio / OrcaSlicer.',
                      style: TextStyle(fontSize: 11, color: Color(0xFF64748B)),
                    ),
                  ],
                )
              else if (_model == ColorPickerModel.rgb)
                Column(
                  children: [
                    _ChannelSliderRow(
                      inputKey: const Key('input_color_r'),
                      label: 'R',
                      value: r.toDouble(),
                      max: 255,
                      color: const Color(0xFFEF4444),
                      controller: _rCtrl,
                      onSliderChanged: (v) => _updateFromColor(
                        FilamentColorUtils.fromRgb(v.round(), g, b),
                      ),
                      onTextChanged: _applyRgbFromText,
                    ),
                    _ChannelSliderRow(
                      inputKey: const Key('input_color_g'),
                      label: 'G',
                      value: g.toDouble(),
                      max: 255,
                      color: const Color(0xFF22C55E),
                      controller: _gCtrl,
                      onSliderChanged: (v) => _updateFromColor(
                        FilamentColorUtils.fromRgb(r, v.round(), b),
                      ),
                      onTextChanged: _applyRgbFromText,
                    ),
                    _ChannelSliderRow(
                      inputKey: const Key('input_color_b'),
                      label: 'B',
                      value: b.toDouble(),
                      max: 255,
                      color: const Color(0xFF3B82F6),
                      controller: _bCtrl,
                      onSliderChanged: (v) => _updateFromColor(
                        FilamentColorUtils.fromRgb(r, g, v.round()),
                      ),
                      onTextChanged: _applyRgbFromText,
                    ),
                  ],
                )
              else if (_model == ColorPickerModel.hsl)
                Column(
                  children: [
                    _ChannelSliderRow(
                      inputKey: const Key('input_color_h'),
                      label: 'H°',
                      value: hsl.h.toDouble(),
                      max: 360,
                      color: const Color(0xFF8B5CF6),
                      controller: _hCtrl,
                      onSliderChanged: (v) => _updateFromColor(
                        FilamentColorUtils.fromHsl(v, hsl.s.toDouble(), hsl.l.toDouble()),
                      ),
                      onTextChanged: _applyHslFromText,
                    ),
                    _ChannelSliderRow(
                      inputKey: const Key('input_color_s'),
                      label: 'S%',
                      value: hsl.s.toDouble(),
                      max: 100,
                      color: const Color(0xFF06B6D4),
                      controller: _sCtrl,
                      onSliderChanged: (v) => _updateFromColor(
                        FilamentColorUtils.fromHsl(hsl.h.toDouble(), v, hsl.l.toDouble()),
                      ),
                      onTextChanged: _applyHslFromText,
                    ),
                    _ChannelSliderRow(
                      inputKey: const Key('input_color_l'),
                      label: 'L%',
                      value: hsl.l.toDouble(),
                      max: 100,
                      color: const Color(0xFFF59E0B),
                      controller: _lCtrl,
                      onSliderChanged: (v) => _updateFromColor(
                        FilamentColorUtils.fromHsl(hsl.h.toDouble(), hsl.s.toDouble(), v),
                      ),
                      onTextChanged: _applyHslFromText,
                    ),
                  ],
                )
              else
                Column(
                  children: [
                    _ChannelSliderRow(
                      inputKey: const Key('input_color_c'),
                      label: 'C%',
                      value: cmyk.c.toDouble(),
                      max: 100,
                      color: const Color(0xFF06B6D4),
                      controller: _cCtrl,
                      onSliderChanged: (v) => _updateFromColor(
                        FilamentColorUtils.fromCmyk(
                          v,
                          cmyk.m.toDouble(),
                          cmyk.y.toDouble(),
                          cmyk.k.toDouble(),
                        ),
                      ),
                      onTextChanged: _applyCmykFromText,
                    ),
                    _ChannelSliderRow(
                      inputKey: const Key('input_color_m'),
                      label: 'M%',
                      value: cmyk.m.toDouble(),
                      max: 100,
                      color: const Color(0xFFEC4899),
                      controller: _mCtrl,
                      onSliderChanged: (v) => _updateFromColor(
                        FilamentColorUtils.fromCmyk(
                          cmyk.c.toDouble(),
                          v,
                          cmyk.y.toDouble(),
                          cmyk.k.toDouble(),
                        ),
                      ),
                      onTextChanged: _applyCmykFromText,
                    ),
                    _ChannelSliderRow(
                      inputKey: const Key('input_color_y'),
                      label: 'Y%',
                      value: cmyk.y.toDouble(),
                      max: 100,
                      color: const Color(0xFFEAB308),
                      controller: _yCtrl,
                      onSliderChanged: (v) => _updateFromColor(
                        FilamentColorUtils.fromCmyk(
                          cmyk.c.toDouble(),
                          cmyk.m.toDouble(),
                          v,
                          cmyk.k.toDouble(),
                        ),
                      ),
                      onTextChanged: _applyCmykFromText,
                    ),
                    _ChannelSliderRow(
                      inputKey: const Key('input_color_k'),
                      label: 'K%',
                      value: cmyk.k.toDouble(),
                      max: 100,
                      color: const Color(0xFF334155),
                      controller: _kCtrl,
                      onSliderChanged: (v) => _updateFromColor(
                        FilamentColorUtils.fromCmyk(
                          cmyk.c.toDouble(),
                          cmyk.m.toDouble(),
                          cmyk.y.toDouble(),
                          v,
                        ),
                      ),
                      onTextChanged: _applyCmykFromText,
                    ),
                  ],
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancelar'),
        ),
        ElevatedButton.icon(
          key: const Key('btn_confirmar_cor'),
          onPressed: () {
            Navigator.pop(
              context,
              FilamentColorPickerResult(
                hex: hex,
                suggestedName: _selectedPresetName,
              ),
            );
          },
          icon: const Icon(Icons.check_rounded, size: 18),
          label: const Text('Aplicar Cor'),
          style: ElevatedButton.styleFrom(
            backgroundColor: const Color(0xFF4F46E5),
            foregroundColor: Colors.white,
          ),
        ),
      ],
    );
  }
}

class _ModelTabChip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _ModelTabChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
        decoration: BoxDecoration(
          color: selected
              ? const Color(0xFF4F46E5)
              : Theme.of(context).colorScheme.surfaceContainerHighest.withValues(alpha: 0.55),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: selected ? const Color(0xFF4F46E5) : Theme.of(context).dividerColor,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: selected ? Colors.white : Theme.of(context).colorScheme.onSurface,
          ),
        ),
      ),
    );
  }
}

class _ChannelSliderRow extends StatelessWidget {
  final Key? inputKey;
  final String label;
  final double value;
  final double max;
  final Color color;
  final TextEditingController controller;
  final ValueChanged<double> onSliderChanged;
  final VoidCallback onTextChanged;

  const _ChannelSliderRow({
    this.inputKey,
    required this.label,
    required this.value,
    required this.max,
    required this.color,
    required this.controller,
    required this.onSliderChanged,
    required this.onTextChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        SizedBox(
          width: 28,
          child: Text(
            label,
            style: TextStyle(
              fontWeight: FontWeight.w800,
              fontSize: 12,
              color: color,
            ),
          ),
        ),
        Expanded(
          child: Slider(
            value: value.clamp(0.0, max).toDouble(),
            min: 0,
            max: max,
            activeColor: color,
            onChanged: onSliderChanged,
          ),
        ),
        SizedBox(
          width: 56,
          child: TextField(
            key: inputKey,
            controller: controller,
            keyboardType: TextInputType.number,
            textAlign: TextAlign.right,
            style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
            decoration: const InputDecoration(
              isDense: true,
              contentPadding: EdgeInsets.symmetric(horizontal: 6, vertical: 6),
              border: OutlineInputBorder(),
            ),
            onChanged: (_) => onTextChanged(),
          ),
        ),
      ],
    );
  }
}

class _SvColorBox extends StatelessWidget {
  final HSVColor hsv;
  final ValueChanged<HSVColor> onChanged;

  const _SvColorBox({
    required this.hsv,
    required this.onChanged,
  });

  void _handlePosition(BuildContext context, Offset localPos) {
    final renderBox = context.findRenderObject() as RenderBox?;
    if (renderBox == null || renderBox.size.width <= 0 || renderBox.size.height <= 0) return;
    final s = (localPos.dx / renderBox.size.width).clamp(0.0, 1.0);
    final v = (1.0 - (localPos.dy / renderBox.size.height)).clamp(0.0, 1.0);
    onChanged(hsv.withSaturation(s).withValue(v));
  }

  @override
  Widget build(BuildContext context) {
    final hueColor = HSVColor.fromAHSV(1.0, hsv.hue, 1.0, 1.0).toColor();
    final alignX = (hsv.saturation * 2.0 - 1.0).clamp(-1.0, 1.0);
    final alignY = ((1.0 - hsv.value) * 2.0 - 1.0).clamp(-1.0, 1.0);

    return GestureDetector(
      onPanDown: (d) => _handlePosition(context, d.localPosition),
      onPanUpdate: (d) => _handlePosition(context, d.localPosition),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: SizedBox(
          width: double.infinity,
          height: 110,
          child: Stack(
            children: [
              Container(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [Colors.white, hueColor],
                  ),
                ),
              ),
              Container(
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Colors.transparent, Colors.black],
                  ),
                ),
              ),
              Align(
                alignment: Alignment(alignX, alignY),
                child: Container(
                  width: 18,
                  height: 18,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: hsv.toColor(),
                    border: Border.all(color: Colors.white, width: 2.5),
                    boxShadow: const [
                      BoxShadow(color: Colors.black54, blurRadius: 4),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _HueSliderBar extends StatelessWidget {
  final double hue;
  final ValueChanged<double> onChanged;

  const _HueSliderBar({
    required this.hue,
    required this.onChanged,
  });

  void _handlePosition(BuildContext context, Offset localPos) {
    final renderBox = context.findRenderObject() as RenderBox?;
    if (renderBox == null || renderBox.size.width <= 0) return;
    final nextHue = ((localPos.dx / renderBox.size.width).clamp(0.0, 1.0)) * 360.0;
    onChanged(nextHue >= 360.0 ? 359.9 : nextHue);
  }

  @override
  Widget build(BuildContext context) {
    final alignX = ((hue / 360.0) * 2.0 - 1.0).clamp(-1.0, 1.0);
    return GestureDetector(
      onPanDown: (d) => _handlePosition(context, d.localPosition),
      onPanUpdate: (d) => _handlePosition(context, d.localPosition),
      child: SizedBox(
        height: 24,
        width: double.infinity,
        child: Stack(
          alignment: Alignment.centerLeft,
          children: [
            Container(
              height: 14,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(8),
                gradient: const LinearGradient(
                  colors: [
                    Color(0xFFFF0000),
                    Color(0xFFFFFF00),
                    Color(0xFF00FF00),
                    Color(0xFF00FFFF),
                    Color(0xFF0000FF),
                    Color(0xFFFF00FF),
                    Color(0xFFFF0000),
                  ],
                ),
              ),
            ),
            Align(
              alignment: Alignment(alignX, 0),
              child: Container(
                width: 20,
                height: 20,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: HSVColor.fromAHSV(1.0, hue, 1.0, 1.0).toColor(),
                  border: Border.all(color: Colors.white, width: 2.5),
                  boxShadow: const [
                    BoxShadow(color: Colors.black38, blurRadius: 3),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
