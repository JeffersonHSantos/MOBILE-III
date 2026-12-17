import 'dart:convert';
import 'dart:typed_data';

import '../database/db_helper.dart';
import 'image_paste_service.dart';
import 'insumo_catalog_service.dart';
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
  final bool isInsumo;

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
    this.isInsumo = false,
  });

  String? get insumoId => isInsumo ? InsumoCatalogService.extractInsumoIdFromProductId(produtoId) : null;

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
      isInsumo: isInsumo,
    );
  }

  Map<String, dynamic> toKitMap() => {
        'produtoId': produtoId,
        if (isInsumo) 'tipo': 'INSUMO',
        if (insumoId != null) 'insumoId': insumoId,
        'nome': nome,
        'quantidade': quantidade,
        'precoUnitario': double.parse(precoUnitario.toStringAsFixed(2)),
        'custoUnitario': double.parse(custoUnitario.toStringAsFixed(2)),
        'tempoUnitarioMinutos': tempoUnitarioMinutos,
      };
}

class AccessoryRecipeLink {
  final String insumoId;
  final String nome;
  final int quantidadeMesa;
  final double custoUnitario;
  final bool existeNoEstoque;

  const AccessoryRecipeLink({
    required this.insumoId,
    required this.nome,
    required this.quantidadeMesa,
    required this.custoUnitario,
    required this.existeNoEstoque,
  });

  int quantidadeParaUnidades(int unidades, int pecasNaMesa) {
    if (unidades <= 0 || quantidadeMesa <= 0) return 0;
    final divisor = pecasNaMesa > 0 ? pecasNaMesa : 1;
    final rounded = ((quantidadeMesa * unidades) / divisor).round();
    return rounded > 0 ? rounded : 1;
  }

  double custoUnitarioNaPeca(int pecasNaMesa) {
    final divisor = pecasNaMesa > 0 ? pecasNaMesa : 1;
    return (quantidadeMesa / divisor) * custoUnitario;
  }
}

class DisassembleResult {
  final int quantidadeDesmontada;
  final Map<String, ({String nome, int quantidade})> insumosDevolvidos;
  final String pecaDestinoId;
  final String pecaDestinoNome;
  final bool criouNovaPeca;
  final bool conjuntoRemovido;
  final int estoqueRestanteConjunto;

  const DisassembleResult({
    required this.quantidadeDesmontada,
    required this.insumosDevolvidos,
    required this.pecaDestinoId,
    required this.pecaDestinoNome,
    required this.criouNovaPeca,
    required this.conjuntoRemovido,
    required this.estoqueRestanteConjunto,
  });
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

  /// Extrai o `insumoId` real quando um item de `kitItems` representa um insumo acessório.
  static String? extractKitItemInsumoId(Map<String, dynamic> item) {
    final explicit = (item['insumoId'] ?? '').toString().trim();
    if (explicit.isNotEmpty) return explicit;
    return InsumoCatalogService.extractInsumoIdFromProductId(item['produtoId']);
  }

  /// Lista os insumos da categoria ACESSORIO vinculados à receita de um produto salvo pela Precificação.
  /// Insumos da categoria EMBALAGEM são ignorados (mantêm o item como Peça).
  static List<AccessoryRecipeLink> extractAccessoryLinksForProduct(
    Map<String, dynamic> produto, {
    required List<Map<String, dynamic>> allProdutoInsumos,
    required List<Map<String, dynamic>> allInsumos,
  }) {
    if (isKitProduct(produto)) return const [];

    final prodId = (produto['id'] ?? '').toString();
    final extra = parseExtra(produto);
    final insumoById = <String, Map<String, dynamic>>{
      for (final ins in allInsumos)
        if (ins['id'] != null) ins['id'].toString(): ins,
    };

    final snapshotById = <String, Map<String, dynamic>>{};
    final rawSnap = extra['insumosSnapshot'];
    if (rawSnap is List) {
      for (final item in rawSnap) {
        if (item is! Map) continue;
        final m = Map<String, dynamic>.from(item);
        final id = (m['insumoId'] ?? '').toString().trim();
        if (id.isNotEmpty) snapshotById[id] = m;
      }
    }

    final links = <AccessoryRecipeLink>[];
    final seenIds = <String>{};

    for (final pi in allProdutoInsumos) {
      if (pi['produtoId']?.toString() != prodId) continue;
      final insId = (pi['insumoId'] ?? '').toString().trim();
      final qtd = (pi['quantidadeUtilizada'] as num?)?.toInt() ?? 0;
      if (insId.isEmpty || qtd <= 0) continue;

      final ins = insumoById[insId];
      if (ins != null) {
        if (!InsumoCatalogService.isCatalogAccessory(ins)) continue;
        seenIds.add(insId);
        links.add(AccessoryRecipeLink(
          insumoId: insId,
          nome: (ins['nome'] ?? 'Acessório').toString(),
          quantidadeMesa: qtd,
          custoUnitario: InsumoCatalogService.unitCost(ins),
          existeNoEstoque: true,
        ));
      } else {
        final snap = snapshotById[insId];
        final isSnapAcessorio = snap != null
            ? InsumoCatalogService.isCatalogAccessory(snap)
            : extra['hasAccessoryInsumo'] == true;
        if (!isSnapAcessorio) continue;
        seenIds.add(insId);
        links.add(AccessoryRecipeLink(
          insumoId: insId,
          nome: (snap?['nome'] ?? 'Acessório').toString(),
          quantidadeMesa: qtd,
          custoUnitario: (snap?['custoUnitario'] as num?)?.toDouble() ?? 0.0,
          existeNoEstoque: false,
        ));
      }
    }

    // Fallback para produtos que salvaram snapshot de acessórios mas perderam linhas em produto_insumos
    if (links.isEmpty && rawSnap is List) {
      for (final item in rawSnap) {
        if (item is! Map) continue;
        final m = Map<String, dynamic>.from(item);
        final insId = (m['insumoId'] ?? '').toString().trim();
        final qtd = (m['quantidade'] as num?)?.toInt() ?? 0;
        if (insId.isEmpty || qtd <= 0 || seenIds.contains(insId)) continue;
        final ins = insumoById[insId];
        final isAcessorio = ins != null
            ? InsumoCatalogService.isCatalogAccessory(ins)
            : InsumoCatalogService.isCatalogAccessory(m);
        if (!isAcessorio) continue;
        seenIds.add(insId);
        links.add(AccessoryRecipeLink(
          insumoId: insId,
          nome: (ins?['nome'] ?? m['nome'] ?? 'Acessório').toString(),
          quantidadeMesa: qtd,
          custoUnitario: ins != null
              ? InsumoCatalogService.unitCost(ins)
              : ((m['custoUnitario'] as num?)?.toDouble() ?? 0.0),
          existeNoEstoque: ins != null,
        ));
      }
    }

    return links;
  }

  /// Verdadeiro quando o produto veio da Precificação montado com ao menos 1 insumo ACESSORIO.
  /// (Insumos EMBALAGEM não transformam a peça em Conjunto.)
  static bool isAssembledWithAccessory(
    Map<String, dynamic> produto, {
    required List<Map<String, dynamic>> allProdutoInsumos,
    required List<Map<String, dynamic>> allInsumos,
  }) {
    if (isKitProduct(produto)) return false;
    final links = extractAccessoryLinksForProduct(
      produto,
      allProdutoInsumos: allProdutoInsumos,
      allInsumos: allInsumos,
    );
    if (links.isNotEmpty) return true;
    final extra = parseExtra(produto);
    return extra['hasAccessoryInsumo'] == true;
  }

  /// Verdadeiro quando o item pertence à categoria CONJUNTOS no Catálogo
  /// (seja um Kit montado no Montar Conjunto, seja um produto salvo pela Precificação com insumo ACESSORIO).
  static bool isConjuntoCatalogEntry(
    Map<String, dynamic> produto, {
    required List<Map<String, dynamic>> allProdutoInsumos,
    required List<Map<String, dynamic>> allInsumos,
  }) {
    return isKitProduct(produto) ||
        isAssembledWithAccessory(
          produto,
          allProdutoInsumos: allProdutoInsumos,
          allInsumos: allInsumos,
        );
  }

  /// Sugere o nome limpo da peça 3D ao desmontar um conjunto com acessório
  /// (ex.: "PRESEPIO ILUMINADO + LED" -> "PRESEPIO ILUMINADO").
  static String sugerirNomePecaDesmontada(String nomeConjunto) {
    final trimmed = nomeConjunto.trim();
    if (trimmed.isEmpty) return 'Peça 3D';
    final plusIdx = trimmed.indexOf('+');
    if (plusIdx > 0) {
      final beforePlus = trimmed.substring(0, plusIdx).trim();
      if (beforePlus.isNotEmpty) return beforePlus;
    }
    return trimmed;
  }

  /// Calcula preço de venda sugerido e custo unitário da impressão 3D sem os insumos acessórios removidos.
  static ({double precoSugerido, double custoUnitarioSemAcessorios}) sugerirPrecoPecaDesmontada(
    Map<String, dynamic> produto,
    List<AccessoryRecipeLink> acessorios,
  ) {
    final extra = parseExtra(produto);
    final precoAtual = ((produto['precoVendaSugerido'] as num?)?.toDouble() ?? 0.0).clamp(0.0, double.infinity);
    final custoAtual = extractProductCost(produto).custoUnitario.clamp(0.0, double.infinity);
    final pecasMesa = ((produto['quantidadePecasNaMesa'] as num?)?.toInt() ?? 1).clamp(1, 9999);

    double custoAcessUnit = 0.0;
    for (final a in acessorios) {
      custoAcessUnit += a.custoUnitarioNaPeca(pecasMesa);
    }

    final taxaFalha = ((extra['taxaFalha'] as num?)?.toDouble() ?? 0.0).clamp(0.0, 200.0);
    final margemLucro = ((extra['margemLucro'] as num?)?.toDouble() ?? 0.0).clamp(0.0, 9999.0);
    final margemIns = ((extra['margemLucroInsumos'] as num?)?.toDouble() ?? 0.0).clamp(0.0, 9999.0);

    final custoAcessComFalha = custoAcessUnit * (1.0 + (taxaFalha / 100.0));
    final custoSemAcess = (custoAtual - custoAcessComFalha).clamp(0.0, custoAtual);

    final impactoPreco =
        (custoAcessComFalha * (1.0 + (margemLucro / 100.0))) + (custoAcessUnit * (margemIns / 100.0));
    final precoSemAcess = (precoAtual - impactoPreco).clamp(custoSemAcess, precoAtual);

    return (
      precoSugerido: double.parse(precoSemAcess.toStringAsFixed(2)),
      custoUnitarioSemAcessorios: double.parse(custoSemAcess.toStringAsFixed(2)),
    );
  }

  /// Desmonta `quantidadeDesmontar` unidades de um produto salvo com acessório(s):
  /// 1. Devolve os acessórios proporcionais para `insumos.quantidadeAtual` (Catálogo → Insumos),
  ///    sem alterar `quantidadeComprada` nem `precoPacotePago`.
  /// 2. Envia a impressão 3D (`+quantidadeDesmontar` un) para Catálogo → Peças
  ///    (somando em `destinoPecaExistenteId` ou criando uma nova peça pura sem acessórios).
  /// 3. Deduz o estoque do conjunto montado (e remove o conjunto se zerar e `removerConjuntoSeZerar == true`).
  static Future<DisassembleResult> desmontarProdutoComAcessorio({
    required Map<String, dynamic> produto,
    required int quantidadeDesmontar,
    String? destinoPecaExistenteId,
    String? nomeNovaPeca,
    double? precoNovaPeca,
    bool removerConjuntoSeZerar = false,
  }) async {
    final prodId = (produto['id'] ?? '').toString();
    final estoqueAtual = ((produto['estoqueProntoUnidades'] as num?)?.toInt() ?? 0).clamp(0, 999999);
    if (estoqueAtual <= 0 || quantidadeDesmontar <= 0) {
      throw ArgumentError('Não há unidades prontas em prateleira para desmontar.');
    }
    final qtdFinal = quantidadeDesmontar.clamp(1, estoqueAtual);
    final pecasMesa = ((produto['quantidadePecasNaMesa'] as num?)?.toInt() ?? 1).clamp(1, 9999);

    final allProdIns = await DbHelper.getAll('produto_insumos');
    final allProdFils = await DbHelper.getAll('produto_filamentos');
    final allInsumos = await DbHelper.getAll('insumos');
    final acessorios = extractAccessoryLinksForProduct(
      produto,
      allProdutoInsumos: allProdIns,
      allInsumos: allInsumos,
    );

    // 1. Devolve os insumos acessórios ao Estoque / Catálogo (categoria Insumos)
    final Map<String, ({String nome, int quantidade})> devolvidos = {};
    for (final acess in acessorios) {
      final qtdDev = acess.quantidadeParaUnidades(qtdFinal, pecasMesa);
      if (qtdDev <= 0) continue;
      if (acess.existeNoEstoque) {
        await DbHelper.devolverEstoqueInsumo(
          insumoId: acess.insumoId,
          quantidade: qtdDev,
        );
        devolvidos[acess.insumoId] = (nome: acess.nome, quantidade: qtdDev);
      }
    }

    // 2. Envia a impressão 3D para o Catálogo (categoria Peças)
    final String pecaDestinoId;
    final String pecaDestinoNome;
    final bool criouNovaPeca;

    final existingTarget = (destinoPecaExistenteId != null && destinoPecaExistenteId.trim().isNotEmpty)
        ? await DbHelper.getById('produtos', destinoPecaExistenteId.trim())
        : null;

    if (existingTarget != null) {
      pecaDestinoId = existingTarget['id'].toString();
      pecaDestinoNome = (existingTarget['nome'] ?? 'Peça 3D').toString();
      criouNovaPeca = false;
      final estDestAtual = ((existingTarget['estoqueProntoUnidades'] as num?)?.toInt() ?? 0).clamp(0, 999999);
      final upDest = Map<String, dynamic>.from(existingTarget);
      upDest['estoqueProntoUnidades'] = (estDestAtual + qtdFinal).clamp(0, 999999);
      await DbHelper.update('produtos', upDest, pecaDestinoId);
    } else {
      final stamp = DateTime.now().millisecondsSinceEpoch;
      pecaDestinoId = 'prod_peca_$stamp';
      final sugestao = sugerirPrecoPecaDesmontada(produto, acessorios);
      final nomeLimpo = (nomeNovaPeca != null && nomeNovaPeca.trim().isNotEmpty)
          ? nomeNovaPeca.trim()
          : sugerirNomePecaDesmontada((produto['nome'] ?? 'Peça 3D').toString());
      pecaDestinoNome = nomeLimpo;
      criouNovaPeca = true;

      final precoFinalPeca = (precoNovaPeca != null && precoNovaPeca >= 0)
          ? double.parse(precoNovaPeca.toStringAsFixed(2))
          : sugestao.precoSugerido;

      final extraOrig = parseExtra(produto);
      final novoExtra = Map<String, dynamic>.from(extraOrig);
      novoExtra.remove('isKit');
      novoExtra.remove('kitItems');
      novoExtra['hasAccessoryInsumo'] = false;
      novoExtra['custoBaseUnitario'] = sugestao.custoUnitarioSemAcessorios;
      novoExtra['custoBaseTotal'] = double.parse((sugestao.custoUnitarioSemAcessorios * pecasMesa).toStringAsFixed(2));
      novoExtra['valorMesaTotal'] = double.parse((precoFinalPeca * pecasMesa).toStringAsFixed(2));
      novoExtra['desmontadoDeProdutoId'] = prodId;

      // Mantém no snapshot apenas insumos que NÃO sejam acessórios (ex.: embalagem)
      final insumoById = <String, Map<String, dynamic>>{
        for (final ins in allInsumos)
          if (ins['id'] != null) ins['id'].toString(): ins,
      };
      if (novoExtra['insumosSnapshot'] is List) {
        final mantidos = <Map<String, dynamic>>[];
        for (final raw in (novoExtra['insumosSnapshot'] as List)) {
          if (raw is! Map) continue;
          final m = Map<String, dynamic>.from(raw);
          final iId = (m['insumoId'] ?? '').toString();
          final ins = insumoById[iId];
          final isAcess = ins != null
              ? InsumoCatalogService.isCatalogAccessory(ins)
              : InsumoCatalogService.isCatalogAccessory(m);
          if (!isAcess) mantidos.add(m);
        }
        novoExtra['insumosSnapshot'] = mantidos;
      }

      final novaPecaRecord = <String, dynamic>{
        'id': pecaDestinoId,
        'nome': pecaDestinoNome,
        'impressoraPadraoId': produto['impressoraPadraoId'],
        'tempoImpressaoMinutos': produto['tempoImpressaoMinutos'] ?? 0,
        'tempoMaoDeObraMinutos': produto['tempoMaoDeObraMinutos'] ?? 0,
        'pesoPurgaSuporteGramas': produto['pesoPurgaSuporteGramas'] ?? 0.0,
        'quantidadeTrocasFilamento': produto['quantidadeTrocasFilamento'] ?? 0,
        'estoqueProntoUnidades': qtdFinal,
        'precoVendaSugerido': precoFinalPeca,
        'codigoBarrasProduto': '7893D${stamp.toString().substring(stamp.toString().length - 6)}',
        'linkModeloOriginal': produto['linkModeloOriginal'],
        'licencaComercial': produto['licencaComercial'],
        'arquivoFatiadoNome': produto['arquivoFatiadoNome'] ?? '',
        'arquivoFatiadoPathLocal': produto['arquivoFatiadoPathLocal'],
        'quantidadePecasNaMesa': pecasMesa,
        'fichaTecnicaJson': jsonEncode(novoExtra),
      };
      await DbHelper.insert('produtos', novaPecaRecord);

      // Clona a receita de filamentos para a nova Peça
      final filsDaPeca = allProdFils.where((pf) => pf['produtoId']?.toString() == prodId).toList();
      for (int i = 0; i < filsDaPeca.length; i++) {
        final pf = Map<String, dynamic>.from(filsDaPeca[i]);
        pf['id'] = 'pf_${stamp}_${i}_desm';
        pf['produtoId'] = pecaDestinoId;
        await DbHelper.insert('produto_filamentos', pf);
      }

      // Clona apenas embalagens (nunca acessórios) para a nova Peça
      final insDaPeca = allProdIns.where((pi) => pi['produtoId']?.toString() == prodId).toList();
      for (int i = 0; i < insDaPeca.length; i++) {
        final pi = insDaPeca[i];
        final iId = (pi['insumoId'] ?? '').toString();
        final ins = insumoById[iId];
        if (ins != null && InsumoCatalogService.isCatalogAccessory(ins)) continue;
        if (ins == null) continue;
        final novoPi = Map<String, dynamic>.from(pi);
        novoPi['id'] = 'pi_${stamp}_${i}_desm';
        novoPi['produtoId'] = pecaDestinoId;
        await DbHelper.insert('produto_insumos', novoPi);
      }
    }

    // 3. Atualiza (ou remove) o Conjunto original
    final restante = (estoqueAtual - qtdFinal).clamp(0, 999999);
    final bool removeu = restante == 0 && removerConjuntoSeZerar;
    if (removeu) {
      await DbHelper.deleteProdutoComReceita(prodId);
    } else {
      final upConj = Map<String, dynamic>.from(produto);
      upConj['estoqueProntoUnidades'] = restante;
      await DbHelper.update('produtos', upConj, prodId);
    }

    return DisassembleResult(
      quantidadeDesmontada: qtdFinal,
      insumosDevolvidos: devolvidos,
      pecaDestinoId: pecaDestinoId,
      pecaDestinoNome: pecaDestinoNome,
      criouNovaPeca: criouNovaPeca,
      conjuntoRemovido: removeu,
      estoqueRestanteConjunto: restante,
    );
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

    final qtdPecas3d = items.where((i) => !i.isInsumo).fold<int>(0, (s, i) => s + i.quantidade);
    final qtdInsumos = items.where((i) => i.isInsumo).fold<int>(0, (s, i) => s + i.quantidade);
    final String descricaoItensKit;
    if (qtdPecas3d > 0 && qtdInsumos > 0) {
      descricaoItensKit = 'Conjunto ($qtdPecas3d peça${qtdPecas3d > 1 ? "s" : ""} + $qtdInsumos insumo${qtdInsumos > 1 ? "s" : ""})';
    } else if (qtdInsumos > 0) {
      descricaoItensKit = 'Conjunto ($qtdInsumos insumo${qtdInsumos > 1 ? "s" : ""})';
    } else {
      descricaoItensKit = 'Conjunto (${calc.totalPecasNoConjunto} peças)';
    }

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
      'arquivoFatiadoNome': descricaoItensKit,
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
    await registrarBaixaConjunto(
      kitProduto: kitProduto,
      quantidadeKits: quantidadeKits,
      tipoBaixa: 'VENDA',
      valorUnitarioKit: valorUnitarioKit,
    );
  }

  /// Dá baixa de `quantidadeKits` conjuntos para `VENDA`, `USO_PROPRIO` ou `PRESENTE`,
  /// descontando cada peça componente da prateleira e lançando a movimentação correspondente no Caixa.
  static Future<void> registrarBaixaConjunto({
    required Map<String, dynamic> kitProduto,
    required int quantidadeKits,
    required String tipoBaixa, // 'VENDA' | 'USO_PROPRIO' | 'PRESENTE'
    double valorUnitarioKit = 0.0,
    bool lancarCustoNoCaixa = true,
    String? observacoes,
    String? clienteNome,
    String statusPagamento = 'PAGO',
  }) async {
    final extra = parseExtra(kitProduto);
    final rawItems = extra['kitItems'];
    if (rawItems is List) {
      for (final raw in rawItems) {
        if (raw is! Map) continue;
        final m = Map<String, dynamic>.from(raw);
        final qtdPorKit = ((m['quantidade'] as num?)?.toInt() ?? 1).clamp(1, 9999);
        final linkedInsId = extractKitItemInsumoId(m);
        if (linkedInsId != null) {
          await DbHelper.darBaixaEstoqueInsumo(
            insumoId: linkedInsId,
            quantidade: qtdPorKit * quantidadeKits,
          );
          continue;
        }
        final prodId = (m['produtoId'] ?? '').toString();
        if (prodId.isEmpty) continue;
        final comp = await DbHelper.getById('produtos', prodId);
        if (comp == null) continue;
        final atual = (comp['estoqueProntoUnidades'] as num?)?.toInt() ?? 0;
        final updatedComp = Map<String, dynamic>.from(comp);
        updatedComp['estoqueProntoUnidades'] = (atual - (qtdPorKit * quantidadeKits)).clamp(0, 999999);
        await DbHelper.update('produtos', updatedComp, prodId);
      }
    }

    final nomeKit = (kitProduto['nome'] ?? 'Conjunto 3D').toString();
    final obsLimpa = (observacoes ?? '').trim();
    final obsSufixo = obsLimpa.isNotEmpty ? ' ($obsLimpa)' : '';
    final cliLimpo = (clienteNome ?? '').trim();
    final cliSufixo = cliLimpo.isNotEmpty ? ' • Cliente: $cliLimpo' : '';
    final statusNorm = statusPagamento.trim().toUpperCase() == 'PENDENTE' ? 'PENDENTE' : 'PAGO';
    final modo = tipoBaixa.trim().toUpperCase();

    if (modo == 'VENDA') {
      final totalVenda = double.parse((valorUnitarioKit * quantidadeKits).toStringAsFixed(2));
      if (totalVenda > 0) {
        await DbHelper.insert('movimentacoes_caixa', {
          'tipo': 'ENTRADA',
          'categoria': 'VENDA',
          'referenciaId': kitProduto['id'],
          'descricao': 'Venda Conjunto: ${quantidadeKits}x $nomeKit$obsSufixo$cliSufixo',
          'valor': totalVenda,
          'dataMovimentacao': DateTime.now().toIso8601String(),
          'status': statusNorm,
        });
      }
    } else if (modo == 'USO_PROPRIO' || modo == 'PRESENTE') {
      final custoUnit = extractProductCost(kitProduto).custoUnitario;
      final custoTotal = double.parse((custoUnit * quantidadeKits).toStringAsFixed(2));
      if (lancarCustoNoCaixa && custoTotal > 0) {
        final rotulo = modo == 'PRESENTE' ? 'Presente / Brinde' : 'Uso Próprio';
        await DbHelper.insert('movimentacoes_caixa', {
          'tipo': 'SAIDA_DESPESA',
          'categoria': modo,
          'referenciaId': kitProduto['id'],
          'descricao': '$rotulo (Conjunto): ${quantidadeKits}x $nomeKit$obsSufixo',
          'valor': custoTotal,
          'dataMovimentacao': DateTime.now().toIso8601String(),
          'status': 'PAGO',
        });
      }
    }
  }
}
