import 'dart:convert';
import 'package:flutter/foundation.dart';

import '../database/db_helper.dart';
import 'bundle_service.dart';
import 'cloud_sync_service.dart';
import 'finance_analytics_service.dart';
import 'image_paste_service.dart';
import 'insumo_catalog_service.dart';
import 'public_quote_service.dart';

/// Serviço central do ciclo de vida de Orçamentos → Pedidos → Produção / Prateleira → Pagamento → Cancelamento.
///
/// Mantém 3 trilhas independentes e consistentes em `vendas`:
/// 1. `statusOrcamento`: `PENDENTE` | `APROVADO` | `RECUSADO` | `CANCELADO` | `EXPIRADO`
/// 2. `statusProducao`: `ORCAMENTO` | `AGUARDANDO_IMPRESSAO` | `IMPRIMINDO` | `CONCLUIDO` | `ATENDIDO_ESTOQUE` | `CANCELADO`
/// 3. `statusPagamento`: `PENDENTE` | `PARCIAL` | `PAGO` | `ESTORNADO`
class OrderWorkflowService {
  static String statusOrcamento(Map<String, dynamic> venda) {
    final raw = (venda['statusOrcamento'] ?? '').toString().trim().toUpperCase();
    return raw.isEmpty ? 'PENDENTE' : raw;
  }

  static String statusProducao(Map<String, dynamic> venda) {
    final raw = (venda['statusProducao'] ?? '').toString().trim().toUpperCase();
    return raw.isEmpty ? 'ORCAMENTO' : raw;
  }

  static String statusPagamento(Map<String, dynamic> venda) {
    final raw = (venda['statusPagamento'] ?? '').toString().trim().toUpperCase();
    if (raw == 'ESTORNADO') return 'ESTORNADO';
    final total = (venda['valorTotal'] as num?)?.toDouble() ?? 0.0;
    final pago = (venda['valorJaPago'] as num?)?.toDouble() ?? 0.0;
    if (raw == 'PAGO' || (total > 0 && pago >= total - 0.009)) return 'PAGO';
    if (raw == 'PARCIAL' || pago > 0.009) return 'PARCIAL';
    return 'PENDENTE';
  }

  static double valorTotal(Map<String, dynamic> venda) {
    return ((venda['valorTotal'] as num?)?.toDouble() ?? 0.0).clamp(0.0, double.infinity);
  }

  static double valorJaPago(Map<String, dynamic> venda) {
    return ((venda['valorJaPago'] as num?)?.toDouble() ?? 0.0).clamp(0.0, double.infinity);
  }

  static double valorRestante(Map<String, dynamic> venda) {
    if (statusPagamento(venda) == 'PAGO') return 0.0;
    return (valorTotal(venda) - valorJaPago(venda)).clamp(0.0, double.infinity);
  }

  static bool isEmProducao(Map<String, dynamic> venda) {
    final st = statusProducao(venda);
    return st == 'AGUARDANDO_IMPRESSAO' || st == 'IMPRIMINDO';
  }

  static bool isProduzidoOuSeparado(Map<String, dynamic> venda) {
    final st = statusProducao(venda);
    return st == 'CONCLUIDO' || st == 'ATENDIDO_ESTOQUE';
  }

  /// Verdadeiro para pedidos APROVADOS que ainda não foram enviados para a fila nem atendidos da prateleira.
  static bool isAguardandoEncaminhamento(Map<String, dynamic> venda) {
    if (statusOrcamento(venda) != 'APROVADO') return false;
    return !isEmProducao(venda) && !isProduzidoOuSeparado(venda);
  }

  static int extractQuantidadePecas(Map<String, dynamic> venda) {
    final explicit = (venda['quantidadePecas'] as num?)?.toInt();
    if (explicit != null && explicit > 0) return explicit.clamp(1, 9999);

    final obs = (venda['observacoes'] ?? '').toString();
    final qtdMatch = RegExp(r'Qtd:\s*(\d+)\s*un', caseSensitive: false).firstMatch(obs);
    if (qtdMatch != null) {
      return (int.tryParse(qtdMatch.group(1)!) ?? 1).clamp(1, 9999);
    }
    return 1;
  }

  static String extractTituloItem(Map<String, dynamic> venda) {
    final obs = (venda['observacoes'] ?? '').toString();
    final match = RegExp(r'Item:\s*([^|]+)').firstMatch(obs);
    if (match != null && match.group(1)!.trim().isNotEmpty) {
      return match.group(1)!.trim();
    }
    return (venda['codigoOrcamento'] ?? 'Projeto 3D').toString();
  }

  static int extractTempoMinutos(Map<String, dynamic> venda) {
    final obs = (venda['observacoes'] ?? '').toString();
    final match = RegExp(r'Tempo:\s*(\d+)\s*min', caseSensitive: false).firstMatch(obs);
    if (match != null) {
      return int.tryParse(match.group(1)!) ?? 0;
    }
    return 0;
  }

  static String extractMateriaisResumo(Map<String, dynamic> venda) {
    final obs = (venda['observacoes'] ?? '').toString();
    final match = RegExp(r'Filamentos:\s*([^|]+)').firstMatch(obs);
    if (match != null && match.group(1)!.trim().isNotEmpty) {
      return match.group(1)!.trim();
    }
    return '';
  }

  /// Localiza o produto/conjunto do catálogo vinculado ao orçamento (por `produtoId` ou nome exato legado).
  static Map<String, dynamic>? resolveLinkedCatalogProduct(
    Map<String, dynamic> venda,
    List<Map<String, dynamic>> produtos,
  ) {
    final prodId = (venda['produtoId'] ?? '').toString().trim();
    if (prodId.isNotEmpty) {
      for (final p in produtos) {
        if (p['id']?.toString() == prodId) return p;
      }
    }

    // Fallback para orçamentos legados compartilhados do Catálogo antes da coluna `produtoId`
    final titulo = extractTituloItem(venda).trim().toLowerCase();
    if (titulo.isEmpty) return null;
    for (final p in produtos) {
      final nome = (p['nome'] ?? '').toString().trim().toLowerCase();
      if (nome.isNotEmpty && nome == titulo) {
        return p;
      }
    }
    return null;
  }

  /// Localiza o insumo (acessório) do catálogo vinculado ao orçamento (`produtoId == 'insumo_<id>'`).
  static Map<String, dynamic>? resolveLinkedCatalogInsumo(
    Map<String, dynamic> venda,
    List<Map<String, dynamic>> insumos,
  ) {
    final insId = InsumoCatalogService.extractInsumoIdFromProductId(venda['produtoId']);
    if (insId == null) return null;
    for (final ins in insumos) {
      if (ins['id']?.toString() == insId) return ins;
    }
    return null;
  }

  /// Verdadeiro quando o orçamento refere-se a um insumo (acessório) avulso do Catálogo.
  static bool isLinkedInsumoQuote(Map<String, dynamic> venda) {
    return InsumoCatalogService.extractInsumoIdFromProductId(venda['produtoId']) != null;
  }

  /// Retorna o saldo pronto em prateleira (para conjuntos, calcula ao vivo a partir das peças e insumos componentes).
  static int getAvailableStock(
    Map<String, dynamic> produto,
    List<Map<String, dynamic>> allProdutos, {
    List<Map<String, dynamic>>? allInsumos,
  }) {
    if (!BundleService.isKitProduct(produto)) {
      return ((produto['estoqueProntoUnidades'] as num?)?.toInt() ?? 0).clamp(0, 999999);
    }

    final extra = BundleService.parseExtra(produto);
    final rawItems = extra['kitItems'];
    if (rawItems is! List || rawItems.isEmpty) {
      return ((produto['estoqueProntoUnidades'] as num?)?.toInt() ?? 0).clamp(0, 999999);
    }

    int? minKits;
    for (final raw in rawItems) {
      if (raw is! Map) continue;
      final m = Map<String, dynamic>.from(raw);
      final qtdPorKit = ((m['quantidade'] as num?)?.toInt() ?? 1).clamp(1, 9999);
      final linkedInsId = BundleService.extractKitItemInsumoId(m);
      if (linkedInsId != null) {
        if (allInsumos != null) {
          final matchIns = allInsumos.where((i) => i['id']?.toString() == linkedInsId);
          final insStock = matchIns.isNotEmpty
              ? ((matchIns.first['quantidadeAtual'] as num?)?.toInt() ?? 0).clamp(0, 999999)
              : 0;
          final possible = insStock ~/ qtdPorKit;
          minKits = minKits == null ? possible : (possible < minKits ? possible : minKits);
        }
        continue;
      }
      final compId = (m['produtoId'] ?? '').toString();
      if (compId.isEmpty) continue;
      final match = allProdutos.where((p) => p['id']?.toString() == compId);
      final compStock = match.isNotEmpty
          ? ((match.first['estoqueProntoUnidades'] as num?)?.toInt() ?? 0).clamp(0, 999999)
          : 0;
      final possible = compStock ~/ qtdPorKit;
      minKits = minKits == null ? possible : (possible < minKits ? possible : minKits);
    }
    return minKits ?? ((produto['estoqueProntoUnidades'] as num?)?.toInt() ?? 0).clamp(0, 999999);
  }

  /// Monta a receita proporcional de filamentos e insumos de um produto (ou conjunto) do catálogo.
  static Future<({List<Map<String, dynamic>> filamentos, List<Map<String, dynamic>> insumos})>
      buildRecipeForCatalogProduct(
    Map<String, dynamic> produto, {
    int quantidade = 1,
    List<Map<String, dynamic>>? allProdutosCache,
    List<Map<String, dynamic>>? allProdFilsCache,
    List<Map<String, dynamic>>? allProdInsCache,
    List<Map<String, dynamic>>? allFilsCache,
    List<Map<String, dynamic>>? allInsCache,
  }) async {
    final qtd = quantidade.clamp(1, 9999);
    final allProdutos = allProdutosCache ?? await DbHelper.getAll('produtos');
    final allProdFils = allProdFilsCache ?? await DbHelper.getAll('produto_filamentos');
    final allProdIns = allProdInsCache ?? await DbHelper.getAll('produto_insumos');
    final allFils = allFilsCache ?? await DbHelper.getAll('filamentos');
    final allIns = allInsCache ?? await DbHelper.getAll('insumos');

    final Map<String, double> filWeightById = {};
    final Map<String, String> filNameById = {};
    final Map<String, int> insQtyById = {};
    final Map<String, String> insNameById = {};

    String resolveFilName(String filId, [String? fallback]) {
      final m = allFils.where((f) => f['id']?.toString() == filId);
      if (m.isNotEmpty) {
        final f = m.first;
        return '${f['marca'] ?? ''} - ${f['corNome'] ?? ''}'.trim();
      }
      return fallback ?? 'Filamento';
    }

    String resolveInsName(String insId, [String? fallback]) {
      final m = allIns.where((i) => i['id']?.toString() == insId);
      if (m.isNotEmpty) {
        return (m.first['nome'] ?? fallback ?? 'Insumo').toString();
      }
      return fallback ?? 'Insumo';
    }

    void collectSingle(Map<String, dynamic> prod, int units) {
      final prodId = (prod['id'] ?? '').toString();
      final pecasMesa = ((prod['quantidadePecasNaMesa'] as num?)?.toInt() ?? 1).clamp(1, 9999);
      final pesoPurgaMesa = (prod['pesoPurgaSuporteGramas'] as num?)?.toDouble() ?? 0.0;
      final fator = units / pecasMesa;

      final prodFils = allProdFils.where((pf) => pf['produtoId']?.toString() == prodId).toList();
      final extra = BundleService.parseExtra(prod);

      bool purgaAplicada = false;
      if (prodFils.isNotEmpty) {
        for (final pf in prodFils) {
          final filId = (pf['filamentoId'] ?? '').toString();
          final pesoMesa = (pf['pesoUtilizadoGramas'] as num?)?.toDouble() ?? 0.0;
          if (filId.isEmpty || filId.startsWith('manual_') || pesoMesa <= 0) continue;
          double pesoComPurga = pesoMesa;
          if (!purgaAplicada && pesoPurgaMesa > 0) {
            pesoComPurga += pesoPurgaMesa;
            purgaAplicada = true;
          }
          final pesoFinal = pesoComPurga * fator;
          if (pesoFinal > 0) {
            filWeightById[filId] = (filWeightById[filId] ?? 0.0) + pesoFinal;
            filNameById[filId] = resolveFilName(filId);
          }
        }
      } else if (extra['filamentosSnapshot'] is List) {
        for (final raw in (extra['filamentosSnapshot'] as List)) {
          if (raw is! Map) continue;
          final filId = (raw['filamentoId'] ?? '').toString();
          final pesoMesa = (raw['pesoGramas'] as num?)?.toDouble() ?? 0.0;
          if (filId.isEmpty || filId.startsWith('manual_') || pesoMesa <= 0) continue;
          double pesoComPurga = pesoMesa;
          if (!purgaAplicada && pesoPurgaMesa > 0) {
            pesoComPurga += pesoPurgaMesa;
            purgaAplicada = true;
          }
          final pesoFinal = pesoComPurga * fator;
          if (pesoFinal > 0) {
            filWeightById[filId] = (filWeightById[filId] ?? 0.0) + pesoFinal;
            filNameById[filId] = resolveFilName(filId, raw['nomeCor']?.toString());
          }
        }
      }

      final prodIns = allProdIns.where((pi) => pi['produtoId']?.toString() == prodId);
      for (final pi in prodIns) {
        final insId = (pi['insumoId'] ?? '').toString();
        final qtdMesa = (pi['quantidadeUtilizada'] as num?)?.toInt() ?? 0;
        if (insId.isEmpty || qtdMesa <= 0) continue;
        final qtdFinal = (qtdMesa * fator).round();
        if (qtdFinal > 0) {
          insQtyById[insId] = (insQtyById[insId] ?? 0) + qtdFinal;
          insNameById[insId] = resolveInsName(insId);
        }
      }
    }

    if (BundleService.isKitProduct(produto)) {
      final extra = BundleService.parseExtra(produto);
      final rawItems = extra['kitItems'];
      if (rawItems is List) {
        for (final raw in rawItems) {
          if (raw is! Map) continue;
          final m = Map<String, dynamic>.from(raw);
          final qtdPorKit = ((m['quantidade'] as num?)?.toInt() ?? 1).clamp(1, 9999);
          final linkedInsId = BundleService.extractKitItemInsumoId(m);
          if (linkedInsId != null) {
            insQtyById[linkedInsId] = (insQtyById[linkedInsId] ?? 0) + (qtdPorKit * qtd);
            insNameById[linkedInsId] = resolveInsName(linkedInsId, m['nome']?.toString());
            continue;
          }
          final compId = (m['produtoId'] ?? '').toString();
          final match = allProdutos.where((p) => p['id']?.toString() == compId);
          if (match.isNotEmpty) {
            collectSingle(match.first, qtdPorKit * qtd);
          }
        }
      }
    } else {
      collectSingle(produto, qtd);
    }

    final filamentos = filWeightById.entries
        .map((e) => <String, dynamic>{
              'filamentoId': e.key,
              'nome': filNameById[e.key] ?? 'Filamento',
              'pesoGramas': double.parse(e.value.toStringAsFixed(2)),
            })
        .toList();

    final insumos = insQtyById.entries
        .map((e) => <String, dynamic>{
              'insumoId': e.key,
              'nome': insNameById[e.key] ?? 'Insumo',
              'quantidade': e.value,
            })
        .toList();

    return (filamentos: filamentos, insumos: insumos);
  }

  /// Cria um orçamento (`vendas`) a partir de um produto ou conjunto do Catálogo, preservando vínculo e receita.
  static Future<({String vendaId, String codigoOrcamento})> createQuoteFromCatalogProduct({
    required Map<String, dynamic> produto,
    required double valorTotal,
    required int validadeDias,
    required String observacoes,
    double descontoAplicado = 0.0,
    int quantidadePecas = 1,
    Uint8List? thumbnailBytes,
    String? clienteId,
    String canalVendaId = 'canal_1',
    String formaPagamentoId = 'fp_1',
  }) async {
    final recipe = await buildRecipeForCatalogProduct(
      produto,
      quantidade: quantidadePecas,
    );
    final tables = await Future.wait([
      DbHelper.getAll('filamentos'),
      DbHelper.getAll('insumos'),
      DbHelper.getAll('impressoras'),
      DbHelper.getAll('configuracoes_gerais'),
    ]);
    final composicaoJson = FinanceAnalyticsService.buildCatalogSaleCompositionJson(
      produto: produto,
      recipeFilamentos: recipe.filamentos,
      recipeInsumos: recipe.insumos,
      allFilamentos: tables[0],
      allInsumos: tables[1],
      allImpressoras: tables[2],
      configGeral: tables[3].isNotEmpty ? tables[3].first : null,
      valorTotal: valorTotal,
      quantidadePecas: quantidadePecas,
    );
    final stamp = DateTime.now().millisecondsSinceEpoch.toString();
    final vendaId = 'venda_$stamp';
    final codigo = 'ORC-${stamp.substring(stamp.length - 6)}';
    final encodedThumb = ImagePasteService.encodeBase64IfValid(thumbnailBytes);

    await DbHelper.insert('vendas', {
      'id': vendaId,
      'codigoOrcamento': codigo,
      'clienteId': clienteId,
      'canalVendaId': canalVendaId,
      'formaPagamentoId': formaPagamentoId,
      'dataCriacao': DateTime.now().toIso8601String(),
      'dataValidade': DateTime.now().add(Duration(days: validadeDias.clamp(1, 365))).toIso8601String(),
      'valorTotal': valorTotal,
      'descontoAplicado': descontoAplicado,
      'valorJaPago': 0.0,
      'statusOrcamento': 'PENDENTE',
      'statusProducao': 'ORCAMENTO',
      'statusPagamento': 'PENDENTE',
      'observacoes': observacoes,
      'filamentosJson': jsonEncode(recipe.filamentos),
      'insumosJson': jsonEncode(recipe.insumos),
      'composicaoCustosJson': composicaoJson,
      'produtoId': produto['id']?.toString(),
      'quantidadePecas': quantidadePecas.clamp(1, 9999),
      'thumbnailBase64': ?encodedThumb,
    });
    CloudSyncService.dataVersion.value++;
    return (vendaId: vendaId, codigoOrcamento: codigo);
  }

  /// Cria um orçamento (`vendas`) a partir de um insumo/acessório avulso do Catálogo.
  static Future<({String vendaId, String codigoOrcamento})> createQuoteFromCatalogInsumo({
    required Map<String, dynamic> insumo,
    required double valorTotal,
    required int validadeDias,
    required String observacoes,
    int quantidade = 1,
    Uint8List? thumbnailBytes,
    String? clienteId,
    String canalVendaId = 'canal_1',
    String formaPagamentoId = 'fp_1',
  }) async {
    final qtd = quantidade.clamp(1, 9999);
    final insId = (insumo['id'] ?? '').toString();
    final insNome = (insumo['nome'] ?? 'Acessório').toString();
    final custoUnit = InsumoCatalogService.unitCost(insumo);
    final custoTotal = double.parse((custoUnit * qtd).toStringAsFixed(2));
    final lucro = (valorTotal - custoTotal).clamp(0.0, double.infinity);

    final composicaoJson = SaleCostComposition(
      tempoMinutos: 0,
      custoInsumos: custoTotal,
      lucroLiquido: lucro,
      estimado: false,
    ).encode();

    final stamp = DateTime.now().millisecondsSinceEpoch.toString();
    final vendaId = 'venda_$stamp';
    final codigo = 'ORC-${stamp.substring(stamp.length - 6)}';
    final encodedThumb = ImagePasteService.encodeBase64IfValid(thumbnailBytes);

    await DbHelper.insert('vendas', {
      'id': vendaId,
      'codigoOrcamento': codigo,
      'clienteId': clienteId,
      'canalVendaId': canalVendaId,
      'formaPagamentoId': formaPagamentoId,
      'dataCriacao': DateTime.now().toIso8601String(),
      'dataValidade': DateTime.now().add(Duration(days: validadeDias.clamp(1, 365))).toIso8601String(),
      'valorTotal': valorTotal,
      'descontoAplicado': 0.0,
      'valorJaPago': 0.0,
      'statusOrcamento': 'PENDENTE',
      'statusProducao': 'ORCAMENTO',
      'statusPagamento': 'PENDENTE',
      'observacoes': observacoes,
      'filamentosJson': '[]',
      'insumosJson': jsonEncode([
        {'insumoId': insId, 'nome': insNome, 'quantidade': qtd},
      ]),
      'composicaoCustosJson': composicaoJson,
      'produtoId': InsumoCatalogService.catalogProductIdForInsumo(insId),
      'quantidadePecas': qtd,
      'thumbnailBase64': ?encodedThumb,
    });
    CloudSyncService.dataVersion.value++;
    return (vendaId: vendaId, codigoOrcamento: codigo);
  }

  /// Envia um pedido aprovado para a Fila de Produção, recuperando receita/produto do catálogo quando necessário.
  static Future<({bool created, String message})> sendApprovedQuoteToProduction(
    Map<String, dynamic> orcamento, {
    String? impressoraIdOverride,
  }) async {
    final orcamentoId = (orcamento['id'] ?? '').toString();
    if (orcamentoId.isEmpty) {
      return (created: false, message: 'Orçamento inválido.');
    }

    final fetched = await Future.wait([
      DbHelper.getAll('historico_producao'),
      DbHelper.getAll('produtos'),
      DbHelper.getAll('impressoras'),
    ]);
    final existingProds = fetched[0];
    final produtos = fetched[1];
    final imps = fetched[2];

    final alreadyActive = existingProds.any(
      (p) =>
          p['vendaId']?.toString() == orcamentoId &&
          (p['status'] == 'AGUARDANDO_IMPRESSAO' || p['status'] == 'IMPRIMINDO'),
    );
    if (alreadyActive) {
      return (created: false, message: 'Este pedido já possui uma ordem ativa na Fila de Produção.');
    }

    final linkedProd = resolveLinkedCatalogProduct(orcamento, produtos);
    final qtd = extractQuantidadePecas(orcamento);

    final updated = Map<String, dynamic>.from(orcamento);
    updated['statusOrcamento'] = 'APROVADO';
    updated['statusProducao'] = 'AGUARDANDO_IMPRESSAO';
    updated['quantidadePecas'] = qtd;

    if (linkedProd != null) {
      updated['produtoId'] ??= linkedProd['id']?.toString();
      final hasFils = _hasJsonItems(updated['filamentosJson']);
      final hasIns = _hasJsonItems(updated['insumosJson']);
      if (!hasFils || !hasIns) {
        final recipe = await buildRecipeForCatalogProduct(
          linkedProd,
          quantidade: qtd,
          allProdutosCache: produtos,
        );
        if (!hasFils && recipe.filamentos.isNotEmpty) {
          updated['filamentosJson'] = jsonEncode(recipe.filamentos);
        }
        if (!hasIns && recipe.insumos.isNotEmpty) {
          updated['insumosJson'] = jsonEncode(recipe.insumos);
        }
      }
    }

    final linkedImpId = linkedProd?['impressoraPadraoId']?.toString();
    final hasLinkedImp = linkedImpId != null && imps.any((i) => i['id']?.toString() == linkedImpId);
    final resolvedImpId = (impressoraIdOverride != null && impressoraIdOverride.trim().isNotEmpty)
        ? impressoraIdOverride.trim()
        : (hasLinkedImp ? linkedImpId : (imps.isNotEmpty ? imps.first['id'].toString() : 'imp_1'));

    await DbHelper.insert('historico_producao', {
      'vendaId': orcamentoId,
      'produtoId': (updated['produtoId'] ?? orcamentoId).toString(),
      'impressoraId': resolvedImpId,
      'dataProducao': DateTime.now().toIso8601String(),
      'quantidadeProduzida': qtd,
      'status': 'AGUARDANDO_IMPRESSAO',
      'custoTotalProducao': valorTotal(updated),
      'observacoes': updated['observacoes'] ?? 'Enviado de Orçamentos Aprovados',
    });

    await DbHelper.update('vendas', updated, orcamentoId);

    CloudSyncService.dataVersion.value++;
    return (
      created: true,
      message: 'Pedido enviado para a Fila de Produção!',
    );
  }

  /// Atende um pedido aprovado usando peças prontas do estoque do Catálogo (ou insumos acessórios em estoque).
  static Future<({bool ok, String message})> fulfillApprovedQuoteFromStock(
    Map<String, dynamic> orcamento,
  ) async {
    final orcamentoId = (orcamento['id'] ?? '').toString();
    final qtd = extractQuantidadePecas(orcamento);

    final linkedInsId = InsumoCatalogService.extractInsumoIdFromProductId(orcamento['produtoId']);
    if (linkedInsId != null) {
      final insumo = await DbHelper.getById('insumos', linkedInsId);
      if (insumo == null) {
        return (ok: false, message: 'Acessório vinculado não encontrado no estoque.');
      }
      final disponivelIns = ((insumo['quantidadeAtual'] as num?)?.toInt() ?? 0).clamp(0, 999999);
      if (disponivelIns < qtd) {
        return (
          ok: false,
          message: 'Estoque insuficiente do acessório ($disponivelIns un disponível para $qtd un necessária(s)).',
        );
      }
      await DbHelper.darBaixaEstoqueInsumo(insumoId: linkedInsId, quantidade: qtd);
      final updated = Map<String, dynamic>.from(orcamento);
      updated['statusOrcamento'] = 'APROVADO';
      updated['statusProducao'] = 'ATENDIDO_ESTOQUE';
      updated['quantidadePecas'] = qtd;
      await DbHelper.update('vendas', updated, orcamentoId);
      CloudSyncService.dataVersion.value++;
      return (
        ok: true,
        message: 'Acessório separado do estoque (-$qtd un de "${insumo['nome']}"). Confirme o pagamento quando receber!',
      );
    }

    final produtos = await DbHelper.getAll('produtos');
    final allInsumos = await DbHelper.getAll('insumos');
    final linkedProd = resolveLinkedCatalogProduct(orcamento, produtos);
    if (linkedProd == null) {
      return (ok: false, message: 'Este orçamento não está vinculado a um produto do Catálogo.');
    }

    final disponivel = getAvailableStock(linkedProd, produtos, allInsumos: allInsumos);
    if (disponivel < qtd) {
      return (
        ok: false,
        message: 'Estoque insuficiente na prateleira ($disponivel un disponível para $qtd un necessária(s)). Envie para a Fila de Produção.',
      );
    }

    if (BundleService.isKitProduct(linkedProd)) {
      final extra = BundleService.parseExtra(linkedProd);
      final rawItems = extra['kitItems'];
      if (rawItems is List) {
        for (final raw in rawItems) {
          if (raw is! Map) continue;
          final m = Map<String, dynamic>.from(raw);
          final qtdPorKit = ((m['quantidade'] as num?)?.toInt() ?? 1).clamp(1, 9999);
          final linkedCompInsId = BundleService.extractKitItemInsumoId(m);
          if (linkedCompInsId != null) {
            await DbHelper.darBaixaEstoqueInsumo(
              insumoId: linkedCompInsId,
              quantidade: qtdPorKit * qtd,
            );
            continue;
          }
          final compId = (m['produtoId'] ?? '').toString();
          if (compId.isEmpty) continue;
          final comp = await DbHelper.getById('produtos', compId);
          if (comp == null) continue;
          final atual = (comp['estoqueProntoUnidades'] as num?)?.toInt() ?? 0;
          final upComp = Map<String, dynamic>.from(comp);
          upComp['estoqueProntoUnidades'] = (atual - (qtdPorKit * qtd)).clamp(0, 999999);
          await DbHelper.update('produtos', upComp, compId);
        }
      }
      final refreshed = await DbHelper.getAll('produtos');
      final refreshedIns = await DbHelper.getAll('insumos');
      final novoKitEstoque = getAvailableStock(linkedProd, refreshed, allInsumos: refreshedIns);
      final upKit = Map<String, dynamic>.from(linkedProd);
      upKit['estoqueProntoUnidades'] = novoKitEstoque;
      await DbHelper.update('produtos', upKit, linkedProd['id'].toString());
    } else {
      final atual = (linkedProd['estoqueProntoUnidades'] as num?)?.toInt() ?? 0;
      final upProd = Map<String, dynamic>.from(linkedProd);
      upProd['estoqueProntoUnidades'] = (atual - qtd).clamp(0, 999999);
      await DbHelper.update('produtos', upProd, linkedProd['id'].toString());
    }

    final updated = Map<String, dynamic>.from(orcamento);
    updated['statusOrcamento'] = 'APROVADO';
    updated['statusProducao'] = 'ATENDIDO_ESTOQUE';
    updated['produtoId'] = linkedProd['id']?.toString();
    updated['quantidadePecas'] = qtd;
    await DbHelper.update('vendas', updated, orcamentoId);

    CloudSyncService.dataVersion.value++;
    return (
      ok: true,
      message: 'Pronta entrega separada (-$qtd un de "${linkedProd['nome']}"). Confirme o pagamento quando receber!',
    );
  }

  /// Registra um pagamento (sinal, parcela ou quitação total) de forma independente da produção e lança SOMENTE o valor recebido agora no Caixa.
  static Future<({double valorRegistrado, double novoTotalPago, String novoStatusPagamento})>
      registerPayment({
    required String vendaId,
    required double valorRecebidoAgora,
    String? formaPagamentoId,
    String? formaPagamentoNome,
  }) async {
    final venda = await DbHelper.getById('vendas', vendaId);
    if (venda == null || valorRecebidoAgora <= 0.004) {
      return (valorRegistrado: 0.0, novoTotalPago: 0.0, novoStatusPagamento: 'PENDENTE');
    }

    final total = valorTotal(venda);
    final pagoAnterior = valorJaPago(venda);
    final recebido = double.parse(valorRecebidoAgora.toStringAsFixed(2));
    final novoTotalPago = double.parse((pagoAnterior + recebido).toStringAsFixed(2));
    final novoStatus = (total > 0 && novoTotalPago >= total - 0.009)
        ? 'PAGO'
        : (novoTotalPago > 0.009 ? 'PARCIAL' : 'PENDENTE');

    final updated = Map<String, dynamic>.from(venda);
    updated['valorJaPago'] = novoTotalPago;
    updated['statusPagamento'] = novoStatus;
    updated['dataPagamento'] = DateTime.now().toIso8601String();
    if (formaPagamentoId != null && formaPagamentoId.trim().isNotEmpty) {
      updated['formaPagamentoId'] = formaPagamentoId;
    }
    await DbHelper.update('vendas', updated, vendaId);

    final codigo = (venda['codigoOrcamento'] ?? 'Pedido').toString();
    final fpLabel = (formaPagamentoNome != null && formaPagamentoNome.trim().isNotEmpty)
        ? ' (${formaPagamentoNome.trim()})'
        : '';
    final tipoDesc = novoStatus == 'PAGO'
        ? (pagoAnterior > 0.009 ? 'Quitação Pedido' : 'Pagamento Pedido')
        : 'Sinal Pedido';

    await DbHelper.insert('movimentacoes_caixa', {
      'tipo': 'ENTRADA',
      'categoria': 'VENDA',
      'referenciaId': vendaId,
      'descricao': '$tipoDesc $codigo$fpLabel',
      'valor': recebido,
      'dataMovimentacao': DateTime.now().toIso8601String(),
      'status': 'PAGO',
    });

    CloudSyncService.dataVersion.value++;
    return (
      valorRegistrado: recebido,
      novoTotalPago: novoTotalPago,
      novoStatusPagamento: novoStatus,
    );
  }

  /// Cancela um pedido em qualquer estágio (antes, durante ou DEPOIS de fabricado/separado).
  ///
  /// Quando a peça já foi fabricada (`CONCLUIDO`) ou separada (`ATENDIDO_ESTOQUE`), permite:
  /// - enviar a peça pronta para o estoque do Catálogo (incrementando item existente ou criando novo produto);
  /// - ou registrar como perda/avaria sem descontar filamentos novamente;
  /// - e escolher se eventual valor já pago será estornado do Caixa ou retido.
  static Future<
      ({
        bool estocou,
        String? produtoEstocadoNome,
        int quantidadeEstocada,
        bool estornouCaixa,
        double valorEstornado,
      })> cancelOrder({
    required Map<String, dynamic> orcamento,
    bool enviarPecaParaEstoque = false,
    String? nomeNovoProdutoCatalogo,
    bool registrarComoAvaria = false,
    String motivoAvaria = 'Cancelamento pelo cliente pós-produção',
    bool estornarValorPago = false,
  }) async {
    final orcamentoId = (orcamento['id'] ?? '').toString();
    final statusProdAntes = statusProducao(orcamento);
    final jaFabricadoOuSeparado =
        statusProdAntes == 'CONCLUIDO' || statusProdAntes == 'ATENDIDO_ESTOQUE';
    final qtd = extractQuantidadePecas(orcamento);
    final pagoAntes = valorJaPago(orcamento);
    final codigo = (orcamento['codigoOrcamento'] ?? 'Pedido').toString();

    bool estocou = false;
    String? produtoEstocadoNome;
    int quantidadeEstocada = 0;
    String? linkedProdId = orcamento['produtoId']?.toString();

    // 1. Se a peça já existe física e o usuário escolheu colocar no estoque pronto do Catálogo
    if (jaFabricadoOuSeparado && enviarPecaParaEstoque) {
      final linkedInsId = InsumoCatalogService.extractInsumoIdFromProductId(orcamento['produtoId']);
      if (linkedInsId != null) {
        final ins = await DbHelper.getById('insumos', linkedInsId);
        if (ins != null) {
          final atual = (ins['quantidadeAtual'] as num?)?.toInt() ?? 0;
          final upIns = Map<String, dynamic>.from(ins);
          upIns['quantidadeAtual'] = (atual + qtd).clamp(0, 999999);
          await DbHelper.update('insumos', upIns, linkedInsId);
          estocou = true;
          produtoEstocadoNome = (ins['nome'] ?? 'Acessório').toString();
          quantidadeEstocada = qtd;
        }
      } else {
      final produtos = await DbHelper.getAll('produtos');
      final linkedProd = resolveLinkedCatalogProduct(orcamento, produtos);

      if (linkedProd != null) {
        linkedProdId = linkedProd['id']?.toString();
        if (BundleService.isKitProduct(linkedProd)) {
          final extra = BundleService.parseExtra(linkedProd);
          final rawItems = extra['kitItems'];
          if (rawItems is List) {
            for (final raw in rawItems) {
              if (raw is! Map) continue;
              final m = Map<String, dynamic>.from(raw);
              final qtdPorKit = ((m['quantidade'] as num?)?.toInt() ?? 1).clamp(1, 9999);
              final linkedCompInsId = BundleService.extractKitItemInsumoId(m);
              if (linkedCompInsId != null) {
                await DbHelper.devolverEstoqueInsumo(
                  insumoId: linkedCompInsId,
                  quantidade: qtdPorKit * qtd,
                );
                continue;
              }
              final compId = (m['produtoId'] ?? '').toString();
              if (compId.isEmpty) continue;
              final comp = await DbHelper.getById('produtos', compId);
              if (comp == null) continue;
              final atual = (comp['estoqueProntoUnidades'] as num?)?.toInt() ?? 0;
              final upComp = Map<String, dynamic>.from(comp);
              upComp['estoqueProntoUnidades'] = (atual + (qtdPorKit * qtd)).clamp(0, 999999);
              await DbHelper.update('produtos', upComp, compId);
            }
          }
          final refreshed = await DbHelper.getAll('produtos');
          final refreshedIns = await DbHelper.getAll('insumos');
          final novoKitEstoque = getAvailableStock(linkedProd, refreshed, allInsumos: refreshedIns);
          final upKit = Map<String, dynamic>.from(linkedProd);
          upKit['estoqueProntoUnidades'] = novoKitEstoque;
          await DbHelper.update('produtos', upKit, linkedProd['id'].toString());
        } else {
          final atual = (linkedProd['estoqueProntoUnidades'] as num?)?.toInt() ?? 0;
          final upProd = Map<String, dynamic>.from(linkedProd);
          upProd['estoqueProntoUnidades'] = (atual + qtd).clamp(0, 999999);
          await DbHelper.update('produtos', upProd, linkedProd['id'].toString());
        }
        estocou = true;
        produtoEstocadoNome = (linkedProd['nome'] ?? 'Produto').toString();
        quantidadeEstocada = qtd;
      } else {
        // Peça avulsa (veio da Calculadora): cria novo item no Catálogo com a peça já pronta em prateleira!
        final stamp = DateTime.now().millisecondsSinceEpoch;
        final novoProdId = 'prod_est_$stamp';
        final nomeProd = (nomeNovoProdutoCatalogo != null && nomeNovoProdutoCatalogo.trim().isNotEmpty)
            ? nomeNovoProdutoCatalogo.trim()
            : extractTituloItem(orcamento);
        final precoUnit = qtd > 0 ? (valorTotal(orcamento) / qtd) : valorTotal(orcamento);
        final tempoTotal = extractTempoMinutos(orcamento);
        final tempoUnit = qtd > 1 && tempoTotal > 0 ? (tempoTotal / qtd).round() : tempoTotal;
        final materiaisResumo = extractMateriaisResumo(orcamento);

        final fichaExtra = <String, dynamic>{
          if (materiaisResumo.isNotEmpty) 'resumoMateriais': materiaisResumo,
          if ((orcamento['thumbnailBase64'] ?? '').toString().isNotEmpty)
            'thumbnailBase64': orcamento['thumbnailBase64'],
          'origemCancelamentoVendaId': orcamentoId,
        };

        await DbHelper.insert('produtos', {
          'id': novoProdId,
          'nome': nomeProd,
          'tempoImpressaoMinutos': tempoUnit,
          'tempoMaoDeObraMinutos': 0,
          'pesoPurgaSuporteGramas': 0.0,
          'quantidadeTrocasFilamento': 0,
          'estoqueProntoUnidades': qtd,
          'precoVendaSugerido': double.parse(precoUnit.toStringAsFixed(2)),
          'codigoBarrasProduto': '7893D${stamp.toString().substring(stamp.toString().length - 6)}',
          'quantidadePecasNaMesa': 1,
          'fichaTecnicaJson': jsonEncode(fichaExtra),
        });

        // Preserva receita unitária de filamentos e insumos no novo produto
        await _copyRecipeToNewCatalogProduct(
          orcamento: orcamento,
          novoProdId: novoProdId,
          quantidadeTotalOrcamento: qtd,
        );

        linkedProdId = novoProdId;
        estocou = true;
        produtoEstocadoNome = nomeProd;
        quantidadeEstocada = qtd;
      }
      }
    } else if (jaFabricadoOuSeparado && registrarComoAvaria) {
      // Peça não aproveitável para estoque: registra perda pelo custo real de produção (nunca preço de venda com lucro!)
      double custoPerdaReal = 0.0;
      bool temCustoMaterialOuBase = false;
      final rawComp = orcamento['composicaoCustosJson']?.toString();
      if (rawComp != null && rawComp.trim().isNotEmpty) {
        try {
          final decoded = jsonDecode(rawComp);
          if (decoded is Map) {
            final cBase = (decoded['custoBaseTotal'] as num?)?.toDouble() ?? 0.0;
            final cFil = (decoded['custoFilamentos'] as num?)?.toDouble() ?? 0.0;
            final cIns = (decoded['custoInsumos'] as num?)?.toDouble() ?? 0.0;
            final cEn = (decoded['custoEnergia'] as num?)?.toDouble() ?? 0.0;
            final cDep = (decoded['custoDepreciacao'] as num?)?.toDouble() ?? 0.0;
            final cMan = (decoded['custoManutencao'] as num?)?.toDouble() ?? 0.0;
            final cMdo = (decoded['custoMaoDeObra'] as num?)?.toDouble() ?? 0.0;
            final soma = cFil + cIns + cEn + cDep + cMan + cMdo;
            custoPerdaReal = cBase > 0 ? cBase : soma;
            temCustoMaterialOuBase = cBase > 0 || cFil > 0 || cIns > 0;
          }
        } catch (_) {}
      }
      if (custoPerdaReal <= 0.009 || !temCustoMaterialOuBase) {
        final allProds = await DbHelper.getAll('produtos');
        final linked = resolveLinkedCatalogProduct(orcamento, allProds);
        if (linked != null) {
          final custoCat = BundleService.extractProductCost(linked).custoUnitario * qtd;
          if (custoCat > custoPerdaReal) {
            custoPerdaReal = custoCat;
          }
        }
      }
      if (custoPerdaReal <= 0.009) {
        custoPerdaReal = valorTotal(orcamento);
      }

      await DbHelper.registrarAvaria(
        tipoItem: 'PRODUCAO_CANCELADA',
        itemId: orcamentoId,
        itemNome: extractTituloItem(orcamento),
        quantidadePerdida: qtd.toDouble(),
        unidade: 'un',
        custoEstimadoPerda: double.parse(custoPerdaReal.toStringAsFixed(2)),
        motivo: motivoAvaria,
        observacoes: 'Cancelamento do pedido $codigo após produção.',
      );
    }

    // 2. Trata valores já pagos (estorno vs retenção de sinal)
    bool estornouCaixa = false;
    double valorEstornado = 0.0;
    final updated = Map<String, dynamic>.from(orcamento);
    updated['statusOrcamento'] = 'CANCELADO';
    updated['statusProducao'] = 'CANCELADO';
    if (linkedProdId != null && linkedProdId.isNotEmpty) {
      updated['produtoId'] = linkedProdId;
    }

    if (estornarValorPago && pagoAntes > 0.009) {
      final movs = await DbHelper.getAll('movimentacoes_caixa');
      double removido = 0.0;
      for (final m in movs) {
        if (m['referenciaId']?.toString() == orcamentoId && m['tipo'] == 'ENTRADA') {
          removido += (m['valor'] as num?)?.toDouble() ?? 0.0;
          await DbHelper.delete('movimentacoes_caixa', m['id'].toString());
        }
      }
      if (removido <= 0.009) {
        // Fallback caso o sinal antigo nunca tivesse referência vinculada no caixa
        await DbHelper.insert('movimentacoes_caixa', {
          'tipo': 'SAIDA_DESPESA',
          'categoria': 'ESTORNO',
          'referenciaId': orcamentoId,
          'descricao': 'Estorno Cancelamento $codigo',
          'valor': pagoAntes,
          'dataMovimentacao': DateTime.now().toIso8601String(),
          'status': 'PAGO',
        });
      }
      updated['valorJaPago'] = 0.0;
      updated['statusPagamento'] = 'ESTORNADO';
      estornouCaixa = true;
      valorEstornado = pagoAntes;
    }

    // Registra histórico legível no próprio pedido
    final notas = <String>[];
    if (estocou) {
      notas.add('+$quantidadeEstocada un enviada(s) ao estoque ("$produtoEstocadoNome")');
    } else if (jaFabricadoOuSeparado && registrarComoAvaria) {
      notas.add('peça lançada em Avarias');
    }
    if (estornouCaixa) {
      notas.add('pagamento estornado');
    } else if (pagoAntes > 0.009) {
      notas.add('sinal mantido no caixa');
    }
    if (notas.isNotEmpty) {
      final prevFeedback = (updated['clientFeedback'] ?? '').toString().trim();
      final resumo = 'Cancelado: ${notas.join(' • ')}';
      updated['clientFeedback'] = prevFeedback.isEmpty ? resumo : '$prevFeedback | $resumo';
    }

    await DbHelper.update('vendas', updated, orcamentoId);
    await PublicQuoteService.syncStatusFromErp(orcamento['publicQuoteId']?.toString(), 'CANCELADO');

    // 3. Cancela ordens de produção ainda ativas (mantém SUCESSO no histórico para horas de máquina!)
    final producoes = await DbHelper.getAll('historico_producao');
    for (final prod in producoes) {
      if (prod['vendaId']?.toString() == orcamentoId && prod['status'] != 'SUCESSO') {
        final upProd = Map<String, dynamic>.from(prod);
        upProd['status'] = 'CANCELADO';
        await DbHelper.update('historico_producao', upProd, prod['id'].toString());
      }
    }

    CloudSyncService.dataVersion.value++;
    return (
      estocou: estocou,
      produtoEstocadoNome: produtoEstocadoNome,
      quantidadeEstocada: quantidadeEstocada,
      estornouCaixa: estornouCaixa,
      valorEstornado: valorEstornado,
    );
  }

  static bool _hasJsonItems(dynamic raw) {
    final str = raw?.toString().trim() ?? '';
    if (str.isEmpty) return false;
    try {
      final decoded = jsonDecode(str);
      return decoded is List && decoded.isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  static Future<void> _copyRecipeToNewCatalogProduct({
    required Map<String, dynamic> orcamento,
    required String novoProdId,
    required int quantidadeTotalOrcamento,
  }) async {
    final divisor = quantidadeTotalOrcamento.clamp(1, 9999);
    try {
      final rawFils = orcamento['filamentosJson']?.toString();
      if (rawFils != null && rawFils.trim().isNotEmpty) {
        final decoded = jsonDecode(rawFils);
        if (decoded is List) {
          int slot = 1;
          for (final entry in decoded) {
            if (entry is! Map) continue;
            final filId = (entry['filamentoId'] ?? '').toString();
            final pesoTotal = (entry['pesoGramas'] as num?)?.toDouble() ?? 0.0;
            if (filId.isEmpty || filId.startsWith('manual_') || pesoTotal <= 0) continue;
            await DbHelper.insert('produto_filamentos', {
              'produtoId': novoProdId,
              'filamentoId': filId,
              'pesoUtilizadoGramas': double.parse((pesoTotal / divisor).toStringAsFixed(2)),
              'slotAms': slot++,
            });
          }
        }
      }
    } catch (e) {
      debugPrint('Aviso ao copiar filamentos para novo produto de estoque: $e');
    }

    try {
      final rawIns = orcamento['insumosJson']?.toString();
      if (rawIns != null && rawIns.trim().isNotEmpty) {
        final decoded = jsonDecode(rawIns);
        if (decoded is List) {
          for (final entry in decoded) {
            if (entry is! Map) continue;
            final insId = (entry['insumoId'] ?? '').toString();
            final qtdTotal = (entry['quantidade'] as num?)?.toInt() ?? 0;
            if (insId.isEmpty || qtdTotal <= 0) continue;
            final qtdUnit = (qtdTotal / divisor).round().clamp(1, 9999);
            await DbHelper.insert('produto_insumos', {
              'produtoId': novoProdId,
              'insumoId': insId,
              'quantidadeUtilizada': qtdUnit,
            });
          }
        }
      }
    } catch (e) {
      debugPrint('Aviso ao copiar insumos para novo produto de estoque: $e');
    }
  }
}
