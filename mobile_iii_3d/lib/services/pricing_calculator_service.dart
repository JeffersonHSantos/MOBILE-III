enum CommercialRoundingMode {
  none,
  ending90,
  ending99,
}

class FilamentCostItem {
  final String? filamentoId;
  final String nomeCor;
  final String material;
  final double precoPorQuilo;
  final double pesoGramas;
  final int slotAms;
  final String? colorHex;

  FilamentCostItem({
    this.filamentoId,
    required this.nomeCor,
    required this.material,
    required this.precoPorQuilo,
    required this.pesoGramas,
    this.slotAms = 1,
    this.colorHex,
  });

  double get custoPorGrama => precoPorQuilo / 1000.0;
  double get custoTotal => pesoGramas * custoPorGrama;
}

class InsumoCostItem {
  final String? insumoId;
  final String nome;
  final double custoUnitario;
  final int quantidade;
  final double margemLucroPercentual;

  InsumoCostItem({
    this.insumoId,
    required this.nome,
    required this.custoUnitario,
    required this.quantidade,
    this.margemLucroPercentual = 0.0,
  });

  double get custoTotal => custoUnitario * quantidade;
  double get valorComLucro => custoTotal * (1.0 + (margemLucroPercentual / 100.0));
  double get lucroExtra => valorComLucro - custoTotal;
}

class PricingCalculationResult {
  final double custoFilamentosImpressos;
  final double custoPurgaSuporte;
  final double custoTotalFilamentos;
  final double custoInsumos;
  final double custoEnergia;
  final double custoDepreciacao;
  final double custoManutencao;
  final double custoDepreciacaoManutencao;
  final double custoMaoDeObra;
  final double custoBaseTotal;
  final double custoReservaFalha;
  final double custoComMargemFalha;
  final double precoVendaDiretaSugerido;
  final double precoMarketplaceSugerido;
  final double precoMarketplaceUnitarioAvulso;
  final double lucroLiquidoEstimado;
  final int tempoTotalEfetivoMinutos;
  final int tempoAdicionalTrocasMinutos;
  final int quantidadePecasNaMesa;

  PricingCalculationResult({
    required this.custoFilamentosImpressos,
    required this.custoPurgaSuporte,
    required this.custoTotalFilamentos,
    required this.custoInsumos,
    required this.custoEnergia,
    this.custoDepreciacao = 0.0,
    this.custoManutencao = 0.0,
    required this.custoDepreciacaoManutencao,
    required this.custoMaoDeObra,
    required this.custoBaseTotal,
    this.custoReservaFalha = 0.0,
    required this.custoComMargemFalha,
    required this.precoVendaDiretaSugerido,
    required this.precoMarketplaceSugerido,
    required this.precoMarketplaceUnitarioAvulso,
    required this.lucroLiquidoEstimado,
    required this.tempoTotalEfetivoMinutos,
    required this.tempoAdicionalTrocasMinutos,
    this.quantidadePecasNaMesa = 1,
  });

  int get _divisor => quantidadePecasNaMesa > 0 ? quantidadePecasNaMesa : 1;
  double get custoBaseUnitario => custoBaseTotal / _divisor;
  double get custoUnitarioComFalha => custoComMargemFalha / _divisor;
  double get precoVendaDiretaUnitario => precoVendaDiretaSugerido / _divisor;
  double get precoMarketplaceUnitarioLote => precoMarketplaceSugerido / _divisor;
  double get lucroLiquidoUnitario => lucroLiquidoEstimado / _divisor;
  double get tempoUnitarioMinutos => tempoTotalEfetivoMinutos / _divisor;
}

class PricingCalculatorService {
  /// Aplica preço comercial (psicológico) terminando em ,90 ou ,99 sem nunca reduzir o preço calculado.
  static double applyCommercialRounding(
    double value,
    CommercialRoundingMode mode,
  ) {
    if (mode == CommercialRoundingMode.none || value <= 0) return value;
    final targetCents = mode == CommercialRoundingMode.ending90 ? 90 : 99;
    final totalCents = (value * 100).round();
    final reais = totalCents ~/ 100;
    final remCents = totalCents % 100;
    final finalReais = remCents <= targetCents ? reais : reais + 1;
    return finalReais + (targetCents / 100.0);
  }

  /// Calcula a precificação completa blindada contra prejuízos
  static PricingCalculationResult calculate({
    // Filamentos e Multicor / AMS
    required List<FilamentCostItem> filamentos,
    required double pesoPurgaSuporteGramas,
    required int quantidadeTrocasFilamento,
    int segundosPorTroca = 0, // Opcional: tempo extra por troca manual fora do fatiador

    // Insumos
    required List<InsumoCostItem> insumos,

    // Impressora e Energia
    required int tempoImpressaoFatiadorMinutos,
    required int potenciaWatts,
    required double valorKwh,
    required double valorAquisicaoImpressora,
    required int vidaUtilHoras,
    required double custoManutencaoHora,

    // Mão de Obra
    required int tempoMaoDeObraMinutos,
    required double valorHoraMaoDeObra,

    // Margens e Taxas
    required double taxaFalhaPercentual,
    required double margemLucroPercentual,
    double lucroMinimoProjeto = 0.0,
    double margemLucroInsumosPercentual = 0.0,
    double comissaoMarketplacePercentual = 0.0,
    double taxaFixaMarketplace = 0.0,
    double taxaPagamentoPercentual = 0.0,
    double taxaImpostoPercentual = 0.0,
    int quantidadePecasNaMesa = 1,
  }) {
    final pecas = quantidadePecasNaMesa < 1 ? 1 : quantidadePecasNaMesa;
    // 1. Tempo adicional de trocas no AMS
    final tempoAdicionalTrocasMinutos = ((quantidadeTrocasFilamento * segundosPorTroca) / 60.0).round();
    final tempoTotalEfetivoMinutos = tempoImpressaoFatiadorMinutos + tempoAdicionalTrocasMinutos;

    // 2. Custo dos filamentos na peça
    double custoFilamentosImpressos = 0.0;
    double somaCustoPorGrama = 0.0;
    for (final f in filamentos) {
      custoFilamentosImpressos += f.custoTotal;
      somaCustoPorGrama += f.custoPorGrama;
    }

    final custoMedioPorGrama = filamentos.isNotEmpty ? (somaCustoPorGrama / filamentos.length) : 0.12;
    final custoPurgaSuporte = pesoPurgaSuporteGramas * custoMedioPorGrama;
    final custoTotalFilamentos = custoFilamentosImpressos + custoPurgaSuporte;

    // 3. Custo de insumos + lucro específico em insumos
    double custoInsumos = 0.0;
    double lucroInsumosExtra = 0.0;
    for (final ins in insumos) {
      custoInsumos += ins.custoTotal;
      final pctIns = ins.margemLucroPercentual > 0
          ? ins.margemLucroPercentual
          : margemLucroInsumosPercentual;
      if (pctIns > 0) {
        lucroInsumosExtra += ins.custoTotal * (pctIns / 100.0);
      }
    }

    // 4. Custo de energia elétrica
    final horasEfetivas = tempoTotalEfetivoMinutos / 60.0;
    final custoEnergia = (potenciaWatts / 1000.0) * horasEfetivas * valorKwh;

    // 5. Custo de máquina (amortização/desgaste + manutenção separados e somados)
    final amortizacaoHora = vidaUtilHoras > 0 ? (valorAquisicaoImpressora / vidaUtilHoras) : 0.0;
    final custoDepreciacao = amortizacaoHora * horasEfetivas;
    final custoManutencao = custoManutencaoHora * horasEfetivas;
    final custoDepreciacaoManutencao = custoDepreciacao + custoManutencao;

    // 6. Custo de mão de obra
    final custoMaoDeObra = (tempoMaoDeObraMinutos / 60.0) * valorHoraMaoDeObra;

    // 7. Custo Base Total
    final custoBaseTotal = custoTotalFilamentos +
        custoInsumos +
        custoEnergia +
        custoDepreciacaoManutencao +
        custoMaoDeObra;

    // 8. Custo com Margem de Segurança / Falha
    final custoComMargemFalha = custoBaseTotal * (1.0 + (taxaFalhaPercentual / 100.0));
    final custoReservaFalha = custoComMargemFalha - custoBaseTotal;

    // 9. Preço de Venda Direta (Pix / Balcão) com suporte a lucro mínimo por projeto
    final lucroPercentual = custoComMargemFalha * (margemLucroPercentual / 100.0);
    final lucroAplicado =
        lucroMinimoProjeto > lucroPercentual ? lucroMinimoProjeto : lucroPercentual;
    final precoVendaDiretaSugerido =
        custoComMargemFalha + lucroAplicado + lucroInsumosExtra;

    // 10. Preço com Margem de Marketplace (lote completo e unitário avulso protegendo taxa fixa)
    final totalDeducoesTaxas = (comissaoMarketplacePercentual + taxaPagamentoPercentual + taxaImpostoPercentual) / 100.0;
    double precoMarketplaceSugerido = precoVendaDiretaSugerido;
    final precoDiretoUnitario = precoVendaDiretaSugerido / pecas;
    double precoMarketplaceUnitarioAvulso = precoDiretoUnitario;
    if (totalDeducoesTaxas < 1.0) {
      precoMarketplaceSugerido = (precoVendaDiretaSugerido + taxaFixaMarketplace) / (1.0 - totalDeducoesTaxas);
      precoMarketplaceUnitarioAvulso = (precoDiretoUnitario + taxaFixaMarketplace) / (1.0 - totalDeducoesTaxas);
    }

    final lucroLiquidoEstimado = precoVendaDiretaSugerido - custoComMargemFalha;

    return PricingCalculationResult(
      custoFilamentosImpressos: custoFilamentosImpressos,
      custoPurgaSuporte: custoPurgaSuporte,
      custoTotalFilamentos: custoTotalFilamentos,
      custoInsumos: custoInsumos,
      custoEnergia: custoEnergia,
      custoDepreciacao: custoDepreciacao,
      custoManutencao: custoManutencao,
      custoDepreciacaoManutencao: custoDepreciacaoManutencao,
      custoMaoDeObra: custoMaoDeObra,
      custoBaseTotal: custoBaseTotal,
      custoReservaFalha: custoReservaFalha,
      custoComMargemFalha: custoComMargemFalha,
      precoVendaDiretaSugerido: precoVendaDiretaSugerido,
      precoMarketplaceSugerido: precoMarketplaceSugerido,
      precoMarketplaceUnitarioAvulso: precoMarketplaceUnitarioAvulso,
      lucroLiquidoEstimado: lucroLiquidoEstimado,
      tempoTotalEfetivoMinutos: tempoTotalEfetivoMinutos,
      tempoAdicionalTrocasMinutos: tempoAdicionalTrocasMinutos,
      quantidadePecasNaMesa: pecas,
    );
  }
}
