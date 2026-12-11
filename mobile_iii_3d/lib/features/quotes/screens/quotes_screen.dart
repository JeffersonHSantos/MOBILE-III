import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../../database/db_helper.dart';
import '../../../services/quote_export_service.dart';
import '../../../widgets/app_ui.dart';
import '../../pricing/screens/pricing_calculator_screen.dart';

class QuotesScreen extends StatefulWidget {
  const QuotesScreen({super.key});

  @override
  State<QuotesScreen> createState() => _QuotesScreenState();
}

class _QuotesScreenState extends State<QuotesScreen> with SingleTickerProviderStateMixin {
  final _currencyFormat = NumberFormat.currency(locale: 'pt_BR', symbol: 'R\$');
  late TabController _tabController;
  List<Map<String, dynamic>> _vendas = [];
  List<Map<String, dynamic>> _clientes = [];
  List<Map<String, dynamic>> _canaisVenda = [];
  List<Map<String, dynamic>> _formasPagamento = [];
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 4, vsync: this);
    _carregarDados();
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  Future<void> _carregarDados() async {
    setState(() => _isLoading = true);
    final vendas = await DbHelper.getAll('vendas');
    final clientes = await DbHelper.getAll('clientes');
    final canais = await DbHelper.getAll('canais_venda');
    final formas = await DbHelper.getAll('formas_pagamento');

    if (!mounted) return;
    setState(() {
      _vendas = vendas;
      _clientes = clientes;
      _canaisVenda = canais;
      _formasPagamento = formas;
      _isLoading = false;
    });
  }

  QuoteExportData _buildExportDataFromOrcamento(Map<String, dynamic> orc) {
    final obs = (orc['observacoes'] ?? '').toString();
    String projeto = (orc['codigoOrcamento'] ?? 'Projeto 3D').toString();
    int tempoMinutos = 0;
    String materiaisResumo = obs;

    final itemMatch = RegExp(r'Item:\s*([^|]+)').firstMatch(obs);
    if (itemMatch != null && itemMatch.group(1)!.trim().isNotEmpty) {
      projeto = itemMatch.group(1)!.trim();
    }

    final tempoMatch = RegExp(r'Tempo:\s*(\d+)\s*min').firstMatch(obs);
    if (tempoMatch != null) {
      tempoMinutos = int.tryParse(tempoMatch.group(1)!) ?? 0;
    }

    final filMatch = RegExp(r'Filamentos:\s*([^|]+)').firstMatch(obs);
    if (filMatch != null && filMatch.group(1)!.trim().isNotEmpty) {
      materiaisResumo = filMatch.group(1)!.trim();
    }

    int quantidadePecas = 1;
    final qtdMatch = RegExp(r'Qtd:\s*(\d+)\s*un', caseSensitive: false).firstMatch(obs);
    if (qtdMatch != null) {
      quantidadePecas = (int.tryParse(qtdMatch.group(1)!) ?? 1).clamp(1, 9999);
    }

    double? alturaMm;
    final alturaCmMatch = RegExp(r'Altura:\s*([\d,\.]+)\s*cm', caseSensitive: false).firstMatch(obs);
    if (alturaCmMatch != null) {
      final cm = double.tryParse(alturaCmMatch.group(1)!.replaceAll(',', '.'));
      if (cm != null && cm > 0) alturaMm = cm * 10.0;
    }

    final canal = _canaisVenda.firstWhere(
      (c) => c['id'] == orc['canalVendaId'],
      orElse: () => {'nome': 'Venda Direta'},
    );
    final fp = _formasPagamento.firstWhere(
      (f) => f['id'] == orc['formaPagamentoId'],
      orElse: () => {'nome': 'Pix'},
    );

    int validadeDias = 15;
    final criacao = DateTime.tryParse((orc['dataCriacao'] ?? '').toString());
    final validade = DateTime.tryParse((orc['dataValidade'] ?? '').toString());
    if (criacao != null && validade != null) {
      final diff = validade.difference(criacao).inDays;
      if (diff > 0) validadeDias = diff;
    }

    final valorFinal = (orc['valorTotal'] as num?)?.toDouble() ?? 0.0;
    return QuoteExportData(
      projeto: projeto,
      materiaisResumo: materiaisResumo,
      tempoMinutos: tempoMinutos,
      valorFinal: valorFinal,
      canalNome: (canal['nome'] ?? 'Venda Direta').toString(),
      formaPagamento: (fp['nome'] ?? 'Pix').toString(),
      validadeDias: validadeDias,
      quantidadePecas: quantidadePecas,
      valorUnitario: quantidadePecas > 1 ? (valorFinal / quantidadePecas) : null,
      alturaMm: alturaMm,
    );
  }

  Future<void> _compartilharOrcamento(Map<String, dynamic> orc) async {
    final exportData = _buildExportDataFromOrcamento(orc);
    await QuoteExportService.showExportBottomSheet(context, exportData);
  }

  Future<void> _cancelarOrcamentoAprovado(Map<String, dynamic> orcamento) async {
    final codigo = (orcamento['codigoOrcamento'] ?? 'este orçamento').toString();
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Cancelar Orçamento?'),
        content: Text(
          'Deseja cancelar "$codigo"? Caso já tenha sido enviado para a fila de produção, a ordem de produção também será cancelada.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Voltar'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.red,
              foregroundColor: Colors.white,
            ),
            child: const Text('Confirmar Cancelamento'),
          ),
        ],
      ),
    );

    if (confirm != true) return;

    final orcamentoId = orcamento['id'];
    final updated = Map<String, dynamic>.from(orcamento);
    updated['statusOrcamento'] = 'CANCELADO';
    updated['statusProducao'] = 'CANCELADO';
    await DbHelper.update('vendas', updated, orcamentoId);

    // Cancela também qualquer ordem vinculada na fila de produção
    final producoes = await DbHelper.getAll('historico_producao');
    for (final prod in producoes) {
      if (prod['vendaId'] == orcamentoId && prod['status'] != 'SUCESSO') {
        final upProd = Map<String, dynamic>.from(prod);
        upProd['status'] = 'CANCELADO';
        await DbHelper.update('historico_producao', upProd, prod['id']);
      }
    }

    await _carregarDados();

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Orçamento "$codigo" cancelado.'),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  String _getNomeCliente(String? clienteId) {
    if (clienteId == null) return 'Cliente Avulso / Balcão';
    final cli = _clientes.firstWhere((c) => c['id'] == clienteId, orElse: () => {});
    return cli['nome'] ?? 'Cliente Avulso';
  }

  Future<void> _atualizarStatusOrcamento(String orcamentoId, String novoStatus) async {
    final venda = await DbHelper.getById('vendas', orcamentoId);
    if (venda == null) return;

    final updated = Map<String, dynamic>.from(venda);
    updated['statusOrcamento'] = novoStatus;
    await DbHelper.update('vendas', updated, orcamentoId);

    await _carregarDados();

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Status do orçamento atualizado para: $novoStatus'),
          backgroundColor: novoStatus == 'APROVADO' ? const Color(0xFF10B981) : Colors.grey[800],
        ),
      );
    }
  }

  Future<void> _enviarParaProducao(Map<String, dynamic> orcamento) async {
    final orcamentoId = orcamento['id'];
    final updated = Map<String, dynamic>.from(orcamento);
    updated['statusProducao'] = 'AGUARDANDO_IMPRESSAO';
    await DbHelper.update('vendas', updated, orcamentoId);

    // Registra na fila de produção
    final imps = await DbHelper.getAll('impressoras');
    final defaultImpId = imps.isNotEmpty ? imps.first['id'] : 'imp_1';

    await DbHelper.insert('historico_producao', {
      'vendaId': orcamentoId,
      'produtoId': orcamento['id'],
      'impressoraId': defaultImpId,
      'dataProducao': DateTime.now().toIso8601String(),
      'quantidadeProduzida': 1,
      'status': 'AGUARDANDO_IMPRESSAO',
      'custoTotalProducao': orcamento['valorTotal'],
      'observacoes': orcamento['observacoes'] ?? 'Enviado da categoria de Aprovados',
    });

    await _carregarDados();

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Orçamento aprovado enviado para a Fila de Produção!'),
          backgroundColor: Color(0xFF4F46E5),
        ),
      );
    }
  }

  List<Map<String, dynamic>> _filtrarPorStatus(String statusFiltro) {
    if (statusFiltro == 'TODOS') return _vendas;
    if (statusFiltro == 'RECUSADO') {
      return _vendas.where((v) {
        final st = v['statusOrcamento'] ?? 'PENDENTE';
        return st == 'RECUSADO' || st == 'CANCELADO';
      }).toList();
    }
    return _vendas.where((v) => (v['statusOrcamento'] ?? 'PENDENTE') == statusFiltro).toList();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Orçamentos de Impressão'),
        bottom: TabBar(
          controller: _tabController,
          tabs: const [
            Tab(text: 'Pendentes'),
            Tab(text: 'Aprovados'),
            Tab(text: 'Recusados'),
            Tab(text: 'Todos'),
          ],
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () async {
          await Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => const PricingCalculatorScreen()),
          );
          _carregarDados();
        },
        icon: const Icon(Icons.add),
        label: const Text('Novo Orçamento'),
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : TabBarView(
              controller: _tabController,
              children: [
                _buildListaOrcamentos(_filtrarPorStatus('PENDENTE')),
                _buildListaOrcamentos(_filtrarPorStatus('APROVADO')),
                _buildListaOrcamentos(_filtrarPorStatus('RECUSADO')),
                _buildListaOrcamentos(_filtrarPorStatus('TODOS')),
              ],
            ),
    );
  }

  Widget _buildListaOrcamentos(List<Map<String, dynamic>> lista) {
    if (lista.isEmpty) {
      return const AppEmptyState(
        icon: Icons.assignment_outlined,
        title: 'Nenhum orçamento encontrado nesta categoria.',
        subtitle: 'Crie um novo orçamento pela Calculadora de Precificação.',
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 88),
      itemCount: lista.length,
      itemBuilder: (context, index) {
        final orc = lista[index];
        final statusOrc = orc['statusOrcamento'] ?? 'PENDENTE';
        final statusProd = orc['statusProducao'] ?? 'ORCAMENTO';
        final valor = (orc['valorTotal'] as num?)?.toDouble() ?? 0.0;
        final nomeCliente = _getNomeCliente(orc['clienteId']);

        Color badgeColor = AppColors.warningDark;
        if (statusOrc == 'APROVADO') badgeColor = AppColors.success;
        if (statusOrc == 'RECUSADO' || statusOrc == 'CANCELADO') {
          badgeColor = AppColors.danger;
        }

        return Card(
          margin: const EdgeInsets.only(bottom: 14),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      orc['codigoOrcamento'] ?? 'ORC-#',
                      style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
                    ),
                    AppStatusBadge(label: statusOrc, color: badgeColor, compact: true),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  'Cliente: $nomeCliente',
                  style: TextStyle(fontWeight: FontWeight.w700, color: context.appTextPrimary),
                ),
                const SizedBox(height: 4),
                Text(
                  orc['observacoes'] ?? 'Sem detalhes',
                  style: TextStyle(color: context.appTextSecondary, fontSize: 13),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 12,
                    runSpacing: 10,
                    children: [
                      Text(
                        _currencyFormat.format(valor),
                        style: tabularStyle(
                          TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w800,
                            color: context.appPrimary,
                          ),
                        ),
                      ),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          if (statusOrc == 'PENDENTE') ...[
                            OutlinedButton.icon(
                              onPressed: () => _compartilharOrcamento(orc),
                              icon: const Icon(Icons.share_rounded, size: 16),
                              label: const Text('Compartilhar'),
                              style: OutlinedButton.styleFrom(
                                foregroundColor: context.appPrimary,
                              ),
                            ),
                            OutlinedButton(
                              onPressed: () => _atualizarStatusOrcamento(orc['id'], 'RECUSADO'),
                              style: OutlinedButton.styleFrom(foregroundColor: AppColors.danger),
                              child: const Text('Recusar'),
                            ),
                            ElevatedButton.icon(
                              onPressed: () => _atualizarStatusOrcamento(orc['id'], 'APROVADO'),
                              icon: const Icon(Icons.check, size: 16),
                              label: const Text('Aprovar'),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: AppColors.success,
                                foregroundColor: Colors.white,
                              ),
                            ),
                          ],
                          if (statusOrc == 'APROVADO') ...[
                            if (statusProd == 'ORCAMENTO') ...[
                              OutlinedButton.icon(
                                onPressed: () => _cancelarOrcamentoAprovado(orc),
                                icon: const Icon(Icons.cancel_outlined, size: 16),
                                label: const Text('Cancelar'),
                                style: OutlinedButton.styleFrom(foregroundColor: AppColors.danger),
                              ),
                              ElevatedButton.icon(
                                onPressed: () => _enviarParaProducao(orc),
                                icon: const Icon(Icons.print_rounded, size: 18),
                                label: const Text('Mandar para Produção'),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: AppColors.primary,
                                  foregroundColor: Colors.white,
                                ),
                              ),
                            ] else if (statusProd == 'CONCLUIDO')
                              const AppStatusBadge(
                                label: 'Concluído',
                                color: AppColors.successDark,
                                icon: Icons.check_circle_rounded,
                              )
                            else ...[
                              const AppStatusBadge(
                                label: 'Em Produção',
                                color: AppColors.primary,
                                icon: Icons.precision_manufacturing_rounded,
                              ),
                              OutlinedButton.icon(
                                onPressed: () => _cancelarOrcamentoAprovado(orc),
                                icon: const Icon(Icons.cancel_outlined, size: 16),
                                label: const Text('Cancelar'),
                                style: OutlinedButton.styleFrom(foregroundColor: AppColors.danger),
                              ),
                            ],
                          ],
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
