import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../../database/db_helper.dart';
import '../../../widgets/app_ui.dart';

class FinanceScreen extends StatefulWidget {
  const FinanceScreen({super.key});

  @override
  State<FinanceScreen> createState() => _FinanceScreenState();
}

class _FinanceScreenState extends State<FinanceScreen> {
  final _currencyFormat = NumberFormat.currency(locale: 'pt_BR', symbol: 'R\$');
  List<Map<String, dynamic>> _movimentacoes = [];
  List<Map<String, dynamic>> _impressoras = [];
  List<Map<String, dynamic>> _filamentos = [];
  List<Map<String, dynamic>> _insumos = [];
  bool _isLoading = true;
  int _selectedSection = 0; // 0 = Caixa & Extrato, 1 = Payback Completo
  String _paybackFilter = 'TODOS'; // TODOS, IMPRESSORA, FILAMENTO, INSUMO

  @override
  void initState() {
    super.initState();
    _carregar();
  }

  Future<void> _carregar() async {
    setState(() => _isLoading = true);
    final movs = await DbHelper.getAll('movimentacoes_caixa');
    final imps = await DbHelper.getAll('impressoras');
    final fils = await DbHelper.getAll('filamentos');
    final ins = await DbHelper.getAll('insumos');
    if (mounted) {
      setState(() {
        _movimentacoes = movs.reversed.toList();
        _impressoras = imps;
        _filamentos = fils;
        _insumos = ins;
        _isLoading = false;
      });
    }
  }

  Future<void> _novaMovimentacao() async {
    String tipo = 'ENTRADA';
    String categoria = 'OUTROS';
    final descCtrl = TextEditingController();
    final valorCtrl = TextEditingController();

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDlgState) => AlertDialog(
          title: const Text('Novo Lançamento no Caixa'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<String>(
                  value: tipo,
                  decoration: const InputDecoration(labelText: 'Tipo', border: OutlineInputBorder()),
                  items: const [
                    DropdownMenuItem(value: 'ENTRADA', child: Text('Entrada (Receita)')),
                    DropdownMenuItem(value: 'SAIDA_ESTOQUE', child: Text('Saída - Compra de Estoque')),
                    DropdownMenuItem(value: 'SAIDA_INVESTIMENTO', child: Text('Saída - Investimento / Máquina')),
                    DropdownMenuItem(value: 'SAIDA_DESPESA', child: Text('Saída - Despesa Geral')),
                  ],
                  onChanged: (v) => setDlgState(() => tipo = v ?? 'ENTRADA'),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  value: categoria,
                  decoration: const InputDecoration(labelText: 'Categoria', border: OutlineInputBorder()),
                  items: const [
                    DropdownMenuItem(value: 'VENDA', child: Text('Venda')),
                    DropdownMenuItem(value: 'FILAMENTO', child: Text('Filamento')),
                    DropdownMenuItem(value: 'INSUMO', child: Text('Insumo')),
                    DropdownMenuItem(value: 'IMPRESSORA', child: Text('Impressora')),
                    DropdownMenuItem(value: 'MANUTENCAO', child: Text('Manutenção')),
                    DropdownMenuItem(value: 'OUTROS', child: Text('Outros')),
                  ],
                  onChanged: (v) => setDlgState(() => categoria = v ?? 'OUTROS'),
                ),
                const SizedBox(height: 10),
                TextFormField(
                  controller: descCtrl,
                  decoration: const InputDecoration(labelText: 'Descrição', border: OutlineInputBorder()),
                ),
                const SizedBox(height: 10),
                TextFormField(
                  controller: valorCtrl,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(labelText: 'Valor (R\$)', border: OutlineInputBorder()),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
            ElevatedButton(
              onPressed: () async {
                final val = double.tryParse(valorCtrl.text.replaceAll(',', '.')) ?? 0.0;
                if (descCtrl.text.trim().isEmpty || val <= 0) return;

                await DbHelper.insert('movimentacoes_caixa', {
                  'tipo': tipo,
                  'categoria': categoria,
                  'descricao': descCtrl.text.trim(),
                  'valor': val,
                  'dataMovimentacao': DateTime.now().toIso8601String(),
                  'status': 'PAGO',
                });
                if (!ctx.mounted) return;
                Navigator.pop(ctx);
                _carregar();
              },
              child: const Text('Registrar'),
            ),
          ],
        ),
      ),
    );
  }

  List<_PaybackItem> _buildPaybackItems(double totalEntradas) {
    final items = <_PaybackItem>[];

    // 1. Impressoras: retorno proporcional da receita bruta sobre o parque de máquinas
    final totalImpInvestido = _impressoras.fold<double>(
      0.0,
      (sum, imp) => sum + ((imp['valorAquisicao'] as num?)?.toDouble() ?? 0.0),
    );
    for (final imp in _impressoras) {
      final inv = (imp['valorAquisicao'] as num?)?.toDouble() ?? 0.0;
      final peso = totalImpInvestido > 0 ? inv / totalImpInvestido : 0.0;
      final recuperado = totalEntradas * peso;
      items.add(_PaybackItem(
        categoria: 'IMPRESSORA',
        titulo: (imp['nome'] ?? 'Impressora').toString(),
        subtitulo: '${imp['potenciaWatts'] ?? 0}W • Vida útil ${imp['vidaUtilHoras'] ?? 0}h',
        investido: inv,
        recuperado: recuperado,
        color: const Color(0xFF4F46E5),
        icon: Icons.print_rounded,
      ));
    }

    // 2. Filamentos: retorno estimado pelo consumo realizado (pesoInicial - pesoAtual) + receita
    for (final fil in _filamentos) {
      final preco = (fil['precoPago'] as num?)?.toDouble() ?? 0.0;
      final inicial = (fil['pesoInicialGramas'] as num?)?.toDouble() ?? 1000.0;
      final atual = (fil['pesoAtualGramas'] as num?)?.toDouble() ?? inicial;
      final consumido = (inicial - atual).clamp(0.0, inicial);
      final proporcaoUso = inicial > 0 ? consumido / inicial : 0.0;
      final recuperado = preco * proporcaoUso;
      items.add(_PaybackItem(
        categoria: 'FILAMENTO',
        titulo: '${fil['marca'] ?? ''} • ${fil['corNome'] ?? ''}'.trim(),
        subtitulo: '${fil['material'] ?? 'PLA'} • Consumido ${consumido.toStringAsFixed(0)}g de ${inicial.toStringAsFixed(0)}g',
        investido: preco,
        recuperado: recuperado,
        color: const Color(0xFF059669),
        icon: Icons.palette_outlined,
      ));
    }

    // 3. Insumos: retorno estimado pelo consumo realizado (quantidadeComprada - quantidadeAtual)
    for (final ins in _insumos) {
      final preco = (ins['precoPacotePago'] as num?)?.toDouble() ?? 0.0;
      final comprada = (ins['quantidadeComprada'] as num?)?.toInt() ?? 0;
      final atual = (ins['quantidadeAtual'] as num?)?.toInt() ?? comprada;
      final consumida = (comprada - atual).clamp(0, comprada);
      final proporcaoUso = comprada > 0 ? consumida / comprada : 0.0;
      final recuperado = preco * proporcaoUso;
      items.add(_PaybackItem(
        categoria: 'INSUMO',
        titulo: (ins['nome'] ?? 'Insumo').toString(),
        subtitulo: '${ins['categoria'] ?? 'ACESSORIO'} • Usado $consumida de $comprada un',
        investido: preco,
        recuperado: recuperado,
        color: const Color(0xFFD97706),
        icon: Icons.extension_rounded,
      ));
    }

    return items;
  }

  @override
  Widget build(BuildContext context) {
    double totalEntradas = 0.0;
    double totalSaidas = 0.0;

    for (final m in _movimentacoes) {
      final v = (m['valor'] as num?)?.toDouble() ?? 0.0;
      if (m['tipo'] == 'ENTRADA') {
        totalEntradas += v;
      } else {
        totalSaidas += v;
      }
    }

    final saldo = totalEntradas - totalSaidas;
    final allPaybacks = _buildPaybackItems(totalEntradas);
    final filteredPaybacks = _paybackFilter == 'TODOS'
        ? allPaybacks
        : allPaybacks.where((p) => p.categoria == _paybackFilter).toList();

    final investimentoTotalGeral = allPaybacks.fold<double>(0.0, (s, p) => s + p.investido);
    final recuperadoTotalGeral = allPaybacks.fold<double>(0.0, (s, p) => s + p.recuperado);
    final paybackGeralPercent = investimentoTotalGeral > 0
        ? ((recuperadoTotalGeral / investimentoTotalGeral) * 100).clamp(0.0, 100.0)
        : 0.0;

    double investimentoMaquinas = 0.0;
    for (final imp in _impressoras) {
      investimentoMaquinas += (imp['valorAquisicao'] as num?)?.toDouble() ?? 0.0;
    }
    final paybackMaquinasPercent = investimentoMaquinas > 0
        ? ((totalEntradas / investimentoMaquinas) * 100).clamp(0.0, 100.0)
        : 0.0;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Financeiro, Caixa & ROI'),
        actions: [
          IconButton(
            tooltip: 'Atualizar',
            icon: const Icon(Icons.refresh_rounded),
            onPressed: _carregar,
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _novaMovimentacao,
        icon: const Icon(Icons.add),
        label: const Text('Lançamento'),
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                // Seletor horizontal estilo catálogo (Caixa vs Payback Completo)
                Container(
                  color: Theme.of(context).colorScheme.surface,
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                  child: Row(
                    children: [
                      Expanded(
                        child: _SectionTabChip(
                          label: 'Caixa & Extrato',
                          icon: Icons.account_balance_wallet_outlined,
                          selected: _selectedSection == 0,
                          onTap: () => setState(() => _selectedSection = 0),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _SectionTabChip(
                          label: 'Payback (${allPaybacks.length})',
                          icon: Icons.trending_up_rounded,
                          selected: _selectedSection == 1,
                          onTap: () => setState(() => _selectedSection = 1),
                        ),
                      ),
                    ],
                  ),
                ),

                Expanded(
                  child: _selectedSection == 0
                      ? _buildCaixaView(
                          totalEntradas: totalEntradas,
                          totalSaidas: totalSaidas,
                          saldo: saldo,
                          investimentoMaquinas: investimentoMaquinas,
                          paybackMaquinasPercent: paybackMaquinasPercent,
                        )
                      : _buildPaybackView(
                          filteredPaybacks: filteredPaybacks,
                          investimentoTotal: investimentoTotalGeral,
                          recuperadoTotal: recuperadoTotalGeral,
                          paybackGeralPercent: paybackGeralPercent,
                        ),
                ),
              ],
            ),
    );
  }

  Widget _buildCaixaView({
    required double totalEntradas,
    required double totalSaidas,
    required double saldo,
    required double investimentoMaquinas,
    required double paybackMaquinasPercent,
  }) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: _FinanceSummaryCard(
                      title: 'Entradas',
                      value: _currencyFormat.format(totalEntradas),
                      color: const Color(0xFF10B981),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _FinanceSummaryCard(
                      title: 'Saídas / Perdas',
                      value: _currencyFormat.format(totalSaidas),
                      color: const Color(0xFFEF4444),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _FinanceSummaryCard(
                      title: 'Saldo Caixa',
                      value: _currencyFormat.format(saldo),
                      color: saldo >= 0 ? const Color(0xFF4F46E5) : const Color(0xFFDC2626),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              InkWell(
                onTap: () => setState(() => _selectedSection = 1),
                borderRadius: BorderRadius.circular(14),
                child: Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: context.appTint(AppColors.primary, lightAlpha: 0.08, darkAlpha: 0.16),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: context.appTintBorder(AppColors.primary)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            'Payback / ROI das Impressoras',
                            style: TextStyle(fontWeight: FontWeight.w800, color: context.appTextPrimary),
                          ),
                          Text(
                            '${paybackMaquinasPercent.toStringAsFixed(1)}%',
                            style: tabularStyle(
                              TextStyle(fontWeight: FontWeight.w800, color: context.appPrimary),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      LinearProgressIndicator(
                        value: paybackMaquinasPercent / 100,
                        minHeight: 8,
                        borderRadius: BorderRadius.circular(4),
                      ),
                      const SizedBox(height: 6),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: Text(
                              'Receita bruta ${_currencyFormat.format(totalEntradas)} vs Investimento ${_currencyFormat.format(investimentoMaquinas)}',
                              style: TextStyle(fontSize: 12, color: context.appTextSecondary),
                            ),
                          ),
                          Text(
                            'Ver todos →',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: context.appPrimary,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: _movimentacoes.isEmpty
              ? const Center(child: Text('Nenhuma movimentação registrada ainda.'))
              : ListView.builder(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 80),
                  itemCount: _movimentacoes.length,
                  itemBuilder: (context, index) {
                    final m = _movimentacoes[index];
                    final isEntrada = m['tipo'] == 'ENTRADA';
                    final val = (m['valor'] as num?)?.toDouble() ?? 0.0;
                    return Card(
                      margin: const EdgeInsets.only(bottom: 8),
                      child: ListTile(
                        leading: CircleAvatar(
                          backgroundColor: context.appTint(isEntrada ? AppColors.success : AppColors.danger),
                          child: Icon(
                            isEntrada ? Icons.arrow_upward_rounded : Icons.arrow_downward_rounded,
                            color: isEntrada ? AppColors.success : AppColors.danger,
                          ),
                        ),
                        title: Text(m['descricao'] ?? '', style: const TextStyle(fontWeight: FontWeight.w600)),
                        subtitle: Text('${m['categoria']} • ${m['status']}'),
                        trailing: Text(
                          '${isEntrada ? "+" : "-"} ${_currencyFormat.format(val)}',
                          style: tabularStyle(
                            TextStyle(
                              fontWeight: FontWeight.w800,
                              color: isEntrada ? AppColors.success : AppColors.danger,
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _buildPaybackView({
    required List<_PaybackItem> filteredPaybacks,
    required double investimentoTotal,
    required double recuperadoTotal,
    required double paybackGeralPercent,
  }) {
    const filtros = [
      ('TODOS', 'Todos'),
      ('IMPRESSORA', 'Impressoras'),
      ('FILAMENTO', 'Filamentos'),
      ('INSUMO', 'Insumos'),
    ];

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
          child: Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [Color(0xFF1E1B4B), Color(0xFF312E81)],
              ),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text(
                      'Payback Geral (Todos os Itens)',
                      style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 15),
                    ),
                    Text(
                      '${paybackGeralPercent.toStringAsFixed(1)}%',
                      style: const TextStyle(color: Color(0xFFA5B4FC), fontWeight: FontWeight.w800, fontSize: 16),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                LinearProgressIndicator(
                  value: paybackGeralPercent / 100,
                  minHeight: 8,
                  backgroundColor: Colors.white24,
                  valueColor: const AlwaysStoppedAnimation<Color>(Color(0xFF34D399)),
                  borderRadius: BorderRadius.circular(4),
                ),
                const SizedBox(height: 8),
                Text(
                  'Recuperado ${_currencyFormat.format(recuperadoTotal)} de ${_currencyFormat.format(investimentoTotal)} investidos',
                  style: const TextStyle(color: Color(0xFFE0E7FF), fontSize: 12),
                ),
              ],
            ),
          ),
        ),
        SizedBox(
          height: 46,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            physics: const BouncingScrollPhysics(),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            itemCount: filtros.length,
            separatorBuilder: (_, _) => const SizedBox(width: 8),
            itemBuilder: (context, idx) {
              final f = filtros[idx];
              final selected = _paybackFilter == f.$1;
              return ChoiceChip(
                label: Text(f.$2),
                selected: selected,
                onSelected: (_) => setState(() => _paybackFilter = f.$1),
                selectedColor: AppColors.primary,
                labelStyle: TextStyle(
                  color: selected ? Colors.white : context.appTextPrimary,
                  fontWeight: FontWeight.w600,
                ),
              );
            },
          ),
        ),
        Expanded(
          child: filteredPaybacks.isEmpty
              ? const Center(child: Text('Nenhum item cadastrado nesta categoria de payback.'))
              : ListView.builder(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 80),
                  itemCount: filteredPaybacks.length,
                  itemBuilder: (context, index) {
                    final item = filteredPaybacks[index];
                    final pct = item.investido > 0
                        ? ((item.recuperado / item.investido) * 100).clamp(0.0, 100.0)
                        : 0.0;
                    final pago = item.recuperado >= item.investido && item.investido > 0;

                    return Card(
                      margin: const EdgeInsets.only(bottom: 10),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                        side: BorderSide(color: Theme.of(context).dividerColor),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                CircleAvatar(
                                  radius: 18,
                                  backgroundColor: item.color.withValues(alpha: 0.12),
                                  child: Icon(item.icon, color: item.color, size: 18),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        item.titulo,
                                        style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                      Text(
                                        item.subtitulo,
                                        style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.5)),
                                      ),
                                    ],
                                  ),
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                  decoration: BoxDecoration(
                                    color: pago
                                        ? const Color(0xFFDCFCE7)
                                        : item.color.withValues(alpha: 0.12),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Text(
                                    pago ? 'PAGO' : '${pct.toStringAsFixed(0)}%',
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w800,
                                      color: pago ? const Color(0xFF16A34A) : item.color,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            LinearProgressIndicator(
                              value: pct / 100,
                              minHeight: 7,
                              backgroundColor: Theme.of(context).colorScheme.outline.withValues(alpha: 0.2),
                              valueColor: AlwaysStoppedAnimation<Color>(
                                pago ? const Color(0xFF16A34A) : item.color,
                              ),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            const SizedBox(height: 6),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  'Retorno: ${_currencyFormat.format(item.recuperado)}',
                                  style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.6)),
                                ),
                                Text(
                                  'Investido: ${_currencyFormat.format(item.investido)}',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: Theme.of(context).colorScheme.onSurface,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }
}

class _PaybackItem {
  final String categoria;
  final String titulo;
  final String subtitulo;
  final double investido;
  final double recuperado;
  final Color color;
  final IconData icon;

  const _PaybackItem({
    required this.categoria,
    required this.titulo,
    required this.subtitulo,
    required this.investido,
    required this.recuperado,
    required this.color,
    required this.icon,
  });
}

class _SectionTabChip extends StatelessWidget {
  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  const _SectionTabChip({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
        decoration: BoxDecoration(
          color: selected
              ? const Color(0xFF4F46E5)
              : Theme.of(context).colorScheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 17, color: selected ? Colors.white : Theme.of(context).colorScheme.onSurfaceVariant),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: selected ? Colors.white : Theme.of(context).colorScheme.onSurfaceVariant,
                ),
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _FinanceSummaryCard extends StatelessWidget {
  final String title;
  final String value;
  final Color color;

  const _FinanceSummaryCard({required this.title, required this.value, required this.color});

  @override
  Widget build(BuildContext context) {
    final cardColor = Theme.of(context).cardColor;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: cardColor,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Theme.of(context).dividerColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: TextStyle(fontSize: 11, color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.6))),
          const SizedBox(height: 4),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              value,
              style: tabularStyle(TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: color)),
            ),
          ),
        ],
      ),
    );
  }
}
