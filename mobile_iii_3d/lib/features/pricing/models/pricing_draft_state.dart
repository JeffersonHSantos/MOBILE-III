import 'dart:convert';
import 'dart:typed_data';

import '../../../database/db_helper.dart';
import '../../../services/pricing_calculator_service.dart';
import '../../../services/slicer_parser_service.dart';
class PricingDraftState {
  static bool hasDraft = false;
  static String nomeItem = 'Novo Projeto 3D';
  static String pecasNaMesa = '1';
  static String? impressoraSelecionadaId;
  static String? canalVendaSelecionadoId;
  static String? formaPagamentoSelecionadaId;
  static String tempoImpressao = '2:00';
  static String tempoMaoDeObra = '15';
  static String trocasFilamento = '0';
  static String pesoPurga = '0.00';
  static String segundosPorTroca = '0';
  static List<FilamentCostItem> filamentosSlots = [];
  static List<InsumoCostItem> insumosAdicionados = [];
  static double margemLucro = 100.0;
  static double margemLucroInsumos = 0.0;
  static double taxaFalha = 10.0;
  static CommercialRoundingMode modoArredondamento = CommercialRoundingMode.none;
  static bool tempoFatiadorIncluiTrocas = false;
  static String? arquivoImportadoNome;
  static SlicerTechnicalSheet? fichaTecnica;
  static Uint8List? thumbnailBytes;

  static void reset() {
    hasDraft = false;
    nomeItem = 'Novo Projeto 3D';
    pecasNaMesa = '1';
    impressoraSelecionadaId = null;
    canalVendaSelecionadoId = null;
    formaPagamentoSelecionadaId = null;
    tempoImpressao = '2:00';
    tempoMaoDeObra = '15';
    trocasFilamento = '0';
    pesoPurga = '0.00';
    segundosPorTroca = '0';
    filamentosSlots = [];
    insumosAdicionados = [];
    margemLucro = 100.0;
    margemLucroInsumos = 0.0;
    taxaFalha = 10.0;
    modoArredondamento = CommercialRoundingMode.none;
    tempoFatiadorIncluiTrocas = false;
    arquivoImportadoNome = null;
    fichaTecnica = null;
    thumbnailBytes = null;
  }

  /// Carrega um produto salvo no Catálogo de Produtos de volta para a Calculadora de Precificação.
  static Future<void> loadFromCatalogProduct(Map<String, dynamic> produto) async {
    final prodId = produto['id']?.toString();
    final allFils = await DbHelper.getAll('filamentos');
    final allIns = await DbHelper.getAll('insumos');
    final prodFils = (await DbHelper.getAll('produto_filamentos'))
        .where((pf) => pf['produtoId']?.toString() == prodId)
        .toList();
    final prodIns = (await DbHelper.getAll('produto_insumos'))
        .where((pi) => pi['produtoId']?.toString() == prodId)
        .toList();

    reset();

    Map<String, dynamic> extra = {};
    final rawFicha = produto['fichaTecnicaJson']?.toString();
    if (rawFicha != null && rawFicha.trim().isNotEmpty) {
      try {
        final decoded = jsonDecode(rawFicha);
        if (decoded is Map) extra = Map<String, dynamic>.from(decoded);
      } catch (_) {}
    }

    hasDraft = true;
    nomeItem = (produto['nome'] ?? 'Projeto 3D').toString();
    pecasNaMesa = ((produto['quantidadePecasNaMesa'] as num?)?.toInt() ?? 1).clamp(1, 9999).toString();
    impressoraSelecionadaId = produto['impressoraPadraoId']?.toString();
    arquivoImportadoNome = (produto['arquivoFatiadoNome']?.toString().trim().isNotEmpty == true)
        ? produto['arquivoFatiadoNome'].toString()
        : null;

    final totalMin = (produto['tempoImpressaoMinutos'] as num?)?.toInt() ?? 0;
    final trocas = (produto['quantidadeTrocasFilamento'] as num?)?.toInt() ?? 0;
    final h = totalMin ~/ 60;
    final m = totalMin % 60;
    tempoImpressao = '$h:${m.toString().padLeft(2, '0')}';
    tempoMaoDeObra = ((produto['tempoMaoDeObraMinutos'] as num?)?.toInt() ?? 0).toString();
    trocasFilamento = trocas.toString();
    pesoPurga = ((produto['pesoPurgaSuporteGramas'] as num?)?.toDouble() ?? 0.0).toStringAsFixed(2);
    tempoFatiadorIncluiTrocas = trocas == 0 && arquivoImportadoNome != null;

    if (extra['margemLucro'] is num) {
      margemLucro = (extra['margemLucro'] as num).toDouble();
    }
    if (extra['margemLucroInsumos'] is num) {
      margemLucroInsumos = (extra['margemLucroInsumos'] as num).toDouble();
    }
    if (extra['taxaFalha'] is num) {
      taxaFalha = (extra['taxaFalha'] as num).toDouble();
    }
    if (extra['modoArredondamento'] is String) {
      final modeName = extra['modoArredondamento'].toString();
      modoArredondamento = CommercialRoundingMode.values.firstWhere(
        (m) => m.name == modeName,
        orElse: () => CommercialRoundingMode.none,
      );
    }
    if (extra['techSheet'] is Map) {
      fichaTecnica = SlicerTechnicalSheet.fromMap(
        Map<String, dynamic>.from(extra['techSheet'] as Map),
      );
    }
    if (extra['thumbnailBase64'] is String && (extra['thumbnailBase64'] as String).isNotEmpty) {
      try {
        thumbnailBytes = base64Decode(extra['thumbnailBase64'] as String);
      } catch (_) {
        thumbnailBytes = null;
      }
    }

    final restoredSlots = <FilamentCostItem>[];
    if (extra['filamentosSnapshot'] is List) {
      for (final raw in (extra['filamentosSnapshot'] as List)) {
        if (raw is! Map) continue;
        final m = Map<String, dynamic>.from(raw);
        restoredSlots.add(FilamentCostItem(
          filamentoId: m['filamentoId']?.toString(),
          nomeCor: (m['nomeCor'] ?? 'Filamento').toString(),
          material: (m['material'] ?? 'PLA').toString(),
          precoPorQuilo: (m['precoPorQuilo'] as num?)?.toDouble() ?? 120.0,
          pesoGramas: (m['pesoGramas'] as num?)?.toDouble() ?? 0.0,
          slotAms: (m['slotAms'] as num?)?.toInt() ?? 1,
          colorHex: m['colorHex']?.toString(),
        ));
      }
    }
    if (restoredSlots.isEmpty && prodFils.isNotEmpty) {
      for (final pf in prodFils) {
        final filId = pf['filamentoId']?.toString();
        final match = allFils.where((f) => f['id']?.toString() == filId);
        if (match.isEmpty) continue;
        final f = match.first;
        final pesoInicial = (f['pesoInicialGramas'] as num?)?.toDouble() ?? 1000.0;
        final precoPago = (f['precoPago'] as num?)?.toDouble() ?? 120.0;
        final precoKg = pesoInicial > 0 ? (precoPago / pesoInicial) * 1000.0 : precoPago;
        restoredSlots.add(FilamentCostItem(
          filamentoId: filId,
          nomeCor: '${f['marca']} - ${f['corNome']}',
          material: (f['material'] ?? 'PLA').toString(),
          precoPorQuilo: precoKg,
          pesoGramas: (pf['pesoUtilizadoGramas'] as num?)?.toDouble() ?? 0.0,
          slotAms: (pf['slotAms'] as num?)?.toInt() ?? 1,
          colorHex: f['corHex']?.toString(),
        ));
      }
    }
    filamentosSlots = restoredSlots;

    final restoredIns = <InsumoCostItem>[];
    for (final pi in prodIns) {
      final insId = pi['insumoId']?.toString();
      final match = allIns.where((i) => i['id']?.toString() == insId);
      if (match.isEmpty) continue;
      final ins = match.first;
      final precoPacote = (ins['precoPacotePago'] as num?)?.toDouble() ?? 0.0;
      final qtdComp = (ins['quantidadeComprada'] as num?)?.toInt() ?? 1;
      final custoUnit = qtdComp > 0 ? (precoPacote / qtdComp) : 0.0;
      restoredIns.add(InsumoCostItem(
        insumoId: insId,
        nome: (ins['nome'] ?? 'Insumo').toString(),
        custoUnitario: custoUnit,
        quantidade: (pi['quantidadeUtilizada'] as num?)?.toInt() ?? 1,
      ));
    }
    insumosAdicionados = restoredIns;
  }
}
