import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import '../database/db_helper.dart';
import 'cloud_sync_service.dart';
import 'finance_analytics_service.dart';
import 'pricing_calculator_service.dart';
import 'slicer_parser_service.dart';

class BambuHistorySlotDraft {
  String material;
  String colorHex;
  double weightGrams;
  String? filamentoId;

  BambuHistorySlotDraft({
    required this.material,
    required this.colorHex,
    required this.weightGrams,
    this.filamentoId,
  });
}

class BambuHistoryDraftItem {
  final String id;
  String titulo;
  DateTime dataImpressao;
  int tempoMinutos;
  double pesoTotalGramas;
  double pesoPurgaGramas;
  int quantidadePecas;
  final List<BambuHistorySlotDraft> slots;
  String? impressoraNomeOriginal;
  String? impressoraId;
  final Uint8List? thumbnailBytes;

  /// 'HISTORICO' | 'VENDA' | 'USO_PROPRIO' | 'PRESENTE'
  String modoDestino;
  double valorVenda;
  bool lancarNoCaixa;
  bool descontarEstoque;
  bool selecionado;
  final String origem;

  BambuHistoryDraftItem({
    required this.id,
    required this.titulo,
    required this.dataImpressao,
    required this.tempoMinutos,
    required this.pesoTotalGramas,
    this.pesoPurgaGramas = 0.0,
    this.quantidadePecas = 1,
    required this.slots,
    this.impressoraNomeOriginal,
    this.impressoraId,
    this.thumbnailBytes,
    this.modoDestino = 'HISTORICO',
    this.valorVenda = 0.0,
    this.lancarNoCaixa = false,
    this.descontarEstoque = true,
    this.selecionado = true,
    required this.origem,
  });

  double get pesoEfetivoTotalGramas {
    if (slots.isNotEmpty) {
      final sum = slots.fold<double>(0.0, (s, slot) => s + slot.weightGrams);
      if (sum > 0) return sum + pesoPurgaGramas;
    }
    return pesoTotalGramas + pesoPurgaGramas;
  }
}

class BambuHistoryImportResult {
  final int importados;
  final double totalHoras;
  final double totalGramasBaixadas;
  final int vendasCriadas;
  final int lancamentosCaixa;

  const BambuHistoryImportResult({
    required this.importados,
    required this.totalHoras,
    required this.totalGramasBaixadas,
    required this.vendasCriadas,
    required this.lancamentosCaixa,
  });
}

class BambuHistoryImportService {
  static int _draftSeq = 0;

  static String _nextDraftId(String prefix) {
    _draftSeq++;
    return '${prefix}_${DateTime.now().millisecondsSinceEpoch}_$_draftSeq';
  }

  /// Tenta associar o nome/modelo da impressora vindo do Bambu Studio com uma impressora cadastrada.
  static String? matchPrinterId(
    String? rawName,
    List<Map<String, dynamic>> impressoras,
  ) {
    if (impressoras.isEmpty) return null;
    final cleaned = (rawName ?? '').trim().toLowerCase();
    if (cleaned.isEmpty) return impressoras.first['id']?.toString();

    String normalize(String s) => s.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
    final normTarget = normalize(cleaned);

    // 1. Match exato ou substring direta
    for (final imp in impressoras) {
      final nome = (imp['nome'] ?? '').toString();
      final normNome = normalize(nome);
      if (normNome.isEmpty) continue;
      if (normNome == normTarget || normNome.contains(normTarget) || normTarget.contains(normNome)) {
        return imp['id']?.toString();
      }
    }

    // 2. Match por tokens conhecidos de modelos Bambu (A1, A1 Mini, P1S, P1P, X1C, H2D, etc.)
    const modelTokens = ['a1mini', 'a1', 'p1s', 'p1p', 'x1c', 'x1e', 'x1', 'h2d', 'k1', 'ender', 'prusa'];
    for (final token in modelTokens) {
      if (normTarget.contains(token)) {
        for (final imp in impressoras) {
          final normNome = normalize((imp['nome'] ?? '').toString());
          if (normNome.contains(token)) {
            return imp['id']?.toString();
          }
        }
      }
    }

    return impressoras.first['id']?.toString();
  }

  static List<int>? _parseRgb(String? hex) {
    if (hex == null) return null;
    final cleaned = hex.replaceAll('#', '').trim();
    if (cleaned.length < 6) return null;
    // Bambu Cloud às vezes envia RRGGBBAA (8 chars) — os 6 primeiros são RGB
    final rgbHex = cleaned.length == 8 ? cleaned.substring(0, 6) : cleaned.substring(cleaned.length - 6);
    final r = int.tryParse(rgbHex.substring(0, 2), radix: 16);
    final g = int.tryParse(rgbHex.substring(2, 4), radix: 16);
    final b = int.tryParse(rgbHex.substring(4, 6), radix: 16);
    if (r == null || g == null || b == null) return null;
    return [r, g, b];
  }

  static String _normalizeHexColor(String? raw) {
    final cleaned = (raw ?? '').replaceAll('#', '').trim().toUpperCase();
    if (cleaned.length == 8) {
      return '#${cleaned.substring(0, 6)}';
    }
    if (cleaned.length == 6 && RegExp(r'^[0-9A-F]{6}$').hasMatch(cleaned)) {
      return '#$cleaned';
    }
    return '#111827';
  }

  /// Faz match do carretel mais compatível no estoque por material + proximidade de cor.
  static String? matchFilamentId({
    required String material,
    required String colorHex,
    required List<Map<String, dynamic>> filamentos,
  }) {
    if (filamentos.isEmpty) return null;
    final targetMat = material.trim().toUpperCase();
    final targetRgb = _parseRgb(colorHex);

    String? bestId;
    double bestScore = double.infinity;

    for (final f in filamentos) {
      final id = f['id']?.toString();
      if (id == null || id.isEmpty) continue;
      final filMat = (f['material'] ?? '').toString().trim().toUpperCase();

      // Penalidade de material se não compatível
      double score = 0.0;
      if (targetMat.isNotEmpty && filMat.isNotEmpty) {
        final sameFamily = filMat.contains(targetMat) ||
            targetMat.contains(filMat) ||
            (targetMat.contains('PLA') && filMat.contains('PLA')) ||
            (targetMat.contains('PETG') && filMat.contains('PETG')) ||
            (targetMat.contains('ABS') && filMat.contains('ABS')) ||
            (targetMat.contains('TPU') && filMat.contains('TPU'));
        if (!sameFamily) {
          score += 500.0;
        }
      }

      final filRgb = _parseRgb(f['corHex']?.toString());
      if (targetRgb != null && filRgb != null) {
        final dr = (targetRgb[0] - filRgb[0]).toDouble();
        final dg = (targetRgb[1] - filRgb[1]).toDouble();
        final db = (targetRgb[2] - filRgb[2]).toDouble();
        score += math.sqrt(dr * dr + dg * dg + db * db);
      } else {
        score += 180.0;
      }

      if (score < bestScore) {
        bestScore = score;
        bestId = id;
      }
    }

    // Só vincula automaticamente se houver compatibilidade razoável (ou se o usuário tiver poucos carretéis)
    if (bestScore <= 420.0) return bestId;
    return null;
  }

  static String _cleanTitleFromFileName(String fileName) {
    var name = fileName.trim();
    name = name.replaceAll(RegExp(r'\.gcode\.3mf$', caseSensitive: false), '');
    name = name.replaceAll(RegExp(r'\.(3mf|gcode|gco|g)$', caseSensitive: false), '');
    name = name.replaceAll('_', ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
    return name.isEmpty ? 'Impressão 3D' : name;
  }

  /// Faz parse de um arquivo `.3mf` ou `.gcode` fatiado no Bambu Studio / OrcaSlicer.
  static BambuHistoryDraftItem parseFromSlicerBytes({
    required String fileName,
    required Uint8List bytes,
    DateTime? lastModified,
    required List<Map<String, dynamic>> filamentos,
    required List<Map<String, dynamic>> impressoras,
  }) {
    final lower = fileName.toLowerCase();
    final is3mf = lower.endsWith('.3mf');
    final parsed = is3mf
        ? SlicerParserService.parse3mfBytes(bytes, fileName)
        : SlicerParserService.parseGcodeBytes(bytes, fileName);

    final slots = <BambuHistorySlotDraft>[];
    for (final s in parsed.filaments) {
      final hex = _normalizeHexColor(s.colorHex);
      slots.add(
        BambuHistorySlotDraft(
          material: s.material.isEmpty ? 'PLA' : s.material,
          colorHex: hex,
          weightGrams: s.weightGrams,
          filamentoId: matchFilamentId(
            material: s.material,
            colorHex: hex,
            filamentos: filamentos,
          ),
        ),
      );
    }

    if (slots.isEmpty && parsed.totalWeightGrams > 0) {
      slots.add(
        BambuHistorySlotDraft(
          material: 'PLA',
          colorHex: '#111827',
          weightGrams: parsed.totalWeightGrams,
          filamentoId: filamentos.isNotEmpty ? filamentos.first['id']?.toString() : null,
        ),
      );
    }

    return BambuHistoryDraftItem(
      id: _nextDraftId(is3mf ? '3mf' : 'gcode'),
      titulo: _cleanTitleFromFileName(fileName),
      dataImpressao: lastModified ?? DateTime.now(),
      tempoMinutos: parsed.totalTimeMinutes,
      pesoTotalGramas: parsed.totalWeightGrams,
      pesoPurgaGramas: parsed.purgeWeightGrams,
      quantidadePecas: parsed.plateCopies > 0 ? parsed.plateCopies : 1,
      slots: slots,
      impressoraNomeOriginal: parsed.printerModel,
      impressoraId: matchPrinterId(parsed.printerModel, impressoras),
      thumbnailBytes: parsed.thumbnailBytes,
      modoDestino: 'HISTORICO',
      valorVenda: 0.0,
      lancarNoCaixa: false,
      descontarEstoque: true,
      selecionado: true,
      origem: is3mf ? '3MF' : 'GCODE',
    );
  }

  static bool _isBambuTaskSuccess(Map<String, dynamic> task) {
    final rawStatus = task['status'] ?? task['printStatus'] ?? task['result'];
    if (rawStatus == null) return true; // se não houver campo status, assume válido
    if (rawStatus is num) {
      // Na API Bambu Cloud: status 2 = FINISH (Sucesso); 3 = FAILED/CANCELED; 1 = RUNNING
      return rawStatus.toInt() == 2;
    }
    final text = rawStatus.toString().trim().toLowerCase();
    return text == '2' ||
        text == 'finish' ||
        text == 'finished' ||
        text == 'success' ||
        text == 'sucesso' ||
        text == 'completed' ||
        text == 'ok' ||
        text == 'done';
  }

  static DateTime _parseFlexibleDate(dynamic raw) {
    if (raw == null) return DateTime.now();
    if (raw is num) {
      final n = raw.toInt();
      if (n > 1000000000000) {
        return DateTime.fromMillisecondsSinceEpoch(n);
      }
      if (n > 1000000000) {
        return DateTime.fromMillisecondsSinceEpoch(n * 1000);
      }
    }
    final s = raw.toString().trim();
    if (s.isEmpty) return DateTime.now();
    final parsedIso = DateTime.tryParse(s);
    if (parsedIso != null) return parsedIso;

    // Formato comum no Bambu Studio: "2026/12/10 17:46" ou "2026-12-10 17:46:00"
    final normalized = s.replaceAll('/', '-').replaceFirst(' ', 'T');
    return DateTime.tryParse(normalized) ?? DateTime.now();
  }

  static int _parseDurationMinutes(Map<String, dynamic> task) {
    final costTime = task['costTime'] ?? task['cost_time'] ?? task['printTimeSeconds'];
    if (costTime is num && costTime > 0) {
      return (costTime.toDouble() / 60.0).round().clamp(1, 999999);
    }
    final mins = task['tempoMinutos'] ?? task['durationMinutes'] ?? task['minutes'];
    if (mins is num && mins > 0) {
      return mins.round();
    }
    final hours = task['hours'] ?? task['horas'];
    if (hours is num && hours > 0) {
      return (hours.toDouble() * 60.0).round();
    }
    final text = (task['duration'] ?? task['time'] ?? '').toString();
    if (text.isNotEmpty) {
      final hMatch = RegExp(r'([\d\.,]+)\s*h', caseSensitive: false).firstMatch(text);
      final mMatch = RegExp(r'(\d+)\s*m', caseSensitive: false).firstMatch(text);
      double totalMin = 0;
      if (hMatch != null) {
        totalMin += (double.tryParse(hMatch.group(1)!.replaceAll(',', '.')) ?? 0.0) * 60.0;
      }
      if (mMatch != null) {
        totalMin += double.tryParse(mMatch.group(1)!) ?? 0.0;
      }
      if (totalMin > 0) return totalMin.round();
    }
    return 0;
  }

  /// Faz parse do JSON de histórico de tarefas do Bambu Studio / Bambu Cloud,
  /// filtrando automaticamente apenas as impressões concluídas com **Sucesso**.
  static ({List<BambuHistoryDraftItem> items, int ignoradosNaoSucesso}) parseFromBambuHistoryJson(
    String jsonContent, {
    required List<Map<String, dynamic>> filamentos,
    required List<Map<String, dynamic>> impressoras,
  }) {
    final trimmed = jsonContent.trim();
    if (trimmed.isEmpty) {
      return (items: <BambuHistoryDraftItem>[], ignoradosNaoSucesso: 0);
    }

    final decoded = jsonDecode(trimmed);
    List<dynamic> rawList = const [];
    if (decoded is List) {
      rawList = decoded;
    } else if (decoded is Map) {
      if (decoded['hits'] is List) {
        rawList = decoded['hits'] as List;
      } else if (decoded['tasks'] is List) {
        rawList = decoded['tasks'] as List;
      } else if (decoded['data'] is List) {
        rawList = decoded['data'] as List;
      } else if (decoded['items'] is List) {
        rawList = decoded['items'] as List;
      } else {
        rawList = [decoded];
      }
    }

    final items = <BambuHistoryDraftItem>[];
    int ignorados = 0;

    for (final raw in rawList) {
      if (raw is! Map) continue;
      final task = Map<String, dynamic>.from(raw);
      if (!_isBambuTaskSuccess(task)) {
        ignorados++;
        continue;
      }

      final title = (task['title'] ??
              task['designTitle'] ??
              task['subtask_name'] ??
              task['modelName'] ??
              task['name'] ??
              'Impressão Bambu')
          .toString()
          .trim();

      final tempoMin = _parseDurationMinutes(task);
      final weightRaw = (task['weight'] as num?)?.toDouble() ??
          double.tryParse((task['weight'] ?? '').toString().replaceAll(',', '.')) ??
          0.0;
      final deviceName = (task['deviceName'] ?? task['deviceModel'] ?? task['printerName'] ?? '').toString().trim();
      final dt = _parseFlexibleDate(
        task['endTime'] ?? task['startTime'] ?? task['createTime'] ?? task['date'],
      );

      final slots = <BambuHistorySlotDraft>[];
      final rawAms = task['amsDetailMapping'] ?? task['filaments'];
      if (rawAms is List && rawAms.isNotEmpty) {
        double sumSlotWeight = 0.0;
        for (final entry in rawAms) {
          if (entry is! Map) continue;
          final mat = (entry['filamentType'] ?? entry['material'] ?? entry['type'] ?? 'PLA').toString().trim();
          final colorHex = _normalizeHexColor(
            (entry['sourceColor'] ?? entry['targetColor'] ?? entry['color'] ?? '#111827').toString(),
          );
          final g = (entry['weight'] as num?)?.toDouble() ??
              (entry['used_g'] as num?)?.toDouble() ??
              (entry['weightGrams'] as num?)?.toDouble() ??
              0.0;
          sumSlotWeight += g;
          slots.add(
            BambuHistorySlotDraft(
              material: mat.isEmpty ? 'PLA' : mat,
              colorHex: colorHex,
              weightGrams: g,
              filamentoId: matchFilamentId(
                material: mat,
                colorHex: colorHex,
                filamentos: filamentos,
              ),
            ),
          );
        }
        // Se o JSON trouxe cores no AMS mas peso zerado por slot, divide o peso total igualmente
        if (sumSlotWeight <= 0 && weightRaw > 0 && slots.isNotEmpty) {
          final perSlot = double.parse((weightRaw / slots.length).toStringAsFixed(2));
          for (final s in slots) {
            s.weightGrams = perSlot;
          }
        }
      }

      if (slots.isEmpty && weightRaw > 0) {
        slots.add(
          BambuHistorySlotDraft(
            material: 'PLA',
            colorHex: '#111827',
            weightGrams: weightRaw,
            filamentoId: filamentos.isNotEmpty ? filamentos.first['id']?.toString() : null,
          ),
        );
      }

      final totalWeight = weightRaw > 0
          ? weightRaw
          : slots.fold<double>(0.0, (s, sl) => s + sl.weightGrams);

      items.add(
        BambuHistoryDraftItem(
          id: _nextDraftId('json'),
          titulo: title.isEmpty ? 'Impressão Bambu' : title,
          dataImpressao: dt,
          tempoMinutos: tempoMin,
          pesoTotalGramas: totalWeight,
          slots: slots,
          impressoraNomeOriginal: deviceName.isEmpty ? null : deviceName,
          impressoraId: matchPrinterId(deviceName, impressoras),
          modoDestino: 'HISTORICO',
          valorVenda: 0.0,
          lancarNoCaixa: false,
          descontarEstoque: true,
          selecionado: true,
          origem: 'JSON',
        ),
      );
    }

    return (items: items, ignoradosNaoSucesso: ignorados);
  }

  /// Calcula custo real e preço sugerido de um rascunho de importação usando os custos cadastrados do estúdio.
  static PricingCalculationResult calculateDraftMetrics({
    required BambuHistoryDraftItem item,
    required List<Map<String, dynamic>> filamentos,
    required List<Map<String, dynamic>> impressoras,
    Map<String, dynamic>? configGeral,
  }) {
    final filById = <String, Map<String, dynamic>>{
      for (final f in filamentos)
        if (f['id'] != null) f['id'].toString(): f,
    };
    final imp = impressoras.firstWhere(
      (i) => i['id']?.toString() == item.impressoraId,
      orElse: () => impressoras.isNotEmpty
          ? impressoras.first
          : {
              'potenciaWatts': 150,
              'valorAquisicao': 2500.0,
              'vidaUtilHoras': 3000,
              'custoManutencaoHora': 0.80,
            },
    );

    final filItems = <FilamentCostItem>[];
    if (item.slots.isNotEmpty) {
      int idx = 1;
      for (final s in item.slots) {
        if (s.weightGrams <= 0) continue;
        final fil = s.filamentoId != null ? filById[s.filamentoId!] : null;
        final pesoInicial = (fil?['pesoInicialGramas'] as num?)?.toDouble() ?? 1000.0;
        final precoPago = (fil?['precoPago'] as num?)?.toDouble() ?? 110.0;
        final precoKg = pesoInicial > 0 ? (precoPago / pesoInicial) * 1000.0 : 110.0;
        filItems.add(
          FilamentCostItem(
            filamentoId: s.filamentoId,
            nomeCor: fil != null ? '${fil['marca'] ?? ''} ${fil['corNome'] ?? ''}'.trim() : s.material,
            material: s.material,
            precoPorQuilo: precoKg,
            pesoGramas: s.weightGrams,
            slotAms: idx++,
            colorHex: s.colorHex,
          ),
        );
      }
    } else if (item.pesoTotalGramas > 0) {
      filItems.add(
        FilamentCostItem(
          nomeCor: 'PLA',
          material: 'PLA',
          precoPorQuilo: 110.0,
          pesoGramas: item.pesoTotalGramas,
        ),
      );
    }

    final custoKwh = (configGeral?['valorKwh'] as num?)?.toDouble() ??
        (configGeral?['custoKwh'] as num?)?.toDouble() ??
        0.95;
    final valorHoraMao = (configGeral?['valorHoraMaoDeObra'] as num?)?.toDouble() ?? 25.0;
    final taxaFalha = (configGeral?['taxaFalhaPadraoPercentual'] as num?)?.toDouble() ??
        (configGeral?['taxaFalhaPadrao'] as num?)?.toDouble() ??
        10.0;
    final margemLucro = (configGeral?['margemLucroPadraoPercentual'] as num?)?.toDouble() ??
        (configGeral?['margemLucroPadrao'] as num?)?.toDouble() ??
        100.0;
    final lucroMinimo = (configGeral?['lucroMinimoProjeto'] as num?)?.toDouble() ?? 0.0;

    return PricingCalculatorService.calculate(
      filamentos: filItems,
      pesoPurgaSuporteGramas: item.pesoPurgaGramas,
      quantidadeTrocasFilamento: 0,
      insumos: const [],
      tempoImpressaoFatiadorMinutos: item.tempoMinutos,
      potenciaWatts: (imp['potenciaWatts'] as num?)?.toInt() ?? 150,
      valorKwh: custoKwh,
      valorAquisicaoImpressora: (imp['valorAquisicao'] as num?)?.toDouble() ?? 2500.0,
      vidaUtilHoras: (imp['vidaUtilHoras'] as num?)?.toInt() ?? 3000,
      custoManutencaoHora: (imp['custoManutencaoHora'] as num?)?.toDouble() ?? 0.80,
      tempoMaoDeObraMinutos: 15,
      valorHoraMaoDeObra: valorHoraMao,
      taxaFalhaPercentual: taxaFalha,
      margemLucroPercentual: margemLucro,
      lucroMinimoProjeto: lucroMinimo,
      quantidadePecasNaMesa: item.quantidadePecas,
    );
  }

  /// Grava em lote as impressões selecionadas: horas da máquina, baixa de filamentos,
  /// e (conforme destino escolhido) vendas históricas ou despesas de Uso Próprio / Presente.
  static Future<BambuHistoryImportResult> commitBatchImport({
    required List<BambuHistoryDraftItem> items,
    required List<Map<String, dynamic>> filamentos,
    required List<Map<String, dynamic>> impressoras,
    Map<String, dynamic>? configGeral,
  }) async {
    final selecionados = items.where((i) => i.selecionado).toList();
    if (selecionados.isEmpty) {
      return const BambuHistoryImportResult(
        importados: 0,
        totalHoras: 0.0,
        totalGramasBaixadas: 0.0,
        vendasCriadas: 0,
        lancamentosCaixa: 0,
      );
    }

    final filById = <String, Map<String, dynamic>>{
      for (final f in filamentos)
        if (f['id'] != null) f['id'].toString(): f,
    };

    final canaisCadastrados = await DbHelper.getAll('canais_venda');
    final formasCadastradas = await DbHelper.getAll('formas_pagamento');
    String canalDiretoId = 'canal_1';
    if (canaisCadastrados.isNotEmpty) {
      final matchCanal = canaisCadastrados.where(
        (c) =>
            c['id']?.toString() == 'canal_1' ||
            ((c['comissaoPercentual'] as num?)?.toDouble() ?? 0.0) == 0.0,
      );
      canalDiretoId = (matchCanal.isNotEmpty ? matchCanal.first['id'] : canaisCadastrados.first['id'])
              ?.toString() ??
          'canal_1';
    }
    String formaPixId = 'fp_1';
    if (formasCadastradas.isNotEmpty) {
      final matchFp = formasCadastradas.where(
        (f) =>
            f['id']?.toString() == 'fp_1' ||
            (f['nome'] ?? '').toString().toLowerCase().contains('pix'),
      );
      formaPixId = (matchFp.isNotEmpty ? matchFp.first['id'] : formasCadastradas.first['id'])
              ?.toString() ??
          'fp_1';
    }

    int importados = 0;
    double totalMinutos = 0.0;
    double totalGramasBaixadas = 0.0;
    int vendasCriadas = 0;
    int lancamentosCaixa = 0;

    final baseStamp = DateTime.now().millisecondsSinceEpoch;
    for (int idx = 0; idx < selecionados.length; idx++) {
      final item = selecionados[idx];
      final impId = item.impressoraId ??
          (impressoras.isNotEmpty ? impressoras.first['id']?.toString() : 'imp_1') ??
          'imp_1';
      final calc = calculateDraftMetrics(
        item: item,
        filamentos: filamentos,
        impressoras: impressoras,
        configGeral: configGeral,
      );
      final custoDireto = (calc.custoBaseTotal - calc.custoMaoDeObra) > 0.009
          ? (calc.custoBaseTotal - calc.custoMaoDeObra)
          : calc.custoBaseTotal;

      // Monta payload estruturado de filamentos vinculados
      final filamentosPayload = <Map<String, dynamic>>[];
      bool purgaAplicada = false;
      for (final slot in item.slots) {
        if (slot.filamentoId != null && slot.filamentoId!.isNotEmpty && slot.weightGrams > 0) {
          double peso = slot.weightGrams;
          if (!purgaAplicada && item.pesoPurgaGramas > 0) {
            peso += item.pesoPurgaGramas;
            purgaAplicada = true;
          }
          final fil = filById[slot.filamentoId!];
          filamentosPayload.add({
            'filamentoId': slot.filamentoId,
            'nome': fil != null ? '${fil['marca'] ?? ''} ${fil['corNome'] ?? ''}'.trim() : slot.material,
            'pesoGramas': peso,
          });
        }
      }

      final isoDate = item.dataImpressao.toIso8601String();
      final prodId = 'prod_bambu_${baseStamp}_$idx';
      final modo = item.modoDestino.toUpperCase();
      final pesoTotal = item.pesoEfetivoTotalGramas;

      String? vendaId;
      double custoRegistroProd = custoDireto;

      if (modo == 'VENDA') {
        final valorVendaEfetivo = item.valorVenda > 0 ? item.valorVenda : calc.precoVendaDiretaSugerido;
        vendaId = 'venda_bambu_${baseStamp}_$idx';
        final codigo = 'IMP-${(baseStamp + idx).toString().substring(7)}';
        custoRegistroProd = valorVendaEfetivo;

        await DbHelper.insert('vendas', {
          'id': vendaId,
          'codigoOrcamento': codigo,
          'clienteId': null,
          'canalVendaId': canalDiretoId,
          'formaPagamentoId': formaPixId,
          'dataCriacao': isoDate,
          'dataValidade': isoDate,
          'dataPagamento': isoDate,
          'valorTotal': valorVendaEfetivo,
          'descontoAplicado': 0.0,
          'valorJaPago': valorVendaEfetivo,
          'statusOrcamento': 'APROVADO',
          'statusProducao': 'CONCLUIDO',
          'statusPagamento': 'PAGO',
          'quantidadePecas': item.quantidadePecas,
          'observacoes': '[Histórico Bambu] Item: ${item.titulo} | Tempo: ${item.tempoMinutos} min | Peso: ${pesoTotal.toStringAsFixed(1)}g',
          'filamentosJson': jsonEncode(filamentosPayload),
          'insumosJson': '[]',
          'composicaoCustosJson': FinanceAnalyticsService.encodeFromPricingResult(
            calc,
            impressoraId: impId,
            valorVendaEfetivo: valorVendaEfetivo,
          ),
        });
        vendasCriadas++;

        if (item.lancarNoCaixa && valorVendaEfetivo > 0) {
          await DbHelper.insert('movimentacoes_caixa', {
            'tipo': 'ENTRADA',
            'categoria': 'VENDA',
            'referenciaId': vendaId,
            'descricao': 'Venda Histórica ($codigo): ${item.titulo}',
            'valor': valorVendaEfetivo,
            'dataMovimentacao': isoDate,
            'status': 'PAGO',
          });
          lancamentosCaixa++;
        }
      } else if (modo == 'USO_PROPRIO' || modo == 'PRESENTE') {
        if (item.lancarNoCaixa && custoDireto > 0) {
          final rotulo = modo == 'PRESENTE' ? 'Presente / Brinde' : 'Uso Próprio';
          await DbHelper.insert('movimentacoes_caixa', {
            'tipo': 'SAIDA_DESPESA',
            'categoria': modo,
            'referenciaId': prodId,
            'descricao': '$rotulo (Bambu): ${item.titulo}',
            'valor': double.parse(custoDireto.toStringAsFixed(2)),
            'dataMovimentacao': isoDate,
            'status': 'PAGO',
          });
          lancamentosCaixa++;
        }
      }

      await DbHelper.insert('historico_producao', {
        'id': prodId,
        'vendaId': vendaId,
        'produtoId': vendaId != null ? 'venda_bambu' : 'historico_bambu',
        'impressoraId': impId,
        'dataProducao': isoDate,
        'quantidadeProduzida': item.quantidadePecas,
        'status': 'SUCESSO',
        'custoTotalProducao': double.parse(custoRegistroProd.toStringAsFixed(2)),
        'tempoImpressaoMinutos': item.tempoMinutos,
        'tipoOrdem': modo == 'VENDA' ? 'VENDA' : modo,
        'filamentosJson': jsonEncode(filamentosPayload),
        'insumosJson': '[]',
        'observacoes': '[Bambu Studio • ${item.origem}] Item: ${item.titulo} | Tempo: ${item.tempoMinutos} min | Peso: ${pesoTotal.toStringAsFixed(1)}g',
      });

      if (item.descontarEstoque) {
        for (final fp in filamentosPayload) {
          final fid = fp['filamentoId']?.toString();
          final g = (fp['pesoGramas'] as num?)?.toDouble() ?? 0.0;
          if (fid != null && g > 0) {
            await DbHelper.darBaixaEstoqueFilamento(
              filamentoId: fid,
              pesoGramas: g,
            );
            totalGramasBaixadas += g;
          }
        }
      }

      importados++;
      totalMinutos += item.tempoMinutos;
    }

    CloudSyncService.dataVersion.value++;
    return BambuHistoryImportResult(
      importados: importados,
      totalHoras: totalMinutos / 60.0,
      totalGramasBaixadas: totalGramasBaixadas,
      vendasCriadas: vendasCriadas,
      lancamentosCaixa: lancamentosCaixa,
    );
  }
}
