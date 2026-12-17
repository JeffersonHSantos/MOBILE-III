import 'dart:convert';

import 'order_workflow_service.dart';
import 'pricing_calculator_service.dart';

/// Snapshot financeiro da precificação gravado na venda (`vendas.composicaoCustosJson`),
/// preservando o rateio de provisões arrecadadas (falha, manutenção, desgaste/depreciação,
/// energia, mão de obra, materiais e lucro líquido) junto com as horas de máquina.
class SaleCostComposition {
  final String? impressoraId;
  final int tempoMinutos;
  final double custoFilamentos;
  final double custoInsumos;
  final double custoEnergia;
  final double custoDepreciacao;
  final double custoManutencao;
  final double custoMaoDeObra;
  final double reservaFalha;
  final double lucroLiquido;
  final bool estimado;

  const SaleCostComposition({
    this.impressoraId,
    this.tempoMinutos = 0,
    this.custoFilamentos = 0.0,
    this.custoInsumos = 0.0,
    this.custoEnergia = 0.0,
    this.custoDepreciacao = 0.0,
    this.custoManutencao = 0.0,
    this.custoMaoDeObra = 0.0,
    this.reservaFalha = 0.0,
    this.lucroLiquido = 0.0,
    this.estimado = false,
  });

  double get custoTotalComFalha =>
      custoFilamentos +
      custoInsumos +
      custoEnergia +
      custoDepreciacao +
      custoManutencao +
      custoMaoDeObra +
      reservaFalha;

  Map<String, dynamic> toJson() => {
        if (impressoraId != null && impressoraId!.trim().isNotEmpty)
          'impressoraId': impressoraId!.trim(),
        'tempoMinutos': tempoMinutos,
        'custoFilamentos': _r2(custoFilamentos),
        'custoInsumos': _r2(custoInsumos),
        'custoEnergia': _r2(custoEnergia),
        'custoDepreciacao': _r2(custoDepreciacao),
        'custoManutencao': _r2(custoManutencao),
        'custoMaoDeObra': _r2(custoMaoDeObra),
        'reservaFalha': _r2(reservaFalha),
        'lucroLiquido': _r2(lucroLiquido),
      };

  String encode() => jsonEncode(toJson());

  factory SaleCostComposition.fromPricingResult(
    PricingCalculationResult calc, {
    String? impressoraId,
    double? valorVendaEfetivo,
  }) {
    final reservaFalha = calc.custoReservaFalha > 0
        ? calc.custoReservaFalha
        : (calc.custoComMargemFalha - calc.custoBaseTotal).clamp(0.0, double.infinity);
    final depreciacao = calc.custoDepreciacao;
    final manutencao = calc.custoManutencao;
    final vendaEfetiva = valorVendaEfetivo ?? calc.precoVendaDiretaSugerido;
    final lucro = (vendaEfetiva - calc.custoComMargemFalha).clamp(0.0, double.infinity);

    return SaleCostComposition(
      impressoraId: impressoraId,
      tempoMinutos: calc.tempoTotalEfetivoMinutos,
      custoFilamentos: calc.custoTotalFilamentos,
      custoInsumos: calc.custoInsumos,
      custoEnergia: calc.custoEnergia,
      custoDepreciacao: depreciacao,
      custoManutencao: manutencao,
      custoMaoDeObra: calc.custoMaoDeObra,
      reservaFalha: reservaFalha,
      lucroLiquido: lucro,
      estimado: false,
    );
  }

  static SaleCostComposition? tryDecode(dynamic raw) {
    if (raw == null) return null;
    try {
      final decoded = raw is Map ? raw : jsonDecode(raw.toString());
      if (decoded is! Map) return null;
      return SaleCostComposition(
        impressoraId: decoded['impressoraId']?.toString(),
        tempoMinutos: (decoded['tempoMinutos'] as num?)?.toInt() ?? 0,
        custoFilamentos: (decoded['custoFilamentos'] as num?)?.toDouble() ?? 0.0,
        custoInsumos: (decoded['custoInsumos'] as num?)?.toDouble() ?? 0.0,
        custoEnergia: (decoded['custoEnergia'] as num?)?.toDouble() ?? 0.0,
        custoDepreciacao: (decoded['custoDepreciacao'] as num?)?.toDouble() ?? 0.0,
        custoManutencao: (decoded['custoManutencao'] as num?)?.toDouble() ?? 0.0,
        custoMaoDeObra: (decoded['custoMaoDeObra'] as num?)?.toDouble() ?? 0.0,
        reservaFalha: (decoded['reservaFalha'] as num?)?.toDouble() ?? 0.0,
        lucroLiquido: (decoded['lucroLiquido'] as num?)?.toDouble() ?? 0.0,
        estimado: false,
      );
    } catch (_) {
      return null;
    }
  }

  static double _r2(double v) => double.parse(v.toStringAsFixed(2));
}

/// Resumo consolidado das reservas/provisões arrecadadas nas vendas pagas
/// (falha, manutenção, desgaste/depreciação, energia, mão de obra e lucro líquido).
class FinanceProvisionsSummary {
  final int vendasPagasContabilizadas;
  final int vendasComSnapshotExato;
  final int vendasEstimadasLegado;
  final double horasMaquinaFaturadas;
  final double totalRecebidoVendas;
  final double reservaFalhaArrecadada;
  final double avariasReaisTotal;
  final double reservaManutencaoArrecadada;
  final double gastosManutencaoReais;
  final double gastosCalibracaoReais;
  final double reservaDepreciacaoArrecadada;
  final double energiaArrecadada;
  final double gastosEnergiaReais;
  final double maoDeObraArrecadada;
  final double custoFilamentosVendas;
  final double custoInsumosVendas;
  final double lucroLiquidoAcumulado;
  final List<Map<String, dynamic>> avariasDescontadas;
  final List<Map<String, dynamic>> manutencoesDescontadas;
  final List<Map<String, dynamic>> energiasDescontadas;

  const FinanceProvisionsSummary({
    required this.vendasPagasContabilizadas,
    required this.vendasComSnapshotExato,
    required this.vendasEstimadasLegado,
    required this.horasMaquinaFaturadas,
    required this.totalRecebidoVendas,
    required this.reservaFalhaArrecadada,
    required this.avariasReaisTotal,
    required this.reservaManutencaoArrecadada,
    required this.gastosManutencaoReais,
    this.gastosCalibracaoReais = 0.0,
    required this.reservaDepreciacaoArrecadada,
    required this.energiaArrecadada,
    this.gastosEnergiaReais = 0.0,
    required this.maoDeObraArrecadada,
    required this.custoFilamentosVendas,
    required this.custoInsumosVendas,
    required this.lucroLiquidoAcumulado,
    this.avariasDescontadas = const [],
    this.manutencoesDescontadas = const [],
    this.energiasDescontadas = const [],
  });

  double get saldoFundoFalha => reservaFalhaArrecadada - avariasReaisTotal;
  double get totalDescontadoManutencao => gastosManutencaoReais + gastosCalibracaoReais;
  double get saldoFundoManutencao => reservaManutencaoArrecadada - totalDescontadoManutencao;
  double get saldoFundoEnergia => energiaArrecadada - gastosEnergiaReais;
  double get totalReservasMaquina => reservaDepreciacaoArrecadada + reservaManutencaoArrecadada;
  double get faturamentoPorHora =>
      horasMaquinaFaturadas > 0 ? totalRecebidoVendas / horasMaquinaFaturadas : 0.0;
  double get lucroPorHora =>
      horasMaquinaFaturadas > 0 ? lucroLiquidoAcumulado / horasMaquinaFaturadas : 0.0;
  double get ticketMedio =>
      vendasPagasContabilizadas > 0 ? totalRecebidoVendas / vendasPagasContabilizadas : 0.0;
}

class ItemRealPayback {
  final double investido;
  final double retornoVendasPagas;
  final double perdasAvarias;
  final int vendasVinculadas;

  const ItemRealPayback({
    required this.investido,
    required this.retornoVendasPagas,
    required this.perdasAvarias,
    required this.vendasVinculadas,
  });

  double get retornoLiquido => (retornoVendasPagas - perdasAvarias).clamp(0.0, double.infinity);
  double get percentual => investido > 0 ? (retornoLiquido / investido) * 100.0 : 0.0;
  bool get quitado => investido > 0 && retornoLiquido >= investido;
  double get saldoPositivo => (retornoLiquido - investido).clamp(0.0, double.infinity);
}

class RealPaybackReport {
  final Map<String, ItemRealPayback> filamentos;
  final Map<String, ItemRealPayback> insumos;
  final Map<String, ItemRealPayback> impressoras;
  final double resultadoOperacionalLiquido;

  const RealPaybackReport({
    required this.filamentos,
    required this.insumos,
    required this.impressoras,
    required this.resultadoOperacionalLiquido,
  });
}

/// Motor analítico financeiro:
/// 1. Consolida reservas arrecadadas por venda paga (falha, manutenção, desgaste, energia, mão de obra).
/// 2. Calcula Payback real de filamentos, insumos e impressoras baseado em vendas efetivamente pagas.
class FinanceAnalyticsService {
  static String encodeFromPricingResult(
    PricingCalculationResult calc, {
    String? impressoraId,
    double? valorVendaEfetivo,
  }) {
    return SaleCostComposition.fromPricingResult(
      calc,
      impressoraId: impressoraId,
      valorVendaEfetivo: valorVendaEfetivo,
    ).encode();
  }

  /// Resolve a composição da venda (usa snapshot salvo; para vendas legadas, estima desgaste/manutenção
  /// a partir do `Tempo: X min` registrado nas observações + impressora padrão).
  static SaleCostComposition resolveComposition(
    Map<String, dynamic> venda, {
    List<Map<String, dynamic>> impressoras = const [],
    double tarifaKwhFallback = 0.90,
  }) {
    final saved = SaleCostComposition.tryDecode(venda['composicaoCustosJson']);
    if (saved != null) return saved;

    final tempoMin = OrderWorkflowService.extractTempoMinutos(venda);
    final horas = tempoMin / 60.0;
    final imp = impressoras.isNotEmpty ? impressoras.first : null;
    final valorAq = (imp?['valorAquisicao'] as num?)?.toDouble() ?? 0.0;
    final vidaUtil = (imp?['vidaUtilHoras'] as num?)?.toInt() ?? 3000;
    final manutHora = (imp?['custoManutencaoHora'] as num?)?.toDouble() ?? 0.0;
    final watts = (imp?['potenciaWatts'] as num?)?.toInt() ?? 150;

    final deprec = (vidaUtil > 0 ? (valorAq / vidaUtil) : 0.0) * horas;
    final manut = manutHora * horas;
    final energia = (watts / 1000.0) * horas * tarifaKwhFallback;

    return SaleCostComposition(
      impressoraId: imp?['id']?.toString(),
      tempoMinutos: tempoMin,
      custoDepreciacao: deprec,
      custoManutencao: manut,
      custoEnergia: energia,
      estimado: true,
    );
  }

  static double _paidRatio(Map<String, dynamic> venda) {
    final stOrc = OrderWorkflowService.statusOrcamento(venda);
    final stPag = OrderWorkflowService.statusPagamento(venda);
    if (stOrc == 'CANCELADO' || stOrc == 'RECUSADO' || stOrc == 'EXPIRADO') return 0.0;
    if (stPag == 'ESTORNADO') return 0.0;

    final total = OrderWorkflowService.valorTotal(venda);
    final pago = OrderWorkflowService.valorJaPago(venda);
    if (stPag == 'PAGO') return total > 0 ? 1.0 : 0.0;
    if (total <= 0 || pago <= 0.009) return 0.0;
    return (pago / total).clamp(0.0, 1.0);
  }

  static bool _matchesDateSince(dynamic rawDate, DateTime? since) {
    if (since == null) return true;
    final dt = DateTime.tryParse((rawDate ?? '').toString());
    if (dt == null) return true;
    return !dt.isBefore(since);
  }

  /// Calcula Contas a Receber: pedidos `APROVADO` que ainda têm saldo em aberto.
  static ({double totalAReceber, List<Map<String, dynamic>> vendasEmAberto})
      computeAccountsReceivable(List<Map<String, dynamic>> vendas) {
    final abertos = <Map<String, dynamic>>[];
    double total = 0.0;
    for (final v in vendas) {
      if (OrderWorkflowService.statusOrcamento(v) != 'APROVADO') continue;
      if (OrderWorkflowService.statusPagamento(v) == 'PAGO') continue;
      final rest = OrderWorkflowService.valorRestante(v);
      if (rest > 0.009) {
        abertos.add(v);
        total += rest;
      }
    }
    abertos.sort(
      (a, b) => OrderWorkflowService.valorRestante(b).compareTo(OrderWorkflowService.valorRestante(a)),
    );
    return (totalAReceber: total, vendasEmAberto: abertos);
  }

  static FinanceProvisionsSummary computeProvisions({
    required List<Map<String, dynamic>> vendas,
    required List<Map<String, dynamic>> movimentacoes,
    required List<Map<String, dynamic>> avarias,
    required List<Map<String, dynamic>> impressoras,
    DateTime? since,
  }) {
    int vendasPagas = 0;
    int comSnapshot = 0;
    int estimadas = 0;
    double horasFaturadas = 0.0;
    double totalRecebido = 0.0;
    double falha = 0.0;
    double manut = 0.0;
    double deprec = 0.0;
    double energia = 0.0;
    double maoDeObra = 0.0;
    double filamentos = 0.0;
    double insumos = 0.0;
    double lucro = 0.0;

    for (final v in vendas) {
      final ratio = _paidRatio(v);
      if (ratio <= 0.0) continue;
      final refDate = v['dataPagamento'] ?? v['dataCriacao'];
      if (!_matchesDateSince(refDate, since)) continue;

      vendasPagas++;
      final total = OrderWorkflowService.valorTotal(v);
      final recebido = OrderWorkflowService.statusPagamento(v) == 'PAGO'
          ? total
          : OrderWorkflowService.valorJaPago(v);
      totalRecebido += recebido;

      final comp = resolveComposition(v, impressoras: impressoras);
      if (comp.estimado) {
        estimadas++;
      } else {
        comSnapshot++;
      }

      horasFaturadas += (comp.tempoMinutos / 60.0) * ratio;
      falha += comp.reservaFalha * ratio;
      manut += comp.custoManutencao * ratio;
      deprec += comp.custoDepreciacao * ratio;
      energia += comp.custoEnergia * ratio;
      maoDeObra += comp.custoMaoDeObra * ratio;
      filamentos += comp.custoFilamentos * ratio;
      insumos += comp.custoInsumos * ratio;
      lucro += comp.lucroLiquido * ratio;
    }

    double avariasReais = 0.0;
    final avariasLista = <Map<String, dynamic>>[];
    for (final a in avarias) {
      if (!_matchesDateSince(a['dataAvaria'], since)) continue;
      final perda = ((a['custoEstimadoPerda'] as num?)?.toDouble() ?? 0.0).clamp(0.0, double.infinity);
      avariasReais += perda;
      avariasLista.add(a);
    }

    double gastosManut = 0.0;
    double gastosCalib = 0.0;
    double gastosEnergia = 0.0;
    final manutLista = <Map<String, dynamic>>[];
    final energiaLista = <Map<String, dynamic>>[];
    for (final m in movimentacoes) {
      if ((m['status'] ?? 'PAGO').toString().toUpperCase() == 'PENDENTE') continue;
      if (!_matchesDateSince(m['dataMovimentacao'], since)) continue;
      final tipo = (m['tipo'] ?? '').toString().toUpperCase();
      final cat = (m['categoria'] ?? '').toString().toUpperCase();
      final val = ((m['valor'] as num?)?.toDouble() ?? 0.0).clamp(0.0, double.infinity);
      if (tipo != 'ENTRADA' && cat == 'MANUTENCAO') {
        gastosManut += val;
        manutLista.add(m);
      } else if (tipo != 'ENTRADA' && cat == 'CALIBRACAO') {
        gastosCalib += val;
        manutLista.add(m);
      } else if (tipo != 'ENTRADA' && cat == 'ENERGIA') {
        gastosEnergia += val;
        energiaLista.add(m);
      }
    }

    return FinanceProvisionsSummary(
      vendasPagasContabilizadas: vendasPagas,
      vendasComSnapshotExato: comSnapshot,
      vendasEstimadasLegado: estimadas,
      horasMaquinaFaturadas: horasFaturadas,
      totalRecebidoVendas: totalRecebido,
      reservaFalhaArrecadada: falha,
      avariasReaisTotal: avariasReais,
      reservaManutencaoArrecadada: manut,
      gastosManutencaoReais: gastosManut,
      gastosCalibracaoReais: gastosCalib,
      reservaDepreciacaoArrecadada: deprec,
      energiaArrecadada: energia,
      gastosEnergiaReais: gastosEnergia,
      maoDeObraArrecadada: maoDeObra,
      custoFilamentosVendas: filamentos,
      custoInsumosVendas: insumos,
      lucroLiquidoAcumulado: lucro,
      avariasDescontadas: avariasLista,
      manutencoesDescontadas: manutLista,
      energiasDescontadas: energiaLista,
    );
  }

  /// Monta o snapshot `composicaoCustosJson` para uma venda originada direto do Catálogo/Conjunto.
  static String buildCatalogSaleCompositionJson({
    required Map<String, dynamic> produto,
    required List<Map<String, dynamic>> recipeFilamentos,
    required List<Map<String, dynamic>> recipeInsumos,
    required List<Map<String, dynamic>> allFilamentos,
    required List<Map<String, dynamic>> allInsumos,
    required List<Map<String, dynamic>> allImpressoras,
    Map<String, dynamic>? configGeral,
    required double valorTotal,
    int quantidadePecas = 1,
  }) {
    final qtd = quantidadePecas.clamp(1, 9999);
    final pecasMesa = ((produto['quantidadePecasNaMesa'] as num?)?.toInt() ?? 1).clamp(1, 9999);
    final tempoMesa = (produto['tempoImpressaoMinutos'] as num?)?.toInt() ?? 0;
    final tempoTotalMin = ((tempoMesa / pecasMesa) * qtd).round();
    final tempoMaoObraTotal = ((produto['tempoMaoDeObraMinutos'] as num?)?.toInt() ?? 0) * qtd;

    final impId = (produto['impressoraPadraoId'] ?? '').toString();
    Map<String, dynamic>? imp;
    if (impId.isNotEmpty) {
      for (final i in allImpressoras) {
        if (i['id']?.toString() == impId) {
          imp = i;
          break;
        }
      }
    }
    imp ??= allImpressoras.isNotEmpty ? allImpressoras.first : null;

    final filById = {
      for (final f in allFilamentos)
        if (f['id'] != null) f['id'].toString(): f,
    };
    final insById = {
      for (final i in allInsumos)
        if (i['id'] != null) i['id'].toString(): i,
    };

    double custoFil = 0.0;
    for (final rf in recipeFilamentos) {
      final f = filById[rf['filamentoId']?.toString()];
      final peso = (rf['pesoGramas'] as num?)?.toDouble() ?? 0.0;
      final precoKg = (f?['precoPago'] as num?)?.toDouble() ?? 110.0;
      final pesoIni = ((f?['pesoInicialGramas'] as num?)?.toDouble() ?? 1000.0).clamp(100.0, 100000.0);
      custoFil += peso * (precoKg / pesoIni);
    }

    double custoIns = 0.0;
    for (final ri in recipeInsumos) {
      final ins = insById[ri['insumoId']?.toString()];
      final q = (ri['quantidade'] as num?)?.toDouble() ?? 0.0;
      final precoPct = (ins?['precoPacotePago'] as num?)?.toDouble() ?? 0.0;
      final qtdComp = ((ins?['quantidadeComprada'] as num?)?.toDouble() ?? 1.0).clamp(1.0, 100000.0);
      custoIns += q * (precoPct / qtdComp);
    }

    final horas = tempoTotalMin / 60.0;
    final tarifaKwh = (configGeral?['valorKwh'] as num?)?.toDouble() ?? 0.90;
    final valorHoraMo = (configGeral?['valorHoraMaoDeObra'] as num?)?.toDouble() ?? 15.0;
    final taxaFalhaPct = (configGeral?['taxaFalhaPadraoPercentual'] as num?)?.toDouble() ?? 10.0;

    final watts = (imp?['potenciaWatts'] as num?)?.toInt() ?? 150;
    final valorAq = (imp?['valorAquisicao'] as num?)?.toDouble() ?? 0.0;
    final vidaUtil = (imp?['vidaUtilHoras'] as num?)?.toInt() ?? 3000;
    final manutHora = (imp?['custoManutencaoHora'] as num?)?.toDouble() ?? 0.0;

    final custoEnergia = (watts / 1000.0) * horas * tarifaKwh;
    final custoDeprec = (vidaUtil > 0 ? (valorAq / vidaUtil) : 0.0) * horas;
    final custoManut = manutHora * horas;
    final custoMo = (tempoMaoObraTotal / 60.0) * valorHoraMo;
    final base = custoFil + custoIns + custoEnergia + custoDeprec + custoManut + custoMo;
    final falha = base * (taxaFalhaPct / 100.0);
    final lucro = (valorTotal - (base + falha)).clamp(0.0, double.infinity);

    return SaleCostComposition(
      impressoraId: imp?['id']?.toString(),
      tempoMinutos: tempoTotalMin,
      custoFilamentos: custoFil,
      custoInsumos: custoIns,
      custoEnergia: custoEnergia,
      custoDepreciacao: custoDeprec,
      custoManutencao: custoManut,
      custoMaoDeObra: custoMo,
      reservaFalha: falha,
      lucroLiquido: lucro,
      estimado: false,
    ).encode();
  }

  /// Calcula o Payback real de Filamentos, Insumos e Impressoras usando vendas efetivamente pagas,
  /// rateando receita proporcionalmente ao consumo real em cada pedido e descontando perdas de avarias.
  static RealPaybackReport computeRealPayback({
    required List<Map<String, dynamic>> vendas,
    required List<Map<String, dynamic>> movimentacoes,
    required List<Map<String, dynamic>> avarias,
    required List<Map<String, dynamic>> filamentos,
    required List<Map<String, dynamic>> insumos,
    required List<Map<String, dynamic>> impressoras,
  }) {
    final filRetorno = <String, double>{};
    final filVendas = <String, int>{};
    final insRetorno = <String, double>{};
    final insVendas = <String, int>{};

    for (final v in vendas) {
      final ratio = _paidRatio(v);
      if (ratio <= 0.0) continue;

      final total = OrderWorkflowService.valorTotal(v);
      final recebido = OrderWorkflowService.statusPagamento(v) == 'PAGO'
          ? total
          : OrderWorkflowService.valorJaPago(v);
      if (recebido <= 0) continue;

      // Rateio de receita paga entre os filamentos usados na venda (proporcional ao peso usado)
      final filJson = (v['filamentosJson'] ?? '').toString().trim();
      if (filJson.isNotEmpty) {
        try {
          final decoded = jsonDecode(filJson);
          if (decoded is List && decoded.isNotEmpty) {
            final pesos = <String, double>{};
            double somaPeso = 0.0;
            for (final entry in decoded) {
              if (entry is Map) {
                final id = (entry['filamentoId'] ?? '').toString().trim();
                final p = (entry['pesoGramas'] as num?)?.toDouble() ?? 0.0;
                if (id.isNotEmpty && p > 0) {
                  pesos[id] = (pesos[id] ?? 0.0) + p;
                  somaPeso += p;
                }
              }
            }
            if (somaPeso > 0) {
              for (final e in pesos.entries) {
                filRetorno[e.key] = (filRetorno[e.key] ?? 0.0) + (recebido * (e.value / somaPeso));
                filVendas[e.key] = (filVendas[e.key] ?? 0) + 1;
              }
            }
          }
        } catch (_) {}
      }

      // Rateio entre insumos usados na venda (proporcional à quantidade usada)
      final insJson = (v['insumosJson'] ?? '').toString().trim();
      if (insJson.isNotEmpty) {
        try {
          final decoded = jsonDecode(insJson);
          if (decoded is List && decoded.isNotEmpty) {
            final qtds = <String, double>{};
            double somaQtd = 0.0;
            for (final entry in decoded) {
              if (entry is Map) {
                final id = (entry['insumoId'] ?? '').toString().trim();
                final q = (entry['quantidade'] as num?)?.toDouble() ?? 0.0;
                if (id.isNotEmpty && q > 0) {
                  qtds[id] = (qtds[id] ?? 0.0) + q;
                  somaQtd += q;
                }
              }
            }
            if (somaQtd > 0) {
              for (final e in qtds.entries) {
                insRetorno[e.key] = (insRetorno[e.key] ?? 0.0) + (recebido * (e.value / somaQtd));
                insVendas[e.key] = (insVendas[e.key] ?? 0) + 1;
              }
            }
          }
        } catch (_) {}
      }
    }

    // Vendas avulsas de insumos registradas direto no Caixa (ex.: Catálogo -> Insumos)
    for (final m in movimentacoes) {
      if ((m['status'] ?? 'PAGO').toString().toUpperCase() == 'PENDENTE') continue;
      final tipo = (m['tipo'] ?? '').toString().toUpperCase();
      final cat = (m['categoria'] ?? '').toString().toUpperCase();
      if (tipo != 'ENTRADA' || cat != 'VENDA_INSUMO') continue;
      final refId = (m['referenciaId'] ?? '').toString().trim();
      final val = ((m['valor'] as num?)?.toDouble() ?? 0.0).clamp(0.0, double.infinity);
      if (refId.isNotEmpty && val > 0) {
        insRetorno[refId] = (insRetorno[refId] ?? 0.0) + val;
        insVendas[refId] = (insVendas[refId] ?? 0) + 1;
      }
    }

    // Perdas de avarias por item (filamento ou insumo)
    final perdasPorItem = <String, double>{};
    for (final a in avarias) {
      final itemId = (a['itemId'] ?? '').toString().trim();
      final perda = ((a['custoEstimadoPerda'] as num?)?.toDouble() ?? 0.0).clamp(0.0, double.infinity);
      if (itemId.isNotEmpty && perda > 0) {
        perdasPorItem[itemId] = (perdasPorItem[itemId] ?? 0.0) + perda;
      }
    }

    final filMap = <String, ItemRealPayback>{};
    for (final f in filamentos) {
      final id = (f['id'] ?? '').toString();
      if (id.isEmpty) continue;
      filMap[id] = ItemRealPayback(
        investido: ((f['precoPago'] as num?)?.toDouble() ?? 0.0).clamp(0.0, double.infinity),
        retornoVendasPagas: filRetorno[id] ?? 0.0,
        perdasAvarias: perdasPorItem[id] ?? 0.0,
        vendasVinculadas: filVendas[id] ?? 0,
      );
    }

    final insMap = <String, ItemRealPayback>{};
    for (final i in insumos) {
      final id = (i['id'] ?? '').toString();
      if (id.isEmpty) continue;
      insMap[id] = ItemRealPayback(
        investido: ((i['precoPacotePago'] as num?)?.toDouble() ?? 0.0).clamp(0.0, double.infinity),
        retornoVendasPagas: insRetorno[id] ?? 0.0,
        perdasAvarias: perdasPorItem[id] ?? 0.0,
        vendasVinculadas: insVendas[id] ?? 0,
      );
    }

    // Resultado operacional líquido do caixa (entradas - saídas operacionais, sem abater compra da máquina)
    double entradas = 0.0;
    double saidasOperacionais = 0.0;
    for (final m in movimentacoes) {
      if ((m['status'] ?? 'PAGO').toString().toUpperCase() == 'PENDENTE') continue;
      final tipo = (m['tipo'] ?? '').toString().toUpperCase();
      final val = ((m['valor'] as num?)?.toDouble() ?? 0.0).clamp(0.0, double.infinity);
      if (tipo == 'ENTRADA') {
        entradas += val;
      } else if (tipo != 'SAIDA_INVESTIMENTO') {
        saidasOperacionais += val;
      }
    }
    final resultadoOperacional = (entradas - saidasOperacionais).clamp(0.0, double.infinity);

    final totalInvImp = impressoras.fold<double>(
      0.0,
      (s, imp) => s + (((imp['valorAquisicao'] as num?)?.toDouble() ?? 0.0).clamp(0.0, double.infinity)),
    );
    final impMap = <String, ItemRealPayback>{};
    for (final imp in impressoras) {
      final id = (imp['id'] ?? '').toString();
      if (id.isEmpty) continue;
      final inv = ((imp['valorAquisicao'] as num?)?.toDouble() ?? 0.0).clamp(0.0, double.infinity);
      final peso = totalInvImp > 0 ? inv / totalInvImp : 0.0;
      impMap[id] = ItemRealPayback(
        investido: inv,
        retornoVendasPagas: resultadoOperacional * peso,
        perdasAvarias: 0.0,
        vendasVinculadas: 0,
      );
    }

    return RealPaybackReport(
      filamentos: filMap,
      insumos: insMap,
      impressoras: impMap,
      resultadoOperacionalLiquido: resultadoOperacional,
    );
  }
}
