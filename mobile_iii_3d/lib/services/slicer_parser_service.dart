import 'dart:convert';
import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart';
import 'package:xml/xml.dart';

class ParsedFilamentSlot {
  final int slotIndex;
  final String material;
  final String colorHex;
  final double weightGrams;

  ParsedFilamentSlot({
    required this.slotIndex,
    required this.material,
    required this.colorHex,
    required this.weightGrams,
  });

  Map<String, dynamic> toMap() {
    return {
      'slotIndex': slotIndex,
      'material': material,
      'colorHex': colorHex,
      'weightGrams': weightGrams,
    };
  }
}

class SlicerParseResult {
  final String fileName;
  final int totalTimeMinutes;
  final double totalWeightGrams;
  final double purgeWeightGrams;
  final int filamentChanges;
  final bool timeIncludesChanges;
  final List<ParsedFilamentSlot> filaments;
  final Uint8List? thumbnailBytes;

  SlicerParseResult({
    required this.fileName,
    required this.totalTimeMinutes,
    required this.totalWeightGrams,
    required this.purgeWeightGrams,
    required this.filamentChanges,
    this.timeIncludesChanges = false,
    required this.filaments,
    this.thumbnailBytes,
  });
}

class SlicerParserService {
  /// Faz o parse nativo de arquivos .3mf (Bambu Studio, OrcaSlicer, PrusaSlicer)
  static SlicerParseResult parse3mfBytes(Uint8List bytes, String fileName) {
    try {
      final archive = ZipDecoder().decodeBytes(bytes);

      int totalTimeMinutes = 0;
      double totalWeightGrams = 0.0;
      double purgeWeightGrams = 0.0;
      int filamentChanges = 0;
      final List<ParsedFilamentSlot> filaments = [];
      Uint8List? thumbnailBytes;

      // 1. Procurar miniaturas (Thumbnails)
      for (final file in archive.files) {
        final lowerName = file.name.toLowerCase();
        if (lowerName.endsWith('thumbnail.png') ||
            lowerName.contains('plate_') && lowerName.endsWith('.png')) {
          thumbnailBytes = file.content;
          break;
        }
      }

      // 2. Procurar slice_info.config (Bambu Studio / OrcaSlicer)
      ArchiveFile? sliceInfoFile;
      for (final file in archive.files) {
        if (file.name.endsWith('slice_info.config')) {
          sliceInfoFile = file;
          break;
        }
      }

      if (sliceInfoFile != null) {
        final content = utf8.decode(sliceInfoFile.content as List<int>, allowMalformed: true);
        final parsedXml = _parseXmlOrConfig(content);

        totalTimeMinutes = parsedXml['timeMinutes'] ?? 0;
        totalWeightGrams = parsedXml['totalWeightGrams'] ?? 0.0;
        purgeWeightGrams = parsedXml['purgeWeightGrams'] ?? 0.0;
        filamentChanges = parsedXml['filamentChanges'] ?? 0;

        final rawFilaments = parsedXml['filaments'] as List<ParsedFilamentSlot>? ?? [];
        filaments.addAll(rawFilaments);
      }

      // Se não encontrou dados estruturados no XML, busca em arquivos de configuração alternativos
      if (filaments.isEmpty) {
        for (final file in archive.files) {
          if (file.name.endsWith('.gcode') || file.name.endsWith('gcode.txt')) {
            final content = utf8.decode(file.content as List<int>, allowMalformed: true);
            final gcodeResult = parseGcodeString(content, fileName);
            if (gcodeResult.totalTimeMinutes > 0 || gcodeResult.totalWeightGrams > 0) {
              return SlicerParseResult(
                fileName: fileName,
                totalTimeMinutes: gcodeResult.totalTimeMinutes,
                totalWeightGrams: gcodeResult.totalWeightGrams,
                purgeWeightGrams: gcodeResult.purgeWeightGrams,
                filamentChanges: gcodeResult.filamentChanges,
                filaments: gcodeResult.filaments,
                thumbnailBytes: thumbnailBytes ?? gcodeResult.thumbnailBytes,
              );
            }
          }
        }
      }

      // Se ainda estiver zerado, cria pelo menos um slot padrão com o peso total
      if (filaments.isEmpty && totalWeightGrams > 0) {
        filaments.add(ParsedFilamentSlot(
          slotIndex: 1,
          material: 'PLA',
          colorHex: '#111827',
          weightGrams: totalWeightGrams,
        ));
      }

      return SlicerParseResult(
        fileName: fileName,
        totalTimeMinutes: totalTimeMinutes,
        totalWeightGrams: totalWeightGrams,
        purgeWeightGrams: purgeWeightGrams,
        filamentChanges: filamentChanges,
        filaments: filaments,
        thumbnailBytes: thumbnailBytes,
      );
    } catch (e) {
      debugPrint('Erro ao fazer parse do .3mf: $e');
      return SlicerParseResult(
        fileName: fileName,
        totalTimeMinutes: 0,
        totalWeightGrams: 0,
        purgeWeightGrams: 0,
        filamentChanges: 0,
        filaments: [],
      );
    }
  }

  /// Faz o parse de arquivo GCODE por Regex (Bambu Studio, OrcaSlicer, PrusaSlicer, Cura)
  static SlicerParseResult parseGcodeString(String content, String fileName) {
    int totalTimeMinutes = 0;
    double totalWeightGrams = 0.0;
    double purgeWeightGrams = 0.0;
    int filamentChanges = 0;
    bool timeIncludesChanges = false;
    final List<ParsedFilamentSlot> filaments = [];

    // 1. Tempo de impressão
    // Bambu Studio: "; model printing time: 2h 52m 4s; total estimated time: 2h 58m 26s"
    final bambuTotalTimeMatch = RegExp(
      r'total estimated time\s*:\s*([^;\r\n]+)',
      caseSensitive: false,
    ).firstMatch(content);
    if (bambuTotalTimeMatch != null) {
      totalTimeMinutes = _parseDurationStringToMinutes(bambuTotalTimeMatch.group(1) ?? '');
      timeIncludesChanges = true;
    } else {
      // Cura / OrcaSlicer: "; TIME:6312"
      final timeSecMatch = RegExp(r';\s*TIME\s*:\s*(\d+)').firstMatch(content);
      if (timeSecMatch != null) {
        final seconds = int.tryParse(timeSecMatch.group(1) ?? '0') ?? 0;
        totalTimeMinutes = (seconds / 60.0).round();
      } else {
        // PrusaSlicer / OrcaSlicer: "; estimated printing time (normal mode) = 1h 45m 12s"
        final timeTextMatch = RegExp(
          r';\s*estimated printing time.*?[:=]\s*([^\r\n]+)',
          caseSensitive: false,
        ).firstMatch(content);
        if (timeTextMatch != null) {
          totalTimeMinutes = _parseDurationStringToMinutes(timeTextMatch.group(1) ?? '');
        } else {
          // Fallback: "; model printing time: 2h 52m 4s"
          final modelTimeMatch = RegExp(
            r'model printing time\s*:\s*([^;\r\n]+)',
            caseSensitive: false,
          ).firstMatch(content);
          if (modelTimeMatch != null) {
            totalTimeMinutes = _parseDurationStringToMinutes(modelTimeMatch.group(1) ?? '');
          }
        }
      }
    }

    // 2. Tipos e cores de filamento (ex: "; filament_type = PETG;PETG", "; filament_colour = #FFFFFF;#FF0000")
    final List<String> filamentTypes = [];
    final typeMatch = RegExp(r';\s*filament_type\s*[:=]\s*([^\r\n]+)', caseSensitive: false).firstMatch(content);
    if (typeMatch != null) {
      for (final part in (typeMatch.group(1) ?? '').split(RegExp(r'[;,]'))) {
        final cleaned = part.trim().replaceAll('"', '');
        if (cleaned.isNotEmpty) filamentTypes.add(cleaned);
      }
    }

    final List<String> filamentColors = [];
    final colorMatch = RegExp(r';\s*filament_colour\s*[:=]\s*([^\r\n]+)', caseSensitive: false).firstMatch(content);
    if (colorMatch != null) {
      for (final part in (colorMatch.group(1) ?? '').split(RegExp(r'[;,]'))) {
        final cleaned = part.trim().replaceAll('"', '');
        if (cleaned.isNotEmpty) filamentColors.add(cleaned);
      }
    }

    // 3. Peso do filamento em gramas
    // Bambu Studio: "; total filament weight [g] : 6.52,13.20"
    // OrcaSlicer / PrusaSlicer: "; filament used [g] = 45.5, 12.0"
    final weightMatch = RegExp(
          r';\s*total filament weight\s*\[g\]\s*[:=]\s*([\d\.,\s]+)',
          caseSensitive: false,
        ).firstMatch(content) ??
        RegExp(
          r';\s*(?:total\s+)?filament used\s*\[g\]\s*[:=]\s*([\d\.,\s]+)',
          caseSensitive: false,
        ).firstMatch(content);

    final List<double> weightsFound = [];
    if (weightMatch != null) {
      final parts = weightMatch.group(1)?.split(',') ?? [];
      for (final p in parts) {
        final val = double.tryParse(p.trim());
        if (val != null && val > 0) weightsFound.add(val);
      }
    }

    if (weightsFound.isNotEmpty) {
      totalWeightGrams = weightsFound.reduce((a, b) => a + b);
      for (int i = 0; i < weightsFound.length; i++) {
        final slot = i + 1;
        final mat = i < filamentTypes.length ? filamentTypes[i] : 'PLA';
        final col = i < filamentColors.length
            ? filamentColors[i]
            : (slot == 1 ? '#111827' : '#EF4444');
        filaments.add(ParsedFilamentSlot(
          slotIndex: slot,
          material: mat,
          colorHex: col.startsWith('#') ? col : '#$col',
          weightGrams: weightsFound[i],
        ));
      }
    }

    // 4. Contagem real de trocas de filamento (T0..T15, ignorando macros como T1000/T255)
    if (filaments.length > 1) {
      final toolChangeMatches = RegExp(r'^\s*T([0-9]|1[0-5])\b', multiLine: true).allMatches(content);
      String? lastTool;
      int changes = 0;
      for (final m in toolChangeMatches) {
        final tool = m.group(1);
        if (lastTool != null && tool != lastTool) {
          changes++;
        }
        lastTool = tool;
      }
      filamentChanges = changes;
    }

    return SlicerParseResult(
      fileName: fileName,
      totalTimeMinutes: totalTimeMinutes,
      totalWeightGrams: totalWeightGrams,
      purgeWeightGrams: purgeWeightGrams,
      filamentChanges: filamentChanges,
      timeIncludesChanges: timeIncludesChanges,
      filaments: filaments,
    );
  }

  // ==========================================
  // AUXILIARES DE PARSE
  // ==========================================
  static Map<String, dynamic> _parseXmlOrConfig(String xmlText) {
    int timeMinutes = 0;
    double totalWeightGrams = 0.0;
    double purgeWeightGrams = 0.0;
    int filamentChanges = 0;
    final List<ParsedFilamentSlot> filaments = [];

    try {
      final document = XmlDocument.parse(xmlText);
      final plateElements = document.findAllElements('plate');

      for (final plate in plateElements) {
        // Tempo previsto
        final prediction = plate.findElements('prediction').firstOrNull?.innerText;
        if (prediction != null) {
          final seconds = int.tryParse(prediction) ?? 0;
          timeMinutes += (seconds / 60).round();
        }

        // Filamentos usados
        final filamentElements = plate.findAllElements('filament');
        int slot = 1;
        for (final fil in filamentElements) {
          final usedGrams = double.tryParse(fil.getAttribute('used_g') ?? '0') ?? 0.0;
          final type = fil.getAttribute('type') ?? 'PLA';
          final color = fil.getAttribute('color') ?? '#111827';

          if (usedGrams > 0) {
            totalWeightGrams += usedGrams;
            filaments.add(ParsedFilamentSlot(
              slotIndex: slot,
              material: type,
              colorHex: color.startsWith('#') ? color : '#$color',
              weightGrams: usedGrams,
            ));
          }
          slot++;
        }

        // Purga / Flush
        final purgeG = double.tryParse(plate.findElements('flush_weight').firstOrNull?.innerText ?? '0') ?? 0.0;
        purgeWeightGrams += purgeG;

        // Trocas
        final changes = int.tryParse(plate.findElements('filament_change').firstOrNull?.innerText ?? '0') ?? 0;
        filamentChanges += changes;
      }
    } catch (_) {
      // Fallback para busca por regex em caso de XML truncado
      final timeMatch = RegExp(r'<prediction>(\d+)</prediction>').firstMatch(xmlText);
      if (timeMatch != null) {
        final sec = int.tryParse(timeMatch.group(1) ?? '0') ?? 0;
        timeMinutes = (sec / 60).round();
      }

      final usedMatch = RegExp(r'used_g="([\d\.]+)"').allMatches(xmlText);
      int slot = 1;
      for (final m in usedMatch) {
        final g = double.tryParse(m.group(1) ?? '0') ?? 0.0;
        if (g > 0) {
          totalWeightGrams += g;
          filaments.add(ParsedFilamentSlot(
            slotIndex: slot++,
            material: 'PLA',
            colorHex: '#111827',
            weightGrams: g,
          ));
        }
      }
    }

    return {
      'timeMinutes': timeMinutes,
      'totalWeightGrams': totalWeightGrams,
      'purgeWeightGrams': purgeWeightGrams,
      'filamentChanges': filamentChanges,
      'filaments': filaments,
    };
  }

  static int _parseDurationStringToMinutes(String timeStr) {
    int totalSeconds = 0;
    final daysMatch = RegExp(r'(\d+)\s*d', caseSensitive: false).firstMatch(timeStr);
    final hoursMatch = RegExp(r'(\d+)\s*h', caseSensitive: false).firstMatch(timeStr);
    final minsMatch = RegExp(r'(\d+)\s*m', caseSensitive: false).firstMatch(timeStr);
    final secsMatch = RegExp(r'(\d+)\s*s', caseSensitive: false).firstMatch(timeStr);
    if (daysMatch != null) {
      totalSeconds += (int.tryParse(daysMatch.group(1) ?? '0') ?? 0) * 86400;
    }
    if (hoursMatch != null) {
      totalSeconds += (int.tryParse(hoursMatch.group(1) ?? '0') ?? 0) * 3600;
    }
    if (minsMatch != null) {
      totalSeconds += (int.tryParse(minsMatch.group(1) ?? '0') ?? 0) * 60;
    }
    if (secsMatch != null) {
      totalSeconds += int.tryParse(secsMatch.group(1) ?? '0') ?? 0;
    }
    return (totalSeconds / 60.0).round();
  }
}
