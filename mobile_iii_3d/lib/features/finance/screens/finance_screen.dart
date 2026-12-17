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
import '../../../services/stock_purchase_finance_service.dart';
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
  final _buscaExtratoCtrl = TextEditingController();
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
  String _caixinhasPeriodo = 'TUDO'; // 'MES', '30D', 'TUDO'
  String _donutMode = 'TODOS'; // 'TODOS', 'SAIDAS', 'ENTRADAS'
  String _extratoFiltro = 'TODOS'; // 'TODOS', 'ENTRADAS', 'SAIDAS', 'PENDENTES', ou categoria
  String _filtroPendentesTipo = 'TODOS'; // 'TODOS', 'RECEBER', 'PAGAR'
  String _buscaExtrato = '';
  bool _mostrarAReceber = true;
  String _paybackFilter = 'TODOS'; // TODOS, IMPRESSORA, FILAMENTO, INSUMO
  bool _suppressSyncReload = false;

  @override
  void initState() {
    super.initState();
    CloudSyncService.dataVersion.addListener(_onCloudSync);
    _carregar();
  }

  @override
  void dispose() {
    CloudSyncService.dataVersion.removeListener(_onCloudSync);
    _buscaExtratoCtrl.dispose();
    super.dispose();
  }

  void _onCloudSync() {
    if (mounted && !_suppressSyncReload) _carregar();
  }

  void _notifyOtherScreens() {
    _suppressSyncReload = true;
    try {
      CloudSyncService.dataVersion.value++;
    } finally {
      _suppressSyncReload = false;
    }
  }

  bool _isMovPendente(Map<String, dynamic> mov) {
    return (mov['status'] ?? 'PAGO').toString().trim().toUpperCase() == 'PENDENTE';
  }

  String? _extrairNomeClienteMov(Map<String, dynamic> mov, Map<String, dynamic>? venda) {
    final cliVenda = _resolverClienteDaVenda(venda);
    final nomeVenda = (cliVenda?['nome'] ?? '').toString().trim();
    if (nomeVenda.isNotEmpty) return nomeVenda;
    final desc = (mov['descricao'] ?? '').toString();
    final m = RegExp(r'•\s*Cliente:\s*(.+)$', caseSensitive: false).firstMatch(desc);
    if (m != null) {
      final nome = (m.group(1) ?? '').trim();
      if (nome.isNotEmpty) return nome;
    }
    return null;
  }

  Map<String, dynamic>? _encontrarClientePorNome(String? nome) {
    final clean = (nome ?? '').trim().toLowerCase();
    if (clean.isEmpty) return null;
    for (final c in _clientesPorId.values) {
      if ((c['nome'] ?? '').toString().trim().toLowerCase() == clean) {
        return c;
      }
    }
    return null;
  }

  Future<void> _carregar({bool silent = false}) async {
    if (!silent) setState(() => _isLoading = true);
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
      clienteTelefoneWhatsapp: cliente?['telefoneWhatsapp']?.toString(),
      publicQuoteId: venda['publicQuoteId']?.toString(),
      statusOrcamento: OrderWorkflowService.statusOrcamento(venda),
    );
  }

  Future<void> _editarMovimentacao(Map<String, dynamic> mov) async {
    const tiposValidos = ['ENTRADA', 'SAIDA_ESTOQUE', 'SAIDA_INVESTIMENTO', 'SAIDA_DESPESA'];
    const categoriasValidas = [
      'VENDA',
      'VENDA_INSUMO',
      'FILAMENTO',
      'INSUMO',
      'IMPRESSORA',
      'MANUTENCAO',
      'CALIBRACAO',
      'ENERGIA',
      'USO_PROPRIO',
      'PRESENTE',
      'AVARIA',
      'OUTROS',
    ];
    const statusValidos = ['PAGO', 'PENDENTE'];

    final rawTipo = (mov['tipo'] ?? 'ENTRADA').toString();
    final rawCat = (mov['categoria'] ?? 'OUTROS').toString();
    final rawStatus = (mov['status'] ?? 'PAGO').toString();

    String tipo = tiposValidos.contains(rawTipo) ? rawTipo : 'ENTRADA';
    String categoria = categoriasValidas.contains(rawCat) ? rawCat : 'OUTROS';
    String status = statusValidos.contains(rawStatus) ? rawStatus : 'PAGO';
    DateTime dataSelecionada =
        DateTime.tryParse((mov['dataMovimentacao'] ?? '').toString()) ?? DateTime.now();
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
                    DropdownMenuItem(value: 'VENDA_INSUMO', child: Text('Venda de Insumo')),
                    DropdownMenuItem(value: 'FILAMENTO', child: Text('Filamento')),
                    DropdownMenuItem(value: 'INSUMO', child: Text('Insumo')),
                    DropdownMenuItem(value: 'IMPRESSORA', child: Text('Impressora')),
                    DropdownMenuItem(value: 'MANUTENCAO', child: Text('Manutenção')),
                    DropdownMenuItem(value: 'CALIBRACAO', child: Text('Calibração')),
                    DropdownMenuItem(value: 'ENERGIA', child: Text('Energia elétrica')),
                    DropdownMenuItem(value: 'USO_PROPRIO', child: Text('Uso Próprio')),
                    DropdownMenuItem(value: 'PRESENTE', child: Text('Presente / Brinde')),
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
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  onPressed: () async {
                    final picked = await showDatePicker(
                      context: context,
                      initialDate: dataSelecionada,
                      firstDate: DateTime(2022),
                      lastDate: DateTime.now().add(const Duration(days: 365)),
                    );
                    if (picked != null) {
                      setDlgState(() {
                        dataSelecionada = DateTime(
                          picked.year,
                          picked.month,
                          picked.day,
                          dataSelecionada.hour,
                          dataSelecionada.minute,
                        );
                      });
                    }
                  },
                  icon: const Icon(Icons.calendar_today_rounded, size: 16),
                  label: Text('Data: ${DateFormat('dd/MM/yyyy').format(dataSelecionada)}'),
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
                updated['dataMovimentacao'] = dataSelecionada.toIso8601String();
                await DbHelper.update('movimentacoes_caixa', updated, mov['id']);
                _notifyOtherScreens();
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
    _notifyOtherScreens();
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

  Future<void> _confirmarPagamentoMovimentacao(Map<String, dynamic> mov) async {
    final isEntrada = mov['tipo'] == 'ENTRADA';
    final val = (mov['valor'] as num?)?.toDouble() ?? 0.0;
    final desc = (mov['descricao'] ?? 'Lançamento').toString();
    final venda = _resolverVendaVinculada(mov);
    final clienteNome = isEntrada ? _extrairNomeClienteMov(mov, venda) : null;
    bool atualizarDataHoje = true;

    final accentColor = isEntrada ? AppColors.success : AppColors.primary;
    final valueColor = isEntrada ? AppColors.successDark : AppColors.danger;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (dlgCtx, setDlgState) => AlertDialog(
          key: Key('dialog_confirmar_pagar_mov_${mov['id']}'),
          title: Row(
            children: [
              Icon(
                isEntrada ? Icons.check_circle_rounded : Icons.payments_rounded,
                color: accentColor,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(isEntrada ? 'Confirmar Pagamento?' : 'Confirmar Pagamento da Parcela?'),
              ),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                desc,
                style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
              ),
              if (clienteNome != null) ...[
                const SizedBox(height: 4),
                Text(
                  'Cliente: $clienteNome',
                  style: TextStyle(fontSize: 12.5, color: dlgCtx.appTextSecondary),
                ),
              ],
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: dlgCtx.appTint(
                    isEntrada ? AppColors.success : AppColors.danger,
                    lightAlpha: 0.08,
                    darkAlpha: 0.16,
                  ),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: dlgCtx.appTintBorder(isEntrada ? AppColors.success : AppColors.danger),
                  ),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      isEntrada ? 'Valor a entrar no Caixa:' : 'Valor a debitar do Caixa:',
                      style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                    ),
                    Text(
                      _currencyFormat.format(val),
                      style: tabularStyle(
                        TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w900,
                          color: valueColor,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                value: atualizarDataHoje,
                activeColor: accentColor,
                title: Text(
                  isEntrada
                      ? 'Registrar data de entrada como hoje'
                      : 'Registrar data do pagamento como hoje',
                  style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                ),
                subtitle: Text(
                  isEntrada
                      ? 'Desmarque para manter a data original da baixa.'
                      : 'Desmarque para manter o vencimento original da parcela.',
                  style: TextStyle(fontSize: 11.5, color: dlgCtx.appTextSecondary),
                ),
                onChanged: (v) => setDlgState(() => atualizarDataHoje = v ?? true),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancelar'),
            ),
            ElevatedButton.icon(
              key: const Key('btn_confirmar_pagar_mov'),
              onPressed: () => Navigator.pop(ctx, true),
              icon: const Icon(Icons.check_rounded, size: 18),
              label: Text(isEntrada ? 'Cliente Pagou' : 'Confirmar Pagamento'),
              style: ElevatedButton.styleFrom(
                backgroundColor: accentColor,
                foregroundColor: Colors.white,
              ),
            ),
          ],
        ),
      ),
    );
    if (confirmed != true) return;

    final updated = Map<String, dynamic>.from(mov);
    updated['status'] = 'PAGO';
    if (atualizarDataHoje) {
      updated['dataMovimentacao'] = DateTime.now().toIso8601String();
    }
    await DbHelper.update('movimentacoes_caixa', updated, mov['id'].toString());
    _notifyOtherScreens();
    await _carregar(silent: true);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            isEntrada
                ? 'Pagamento confirmado! ${_currencyFormat.format(val)} lançado no Caixa!'
                : 'Parcela paga! ${_currencyFormat.format(val)} debitado do Caixa.',
          ),
          backgroundColor: accentColor,
        ),
      );
    }
  }

  Future<void> _cobrarMovimentacaoPendenteWhatsApp(Map<String, dynamic> mov) async {
    final company = await CompanySettingsService.load();
    final venda = _resolverVendaVinculada(mov);
    final clienteNome = _extrairNomeClienteMov(mov, venda);
    final clienteObj = _resolverClienteDaVenda(venda) ?? _encontrarClientePorNome(clienteNome);
    final val = (mov['valor'] as num?)?.toDouble() ?? 0.0;
    final desc = (mov['descricao'] ?? 'Compra').toString().trim();
    final saudacao = (clienteNome != null && clienteNome.isNotEmpty) ? 'Olá, $clienteNome!' : 'Olá!';

    final buf = StringBuffer()
      ..writeln('$saudacao Passando para lembrar do pagamento pendente — *${company.empresaNome}*:')
      ..writeln('')
      ..writeln('*Referente a:* $desc')
      ..writeln('*Valor:* ${_currencyFormat.format(val)}');
    if (company.pixChave.trim().isNotEmpty) {
      buf.writeln('*Chave Pix:* ${company.pixChave.trim()}');
    }
    buf.writeln('\nQualquer dúvida estou à disposição. Obrigado!');

    final msg = buf.toString().trim();
    await Clipboard.setData(ClipboardData(text: msg));
    final uri = CommercialToolsService.buildWhatsAppUri(
      message: msg,
      phone: clienteObj?['telefoneWhatsapp']?.toString(),
    );
    await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Cobrança aberta no WhatsApp (e copiada)!'),
          backgroundColor: AppColors.success,
        ),
      );
    }
  }

  Future<void> _mostrarDetalhesMovimentacao(Map<String, dynamic> mov) async {
    final isEntrada = mov['tipo'] == 'ENTRADA';
    final isPendente = _isMovPendente(mov);
    final val = (mov['valor'] as num?)?.toDouble() ?? 0.0;
    final dt = DateTime.tryParse((mov['dataMovimentacao'] ?? '').toString());
    final dtStr = dt != null ? DateFormat('dd/MM/yyyy HH:mm').format(dt) : 'Sem data';
    final venda = _resolverVendaVinculada(mov);
    final cliente = _resolverClienteDaVenda(venda);
    final clienteNome = _extrairNomeClienteMov(mov, venda);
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
                        backgroundColor: ctx.appTint(
                          isPendente
                              ? AppColors.warningDark
                              : (isEntrada ? AppColors.success : AppColors.danger),
                        ),
                        child: Icon(
                          isPendente
                              ? Icons.schedule_rounded
                              : (isEntrada ? Icons.arrow_upward_rounded : Icons.arrow_downward_rounded),
                          color: isPendente
                              ? AppColors.warningDark
                              : (isEntrada ? AppColors.success : AppColors.danger),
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
                              color: isPendente
                                  ? AppColors.warningDark
                                  : (isEntrada ? AppColors.success : AppColors.danger),
                            ),
                          ),
                        ),
                        if (venda == null && clienteNome != null) ...[
                          const SizedBox(height: 6),
                          Row(
                            children: [
                              Icon(Icons.person_outline_rounded, size: 15, color: ctx.appPrimary),
                              const SizedBox(width: 4),
                              Expanded(
                                child: Text(
                                  'Cliente: $clienteNome',
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                    color: ctx.appTextPrimary,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                        if (isPendente) ...[
                          const SizedBox(height: 8),
                          AppStatusBadge(
                            label: isEntrada
                                ? 'PENDENTE DE PAGAMENTO (NÃO SOMADO NO CAIXA)'
                                : 'PARCELA / SAÍDA PENDENTE (NÃO DEBITADA DO CAIXA)',
                            color: AppColors.warningDark,
                            icon: Icons.hourglass_bottom_rounded,
                            compact: true,
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (isPendente) ...[
                    const SizedBox(height: 12),
                    ElevatedButton.icon(
                      key: Key('btn_detalhes_pagar_mov_${mov['id']}'),
                      onPressed: () {
                        Navigator.pop(ctx);
                        _confirmarPagamentoMovimentacao(mov);
                      },
                      icon: Icon(
                        isEntrada ? Icons.check_circle_rounded : Icons.payments_rounded,
                        size: 18,
                      ),
                      label: Text(
                        isEntrada
                            ? 'Cliente Pagou (Entrar no Caixa)'
                            : 'Paguei Parcela (Debitar do Caixa)',
                      ),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: isEntrada ? AppColors.success : AppColors.primary,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 12),
                      ),
                    ),
                    if (isEntrada) ...[
                      const SizedBox(height: 8),
                      OutlinedButton.icon(
                        onPressed: () {
                          Navigator.pop(ctx);
                          _cobrarMovimentacaoPendenteWhatsApp(mov);
                        },
                        icon: const Icon(Icons.chat_rounded, size: 17, color: AppColors.successDark),
                        label: const Text('Cobrar no WhatsApp'),
                      ),
                    ],
                  ],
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
                            QuoteExportService.exportPdf(
                              context,
                              _buildExportDataFromVenda(venda),
                              publishInteractiveLink: false,
                            );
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
      if (_isMovPendente(m)) continue;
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

  static const Map<String, (String, Color)> _categoryMeta = {
    'VENDA': ('Vendas', AppColors.success),
    'VENDA_INSUMO': ('Vendas de Insumos', AppColors.successDark),
    'FILAMENTO': ('Filamentos', AppColors.primary),
    'INSUMO': ('Insumos', AppColors.warningDark),
    'IMPRESSORA': ('Impressoras', AppColors.purple),
    'MANUTENCAO': ('Manutenção', AppColors.info),
    'CALIBRACAO': ('Calibração', AppColors.cyan),
    'ENERGIA': ('Energia', Color(0xFF0EA5E9)),
    'USO_PROPRIO': ('Uso Próprio', Color(0xFF7C3AED)),
    'PRESENTE': ('Presente / Brinde', Color(0xFFEC4899)),
    'AVARIA': ('Avarias', AppColors.danger),
    'ESTORNO': ('Estornos', AppColors.dangerDark),
    'OUTROS': ('Outros', Color(0xFF64748B)),
  };

  (String, Color) _metaCategoria(String raw) {
    final key = raw.trim().toUpperCase();
    return _categoryMeta[key] ?? (raw.isEmpty ? 'Outros' : raw, AppColors.cyan);
  }

  List<CategorySlice> _buildCategorySlices(List<Map<String, dynamic>> movs) {
    final Map<String, double> totals = {};
    for (final m in movs) {
      if (_isMovPendente(m)) continue;
      final isEntrada = m['tipo'] == 'ENTRADA';
      if (_donutMode == 'SAIDAS' && isEntrada) continue;
      if (_donutMode == 'ENTRADAS' && !isEntrada) continue;
      final cat = (m['categoria'] ?? 'OUTROS').toString().toUpperCase();
      final val = (m['valor'] as num?)?.toDouble() ?? 0.0;
      if (val <= 0) continue;
      totals[cat] = (totals[cat] ?? 0.0) + val;
    }

    final entries = totals.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    return entries.map((e) {
      final info = _metaCategoria(e.key);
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
    FinanceExpenseBreakdown? breakdown,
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
        breakdown: breakdown,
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
    FinanceExpenseBreakdown? breakdown,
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
      breakdown: breakdown,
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
    _notifyOtherScreens();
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
    String status = 'PAGO';
    DateTime dataSelecionada = DateTime.now();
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
                    DropdownMenuItem(value: 'VENDA_INSUMO', child: Text('Venda de Insumo')),
                    DropdownMenuItem(value: 'FILAMENTO', child: Text('Filamento')),
                    DropdownMenuItem(value: 'INSUMO', child: Text('Insumo')),
                    DropdownMenuItem(value: 'IMPRESSORA', child: Text('Impressora')),
                    DropdownMenuItem(value: 'MANUTENCAO', child: Text('Manutenção')),
                    DropdownMenuItem(value: 'CALIBRACAO', child: Text('Calibração')),
                    DropdownMenuItem(value: 'ENERGIA', child: Text('Energia elétrica')),
                    DropdownMenuItem(value: 'USO_PROPRIO', child: Text('Uso Próprio')),
                    DropdownMenuItem(value: 'PRESENTE', child: Text('Presente / Brinde')),
                    DropdownMenuItem(value: 'OUTROS', child: Text('Outros')),
                  ],
                  onChanged: (v) => setDlgState(() => categoria = v ?? 'OUTROS'),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  value: status,
                  decoration: const InputDecoration(labelText: 'Status'),
                  items: const [
                    DropdownMenuItem(value: 'PAGO', child: Text('Pago (Entra no Caixa)')),
                    DropdownMenuItem(value: 'PENDENTE', child: Text('Pendente de Pagamento')),
                  ],
                  onChanged: (v) => setDlgState(() => status = v ?? 'PAGO'),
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
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  key: const Key('btn_data_novo_lancamento'),
                  onPressed: () async {
                    final picked = await showDatePicker(
                      context: context,
                      initialDate: dataSelecionada,
                      firstDate: DateTime(2022),
                      lastDate: DateTime.now().add(const Duration(days: 365)),
                    );
                    if (picked != null) {
                      setDlgState(() {
                        dataSelecionada = DateTime(
                          picked.year,
                          picked.month,
                          picked.day,
                          dataSelecionada.hour,
                          dataSelecionada.minute,
                        );
                      });
                    }
                  },
                  icon: const Icon(Icons.calendar_today_rounded, size: 16),
                  label: Text('Data: ${DateFormat('dd/MM/yyyy').format(dataSelecionada)}'),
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
                  'dataMovimentacao': dataSelecionada.toIso8601String(),
                  'status': status,
                });
                _notifyOtherScreens();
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

    // Ordena por progresso decrescente (mais próximos de quitar / já pagos primeiro)
    items.sort((a, b) {
      final pctA = a.investido > 0 ? (a.recuperado / a.investido) : 0.0;
      final pctB = b.investido > 0 ? (b.recuperado / b.investido) : 0.0;
      final cmp = pctB.compareTo(pctA);
      if (cmp != 0) return cmp;
      return b.recuperado.compareTo(a.recuperado);
    });

    return items;
  }

  DateTime? _sinceForCaixinhas() {
    final now = DateTime.now();
    switch (_caixinhasPeriodo) {
      case 'MES':
        return DateTime(now.year, now.month, 1);
      case '30D':
        return now.subtract(const Duration(days: 30));
      default:
        return null;
    }
  }

  Future<void> _cobrarRecebivelWhatsApp(Map<String, dynamic> venda) async {
    final company = await CompanySettingsService.load();
    final cliente = _resolverClienteDaVenda(venda);
    final jaPago = OrderWorkflowService.valorJaPago(venda);
    final type = jaPago > 0.009 ? WhatsAppChargeType.saldoRestante : WhatsAppChargeType.valorTotal;
    final msg = CommercialToolsService.buildWhatsAppBillingMessage(
      venda: venda,
      type: type,
      company: company,
      clienteNome: cliente?['nome']?.toString(),
    );
    await Clipboard.setData(ClipboardData(text: msg));
    final uri = CommercialToolsService.buildWhatsAppUri(
      message: msg,
      phone: cliente?['telefoneWhatsapp']?.toString(),
    );
    await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Cobrança aberta no WhatsApp (e copiada)!'),
          backgroundColor: AppColors.success,
        ),
      );
    }
  }

  Future<void> _quitarRecebivelDireto(Map<String, dynamic> venda) async {
    final restante = OrderWorkflowService.valorRestante(venda);
    if (restante <= 0.009) return;
    final codigo = (venda['codigoOrcamento'] ?? 'Pedido').toString();
    final item = OrderWorkflowService.extractTituloItem(venda);

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Quitar Pagamento?'),
        content: Text(
          'Confirmar o recebimento de ${_currencyFormat.format(restante)} referente a $codigo ($item) e lançar no Caixa?',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
          ElevatedButton(
            key: const Key('btn_confirmar_quitar_recebivel'),
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.success,
              foregroundColor: Colors.white,
            ),
            child: const Text('Confirmar'),
          ),
        ],
      ),
    );
    if (ok != true) return;

    await OrderWorkflowService.registerPayment(
      vendaId: venda['id'].toString(),
      valorRecebidoAgora: restante,
    );
    await _carregar();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Recebimento de ${_currencyFormat.format(restante)} lançado no Caixa!'),
          backgroundColor: AppColors.success,
        ),
      );
    }
  }

  Future<void> _abrirModalSincronizarComprasEstoque(
    List<UnregisteredStockPurchase> itens,
  ) async {
    if (itens.isEmpty) return;

    final selecionados = <String, bool>{
      for (final it in itens) '${it.itemTipo}:${it.itemId}': true,
    };
    final datas = <String, DateTime>{
      for (final it in itens) '${it.itemTipo}:${it.itemId}': it.dataCompra,
    };
    final parcelasPorItem = <String, int>{
      for (final it in itens) '${it.itemTipo}:${it.itemId}': it.parcelas,
    };
    int? parcelasEmLote;
    bool salvando = false;

    String keyOf(UnregisteredStockPurchase it) => '${it.itemTipo}:${it.itemId}';

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (dlgCtx, setDlgState) {
          final itensMarcados = itens.where((it) => selecionados[keyOf(it)] == true).toList();
          final totalMarcado = itensMarcados.fold<double>(0.0, (s, it) => s + it.valorTotal);
          final todosMarcados = itensMarcados.length == itens.length;

          return AlertDialog(
            key: const Key('dialog_sync_estoque_financeiro'),
            title: const Row(
              children: [
                Icon(Icons.sync_alt_rounded, color: AppColors.primary),
                SizedBox(width: 8),
                Expanded(child: Text('Lançar Compras do Estoque no Financeiro')),
              ],
            ),
            content: SizedBox(
              width: 560,
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.of(dlgCtx).size.height * 0.65,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'Estes itens já estão no Estoque/Equipamentos, mas ainda não foram lançados como saída no Financeiro. '
                      'Escolha a data e em quantas vezes pagou — parcelas até hoje entram no Caixa e as futuras vão para A Pagar.',
                      style: TextStyle(fontSize: 12, color: dlgCtx.appTextSecondary),
                    ),
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                      decoration: BoxDecoration(
                        color: dlgCtx.appSurfaceAlt,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: dlgCtx.appBorder),
                      ),
                      child: Wrap(
                        spacing: 10,
                        runSpacing: 8,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        alignment: WrapAlignment.spaceBetween,
                        children: [
                          TextButton.icon(
                            onPressed: () {
                              setDlgState(() {
                                final target = !todosMarcados;
                                for (final it in itens) {
                                  selecionados[keyOf(it)] = target;
                                }
                              });
                            },
                            icon: Icon(
                              todosMarcados ? Icons.deselect_rounded : Icons.select_all_rounded,
                              size: 16,
                            ),
                            label: Text(todosMarcados ? 'Desmarcar todos' : 'Marcar todos'),
                            style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
                          ),
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                'Parcelas (todos): ',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                  color: dlgCtx.appTextSecondary,
                                ),
                              ),
                              DropdownButton<int>(
                                key: const Key('dropdown_sync_parcelas_lote'),
                                value: parcelasEmLote,
                                hint: const Text('Individual', style: TextStyle(fontSize: 12)),
                                isDense: true,
                                underline: const SizedBox.shrink(),
                                items: StockPurchaseFinanceService.parcelasPadrao
                                    .map(
                                      (p) => DropdownMenuItem<int>(
                                        value: p,
                                        child: Text(p == 1 ? '1x (à vista)' : '${p}x'),
                                      ),
                                    )
                                    .toList(),
                                onChanged: (v) {
                                  if (v == null) return;
                                  setDlgState(() {
                                    parcelasEmLote = v;
                                    for (final it in itens) {
                                      parcelasPorItem[keyOf(it)] = v;
                                    }
                                  });
                                },
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),
                    Flexible(
                      child: ListView.separated(
                        shrinkWrap: true,
                        itemCount: itens.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 8),
                        itemBuilder: (_, idx) {
                          final it = itens[idx];
                          final k = keyOf(it);
                          final checked = selecionados[k] == true;
                          final dt = datas[k] ?? it.dataCompra;
                          final parc = parcelasPorItem[k] ?? it.parcelas;
                          final parcelasOpts = <int>{
                            ...StockPurchaseFinanceService.parcelasPadrao,
                            parc,
                          }.toList()
                            ..sort();
                          final valorMensal = parc > 0 ? it.valorTotal / parc : it.valorTotal;
                          final catMeta = _metaCategoria(it.itemTipo);

                          return Container(
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: checked
                                  ? dlgCtx.appTint(catMeta.$2, lightAlpha: 0.05, darkAlpha: 0.12)
                                  : dlgCtx.appSurfaceAlt,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: checked ? dlgCtx.appTintBorder(catMeta.$2) : dlgCtx.appBorder,
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    SizedBox(
                                      width: 24,
                                      height: 24,
                                      child: Checkbox(
                                        value: checked,
                                        activeColor: AppColors.primary,
                                        onChanged: (v) => setDlgState(() => selecionados[k] = v ?? false),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            it.titulo,
                                            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                                            maxLines: 2,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                          Text(
                                            it.subtitulo,
                                            style: TextStyle(fontSize: 11.5, color: dlgCtx.appTextSecondary),
                                          ),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Text(
                                      _currencyFormat.format(it.valorTotal),
                                      style: tabularStyle(
                                        TextStyle(
                                          fontWeight: FontWeight.w800,
                                          fontSize: 13,
                                          color: catMeta.$2,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                if (checked) ...[
                                  const SizedBox(height: 8),
                                  Wrap(
                                    spacing: 8,
                                    runSpacing: 6,
                                    crossAxisAlignment: WrapCrossAlignment.center,
                                    children: [
                                      OutlinedButton.icon(
                                        onPressed: () async {
                                          final picked = await showDatePicker(
                                            context: dlgCtx,
                                            initialDate: dt,
                                            firstDate: DateTime(2020),
                                            lastDate: DateTime.now().add(const Duration(days: 365)),
                                          );
                                          if (picked != null) {
                                            setDlgState(() {
                                              datas[k] = DateTime(picked.year, picked.month, picked.day, 12);
                                            });
                                          }
                                        },
                                        icon: const Icon(Icons.calendar_today_rounded, size: 13),
                                        label: Text(
                                          DateFormat('dd/MM/yyyy').format(dt),
                                          style: const TextStyle(fontSize: 11.5),
                                        ),
                                        style: OutlinedButton.styleFrom(
                                          visualDensity: VisualDensity.compact,
                                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                        ),
                                      ),
                                      Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 8),
                                        decoration: BoxDecoration(
                                          borderRadius: BorderRadius.circular(8),
                                          border: Border.all(color: dlgCtx.appBorder),
                                        ),
                                        child: DropdownButton<int>(
                                          value: parc,
                                          isDense: true,
                                          underline: const SizedBox.shrink(),
                                          items: parcelasOpts
                                              .map(
                                                (p) => DropdownMenuItem<int>(
                                                  value: p,
                                                  child: Text(
                                                    p == 1 ? '1x à vista' : '${p}x',
                                                    style: const TextStyle(fontSize: 12),
                                                  ),
                                                ),
                                              )
                                              .toList(),
                                          onChanged: (v) {
                                            if (v == null) return;
                                            setDlgState(() => parcelasPorItem[k] = v);
                                          },
                                        ),
                                      ),
                                      if (parc > 1)
                                        Text(
                                          '${parc}x de ${_currencyFormat.format(valorMensal)}/mês',
                                          style: TextStyle(
                                            fontSize: 11.5,
                                            fontWeight: FontWeight.w600,
                                            color: dlgCtx.appPrimary,
                                          ),
                                        ),
                                    ],
                                  ),
                                ],
                              ],
                            ),
                          );
                        },
                      ),
                    ),
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      decoration: BoxDecoration(
                        color: dlgCtx.appTint(AppColors.primary, lightAlpha: 0.08, darkAlpha: 0.16),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            '${itensMarcados.length} item(ns) selecionado(s)',
                            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                          ),
                          Text(
                            _currencyFormat.format(totalMarcado),
                            style: tabularStyle(
                              TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w900,
                                color: dlgCtx.appPrimary,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: salvando ? null : () => Navigator.pop(ctx),
                child: const Text('Cancelar'),
              ),
              ElevatedButton.icon(
                key: const Key('btn_confirmar_sync_estoque_financeiro'),
                onPressed: (salvando || itensMarcados.isEmpty)
                    ? null
                    : () async {
                        setDlgState(() => salvando = true);
                        int totalPagas = 0;
                        int totalFuturas = 0;

                        for (final it in itensMarcados) {
                          final k = keyOf(it);
                          final dt = datas[k] ?? it.dataCompra;
                          final parc = parcelasPorItem[k] ?? it.parcelas;

                          // Atualiza dataCompra e parcelas no cadastro original do estoque/equipamento
                          if (it.itemTipo == 'FILAMENTO') {
                            final orig = _filamentos.cast<Map<String, dynamic>?>().firstWhere(
                                  (f) => f?['id']?.toString() == it.itemId,
                                  orElse: () => null,
                                );
                            if (orig != null) {
                              final up = Map<String, dynamic>.from(orig);
                              up['dataCompra'] = dt.toIso8601String();
                              up['parcelas'] = parc;
                              await DbHelper.update('filamentos', up, it.itemId);
                            }
                          } else if (it.itemTipo == 'INSUMO') {
                            final orig = _insumos.cast<Map<String, dynamic>?>().firstWhere(
                                  (i) => i?['id']?.toString() == it.itemId,
                                  orElse: () => null,
                                );
                            if (orig != null) {
                              final up = Map<String, dynamic>.from(orig);
                              up['dataCompra'] = dt.toIso8601String();
                              up['parcelas'] = parc;
                              await DbHelper.update('insumos', up, it.itemId);
                            }
                          } else if (it.itemTipo == 'IMPRESSORA') {
                            final orig = _impressoras.cast<Map<String, dynamic>?>().firstWhere(
                                  (m) => m?['id']?.toString() == it.itemId,
                                  orElse: () => null,
                                );
                            if (orig != null) {
                              final up = Map<String, dynamic>.from(orig);
                              up['dataCompra'] = dt.toIso8601String();
                              up['parcelas'] = parc;
                              await DbHelper.update('impressoras', up, it.itemId);
                            }
                          }

                          final res = await StockPurchaseFinanceService.registrarCompraNoFinanceiro(
                            itemTipo: it.itemTipo,
                            itemId: it.itemId,
                            tituloItem: it.titulo,
                            valorTotal: it.valorTotal,
                            dataCompra: dt,
                            parcelas: parc,
                            substituirExistentes: true,
                          );
                          totalPagas += res.pagasAgora;
                          totalFuturas += res.futuras;
                        }

                        _notifyOtherScreens();
                        if (!ctx.mounted) return;
                        Navigator.pop(ctx);
                        await _carregar(silent: true);
                        if (mounted) {
                          final msgFut = totalFuturas > 0
                              ? ' e $totalFuturas parcela(s) futura(s) em A Pagar'
                              : '';
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(
                                '${itensMarcados.length} compra(s) sincronizada(s)! $totalPagas parcela(s) no Caixa$msgFut.',
                              ),
                              backgroundColor: AppColors.success,
                            ),
                          );
                        }
                      },
                icon: const Icon(Icons.check_rounded, size: 18),
                label: Text(salvando ? 'Lançando...' : 'Lançar no Financeiro'),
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

  Widget _buildDetalhamentoGastoRow({
    required IconData icon,
    required Color color,
    required String titulo,
    required String subtitulo,
    required double valor,
    VoidCallback? onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 7),
        child: Row(
          children: [
            Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                color: context.appTint(color, lightAlpha: 0.12, darkAlpha: 0.22),
                borderRadius: BorderRadius.circular(9),
              ),
              child: Icon(icon, size: 17, color: color),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    titulo,
                    style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                  ),
                  Text(
                    subtitulo,
                    style: TextStyle(fontSize: 11, color: context.appTextSecondary),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Text(
              _currencyFormat.format(valor),
              style: tabularStyle(
                TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 13.5,
                  color: valor > 0 ? color : context.appTextSecondary,
                ),
              ),
            ),
            if (onTap != null) ...[
              const SizedBox(width: 4),
              Icon(Icons.chevron_right_rounded, size: 16, color: context.appTextSecondary),
            ],
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final movsFiltradas = _filtrarPorPeriodo(_movimentacoes);
    final breakdown = StockPurchaseFinanceService.summarizeExpensesAndInstallments(
      movimentacoesPeriodo: movsFiltradas,
      todasMovimentacoes: _movimentacoes,
    );
    final comprasNaoLancadas = StockPurchaseFinanceService.findUnregisteredStockPurchases(
      filamentos: _filamentos,
      insumos: _insumos,
      impressoras: _impressoras,
      movimentacoes: _movimentacoes,
    );
    final allVendas = _vendasPorId.values.toList();
    final provisionsAll = FinanceAnalyticsService.computeProvisions(
      vendas: allVendas,
      movimentacoes: _movimentacoes,
      avarias: _avarias,
      impressoras: _impressoras,
    );
    final provisionsCaixinhas = FinanceAnalyticsService.computeProvisions(
      vendas: allVendas,
      movimentacoes: _movimentacoes,
      avarias: _avarias,
      impressoras: _impressoras,
      since: _sinceForCaixinhas(),
    );
    final receivables = FinanceAnalyticsService.computeAccountsReceivable(allVendas);
    final realPayback = FinanceAnalyticsService.computeRealPayback(
      vendas: allVendas,
      movimentacoes: _movimentacoes,
      avarias: _avarias,
      filamentos: _filamentos,
      insumos: _insumos,
      impressoras: _impressoras,
    );

    final movsEfetivadasPeriodo = movsFiltradas.where((m) => !_isMovPendente(m)).toList();
    double totalEntradasPeriodo = 0.0;
    double totalSaidasPeriodo = 0.0;
    for (final m in movsEfetivadasPeriodo) {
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

    final invConsumiveis = allPaybacks
        .where((p) => p.categoria != 'IMPRESSORA')
        .fold<double>(0.0, (s, p) => s + p.investido);
    final recConsumiveis = allPaybacks
        .where((p) => p.categoria != 'IMPRESSORA')
        .fold<double>(0.0, (s, p) => s + p.recuperado);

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
              lista: movsEfetivadasPeriodo,
              totalEntradas: totalEntradasPeriodo,
              totalSaidas: totalSaidasPeriodo,
              investimentoMaquinas: investimentoMaquinas,
              totalEntradasHistorico: realPayback.resultadoOperacionalLiquido,
              provisions: provisionsAll,
              breakdown: breakdown,
            ),
          ),
          IconButton(
            key: const Key('btn_finance_export_csv'),
            tooltip: 'Exportar extrato .CSV',
            icon: const Icon(Icons.download_rounded),
            onPressed: () => _exportarCsv(
              movsEfetivadasPeriodo,
              totalEntradas: totalEntradasPeriodo,
              totalSaidas: totalSaidasPeriodo,
              provisions: provisionsAll,
              breakdown: breakdown,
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
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 1120),
                      child: Container(
                        padding: const EdgeInsets.all(4),
                        decoration: BoxDecoration(
                          color: context.appSurfaceAlt,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: context.appBorder),
                        ),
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
                            const SizedBox(width: 4),
                            Expanded(
                              child: _SectionTabChip(
                                key: const Key('tab_finance_caixinhas'),
                                label: 'Caixinhas',
                                icon: Icons.savings_outlined,
                                selected: _selectedSection == 1,
                                onTap: () => setState(() => _selectedSection = 1),
                              ),
                            ),
                            const SizedBox(width: 4),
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
                    ),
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
                          provisions: provisionsAll,
                          receivables: receivables,
                          breakdown: breakdown,
                          comprasNaoLancadas: comprasNaoLancadas,
                        )
                      : _selectedSection == 1
                          ? _buildCaixinhasView(provisionsCaixinhas)
                          : _buildPaybackView(
                              filteredPaybacks: filteredPaybacks,
                              investimentoTotal: investimentoTotalGeral,
                              recuperadoTotal: recuperadoTotalGeral,
                              paybackGeralPercent: paybackGeralPercent,
                              investimentoMaquinas: investimentoMaquinas,
                              retornoMaquinas: realPayback.resultadoOperacionalLiquido,
                              invConsumiveis: invConsumiveis,
                              recConsumiveis: recConsumiveis,
                            ),
                ),
              ],
            ),
    );
  }

  String _labelDiaAgrupado(DateTime? dt) {
    if (dt == null) return 'Sem data';
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final day = DateTime(dt.year, dt.month, dt.day);
    final diff = today.difference(day).inDays;
    if (diff == 0) return 'Hoje • ${DateFormat('dd/MM').format(dt)}';
    if (diff == 1) return 'Ontem • ${DateFormat('dd/MM').format(dt)}';
    return DateFormat('dd/MM/yyyy').format(dt);
  }

  List<Map<String, dynamic>> _filtrarExtrato(List<Map<String, dynamic>> base) {
    final q = _buscaExtrato.trim().toLowerCase();
    final source = _extratoFiltro == 'PENDENTES' ? _movimentacoes : base;
    final filtered = source.where((m) {
      final isEntrada = m['tipo'] == 'ENTRADA';
      final cat = (m['categoria'] ?? 'OUTROS').toString().toUpperCase();
      final isPendente = _isMovPendente(m);

      if (_extratoFiltro == 'PENDENTES') {
        if (!isPendente) return false;
        if (_filtroPendentesTipo == 'RECEBER' && !isEntrada) return false;
        if (_filtroPendentesTipo == 'PAGAR' && isEntrada) return false;
      } else {
        // Lançamentos pendentes ainda não entraram no caixa; ficam dedicados em Pendentes
        if (isPendente) return false;
        if (_extratoFiltro == 'ENTRADAS' && !isEntrada) return false;
        if (_extratoFiltro == 'SAIDAS' && isEntrada) return false;
        if (_extratoFiltro != 'TODOS' &&
            _extratoFiltro != 'ENTRADAS' &&
            _extratoFiltro != 'SAIDAS') {
          if (_extratoFiltro == 'VENDA') {
            if (cat != 'VENDA' && cat != 'VENDA_INSUMO') return false;
          } else if (cat != _extratoFiltro) {
            return false;
          }
        }
      }

      if (q.isEmpty) return true;
      final desc = (m['descricao'] ?? '').toString().toLowerCase();
      final venda = _resolverVendaVinculada(m);
      final item = venda != null ? OrderWorkflowService.extractTituloItem(venda).toLowerCase() : '';
      final clienteNome = (_extrairNomeClienteMov(m, venda) ?? '').toLowerCase();
      final catLabel = _metaCategoria(cat).$1.toLowerCase();
      return desc.contains(q) || item.contains(q) || clienteNome.contains(q) || catLabel.contains(q);
    }).toList();

    if (_extratoFiltro == 'PENDENTES') {
      filtered.sort((a, b) {
        final da = DateTime.tryParse((a['dataMovimentacao'] ?? '').toString()) ?? DateTime(2099);
        final db = DateTime.tryParse((b['dataMovimentacao'] ?? '').toString()) ?? DateTime(2099);
        return da.compareTo(db);
      });
    }
    return filtered;
  }

  Widget _buildCaixaView({
    required List<Map<String, dynamic>> movsFiltradas,
    required double totalEntradas,
    required double totalSaidas,
    required double saldo,
    required double totalEntradasHistorico,
    required double investimentoMaquinas,
    required double paybackMaquinasPercent,
    required FinanceProvisionsSummary provisions,
    required ({double totalAReceber, List<Map<String, dynamic>> vendasEmAberto}) receivables,
    required FinanceExpenseBreakdown breakdown,
    required List<UnregisteredStockPurchase> comprasNaoLancadas,
  }) {
    const periodos = [
      ('7D', '7 dias'),
      ('30D', '30 dias'),
      ('MES', 'Este mês'),
      ('TUDO', 'Tudo'),
    ];
    const filtrosExtrato = [
      ('TODOS', 'Todos'),
      ('PENDENTES', 'Pendentes'),
      ('ENTRADAS', 'Entradas'),
      ('SAIDAS', 'Saídas'),
      ('VENDA', 'Vendas'),
      ('FILAMENTO', 'Filamentos'),
      ('INSUMO', 'Insumos'),
      ('IMPRESSORA', 'Impressoras'),
      ('MANUTENCAO', 'Manutenção'),
      ('CALIBRACAO', 'Calibração'),
      ('ENERGIA', 'Energia'),
      ('USO_PROPRIO', 'Uso Próprio'),
      ('PRESENTE', 'Presente'),
    ];
    final monthlySeries = _buildMonthlySeries();
    final categorySlices = _buildCategorySlices(movsFiltradas);
    final extratoLista = _filtrarExtrato(movsFiltradas);
    final pendentesTodas = _movimentacoes.where(_isMovPendente).toList();
    final pendentesEntrada = pendentesTodas.where((m) => m['tipo'] == 'ENTRADA').toList();
    final totalMovsPendentesEntrada = pendentesEntrada.fold<double>(
      0.0,
      (s, m) => s + ((m['valor'] as num?)?.toDouble() ?? 0.0),
    );
    final totalAReceberGeral = receivables.totalAReceber + totalMovsPendentesEntrada;
    final qtdAReceberGeral = receivables.vendasEmAberto.length + pendentesEntrada.length;
    final margemPct = totalEntradas > 0 ? ((saldo / totalEntradas) * 100.0) : 0.0;

    return LayoutBuilder(
      builder: (context, constraints) {
        final isWide = constraints.maxWidth >= 840;
        final hPad = isWide
            ? ((constraints.maxWidth - 1120).clamp(32.0, double.infinity) / 2)
            : 16.0;

        String? ultimoDiaHeader;
        final extratoWidgets = <Widget>[];
        for (final m in extratoLista) {
          final dt = DateTime.tryParse((m['dataMovimentacao'] ?? '').toString());
          final diaHeader = _labelDiaAgrupado(dt);
          if (diaHeader != ultimoDiaHeader) {
            ultimoDiaHeader = diaHeader;
            extratoWidgets.add(
              Padding(
                padding: EdgeInsets.fromLTRB(4, extratoWidgets.isEmpty ? 2 : 10, 4, 6),
                child: Text(
                  diaHeader.toUpperCase(),
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.6,
                    color: context.appTextSecondary,
                  ),
                ),
              ),
            );
          }

          final isEntrada = m['tipo'] == 'ENTRADA';
          final isPendente = _isMovPendente(m);
          final val = (m['valor'] as num?)?.toDouble() ?? 0.0;
          final dtStr = dt != null ? DateFormat('HH:mm').format(dt) : '';
          final vendaVinculada = _resolverVendaVinculada(m);
          final clienteNome = _extrairNomeClienteMov(m, vendaVinculada);
          final tituloItemVendido = vendaVinculada != null
              ? OrderWorkflowService.extractTituloItem(vendaVinculada)
              : null;
          final catMeta = _metaCategoria((m['categoria'] ?? 'OUTROS').toString());

          extratoWidgets.add(
            Card(
              margin: const EdgeInsets.only(bottom: 8),
              shape: isPendente
                  ? RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                      side: BorderSide(color: context.appTintBorder(AppColors.warningDark)),
                    )
                  : null,
              child: ListTile(
                key: Key('tile_mov_${m['id']}'),
                onTap: () => _mostrarDetalhesMovimentacao(m),
                leading: CircleAvatar(
                  backgroundColor: context.appTint(
                    isPendente
                        ? AppColors.warningDark
                        : (isEntrada ? AppColors.success : catMeta.$2),
                  ),
                  child: Icon(
                    isPendente
                        ? Icons.schedule_rounded
                        : (isEntrada ? Icons.arrow_upward_rounded : Icons.arrow_downward_rounded),
                    color: isPendente
                        ? AppColors.warningDark
                        : (isEntrada ? AppColors.success : catMeta.$2),
                  ),
                ),
                title: Text(
                  m['descricao'] ?? '',
                  style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (tituloItemVendido != null)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 4),
                          child: Text(
                            'Item: $tituloItemVendido',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: context.appPrimary,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      if (clienteNome != null && (vendaVinculada == null || isPendente))
                        Padding(
                          padding: const EdgeInsets.only(bottom: 4),
                          child: Row(
                            children: [
                              Icon(Icons.person_outline_rounded, size: 13, color: context.appTextSecondary),
                              const SizedBox(width: 4),
                              Expanded(
                                child: Text(
                                  'Cliente: $clienteNome',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: context.appTextPrimary,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ],
                          ),
                        ),
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          AppStatusBadge(label: catMeta.$1, color: catMeta.$2, compact: true),
                          if (isPendente)
                            AppStatusBadge(
                              label: isEntrada ? 'PENDENTE' : 'A PAGAR',
                              color: isEntrada ? AppColors.warningDark : AppColors.primary,
                              icon: isEntrada
                                  ? Icons.hourglass_bottom_rounded
                                  : Icons.event_repeat_rounded,
                              compact: true,
                            ),
                          Text(
                            isPendente
                                ? (isEntrada
                                    ? 'Aguardando pag.${dtStr.isNotEmpty ? " • $dtStr" : ""}'
                                    : 'Parcela / Venc.${dt != null ? " • ${DateFormat('dd/MM/yyyy').format(dt)}" : ""}')
                                : '${m['status'] ?? 'PAGO'}${dtStr.isNotEmpty ? " • $dtStr" : ""}',
                            style: TextStyle(fontSize: 11.5, color: context.appTextSecondary),
                          ),
                        ],
                      ),
                      if (isPendente) ...[
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          children: [
                            if (isEntrada) ...[
                              FilledButton.tonalIcon(
                                key: Key('btn_pagar_mov_${m['id']}'),
                                onPressed: () => _confirmarPagamentoMovimentacao(m),
                                icon: const Icon(Icons.check_circle_outline_rounded, size: 15),
                                label: const Text(
                                  'Cliente Pagou',
                                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                                ),
                                style: FilledButton.styleFrom(
                                  visualDensity: VisualDensity.compact,
                                  backgroundColor:
                                      context.appTint(AppColors.success, lightAlpha: 0.16, darkAlpha: 0.25),
                                  foregroundColor: AppColors.successDark,
                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                ),
                              ),
                              OutlinedButton.icon(
                                onPressed: () => _cobrarMovimentacaoPendenteWhatsApp(m),
                                icon: const Icon(Icons.chat_outlined, size: 14, color: AppColors.successDark),
                                label: const Text('Cobrar', style: TextStyle(fontSize: 11.5)),
                                style: OutlinedButton.styleFrom(
                                  visualDensity: VisualDensity.compact,
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                ),
                              ),
                            ] else
                              FilledButton.tonalIcon(
                                key: Key('btn_pagar_mov_${m['id']}'),
                                onPressed: () => _confirmarPagamentoMovimentacao(m),
                                icon: const Icon(Icons.payments_outlined, size: 15),
                                label: const Text(
                                  'Paguei Parcela',
                                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                                ),
                                style: FilledButton.styleFrom(
                                  visualDensity: VisualDensity.compact,
                                  backgroundColor:
                                      context.appTint(AppColors.primary, lightAlpha: 0.14, darkAlpha: 0.25),
                                  foregroundColor: context.appPrimary,
                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                ),
                              ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      '${isEntrada ? "+" : "-"} ${_currencyFormat.format(val)}',
                      style: tabularStyle(
                        TextStyle(
                          fontWeight: FontWeight.w800,
                          color: isPendente
                              ? AppColors.warningDark
                              : (isEntrada ? AppColors.success : AppColors.danger),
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
                          case 'pagar':
                            _confirmarPagamentoMovimentacao(m);
                            break;
                          case 'cobrar_whatsapp':
                            _cobrarMovimentacaoPendenteWhatsApp(m);
                            break;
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
                                publishInteractiveLink: false,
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
                        if (isPendente) ...[
                          PopupMenuItem(
                            key: Key('menu_pagar_mov_${m['id']}'),
                            value: 'pagar',
                            child: ListTile(
                              dense: true,
                              contentPadding: EdgeInsets.zero,
                              leading: Icon(
                                isEntrada ? Icons.check_circle_rounded : Icons.payments_rounded,
                                size: 20,
                                color: isEntrada ? AppColors.success : AppColors.primary,
                              ),
                              title: Text(
                                isEntrada
                                    ? 'Cliente pagou (Confirmar)'
                                    : 'Confirmar pagamento (Paguei)',
                                style: TextStyle(
                                  color: isEntrada ? AppColors.successDark : AppColors.primary,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ),
                          if (isEntrada)
                            const PopupMenuItem(
                              value: 'cobrar_whatsapp',
                              child: ListTile(
                                dense: true,
                                contentPadding: EdgeInsets.zero,
                                leading: Icon(Icons.chat_outlined, size: 20, color: AppColors.successDark),
                                title: Text('Cobrar no WhatsApp'),
                              ),
                            ),
                          const PopupMenuDivider(),
                        ],
                        PopupMenuItem(
                          value: 'detalhes',
                          child: ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            leading: const Icon(Icons.visibility_outlined, size: 20),
                            title: Text(
                              vendaVinculada != null ? 'Ver item vendido' : 'Ver detalhes',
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
            ),
          );
        }

        return ListView(
          padding: EdgeInsets.fromLTRB(hPad, 14, hPad, 96),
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

            // HERO CARD FINANCEIRO DO PERÍODO
            Container(
              key: const Key('card_finance_hero'),
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                gradient: AppColors.brandGradient,
                borderRadius: BorderRadius.circular(18),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'SALDO EM CAIXA • ${_labelPeriodoAtual().toUpperCase()}',
                        style: const TextStyle(
                          color: Color(0xFF94A3B8),
                          fontSize: 10.5,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.9,
                        ),
                      ),
                      AppStatusBadge(
                        label: 'Margem ${margemPct.toStringAsFixed(0)}%',
                        color: margemPct >= 0 ? AppColors.success : AppColors.danger,
                        compact: true,
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    _currencyFormat.format(saldo),
                    style: tabularStyle(
                      TextStyle(
                        color: saldo >= 0 ? Colors.white : const Color(0xFFFCA5A5),
                        fontSize: 28,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      if (breakdown.investimentosMaquinas > 0)
                        AppStatusBadge(
                          label:
                              'Resultado operacional: ${_currencyFormat.format(breakdown.resultadoOperacional)}',
                          color: breakdown.resultadoOperacional >= 0
                              ? AppColors.success
                              : AppColors.danger,
                          icon: Icons.insights_rounded,
                          compact: true,
                        ),
                      if (provisions.ticketMedio > 0)
                        AppStatusBadge(
                          label: 'Ticket médio: ${_currencyFormat.format(provisions.ticketMedio)}',
                          color: AppColors.cyanBright,
                          compact: true,
                        ),
                      if (provisions.horasMaquinaFaturadas > 0)
                        AppStatusBadge(
                          label: 'Lucro/h: ${_currencyFormat.format(provisions.lucroPorHora)}/h',
                          color: AppColors.success,
                          compact: true,
                        ),
                      if (totalAReceberGeral > 0)
                        InkWell(
                          onTap: () => setState(() {
                            if (receivables.vendasEmAberto.isNotEmpty) {
                              _mostrarAReceber = !_mostrarAReceber;
                            }
                            if (pendentesEntrada.isNotEmpty) {
                              _extratoFiltro = 'PENDENTES';
                              _filtroPendentesTipo = 'RECEBER';
                            } else if (pendentesTodas.isNotEmpty) {
                              _extratoFiltro = 'PENDENTES';
                              _filtroPendentesTipo = 'TODOS';
                            }
                          }),
                          borderRadius: BorderRadius.circular(999),
                          child: AppStatusBadge(
                            label:
                                'A receber: ${_currencyFormat.format(totalAReceberGeral)} ($qtdAReceberGeral)',
                            color: AppColors.warning,
                            icon: Icons.schedule_rounded,
                            compact: true,
                          ),
                        ),
                      if (breakdown.totalAPagar > 0)
                        InkWell(
                          onTap: () => setState(() {
                            _extratoFiltro = 'PENDENTES';
                            _filtroPendentesTipo = 'PAGAR';
                          }),
                          borderRadius: BorderRadius.circular(999),
                          child: AppStatusBadge(
                            label:
                                'A pagar: ${_currencyFormat.format(breakdown.totalAPagar)} (${breakdown.quantidadeAPagar})',
                            color: const Color(0xFF93C5FD),
                            icon: Icons.event_repeat_rounded,
                            compact: true,
                          ),
                        ),
                    ],
                  ),
                ],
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
                    icon: Icons.south_west_rounded,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _FinanceSummaryCard(
                    title: 'Saídas / Perdas',
                    value: _currencyFormat.format(totalSaidas),
                    color: AppColors.danger,
                    icon: Icons.north_east_rounded,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _FinanceSummaryCard(
                    title: 'A Receber',
                    value: _currencyFormat.format(totalAReceberGeral),
                    color: totalAReceberGeral > 0 ? AppColors.warningDark : context.appTextSecondary,
                    icon: Icons.hourglass_bottom_rounded,
                    onTap: (receivables.vendasEmAberto.isNotEmpty || pendentesTodas.isNotEmpty)
                        ? () => setState(() {
                              if (receivables.vendasEmAberto.isNotEmpty) {
                                _mostrarAReceber = !_mostrarAReceber;
                              }
                              if (pendentesEntrada.isNotEmpty) {
                                _extratoFiltro = 'PENDENTES';
                                _filtroPendentesTipo = 'RECEBER';
                              } else if (pendentesTodas.isNotEmpty) {
                                _extratoFiltro = 'PENDENTES';
                                _filtroPendentesTipo = 'TODOS';
                              }
                            })
                        : null,
                  ),
                ),
              ],
            ),

            // CONTAS A RECEBER (pedidos aprovados ainda não quitados)
            if (receivables.vendasEmAberto.isNotEmpty) ...[
              const SizedBox(height: 12),
              Card(
                key: const Key('card_contas_a_receber'),
                margin: EdgeInsets.zero,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                  side: BorderSide(color: context.appTintBorder(AppColors.warningDark)),
                ),
                child: Column(
                  children: [
                    ListTile(
                      onTap: () => setState(() => _mostrarAReceber = !_mostrarAReceber),
                      leading: CircleAvatar(
                        backgroundColor: context.appTint(AppColors.warningDark),
                        child: const Icon(Icons.payments_outlined, color: AppColors.warningDark, size: 20),
                      ),
                      title: Text(
                        'Contas a Receber (${receivables.vendasEmAberto.length} pedido(s))',
                        style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
                      ),
                      subtitle: Text(
                        'Total pendente de pedidos aprovados: ${_currencyFormat.format(receivables.totalAReceber)}',
                        style: TextStyle(fontSize: 12, color: context.appTextSecondary),
                      ),
                      trailing: Icon(
                        _mostrarAReceber ? Icons.expand_less_rounded : Icons.expand_more_rounded,
                      ),
                    ),
                    if (_mostrarAReceber) ...[
                      Divider(height: 1, color: context.appBorder),
                      ...receivables.vendasEmAberto.map((v) {
                        final cli = _resolverClienteDaVenda(v);
                        final rest = OrderWorkflowService.valorRestante(v);
                        final jaPago = OrderWorkflowService.valorJaPago(v);
                        final cod = (v['codigoOrcamento'] ?? 'ORC').toString();
                        final item = OrderWorkflowService.extractTituloItem(v);
                        return Padding(
                          padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      '$cod • $item',
                                      style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                    Text(
                                      '${cli?['nome'] ?? 'Cliente Avulso'}'
                                      '${jaPago > 0 ? " • Sinal pago: ${_currencyFormat.format(jaPago)}" : ""}',
                                      style: TextStyle(fontSize: 11.5, color: context.appTextSecondary),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                _currencyFormat.format(rest),
                                style: tabularStyle(
                                  const TextStyle(
                                    fontWeight: FontWeight.w800,
                                    color: AppColors.warningDark,
                                    fontSize: 13.5,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              IconButton(
                                tooltip: 'Cobrar no WhatsApp',
                                visualDensity: VisualDensity.compact,
                                icon: const Icon(Icons.chat_rounded, size: 18, color: AppColors.successDark),
                                onPressed: () => _cobrarRecebivelWhatsApp(v),
                              ),
                              FilledButton.tonal(
                                key: Key('btn_quitar_recebivel_${v['id']}'),
                                onPressed: () => _quitarRecebivelDireto(v),
                                style: FilledButton.styleFrom(
                                  visualDensity: VisualDensity.compact,
                                  backgroundColor: context.appTint(AppColors.success, lightAlpha: 0.16, darkAlpha: 0.25),
                                  foregroundColor: AppColors.successDark,
                                ),
                                child: const Text('Quitar'),
                              ),
                            ],
                          ),
                        );
                      }),
                    ],
                  ],
                ),
              ),
            ],
            const SizedBox(height: 12),

            // Banner Payback / ROI das Impressoras + Atalho Caixinhas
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
            Builder(
              builder: (_) {
                final donutFilter = Wrap(
                  spacing: 6,
                  children: [
                    for (final mode in const [('TODOS', 'Tudo'), ('SAIDAS', 'Só Saídas'), ('ENTRADAS', 'Só Entradas')])
                      ChoiceChip(
                        key: Key('chip_donut_${mode.$1}'),
                        label: Text(mode.$2),
                        selected: _donutMode == mode.$1,
                        visualDensity: VisualDensity.compact,
                        onSelected: (_) => setState(() => _donutMode = mode.$1),
                        selectedColor: AppColors.primary,
                        labelStyle: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: _donutMode == mode.$1 ? Colors.white : context.appTextPrimary,
                        ),
                      ),
                  ],
                );
                final donutSubtitle = _donutMode == 'SAIDAS'
                    ? 'Apenas saídas e custos no período'
                    : _donutMode == 'ENTRADAS'
                        ? 'Apenas entradas no período'
                        : 'Volume movimentado no período';

                if (isWide) {
                  return Row(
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
                          subtitle: donutSubtitle,
                          slices: categorySlices,
                          currencyFormat: _currencyFormat,
                          filterBar: donutFilter,
                        ),
                      ),
                    ],
                  );
                }
                return Column(
                  children: [
                    MonthlyCashFlowChartCard(
                      points: monthlySeries,
                      currencyFormat: _currencyFormat,
                    ),
                    const SizedBox(height: 12),
                    CategoryDonutChartCard(
                      title: 'Distribuição por Categoria',
                      subtitle: donutSubtitle,
                      slices: categorySlices,
                      currencyFormat: _currencyFormat,
                      filterBar: donutFilter,
                    ),
                  ],
                );
              },
            ),
            // DETALHAMENTO DE GASTOS & INVESTIMENTOS DO PERÍODO
            if (totalEntradas > 0 || totalSaidas > 0 || breakdown.totalAPagar > 0) ...[
              const SizedBox(height: 14),
              Card(
                key: const Key('card_detalhamento_gastos'),
                margin: EdgeInsets.zero,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                  side: BorderSide(color: context.appBorder),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(Icons.pie_chart_outline_rounded, size: 18, color: context.appPrimary),
                          const SizedBox(width: 8),
                          const Expanded(
                            child: Text(
                              'Detalhamento de Gastos & Investimentos',
                              style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
                            ),
                          ),
                          Text(
                            _labelPeriodoAtual(),
                            style: TextStyle(fontSize: 11, color: context.appTextSecondary),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Toque em qualquer linha para filtrar o extrato abaixo. Compras parceladas entram só com a parcela de cada mês.',
                        style: TextStyle(fontSize: 11.5, color: context.appTextSecondary),
                      ),
                      const SizedBox(height: 8),
                      _buildDetalhamentoGastoRow(
                        icon: Icons.palette_outlined,
                        color: AppColors.primary,
                        titulo: 'Filamentos (Estoque)',
                        subtitulo: 'Compras e parcelas pagas de rolos/carretéis',
                        valor: breakdown.gastosFilamentos,
                        onTap: () => setState(() => _extratoFiltro = 'FILAMENTO'),
                      ),
                      _buildDetalhamentoGastoRow(
                        icon: Icons.extension_outlined,
                        color: AppColors.warningDark,
                        titulo: 'Insumos (Estoque)',
                        subtitulo: 'Chaveiros, ímãs, embalagens e acessórios',
                        valor: breakdown.gastosInsumos,
                        onTap: () => setState(() => _extratoFiltro = 'INSUMO'),
                      ),
                      _buildDetalhamentoGastoRow(
                        icon: Icons.bolt_rounded,
                        color: AppColors.danger,
                        titulo: 'Despesas Operacionais',
                        subtitulo: 'Energia, manutenção, calibração, avarias e outros',
                        valor: breakdown.despesasOperacionais,
                        onTap: () => setState(() => _extratoFiltro = 'SAIDAS'),
                      ),
                      _buildDetalhamentoGastoRow(
                        icon: Icons.print_rounded,
                        color: AppColors.purple,
                        titulo: 'Investimentos (Impressoras / CAPEX)',
                        subtitulo: 'Separado do operacional para não mascarar o lucro das vendas',
                        valor: breakdown.investimentosMaquinas,
                        onTap: () => setState(() => _extratoFiltro = 'IMPRESSORA'),
                      ),
                      Divider(height: 16, color: context.appBorder),
                      Wrap(
                        spacing: 12,
                        runSpacing: 8,
                        alignment: WrapAlignment.spaceBetween,
                        children: [
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Resultado Operacional (sem máquinas)',
                                style: TextStyle(fontSize: 11, color: context.appTextSecondary),
                              ),
                              Text(
                                _currencyFormat.format(breakdown.resultadoOperacional),
                                style: tabularStyle(
                                  TextStyle(
                                    fontWeight: FontWeight.w900,
                                    fontSize: 14,
                                    color: breakdown.resultadoOperacional >= 0
                                        ? AppColors.successDark
                                        : AppColors.danger,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Saldo Geral do Caixa (com máquinas)',
                                style: TextStyle(fontSize: 11, color: context.appTextSecondary),
                              ),
                              Text(
                                _currencyFormat.format(breakdown.saldoGeralCaixa),
                                style: tabularStyle(
                                  TextStyle(
                                    fontWeight: FontWeight.w900,
                                    fontSize: 14,
                                    color: breakdown.saldoGeralCaixa >= 0
                                        ? context.appTextPrimary
                                        : AppColors.danger,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          if (breakdown.totalAPagar > 0)
                            InkWell(
                              onTap: () => setState(() {
                                _extratoFiltro = 'PENDENTES';
                                _filtroPendentesTipo = 'PAGAR';
                              }),
                              borderRadius: BorderRadius.circular(8),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'A Pagar (${breakdown.quantidadeAPagar} parcela(s))',
                                    style: TextStyle(fontSize: 11, color: context.appPrimary),
                                  ),
                                  Text(
                                    _currencyFormat.format(breakdown.totalAPagar),
                                    style: tabularStyle(
                                      TextStyle(
                                        fontWeight: FontWeight.w900,
                                        fontSize: 14,
                                        color: context.appPrimary,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ],

            // BANNER: SINCRONIZAR COMPRAS JÁ CADASTRADAS NO ESTOQUE SEM LANÇAMENTO NO FINANCEIRO
            if (comprasNaoLancadas.isNotEmpty) ...[
              const SizedBox(height: 12),
              Card(
                key: const Key('card_sync_compras_estoque'),
                margin: EdgeInsets.zero,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                  side: BorderSide(color: context.appTintBorder(AppColors.info)),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      CircleAvatar(
                        backgroundColor: context.appTint(AppColors.info),
                        child: const Icon(Icons.sync_alt_rounded, color: AppColors.info, size: 20),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${comprasNaoLancadas.length} compra(s) do Estoque fora do Financeiro',
                              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              'Total não lançado: ${_currencyFormat.format(comprasNaoLancadas.fold<double>(0.0, (s, c) => s + c.valorTotal))}. '
                              'Você pode importar com data e parcelamento mensal (sem duplicar).',
                              style: TextStyle(fontSize: 12, color: context.appTextSecondary),
                            ),
                            const SizedBox(height: 10),
                            FilledButton.tonalIcon(
                              key: const Key('btn_abrir_sync_estoque_financeiro'),
                              onPressed: () => _abrirModalSincronizarComprasEstoque(comprasNaoLancadas),
                              icon: const Icon(Icons.playlist_add_check_rounded, size: 17),
                              label: const Text('Lançar no Financeiro'),
                              style: FilledButton.styleFrom(
                                visualDensity: VisualDensity.compact,
                                backgroundColor:
                                    context.appTint(AppColors.info, lightAlpha: 0.16, darkAlpha: 0.28),
                                foregroundColor: AppColors.info,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],

            // PARCELAS FUTURAS POR MÊS (A PAGAR)
            if (breakdown.compromissosPorMes.isNotEmpty) ...[
              const SizedBox(height: 12),
              Card(
                key: const Key('card_parcelas_futuras_mes'),
                margin: EdgeInsets.zero,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                  side: BorderSide(color: context.appTintBorder(AppColors.primary)),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(Icons.calendar_month_rounded, size: 18, color: context.appPrimary),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Parcelas Futuras por Mês (${breakdown.quantidadeAPagar})',
                              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
                            ),
                          ),
                          TextButton(
                            onPressed: () => setState(() {
                              _extratoFiltro = 'PENDENTES';
                              _filtroPendentesTipo = 'PAGAR';
                            }),
                            style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
                            child: const Text('Ver parcelas →', style: TextStyle(fontSize: 12)),
                          ),
                        ],
                      ),
                      Text(
                        'Total comprometido nos próximos meses: ${_currencyFormat.format(breakdown.totalAPagar)} (não descontado do caixa de hoje).',
                        style: TextStyle(fontSize: 11.5, color: context.appTextSecondary),
                      ),
                      const SizedBox(height: 8),
                      ...breakdown.compromissosPorMes.map((m) {
                        final partes = <String>[];
                        if (m.filamentos > 0) {
                          partes.add('Filamentos ${_currencyFormat.format(m.filamentos)}');
                        }
                        if (m.insumos > 0) {
                          partes.add('Insumos ${_currencyFormat.format(m.insumos)}');
                        }
                        if (m.impressoras > 0) {
                          partes.add('Impressoras ${_currencyFormat.format(m.impressoras)}');
                        }
                        if (m.outros > 0) {
                          partes.add('Outros ${_currencyFormat.format(m.outros)}');
                        }
                        return Padding(
                          padding: const EdgeInsets.symmetric(vertical: 5),
                          child: Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                                decoration: BoxDecoration(
                                  color: context.appTint(AppColors.primary, lightAlpha: 0.12, darkAlpha: 0.24),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Text(
                                  m.label,
                                  style: TextStyle(
                                    fontWeight: FontWeight.w800,
                                    fontSize: 12,
                                    color: context.appPrimary,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  '${m.quantidadeParcelas} parcela(s)${partes.isNotEmpty ? " • ${partes.join(' • ')}" : ""}',
                                  style: TextStyle(fontSize: 12, color: context.appTextSecondary),
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                _currencyFormat.format(m.total),
                                style: tabularStyle(
                                  const TextStyle(
                                    fontWeight: FontWeight.w800,
                                    fontSize: 13.5,
                                    color: AppColors.danger,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        );
                      }),
                    ],
                  ),
                ),
              ),
            ],
            const SizedBox(height: 18),

            AppSectionHeader(
              icon: Icons.receipt_long_rounded,
              iconColor: AppColors.primary,
              title: 'Extrato do Caixa (${extratoLista.length})',
              subtitle: 'Toque em um lançamento para ver o item vendido ou abra o menu ⋮',
            ),
            const SizedBox(height: 10),

            // Busca e filtros rápidos do Extrato
            TextField(
              key: const Key('input_busca_extrato'),
              controller: _buscaExtratoCtrl,
              decoration: InputDecoration(
                hintText: 'Buscar por descrição, cliente, item ou categoria...',
                prefixIcon: const Icon(Icons.search_rounded, size: 20),
                isDense: true,
                suffixIcon: _buscaExtrato.isNotEmpty
                    ? IconButton(
                        icon: const Icon(Icons.clear_rounded, size: 18),
                        onPressed: () {
                          _buscaExtratoCtrl.clear();
                          setState(() => _buscaExtrato = '');
                        },
                      )
                    : null,
              ),
              onChanged: (v) => setState(() => _buscaExtrato = v),
            ),
            const SizedBox(height: 8),
            SizedBox(
              height: 38,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: filtrosExtrato.length,
                separatorBuilder: (_, _) => const SizedBox(width: 6),
                itemBuilder: (ctx, i) {
                  final f = filtrosExtrato[i];
                  final sel = _extratoFiltro == f.$1;
                  final isPendChip = f.$1 == 'PENDENTES';
                  final chipLabel = (isPendChip && pendentesTodas.isNotEmpty)
                      ? 'Pendentes (${pendentesTodas.length})'
                      : f.$2;
                  return ChoiceChip(
                    key: Key('chip_extrato_${f.$1}'),
                    label: Text(chipLabel),
                    selected: sel,
                    visualDensity: VisualDensity.compact,
                    onSelected: (_) => setState(() {
                      _extratoFiltro = f.$1;
                      if (f.$1 == 'PENDENTES') {
                        _filtroPendentesTipo = 'TODOS';
                      }
                    }),
                    selectedColor: isPendChip ? AppColors.warningDark : AppColors.primary,
                    side: (isPendChip && pendentesTodas.isNotEmpty && !sel)
                        ? BorderSide(color: context.appTintBorder(AppColors.warningDark))
                        : null,
                    labelStyle: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: sel
                          ? Colors.white
                          : (isPendChip && pendentesTodas.isNotEmpty
                              ? AppColors.warningDark
                              : context.appTextPrimary),
                    ),
                  );
                },
              ),
            ),
            if (_extratoFiltro == 'PENDENTES' && pendentesTodas.isNotEmpty) ...[
              const SizedBox(height: 10),
              Container(
                key: const Key('banner_pendentes_pagamento'),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: context.appTint(AppColors.warningDark, lightAlpha: 0.08, darkAlpha: 0.16),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: context.appTintBorder(AppColors.warningDark)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(Icons.hourglass_bottom_rounded, size: 18, color: AppColors.warningDark),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Pendentes (${extratoLista.length})',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 13,
                                  color: AppColors.warningDark,
                                ),
                              ),
                              Text(
                                'Ainda não entram no Saldo em Caixa. Confirme com "Cliente Pagou" (a receber) ou "Paguei Parcela" (a pagar).',
                                style: TextStyle(fontSize: 11.5, color: context.appTextSecondary),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          _currencyFormat.format(
                            extratoLista.fold<double>(
                              0.0,
                              (s, m) => s + ((m['valor'] as num?)?.toDouble() ?? 0.0),
                            ),
                          ),
                          style: tabularStyle(
                            const TextStyle(
                              fontWeight: FontWeight.w900,
                              fontSize: 13.5,
                              color: AppColors.warningDark,
                            ),
                          ),
                        ),
                      ],
                    ),
                    if ((breakdown.quantidadeAReceberMovs > 0 && breakdown.quantidadeAPagar > 0) ||
                        _filtroPendentesTipo != 'TODOS') ...[
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          ChoiceChip(
                            key: const Key('chip_pendentes_TODOS'),
                            label: Text('Todos (${pendentesTodas.length})'),
                            selected: _filtroPendentesTipo == 'TODOS',
                            visualDensity: VisualDensity.compact,
                            onSelected: (_) => setState(() => _filtroPendentesTipo = 'TODOS'),
                            selectedColor: AppColors.warningDark,
                            labelStyle: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: _filtroPendentesTipo == 'TODOS'
                                  ? Colors.white
                                  : context.appTextPrimary,
                            ),
                          ),
                          ChoiceChip(
                            key: const Key('chip_pendentes_RECEBER'),
                            label: Text(
                              'A Receber (${breakdown.quantidadeAReceberMovs}) • ${_currencyFormat.format(breakdown.totalAReceberMovs)}',
                            ),
                            selected: _filtroPendentesTipo == 'RECEBER',
                            visualDensity: VisualDensity.compact,
                            onSelected: (_) => setState(() => _filtroPendentesTipo = 'RECEBER'),
                            selectedColor: AppColors.success,
                            labelStyle: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: _filtroPendentesTipo == 'RECEBER'
                                  ? Colors.white
                                  : context.appTextPrimary,
                            ),
                          ),
                          ChoiceChip(
                            key: const Key('chip_pendentes_PAGAR'),
                            label: Text(
                              'A Pagar (${breakdown.quantidadeAPagar}) • ${_currencyFormat.format(breakdown.totalAPagar)}',
                            ),
                            selected: _filtroPendentesTipo == 'PAGAR',
                            visualDensity: VisualDensity.compact,
                            onSelected: (_) => setState(() => _filtroPendentesTipo = 'PAGAR'),
                            selectedColor: AppColors.primary,
                            labelStyle: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: _filtroPendentesTipo == 'PAGAR'
                                  ? Colors.white
                                  : context.appTextPrimary,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ],
            const SizedBox(height: 10),

            if (extratoLista.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 20),
                child: AppEmptyState(
                  icon: Icons.account_balance_wallet_outlined,
                  title: 'Nenhuma movimentação encontrada.',
                  subtitle: 'Ajuste o período, filtro ou busca acima, ou registre um novo lançamento.',
                ),
              )
            else
              ...extratoWidgets,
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
      List<({String title, String subtitle, double value})> historico = const [],
      String? actionLabel,
      Key? actionKey,
      VoidCallback? onAction,
    }) {
      final negativo = saldo < -0.009;
      final usoPct = (descontado != null && arrecadado > 0)
          ? ((descontado / arrecadado) * 100.0)
          : (descontado != null && descontado > 0 ? 100.0 : 0.0);
      final barColor = negativo
          ? AppColors.danger
          : (usoPct >= 75.0 ? AppColors.warningDark : AppColors.successDark);
      final statusColor = negativo ? AppColors.danger : AppColors.successDark;

      return Card(
        key: cardKey,
        margin: EdgeInsets.zero,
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
                          style: TextStyle(fontSize: 11.5, color: context.appTextSecondary),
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
              if (descontado != null) ...[
                const SizedBox(height: 10),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      negativo
                          ? 'Acima da reserva (${usoPct.toStringAsFixed(0)}%)'
                          : 'Consumo da caixinha: ${usoPct.clamp(0, 999).toStringAsFixed(0)}%',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: barColor,
                      ),
                    ),
                    Text(
                      negativo ? 'Atenção: revise a %' : 'Saudável',
                      style: TextStyle(fontSize: 11, color: context.appTextSecondary),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: (usoPct / 100.0).clamp(0.0, 1.0),
                    minHeight: 6,
                    backgroundColor: context.appSurfaceAlt,
                    color: barColor,
                  ),
                ),
              ],
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: _ReserveStatTile(
                      label: 'Arrecadado',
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
                      label: 'Saldo atual',
                      value: _currencyFormat.format(saldo),
                      color: statusColor,
                    ),
                  ),
                ],
              ),
              if (historico.isNotEmpty) ...[
                const SizedBox(height: 8),
                Theme(
                  data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
                  child: ExpansionTile(
                    tilePadding: EdgeInsets.zero,
                    childrenPadding: const EdgeInsets.only(bottom: 4),
                    dense: true,
                    title: Text(
                      'Ver ${historico.length} lançamento(s) descontado(s)',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: context.appPrimary,
                      ),
                    ),
                    children: historico
                        .take(8)
                        .map(
                          (h) => Padding(
                            padding: const EdgeInsets.symmetric(vertical: 3),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    '${h.title}${h.subtitle.isNotEmpty ? " • ${h.subtitle}" : ""}',
                                    style: TextStyle(fontSize: 11.5, color: context.appTextSecondary),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  '-${_currencyFormat.format(h.value)}',
                                  style: tabularStyle(
                                    const TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w700,
                                      color: AppColors.danger,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        )
                        .toList(),
                  ),
                ),
              ],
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

    final avariasHist = p.avariasDescontadas.map((a) {
      final dt = DateTime.tryParse((a['dataAvaria'] ?? '').toString());
      return (
        title: (a['itemNome'] ?? a['motivo'] ?? 'Avaria').toString(),
        subtitle: dt != null ? DateFormat('dd/MM').format(dt) : '',
        value: (a['custoEstimadoPerda'] as num?)?.toDouble() ?? 0.0,
      );
    }).toList();

    final manutHist = p.manutencoesDescontadas.map((m) {
      final dt = DateTime.tryParse((m['dataMovimentacao'] ?? '').toString());
      final catLabel = _metaCategoria((m['categoria'] ?? 'MANUTENCAO').toString()).$1;
      return (
        title: (m['descricao'] ?? catLabel).toString(),
        subtitle: '$catLabel${dt != null ? " • ${DateFormat('dd/MM').format(dt)}" : ""}',
        value: (m['valor'] as num?)?.toDouble() ?? 0.0,
      );
    }).toList();

    final energiaHist = p.energiasDescontadas.map((m) {
      final dt = DateTime.tryParse((m['dataMovimentacao'] ?? '').toString());
      return (
        title: (m['descricao'] ?? 'Energia').toString(),
        subtitle: dt != null ? DateFormat('dd/MM').format(dt) : '',
        value: (m['valor'] as num?)?.toDouble() ?? 0.0,
      );
    }).toList();

    final cards = [
      buildReserveCard(
        cardKey: const Key('card_caixinha_falhas'),
        icon: Icons.shield_outlined,
        color: AppColors.warningDark,
        title: 'Caixinha de Falhas (Risco %)',
        subtitle: 'Soma a margem de falha das vendas pagas e desconta automaticamente as Avarias',
        arrecadado: p.reservaFalhaArrecadada,
        descontado: p.avariasReaisTotal,
        descontadoLabel: 'Avarias',
        saldo: p.saldoFundoFalha,
        historico: avariasHist,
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
        title: 'Caixinha de Manutenção & Calibração',
        subtitle: p.gastosCalibracaoReais > 0
            ? 'Manutenção (${_currencyFormat.format(p.gastosManutencaoReais)}) + Calibração (${_currencyFormat.format(p.gastosCalibracaoReais)})'
            : 'Acumula custo/hora e desconta Manutenção e Calibração de filamentos',
        arrecadado: p.reservaManutencaoArrecadada,
        descontado: p.totalDescontadoManutencao,
        descontadoLabel: 'Manut. / Calib.',
        saldo: p.saldoFundoManutencao,
        historico: manutHist,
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
        descontadoLabel: 'Contas Energia',
        saldo: p.saldoFundoEnergia,
        historico: energiaHist,
        actionLabel: 'Lançar Energia',
        actionKey: const Key('btn_caixinha_energia'),
        onAction: () => _novaMovimentacao(
          initialTipo: 'SAIDA_DESPESA',
          initialCategoria: 'ENERGIA',
          initialDescricao: 'Conta de energia elétrica (estúdio 3D)',
          dialogTitle: 'Lançar Conta de Energia',
        ),
      ),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        final isWide = constraints.maxWidth >= 860;
        final hPad = isWide
            ? ((constraints.maxWidth - 1120).clamp(32.0, double.infinity) / 2)
            : 16.0;

        return ListView(
          padding: EdgeInsets.fromLTRB(hPad, 14, hPad, 96),
          children: [
            // Filtro de período das Caixinhas
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                for (final fp in const [('MES', 'Este mês'), ('30D', '30 dias'), ('TUDO', 'Todo período')])
                  ChoiceChip(
                    key: Key('chip_caixinha_periodo_${fp.$1}'),
                    label: Text(fp.$2),
                    selected: _caixinhasPeriodo == fp.$1,
                    onSelected: (_) => setState(() => _caixinhasPeriodo = fp.$1),
                    selectedColor: AppColors.primary,
                    labelStyle: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: _caixinhasPeriodo == fp.$1 ? Colors.white : context.appTextPrimary,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 12),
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
            if (isWide) ...[
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: cards[0]),
                  const SizedBox(width: 12),
                  Expanded(child: cards[1]),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: cards[2]),
                  const SizedBox(width: 12),
                  Expanded(child: cards[3]),
                ],
              ),
            ] else ...[
              for (int i = 0; i < cards.length; i++) ...[
                cards[i],
                if (i < cards.length - 1) const SizedBox(height: 12),
              ],
            ],
          ],
        );
      },
    );
  }

  Widget _buildPaybackView({
    required List<_PaybackItem> filteredPaybacks,
    required double investimentoTotal,
    required double recuperadoTotal,
    required double paybackGeralPercent,
    required double investimentoMaquinas,
    required double retornoMaquinas,
    required double invConsumiveis,
    required double recConsumiveis,
  }) {
    const filtros = [
      ('TODOS', 'Todos'),
      ('IMPRESSORA', 'Impressoras'),
      ('FILAMENTO', 'Filamentos'),
      ('INSUMO', 'Insumos'),
    ];

    Widget buildPaybackCard(_PaybackItem item) {
      final pct = item.investido > 0
          ? ((item.recuperado / item.investido) * 100).clamp(0.0, 100.0)
          : 0.0;
      final pago = item.recuperado >= item.investido && item.investido > 0;
      final falta = (item.investido - item.recuperado).clamp(0.0, double.infinity);
      final sobra = (item.recuperado - item.investido).clamp(0.0, double.infinity);

      return Card(
        margin: EdgeInsets.zero,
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
                          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        Text(
                          item.subtitulo,
                          style: TextStyle(fontSize: 11.5, color: context.appTextSecondary),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 6),
                  AppStatusBadge(
                    label: pago
                        ? (sobra > 0.01 ? 'PAGO (+${_currencyFormat.format(sobra)})' : 'PAGO')
                        : '${pct.toStringAsFixed(0)}%',
                    color: pago ? AppColors.successDark : item.color,
                    compact: true,
                  ),
                ],
              ),
              const SizedBox(height: 10),
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: pct / 100,
                  minHeight: 7,
                  backgroundColor: context.appSurfaceAlt,
                  valueColor: AlwaysStoppedAnimation<Color>(
                    pago ? AppColors.successDark : item.color,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Retorno: ${_currencyFormat.format(item.recuperado)}',
                    style: tabularStyle(TextStyle(fontSize: 12, color: context.appTextSecondary)),
                  ),
                  Text(
                    pago
                        ? 'Lucro: +${_currencyFormat.format(sobra)}'
                        : 'Falta: ${_currencyFormat.format(falta)}',
                    style: tabularStyle(
                      TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: pago ? AppColors.successDark : context.appTextPrimary,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final isWide = constraints.maxWidth >= 860;
        final hPad = isWide
            ? ((constraints.maxWidth - 1120).clamp(32.0, double.infinity) / 2)
            : 16.0;

        return ListView(
          padding: EdgeInsets.fromLTRB(hPad, 14, hPad, 96),
          children: [
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [Color(0xFF1E1B4B), Color(0xFF312E81)],
                ),
                borderRadius: BorderRadius.circular(18),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Expanded(
                        child: Text(
                          'Payback Real (Baseado em Vendas Pagas)',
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
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      AppStatusBadge(
                        label:
                            'Impressoras: ${_currencyFormat.format(retornoMaquinas)} / ${_currencyFormat.format(investimentoMaquinas)}',
                        color: AppColors.cyanBright,
                        compact: true,
                      ),
                      AppStatusBadge(
                        label:
                            'Filamentos & Insumos: ${_currencyFormat.format(recConsumiveis)} / ${_currencyFormat.format(invConsumiveis)}',
                        color: AppColors.success,
                        compact: true,
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: filtros.map((f) {
                final selected = _paybackFilter == f.$1;
                return ChoiceChip(
                  label: Text(f.$2),
                  selected: selected,
                  onSelected: (_) => setState(() => _paybackFilter = f.$1),
                  selectedColor: AppColors.primary,
                  labelStyle: TextStyle(
                    color: selected ? Colors.white : context.appTextPrimary,
                    fontWeight: FontWeight.w700,
                    fontSize: 12,
                  ),
                );
              }).toList(),
            ),
            const SizedBox(height: 12),
            if (filteredPaybacks.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 28),
                child: AppEmptyState(
                  icon: Icons.trending_up_rounded,
                  title: 'Nenhum item nesta categoria de payback.',
                ),
              )
            else if (isWide)
              for (int i = 0; i < filteredPaybacks.length; i += 2) ...[
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: buildPaybackCard(filteredPaybacks[i])),
                    const SizedBox(width: 12),
                    Expanded(
                      child: i + 1 < filteredPaybacks.length
                          ? buildPaybackCard(filteredPaybacks[i + 1])
                          : const SizedBox.shrink(),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
              ]
            else
              for (final item in filteredPaybacks) ...[
                buildPaybackCard(item),
                const SizedBox(height: 10),
              ],
          ],
        );
      },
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
          color: selected ? AppColors.primary : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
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
  final IconData? icon;
  final VoidCallback? onTap;

  const _FinanceSummaryCard({
    required this.title,
    required this.value,
    required this.color,
    this.icon,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final child = Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: context.appCardBg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: context.appBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (icon != null) ...[
                Icon(icon, size: 14, color: color),
                const SizedBox(width: 4),
              ],
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(fontSize: 11, color: context.appTextSecondary, fontWeight: FontWeight.w600),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: 5),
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
    if (onTap == null) return child;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: child,
    );
  }
}
