import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../../database/db_helper.dart';
import '../../../services/cloud_sync_service.dart';
import '../../../services/image_paste_service.dart';
import '../../../services/public_quote_service.dart';
import '../../../services/quote_export_service.dart';
import '../../../utils/number_parser.dart';
import '../../../widgets/app_ui.dart';
import '../../../widgets/project_photo_picker.dart';
import '../../pricing/screens/pricing_calculator_screen.dart';

class QuotesScreen extends StatefulWidget {
  const QuotesScreen({super.key});

  @override
  State<QuotesScreen> createState() => _QuotesScreenState();
}

class _QuotesScreenState extends State<QuotesScreen> with SingleTickerProviderStateMixin {
  final _currencyFormat = NumberFormat.currency(locale: 'pt_BR', symbol: 'R\$');
  final _buscaCtrl = TextEditingController();
  late TabController _tabController;
  List<Map<String, dynamic>> _vendas = [];
  List<Map<String, dynamic>> _clientes = [];
  List<Map<String, dynamic>> _canaisVenda = [];
  List<Map<String, dynamic>> _formasPagamento = [];
  String _busca = '';
  int _validadePadraoDias = 15;
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 4, vsync: this);
    CloudSyncService.dataVersion.addListener(_onCloudSync);
    _carregarDados();
  }

  @override
  void dispose() {
    CloudSyncService.dataVersion.removeListener(_onCloudSync);
    _buscaCtrl.dispose();
    _tabController.dispose();
    super.dispose();
  }

  void _onCloudSync() {
    if (mounted) _carregarDados();
  }

  Future<void> _carregarDados() async {
    setState(() => _isLoading = true);
    final vencidos = await DbHelper.encerrarOrcamentosVencidos();
    for (final v in vencidos) {
      await PublicQuoteService.syncStatusFromErp(v['publicQuoteId']?.toString(), 'EXPIRADO');
    }
    final validadeDias = await DbHelper.getValidadeOrcamentoPadraoDias();
    final vendas = await DbHelper.getAll('vendas');
    final clientes = await DbHelper.getAll('clientes');
    final canais = await DbHelper.getAll('canais_venda');
    final formas = await DbHelper.getAll('formas_pagamento');

    if (!mounted) return;
    setState(() {
      _validadePadraoDias = validadeDias;
      _vendas = vendas.reversed.toList();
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

    int? estoqueDisponivel;
    final estMatch = RegExp(r'Estoque:\s*(\d+)\s*un', caseSensitive: false).firstMatch(obs);
    if (estMatch != null) {
      estoqueDisponivel = int.tryParse(estMatch.group(1)!);
    }
    final isCatalogItem = estoqueDisponivel != null;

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

    int validadeDias = _validadePadraoDias;
    final criacao = DateTime.tryParse((orc['dataCriacao'] ?? '').toString());
    final validade = DateTime.tryParse((orc['dataValidade'] ?? '').toString());
    if (criacao != null && validade != null) {
      final diff = validade.difference(criacao).inDays;
      if (diff > 0) validadeDias = diff;
    }

    final valorFinal = (orc['valorTotal'] as num?)?.toDouble() ?? 0.0;
    final thumbBytes = ImagePasteService.decodeBase64Safe(orc['thumbnailBase64']);
    return QuoteExportData(
      projeto: projeto,
      materiaisResumo: materiaisResumo,
      tempoMinutos: tempoMinutos,
      valorFinal: valorFinal,
      canalNome: (canal['nome'] ?? 'Venda Direta').toString(),
      formaPagamento: (fp['nome'] ?? 'Pix').toString(),
      validadeDias: validadeDias,
      quantidadePecas: isCatalogItem ? 1 : quantidadePecas,
      valorUnitario: (!isCatalogItem && quantidadePecas > 1) ? (valorFinal / quantidadePecas) : null,
      alturaMm: alturaMm,
      thumbnailBytes: thumbBytes,
      vendaId: orc['id']?.toString(),
      codigoOrcamento: orc['codigoOrcamento']?.toString(),
      clienteNome: _getNomeCliente(orc['clienteId']),
      publicQuoteId: orc['publicQuoteId']?.toString(),
      statusOrcamento: (orc['statusOrcamento'] ?? 'PENDENTE').toString(),
      isCatalogItem: isCatalogItem,
      estoqueDisponivel: estoqueDisponivel,
    );
  }

  Future<void> _compartilharOrcamento(Map<String, dynamic> orc) async {
    final exportData = _buildExportDataFromOrcamento(orc);
    await QuoteExportService.showExportBottomSheet(context, exportData);
  }

  Future<void> _editarOrcamento(Map<String, dynamic> orc) async {
    String? clienteId = _clientes.any((c) => c['id'] == orc['clienteId']) ? orc['clienteId'] : null;
    String? canalId = _canaisVenda.any((c) => c['id'] == orc['canalVendaId'])
        ? orc['canalVendaId']
        : (_canaisVenda.isNotEmpty ? _canaisVenda.first['id'] : null);
    String? formaId = _formasPagamento.any((f) => f['id'] == orc['formaPagamentoId'])
        ? orc['formaPagamentoId']
        : (_formasPagamento.isNotEmpty ? _formasPagamento.first['id'] : null);

    final valorCtrl = TextEditingController(
      text: ((orc['valorTotal'] as num?)?.toDouble() ?? 0.0).toStringAsFixed(2),
    );
    final descontoCtrl = TextEditingController(
      text: ((orc['descontoAplicado'] as num?)?.toDouble() ?? 0.0).toStringAsFixed(2),
    );
    final sinalCtrl = TextEditingController(
      text: ((orc['valorJaPago'] as num?)?.toDouble() ?? 0.0).toStringAsFixed(2),
    );
    final obsCtrl = TextEditingController(text: (orc['observacoes'] ?? '').toString());
    Uint8List? fotoBytes = ImagePasteService.decodeBase64Safe(orc['thumbnailBase64']);

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDlgState) {
          final valor = NumberParser.parseDouble(valorCtrl.text, 0.0);
          final sinal = NumberParser.parseDouble(sinalCtrl.text, 0.0);
          final restante = (valor - sinal).clamp(0.0, 9999999.0);

          return AlertDialog(
            title: Text('Editar ${orc['codigoOrcamento'] ?? 'Orçamento'}'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (_clientes.isNotEmpty) ...[
                    DropdownButtonFormField<String?>(
                      value: clienteId,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Cliente'),
                      items: [
                        const DropdownMenuItem<String?>(
                          value: null,
                          child: Text('Cliente Avulso / Balcão'),
                        ),
                        ..._clientes.map(
                          (c) => DropdownMenuItem<String?>(
                            value: c['id']?.toString(),
                            child: Text((c['nome'] ?? 'Sem nome').toString(), overflow: TextOverflow.ellipsis),
                          ),
                        ),
                      ],
                      onChanged: (v) => setDlgState(() => clienteId = v),
                    ),
                    const SizedBox(height: 10),
                  ],
                  Row(
                    children: [
                      Expanded(
                        child: TextFormField(
                          key: const Key('input_edit_orc_valor'),
                          controller: valorCtrl,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          decoration: const InputDecoration(labelText: 'Valor Total (R\$)'),
                          onChanged: (_) => setDlgState(() {}),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextFormField(
                          key: const Key('input_edit_orc_desconto'),
                          controller: descontoCtrl,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          decoration: const InputDecoration(labelText: 'Desconto (R\$)'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  TextFormField(
                    key: const Key('input_edit_orc_sinal'),
                    controller: sinalCtrl,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(
                      labelText: 'Valor Já Pago / Sinal (R\$)',
                      prefixIcon: Icon(Icons.payments_outlined),
                    ),
                    onChanged: (_) => setDlgState(() {}),
                  ),
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    decoration: BoxDecoration(
                      color: context.appTint(restante <= 0 && valor > 0 ? AppColors.success : AppColors.primary),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          restante <= 0 && valor > 0 ? 'Quitado (PAGO)' : 'Restante a receber:',
                          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                        ),
                        Text(
                          _currencyFormat.format(restante),
                          style: tabularStyle(
                            TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w800,
                              color: restante <= 0 && valor > 0 ? AppColors.success : context.appPrimary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                  if (_canaisVenda.isNotEmpty) ...[
                    DropdownButtonFormField<String>(
                      value: canalId,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Canal de Venda'),
                      items: _canaisVenda
                          .map((c) => DropdownMenuItem<String>(
                                value: c['id']?.toString(),
                                child: Text((c['nome'] ?? '').toString(), overflow: TextOverflow.ellipsis),
                              ))
                          .toList(),
                      onChanged: (v) => setDlgState(() => canalId = v),
                    ),
                    const SizedBox(height: 10),
                  ],
                  if (_formasPagamento.isNotEmpty) ...[
                    DropdownButtonFormField<String>(
                      value: formaId,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Forma de Pagamento'),
                      items: _formasPagamento
                          .map((f) => DropdownMenuItem<String>(
                                value: f['id']?.toString(),
                                child: Text((f['nome'] ?? '').toString(), overflow: TextOverflow.ellipsis),
                              ))
                          .toList(),
                      onChanged: (v) => setDlgState(() => formaId = v),
                    ),
                    const SizedBox(height: 10),
                  ],
                  TextFormField(
                    key: const Key('input_edit_orc_obs'),
                    controller: obsCtrl,
                    maxLines: 3,
                    decoration: const InputDecoration(labelText: 'Detalhes / Observações'),
                  ),
                  const SizedBox(height: 12),
                  ProjectPhotoPickerCard(
                    imageBytes: fotoBytes,
                    compact: true,
                    title: 'Foto do Orçamento',
                    subtitle: 'Cole com Ctrl+V ou escolha uma foto para sair no .PDF e no Link.',
                    onChanged: (bytes) => setDlgState(() => fotoBytes = bytes),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
              ElevatedButton.icon(
                key: const Key('btn_salvar_edicao_orcamento'),
                onPressed: () async {
                  final novoValor = NumberParser.parseDouble(valorCtrl.text, 0.0).clamp(0.0, 9999999.0);
                  final novoDesconto = NumberParser.parseDouble(descontoCtrl.text, 0.0).clamp(0.0, 9999999.0);
                  final novoSinal = NumberParser.parseDouble(sinalCtrl.text, 0.0).clamp(0.0, 9999999.0);
                  final statusPag = novoSinal >= novoValor && novoValor > 0
                      ? 'PAGO'
                      : novoSinal > 0
                          ? 'PARCIAL'
                          : 'PENDENTE';

                  final updated = Map<String, dynamic>.from(orc);
                  updated['clienteId'] = clienteId;
                  updated['canalVendaId'] = canalId;
                  updated['formaPagamentoId'] = formaId;
                  updated['valorTotal'] = novoValor;
                  updated['descontoAplicado'] = novoDesconto;
                  updated['valorJaPago'] = novoSinal;
                  updated['statusPagamento'] = statusPag;
                  updated['observacoes'] = obsCtrl.text.trim();
                  updated['thumbnailBase64'] = ImagePasteService.encodeBase64IfValid(fotoBytes);

                  await DbHelper.update('vendas', updated, orc['id']);
                  if (!ctx.mounted) return;
                  Navigator.pop(ctx);
                  await _carregarDados();
                  if (mounted) {
                    ScaffoldMessenger.of(this.context).showSnackBar(
                      const SnackBar(
                        content: Text('Orçamento atualizado com sucesso!'),
                        backgroundColor: AppColors.success,
                      ),
                    );
                  }
                },
                icon: const Icon(Icons.save_rounded, size: 18),
                label: const Text('Salvar Alterações'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  foregroundColor: Colors.white,
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _duplicarOrcamento(Map<String, dynamic> orc) async {
    final stamp = DateTime.now().millisecondsSinceEpoch.toString();
    final numOrc = stamp.substring(stamp.length - 6);
    await DbHelper.insert('vendas', {
      'codigoOrcamento': 'ORC-$numOrc',
      'clienteId': orc['clienteId'],
      'canalVendaId': orc['canalVendaId'],
      'formaPagamentoId': orc['formaPagamentoId'],
      'dataCriacao': DateTime.now().toIso8601String(),
      'dataValidade': DateTime.now().add(Duration(days: _validadePadraoDias)).toIso8601String(),
      'valorTotal': orc['valorTotal'],
      'descontoAplicado': orc['descontoAplicado'] ?? 0.0,
      'valorJaPago': 0.0,
      'statusOrcamento': 'PENDENTE',
      'statusProducao': 'ORCAMENTO',
      'statusPagamento': 'PENDENTE',
      'observacoes': orc['observacoes'] ?? '',
      'filamentosJson': orc['filamentosJson'],
      'insumosJson': orc['insumosJson'],
      if (orc['thumbnailBase64'] != null) 'thumbnailBase64': orc['thumbnailBase64'],
    });
    await _carregarDados();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Orçamento duplicado como ORC-$numOrc (Pendente)!'),
          backgroundColor: AppColors.primary,
        ),
      );
    }
  }

  Future<void> _excluirOrcamento(Map<String, dynamic> orc) async {
    final codigo = (orc['codigoOrcamento'] ?? 'este orçamento').toString();
    final ok = await showConfirmDeleteDialog(
      context,
      title: 'Excluir Orçamento?',
      message: 'Deseja remover permanentemente "$codigo" do histórico?',
    );
    if (!ok) return;
    await DbHelper.delete('vendas', orc['id']);
    await _carregarDados();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Orçamento "$codigo" excluído.'), backgroundColor: AppColors.dangerDark),
      );
    }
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
              backgroundColor: AppColors.dangerDark,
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
    await PublicQuoteService.syncStatusFromErp(orcamento['publicQuoteId']?.toString(), 'CANCELADO');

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
          backgroundColor: AppColors.dangerDark,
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
    await PublicQuoteService.syncStatusFromErp(venda['publicQuoteId']?.toString(), novoStatus);

    await _carregarDados();

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Status do orçamento atualizado para: $novoStatus'),
          backgroundColor: novoStatus == 'APROVADO' ? AppColors.success : Colors.grey[800],
        ),
      );
    }
  }

  Future<void> _enviarParaProducao(Map<String, dynamic> orcamento) async {
    final orcamentoId = orcamento['id'];
    final updated = Map<String, dynamic>.from(orcamento);
    updated['statusProducao'] = 'AGUARDANDO_IMPRESSAO';
    await DbHelper.update('vendas', updated, orcamentoId);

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
          backgroundColor: AppColors.primary,
        ),
      );
    }
  }

  Future<void> _renovarOrcamento(Map<String, dynamic> orc) async {
    final orcId = orc['id'].toString();
    final novaValidade = DateTime.now().add(Duration(days: _validadePadraoDias));
    final updated = Map<String, dynamic>.from(orc);
    updated['statusOrcamento'] = 'PENDENTE';
    updated['dataValidade'] = novaValidade.toIso8601String();
    await DbHelper.update('vendas', updated, orcId);

    final pqId = orc['publicQuoteId']?.toString();
    if (pqId != null && pqId.trim().isNotEmpty) {
      await PublicQuoteService.renewPublicQuote(pqId, validadeDias: _validadePadraoDias);
      await CloudSyncService.refreshPublicQuoteListeners();
    }

    await _carregarDados();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Orçamento "${orc['codigoOrcamento'] ?? ''}" renovado por +$_validadePadraoDias dias'
            '${(pqId != null && pqId.trim().isNotEmpty) ? ' (link reativado!)' : ''}!',
          ),
          backgroundColor: AppColors.success,
        ),
      );
    }
  }

  List<Map<String, dynamic>> _filtrarPorStatus(String statusFiltro) {
    Iterable<Map<String, dynamic>> base = _vendas;
    if (statusFiltro == 'RECUSADO') {
      base = base.where((v) {
        final st = v['statusOrcamento'] ?? 'PENDENTE';
        return st == 'RECUSADO' || st == 'CANCELADO' || st == 'EXPIRADO';
      });
    } else if (statusFiltro != 'TODOS') {
      base = base.where((v) => (v['statusOrcamento'] ?? 'PENDENTE') == statusFiltro);
    }

    if (_busca.trim().isEmpty) return base.toList();
    final q = _busca.trim().toLowerCase();
    return base.where((v) {
      final cod = (v['codigoOrcamento'] ?? '').toString().toLowerCase();
      final obs = (v['observacoes'] ?? '').toString().toLowerCase();
      final cli = _getNomeCliente(v['clienteId']?.toString()).toLowerCase();
      return cod.contains(q) || obs.contains(q) || cli.contains(q);
    }).toList();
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
          : Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                  child: TextField(
                    key: const Key('input_busca_orcamentos'),
                    controller: _buscaCtrl,
                    decoration: InputDecoration(
                      hintText: 'Buscar por código, cliente ou peça...',
                      prefixIcon: const Icon(Icons.search),
                      isDense: true,
                      suffixIcon: _busca.isNotEmpty
                          ? IconButton(
                              icon: const Icon(Icons.clear_rounded, size: 18),
                              onPressed: () {
                                _buscaCtrl.clear();
                                setState(() => _busca = '');
                              },
                            )
                          : null,
                    ),
                    onChanged: (val) => setState(() => _busca = val),
                  ),
                ),
                Expanded(
                  child: TabBarView(
                    controller: _tabController,
                    children: [
                      _buildListaOrcamentos(_filtrarPorStatus('PENDENTE')),
                      _buildListaOrcamentos(_filtrarPorStatus('APROVADO')),
                      _buildListaOrcamentos(_filtrarPorStatus('RECUSADO')),
                      _buildListaOrcamentos(_filtrarPorStatus('TODOS')),
                    ],
                  ),
                ),
              ],
            ),
    );
  }

  Widget _buildListaOrcamentos(List<Map<String, dynamic>> lista) {
    if (lista.isEmpty) {
      return const AppEmptyState(
        icon: Icons.assignment_outlined,
        title: 'Nenhum orçamento encontrado nesta categoria.',
        subtitle: 'Crie um novo orçamento pela Calculadora de Precificação ou ajuste sua busca.',
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 88),
      itemCount: lista.length,
      itemBuilder: (context, index) {
        final orc = lista[index];
        final statusOrc = orc['statusOrcamento'] ?? 'PENDENTE';
        final statusProd = orc['statusProducao'] ?? 'ORCAMENTO';
        final statusPag = (orc['statusPagamento'] ?? 'PENDENTE').toString();
        final valor = (orc['valorTotal'] as num?)?.toDouble() ?? 0.0;
        final jaPago = (orc['valorJaPago'] as num?)?.toDouble() ?? 0.0;
        final nomeCliente = _getNomeCliente(orc['clienteId']);
        final thumbBytes = ImagePasteService.decodeBase64Safe(orc['thumbnailBase64']);
        final publicQuoteId = (orc['publicQuoteId'] ?? '').toString().trim();
        final clientFeedback = (orc['clientFeedback'] ?? '').toString().trim();
        final dataValidade = DateTime.tryParse((orc['dataValidade'] ?? '').toString());
        int? diasAteVencer;
        if (dataValidade != null) {
          final now = DateTime.now();
          final today = DateTime(now.year, now.month, now.day);
          final valDay = DateTime(dataValidade.year, dataValidade.month, dataValidade.day);
          diasAteVencer = valDay.difference(today).inDays;
        }

        Color badgeColor = AppColors.warningDark;
        String badgeStatusText = statusOrc;
        if (statusOrc == 'APROVADO') badgeColor = AppColors.success;
        if (statusOrc == 'RECUSADO' || statusOrc == 'CANCELADO' || statusOrc == 'EXPIRADO') {
          badgeColor = AppColors.danger;
        }
        if (statusOrc == 'EXPIRADO') {
          badgeStatusText = 'ENCERRADO';
        }

        return Card(
          margin: const EdgeInsets.only(bottom: 14),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Row(
                        children: [
                          Flexible(
                            child: Text(
                              orc['codigoOrcamento'] ?? 'ORC-#',
                              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          const SizedBox(width: 8),
                          AppStatusBadge(label: badgeStatusText, color: badgeColor, compact: true),
                        ],
                      ),
                    ),
                    IconButton(
                      key: Key('btn_editar_orc_${orc['id']}'),
                      tooltip: 'Editar orçamento / sinal',
                      visualDensity: VisualDensity.compact,
                      icon: Icon(Icons.edit_outlined, size: 19, color: context.appPrimary),
                      onPressed: () => _editarOrcamento(orc),
                    ),
                    IconButton(
                      key: Key('btn_duplicar_orc_${orc['id']}'),
                      tooltip: 'Duplicar orçamento',
                      visualDensity: VisualDensity.compact,
                      icon: Icon(Icons.copy_rounded, size: 18, color: context.appTextSecondary),
                      onPressed: () => _duplicarOrcamento(orc),
                    ),
                    if (statusOrc == 'RECUSADO' || statusOrc == 'CANCELADO' || statusOrc == 'EXPIRADO')
                      IconButton(
                        key: Key('btn_excluir_orc_${orc['id']}'),
                        tooltip: 'Excluir orçamento',
                        visualDensity: VisualDensity.compact,
                        icon: const Icon(Icons.delete_outline, size: 19, color: AppColors.danger),
                        onPressed: () => _excluirOrcamento(orc),
                      ),
                  ],
                ),
                const SizedBox(height: 6),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (thumbBytes != null) ...[
                      InkWell(
                        onTap: () => _editarOrcamento(orc),
                        borderRadius: BorderRadius.circular(10),
                        child: Container(
                          key: Key('thumb_orc_${orc['id']}'),
                          width: 54,
                          height: 54,
                          decoration: BoxDecoration(
                            color: context.appSurfaceAlt,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: context.appBorder),
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: Image.memory(thumbBytes, fit: BoxFit.cover),
                        ),
                      ),
                      const SizedBox(width: 12),
                    ],
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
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
                        ],
                      ),
                    ),
                  ],
                ),
                if (clientFeedback.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                    decoration: BoxDecoration(
                      color: context.appTint(badgeColor, lightAlpha: 0.10, darkAlpha: 0.18),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: context.appTintBorder(badgeColor)),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          statusOrc == 'APROVADO' ? Icons.verified_rounded : Icons.feedback_outlined,
                          size: 15,
                          color: badgeColor,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            clientFeedback,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: context.appTextPrimary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                if (jaPago > 0 ||
                    statusPag == 'PAGO' ||
                    publicQuoteId.isNotEmpty ||
                    (statusOrc == 'PENDENTE' && dataValidade != null) ||
                    (statusOrc == 'EXPIRADO' && dataValidade != null)) ...[
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      if (jaPago > 0 || statusPag == 'PAGO')
                        AppStatusBadge(
                          label: statusPag == 'PAGO'
                              ? 'Pago integralmente'
                              : 'Sinal recebido: ${_currencyFormat.format(jaPago)}',
                          color: statusPag == 'PAGO' ? AppColors.successDark : AppColors.info,
                          icon: Icons.payments_outlined,
                          compact: true,
                        ),
                      if (statusOrc == 'PENDENTE' && dataValidade != null && diasAteVencer != null)
                        AppStatusBadge(
                          label: diasAteVencer <= 0
                              ? 'Vence hoje!'
                              : diasAteVencer == 1
                                  ? 'Vence amanhã'
                                  : diasAteVencer <= 3
                                      ? 'Vence em $diasAteVencer dias'
                                      : 'Válido até ${DateFormat('dd/MM').format(dataValidade)}',
                          color: diasAteVencer <= 1
                              ? AppColors.danger
                              : diasAteVencer <= 3
                                  ? AppColors.warningDark
                                  : AppColors.primary,
                          icon: Icons.event_available_outlined,
                          compact: true,
                        ),
                      if (statusOrc == 'EXPIRADO' && dataValidade != null)
                        AppStatusBadge(
                          label: 'Venceu em ${DateFormat('dd/MM/yyyy').format(dataValidade)}',
                          color: AppColors.danger,
                          icon: Icons.event_busy_rounded,
                          compact: true,
                        ),
                      if (publicQuoteId.isNotEmpty)
                        AppStatusBadge(
                          label: statusOrc == 'EXPIRADO'
                              ? 'Link Encerrado ($publicQuoteId)'
                              : 'Link Interativo ($publicQuoteId)',
                          color: statusOrc == 'EXPIRADO' ? const Color(0xFF64748B) : AppColors.cyan,
                          icon: statusOrc == 'EXPIRADO' ? Icons.link_off_rounded : Icons.bolt_rounded,
                          compact: true,
                        ),
                    ],
                  ),
                ],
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
                          if (statusOrc == 'EXPIRADO') ...[
                            ElevatedButton.icon(
                              key: Key('btn_renovar_orc_${orc['id']}'),
                              onPressed: () => _renovarOrcamento(orc),
                              icon: const Icon(Icons.refresh_rounded, size: 17),
                              label: Text('Renovar (+${_validadePadraoDias}d)'),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: AppColors.primary,
                                foregroundColor: Colors.white,
                              ),
                            ),
                          ],
                          if (statusOrc == 'APROVADO') ...[
                            OutlinedButton.icon(
                              onPressed: () => _compartilharOrcamento(orc),
                              icon: const Icon(Icons.share_rounded, size: 16),
                              label: const Text('Compartilhar'),
                              style: OutlinedButton.styleFrom(
                                foregroundColor: context.appPrimary,
                              ),
                            ),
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
