import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../database/db_helper.dart';
import '../../../services/bundle_service.dart';
import '../../../services/cloud_sync_service.dart';
import '../../../services/commercial_tools_service.dart';
import '../../../services/company_settings_service.dart';
import '../../../services/delivery_label_service.dart';
import '../../../services/image_paste_service.dart';
import '../../../services/order_workflow_service.dart';
import '../../../services/public_quote_service.dart';
import '../../../services/quote_export_service.dart';
import '../../../utils/number_parser.dart';
import '../../../widgets/app_ui.dart';
import '../../../widgets/pix_payment_sheet.dart';
import '../../../widgets/project_photo_picker.dart';
import '../../pricing/screens/pricing_calculator_screen.dart';

class QuotesScreen extends StatefulWidget {
  final int initialTabIndex;

  const QuotesScreen({super.key, this.initialTabIndex = 0});

  @override
  State<QuotesScreen> createState() => _QuotesScreenState();
}

class _QuotesScreenState extends State<QuotesScreen> with SingleTickerProviderStateMixin {
  final _currencyFormat = NumberFormat.currency(locale: 'pt_BR', symbol: 'R\$');
  final _buscaCtrl = TextEditingController();
  late TabController _tabController;
  List<Map<String, dynamic>> _vendas = [];
  List<Map<String, dynamic>> _clientes = [];
  List<Map<String, dynamic>> _produtos = [];
  List<Map<String, dynamic>> _insumos = [];
  List<Map<String, dynamic>> _canaisVenda = [];
  List<Map<String, dynamic>> _formasPagamento = [];
  String _busca = '';
  String _filtroAprovados = 'TODOS'; // TODOS | A_ENCAMINHAR | EM_PRODUCAO | AGUARD_PAG | QUITADOS
  int _validadePadraoDias = 15;
  bool _isLoading = true;
  bool _suppressSyncReload = false;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(
      length: 4,
      initialIndex: widget.initialTabIndex.clamp(0, 3),
      vsync: this,
    );
    CloudSyncService.dataVersion.addListener(_onCloudSync);
    _carregarDados();
  }

  @override
  void didUpdateWidget(covariant QuotesScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialTabIndex != widget.initialTabIndex) {
      final target = widget.initialTabIndex.clamp(0, 3);
      if (_tabController.index != target) {
        _tabController.animateTo(target);
      }
    }
  }

  @override
  void dispose() {
    CloudSyncService.dataVersion.removeListener(_onCloudSync);
    _buscaCtrl.dispose();
    _tabController.dispose();
    super.dispose();
  }

  void _onCloudSync() {
    if (mounted && !_suppressSyncReload) _carregarDados();
  }

  void _notifyOtherScreens() {
    _suppressSyncReload = true;
    try {
      CloudSyncService.dataVersion.value++;
    } finally {
      _suppressSyncReload = false;
    }
  }

  Future<void> _carregarDados() async {
    setState(() => _isLoading = true);
    final vencidos = await DbHelper.encerrarOrcamentosVencidos();
    for (final v in vencidos) {
      await PublicQuoteService.syncStatusFromErp(v['publicQuoteId']?.toString(), 'EXPIRADO');
    }
    final validadeFuture = DbHelper.getValidadeOrcamentoPadraoDias();
    final tablesFuture = Future.wait([
      DbHelper.getAll('vendas'),
      DbHelper.getAll('clientes'),
      DbHelper.getAll('produtos'),
      DbHelper.getAll('canais_venda'),
      DbHelper.getAll('formas_pagamento'),
      DbHelper.getAll('insumos'),
    ]);
    final validadeDias = await validadeFuture;
    final tables = await tablesFuture;
    final vendas = tables[0];
    final clientes = tables[1];
    final produtos = tables[2];
    final canais = tables[3];
    final formas = tables[4];
    final insumos = tables[5];

    if (!mounted) return;
    setState(() {
      _validadePadraoDias = validadeDias;
      _vendas = vendas.reversed.toList();
      _clientes = clientes;
      _produtos = produtos;
      _insumos = insumos;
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
    Uint8List? thumbBytes = ImagePasteService.decodeBase64Safe(orc['thumbnailBase64']);
    if (thumbBytes == null) {
      final linkedProd = OrderWorkflowService.resolveLinkedCatalogProduct(orc, _produtos);
      if (linkedProd != null) {
        final extraProd = BundleService.parseExtra(linkedProd);
        thumbBytes = ImagePasteService.decodeBase64Safe(
          extraProd['thumbnailBase64'] ?? linkedProd['thumbnailBase64'],
        );
      } else {
        final linkedInsumo = OrderWorkflowService.resolveLinkedCatalogInsumo(orc, _insumos);
        if (linkedInsumo != null) {
          thumbBytes = ImagePasteService.decodeBase64Safe(linkedInsumo['thumbnailBase64']);
        }
      }
    }
    final cliente = _findCliente(orc['clienteId']);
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
      clienteTelefoneWhatsapp: cliente?['telefoneWhatsapp']?.toString(),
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
    final sinalAnterior = (orc['valorJaPago'] as num?)?.toDouble() ?? 0.0;
    bool lancarDiferencaNoCaixa = true;
    final sinalCtrl = TextEditingController(
      text: sinalAnterior.toStringAsFixed(2),
    );
    final obsCtrl = TextEditingController(text: (orc['observacoes'] ?? '').toString());
    Uint8List? fotoBytes = ImagePasteService.decodeBase64Safe(orc['thumbnailBase64']);

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDlgState) {
          final valor = NumberParser.parseDouble(valorCtrl.text, 0.0);
          final sinal = NumberParser.parseDouble(sinalCtrl.text, 0.0);
          final diferencaSinal = (sinal - sinalAnterior).clamp(0.0, 9999999.0);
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
                  if (diferencaSinal > 0.009) ...[
                    const SizedBox(height: 6),
                    CheckboxListTile(
                      value: lancarDiferencaNoCaixa,
                      onChanged: (v) => setDlgState(() => lancarDiferencaNoCaixa = v ?? true),
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      controlAffinity: ListTileControlAffinity.leading,
                      title: Text(
                        'Lançar +${_currencyFormat.format(diferencaSinal)} no Caixa',
                        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                      ),
                    ),
                  ],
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
                  if (novoSinal > sinalAnterior + 0.009) {
                    updated['dataPagamento'] = DateTime.now().toIso8601String();
                  }
                  updated['observacoes'] = obsCtrl.text.trim();
                  updated['thumbnailBase64'] = ImagePasteService.encodeBase64IfValid(fotoBytes);

                  final diffCaixa = (novoSinal - sinalAnterior).clamp(0.0, 9999999.0);
                  final writes = <Future<void>>[
                    DbHelper.update('vendas', updated, orc['id']),
                  ];
                  if (lancarDiferencaNoCaixa && diffCaixa > 0.009) {
                    final fpMatch = _formasPagamento.where((f) => f['id']?.toString() == formaId);
                    final fpNome = fpMatch.isNotEmpty ? (fpMatch.first['nome'] ?? '').toString() : '';
                    writes.add(
                      DbHelper.insert('movimentacoes_caixa', {
                        'tipo': 'ENTRADA',
                        'categoria': 'VENDA',
                        'referenciaId': orc['id'],
                        'descricao':
                            '${statusPag == 'PAGO' ? 'Pagamento' : 'Sinal'} ${orc['codigoOrcamento'] ?? 'Pedido'}${fpNome.isNotEmpty ? ' ($fpNome)' : ''}',
                        'valor': double.parse(diffCaixa.toStringAsFixed(2)),
                        'dataMovimentacao': DateTime.now().toIso8601String(),
                        'status': 'PAGO',
                      }),
                    );
                  }
                  await Future.wait(writes);
                  if (!ctx.mounted) return;
                  Navigator.pop(ctx);
                  await _carregarDados();
                  _notifyOtherScreens();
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
      if (orc['composicaoCustosJson'] != null)
        'composicaoCustosJson': orc['composicaoCustosJson'],
      if (orc['produtoId'] != null) 'produtoId': orc['produtoId'],
      'quantidadePecas': OrderWorkflowService.extractQuantidadePecas(orc),
      if (orc['thumbnailBase64'] != null) 'thumbnailBase64': orc['thumbnailBase64'],
    });
    _notifyOtherScreens();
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

  Future<void> _confirmarPagamento(Map<String, dynamic> orc) async {
    final total = OrderWorkflowService.valorTotal(orc);
    final jaPago = OrderWorkflowService.valorJaPago(orc);
    final restante = OrderWorkflowService.valorRestante(orc);
    final codigo = (orc['codigoOrcamento'] ?? 'Pedido').toString();

    String? formaId = _formasPagamento.any((f) => f['id'] == orc['formaPagamentoId'])
        ? orc['formaPagamentoId']?.toString()
        : (_formasPagamento.isNotEmpty ? _formasPagamento.first['id']?.toString() : null);
    final valorCtrl = TextEditingController(
      text: (restante > 0 ? restante : total).toStringAsFixed(2),
    );
    String? erro;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDlgState) {
          final recebendo = NumberParser.parseDouble(valorCtrl.text, 0.0).clamp(0.0, 9999999.0);
          final novoPago = jaPago + recebendo;
          final saldoApos = (total - novoPago).clamp(0.0, 9999999.0);
          final vaiQuitar = total > 0 && novoPago >= total - 0.009;

          return AlertDialog(
            key: const Key('dialog_confirmar_pagamento'),
            title: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: AppColors.success.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(Icons.payments_rounded, color: AppColors.success, size: 20),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Confirmar Pagamento • $codigo',
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                  ),
                ),
              ],
            ),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: context.appSurfaceAlt,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: context.appBorder),
                    ),
                    child: Column(
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text('Valor total:', style: TextStyle(fontSize: 12.5, color: context.appTextSecondary)),
                            Text(_currencyFormat.format(total), style: tabularStyle(const TextStyle(fontWeight: FontWeight.w700))),
                          ],
                        ),
                        if (jaPago > 0.009) ...[
                          const SizedBox(height: 4),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text('Já recebido:', style: TextStyle(fontSize: 12.5, color: context.appTextSecondary)),
                              Text(
                                _currencyFormat.format(jaPago),
                                style: tabularStyle(const TextStyle(fontWeight: FontWeight.w700, color: AppColors.info)),
                              ),
                            ],
                          ),
                        ],
                        const SizedBox(height: 4),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Text('Falta receber:', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
                            Text(
                              _currencyFormat.format(restante),
                              style: tabularStyle(
                                TextStyle(fontWeight: FontWeight.w800, color: context.appPrimary),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    key: const Key('input_valor_pagamento_confirm'),
                    controller: valorCtrl,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(
                      labelText: 'Valor recebido agora (R\$)',
                      prefixIcon: const Icon(Icons.attach_money_rounded),
                      errorText: erro,
                    ),
                    onChanged: (_) => setDlgState(() => erro = null),
                  ),
                  if (restante > 0.01) ...[
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        if (jaPago <= 0.009)
                          ActionChip(
                            key: const Key('chip_pag_50_pct'),
                            label: Text('Sinal 50% (${_currencyFormat.format(total / 2)})', style: const TextStyle(fontSize: 11.5)),
                            onPressed: () => setDlgState(() {
                              erro = null;
                              valorCtrl.text = (total / 2).toStringAsFixed(2);
                            }),
                          ),
                        ActionChip(
                          key: const Key('chip_pag_quitar_total'),
                          label: Text(
                            jaPago > 0.009
                                ? 'Quitar restante (${_currencyFormat.format(restante)})'
                                : 'Valor total (${_currencyFormat.format(restante)})',
                            style: const TextStyle(fontSize: 11.5),
                          ),
                          onPressed: () => setDlgState(() {
                            erro = null;
                            valorCtrl.text = restante.toStringAsFixed(2);
                          }),
                        ),
                      ],
                    ),
                  ],
                  if (_formasPagamento.isNotEmpty) ...[
                    const SizedBox(height: 12),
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
                  ],
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    decoration: BoxDecoration(
                      color: context.appTint(vaiQuitar ? AppColors.success : AppColors.info),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          vaiQuitar ? 'Após lançar: PAGO integralmente' : 'Restará a receber:',
                          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                        ),
                        if (!vaiQuitar)
                          Text(
                            _currencyFormat.format(saldoApos),
                            style: tabularStyle(
                              const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: AppColors.info),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Voltar')),
              ElevatedButton.icon(
                key: const Key('btn_salvar_confirmacao_pagamento'),
                onPressed: () async {
                  final val = NumberParser.parseDouble(valorCtrl.text, 0.0);
                  if (val <= 0.004) {
                    setDlgState(() => erro = 'Informe um valor maior que zero.');
                    return;
                  }
                  final fpMatch = _formasPagamento.where((f) => f['id']?.toString() == formaId);
                  final fpNome = fpMatch.isNotEmpty ? (fpMatch.first['nome'] ?? '').toString() : null;

                  final res = await OrderWorkflowService.registerPayment(
                    vendaId: orc['id'].toString(),
                    valorRecebidoAgora: val,
                    formaPagamentoId: formaId,
                    formaPagamentoNome: fpNome,
                  );
                  if (!ctx.mounted) return;
                  Navigator.pop(ctx);
                  await _carregarDados();
                  if (mounted) {
                    ScaffoldMessenger.of(this.context).showSnackBar(
                      SnackBar(
                        content: Text(
                          res.novoStatusPagamento == 'PAGO'
                              ? 'Pagamento de ${_currencyFormat.format(res.valorRegistrado)} confirmado e lançado no Caixa (PAGO)!'
                              : 'Sinal de ${_currencyFormat.format(res.valorRegistrado)} registrado e lançado no Caixa!',
                        ),
                        backgroundColor: AppColors.success,
                      ),
                    );
                  }
                },
                icon: const Icon(Icons.check_circle_outline, size: 18),
                label: const Text('Confirmar e Lançar no Caixa'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.success,
                  foregroundColor: Colors.white,
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _atenderDoEstoque(
    Map<String, dynamic> orcamento,
    Map<String, dynamic> item, {
    bool isInsumo = false,
  }) async {
    final qtd = OrderWorkflowService.extractQuantidadePecas(orcamento);
    final disponivel = isInsumo
        ? ((item['quantidadeAtual'] as num?)?.toInt() ?? 0).clamp(0, 999999)
        : OrderWorkflowService.getAvailableStock(item, _produtos, allInsumos: _insumos);
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(isInsumo ? 'Atender Acessório do Estoque?' : 'Atender da Prateleira?'),
        content: Text(
          'Deseja separar ${qtd}x "${item['nome']}" do estoque pronto (saldo atual: $disponivel un → ${disponivel - qtd} un)?\n\n'
          'O pagamento continua independente: confirme quando o cliente pagar.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Voltar')),
          ElevatedButton.icon(
            key: const Key('btn_confirmar_atender_estoque'),
            onPressed: () => Navigator.pop(ctx, true),
            icon: const Icon(Icons.inventory_2_rounded, size: 17),
            label: const Text('Separar do Estoque'),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.success,
              foregroundColor: Colors.white,
            ),
          ),
        ],
      ),
    );

    if (confirm != true) return;
    final res = await OrderWorkflowService.fulfillApprovedQuoteFromStock(orcamento);
    await _carregarDados();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(res.message),
          backgroundColor: res.ok ? AppColors.success : AppColors.warningDark,
        ),
      );
    }
  }

  Future<void> _cancelarOrcamentoAprovado(Map<String, dynamic> orcamento) async {
    final codigo = (orcamento['codigoOrcamento'] ?? 'este orçamento').toString();
    final jaFabricadoOuSeparado = OrderWorkflowService.isProduzidoOuSeparado(orcamento);
    final statusProd = OrderWorkflowService.statusProducao(orcamento);
    final pagoAntes = OrderWorkflowService.valorJaPago(orcamento);
    final qtd = OrderWorkflowService.extractQuantidadePecas(orcamento);
    final linkedProd = OrderWorkflowService.resolveLinkedCatalogProduct(orcamento, _produtos);

    bool enviarParaEstoque = jaFabricadoOuSeparado;
    bool registrarAvaria = false;
    bool estornarPago = pagoAntes > 0.009;
    final nomeNovoProdCtrl = TextEditingController(
      text: OrderWorkflowService.extractTituloItem(orcamento),
    );

    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDlgState) => AlertDialog(
          key: jaFabricadoOuSeparado ? const Key('dialog_cancelar_pos_producao') : null,
          title: Text(jaFabricadoOuSeparado ? 'Cancelar Pedido Fabricado?' : 'Cancelar Orçamento?'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  jaFabricadoOuSeparado
                      ? (statusProd == 'ATENDIDO_ESTOQUE'
                          ? '"$codigo" já teve $qtd unidade(s) separada(s) do estoque. Escolha se a peça volta para a prateleira:'
                          : '"$codigo" já foi fabricado ($qtd un). Como o cliente cancelou, você pode enviar a peça pronta para o seu Estoque do Catálogo:')
                      : 'Deseja cancelar "$codigo"? Caso já tenha sido enviado para a fila de produção, a ordem de produção também será cancelada.',
                  style: TextStyle(fontSize: 13, color: context.appTextSecondary),
                ),
                if (jaFabricadoOuSeparado) ...[
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.fromLTRB(8, 4, 10, 8),
                    decoration: BoxDecoration(
                      color: context.appTint(AppColors.success, lightAlpha: 0.08, darkAlpha: 0.16),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: context.appTintBorder(AppColors.success)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Material(
                          type: MaterialType.transparency,
                          child: CheckboxListTile(
                            key: const Key('chk_enviar_peca_estoque'),
                            value: enviarParaEstoque,
                            onChanged: (v) => setDlgState(() {
                              enviarParaEstoque = v ?? false;
                              if (enviarParaEstoque) registrarAvaria = false;
                            }),
                            contentPadding: EdgeInsets.zero,
                            dense: true,
                            controlAffinity: ListTileControlAffinity.leading,
                            title: Text(
                              linkedProd != null
                                  ? 'Enviar +$qtd un para o Estoque ("${linkedProd['nome']}")'
                                  : 'Salvar +$qtd un no Estoque do Catálogo',
                              style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                            ),
                            subtitle: Text(
                              linkedProd != null
                                  ? 'Saldo pronto passará de ${OrderWorkflowService.getAvailableStock(linkedProd, _produtos, allInsumos: _insumos)} para ${OrderWorkflowService.getAvailableStock(linkedProd, _produtos, allInsumos: _insumos) + qtd} un.'
                                  : 'Cria o item no Catálogo já com $qtd un pronta(s) para venda futura.',
                              style: TextStyle(fontSize: 11.5, color: context.appTextSecondary),
                            ),
                          ),
                        ),
                        if (enviarParaEstoque && linkedProd == null) ...[
                          const SizedBox(height: 6),
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 6),
                            child: TextFormField(
                              key: const Key('input_nome_produto_estoque'),
                              controller: nomeNovoProdCtrl,
                              decoration: const InputDecoration(
                                labelText: 'Nome do produto no Catálogo',
                                isDense: true,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (!enviarParaEstoque) ...[
                    const SizedBox(height: 8),
                    CheckboxListTile(
                      key: const Key('chk_registrar_avaria_cancel'),
                      value: registrarAvaria,
                      onChanged: (v) => setDlgState(() => registrarAvaria = v ?? false),
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      controlAffinity: ListTileControlAffinity.leading,
                      title: const Text(
                        'Registrar peça não reaproveitável em Avarias / Perdas',
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                      ),
                    ),
                  ],
                ],
                if (pagoAntes > 0.009) ...[
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.fromLTRB(8, 4, 10, 4),
                    decoration: BoxDecoration(
                      color: context.appTint(AppColors.warningDark, lightAlpha: 0.08, darkAlpha: 0.16),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: context.appTintBorder(AppColors.warningDark)),
                    ),
                    child: Material(
                      type: MaterialType.transparency,
                      child: CheckboxListTile(
                        key: const Key('chk_estornar_pagamento_cancel'),
                        value: estornarPago,
                        onChanged: (v) => setDlgState(() => estornarPago = v ?? false),
                        contentPadding: EdgeInsets.zero,
                        dense: true,
                        controlAffinity: ListTileControlAffinity.leading,
                        title: Text(
                          'Estornar ${_currencyFormat.format(pagoAntes)} já recebido(s) do Caixa',
                          style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                        ),
                        subtitle: Text(
                          estornarPago
                              ? 'Remove o recebimento do caixa e marca como Estornado.'
                              : 'Mantém o sinal/valor no caixa como retenção.',
                          style: TextStyle(fontSize: 11.5, color: context.appTextSecondary),
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Voltar'),
            ),
            ElevatedButton(
              key: const Key('btn_confirmar_cancelamento_pedido'),
              onPressed: () => Navigator.pop(ctx, true),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.dangerDark,
                foregroundColor: Colors.white,
              ),
              child: const Text('Confirmar Cancelamento'),
            ),
          ],
        ),
      ),
    );

    if (confirm != true) return;

    final result = await OrderWorkflowService.cancelOrder(
      orcamento: orcamento,
      enviarPecaParaEstoque: enviarParaEstoque,
      nomeNovoProdutoCatalogo: nomeNovoProdCtrl.text.trim(),
      registrarComoAvaria: registrarAvaria,
      estornarValorPago: estornarPago,
    );

    await _carregarDados();

    if (mounted) {
      final partes = <String>['Pedido "$codigo" cancelado'];
      if (result.estocou) {
        partes.add('+${result.quantidadeEstocada} un adicionada(s) ao estoque ("${result.produtoEstocadoNome}")');
      }
      if (result.estornouCaixa) {
        partes.add('${_currencyFormat.format(result.valorEstornado)} estornado(s) do caixa');
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('${partes.join(' • ')}.'),
          backgroundColor: result.estocou ? AppColors.primary : AppColors.dangerDark,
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
    final res = await OrderWorkflowService.sendApprovedQuoteToProduction(orcamento);
    await _carregarDados();

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(res.message),
          backgroundColor: res.created ? AppColors.primary : AppColors.warningDark,
        ),
      );
    }
  }

  Future<void> _renovarOrcamento(Map<String, dynamic> orc) async {
    final orcId = orc['id'].toString();
    final novaValidade = DateTime.now().add(Duration(days: _validadePadraoDias));
    final updated = Map<String, dynamic>.from(orc);
    updated['statusOrcamento'] = 'PENDENTE';
    updated['statusProducao'] = 'ORCAMENTO';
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
        final st = OrderWorkflowService.statusOrcamento(v);
        return st == 'RECUSADO' || st == 'CANCELADO' || st == 'EXPIRADO';
      });
    } else if (statusFiltro != 'TODOS') {
      base = base.where((v) => OrderWorkflowService.statusOrcamento(v) == statusFiltro);
    }

    if (statusFiltro == 'APROVADO' && _filtroAprovados != 'TODOS') {
      base = base.where((v) {
        switch (_filtroAprovados) {
          case 'A_ENCAMINHAR':
            return OrderWorkflowService.isAguardandoEncaminhamento(v);
          case 'EM_PRODUCAO':
            return OrderWorkflowService.isEmProducao(v);
          case 'AGUARD_PAG':
            return OrderWorkflowService.statusPagamento(v) != 'PAGO';
          case 'QUITADOS':
            return OrderWorkflowService.statusPagamento(v) == 'PAGO' &&
                OrderWorkflowService.isProduzidoOuSeparado(v);
          default:
            return true;
        }
      });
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
                      _buildAbaPendentes(),
                      _buildAbaAprovados(),
                      _buildListaOrcamentos(_filtrarPorStatus('RECUSADO')),
                      _buildListaOrcamentos(_filtrarPorStatus('TODOS')),
                    ],
                  ),
                ),
              ],
            ),
    );
  }

  Widget _buildAbaAprovados() {
    final aprovadosTodos = _vendas
        .where((v) => OrderWorkflowService.statusOrcamento(v) == 'APROVADO')
        .toList();
    final aEncaminharCount =
        aprovadosTodos.where(OrderWorkflowService.isAguardandoEncaminhamento).length;
    final emProducaoCount =
        aprovadosTodos.where(OrderWorkflowService.isEmProducao).length;
    final aguardPagCount = aprovadosTodos
        .where((v) => OrderWorkflowService.statusPagamento(v) != 'PAGO')
        .length;

    final filtros = [
      ('TODOS', 'Todos (${aprovadosTodos.length})'),
      ('A_ENCAMINHAR', 'A Produzir/Separar ($aEncaminharCount)'),
      ('AGUARD_PAG', 'Aguard. Pagamento ($aguardPagCount)'),
      ('EM_PRODUCAO', 'Na Fila ($emProducaoCount)'),
      ('QUITADOS', 'Prontos e Pagos'),
    ];

    return Column(
      children: [
        if (aprovadosTodos.isNotEmpty)
          SizedBox(
            height: 44,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 2),
              itemCount: filtros.length,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (context, idx) {
                final f = filtros[idx];
                final selected = _filtroAprovados == f.$1;
                return ChoiceChip(
                  key: Key('chip_aprov_${f.$1}'),
                  label: Text(f.$2),
                  selected: selected,
                  onSelected: (_) => setState(() => _filtroAprovados = f.$1),
                  selectedColor: AppColors.primary,
                  labelStyle: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: selected ? Colors.white : context.appTextPrimary,
                  ),
                );
              },
            ),
          ),
        Expanded(child: _buildListaOrcamentos(_filtrarPorStatus('APROVADO'))),
      ],
    );
  }

  Map<String, dynamic>? _findCliente(dynamic clienteId) {
    if (clienteId == null) return null;
    for (final c in _clientes) {
      if (c['id'] == clienteId) return c;
    }
    return null;
  }

  Widget _buildAbaPendentes() {
    final pendentes = _filtrarPorStatus('PENDENTE');
    final vencendo = CommercialToolsService.expiringSoonQuotes(_vendas, withinDays: 2);

    return Column(
      children: [
        if (vencendo.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 2),
            child: Container(
              key: const Key('banner_orcamentos_vencendo'),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: context.appTint(AppColors.warningDark, lightAlpha: 0.12, darkAlpha: 0.22),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: context.appTintBorder(AppColors.warningDark)),
              ),
              child: Row(
                children: [
                  const Icon(Icons.notifications_active_rounded, color: AppColors.warningDark, size: 20),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      vencendo.length == 1
                          ? '1 orçamento vence em até 48h (${vencendo.first['codigoOrcamento'] ?? 'ORC'}). Envie um lembrete!'
                          : '${vencendo.length} orçamentos vencem em até 48h. Envie um lembrete rápido no WhatsApp!',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: context.appTextPrimary,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton.tonalIcon(
                    key: const Key('btn_lembrar_vencendo_rapido'),
                    onPressed: () => _dispararCobrancaWhatsApp(
                      vencendo.first,
                      WhatsAppChargeType.lembreteVencimento,
                    ),
                    icon: const Icon(Icons.chat_rounded, size: 15),
                    label: const Text('Lembrar'),
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.success,
                      foregroundColor: Colors.white,
                      visualDensity: VisualDensity.compact,
                    ),
                  ),
                ],
              ),
            ),
          ),
        Expanded(child: _buildListaOrcamentos(pendentes)),
      ],
    );
  }

  Future<void> _dispararCobrancaWhatsApp(
    Map<String, dynamic> orc,
    WhatsAppChargeType type, {
    double depositPercent = 0.50,
  }) async {
    final company = await CompanySettingsService.load();
    final cliente = _findCliente(orc['clienteId']);
    final clienteNome = cliente?['nome']?.toString();
    final clientePhone = cliente?['telefoneWhatsapp']?.toString();

    final msg = CommercialToolsService.buildWhatsAppBillingMessage(
      venda: orc,
      type: type,
      company: company,
      clienteNome: clienteNome,
      depositPercent: depositPercent,
    );
    await Clipboard.setData(ClipboardData(text: msg));

    final uri = CommercialToolsService.buildWhatsAppUri(
      message: msg,
      phone: clientePhone,
    );
    final launched = await launchUrl(uri, mode: LaunchMode.externalApplication);

    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          launched
              ? 'WhatsApp aberto com a mensagem pronta (também copiada)!'
              : 'Mensagem de cobrança copiada! Cole no WhatsApp do cliente.',
        ),
        backgroundColor: AppColors.success,
      ),
    );
  }

  Future<void> _abrirMenuCobrancaWhatsApp(Map<String, dynamic> orc) async {
    final statusOrc = OrderWorkflowService.statusOrcamento(orc);
    final total = OrderWorkflowService.valorTotal(orc);
    final jaPago = OrderWorkflowService.valorJaPago(orc);
    final restante = OrderWorkflowService.valorRestante(orc);

    // Se aprovado e já recebeu sinal, cobra diretamente o saldo restante em 1 clique!
    if (statusOrc == 'APROVADO' && jaPago > 0.009 && restante > 0.009) {
      await _dispararCobrancaWhatsApp(orc, WhatsAppChargeType.saldoRestante);
      return;
    }

    final sinal50 = total * 0.50;
    final codigo = (orc['codigoOrcamento'] ?? 'ORC').toString();

    await showModalBottomSheet<void>(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Cobrança / Lembrete — $codigo',
                style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 4),
              Text(
                'Inclui valor exato, Pix Copia e Cola e link InfinitePay automaticamente na mensagem.',
                style: TextStyle(fontSize: 12, color: ctx.appTextSecondary),
              ),
              const SizedBox(height: 14),
              if (statusOrc == 'PENDENTE') ...[
                ElevatedButton.icon(
                  key: const Key('btn_wa_lembrete_validade'),
                  onPressed: () {
                    Navigator.pop(ctx);
                    _dispararCobrancaWhatsApp(orc, WhatsAppChargeType.lembreteVencimento);
                  },
                  icon: const Icon(Icons.notifications_active_rounded, size: 18),
                  label: const Text('Lembrar Validade / Aprovação'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.warningDark,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 12),
                  ),
                ),
                const SizedBox(height: 8),
              ],
              ElevatedButton.icon(
                key: const Key('btn_wa_cobrar_sinal'),
                onPressed: () {
                  Navigator.pop(ctx);
                  _dispararCobrancaWhatsApp(orc, WhatsAppChargeType.sinal);
                },
                icon: const Icon(Icons.chat_rounded, size: 18),
                label: Text('Cobrar Sinal (50% — ${_currencyFormat.format(sinal50)})'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.success,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 12),
                ),
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                key: const Key('btn_wa_cobrar_total'),
                onPressed: () {
                  Navigator.pop(ctx);
                  _dispararCobrancaWhatsApp(orc, WhatsAppChargeType.valorTotal);
                },
                icon: const Icon(Icons.payments_outlined, size: 18),
                label: Text('Cobrar Valor Total (${_currencyFormat.format(total)})'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.successDark,
                  padding: const EdgeInsets.symmetric(vertical: 12),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _gerarEtiquetaEntrega(Map<String, dynamic> orc) async {
    final data = DeliveryLabelData.fromRecords(
      venda: orc,
      cliente: _findCliente(orc['clienteId']),
    );
    await DeliveryLabelService.exportLabelPdf(context, data);
  }

  Future<void> _abrirCobrancaPix(Map<String, dynamic> orc) async {
    final company = await CompanySettingsService.load();
    if (!mounted) return;
    final restante = OrderWorkflowService.valorRestante(orc);
    final total = OrderWorkflowService.valorTotal(orc);
    final valorCobrar = restante > 0 ? restante : total;
    final codigo = (orc['codigoOrcamento'] ?? orc['id'] ?? 'ORC').toString();
    final projeto = OrderWorkflowService.extractTituloItem(orc);

    await showPixChargeDialog(
      context,
      pixChave: company.pixChave,
      pixCidade: company.pixCidade,
      infinitePayHandle: company.infinitePayHandle,
      merchantName: company.empresaNome,
      amount: valorCobrar,
      txId: codigo,
      projectTitle: projeto,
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
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 112),
      itemCount: lista.length,
      itemBuilder: (context, index) {
        final orc = lista[index];
        final statusOrc = OrderWorkflowService.statusOrcamento(orc);
        final statusProd = OrderWorkflowService.statusProducao(orc);
        final statusPag = OrderWorkflowService.statusPagamento(orc);
        final valor = OrderWorkflowService.valorTotal(orc);
        final jaPago = OrderWorkflowService.valorJaPago(orc);
        final restante = OrderWorkflowService.valorRestante(orc);
        final qtdPecas = OrderWorkflowService.extractQuantidadePecas(orc);
        final linkedProd = OrderWorkflowService.resolveLinkedCatalogProduct(orc, _produtos);
        final linkedInsumo = OrderWorkflowService.resolveLinkedCatalogInsumo(orc, _insumos);
        final isInsumoOrder = linkedInsumo != null || OrderWorkflowService.isLinkedInsumoQuote(orc);
        final estoqueCatalogo = linkedInsumo != null
            ? ((linkedInsumo['quantidadeAtual'] as num?)?.toInt() ?? 0).clamp(0, 999999)
            : (linkedProd != null
                ? OrderWorkflowService.getAvailableStock(linkedProd, _produtos, allInsumos: _insumos)
                : null);
        final aguardandoEncaminhamento = OrderWorkflowService.isAguardandoEncaminhamento(orc);
        final emProducao = OrderWorkflowService.isEmProducao(orc);
        final produzidoOuSeparado = OrderWorkflowService.isProduzidoOuSeparado(orc);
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
                if (statusOrc == 'APROVADO' ||
                    jaPago > 0 ||
                    statusPag == 'PAGO' ||
                    statusPag == 'ESTORNADO' ||
                    publicQuoteId.isNotEmpty ||
                    (statusOrc == 'PENDENTE' && dataValidade != null) ||
                    (statusOrc == 'EXPIRADO' && dataValidade != null)) ...[
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      if (statusOrc == 'APROVADO' && aguardandoEncaminhamento && estoqueCatalogo != null)
                        AppStatusBadge(
                          key: Key('badge_estoque_orc_${orc['id']}'),
                          label: estoqueCatalogo <= 0
                              ? 'Catálogo sem estoque (0 un) • Produzir'
                              : estoqueCatalogo >= qtdPecas
                                  ? 'Pronta entrega ($estoqueCatalogo un em estoque)'
                                  : 'Estoque parcial ($estoqueCatalogo/$qtdPecas un)',
                          color: estoqueCatalogo <= 0
                              ? AppColors.warningDark
                              : estoqueCatalogo >= qtdPecas
                                  ? AppColors.success
                                  : AppColors.info,
                          icon: estoqueCatalogo >= qtdPecas
                              ? Icons.inventory_2_rounded
                              : Icons.schedule_rounded,
                          compact: true,
                        ),
                      if (statusPag == 'ESTORNADO')
                        const AppStatusBadge(
                          label: 'Pagamento estornado',
                          color: AppColors.danger,
                          icon: Icons.replay_rounded,
                          compact: true,
                        )
                      else if (jaPago > 0 || statusPag == 'PAGO')
                        AppStatusBadge(
                          key: Key('badge_pag_orc_${orc['id']}'),
                          label: statusPag == 'PAGO'
                              ? 'Pago integralmente'
                              : 'Sinal recebido: ${_currencyFormat.format(jaPago)} (falta ${_currencyFormat.format(restante)})',
                          color: statusPag == 'PAGO' ? AppColors.successDark : AppColors.info,
                          icon: Icons.payments_outlined,
                          compact: true,
                        )
                      else if (statusOrc == 'APROVADO')
                        AppStatusBadge(
                          key: Key('badge_pag_orc_${orc['id']}'),
                          label: 'Aguardando pagamento',
                          color: AppColors.warningDark,
                          icon: Icons.hourglass_bottom_rounded,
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
                              key: Key('btn_cobrar_whatsapp_${orc['id']}'),
                              onPressed: () => _abrirMenuCobrancaWhatsApp(orc),
                              icon: const Icon(Icons.chat_rounded, size: 16),
                              label: Text(
                                diasAteVencer != null && diasAteVencer <= 2
                                    ? 'Lembrar'
                                    : 'Cobrar Zap',
                              ),
                              style: OutlinedButton.styleFrom(
                                foregroundColor: AppColors.successDark,
                              ),
                            ),
                            OutlinedButton.icon(
                              key: Key('btn_cobrar_pix_${orc['id']}'),
                              onPressed: () => _abrirCobrancaPix(orc),
                              icon: const Icon(Icons.qr_code_2_rounded, size: 16),
                              label: const Text('Pix / QR'),
                              style: OutlinedButton.styleFrom(
                                foregroundColor: AppColors.successDark,
                              ),
                            ),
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
                            if (aguardandoEncaminhamento) ...[
                              if (!isInsumoOrder)
                                ElevatedButton.icon(
                                  key: Key('btn_mandar_producao_${orc['id']}'),
                                  onPressed: () => _enviarParaProducao(orc),
                                  icon: const Icon(Icons.print_rounded, size: 18),
                                  label: const Text('Mandar para Produção'),
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: AppColors.primary,
                                    foregroundColor: Colors.white,
                                  ),
                                ),
                              if (linkedInsumo != null && (estoqueCatalogo ?? 0) >= qtdPecas)
                                ElevatedButton.icon(
                                  key: Key('btn_atender_estoque_${orc['id']}'),
                                  onPressed: () => _atenderDoEstoque(orc, linkedInsumo, isInsumo: true),
                                  icon: const Icon(Icons.inventory_2_rounded, size: 17),
                                  label: const Text('Atender do Estoque'),
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: const Color(0xFF0D9488),
                                    foregroundColor: Colors.white,
                                  ),
                                )
                              else if (linkedProd != null && (estoqueCatalogo ?? 0) >= qtdPecas)
                                ElevatedButton.icon(
                                  key: Key('btn_atender_estoque_${orc['id']}'),
                                  onPressed: () => _atenderDoEstoque(orc, linkedProd),
                                  icon: const Icon(Icons.inventory_2_rounded, size: 17),
                                  label: const Text('Atender do Estoque'),
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: const Color(0xFF0D9488),
                                    foregroundColor: Colors.white,
                                  ),
                                ),
                            ] else if (produzidoOuSeparado) ...[
                              AppStatusBadge(
                                label: statusProd == 'ATENDIDO_ESTOQUE' ? 'Pronta Entrega' : 'Concluído',
                                color: AppColors.successDark,
                                icon: statusProd == 'ATENDIDO_ESTOQUE'
                                    ? Icons.inventory_2_rounded
                                    : Icons.check_circle_rounded,
                              ),
                            ] else if (emProducao) ...[
                              const AppStatusBadge(
                                label: 'Em Produção',
                                color: AppColors.primary,
                                icon: Icons.precision_manufacturing_rounded,
                              ),
                            ],
                            if (statusPag != 'PAGO') ...[
                              OutlinedButton.icon(
                                key: Key('btn_cobrar_whatsapp_${orc['id']}'),
                                onPressed: () => _abrirMenuCobrancaWhatsApp(orc),
                                icon: const Icon(Icons.chat_rounded, size: 16),
                                label: Text(jaPago > 0 ? 'Cobrar Saldo' : 'Cobrar Zap'),
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: AppColors.successDark,
                                ),
                              ),
                              OutlinedButton.icon(
                                key: Key('btn_cobrar_pix_${orc['id']}'),
                                onPressed: () => _abrirCobrancaPix(orc),
                                icon: const Icon(Icons.qr_code_2_rounded, size: 16),
                                label: const Text('Pix / QR'),
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: AppColors.successDark,
                                ),
                              ),
                              ElevatedButton.icon(
                                key: Key('btn_confirmar_pag_${orc['id']}'),
                                onPressed: () => _confirmarPagamento(orc),
                                icon: const Icon(Icons.payments_rounded, size: 17),
                                label: Text(jaPago > 0 ? 'Quitar Restante' : 'Confirmar Pagamento'),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: AppColors.success,
                                  foregroundColor: Colors.white,
                                ),
                              ),
                            ],
                            OutlinedButton.icon(
                              key: Key('btn_etiqueta_orc_${orc['id']}'),
                              onPressed: () => _gerarEtiquetaEntrega(orc),
                              icon: const Icon(Icons.local_shipping_outlined, size: 16),
                              label: const Text('Etiqueta'),
                              style: OutlinedButton.styleFrom(
                                foregroundColor: context.appPrimary,
                              ),
                            ),
                            OutlinedButton.icon(
                              onPressed: () => _compartilharOrcamento(orc),
                              icon: const Icon(Icons.share_rounded, size: 16),
                              label: const Text('Compartilhar'),
                              style: OutlinedButton.styleFrom(
                                foregroundColor: context.appPrimary,
                              ),
                            ),
                            if (produzidoOuSeparado)
                              OutlinedButton.icon(
                                key: Key('btn_cancelar_pos_prod_${orc['id']}'),
                                onPressed: () => _cancelarOrcamentoAprovado(orc),
                                icon: const Icon(Icons.cancel_outlined, size: 16),
                                label: const Text('Cancelar / Estocar'),
                                style: OutlinedButton.styleFrom(foregroundColor: AppColors.danger),
                              )
                            else
                              OutlinedButton.icon(
                                key: Key('btn_cancelar_orc_${orc['id']}'),
                                onPressed: () => _cancelarOrcamentoAprovado(orc),
                                icon: const Icon(Icons.cancel_outlined, size: 16),
                                label: const Text('Cancelar'),
                                style: OutlinedButton.styleFrom(foregroundColor: AppColors.danger),
                              ),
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
