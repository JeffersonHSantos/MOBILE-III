import 'dart:convert';
import 'dart:typed_data';

import '../database/db_helper.dart';
import 'image_paste_service.dart';
import 'pricing_calculator_service.dart';
import 'public_quote_service.dart';

class BundleItemSelection {
  final String produtoId;
  final String nome;
  final int quantidade;
  final double precoUnitario;
  final double custoUnitario;
  final bool custoEstimado;
  final int tempoUnitarioMinutos;
  final int estoqueProntoUnidades;
  final Uint8List? thumbnailBytes;

  const BundleItemSelection({
    required this.produtoId,
    required this.nome,
    required this.quantidade,
    required this.precoUnitario,
    required this.custoUnitario,
    this.custoEstimado = false,
    this.tempoUnitarioMinutos = 0,
    this.estoqueProntoUnidades = 0,
    this.thumbnailBytes,
  });

  double get subtotalPreco => precoUnitario * quantidade;
  double get subtotalCusto => custoUnitario * quantidade;
  int get subtotalTempo => tempoUnitarioMinutos * quantidade;

  BundleItemSelection copyWith({
    int? quantidade,
    double? precoUnitario,
    double? custoUnitario,
    bool? custoEstimado,
  }) {
    return BundleItemSelection(
      produtoId: produtoId,
      nome: nome,
      quantidade: quantidade ?? this.quantidade,
      precoUnitario: precoUnitario ?? this.precoUnitario,
      custoUnitario: custoUnitario ?? this.custoUnitario,
      custoEstimado: custoEstimado ?? this.custoEstimado,
      tempoUnitarioMinutos: tempoUnitarioMinutos,
      estoqueProntoUnidades: estoqueProntoUnidades,
      thumbnailBytes: thumbnailBytes,
    );
  }

  Map<String, dynamic> toKitMap() => {
        'produtoId': produtoId,
        'nome': nome,
        'quantidade': quantidade,
        'precoUnitario': double.parse(precoUnitario.toStringAsFixed(2)),
        'custoUnitario': double.parse(custoUnitario.toStringAsFixed(2)),
        'tempoUnitarioMinutos': tempoUnitarioMinutos,
      };
}

class BundleCalculationResult {
  final double somaPrecosOriginais;
  final double custoTotalMinimo;
  final double descontoMaximoSeguroValor;
  final double descontoMaximoSeguroPercentual;
  final double descontoAplicadoValor;
  final double descontoAplicadoPercentual;
  final bool bloqueadoPeloCusto;
  final double precoFinalConjunto;
  final double lucroLiquidoEstimado;
  final double margemSobreCustoPercentual;
  final int tempoTotalMinutos;
  final int totalPecasNoConjunto;
  final int kitsMontaveisEmPrateleira;

  const BundleCalculationResult({
    required this.somaPrecosOriginais,
    required this.custoTotalMinimo,
    required this.descontoMaximoSeguroValor,
    required this.descontoMaximoSeguroPercentual,
    required this.descontoAplicadoValor,
    required this.descontoAplicadoPercentual,
    required this.bloqueadoPeloCusto,
    required this.precoFinalConjunto,
    required this.lucroLiquidoEstimado,
    required this.margemSobreCustoPercentual,
    required this.tempoTotalMinutos,
    required this.totalPecasNoConjunto,
    required this.kitsMontaveisEmPrateleira,
  });
}

/// Motor de cálculo e persistência de Conjuntos (Kits) a partir de peças do Catálogo/Estoque,
/// com trava rígida que impede o desconto de ultrapassar o valor de custo total das peças.
class BundleService {
  static Map<String, dynamic> parseExtra(Map<String, dynamic> produto) {
    final raw = produto['fichaTecnicaJson']?.toString();
    if (raw == null || raw.trim().isEmpty) return {};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
    } catch (_) {}
    return {};
  }

  static bool isKitProduct(Map<String, dynamic> produto) {
    final extra = parseExtra(produto);
    return extra['isKit'] == true;
  }

  static List<PublicQuoteKitItem> extractPublicKitItems(Map<String, dynamic> produto) {
    final extra = parseExtra(produto);
    final rawList = extra['kitItems'];
    if (rawList is! List) return const [];
    final out = <PublicQuoteKitItem>[];
    for (final item in rawList) {
      if (item is Map) {
        final m = Map<String, dynamic>.from(item);
        out.add(PublicQuoteKitItem(
          nome: (m['nome'] ?? 'Peça 3D').toString(),
          quantidade: ((m['quantidade'] as num?)?.toInt() ?? 1).clamp(1, 9999),
          precoUnitario: (m['precoUnitario'] as num?)?.toDouble() ?? 0.0,
        ));
      }
    }
    return out;
  }

  /// Obtém o custo unitário real salvo na precificação (ou estima a partir da margem salva).
  static ({double custoUnitario, bool estimado}) extractProductCost(Map<String, dynamic> produto) {
    final extra = parseExtra(produto);
    final precoUnit = (produto['precoVendaSugerido'] as num?)?.toDouble() ?? 0.0;

    final savedUnitCost = (extra['custoBaseUnitario'] as num?)?.toDouble();
    if (savedUnitCost != null && savedUnitCost > 0) {
      return (custoUnitario: savedUnitCost, estimado: false);
    }

    final savedTotalCost = (extra['custoBaseTotal'] as num?)?.toDouble();
    final pecasMesa = ((produto['quantidadePecasNaMesa'] as num?)?.toInt() ?? 1).clamp(1, 9999);
    if (savedTotalCost != null && savedTotalCost > 0) {
      return (custoUnitario: savedTotalCost / pecasMesa, estimado: false);
    }

    final margem = (extra['margemLucro'] as num?)?.toDouble();
    if (margem != null && margem >= 0 && precoUnit > 0) {
      return (custoUnitario: precoUnit / (1.0 + (margem / 100.0)), estimado: true);
    }

    return (custoUnitario: precoUnit * 0.50, estimado: true);
  }

  /// Calcula soma, piso de custo, desconto máximo seguro e preço final blindado do conjunto.
  static BundleCalculationResult calculate({
    required List<BundleItemSelection> items,
    double descontoPercentualSolicitado = 0.0,
    double? descontoValorSolicitado,
    CommercialRoundingMode roundingMode = CommercialRoundingMode.none,
  }) {
    if (items.isEmpty) {
      return const BundleCalculationResult(
        somaPrecosOriginais: 0,
        custoTotalMinimo: 0,
        descontoMaximoSeguroValor: 0,
        descontoMaximoSeguroPercentual: 0,
        descontoAplicadoValor: 0,
        descontoAplicadoPercentual: 0,
        bloqueadoPeloCusto: false,
        precoFinalConjunto: 0,
        lucroLiquidoEstimado: 0,
        margemSobreCustoPercentual: 0,
        tempoTotalMinutos: 0,
        totalPecasNoConjunto: 0,
        kitsMontaveisEmPrateleira: 0,
      );
    }

    double somaPrecos = 0.0;
    double custoMinimo = 0.0;
    int tempoTotal = 0;
    int totalPecas = 0;
    int? kitsPrateleira;

    for (final item in items) {
      final q = item.quantidade.clamp(1, 9999);
      somaPrecos += item.precoUnitario * q;
      custoMinimo += item.custoUnitario * q;
      tempoTotal += item.tempoUnitarioMinutos * q;
      totalPecas += q;
      final disponiveisParaItem = item.estoqueProntoUnidades ~/ q;
      kitsPrateleira = kitsPrateleira == null
          ? disponiveisParaItem
          : (disponiveisParaItem < kitsPrateleira ? disponiveisParaItem : kitsPrateleira);
    }

    // Garante que o piso de custo nunca seja negativo nem maior que a soma original em casos degenerados
    final custoSeguro = custoMinimo.clamp(0.0, double.infinity);
    final descontoMaxValor = (somaPrecos - custoSeguro).clamp(0.0, somaPrecos);
    final descontoMaxPct = somaPrecos > 0 ? (descontoMaxValor / somaPrecos) * 100.0 : 0.0;

    final double solicitadoValor = descontoValorSolicitado != null
        ? descontoValorSolicitado.clamp(0.0, double.infinity)
        : (somaPrecos * (descontoPercentualSolicitado.clamp(0.0, 100.0) / 100.0));

    final bool bloqueado = solicitadoValor > descontoMaxValor + 0.009;
    final double descontoBrutoAplicado = solicitadoValor.clamp(0.0, descontoMaxValor);

    double precoFinal = (somaPrecos - descontoBrutoAplicado).clamp(custoSeguro, double.infinity);
    if (roundingMode != CommercialRoundingMode.none && precoFinal > 0) {
      final rounded = PricingCalculatorService.applyCommercialRounding(precoFinal, roundingMode);
      // Aplica o arredondamento comercial somente se respeitar o piso de custo e não exceder a soma original
      if (rounded >= custoSeguro && rounded <= somaPrecos + 0.99) {
        precoFinal = rounded;
      }
    }
    if (precoFinal < custoSeguro) {
      precoFinal = custoSeguro;
    }

    final descontoEfetivoValor = (somaPrecos - precoFinal).clamp(0.0, somaPrecos);
    final descontoEfetivoPct = somaPrecos > 0 ? (descontoEfetivoValor / somaPrecos) * 100.0 : 0.0;
    final lucroLiquido = (precoFinal - custoSeguro).clamp(0.0, double.infinity);
    final margemPct = custoSeguro > 0 ? (lucroLiquido / custoSeguro) * 100.0 : 0.0;

    return BundleCalculationResult(
      somaPrecosOriginais: somaPrecos,
      custoTotalMinimo: custoSeguro,
      descontoMaximoSeguroValor: descontoMaxValor,
      descontoMaximoSeguroPercentual: descontoMaxPct,
      descontoAplicadoValor: descontoEfetivoValor,
      descontoAplicadoPercentual: descontoEfetivoPct,
      bloqueadoPeloCusto: bloqueado,
      precoFinalConjunto: precoFinal,
      lucroLiquidoEstimado: lucroLiquido,
      margemSobreCustoPercentual: margemPct,
      tempoTotalMinutos: tempoTotal,
      totalPecasNoConjunto: totalPecas,
      kitsMontaveisEmPrateleira: kitsPrateleira ?? 0,
    );
  }

  /// Salva ou atualiza um Conjunto (Kit) na tabela `produtos` (sincroniza automaticamente na nuvem e backup).
  static Future<Map<String, dynamic>> saveKitToCatalog({
    String? existingKitId,
    required String nome,
    required List<BundleItemSelection> items,
    required BundleCalculationResult calc,
    Uint8List? thumbnailBytes,
    String? codigoBarras,
    String canalNome = 'Venda Direta',
    String formaPagamento = 'Pix',
  }) async {
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final kitId = (existingKitId != null && existingKitId.trim().isNotEmpty)
        ? existingKitId.trim()
        : 'kit_$nowMs';
    final ean = (codigoBarras != null && codigoBarras.trim().isNotEmpty)
        ? codigoBarras.trim()
        : 'KIT3D${nowMs.toString().substring(7)}';

    final resumoItens = items.map((i) => '${i.quantidade}x ${i.nome}').join(' + ');
    final encodedThumb = ImagePasteService.encodeBase64IfValid(thumbnailBytes);

    final extraPayload = <String, dynamic>{
      'isKit': true,
      'kitItems': items.map((i) => i.toKitMap()).toList(),
      'valorOriginalSoma': double.parse(calc.somaPrecosOriginais.toStringAsFixed(2)),
      'custoTotalKit': double.parse(calc.custoTotalMinimo.toStringAsFixed(2)),
      'custoBaseUnitario': double.parse(calc.custoTotalMinimo.toStringAsFixed(2)),
      'custoBaseTotal': double.parse(calc.custoTotalMinimo.toStringAsFixed(2)),
      'descontoValor': double.parse(calc.descontoAplicadoValor.toStringAsFixed(2)),
      'descontoPercentual': double.parse(calc.descontoAplicadoPercentual.toStringAsFixed(1)),
      'resumoMateriais': 'Conjunto: $resumoItens',
      'canalNome': canalNome,
      'formaPagamento': formaPagamento,
      'valorMesaTotal': double.parse(calc.precoFinalConjunto.toStringAsFixed(2)),
      'thumbnailBase64': ?encodedThumb,
    };

    final record = <String, dynamic>{
      'id': kitId,
      'nome': nome.trim(),
      'impressoraPadraoId': null,
      'tempoImpressaoMinutos': calc.tempoTotalMinutos,
      'tempoMaoDeObraMinutos': 0,
      'pesoPurgaSuporteGramas': 0.0,
      'quantidadeTrocasFilamento': 0,
      'estoqueProntoUnidades': calc.kitsMontaveisEmPrateleira,
      'precoVendaSugerido': double.parse(calc.precoFinalConjunto.toStringAsFixed(2)),
      'codigoBarrasProduto': ean,
      'arquivoFatiadoNome': 'Conjunto (${calc.totalPecasNoConjunto} peças)',
      'quantidadePecasNaMesa': 1,
      'fichaTecnicaJson': jsonEncode(extraPayload),
    };

    if (existingKitId != null && existingKitId.trim().isNotEmpty) {
      await DbHelper.update('produtos', record, kitId);
    } else {
      await DbHelper.insert('produtos', record);
    }
    return record;
  }

  /// Dá baixa na venda de `quantidadeKits` conjuntos, descontando cada peça do estoque pronto e lançando no caixa.
  static Future<void> registrarVendaConjunto({
    required Map<String, dynamic> kitProduto,
    required int quantidadeKits,
    required double valorUnitarioKit,
  }) async {
    final extra = parseExtra(kitProduto);
    final rawItems = extra['kitItems'];
    if (rawItems is List) {
      for (final raw in rawItems) {
        if (raw is! Map) continue;
        final m = Map<String, dynamic>.from(raw);
        final prodId = (m['produtoId'] ?? '').toString();
        final qtdPorKit = ((m['quantidade'] as num?)?.toInt() ?? 1).clamp(1, 9999);
        if (prodId.isEmpty) continue;
        final comp = await DbHelper.getById('produtos', prodId);
        if (comp == null) continue;
        final atual = (comp['estoqueProntoUnidades'] as num?)?.toInt() ?? 0;
        final updatedComp = Map<String, dynamic>.from(comp);
        updatedComp['estoqueProntoUnidades'] = (atual - (qtdPorKit * quantidadeKits)).clamp(0, 999999);
        await DbHelper.update('produtos', updatedComp, prodId);
      }
    }

    final totalVenda = valorUnitarioKit * quantidadeKits;
    await DbHelper.insert('movimentacoes_caixa', {
      'tipo': 'ENTRADA',
      'categoria': 'VENDA',
      'referenciaId': kitProduto['id'],
      'descricao': 'Venda Conjunto: ${quantidadeKits}x ${kitProduto['nome'] ?? 'Conjunto 3D'}',
      'valor': totalVenda,
      'dataMovimentacao': DateTime.now().toIso8601String(),
      'status': 'PAGO',
    });
  }
}
