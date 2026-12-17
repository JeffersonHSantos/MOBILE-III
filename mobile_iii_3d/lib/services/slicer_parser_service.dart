import 'dart:convert';
import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart';
import 'package:xml/xml.dart';

class ParsedFilamentSlot {
  final int slotIndex;
  final String material;
  final String colorHex;
  final double weightGrams;
  final double? costPerKg;
  final String? vendor;
  final String? profileName;

  ParsedFilamentSlot({
    required this.slotIndex,
    required this.material,
    required this.colorHex,
    required this.weightGrams,
    this.costPerKg,
    this.vendor,
    this.profileName,
  });

  Map<String, dynamic> toMap() {
    return {
      'slotIndex': slotIndex,
      'material': material,
      'colorHex': colorHex,
      'weightGrams': weightGrams,
      if (costPerKg != null) 'costPerKg': costPerKg,
      if (vendor != null) 'vendor': vendor,
      if (profileName != null) 'profileName': profileName,
    };
  }
}

class SlicerTechnicalSheet {
  final double? maxHeightMm;
  final double? nozzleDiameterMm;
  final double? layerHeightMm;
  final int? totalLayers;
  final String? infillDensity;
  final String? infillPattern;
  final int? wallLoops;
  final bool hasSupport;
  final String? supportType;
  final bool hasBrim;
  final String? printerModel;
  final String? printProfileName;

  const SlicerTechnicalSheet({
    this.maxHeightMm,
    this.nozzleDiameterMm,
    this.layerHeightMm,
    this.totalLayers,
    this.infillDensity,
    this.infillPattern,
    this.wallLoops,
    this.hasSupport = false,
    this.supportType,
    this.hasBrim = false,
    this.printerModel,
    this.printProfileName,
  });

  bool get hasAnyInfo =>
      (maxHeightMm != null && maxHeightMm! > 0) ||
      nozzleDiameterMm != null ||
      layerHeightMm != null ||
      totalLayers != null ||
      (infillDensity != null && infillDensity!.isNotEmpty) ||
      wallLoops != null ||
      hasSupport ||
      hasBrim ||
      (printerModel != null && printerModel!.isNotEmpty);

  /// Altura formatada em cm para o cliente (ex: "5,5 cm").
  String? get alturaFormatadaCm {
    if (maxHeightMm == null || maxHeightMm! <= 0) return null;
    final cm = maxHeightMm! / 10.0;
    return '${cm.toStringAsFixed(1).replaceAll('.', ',')} cm';
  }

  Map<String, dynamic> toMap() {
    return {
      if (maxHeightMm != null) 'maxHeightMm': maxHeightMm,
      if (nozzleDiameterMm != null) 'nozzleDiameterMm': nozzleDiameterMm,
      if (layerHeightMm != null) 'layerHeightMm': layerHeightMm,
      if (totalLayers != null) 'totalLayers': totalLayers,
      if (infillDensity != null) 'infillDensity': infillDensity,
      if (infillPattern != null) 'infillPattern': infillPattern,
      if (wallLoops != null) 'wallLoops': wallLoops,
      'hasSupport': hasSupport,
      if (supportType != null) 'supportType': supportType,
      'hasBrim': hasBrim,
      if (printerModel != null) 'printerModel': printerModel,
      if (printProfileName != null) 'printProfileName': printProfileName,
    };
  }

  factory SlicerTechnicalSheet.fromMap(Map<String, dynamic> map) {
    return SlicerTechnicalSheet(
      maxHeightMm: (map['maxHeightMm'] as num?)?.toDouble(),
      nozzleDiameterMm: (map['nozzleDiameterMm'] as num?)?.toDouble(),
      layerHeightMm: (map['layerHeightMm'] as num?)?.toDouble(),
      totalLayers: (map['totalLayers'] as num?)?.toInt(),
      infillDensity: map['infillDensity']?.toString(),
      infillPattern: map['infillPattern']?.toString(),
      wallLoops: (map['wallLoops'] as num?)?.toInt(),
      hasSupport: map['hasSupport'] == true,
      supportType: map['supportType']?.toString(),
      hasBrim: map['hasBrim'] == true,
      printerModel: map['printerModel']?.toString(),
      printProfileName: map['printProfileName']?.toString(),
    );
  }
}

class SlicerParseResult {
  final String fileName;
  final int totalTimeMinutes;
  final double totalWeightGrams;
  final double purgeWeightGrams;
  final int filamentChanges;
  final bool timeIncludesChanges;
  final int plateCopies;
  final List<ParsedFilamentSlot> filaments;
  final Uint8List? thumbnailBytes;
  final SlicerTechnicalSheet? techSheet;

  SlicerParseResult({
    required this.fileName,
    required this.totalTimeMinutes,
    required this.totalWeightGrams,
    required this.purgeWeightGrams,
    required this.filamentChanges,
    this.timeIncludesChanges = false,
    this.plateCopies = 1,
    required this.filaments,
    this.thumbnailBytes,
    this.techSheet,
  });

  String? get printerModel => techSheet?.printerModel;
  String? get printProfileName => techSheet?.printProfileName;
  double? get maxHeightMm => techSheet?.maxHeightMm;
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
      bool timeIncludesChanges = false;
      int plateCopies = 1;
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
        timeIncludesChanges = parsedXml['timeIncludesChanges'] ?? false;
        plateCopies = parsedXml['plateCopies'] ?? 1;

        final rawFilaments = parsedXml['filaments'] as List<ParsedFilamentSlot>? ?? [];
        filaments.addAll(rawFilaments);
      }

      // Extrai ficha técnica de arquivos .gcode internos mesmo quando slice_info.config já trouxe filamentos
      SlicerTechnicalSheet? extractedTechSheet;
      for (final file in archive.files) {
        if (file.name.endsWith('.gcode') || file.name.endsWith('gcode.txt')) {
          final content = utf8.decode(file.content as List<int>, allowMalformed: true);
          final gcodeResult = parseGcodeString(content, fileName);
          if (gcodeResult.techSheet != null && gcodeResult.techSheet!.hasAnyInfo) {
            extractedTechSheet ??= gcodeResult.techSheet;
          }
          if (filaments.isEmpty && (gcodeResult.totalTimeMinutes > 0 || gcodeResult.totalWeightGrams > 0)) {
            return SlicerParseResult(
              fileName: fileName,
              totalTimeMinutes: gcodeResult.totalTimeMinutes,
              totalWeightGrams: gcodeResult.totalWeightGrams,
              purgeWeightGrams: gcodeResult.purgeWeightGrams,
              filamentChanges: gcodeResult.filamentChanges,
              timeIncludesChanges: gcodeResult.timeIncludesChanges,
              plateCopies: gcodeResult.plateCopies,
              filaments: gcodeResult.filaments,
              thumbnailBytes: thumbnailBytes ?? gcodeResult.thumbnailBytes,
              techSheet: gcodeResult.techSheet,
            );
          }
          if (filaments.isNotEmpty && extractedTechSheet != null) {
            break;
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
        timeIncludesChanges: timeIncludesChanges,
        plateCopies: plateCopies,
        filaments: filaments,
        thumbnailBytes: thumbnailBytes,
        techSheet: extractedTechSheet,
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

  /// Faz o parse de bytes de arquivo GCODE de forma eficiente (inclusive arquivos > 100 MB do Bambu Studio).
  static SlicerParseResult parseGcodeBytes(Uint8List bytes, String fileName) {
    const maxDirectBytes = 2 * 1024 * 1024; // 2 MB
    if (bytes.length <= maxDirectBytes) {
      final content = utf8.decode(bytes, allowMalformed: true);
      return parseGcodeString(content, fileName);
    }

    const sliceBytes = 512 * 1024; // 512 KB de cabeçalho + 512 KB de rodapé
    final head = utf8.decode(bytes.sublist(0, sliceBytes), allowMalformed: true);
    final tailStart = bytes.length - sliceBytes;
    final tail = utf8.decode(bytes.sublist(tailStart), allowMalformed: true);
    final metaResult = parseGcodeString('$head\n$tail', fileName);

    if (metaResult.timeIncludesChanges ||
        (metaResult.totalTimeMinutes > 0 && metaResult.filaments.length <= 1)) {
      return metaResult;
    }

    // Fallback em blocos para arquivos gigantes cujo fatiador não inclui trocas no tempo total
    int changes = 0;
    String? lastTool;
    String carry = '';
    const chunkSize = 1024 * 1024;
    final toolRegex = RegExp(r'^\s*T([0-9]|1[0-5])\b', multiLine: true);
    for (int offset = 0; offset < bytes.length; offset += chunkSize) {
      final end = (offset + chunkSize < bytes.length) ? offset + chunkSize : bytes.length;
      final chunk = carry + utf8.decode(bytes.sublist(offset, end), allowMalformed: true);
      final lastNewline = chunk.lastIndexOf('\n');
      final String processPart;
      if (end < bytes.length && lastNewline >= 0) {
        processPart = chunk.substring(0, lastNewline + 1);
        carry = chunk.substring(lastNewline + 1);
      } else {
        processPart = chunk;
        carry = '';
      }
      for (final m in toolRegex.allMatches(processPart)) {
        final tool = m.group(1);
        if (lastTool != null && tool != lastTool) {
          changes++;
        }
        lastTool = tool;
      }
    }

    return SlicerParseResult(
      fileName: metaResult.fileName,
      totalTimeMinutes: metaResult.totalTimeMinutes,
      totalWeightGrams: metaResult.totalWeightGrams,
      purgeWeightGrams: metaResult.purgeWeightGrams,
      filamentChanges: changes,
      timeIncludesChanges: metaResult.timeIncludesChanges,
      plateCopies: metaResult.plateCopies,
      filaments: metaResult.filaments,
      thumbnailBytes: metaResult.thumbnailBytes,
      techSheet: metaResult.techSheet,
    );
  }

  /// Faz o parse de arquivo GCODE por Regex (Bambu Studio, OrcaSlicer, PrusaSlicer, Cura)
  static SlicerParseResult parseGcodeString(String content, String fileName) {
    int totalTimeMinutes = 0;
    double totalWeightGrams = 0.0;
    double purgeWeightGrams = 0.0;
    int filamentChanges = 0;
    bool timeIncludesChanges = false;
    int plateCopies = 1;
    final List<ParsedFilamentSlot> filaments = [];

    // 0. Quantidade de peças / cópias na mesa (Bambu Studio / OrcaSlicer)
    // Ex: "; model label id: 242,303,337,..." ou "; object max height: 54.60,54.60,..."
    final modelLabelMatch = RegExp(
      r';\s*model label id\s*[:=]\s*([^\r\n]+)',
      caseSensitive: false,
    ).firstMatch(content);
    if (modelLabelMatch != null) {
      final ids = (modelLabelMatch.group(1) ?? '')
          .split(',')
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty)
          .toList();
      if (ids.isNotEmpty) {
        plateCopies = ids.length;
      }
    } else {
      final objHeightMatch = RegExp(
        r';\s*object max height\s*[:=]\s*([^\r\n]+)',
        caseSensitive: false,
      ).firstMatch(content);
      if (objHeightMatch != null) {
        final heights = (objHeightMatch.group(1) ?? '')
            .split(',')
            .map((e) => e.trim())
            .where((e) => e.isNotEmpty)
            .toList();
        if (heights.isNotEmpty) {
          plateCopies = heights.length;
        }
      }
    }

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

    // 2b. Preço/kg, fabricante e nome do perfil configurados no fatiador (Bambu Studio / OrcaSlicer)
    final List<double?> filamentCosts = [];
    final costMatch = RegExp(r';\s*filament_cost\s*[:=]\s*([^\r\n]+)', caseSensitive: false).firstMatch(content);
    if (costMatch != null) {
      for (final part in (costMatch.group(1) ?? '').split(RegExp(r'[;,]'))) {
        final v = double.tryParse(part.trim().replaceAll('"', ''));
        filamentCosts.add((v != null && v > 0) ? v : null);
      }
    }

    final List<String> filamentVendors = [];
    final vendorMatch = RegExp(r';\s*filament_vendor\s*[:=]\s*([^\r\n]+)', caseSensitive: false).firstMatch(content);
    if (vendorMatch != null) {
      for (final part in (vendorMatch.group(1) ?? '').split(RegExp(r'[;,]'))) {
        filamentVendors.add(part.trim().replaceAll('"', ''));
      }
    }

    final List<String> filamentProfiles = [];
    final profileMatch =
        RegExp(r';\s*filament_settings_id\s*[:=]\s*([^\r\n]+)', caseSensitive: false).firstMatch(content);
    if (profileMatch != null) {
      for (final part in (profileMatch.group(1) ?? '').split(';')) {
        filamentProfiles.add(part.trim().replaceAll('"', ''));
      }
    }

    // 2c. Ficha técnica interna + modelo da impressora + altura da peça (sem setup de temperaturas)
    String? readConfigValue(String key) {
      final m = RegExp(r';\s*' + key + r'\s*[:=]\s*([^\r\n]+)', caseSensitive: false).firstMatch(content);
      if (m == null) return null;
      final cleaned = (m.group(1) ?? '').trim().replaceAll('"', '');
      return cleaned.isEmpty ? null : cleaned;
    }

    double? maxHeightMm;
    final maxZStr = readConfigValue('max_z_height');
    if (maxZStr != null) {
      maxHeightMm = double.tryParse(maxZStr.replaceAll(',', '.'));
    }
    if (maxHeightMm == null) {
      final objHeightStr = readConfigValue('object max height');
      if (objHeightStr != null) {
        for (final part in objHeightStr.split(',')) {
          final v = double.tryParse(part.trim().replaceAll(',', '.'));
          if (v != null && (maxHeightMm == null || v > maxHeightMm)) {
            maxHeightMm = v;
          }
        }
      }
    }

    final nozzleStr = readConfigValue('nozzle_diameter') ?? readConfigValue('extruder_nozzle_diameter');
    final nozzleDiameterMm = nozzleStr != null
        ? double.tryParse(nozzleStr.split(RegExp(r'[,;]')).first.trim().replaceAll(',', '.'))
        : null;
    final layerStr = readConfigValue('layer_height');
    final layerHeightMm = layerStr != null ? double.tryParse(layerStr.replaceAll(',', '.')) : null;
    final totalLayersStr = readConfigValue('total layer number');
    final totalLayers = totalLayersStr != null ? int.tryParse(totalLayersStr) : null;
    final infillDensity = readConfigValue('sparse_infill_density') ?? readConfigValue('fill_density');
    final infillPattern = readConfigValue('sparse_infill_pattern') ?? readConfigValue('fill_pattern');
    final wallLoopsStr = readConfigValue('wall_loops') ?? readConfigValue('perimeters');
    final wallLoops = wallLoopsStr != null ? int.tryParse(wallLoopsStr) : null;
    final supportFlag = readConfigValue('enable_support') ?? readConfigValue('support_material');
    final hasSupport = supportFlag == '1' || supportFlag?.toLowerCase() == 'true';
    final supportType = readConfigValue('support_type');
    final brimType = (readConfigValue('brim_type') ?? '').toLowerCase();
    final brimWidthStr = readConfigValue('brim_width');
    final brimWidth = brimWidthStr != null ? (double.tryParse(brimWidthStr.replaceAll(',', '.')) ?? 0.0) : 0.0;
    final hasBrim = brimWidth > 0 && brimType != 'no_brim' && brimType != 'none';
    final printerModel = readConfigValue('printer_model') ?? readConfigValue('printer_settings_id');
    final printProfileName = readConfigValue('print_settings_id');

    final techSheet = SlicerTechnicalSheet(
      maxHeightMm: maxHeightMm,
      nozzleDiameterMm: nozzleDiameterMm,
      layerHeightMm: layerHeightMm,
      totalLayers: totalLayers,
      infillDensity: infillDensity,
      infillPattern: infillPattern,
      wallLoops: wallLoops,
      hasSupport: hasSupport,
      supportType: supportType,
      hasBrim: hasBrim,
      printerModel: printerModel,
      printProfileName: printProfileName,
    );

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

    final List<double?> weightsBySlot = [];
    if (weightMatch != null) {
      final parts = weightMatch.group(1)?.split(',') ?? [];
      for (final p in parts) {
        weightsBySlot.add(double.tryParse(p.trim()));
      }
    }

    if (weightsBySlot.any((w) => w != null && w > 0)) {
      final Map<String, ParsedFilamentSlot> consolidated = {};
      for (int i = 0; i < weightsBySlot.length; i++) {
        final w = weightsBySlot[i];
        if (w == null || w <= 0) continue;
        totalWeightGrams += w;
        final slot = i + 1;
        final mat = i < filamentTypes.length ? filamentTypes[i] : 'PLA';
        final rawCol = i < filamentColors.length
            ? filamentColors[i]
            : (slot == 1 ? '#111827' : '#EF4444');
        final col = rawCol.startsWith('#') ? rawCol.toUpperCase() : '#${rawCol.toUpperCase()}';
        final costKg = i < filamentCosts.length ? filamentCosts[i] : null;
        final vendor = (i < filamentVendors.length && filamentVendors[i].isNotEmpty)
            ? filamentVendors[i]
            : null;
        final profileName = (i < filamentProfiles.length && filamentProfiles[i].isNotEmpty)
            ? filamentProfiles[i]
            : null;

        // Consolida slots que usam exatamente o mesmo material, perfil e cor informados no GCODE
        final key = filamentColors.isNotEmpty
            ? '${mat.toUpperCase()}|$col|${(profileName ?? '').toUpperCase()}'
            : 'slot_$slot|${mat.toUpperCase()}|$col';

        final existing = consolidated[key];
        if (existing != null) {
          consolidated[key] = ParsedFilamentSlot(
            slotIndex: existing.slotIndex,
            material: existing.material,
            colorHex: existing.colorHex,
            weightGrams: double.parse((existing.weightGrams + w).toStringAsFixed(4)),
            costPerKg: existing.costPerKg ?? costKg,
            vendor: existing.vendor ?? vendor,
            profileName: existing.profileName ?? profileName,
          );
        } else {
          consolidated[key] = ParsedFilamentSlot(
            slotIndex: slot,
            material: mat,
            colorHex: col,
            weightGrams: double.parse(w.toStringAsFixed(4)),
            costPerKg: costKg,
            vendor: vendor,
            profileName: profileName,
          );
        }
      }
      totalWeightGrams = double.parse(totalWeightGrams.toStringAsFixed(4));
      filaments.addAll(consolidated.values);
    }

    // 4. Contagem real de trocas de filamento (T0..T15, ignorando macros como T1000/T255)
    // Só percorre o corpo do GCODE quando o tempo do fatiador ainda NÃO inclui as trocas do AMS.
    if (filaments.length > 1 && !timeIncludesChanges) {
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
      plateCopies: plateCopies,
      filaments: filaments,
      techSheet: techSheet.hasAnyInfo ? techSheet : null,
    );
  }

  // ==========================================
  // AUXILIARES DE PARSE
  // ==========================================
  static Map<String, dynamic> _parseXmlOrConfig(String xmlText) {
    int totalSeconds = 0;
    double totalWeightGrams = 0.0;
    double fallbackPlateWeight = 0.0;
    double purgeWeightGrams = 0.0;
    int filamentChanges = 0;
    int plateCopies = 1;
    final Map<String, ParsedFilamentSlot> consolidatedFilaments = {};
    int autoSlot = 1;

    String? readPlateMetadata(XmlElement plate, String key) {
      for (final meta in plate.findElements('metadata')) {
        if (meta.getAttribute('key') == key) {
          return meta.getAttribute('value');
        }
      }
      return plate.findElements(key).firstOrNull?.innerText;
    }

    try {
      final document = XmlDocument.parse(xmlText);
      final plateElements = document.findAllElements('plate').toList();

      if (plateElements.length == 1) {
        final activeObjects = plateElements.first
            .findAllElements('object')
            .where((o) => (o.getAttribute('skipped') ?? 'false').toLowerCase() != 'true')
            .length;
        if (activeObjects > 1) {
          plateCopies = activeObjects;
        }
      }

      for (final plate in plateElements) {
        // Tempo previsto (Bambu Studio / OrcaSlicer usam <metadata key="prediction" value="..."/>)
        final prediction = readPlateMetadata(plate, 'prediction');
        if (prediction != null) {
          totalSeconds += int.tryParse(prediction.trim()) ?? 0;
        }

        // Peso total da mesa como fallback
        final plateWeightStr = readPlateMetadata(plate, 'weight');
        if (plateWeightStr != null) {
          fallbackPlateWeight += double.tryParse(plateWeightStr.trim().replaceAll(',', '.')) ?? 0.0;
        }

        // Filamentos usados (agrupando o peso total de cada filamento entre todas as mesas/AMS)
        final filamentElements = plate.findAllElements('filament');
        for (final fil in filamentElements) {
          final usedGrams =
              double.tryParse((fil.getAttribute('used_g') ?? '0').replaceAll(',', '.')) ?? 0.0;
          final type = (fil.getAttribute('type') ?? 'PLA').trim();
          final rawColor = (fil.getAttribute('color') ?? '#111827').trim();
          final normalizedColor =
              rawColor.startsWith('#') ? rawColor.toUpperCase() : '#${rawColor.toUpperCase()}';
          final parsedId = int.tryParse(fil.getAttribute('id') ?? '');

          if (usedGrams > 0) {
            totalWeightGrams += usedGrams;
            final key = '${type.toUpperCase()}|$normalizedColor';
            final existing = consolidatedFilaments[key];
            if (existing != null) {
              consolidatedFilaments[key] = ParsedFilamentSlot(
                slotIndex: existing.slotIndex,
                material: existing.material,
                colorHex: existing.colorHex,
                weightGrams: double.parse((existing.weightGrams + usedGrams).toStringAsFixed(4)),
              );
            } else {
              consolidatedFilaments[key] = ParsedFilamentSlot(
                slotIndex: parsedId ?? autoSlot++,
                material: type,
                colorHex: normalizedColor,
                weightGrams: usedGrams,
              );
            }
          }
        }

        // Purga / Flush
        final purgeStr = readPlateMetadata(plate, 'flush_weight');
        if (purgeStr != null) {
          purgeWeightGrams += double.tryParse(purgeStr.trim().replaceAll(',', '.')) ?? 0.0;
        }

        // Trocas
        final changesStr = readPlateMetadata(plate, 'filament_change');
        if (changesStr != null) {
          filamentChanges += int.tryParse(changesStr.trim()) ?? 0;
        }
      }
    } catch (_) {
      // Fallback para busca por regex em caso de XML truncado
      final metaTimeMatches =
          RegExp(r'key="prediction"\s+value="(\d+)"').allMatches(xmlText);
      for (final m in metaTimeMatches) {
        totalSeconds += int.tryParse(m.group(1) ?? '0') ?? 0;
      }
      if (totalSeconds == 0) {
        final timeMatch = RegExp(r'<prediction>(\d+)</prediction>').firstMatch(xmlText);
        if (timeMatch != null) {
          totalSeconds = int.tryParse(timeMatch.group(1) ?? '0') ?? 0;
        }
      }

      final filTagMatches = RegExp(r'<filament\b([^>]+)>').allMatches(xmlText);
      for (final m in filTagMatches) {
        final attrs = m.group(1) ?? '';
        final usedStr = RegExp(r'used_g="([\d\.,]+)"').firstMatch(attrs)?.group(1);
        final g = double.tryParse((usedStr ?? '0').replaceAll(',', '.')) ?? 0.0;
        if (g <= 0) continue;
        final type = RegExp(r'type="([^"]+)"').firstMatch(attrs)?.group(1) ?? 'PLA';
        final rawColor = RegExp(r'color="([^"]+)"').firstMatch(attrs)?.group(1) ?? '#111827';
        final col = rawColor.startsWith('#') ? rawColor.toUpperCase() : '#${rawColor.toUpperCase()}';
        final parsedId = int.tryParse(RegExp(r'id="(\d+)"').firstMatch(attrs)?.group(1) ?? '');
        totalWeightGrams += g;
        final key = '${type.toUpperCase()}|$col';
        final existing = consolidatedFilaments[key];
        if (existing != null) {
          consolidatedFilaments[key] = ParsedFilamentSlot(
            slotIndex: existing.slotIndex,
            material: existing.material,
            colorHex: existing.colorHex,
            weightGrams: double.parse((existing.weightGrams + g).toStringAsFixed(4)),
          );
        } else {
          consolidatedFilaments[key] = ParsedFilamentSlot(
            slotIndex: parsedId ?? autoSlot++,
            material: type,
            colorHex: col,
            weightGrams: g,
          );
        }
      }
    }

    if (totalWeightGrams == 0.0 && fallbackPlateWeight > 0.0) {
      totalWeightGrams = fallbackPlateWeight;
    }

    // Ordena pela ordem dos slots AMS (1, 2, 3, 4, 5...)
    final filaments = consolidatedFilaments.values.toList()
      ..sort((a, b) => a.slotIndex.compareTo(b.slotIndex));

    final timeMinutes = (totalSeconds / 60.0).round();

    return {
      'timeMinutes': timeMinutes,
      'totalWeightGrams': double.parse(totalWeightGrams.toStringAsFixed(4)),
      'purgeWeightGrams': double.parse(purgeWeightGrams.toStringAsFixed(4)),
      'filamentChanges': filamentChanges,
      'timeIncludesChanges': timeMinutes > 0,
      'plateCopies': plateCopies,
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
