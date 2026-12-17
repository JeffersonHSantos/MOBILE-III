import '../database/db_helper.dart';

/// Prévia de uma parcela mensal gerada a partir de uma compra de estoque ou investimento.
class PurchaseInstallmentPreview {
  final int numero;
  final int totalParcelas;
  final double valor;
  final DateTime dataVencimento;
  final String status; // 'PAGO' | 'PENDENTE'

  const PurchaseInstallmentPreview({
    required this.numero,
    required this.totalParcelas,
    required this.valor,
    required this.dataVencimento,
    required this.status,
  });

  bool get isPaga => status == 'PAGO';
  bool get isFutura => status == 'PENDENTE';
}

/// Item já cadastrado no Estoque/Equipamentos que ainda não possui lançamento de compra no Financeiro.
class UnregisteredStockPurchase {
  final String itemTipo; // 'FILAMENTO' | 'INSUMO' | 'IMPRESSORA'
  final String itemId;
  final String titulo;
  final String subtitulo;
  final double valorTotal;
  final DateTime dataCompra;
  final int parcelas;

  const UnregisteredStockPurchase({
    required this.itemTipo,
    required this.itemId,
    required this.titulo,
    required this.subtitulo,
    required this.valorTotal,
    required this.dataCompra,
    required this.parcelas,
  });
}

/// Resumo mensal de parcelas/saídas futuras (A Pagar).
class MonthlyInstallmentBucket {
  final int year;
  final int month;
  final String label; // ex.: "Jan/2027"
  final double total;
  final double filamentos;
  final double insumos;
  final double impressoras;
  final double outros;
  final int quantidadeParcelas;

  const MonthlyInstallmentBucket({
    required this.year,
    required this.month,
    required this.label,
    required this.total,
    required this.filamentos,
    required this.insumos,
    required this.impressoras,
    required this.outros,
    required this.quantidadeParcelas,
  });
}

/// Detalhamento financeiro completo do período + compromissos futuros (A Pagar) e recebíveis avulsos.
class FinanceExpenseBreakdown {
  final double entradas;
  final double gastosFilamentos;
  final double gastosInsumos;
  final double despesasOperacionais;
  final double investimentosMaquinas;
  final double totalSaidasEfetivadas;
  final double resultadoOperacional; // entradas - (estoque + despesas operacionais), sem CAPEX de máquinas
  final double saldoGeralCaixa; // entradas - todas as saídas efetivadas
  final double totalAPagar; // soma de todas as saídas PENDENTE (parcelas futuras)
  final int quantidadeAPagar;
  final double totalAReceberMovs; // soma de entradas PENDENTE (vendas fiado/pendentes)
  final int quantidadeAReceberMovs;
  final List<MonthlyInstallmentBucket> compromissosPorMes;

  const FinanceExpenseBreakdown({
    required this.entradas,
    required this.gastosFilamentos,
    required this.gastosInsumos,
    required this.despesasOperacionais,
    required this.investimentosMaquinas,
    required this.totalSaidasEfetivadas,
    required this.resultadoOperacional,
    required this.saldoGeralCaixa,
    required this.totalAPagar,
    required this.quantidadeAPagar,
    required this.totalAReceberMovs,
    required this.quantidadeAReceberMovs,
    required this.compromissosPorMes,
  });

  double get gastosEstoqueTotal => gastosFilamentos + gastosInsumos;
}

/// Motor de parcelamento e integração entre compras de Estoque/Equipamentos e o Financeiro.
class StockPurchaseFinanceService {
  static const List<int> parcelasPadrao = [1, 2, 3, 4, 5, 6, 8, 10, 12, 18, 24];

  static const List<String> _mesesCurtos = [
    'Jan',
    'Fev',
    'Mar',
    'Abr',
    'Mai',
    'Jun',
    'Jul',
    'Ago',
    'Set',
    'Out',
    'Nov',
    'Dez',
  ];

  /// Soma `monthsToAdd` meses a uma data preservando o dia com segurança (ex: 31/01 + 1 mês -> 28/02).
  static DateTime addMonthsSafe(DateTime base, int monthsToAdd) {
    final totalMonths = (base.year * 12) + (base.month - 1) + monthsToAdd;
    final targetYear = totalMonths ~/ 12;
    final targetMonth = (totalMonths % 12) + 1;
    final lastDayOfTargetMonth = DateTime(targetYear, targetMonth + 1, 0).day;
    final safeDay = base.day > lastDayOfTargetMonth ? lastDayOfTargetMonth : base.day;
    return DateTime(targetYear, targetMonth, safeDay, base.hour, base.minute, base.second);
  }

  /// Gera a prévia exata das parcelas mensais sem perda de centavos.
  /// Parcelas com data até hoje (inclusive) entram como `PAGO`; parcelas futuras entram como `PENDENTE`.
  static List<PurchaseInstallmentPreview> buildInstallments({
    required double valorTotal,
    required DateTime dataCompra,
    required int parcelas,
    DateTime? referenciaHoje,
  }) {
    final total = valorTotal.isFinite ? valorTotal.clamp(0.0, 99999999.0) : 0.0;
    if (total <= 0.009) return const [];

    final n = parcelas.clamp(1, 60);
    final hoje = referenciaHoje ?? DateTime.now();
    final fimHoje = DateTime(hoje.year, hoje.month, hoje.day, 23, 59, 59);

    final totalCentavos = (total * 100).round();
    final baseCentavos = totalCentavos ~/ n;
    final restoCentavos = totalCentavos - (baseCentavos * n);

    final list = <PurchaseInstallmentPreview>[];
    for (int i = 0; i < n; i++) {
      // Centavos de arredondamento vão na última parcela para a soma bater no centavo exato
      final centavos = (i == n - 1) ? (baseCentavos + restoCentavos) : baseCentavos;
      final valorParcela = centavos / 100.0;
      final dt = addMonthsSafe(dataCompra, i);
      final dtDia = DateTime(dt.year, dt.month, dt.day);
      final status = !dtDia.isAfter(fimHoje) ? 'PAGO' : 'PENDENTE';
      list.add(
        PurchaseInstallmentPreview(
          numero: i + 1,
          totalParcelas: n,
          valor: double.parse(valorParcela.toStringAsFixed(2)),
          dataVencimento: dt,
          status: status,
        ),
      );
    }
    return list;
  }

  static String _tipoMovParaItem(String itemTipo) {
    return itemTipo.trim().toUpperCase() == 'IMPRESSORA'
        ? 'SAIDA_INVESTIMENTO'
        : 'SAIDA_ESTOQUE';
  }

  static String _prefixoDescricao(String itemTipo) {
    switch (itemTipo.trim().toUpperCase()) {
      case 'FILAMENTO':
        return 'Compra Filamento';
      case 'INSUMO':
        return 'Compra Insumo';
      case 'IMPRESSORA':
        return 'Investimento Impressora';
      default:
        return 'Compra';
    }
  }

  /// Registra (ou atualiza sem duplicar) uma compra de Filamento, Insumo ou Impressora no Financeiro,
  /// dividindo automaticamente em parcelas mensais quando `parcelas > 1`.
  static Future<({int totalParcelas, int pagasAgora, int futuras})> registrarCompraNoFinanceiro({
    required String itemTipo, // 'FILAMENTO' | 'INSUMO' | 'IMPRESSORA'
    required String itemId,
    required String tituloItem,
    required double valorTotal,
    required DateTime dataCompra,
    required int parcelas,
    bool substituirExistentes = true,
    DateTime? referenciaHoje,
  }) async {
    final cat = itemTipo.trim().toUpperCase();
    final cleanId = itemId.trim();
    if (cleanId.isEmpty || valorTotal <= 0.009) {
      return (totalParcelas: 0, pagasAgora: 0, futuras: 0);
    }

    if (substituirExistentes) {
      final movs = await DbHelper.getAll('movimentacoes_caixa');
      for (final m in movs) {
        final ref = (m['referenciaId'] ?? '').toString().trim();
        final mCat = (m['categoria'] ?? '').toString().trim().toUpperCase();
        final mTipo = (m['tipo'] ?? '').toString().trim().toUpperCase();
        if (ref == cleanId && mCat == cat && mTipo != 'ENTRADA' && m['id'] != null) {
          await DbHelper.delete('movimentacoes_caixa', m['id'].toString());
        }
      }
    }

    final installments = buildInstallments(
      valorTotal: valorTotal,
      dataCompra: dataCompra,
      parcelas: parcelas,
      referenciaHoje: referenciaHoje,
    );
    if (installments.isEmpty) {
      return (totalParcelas: 0, pagasAgora: 0, futuras: 0);
    }

    final tipoMov = _tipoMovParaItem(cat);
    final prefixo = _prefixoDescricao(cat);
    final tituloLimpo = tituloItem.trim().isEmpty ? 'Item' : tituloItem.trim();

    int pagas = 0;
    int futuras = 0;
    for (final p in installments) {
      final sufixoParcela = p.totalParcelas > 1
          ? ' (Parcela ${p.numero}/${p.totalParcelas})'
          : '';
      final movId = 'compra_${cat.toLowerCase()}_${cleanId}_p${p.numero}de${p.totalParcelas}';
      await DbHelper.insert('movimentacoes_caixa', {
        'id': movId,
        'tipo': tipoMov,
        'categoria': cat,
        'referenciaId': cleanId,
        'descricao': '$prefixo: $tituloLimpo$sufixoParcela',
        'valor': p.valor,
        'dataMovimentacao': p.dataVencimento.toIso8601String(),
        'status': p.status,
      });
      if (p.isPaga) {
        pagas++;
      } else {
        futuras++;
      }
    }

    return (totalParcelas: installments.length, pagasAgora: pagas, futuras: futuras);
  }

  /// Lista todos os Filamentos, Insumos e Impressoras já cadastrados que ainda não têm
  /// lançamento de compra/investimento registrado em `movimentacoes_caixa`.
  static List<UnregisteredStockPurchase> findUnregisteredStockPurchases({
    required List<Map<String, dynamic>> filamentos,
    required List<Map<String, dynamic>> insumos,
    required List<Map<String, dynamic>> impressoras,
    required List<Map<String, dynamic>> movimentacoes,
  }) {
    final registeredKeys = <String>{};
    for (final m in movimentacoes) {
      final tipo = (m['tipo'] ?? '').toString().trim().toUpperCase();
      if (tipo == 'ENTRADA') continue;
      final cat = (m['categoria'] ?? '').toString().trim().toUpperCase();
      final ref = (m['referenciaId'] ?? '').toString().trim();
      if (ref.isNotEmpty && (cat == 'FILAMENTO' || cat == 'INSUMO' || cat == 'IMPRESSORA')) {
        registeredKeys.add('$cat:$ref');
      }
    }

    final out = <UnregisteredStockPurchase>[];

    for (final f in filamentos) {
      final id = (f['id'] ?? '').toString().trim();
      final valor = (f['precoPago'] as num?)?.toDouble() ?? 0.0;
      if (id.isEmpty || valor <= 0.009) continue;
      if (registeredKeys.contains('FILAMENTO:$id')) continue;
      final titulo = '${f['marca'] ?? ''} ${f['corNome'] ?? ''} (${f['material'] ?? 'PLA'})'.trim();
      final pesoIni = (f['pesoInicialGramas'] as num?)?.toDouble() ?? 1000.0;
      out.add(
        UnregisteredStockPurchase(
          itemTipo: 'FILAMENTO',
          itemId: id,
          titulo: titulo,
          subtitulo: 'Filamento • ${pesoIni.toStringAsFixed(0)}g',
          valorTotal: valor,
          dataCompra: DateTime.tryParse((f['dataCompra'] ?? '').toString()) ?? DateTime.now(),
          parcelas: ((f['parcelas'] as num?)?.toInt() ?? 1).clamp(1, 60),
        ),
      );
    }

    for (final ins in insumos) {
      final id = (ins['id'] ?? '').toString().trim();
      final valor = (ins['precoPacotePago'] as num?)?.toDouble() ?? 0.0;
      if (id.isEmpty || valor <= 0.009) continue;
      if (registeredKeys.contains('INSUMO:$id')) continue;
      final nome = (ins['nome'] ?? 'Insumo').toString().trim();
      final qtd = (ins['quantidadeComprada'] as num?)?.toInt() ?? 1;
      out.add(
        UnregisteredStockPurchase(
          itemTipo: 'INSUMO',
          itemId: id,
          titulo: '$nome ($qtd un)',
          subtitulo: 'Insumo • ${ins['categoria'] ?? 'ACESSORIO'}',
          valorTotal: valor,
          dataCompra: DateTime.tryParse((ins['dataCompra'] ?? '').toString()) ?? DateTime.now(),
          parcelas: ((ins['parcelas'] as num?)?.toInt() ?? 1).clamp(1, 60),
        ),
      );
    }

    for (final imp in impressoras) {
      final id = (imp['id'] ?? '').toString().trim();
      final valor = (imp['valorAquisicao'] as num?)?.toDouble() ?? 0.0;
      if (id.isEmpty || valor <= 0.009) continue;
      if (registeredKeys.contains('IMPRESSORA:$id')) continue;
      final nome = (imp['nome'] ?? 'Impressora 3D').toString().trim();
      out.add(
        UnregisteredStockPurchase(
          itemTipo: 'IMPRESSORA',
          itemId: id,
          titulo: nome,
          subtitulo: 'Impressora 3D • Investimento',
          valorTotal: valor,
          dataCompra: DateTime.tryParse((imp['dataCompra'] ?? '').toString()) ?? DateTime.now(),
          parcelas: ((imp['parcelas'] as num?)?.toInt() ?? 1).clamp(1, 60),
        ),
      );
    }

    return out;
  }

  /// Consolida gastos do período (Filamentos, Insumos, Despesas Operacionais e Investimentos separados)
  /// e agrupa todas as parcelas/contas futuras a pagar mês a mês.
  static FinanceExpenseBreakdown summarizeExpensesAndInstallments({
    required List<Map<String, dynamic>> movimentacoesPeriodo,
    required List<Map<String, dynamic>> todasMovimentacoes,
  }) {
    double entradas = 0.0;
    double gastosFilamentos = 0.0;
    double gastosInsumos = 0.0;
    double despesasOperacionais = 0.0;
    double investimentosMaquinas = 0.0;

    for (final m in movimentacoesPeriodo) {
      final status = (m['status'] ?? 'PAGO').toString().trim().toUpperCase();
      if (status == 'PENDENTE') continue;
      final tipo = (m['tipo'] ?? '').toString().trim().toUpperCase();
      final cat = (m['categoria'] ?? 'OUTROS').toString().trim().toUpperCase();
      final val = ((m['valor'] as num?)?.toDouble() ?? 0.0).clamp(0.0, double.infinity);
      if (val <= 0) continue;

      if (tipo == 'ENTRADA') {
        entradas += val;
      } else if (tipo == 'SAIDA_INVESTIMENTO' || cat == 'IMPRESSORA') {
        investimentosMaquinas += val;
      } else if (cat == 'FILAMENTO') {
        gastosFilamentos += val;
      } else if (cat == 'INSUMO') {
        gastosInsumos += val;
      } else {
        despesasOperacionais += val;
      }
    }

    final totalSaidasEfetivadas =
        gastosFilamentos + gastosInsumos + despesasOperacionais + investimentosMaquinas;
    final resultadoOperacional =
        entradas - (gastosFilamentos + gastosInsumos + despesasOperacionais);
    final saldoGeralCaixa = entradas - totalSaidasEfetivadas;

    double totalAPagar = 0.0;
    int qtdAPagar = 0;
    double totalAReceberMovs = 0.0;
    int qtdAReceberMovs = 0;

    final Map<String, ({int y, int m, double fil, double ins, double imp, double out, int count})> buckets = {};

    for (final m in todasMovimentacoes) {
      final status = (m['status'] ?? 'PAGO').toString().trim().toUpperCase();
      if (status != 'PENDENTE') continue;
      final tipo = (m['tipo'] ?? '').toString().trim().toUpperCase();
      final cat = (m['categoria'] ?? 'OUTROS').toString().trim().toUpperCase();
      final val = ((m['valor'] as num?)?.toDouble() ?? 0.0).clamp(0.0, double.infinity);

      if (tipo == 'ENTRADA') {
        totalAReceberMovs += val;
        qtdAReceberMovs++;
      } else {
        totalAPagar += val;
        qtdAPagar++;
        final dt = DateTime.tryParse((m['dataMovimentacao'] ?? '').toString()) ?? DateTime.now();
        final key = '${dt.year}-${dt.month.toString().padLeft(2, '0')}';
        final prev = buckets[key] ?? (y: dt.year, m: dt.month, fil: 0.0, ins: 0.0, imp: 0.0, out: 0.0, count: 0);
        buckets[key] = (
          y: prev.y,
          m: prev.m,
          fil: prev.fil + (cat == 'FILAMENTO' ? val : 0.0),
          ins: prev.ins + (cat == 'INSUMO' ? val : 0.0),
          imp: prev.imp + ((tipo == 'SAIDA_INVESTIMENTO' || cat == 'IMPRESSORA') ? val : 0.0),
          out: prev.out +
              ((cat != 'FILAMENTO' && cat != 'INSUMO' && cat != 'IMPRESSORA' && tipo != 'SAIDA_INVESTIMENTO')
                  ? val
                  : 0.0),
          count: prev.count + 1,
        );
      }
    }

    final sortedKeys = buckets.keys.toList()..sort();
    final compromissosPorMes = sortedKeys.map((k) {
      final b = buckets[k]!;
      final label = '${_mesesCurtos[(b.m - 1).clamp(0, 11)]}/${b.y}';
      return MonthlyInstallmentBucket(
        year: b.y,
        month: b.m,
        label: label,
        total: double.parse((b.fil + b.ins + b.imp + b.out).toStringAsFixed(2)),
        filamentos: double.parse(b.fil.toStringAsFixed(2)),
        insumos: double.parse(b.ins.toStringAsFixed(2)),
        impressoras: double.parse(b.imp.toStringAsFixed(2)),
        outros: double.parse(b.out.toStringAsFixed(2)),
        quantidadeParcelas: b.count,
      );
    }).toList();

    return FinanceExpenseBreakdown(
      entradas: double.parse(entradas.toStringAsFixed(2)),
      gastosFilamentos: double.parse(gastosFilamentos.toStringAsFixed(2)),
      gastosInsumos: double.parse(gastosInsumos.toStringAsFixed(2)),
      despesasOperacionais: double.parse(despesasOperacionais.toStringAsFixed(2)),
      investimentosMaquinas: double.parse(investimentosMaquinas.toStringAsFixed(2)),
      totalSaidasEfetivadas: double.parse(totalSaidasEfetivadas.toStringAsFixed(2)),
      resultadoOperacional: double.parse(resultadoOperacional.toStringAsFixed(2)),
      saldoGeralCaixa: double.parse(saldoGeralCaixa.toStringAsFixed(2)),
      totalAPagar: double.parse(totalAPagar.toStringAsFixed(2)),
      quantidadeAPagar: qtdAPagar,
      totalAReceberMovs: double.parse(totalAReceberMovs.toStringAsFixed(2)),
      quantidadeAReceberMovs: qtdAReceberMovs,
      compromissosPorMes: compromissosPorMes,
    );
  }
}
