import 'dart:convert';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../database/db_helper.dart';
import '../../../services/cloud_sync_service.dart';
import '../../../services/commercial_tools_service.dart';
import '../../../services/company_settings_service.dart';
import '../../../services/delivery_label_service.dart';
import '../../../services/finance_analytics_service.dart';
import '../../../services/finance_report_service.dart';
import '../../../services/image_paste_service.dart';
import '../../../services/order_workflow_service.dart';
import '../../../services/quote_export_service.dart';
import '../../../widgets/app_ui.dart';
import '../../../widgets/finance_charts.dart';
import '../../damages/screens/damages_screen.dart';

class FinanceScreen extends StatefulWidget {
  const FinanceScreen({super.key});

  @override
  State<FinanceScreen> createState() => _FinanceScreenState();
}

class _FinanceScreenState extends State<FinanceScreen> {
  final _currencyFormat = NumberFormat.currency(locale: 'pt_BR', symbol: 'R\$');
  List<Map<String, dynamic>> _movimentacoes = [];
  List<Map<String, dynamic>> _avarias = [];
  List<Map<String, dynamic>> _impressoras = [];
  List<Map<String, dynamic>> _filamentos = [];
  List<Map<String, dynamic>> _insumos = [];
  Map<String, Map<String, dynamic>> _vendasPorId = {};
  Map<String, Map<String, dynamic>> _vendasPorCodigo = {};
  Map<String, Map<String, dynamic>> _clientesPorId = {};
  List<Map<String, dynamic>> _canaisVenda = [];
  List<Map<String, dynamic>> _formasPagamento = [];
  bool _isLoading = true;
  int _selectedSection = 0; // 0 = Caixa & Gráficos, 1 = Caixinhas (Reservas), 2 = Payback Real
  String _periodoFiltro = 'TUDO'; // '7D', '30D', 'MES', 'TUDO'
  String _paybackFilter = 'TODOS'; // TODOS, IMPRESSORA, FILAMENTO, INSUMO

  @override
  void initState() {
    super.initState();
    CloudSyncService.dataVersion.addListener(_onCloudSync);
    _carregar();
  }

  @override
  void dispose() {
    CloudSyncService.dataVersion.removeListener(_onCloudSync);
    super.dispose();
  }

  void _onCloudSync() {
    if (mounted) _carregar();
  }

  Future<void> _carregar() async {
    setState(() => _isLoading = true);
    final results = await Future.wait([
      DbHelper.getAll('movimentacoes_caixa'),
      DbHelper.getAll('avarias'),
      DbHelper.getAll('impressoras'),
      DbHelper.getAll('filamentos'),
      DbHelper.getAll('insumos'),
      DbHelper.getAll('vendas'),
      DbHelper.getAll('clientes'),
      DbHelper.getAll('canais_venda'),
      DbHelper.getAll('formas_pagamento'),
    ]);
    final movs = results[0];
    final avs = results[1];
    final imps = results[2];
    final fils = results[3];
    final ins = results[4];
    final vendas = results[5];
    final clientes = results[6];
    final canais = results[7];
    final formas = results[8];

    final vendasById = <String, Map<String, dynamic>>{};
    final vendasByCod = <String, Map<String, dynamic>>{};
    for (final v in vendas) {
      final id = v['id']?.toString();
      if (id != null && id.isNotEmpty) vendasById[id] = v;
      final cod = (v['codigoOrcamento'] ?? '').toString().trim().toUpperCase();
      if (cod.isNotEmpty) vendasByCod[cod] = v;
    }

    final clientesById = <String, Map<String, dynamic>>{
      for (final c in clientes)
        if (c['id'] != null) c['id'].toString(): c,
    };

    if (mounted) {
      setState(() {
        _movimentacoes = movs.reversed.toList();
        _avarias = avs;
        _impressoras = imps;
        _filamentos = fils;
        _insumos = ins;
        _vendasPorId = vendasById;
        _vendasPorCodigo = vendasByCod;
        _clientesPorId = clientesById;
        _canaisVenda = canais;
        _formasPagamento = formas;
        _isLoading = false;
      });
    }
  }

  Map<String, dynamic>? _resolverVendaVinculada(Map<String, dynamic> mov) {
    final refId = (mov['referenciaId'] ?? '').toString().trim();
    if (refId.isNotEmpty && _vendasPorId.containsKey(refId)) {
      return _vendasPorId[refId];
    }
    final desc = (mov['descricao'] ?? '').toString().toUpperCase();
    final match = RegExp(r'ORC-[A-Z0-9_-]+').firstMatch(desc);
    if (match != null) {
      final cod = match.group(0)!;
      if (_vendasPorCodigo.containsKey(cod)) {
        return _vendasPorCodigo[cod];
      }
    }
    return null;
  }

  Map<String, dynamic>? _resolverClienteDaVenda(Map<String, dynamic>? venda) {
    final cliId = venda?['clienteId']?.toString();
    if (cliId == null || cliId.isEmpty) return null;
    return _clientesPorId[cliId];
  }

  QuoteExportData _buildExportDataFromVenda(Map<String, dynamic> venda) {
    final obs = (venda['observacoes'] ?? '').toString();
    final projeto = OrderWorkflowService.extractTituloItem(venda);
    final tempoMinutos = OrderWorkflowService.extractTempoMinutos(venda);
    final materiais = OrderWorkflowService.extractMateriaisResumo(venda);
    final qtd = OrderWorkflowService.extractQuantidadePecas(venda);

    final canal = _canaisVenda.firstWhere(
      (c) => c['id'] == venda['canalVendaId'],
      orElse: () => {'nome': 'Venda Direta'},
    );
    final fp = _formasPagamento.firstWhere(
      (f) => f['id'] == venda['formaPagamentoId'],
      orElse: () => {'nome': 'Pix'},
    );

    final valorFinal = OrderWorkflowService.valorTotal(venda);
    final cliente = _resolverClienteDaVenda(venda);
    final thumbBytes = ImagePasteService.decodeBase64Safe(venda['thumbnailBase64']);

    return QuoteExportData(
      projeto: projeto,
      materiaisResumo: materiais.isEmpty ? obs : materiais,
      tempoMinutos: tempoMinutos,
      valorFinal: valorFinal,
      canalNome: (canal['nome'] ?? 'Venda Direta').toString(),
      formaPagamento: (fp['nome'] ?? 'Pix').toString(),
      validadeDias: 15,
      quantidadePecas: qtd,
      valorUnitario: qtd > 1 ? valorFinal / qtd : null,
      thumbnailBytes: thumbBytes,
      vendaId: venda['id']?.toString(),
      codigoOrcamento: venda['codigoOrcamento']?.toString(),
      clienteNome: cliente?['nome']?.toString(),
      publicQuoteId: venda['publicQuoteId']?.toString(),
      statusOrcamento: OrderWorkflowService.statusOrcamento(venda),
    );
  }

  Future<void> _editarMovimentacao(Map<String, dynamic> mov) async {
    const tiposValidos = ['ENTRADA', 'SAIDA_ESTOQUE', 'SAIDA_INVESTIMENTO', 'SAIDA_DESPESA'];
    const categoriasValidas = ['VENDA', 'FILAMENTO', 'INSUMO', 'IMPRESSORA', 'MANUTENCAO', 'ENERGIA', 'AVARIA', 'OUTROS'];
    const statusValidos = ['PAGO', 'PENDENTE'];

    final rawTipo = (mov['tipo'] ?? 'ENTRADA').toString();
    final rawCat = (mov['categoria'] ?? 'OUTROS').toString();
    final rawStatus = (mov['status'] ?? 'PAGO').toString();

    String tipo = tiposValidos.contains(rawTipo) ? rawTipo : 'ENTRADA';
    String categoria = categoriasValidas.contains(rawCat) ? rawCat : 'OUTROS';
    String status = statusValidos.contains(rawStatus) ? rawStatus : 'PAGO';
    final descCtrl = TextEditingController(text: (mov['descricao'] ?? '').toString());
    final valorCtrl = TextEditingController(
      text: ((mov['valor'] as num?)?.toDouble() ?? 0.0).toStringAsFixed(2),
    );

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDlgState) => AlertDialog(
          title: const Text('Editar Lançamento'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<String>(
                  value: tipo,
                  decoration: const InputDecoration(labelText: 'Tipo'),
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
                  decoration: const InputDecoration(labelText: 'Categoria'),
                  items: const [
                    DropdownMenuItem(value: 'VENDA', child: Text('Venda')),
                    DropdownMenuItem(value: 'FILAMENTO', child: Text('Filamento')),
                    DropdownMenuItem(value: 'INSUMO', child: Text('Insumo')),
                    DropdownMenuItem(value: 'IMPRESSORA', child: Text('Impressora')),
                    DropdownMenuItem(value: 'MANUTENCAO', child: Text('Manutenção')),
                    DropdownMenuItem(value: 'ENERGIA', child: Text('Energia elétrica')),
                    DropdownMenuItem(value: 'AVARIA', child: Text('Avaria / Perda')),
                    DropdownMenuItem(value: 'OUTROS', child: Text('Outros')),
                  ],
                  onChanged: (v) => setDlgState(() => categoria = v ?? 'OUTROS'),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  value: status,
                  decoration: const InputDecoration(labelText: 'Status'),
                  items: const [
                    DropdownMenuItem(value: 'PAGO', child: Text('Pago')),
                    DropdownMenuItem(value: 'PENDENTE', child: Text('Pendente')),
                  ],
                  onChanged: (v) => setDlgState(() => status = v ?? 'PAGO'),
                ),
                const SizedBox(height: 10),
                TextFormField(
                  key: const Key('input_editar_mov_desc'),
                  controller: descCtrl,
                  decoration: const InputDecoration(labelText: 'Descrição'),
                ),
                const SizedBox(height: 10),
                TextFormField(
                  key: const Key('input_editar_mov_valor'),
                  controller: valorCtrl,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(labelText: 'Valor (R\$)'),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
            ElevatedButton(
              key: const Key('btn_salvar_edicao_mov'),
              onPressed: () async {
                final val = double.tryParse(valorCtrl.text.replaceAll(',', '.')) ?? 0.0;
                if (descCtrl.text.trim().isEmpty || val <= 0) return;

                final updated = Map<String, dynamic>.from(mov);
                updated['tipo'] = tipo;
                updated['categoria'] = categoria;
                updated['status'] = status;
                updated['descricao'] = descCtrl.text.trim();
                updated['valor'] = val;
                await DbHelper.update('movimentacoes_caixa', updated, mov['id']);
                if (!ctx.mounted) return;
                Navigator.pop(ctx);
                await _carregar();
                if (mounted) {
                  ScaffoldMessenger.of(this.context).showSnackBar(
                    const SnackBar(
                      content: Text('Lançamento atualizado com sucesso!'),
                      backgroundColor: AppColors.success,
                    ),
                  );
                }
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primary,
                foregroundColor: Colors.white,
              ),
              child: const Text('Salvar'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _duplicarMovimentacao(Map<String, dynamic> mov) async {
    await DbHelper.insert('movimentacoes_caixa', {
      'tipo': mov['tipo'] ?? 'ENTRADA',
      'categoria': mov['categoria'] ?? 'OUTROS',
      'referenciaId': mov['referenciaId'],
      'descricao': '${mov['descricao'] ?? 'Lançamento'} (Cópia)',
      'valor': (mov['valor'] as num?)?.toDouble() ?? 0.0,
      'dataMovimentacao': DateTime.now().toIso8601String(),
      'status': mov['status'] ?? 'PAGO',
    });
    await _carregar();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Lançamento duplicado no extrato!'),
          backgroundColor: AppColors.primary,
        ),
      );
    }
  }

  Future<void> _enviarReciboWhatsApp(
    Map<String, dynamic> mov,
    Map<String, dynamic> venda,
  ) async {
    final company = await CompanySettingsService.load();
    final cliente = _resolverClienteDaVenda(venda);
    final clienteNome = (cliente?['nome'] ?? '').toString().trim();
    final saudacao = clienteNome.isNotEmpty ? 'Olá, $clienteNome!' : 'Olá!';
    final codigo = (venda['codigoOrcamento'] ?? '').toString().trim();
    final item = OrderWorkflowService.extractTituloItem(venda);
    final qtd = OrderWorkflowService.extractQuantidadePecas(venda);
    final valMov = (mov['valor'] as num?)?.toDouble() ?? 0.0;
    final totalVenda = OrderWorkflowService.valorTotal(venda);
    final restante = OrderWorkflowService.valorRestante(venda);
    final dt = DateTime.tryParse((mov['dataMovimentacao'] ?? '').toString());
    final dtStr = dt != null ? DateFormat('dd/MM/yyyy HH:mm').format(dt) : '';

    final buf = StringBuffer()
      ..writeln('$saudacao Segue o comprovante de pagamento — *${company.empresaNome}*:')
      ..writeln('')
      ..writeln('${codigo.isNotEmpty ? '*Pedido:* $codigo\n' : ''}*Item:* $item${qtd > 1 ? ' ($qtd un)' : ''}')
      ..writeln('*Valor recebido:* ${_currencyFormat.format(valMov)}')
      ..writeln('*Total do pedido:* ${_currencyFormat.format(totalVenda)}');
    if (restante > 0.009) {
      buf.writeln('*Saldo restante:* ${_currencyFormat.format(restante)}');
    } else {
      buf.writeln('*Situação:* Pago integralmente ✅');
    }
    if (dtStr.isNotEmpty) buf.writeln('*Data:* $dtStr');
    buf.writeln('\nObrigado pela preferência!');

    final msg = buf.toString().trim();
    await Clipboard.setData(ClipboardData(text: msg));
    final uri = CommercialToolsService.buildWhatsAppUri(
      message: msg,
      phone: cliente?['telefoneWhatsapp']?.toString(),
    );
    await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Recibo aberto no WhatsApp (e copiado)!'),
          backgroundColor: AppColors.success,
        ),
      );
    }
  }

  Future<void> _copiarResumoMovimentacao(
    Map<String, dynamic> mov,
    Map<String, dynamic>? venda,
  ) async {
    final isEntrada = mov['tipo'] == 'ENTRADA';
    final val = (mov['valor'] as num?)?.toDouble() ?? 0.0;
    final dt = DateTime.tryParse((mov['dataMovimentacao'] ?? '').toString());
    final dtStr = dt != null ? DateFormat('dd/MM/yyyy HH:mm').format(dt) : '-';
    final buf = StringBuffer()
      ..writeln('${isEntrada ? "ENTRADA" : "SAÍDA"}: ${_currencyFormat.format(val)}')
      ..writeln('Descrição: ${mov['descricao'] ?? '-'}')
      ..writeln('Categoria: ${mov['categoria'] ?? '-'} • Status: ${mov['status'] ?? '-'}')
      ..writeln('Data: $dtStr');
    if (venda != null) {
      final cli = _resolverClienteDaVenda(venda);
      buf
        ..writeln('Código: ${venda['codigoOrcamento'] ?? '-'}')
        ..writeln('Item: ${OrderWorkflowService.extractTituloItem(venda)} (${OrderWorkflowService.extractQuantidadePecas(venda)} un)')
        ..writeln('Cliente: ${cli?['nome'] ?? 'Cliente Avulso'}');
    }
    await Clipboard.setData(ClipboardData(text: buf.toString().trim()));
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Resumo do lançamento copiado!'),
          backgroundColor: AppColors.primary,
        ),
      );
    }
  }

  Future<void> _mostrarDetalhesMovimentacao(Map<String, dynamic> mov) async {
    final isEntrada = mov['tipo'] == 'ENTRADA';
    final val = (mov['valor'] as num?)?.toDouble() ?? 0.0;
    final dt = DateTime.tryParse((mov['dataMovimentacao'] ?? '').toString());
    final dtStr = dt != null ? DateFormat('dd/MM/yyyy HH:mm').format(dt) : 'Sem data';
    final venda = _resolverVendaVinculada(mov);
    final cliente = _resolverClienteDaVenda(venda);
    final thumbBytes = venda != null
        ? ImagePasteService.decodeBase64Safe(venda['thumbnailBase64'])
        : null;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) {
        final maxH = MediaQuery.of(ctx).size.height * 0.85;
        return SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: maxH),
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      CircleAvatar(
                        backgroundColor: ctx.appTint(isEntrada ? AppColors.success : AppColors.danger),
                        child: Icon(
                          isEntrada ? Icons.arrow_upward_rounded : Icons.arrow_downward_rounded,
                          color: isEntrada ? AppColors.success : AppColors.danger,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Detalhes do Lançamento',
                              style: TextStyle(
                                fontSize: 16.5,
                                fontWeight: FontWeight.w800,
                                color: ctx.appTextPrimary,
                              ),
                            ),
                            Text(
                              '${mov['categoria'] ?? 'OUTROS'} • ${mov['status'] ?? 'PAGO'} • $dtStr',
                              style: TextStyle(fontSize: 12, color: ctx.appTextSecondary),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        onPressed: () => Navigator.pop(ctx),
                        icon: const Icon(Icons.close_rounded),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: ctx.appSurfaceAlt,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: ctx.appBorder),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          (mov['descricao'] ?? 'Sem descrição').toString(),
                          style: TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w700,
                            color: ctx.appTextPrimary,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          '${isEntrada ? "+" : "-"} ${_currencyFormat.format(val)}',
                          style: tabularStyle(
                            TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.w900,
                              color: isEntrada ? AppColors.success : AppColors.danger,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (venda != null) ...[
                    const SizedBox(height: 14),
                    Container(
                      key: const Key('card_detalhe_item_vendido'),
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: ctx.appTint(AppColors.primary, lightAlpha: 0.06, darkAlpha: 0.14),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: ctx.appTintBorder(AppColors.primary)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const Icon(Icons.shopping_bag_outlined, size: 17, color: AppColors.primary),
                              const SizedBox(width: 6),
                              const Expanded(
                                child: Text(
                                  'Item Vendido / Pedido Vinculado',
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w800,
                                    color: AppColors.primary,
                                  ),
                                ),
                              ),
                              if ((venda['codigoOrcamento'] ?? '').toString().isNotEmpty)
                                AppStatusBadge(
                                  label: venda['codigoOrcamento'].toString(),
                                  color: AppColors.primary,
                                  compact: true,
                                ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (thumbBytes != null) ...[
                                Container(
                                  width: 60,
                                  height: 60,
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(10),
                                    border: Border.all(color: ctx.appBorder),
                                  ),
                                  clipBehavior: Clip.antiAlias,
                                  child: Image.memory(thumbBytes, fit: BoxFit.cover),
                                ),
                                const SizedBox(width: 12),
                              ],
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      OrderWorkflowService.extractTituloItem(venda),
                                      style: TextStyle(
                                        fontSize: 15.5,
                                        fontWeight: FontWeight.w800,
                                        color: ctx.appTextPrimary,
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      'Quantidade: ${OrderWorkflowService.extractQuantidadePecas(venda)} un'
                                      '${OrderWorkflowService.extractTempoMinutos(venda) > 0 ? " • Tempo: ${OrderWorkflowService.extractTempoMinutos(venda)} min" : ""}',
                                      style: TextStyle(fontSize: 12.5, color: ctx.appTextSecondary),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      'Cliente: ${cliente?['nome'] ?? 'Cliente Avulso'}'
                                      '${(cliente?['telefoneWhatsapp'] ?? '').toString().trim().isNotEmpty ? " (${cliente!['telefoneWhatsapp']})" : ""}',
                                      style: TextStyle(
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w600,
                                        color: ctx.appTextPrimary,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                          if (OrderWorkflowService.extractMateriaisResumo(venda).isNotEmpty) ...[
                            const SizedBox(height: 8),
                            Text(
                              'Materiais: ${OrderWorkflowService.extractMateriaisResumo(venda)}',
                              style: TextStyle(fontSize: 12, color: ctx.appTextSecondary),
                            ),
                          ],
                          const SizedBox(height: 10),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              AppStatusBadge(
                                label: 'Total: ${_currencyFormat.format(OrderWorkflowService.valorTotal(venda))}',
                                color: AppColors.primary,
                                compact: true,
                              ),
                              AppStatusBadge(
                                label: 'Pago: ${_currencyFormat.format(OrderWorkflowService.valorJaPago(venda))}',
                                color: AppColors.successDark,
                                compact: true,
                              ),
                              if (OrderWorkflowService.valorRestante(venda) > 0.009)
                                AppStatusBadge(
                                  label: 'Restante: ${_currencyFormat.format(OrderWorkflowService.valorRestante(venda))}',
                                  color: AppColors.warningDark,
                                  compact: true,
                                ),
                              AppStatusBadge(
                                label: OrderWorkflowService.statusProducao(venda).replaceAll('_', ' '),
                                color: AppColors.info,
                                compact: true,
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        ElevatedButton.icon(
                          onPressed: () {
                            Navigator.pop(ctx);
                            _enviarReciboWhatsApp(mov, venda);
                          },
                          icon: const Icon(Icons.chat_rounded, size: 17),
                          label: const Text('Recibo WhatsApp'),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppColors.success,
                            foregroundColor: Colors.white,
                          ),
                        ),
                        OutlinedButton.icon(
                          onPressed: () {
                            Navigator.pop(ctx);
                            QuoteExportService.exportPdf(context, _buildExportDataFromVenda(venda));
                          },
                          icon: const Icon(Icons.picture_as_pdf_outlined, size: 17),
                          label: const Text('.PDF'),
                        ),
                        OutlinedButton.icon(
                          onPressed: () {
                            Navigator.pop(ctx);
                            final labelData = DeliveryLabelData.fromRecords(
                              venda: venda,
                              cliente: cliente,
                            );
                            DeliveryLabelService.exportLabelPdf(context, labelData);
                          },
                          icon: const Icon(Icons.local_shipping_outlined, size: 17),
                          label: const Text('Etiqueta'),
                        ),
                      ],
                    ),
                  ] else ...[
                    const SizedBox(height: 12),
                    Text(
                      'Lançamento avulso do caixa (sem pedido de venda vinculado).',
                      style: TextStyle(fontSize: 12.5, color: ctx.appTextSecondary),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () {
                              Navigator.pop(ctx);
                              _editarMovimentacao(mov);
                            },
                            icon: const Icon(Icons.edit_outlined, size: 17),
                            label: const Text('Editar'),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () {
                              Navigator.pop(ctx);
                              _copiarResumoMovimentacao(mov, null);
                            },
                            icon: const Icon(Icons.content_copy_rounded, size: 17),
                            label: const Text('Copiar Resumo'),
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  List<Map<String, dynamic>> _filtrarPorPeriodo(List<Map<String, dynamic>> movs) {
    if (_periodoFiltro == 'TUDO') return movs;
    final now = DateTime.now();
    return movs.where((m) {
      final dt = DateTime.tryParse((m['dataMovimentacao'] ?? '').toString());
      if (dt == null) return true;
      switch (_periodoFiltro) {
        case '7D':
          return now.difference(dt).inDays <= 7;
        case '30D':
          return now.difference(dt).inDays <= 30;
        case 'MES':
          return dt.year == now.year && dt.month == now.month;
        default:
          return true;
      }
    }).toList();
  }

  List<MonthlyCashFlowPoint> _buildMonthlySeries() {
    const meses = ['Jan', 'Fev', 'Mar', 'Abr', 'Mai', 'Jun', 'Jul', 'Ago', 'Set', 'Out', 'Nov', 'Dez'];
    final now = DateTime.now();
    final buckets = <(int, int)>[];
    for (int i = 5; i >= 0; i--) {
      final dt = DateTime(now.year, now.month - i, 1);
      buckets.add((dt.year, dt.month));
    }

    final Map<String, double> inByKey = {};
    final Map<String, double> outByKey = {};

    for (final m in _movimentacoes) {
      final dt = DateTime.tryParse((m['dataMovimentacao'] ?? '').toString());
      if (dt == null) continue;
      final key = '${dt.year}-${dt.month}';
      final val = (m['valor'] as num?)?.toDouble() ?? 0.0;
      if (m['tipo'] == 'ENTRADA') {
        inByKey[key] = (inByKey[key] ?? 0.0) + val;
      } else {
        outByKey[key] = (outByKey[key] ?? 0.0) + val;
      }
    }

    return buckets.map((b) {
      final key = '${b.$1}-${b.$2}';
      return MonthlyCashFlowPoint(
        label: meses[(b.$2 - 1).clamp(0, 11)],
        entradas: inByKey[key] ?? 0.0,
        saidas: outByKey[key] ?? 0.0,
      );
    }).toList();
  }

  List<CategorySlice> _buildCategorySlices(List<Map<String, dynamic>> movs) {
    final Map<String, double> totals = {};
    for (final m in movs) {
      final cat = (m['categoria'] ?? 'OUTROS').toString().toUpperCase();
      final val = (m['valor'] as num?)?.toDouble() ?? 0.0;
      if (val <= 0) continue;
      totals[cat] = (totals[cat] ?? 0.0) + val;
    }

    const palette = <String, (String, Color)>{
      'VENDA': ('Vendas', AppColors.success),
      'FILAMENTO': ('Filamentos', AppColors.primary),
      'INSUMO': ('Insumos', AppColors.warningDark),
      'IMPRESSORA': ('Impressoras', AppColors.purple),
      'MANUTENCAO': ('Manutenção', AppColors.info),
      'AVARIA': ('Avarias', AppColors.danger),
      'ESTORNO': ('Estornos', AppColors.dangerDark),
      'OUTROS': ('Outros', Color(0xFF64748B)),
    };

    final entries = totals.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    return entries.map((e) {
      final info = palette[e.key] ?? (e.key, AppColors.cyan);
      return CategorySlice(label: info.$1, value: e.value, color: info.$2);
    }).toList();
  }

  String _labelPeriodoAtual() {
    switch (_periodoFiltro) {
      case '7D':
        return 'Últimos 7 dias';
      case '30D':
        return 'Últimos 30 dias';
      case 'MES':
        return 'Mês Atual (${DateFormat('MM/yyyy').format(DateTime.now())})';
      default:
        return 'Todo o Período';
    }
  }

  Future<void> _exportarPdf({
    required List<Map<String, dynamic>> lista,
    required double totalEntradas,
    required double totalSaidas,
    required double investimentoMaquinas,
    required double totalEntradasHistorico,
    FinanceProvisionsSummary? provisions,
  }) async {
    try {
      await FinanceReportService.shareMonthlyPdf(
        context: context,
        periodoLabel: _labelPeriodoAtual(),
        movimentacoes: lista,
        avarias: _avarias,
        totalEntradas: totalEntradas,
        totalSaidas: totalSaidas,
        investimentoMaquinas: investimentoMaquinas,
        totalEntradasHistorico: totalEntradasHistorico,
        provisions: provisions,
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Não foi possível gerar o PDF financeiro: $e'),
            backgroundColor: AppColors.dangerDark,
          ),
        );
      }
    }
  }

  Future<void> _exportarCsv(
    List<Map<String, dynamic>> lista, {
    required double totalEntradas,
    required double totalSaidas,
    FinanceProvisionsSummary? provisions,
  }) async {
    if (lista.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Não há movimentações no período para exportar.'),
          backgroundColor: AppColors.warningDark,
        ),
      );
      return;
    }

    final totalAvarias = _avarias.fold<double>(
      0.0,
      (sum, a) => sum + ((a['custoEstimadoPerda'] as num?)?.toDouble() ?? 0.0),
    );
    final csvContent = FinanceReportService.buildMonthlyCsv(
      movimentacoes: lista,
      periodoLabel: _labelPeriodoAtual(),
      totalEntradas: totalEntradas,
      totalSaidas: totalSaidas,
      totalAvarias: totalAvarias,
      provisions: provisions,
    );
    await Clipboard.setData(ClipboardData(text: csvContent));

    try {
      final stamp = DateFormat('yyyy-MM-dd_HHmm').format(DateTime.now());
      await FilePicker.saveFile(
        dialogTitle: 'Exportar Extrato Financeiro (.CSV)',
        fileName: 'extrato_financeiro_3d_$stamp.csv',
        type: FileType.custom,
        allowedExtensions: const ['csv'],
        bytes: Uint8List.fromList(utf8.encode(csvContent)),
      );
    } catch (_) {
      // Fallback já copiado para área de transferência
    }

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Extrato CSV (${lista.length} lançamentos) exportado e copiado!'),
          backgroundColor: AppColors.success,
        ),
      );
    }
  }

  Future<void> _excluirMovimentacao(Map<String, dynamic> mov) async {
    final desc = (mov['descricao'] ?? 'este lançamento').toString();
    final ok = await showConfirmDeleteDialog(
      context,
      title: 'Excluir Lançamento?',
      message: 'Deseja remover "$desc" do histórico do caixa? O saldo será recalculado automaticamente.',
    );
    if (!ok) return;
    await DbHelper.delete('movimentacoes_caixa', mov['id']);
    await _carregar();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Lançamento removido do caixa.'),
          backgroundColor: AppColors.dangerDark,
        ),
      );
    }
  }

  Future<void> _novaMovimentacao({
    String initialTipo = 'ENTRADA',
    String initialCategoria = 'OUTROS',
    String initialDescricao = '',
    String dialogTitle = 'Novo Lançamento no Caixa',
  }) async {
    String tipo = initialTipo;
    String categoria = initialCategoria;
    final descCtrl = TextEditingController(text: initialDescricao);
    final valorCtrl = TextEditingController();

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDlgState) => AlertDialog(
          title: Text(dialogTitle),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<String>(
                  value: tipo,
                  decoration: const InputDecoration(labelText: 'Tipo'),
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
                  decoration: const InputDecoration(labelText: 'Categoria'),
                  items: const [
                    DropdownMenuItem(value: 'VENDA', child: Text('Venda')),
                    DropdownMenuItem(value: 'FILAMENTO', child: Text('Filamento')),
                    DropdownMenuItem(value: 'INSUMO', child: Text('Insumo')),
                    DropdownMenuItem(value: 'IMPRESSORA', child: Text('Impressora')),
                    DropdownMenuItem(value: 'MANUTENCAO', child: Text('Manutenção')),
                    DropdownMenuItem(value: 'ENERGIA', child: Text('Energia elétrica')),
                    DropdownMenuItem(value: 'OUTROS', child: Text('Outros')),
                  ],
                  onChanged: (v) => setDlgState(() => categoria = v ?? 'OUTROS'),
                ),
                const SizedBox(height: 10),
                TextFormField(
                  controller: descCtrl,
                  decoration: const InputDecoration(labelText: 'Descrição'),
                ),
                const SizedBox(height: 10),
                TextFormField(
                  controller: valorCtrl,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(labelText: 'Valor (R\$)'),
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
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primary,
                foregroundColor: Colors.white,
              ),
              child: const Text('Registrar'),
            ),
          ],
        ),
      ),
    );
  }

  List<_PaybackItem> _buildPaybackItems(RealPaybackReport realPayback) {
    final items = <_PaybackItem>[];

    for (final imp in _impressoras) {
      final id = (imp['id'] ?? '').toString();
      final pb = realPayback.impressoras[id];
      final inv = pb?.investido ?? ((imp['valorAquisicao'] as num?)?.toDouble() ?? 0.0);
      final recuperado = pb?.retornoLiquido ?? 0.0;
      items.add(_PaybackItem(
        categoria: 'IMPRESSORA',
        titulo: (imp['nome'] ?? 'Impressora').toString(),
        subtitulo:
            '${imp['potenciaWatts'] ?? 0}W • Vida útil ${imp['vidaUtilHoras'] ?? 0}h • Retorno operacional líquido',
        investido: inv,
        recuperado: recuperado,
        color: AppColors.primary,
        icon: Icons.print_rounded,
      ));
    }

    for (final fil in _filamentos) {
      final id = (fil['id'] ?? '').toString();
      final pb = realPayback.filamentos[id];
      final preco = pb?.investido ?? ((fil['precoPago'] as num?)?.toDouble() ?? 0.0);
      final inicial = (fil['pesoInicialGramas'] as num?)?.toDouble() ?? 1000.0;
      final atual = (fil['pesoAtualGramas'] as num?)?.toDouble() ?? inicial;
      final consumido = (inicial - atual).clamp(0.0, inicial);
      final vendasCount = pb?.vendasVinculadas ?? 0;
      final perdas = pb?.perdasAvarias ?? 0.0;
      final recuperado = pb?.retornoLiquido ?? 0.0;

      final perdaTxt = perdas > 0 ? ' • Avarias: -${_currencyFormat.format(perdas)}' : '';
      items.add(_PaybackItem(
        categoria: 'FILAMENTO',
        titulo: '${fil['marca'] ?? ''} • ${fil['corNome'] ?? ''}'.trim(),
        subtitulo:
            '${fil['material'] ?? 'PLA'} • $vendasCount venda(s) paga(s) • Uso ${consumido.toStringAsFixed(0)}g/${inicial.toStringAsFixed(0)}g$perdaTxt',
        investido: preco,
        recuperado: recuperado,
        color: AppColors.successDark,
        icon: Icons.palette_outlined,
      ));
    }

    for (final ins in _insumos) {
      final id = (ins['id'] ?? '').toString();
      final pb = realPayback.insumos[id];
      final preco = pb?.investido ?? ((ins['precoPacotePago'] as num?)?.toDouble() ?? 0.0);
      final comprada = (ins['quantidadeComprada'] as num?)?.toInt() ?? 0;
      final atual = (ins['quantidadeAtual'] as num?)?.toInt() ?? comprada;
      final consumida = (comprada - atual).clamp(0, comprada);
      final vendasCount = pb?.vendasVinculadas ?? 0;
      final perdas = pb?.perdasAvarias ?? 0.0;
      final recuperado = pb?.retornoLiquido ?? 0.0;

      final perdaTxt = perdas > 0 ? ' • Avarias: -${_currencyFormat.format(perdas)}' : '';
      items.add(_PaybackItem(
        categoria: 'INSUMO',
        titulo: (ins['nome'] ?? 'Insumo').toString(),
        subtitulo:
            '${ins['categoria'] ?? 'ACESSORIO'} • $vendasCount venda(s) paga(s) • Uso $consumida/$comprada un$perdaTxt',
        investido: preco,
        recuperado: recuperado,
        color: AppColors.warningDark,
        icon: Icons.extension_rounded,
      ));
    }

    return items;
  }

  @override
  Widget build(BuildContext context) {
    final movsFiltradas = _filtrarPorPeriodo(_movimentacoes);
    final allVendas = _vendasPorId.values.toList();
    final provisions = FinanceAnalyticsService.computeProvisions(
      vendas: allVendas,
      movimentacoes: _movimentacoes,
      avarias: _avarias,
      impressoras: _impressoras,
    );
    final realPayback = FinanceAnalyticsService.computeRealPayback(
      vendas: allVendas,
      movimentacoes: _movimentacoes,
      avarias: _avarias,
      filamentos: _filamentos,
      insumos: _insumos,
      impressoras: _impressoras,
    );

    double totalEntradasPeriodo = 0.0;
    double totalSaidasPeriodo = 0.0;
    for (final m in movsFiltradas) {
      final v = (m['valor'] as num?)?.toDouble() ?? 0.0;
      if (m['tipo'] == 'ENTRADA') {
        totalEntradasPeriodo += v;
      } else {
        totalSaidasPeriodo += v;
      }
    }

    final saldoPeriodo = totalEntradasPeriodo - totalSaidasPeriodo;
    final allPaybacks = _buildPaybackItems(realPayback);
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
        ? ((realPayback.resultadoOperacionalLiquido / investimentoMaquinas) * 100).clamp(0.0, 100.0)
        : 0.0;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Financeiro, Caixa & ROI'),
        actions: [
          IconButton(
            key: const Key('btn_finance_export_pdf'),
            tooltip: 'Exportar Relatório Mensal .PDF',
            icon: const Icon(Icons.picture_as_pdf_rounded),
            onPressed: () => _exportarPdf(
              lista: movsFiltradas,
              totalEntradas: totalEntradasPeriodo,
              totalSaidas: totalSaidasPeriodo,
              investimentoMaquinas: investimentoMaquinas,
              totalEntradasHistorico: realPayback.resultadoOperacionalLiquido,
              provisions: provisions,
            ),
          ),
          IconButton(
            key: const Key('btn_finance_export_csv'),
            tooltip: 'Exportar extrato .CSV',
            icon: const Icon(Icons.download_rounded),
            onPressed: () => _exportarCsv(
              movsFiltradas,
              totalEntradas: totalEntradasPeriodo,
              totalSaidas: totalSaidasPeriodo,
              provisions: provisions,
            ),
          ),
          IconButton(
            tooltip: 'Atualizar',
            icon: const Icon(Icons.refresh_rounded),
            onPressed: _carregar,
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _novaMovimentacao(),
        icon: const Icon(Icons.add),
        label: const Text('Lançamento'),
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                Container(
                  color: Theme.of(context).colorScheme.surface,
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                  child: Row(
                    children: [
                      Expanded(
                        child: _SectionTabChip(
                          label: 'Caixa',
                          icon: Icons.account_balance_wallet_outlined,
                          selected: _selectedSection == 0,
                          onTap: () => setState(() => _selectedSection = 0),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _SectionTabChip(
                          key: const Key('tab_finance_caixinhas'),
                          label: 'Caixinhas',
                          icon: Icons.savings_outlined,
                          selected: _selectedSection == 1,
                          onTap: () => setState(() => _selectedSection = 1),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _SectionTabChip(
                          key: const Key('tab_finance_payback'),
                          label: 'Payback (${allPaybacks.length})',
                          icon: Icons.trending_up_rounded,
                          selected: _selectedSection == 2,
                          onTap: () => setState(() => _selectedSection = 2),
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: _selectedSection == 0
                      ? _buildCaixaView(
                          movsFiltradas: movsFiltradas,
                          totalEntradas: totalEntradasPeriodo,
                          totalSaidas: totalSaidasPeriodo,
                          saldo: saldoPeriodo,
                          totalEntradasHistorico: realPayback.resultadoOperacionalLiquido,
                          investimentoMaquinas: investimentoMaquinas,
                          paybackMaquinasPercent: paybackMaquinasPercent,
                        )
                      : _selectedSection == 1
                          ? _buildCaixinhasView(provisions)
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
    required List<Map<String, dynamic>> movsFiltradas,
    required double totalEntradas,
    required double totalSaidas,
    required double saldo,
    required double totalEntradasHistorico,
    required double investimentoMaquinas,
    required double paybackMaquinasPercent,
  }) {
    const periodos = [
      ('7D', '7 dias'),
      ('30D', '30 dias'),
      ('MES', 'Este mês'),
      ('TUDO', 'Tudo'),
    ];
    final monthlySeries = _buildMonthlySeries();
    final categorySlices = _buildCategorySlices(movsFiltradas);

    return LayoutBuilder(
      builder: (context, constraints) {
        final isWide = constraints.maxWidth >= 820;
        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 88),
          children: [
            // Filtro de período
            SizedBox(
              height: 40,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: periodos.length,
                separatorBuilder: (_, _) => const SizedBox(width: 8),
                itemBuilder: (context, i) {
                  final p = periodos[i];
                  final selected = _periodoFiltro == p.$1;
                  return ChoiceChip(
                    key: Key('chip_periodo_${p.$1}'),
                    label: Text(p.$2),
                    selected: selected,
                    onSelected: (_) => setState(() => _periodoFiltro = p.$1),
                    selectedColor: AppColors.primary,
                    labelStyle: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: selected ? Colors.white : context.appTextPrimary,
                    ),
                  );
                },
              ),
            ),
            const SizedBox(height: 12),

            // KPIs do período
            Row(
              children: [
                Expanded(
                  child: _FinanceSummaryCard(
                    title: 'Entradas',
                    value: _currencyFormat.format(totalEntradas),
                    color: AppColors.success,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _FinanceSummaryCard(
                    title: 'Saídas / Perdas',
                    value: _currencyFormat.format(totalSaidas),
                    color: AppColors.danger,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _FinanceSummaryCard(
                    title: 'Saldo Caixa',
                    value: _currencyFormat.format(saldo),
                    color: saldo >= 0 ? context.appPrimary : AppColors.dangerDark,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),

            // Banner Payback / ROI das Impressoras
            InkWell(
              onTap: () => setState(() => _selectedSection = 2),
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
                        Expanded(
                          child: Text(
                            'Payback / ROI das Impressoras',
                            style: TextStyle(fontWeight: FontWeight.w800, color: context.appTextPrimary),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const SizedBox(width: 8),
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
                            'Retorno operacional ${_currencyFormat.format(totalEntradasHistorico)} vs Investimento ${_currencyFormat.format(investimentoMaquinas)}',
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
            const SizedBox(height: 14),

            // Gráficos (lado a lado no desktop, empilhados no mobile)
            if (isWide)
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    flex: 6,
                    child: MonthlyCashFlowChartCard(
                      points: monthlySeries,
                      currencyFormat: _currencyFormat,
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    flex: 5,
                    child: CategoryDonutChartCard(
                      title: 'Distribuição por Categoria',
                      subtitle: 'Volume movimentado no período',
                      slices: categorySlices,
                      currencyFormat: _currencyFormat,
                    ),
                  ),
                ],
              )
            else ...[
              MonthlyCashFlowChartCard(
                points: monthlySeries,
                currencyFormat: _currencyFormat,
              ),
              const SizedBox(height: 12),
              CategoryDonutChartCard(
                title: 'Distribuição por Categoria',
                subtitle: 'Volume movimentado no período',
                slices: categorySlices,
                currencyFormat: _currencyFormat,
              ),
            ],
            const SizedBox(height: 18),

            AppSectionHeader(
              icon: Icons.receipt_long_rounded,
              iconColor: AppColors.primary,
              title: 'Extrato do Caixa (${movsFiltradas.length})',
              subtitle: 'Toque em um lançamento para ver o item vendido ou abra o menu ⋮',
            ),
            const SizedBox(height: 10),

            if (movsFiltradas.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 20),
                child: AppEmptyState(
                  icon: Icons.account_balance_wallet_outlined,
                  title: 'Nenhuma movimentação neste período.',
                  subtitle: 'Registre uma entrada ou saída ou mude o filtro de período acima.',
                ),
              )
            else
              ...movsFiltradas.map((m) {
                final isEntrada = m['tipo'] == 'ENTRADA';
                final val = (m['valor'] as num?)?.toDouble() ?? 0.0;
                final dt = DateTime.tryParse((m['dataMovimentacao'] ?? '').toString());
                final dtStr = dt != null ? DateFormat('dd/MM/yy HH:mm').format(dt) : '';
                final vendaVinculada = _resolverVendaVinculada(m);
                final tituloItemVendido = vendaVinculada != null
                    ? OrderWorkflowService.extractTituloItem(vendaVinculada)
                    : null;

                return Card(
                  margin: const EdgeInsets.only(bottom: 8),
                  child: ListTile(
                    key: Key('tile_mov_${m['id']}'),
                    onTap: () => _mostrarDetalhesMovimentacao(m),
                    leading: CircleAvatar(
                      backgroundColor: context.appTint(isEntrada ? AppColors.success : AppColors.danger),
                      child: Icon(
                        isEntrada ? Icons.arrow_upward_rounded : Icons.arrow_downward_rounded,
                        color: isEntrada ? AppColors.success : AppColors.danger,
                      ),
                    ),
                    title: Text(
                      m['descricao'] ?? '',
                      style: const TextStyle(fontWeight: FontWeight.w600),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Text(
                      '${tituloItemVendido != null ? "Item: $tituloItemVendido • " : ""}'
                      '${m['categoria']} • ${m['status']}${dtStr.isNotEmpty ? " • $dtStr" : ""}',
                      style: TextStyle(fontSize: 12, color: context.appTextSecondary),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          '${isEntrada ? "+" : "-"} ${_currencyFormat.format(val)}',
                          style: tabularStyle(
                            TextStyle(
                              fontWeight: FontWeight.w800,
                              color: isEntrada ? AppColors.success : AppColors.danger,
                            ),
                          ),
                        ),
                        PopupMenuButton<String>(
                          key: Key('menu_mov_${m['id']}'),
                          tooltip: 'Mais opções',
                          icon: Icon(
                            Icons.more_vert_rounded,
                            size: 20,
                            color: context.appTextSecondary,
                          ),
                          onSelected: (acao) {
                            switch (acao) {
                              case 'detalhes':
                                _mostrarDetalhesMovimentacao(m);
                                break;
                              case 'editar':
                                _editarMovimentacao(m);
                                break;
                              case 'duplicar':
                                _duplicarMovimentacao(m);
                                break;
                              case 'pdf':
                                if (vendaVinculada != null) {
                                  QuoteExportService.exportPdf(
                                    context,
                                    _buildExportDataFromVenda(vendaVinculada),
                                  );
                                }
                                break;
                              case 'whatsapp':
                                if (vendaVinculada != null) {
                                  _enviarReciboWhatsApp(m, vendaVinculada);
                                }
                                break;
                              case 'etiqueta':
                                if (vendaVinculada != null) {
                                  final labelData = DeliveryLabelData.fromRecords(
                                    venda: vendaVinculada,
                                    cliente: _resolverClienteDaVenda(vendaVinculada),
                                  );
                                  DeliveryLabelService.exportLabelPdf(context, labelData);
                                }
                                break;
                              case 'copiar':
                                _copiarResumoMovimentacao(m, vendaVinculada);
                                break;
                              case 'excluir':
                                _excluirMovimentacao(m);
                                break;
                            }
                          },
                          itemBuilder: (ctx) => [
                            PopupMenuItem(
                              value: 'detalhes',
                              child: ListTile(
                                dense: true,
                                contentPadding: EdgeInsets.zero,
                                leading: const Icon(Icons.visibility_outlined, size: 20),
                                title: Text(
                                  vendaVinculada != null
                                      ? 'Ver item vendido'
                                      : 'Ver detalhes',
                                ),
                              ),
                            ),
                            const PopupMenuItem(
                              value: 'editar',
                              child: ListTile(
                                dense: true,
                                contentPadding: EdgeInsets.zero,
                                leading: Icon(Icons.edit_outlined, size: 20),
                                title: Text('Editar lançamento'),
                              ),
                            ),
                            const PopupMenuItem(
                              value: 'duplicar',
                              child: ListTile(
                                dense: true,
                                contentPadding: EdgeInsets.zero,
                                leading: Icon(Icons.copy_all_rounded, size: 20),
                                title: Text('Duplicar lançamento'),
                              ),
                            ),
                            if (vendaVinculada != null) ...[
                              const PopupMenuItem(
                                value: 'pdf',
                                child: ListTile(
                                  dense: true,
                                  contentPadding: EdgeInsets.zero,
                                  leading: Icon(Icons.picture_as_pdf_outlined, size: 20),
                                  title: Text('Exportar / Enviar .PDF'),
                                ),
                              ),
                              const PopupMenuItem(
                                value: 'whatsapp',
                                child: ListTile(
                                  dense: true,
                                  contentPadding: EdgeInsets.zero,
                                  leading: Icon(Icons.chat_outlined, size: 20),
                                  title: Text('Enviar recibo no WhatsApp'),
                                ),
                              ),
                              const PopupMenuItem(
                                value: 'etiqueta',
                                child: ListTile(
                                  dense: true,
                                  contentPadding: EdgeInsets.zero,
                                  leading: Icon(Icons.local_shipping_outlined, size: 20),
                                  title: Text('Etiqueta de Entrega (.PDF)'),
                                ),
                              ),
                            ] else
                              const PopupMenuItem(
                                value: 'copiar',
                                child: ListTile(
                                  dense: true,
                                  contentPadding: EdgeInsets.zero,
                                  leading: Icon(Icons.content_copy_rounded, size: 20),
                                  title: Text('Copiar resumo'),
                                ),
                              ),
                            const PopupMenuDivider(),
                            PopupMenuItem(
                              key: Key('btn_excluir_mov_${m['id']}'),
                              value: 'excluir',
                              child: const ListTile(
                                dense: true,
                                contentPadding: EdgeInsets.zero,
                                leading: Icon(Icons.delete_outline_rounded, size: 20, color: AppColors.danger),
                                title: Text('Excluir lançamento', style: TextStyle(color: AppColors.danger)),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                );
              }),
          ],
        );
      },
    );
  }

  Widget _buildCaixinhasView(FinanceProvisionsSummary p) {
    Widget buildReserveCard({
      required Key cardKey,
      required IconData icon,
      required Color color,
      required String title,
      required String subtitle,
      required double arrecadado,
      double? descontado,
      String descontadoLabel = 'Descontado',
      required double saldo,
      String? actionLabel,
      Key? actionKey,
      VoidCallback? onAction,
    }) {
      final negativo = saldo < -0.009;
      final statusColor = negativo ? AppColors.danger : AppColors.successDark;
      return Card(
        key: cardKey,
        margin: const EdgeInsets.only(bottom: 12),
        child: Padding(
          padding: const EdgeInsets.all(15),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  CircleAvatar(
                    radius: 19,
                    backgroundColor: context.appTint(color),
                    child: Icon(icon, color: color, size: 20),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
                        ),
                        Text(
                          subtitle,
                          style: TextStyle(fontSize: 12, color: context.appTextSecondary),
                        ),
                      ],
                    ),
                  ),
                  AppStatusBadge(
                    label: '${negativo ? "" : "+"}${_currencyFormat.format(saldo)}',
                    color: statusColor,
                    compact: true,
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: _ReserveStatTile(
                      label: 'Arrecadado nas vendas',
                      value: _currencyFormat.format(arrecadado),
                      color: context.appTextPrimary,
                    ),
                  ),
                  if (descontado != null) ...[
                    const SizedBox(width: 8),
                    Expanded(
                      child: _ReserveStatTile(
                        label: descontadoLabel,
                        value: '- ${_currencyFormat.format(descontado)}',
                        color: descontado > 0 ? AppColors.danger : context.appTextSecondary,
                      ),
                    ),
                  ],
                  const SizedBox(width: 8),
                  Expanded(
                    child: _ReserveStatTile(
                      label: 'Saldo na caixinha',
                      value: _currencyFormat.format(saldo),
                      color: statusColor,
                    ),
                  ),
                ],
              ),
              if (actionLabel != null && onAction != null) ...[
                const SizedBox(height: 10),
                Align(
                  alignment: Alignment.centerRight,
                  child: OutlinedButton.icon(
                    key: actionKey,
                    onPressed: onAction,
                    icon: const Icon(Icons.remove_circle_outline_rounded, size: 16),
                    label: Text(actionLabel),
                    style: OutlinedButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      );
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 88),
      children: [
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            gradient: AppColors.brandGradient,
            borderRadius: BorderRadius.circular(18),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'CAIXINHAS & RESERVAS DAS VENDAS PAGAS',
                style: TextStyle(
                  color: Color(0xFF38BDF8),
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.9,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                '${p.horasMaquinaFaturadas.toStringAsFixed(1)}h de máquina faturadas',
                style: tabularStyle(
                  const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w900),
                ),
              ),
              const SizedBox(height: 4),
              Text(
                '${p.vendasPagasContabilizadas} venda(s) paga(s) contabilizada(s)'
                '${p.vendasEstimadasLegado > 0 ? " (${p.vendasEstimadasLegado} antiga(s) estimada(s) pelo tempo)" : ""}',
                style: const TextStyle(color: Color(0xFFCBD5E1), fontSize: 12),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  AppStatusBadge(
                    label: 'Lucro líquido: ${_currencyFormat.format(p.lucroLiquidoAcumulado)}',
                    color: AppColors.success,
                    compact: true,
                  ),
                  AppStatusBadge(
                    label: 'Mão de obra: ${_currencyFormat.format(p.maoDeObraArrecadada)}',
                    color: AppColors.cyanBright,
                    compact: true,
                  ),
                  AppStatusBadge(
                    label: 'Materiais: ${_currencyFormat.format(p.custoFilamentosVendas + p.custoInsumosVendas)}',
                    color: AppColors.warning,
                    compact: true,
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        buildReserveCard(
          cardKey: const Key('card_caixinha_falhas'),
          icon: Icons.shield_outlined,
          color: AppColors.warningDark,
          title: 'Caixinha de Falhas (Risco %)',
          subtitle: 'Soma a margem de falha das vendas pagas e desconta automaticamente as Avarias',
          arrecadado: p.reservaFalhaArrecadada,
          descontado: p.avariasReaisTotal,
          descontadoLabel: 'Avarias registradas',
          saldo: p.saldoFundoFalha,
          actionLabel: 'Registrar Avaria',
          actionKey: const Key('btn_caixinha_avaria'),
          onAction: () async {
            await Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const DamagesScreen()),
            );
            if (mounted) _carregar();
          },
        ),
        buildReserveCard(
          cardKey: const Key('card_caixinha_manutencao'),
          icon: Icons.build_circle_outlined,
          color: AppColors.primary,
          title: 'Caixinha de Manutenção (Máquinas)',
          subtitle: 'Acumula o custo/hora de manutenção e desconta saídas da categoria Manutenção',
          arrecadado: p.reservaManutencaoArrecadada,
          descontado: p.gastosManutencaoReais,
          descontadoLabel: 'Gastos Manutenção',
          saldo: p.saldoFundoManutencao,
          actionLabel: 'Lançar Manutenção',
          actionKey: const Key('btn_caixinha_manutencao'),
          onAction: () => _novaMovimentacao(
            initialTipo: 'SAIDA_DESPESA',
            initialCategoria: 'MANUTENCAO',
            initialDescricao: 'Troca de bico / manutenção preventiva',
            dialogTitle: 'Lançar Gasto de Manutenção',
          ),
        ),
        buildReserveCard(
          cardKey: const Key('card_caixinha_desgaste'),
          icon: Icons.precision_manufacturing_outlined,
          color: AppColors.purple,
          title: 'Caixinha de Desgaste / Depreciação',
          subtitle: 'Fundo proporcional às horas trabalhadas para amortizar e renovar suas impressoras',
          arrecadado: p.reservaDepreciacaoArrecadada,
          saldo: p.reservaDepreciacaoArrecadada,
        ),
        buildReserveCard(
          cardKey: const Key('card_caixinha_energia'),
          icon: Icons.bolt_rounded,
          color: AppColors.info,
          title: 'Caixinha de Energia Elétrica (kWh)',
          subtitle: 'Soma o consumo elétrico cobrado nas peças e desconta saídas da categoria Energia',
          arrecadado: p.energiaArrecadada,
          descontado: p.gastosEnergiaReais,
          descontadoLabel: 'Contas de Energia',
          saldo: p.saldoFundoEnergia,
          actionLabel: 'Lançar Energia',
          actionKey: const Key('btn_caixinha_energia'),
          onAction: () => _novaMovimentacao(
            initialTipo: 'SAIDA_DESPESA',
            initialCategoria: 'ENERGIA',
            initialDescricao: 'Conta de energia elétrica (estúdio 3D)',
            dialogTitle: 'Lançar Conta de Energia',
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
                    const Expanded(
                      child: Text(
                        'Payback Geral (Todos os Itens)',
                        style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 15),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    Text(
                      '${paybackGeralPercent.toStringAsFixed(1)}%',
                      style: tabularStyle(
                        const TextStyle(color: Color(0xFFA5B4FC), fontWeight: FontWeight.w800, fontSize: 16),
                      ),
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
              ? const AppEmptyState(
                  icon: Icons.trending_up_rounded,
                  title: 'Nenhum item nesta categoria de payback.',
                )
              : ListView.builder(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 88),
                  itemCount: filteredPaybacks.length,
                  itemBuilder: (context, index) {
                    final item = filteredPaybacks[index];
                    final pct = item.investido > 0
                        ? ((item.recuperado / item.investido) * 100).clamp(0.0, 100.0)
                        : 0.0;
                    final pago = item.recuperado >= item.investido && item.investido > 0;

                    return Card(
                      margin: const EdgeInsets.only(bottom: 10),
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                CircleAvatar(
                                  radius: 18,
                                  backgroundColor: context.appTint(item.color),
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
                                        style: TextStyle(fontSize: 12, color: context.appTextSecondary),
                                      ),
                                    ],
                                  ),
                                ),
                                AppStatusBadge(
                                  label: pago
                                      ? (item.recuperado > item.investido + 0.01
                                          ? 'PAGO (+${_currencyFormat.format(item.recuperado - item.investido)})'
                                          : 'PAGO')
                                      : '${pct.toStringAsFixed(0)}%',
                                  color: pago ? AppColors.successDark : item.color,
                                  compact: true,
                                ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            LinearProgressIndicator(
                              value: pct / 100,
                              minHeight: 7,
                              backgroundColor: context.appSurfaceAlt,
                              valueColor: AlwaysStoppedAnimation<Color>(
                                pago ? AppColors.successDark : item.color,
                              ),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            const SizedBox(height: 6),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  'Retorno: ${_currencyFormat.format(item.recuperado)}',
                                  style: tabularStyle(TextStyle(fontSize: 12, color: context.appTextSecondary)),
                                ),
                                Text(
                                  'Investido: ${_currencyFormat.format(item.investido)}',
                                  style: tabularStyle(
                                    TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                      color: context.appTextPrimary,
                                    ),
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
    super.key,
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
              ? AppColors.primary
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

class _ReserveStatTile extends StatelessWidget {
  final String label;
  final String value;
  final Color color;

  const _ReserveStatTile({
    required this.label,
    required this.value,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: context.appSurfaceAlt,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: context.appBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(fontSize: 10.5, color: context.appTextSecondary),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 2),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              value,
              style: tabularStyle(
                TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: color),
              ),
            ),
          ),
        ],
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
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: context.appCardBg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: context.appBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: TextStyle(fontSize: 11, color: context.appTextSecondary),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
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
