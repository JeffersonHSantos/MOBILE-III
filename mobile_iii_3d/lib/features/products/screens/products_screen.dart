import 'dart:convert';
import 'package:barcode_widget/barcode_widget.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../database/db_helper.dart';
import '../../../services/bundle_service.dart';
import '../../../services/cloud_sync_service.dart';
import '../../../services/image_paste_service.dart';
import '../../../services/insumo_catalog_service.dart';
import '../../../services/order_workflow_service.dart';
import '../../../services/public_quote_service.dart';
import '../../../services/quote_export_service.dart';
import '../../../services/slicer_parser_service.dart';
import '../../../utils/number_parser.dart';
import '../../../widgets/app_ui.dart';
import '../../../widgets/barcode_scanner_modal.dart';
import '../../../widgets/project_photo_picker.dart';
import '../../pricing/screens/pricing_calculator_screen.dart';
import 'bundle_builder_screen.dart';

part 'products_insumo_part.dart';

class _CatalogEntry {
  final bool isInsumo;
  final Map<String, dynamic> data;

  const _CatalogEntry({required this.isInsumo, required this.data});
}

class ProductsScreen extends StatefulWidget {
  const ProductsScreen({super.key});

  @override
  State<ProductsScreen> createState() => _ProductsScreenState();
}

class _ProductsScreenState extends State<ProductsScreen> {
  final _currencyFormat = NumberFormat.currency(locale: 'pt_BR', symbol: 'R\$');
  final _buscaCtrl = TextEditingController();
  List<Map<String, dynamic>> _produtos = [];
  List<Map<String, dynamic>> _todosInsumos = [];
  List<Map<String, dynamic>> _insumosAcessorios = [];
  List<Map<String, dynamic>> _produtoFilamentos = [];
  List<Map<String, dynamic>> _produtoInsumos = [];
  List<Map<String, dynamic>> _vendas = [];
  List<Map<String, dynamic>> _clientes = [];
  String _busca = '';
  String _filtroTipo = 'TODOS'; // TODOS | PECAS | CONJUNTOS | INSUMOS
  String _filtroEstoque = 'TODOS'; // TODOS | EM_ESTOQUE | SEM_ESTOQUE | COM_3MF | COM_PEDIDO
  String _ordenacao = 'ESTOQUE_PRIMEIRO'; // ESTOQUE_PRIMEIRO | MENOR_PRECO | MAIOR_PRECO | NOME_AZ
  int _validadePadraoDias = 15;
  bool _isLoading = true;
  bool _ignorarProximoCloudSync = false;

  @override
  void initState() {
    super.initState();
    CloudSyncService.dataVersion.addListener(_onCloudSync);
    _carregarProdutos();
  }

  @override
  void dispose() {
    CloudSyncService.dataVersion.removeListener(_onCloudSync);
    _buscaCtrl.dispose();
    super.dispose();
  }

  void _onCloudSync() {
    if (_ignorarProximoCloudSync) return;
    if (mounted) _carregarProdutos(silent: true);
  }

  void _notificarMudancaGlobal() {
    _ignorarProximoCloudSync = true;
    try {
      CloudSyncService.dataVersion.value++;
    } finally {
      _ignorarProximoCloudSync = false;
    }
  }

  Future<void> _carregarProdutos({bool silent = false}) async {
    if (!silent) setState(() => _isLoading = true);
    final validadeDias = await DbHelper.getValidadeOrcamentoPadraoDias();
    final list = await DbHelper.getAll('produtos');
    final allInsumos = await DbHelper.getAll('insumos');
    final prodFilamentos = await DbHelper.getAll('produto_filamentos');
    final prodInsumos = await DbHelper.getAll('produto_insumos');
    final vendas = await DbHelper.getAll('vendas');
    final clientes = await DbHelper.getAll('clientes');
    final acessorios = allInsumos.where(InsumoCatalogService.isCatalogAccessory).toList();
    if (mounted) {
      setState(() {
        _validadePadraoDias = validadeDias;
        _produtos = list;
        _todosInsumos = allInsumos;
        _insumosAcessorios = acessorios;
        _produtoFilamentos = prodFilamentos;
        _produtoInsumos = prodInsumos;
        _vendas = vendas;
        _clientes = clientes;
        _isLoading = false;
      });
    }
  }

  bool _isAssembledConjunto(Map<String, dynamic> produto) {
    return BundleService.isAssembledWithAccessory(
      produto,
      allProdutoInsumos: _produtoInsumos,
      allInsumos: _todosInsumos,
    );
  }

  bool _isConjunto(Map<String, dynamic> produto) {
    return BundleService.isConjuntoCatalogEntry(
      produto,
      allProdutoInsumos: _produtoInsumos,
      allInsumos: _todosInsumos,
    );
  }

  List<Map<String, dynamic>> _pedidosAprovadosAguardandoProduto(Map<String, dynamic> produto) {
    final prodId = (produto['id'] ?? '').toString();
    final nomeLower = (produto['nome'] ?? '').toString().trim().toLowerCase();
    return _vendas.where((v) {
      if (!OrderWorkflowService.isAguardandoEncaminhamento(v)) return false;
      final vProdId = (v['produtoId'] ?? '').toString().trim();
      if (vProdId.isNotEmpty) return vProdId == prodId;
      final titulo = OrderWorkflowService.extractTituloItem(v).trim().toLowerCase();
      return nomeLower.isNotEmpty && titulo == nomeLower;
    }).toList();
  }

  Future<void> _abrirAcaoPedidoAprovadoCatalogo(
    Map<String, dynamic> produto,
    List<Map<String, dynamic>> pedidos,
  ) async {
    final estoque = OrderWorkflowService.getAvailableStock(produto, _produtos, allInsumos: _todosInsumos);
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        key: Key('dialog_pedidos_catalogo_${produto['id']}'),
        title: Text('Pedidos Aprovados • ${produto['nome']}'),
        content: SizedBox(
          width: 420,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  estoque > 0
                      ? 'Saldo em prateleira: $estoque un. Você pode separar do estoque, mandar produzir ou cancelar cada pedido.'
                      : 'Sem unidades prontas em prateleira (0 un). Envie para a Fila de Produção ou cancele o pedido:',
                  style: TextStyle(fontSize: 12.5, color: ctx.appTextSecondary),
                ),
                const SizedBox(height: 12),
                for (final ped in pedidos) ...[
                  Container(
                    margin: const EdgeInsets.only(bottom: 10),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: ctx.appSurfaceAlt,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: ctx.appBorder),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              (ped['codigoOrcamento'] ?? 'ORC').toString(),
                              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5),
                            ),
                            Text(
                              _currencyFormat.format(OrderWorkflowService.valorTotal(ped)),
                              style: tabularStyle(
                                TextStyle(fontWeight: FontWeight.w800, color: ctx.appPrimary),
                              ),
                            ),
                          ],
                        ),
                        if ((ped['clientFeedback'] ?? '').toString().trim().isNotEmpty) ...[
                          const SizedBox(height: 4),
                          Text(
                            ped['clientFeedback'].toString(),
                            style: TextStyle(fontSize: 11.5, color: ctx.appTextSecondary),
                          ),
                        ],
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            if (estoque >= OrderWorkflowService.extractQuantidadePecas(ped))
                              ElevatedButton.icon(
                                key: Key('btn_cat_atender_est_${ped['id']}'),
                                onPressed: () async {
                                  final res = await OrderWorkflowService.fulfillApprovedQuoteFromStock(ped);
                                  if (!ctx.mounted) return;
                                  Navigator.pop(ctx);
                                  await _carregarProdutos();
                                  if (mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                        content: Text(res.message),
                                        backgroundColor: res.ok ? AppColors.success : AppColors.warningDark,
                                      ),
                                    );
                                  }
                                },
                                icon: const Icon(Icons.inventory_2_rounded, size: 16),
                                label: const Text('Atender do Estoque'),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: AppColors.success,
                                  foregroundColor: Colors.white,
                                ),
                              ),
                            ElevatedButton.icon(
                              key: Key('btn_cat_mandar_prod_${ped['id']}'),
                              onPressed: () async {
                                final res = await OrderWorkflowService.sendApprovedQuoteToProduction(ped);
                                if (!ctx.mounted) return;
                                Navigator.pop(ctx);
                                await _carregarProdutos();
                                if (mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text(res.message),
                                      backgroundColor: res.created ? AppColors.primary : AppColors.warningDark,
                                    ),
                                  );
                                }
                              },
                              icon: const Icon(Icons.print_rounded, size: 16),
                              label: const Text('Mandar para Produção'),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: AppColors.primary,
                                foregroundColor: Colors.white,
                              ),
                            ),
                            OutlinedButton.icon(
                              key: Key('btn_cat_cancelar_ped_${ped['id']}'),
                              onPressed: () async {
                                await OrderWorkflowService.cancelOrder(orcamento: ped);
                                if (!ctx.mounted) return;
                                Navigator.pop(ctx);
                                await _carregarProdutos();
                                if (mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text('Pedido "${ped['codigoOrcamento'] ?? ''}" cancelado.'),
                                      backgroundColor: AppColors.dangerDark,
                                    ),
                                  );
                                }
                              },
                              icon: const Icon(Icons.cancel_outlined, size: 16, color: AppColors.danger),
                              label: const Text('Cancelar', style: TextStyle(color: AppColors.danger)),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Fechar')),
        ],
      ),
    );
  }

  Uint8List? _decodeThumbnail(Map<String, dynamic> extra) {
    final b64 = extra['thumbnailBase64'];
    if (b64 is! String || b64.isEmpty) return null;
    try {
      return base64Decode(b64);
    } catch (_) {
      return null;
    }
  }

  Future<void> _mostrarEtiquetaCodigoBarras(Map<String, dynamic> produto) async {
    final code = (produto['codigoBarrasProduto'] ?? '').toString().isNotEmpty
        ? produto['codigoBarrasProduto'].toString()
        : produto['id'].toString().substring(0, 8);
    final preco = (produto['precoVendaSugerido'] as num?)?.toDouble() ?? 0.0;

    await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Etiqueta do Produto'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(produto['nome'] ?? 'Produto', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
            const SizedBox(height: 6),
            Text(
              _currencyFormat.format(preco),
              style: tabularStyle(
                TextStyle(fontSize: 18, color: ctx.appPrimary, fontWeight: FontWeight.w800),
              ),
            ),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: Colors.grey.shade300),
              ),
              child: BarcodeWidget(
                barcode: Barcode.code128(),
                data: code,
                width: 220,
                height: 80,
                drawText: true,
              ),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Fechar')),
        ],
      ),
    );
  }

  Future<void> _ajustarEstoquePronto(Map<String, dynamic> produto, int delta) async {
    final atual = (produto['estoqueProntoUnidades'] as num?)?.toInt() ?? 0;
    final novo = (atual + delta).clamp(0, 999999);
    final updated = Map<String, dynamic>.from(produto);
    updated['estoqueProntoUnidades'] = novo;
    await DbHelper.update('produtos', updated, produto['id']);
    await _carregarProdutos();
  }

  Future<void> _abrirModalDarEntrada(Map<String, dynamic> produto) async {
    final estoqueAtual = (produto['estoqueProntoUnidades'] as num?)?.toInt() ?? 0;
    final pecasMesa = ((produto['quantidadePecasNaMesa'] as num?)?.toInt() ?? 1).clamp(1, 9999);
    final pesoPurgaMesa = (produto['pesoPurgaSuporteGramas'] as num?)?.toDouble() ?? 0.0;
    final prodId = produto['id']?.toString() ?? '';

    final allProdFils = await DbHelper.getAll('produto_filamentos');
    final prodFils = allProdFils.where((pf) => pf['produtoId']?.toString() == prodId).toList();
    final allProdIns = await DbHelper.getAll('produto_insumos');
    final prodIns = allProdIns.where((pi) => pi['produtoId']?.toString() == prodId).toList();
    final allFils = await DbHelper.getAll('filamentos');
    final allIns = await DbHelper.getAll('insumos');
    if (!mounted) return;

    final extra = _parseFichaExtra(produto);
    final List<({String filamentoId, double pesoMesa})> receitaFilamentos = [];
    if (prodFils.isNotEmpty) {
      for (final pf in prodFils) {
        final filId = pf['filamentoId']?.toString() ?? '';
        final peso = (pf['pesoUtilizadoGramas'] as num?)?.toDouble() ?? 0.0;
        if (filId.isNotEmpty && !filId.startsWith('manual_') && peso > 0) {
          receitaFilamentos.add((filamentoId: filId, pesoMesa: peso));
        }
      }
    } else if (extra['filamentosSnapshot'] is List) {
      for (final raw in (extra['filamentosSnapshot'] as List)) {
        if (raw is! Map) continue;
        final filId = raw['filamentoId']?.toString() ?? '';
        final peso = (raw['pesoGramas'] as num?)?.toDouble() ?? 0.0;
        if (filId.isNotEmpty && !filId.startsWith('manual_') && peso > 0) {
          receitaFilamentos.add((filamentoId: filId, pesoMesa: peso));
        }
      }
    }

    final List<({String insumoId, int qtdMesa})> receitaInsumos = [];
    for (final pi in prodIns) {
      final insId = pi['insumoId']?.toString() ?? '';
      final q = (pi['quantidadeUtilizada'] as num?)?.toInt() ?? 0;
      if (insId.isNotEmpty && q > 0) {
        receitaInsumos.add((insumoId: insId, qtdMesa: q));
      }
    }

    final hasReceita = receitaFilamentos.isNotEmpty || receitaInsumos.isNotEmpty;
    bool darBaixaFilamentos = hasReceita;
    bool permitirCascata = true;
    bool isSaving = false;
    final qtdCtrl = TextEditingController(text: pecasMesa > 1 ? pecasMesa.toString() : '1');

    Map<String, double> calcBaixaFils(int qtd) {
      if (qtd <= 0) return {};
      final fator = qtd / pecasMesa;
      return DbHelper.distribuirBaixaFilamentosComPurga(
        slotsVinculados: receitaFilamentos,
        pesoPurgaMesa: pesoPurgaMesa,
        fatorMultiplicador: fator,
      );
    }

    Map<String, int> calcBaixaIns(int qtd) {
      if (qtd <= 0) return {};
      final fator = qtd / pecasMesa;
      final Map<String, int> out = {};
      for (final r in receitaInsumos) {
        final rounded = (r.qtdMesa * fator).round();
        final q = rounded > 0 ? rounded : 1;
        out[r.insumoId] = (out[r.insumoId] ?? 0) + q;
      }
      return out;
    }

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDlgState) {
          final qtdAtual = NumberParser.parseInt(qtdCtrl.text, 0).clamp(0, 999999);
          final mapaFils = calcBaixaFils(qtdAtual);
          final mapaIns = calcBaixaIns(qtdAtual);
          final totalG = mapaFils.values.fold<double>(0.0, (s, g) => s + g);
          final planFils = DbHelper.planFilamentDeduction(
            demandaPorFilamentoId: mapaFils,
            filamentosEstoque: allFils,
            permitirCascataMesmaCor: permitirCascata,
          );
          final usaCascata = planFils.lancamentos.any((l) => l.isCascata);

          return AlertDialog(
            title: Text('Dar Entrada • ${produto['nome'] ?? 'Produto'}'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Saldo atual em prateleira: $estoqueAtual un',
                    style: TextStyle(fontSize: 12, color: context.appTextSecondary),
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    key: const Key('input_dar_entrada_qtd'),
                    controller: qtdCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Quantidade para adicionar ao estoque',
                    ),
                    onChanged: (_) => setDlgState(() {}),
                  ),
                  if (pecasMesa > 1) ...[
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      children: [
                        ActionChip(
                          label: Text('1 mesa ($pecasMesa un)', style: const TextStyle(fontSize: 11.5)),
                          onPressed: () => setDlgState(() => qtdCtrl.text = pecasMesa.toString()),
                        ),
                        ActionChip(
                          label: const Text('+1 un', style: TextStyle(fontSize: 11.5)),
                          onPressed: () => setDlgState(() => qtdCtrl.text = '1'),
                        ),
                      ],
                    ),
                  ],
                  if (hasReceita) ...[
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.fromLTRB(8, 4, 10, 8),
                      decoration: BoxDecoration(
                        color: context.appTint(AppColors.primary, lightAlpha: 0.06, darkAlpha: 0.14),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: context.appTintBorder(AppColors.primary, lightAlpha: 0.25, darkAlpha: 0.38),
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Material(
                            type: MaterialType.transparency,
                            child: CheckboxListTile(
                              key: const Key('chk_baixa_filamento_entrada_catalogo'),
                              value: darBaixaFilamentos,
                              onChanged: (v) => setDlgState(() => darBaixaFilamentos = v ?? false),
                              contentPadding: EdgeInsets.zero,
                              dense: true,
                              controlAffinity: ListTileControlAffinity.leading,
                              title: Text(
                                receitaInsumos.isNotEmpty && receitaFilamentos.isNotEmpty
                                    ? 'Dar baixa proporcional nos filamentos e insumos do estoque'
                                    : receitaInsumos.isNotEmpty
                                        ? 'Dar baixa proporcional nos insumos do estoque'
                                        : 'Dar baixa proporcional nos filamentos do estoque',
                                style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                              ),
                              subtitle: Text(
                                darBaixaFilamentos && totalG > 0
                                    ? 'Abaterá -${totalG.toStringAsFixed(2)}g dos carretéis vinculados'
                                    : 'Apenas ajusta o estoque de prateleira sem abater filamentos.',
                                style: TextStyle(fontSize: 11.5, color: context.appTextSecondary),
                              ),
                            ),
                          ),
                          if (darBaixaFilamentos && mapaFils.isNotEmpty) ...[
                            for (final item in planFils.lancamentos)
                              Padding(
                                padding: const EdgeInsets.only(left: 10, top: 2),
                                child: Text(
                                  '• ${item.label}${item.isCascata ? ' [2º carretel]' : ''}: '
                                  '-${item.descontar.toStringAsFixed(2)}g '
                                  '(restará ${item.saldoDepois.toStringAsFixed(2)}g)',
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    color: item.isCascata ? AppColors.info : context.appTextPrimary,
                                    fontWeight: item.isCascata ? FontWeight.w700 : FontWeight.normal,
                                  ),
                                ),
                              ),
                            if (usaCascata || planFils.insuficientes.isNotEmpty) ...[
                              const SizedBox(height: 6),
                              Material(
                                type: MaterialType.transparency,
                                child: CheckboxListTile(
                                  key: const Key('chk_cascata_filamento_entrada'),
                                  value: permitirCascata,
                                  onChanged: (v) => setDlgState(() => permitirCascata = v ?? true),
                                  contentPadding: const EdgeInsets.only(left: 6),
                                  dense: true,
                                  controlAffinity: ListTileControlAffinity.leading,
                                  title: const Text(
                                    'Usar outros carretéis iguais (cascata) se o principal acabar',
                                    style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600),
                                  ),
                                ),
                              ),
                            ],
                            if (planFils.insuficientes.isNotEmpty) ...[
                              const SizedBox(height: 6),
                              Container(
                                key: const Key('banner_alerta_saldo_filamento_entrada'),
                                padding: const EdgeInsets.all(9),
                                decoration: BoxDecoration(
                                  color: context.appTint(AppColors.danger, lightAlpha: 0.10, darkAlpha: 0.22),
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(color: context.appTintBorder(AppColors.danger)),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const Row(
                                      children: [
                                        Icon(Icons.warning_amber_rounded, size: 15, color: AppColors.danger),
                                        SizedBox(width: 6),
                                        Expanded(
                                          child: Text(
                                            'Saldo de filamento insuficiente!',
                                            style: TextStyle(
                                              fontSize: 11.5,
                                              fontWeight: FontWeight.w800,
                                              color: AppColors.danger,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 3),
                                    for (final inf in planFils.insuficientes)
                                      Text(
                                        '• ${inf.label}: faltam ${inf.faltante.toStringAsFixed(2)}g '
                                        '(disp.: ${inf.disponivel.toStringAsFixed(2)}g de ${inf.solicitado.toStringAsFixed(2)}g)',
                                        style: TextStyle(fontSize: 11, color: context.appTextPrimary),
                                      ),
                                  ],
                                ),
                              ),
                            ],
                          ],
                          if (darBaixaFilamentos && mapaIns.isNotEmpty)
                            for (final entry in mapaIns.entries)
                              Builder(
                                builder: (_) {
                                  final m = allIns.where((i) => i['id'] == entry.key);
                                  final ins = m.isNotEmpty ? m.first : null;
                                  return Padding(
                                    padding: const EdgeInsets.only(left: 10, top: 2),
                                    child: Text(
                                      '• ${ins?['nome'] ?? 'Insumo'}: -${entry.value} un',
                                      style: const TextStyle(fontSize: 11.5),
                                    ),
                                  );
                                },
                              ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancelar'),
              ),
              ElevatedButton.icon(
                key: const Key('btn_confirmar_entrada_catalogo'),
                onPressed: isSaving
                    ? null
                    : () async {
                        final qtd = NumberParser.parseInt(qtdCtrl.text, 0).clamp(0, 999999);
                        if (qtd <= 0) return;
                        setDlgState(() => isSaving = true);
                        try {
                          double totalBaixado = 0.0;
                          double totalFaltante = 0.0;
                          int totalInsumosBaixados = 0;
                          if (darBaixaFilamentos) {
                            final mapaFils = calcBaixaFils(qtd);
                            if (mapaFils.isNotEmpty) {
                              final resFils = await DbHelper.darBaixaEstoqueFilamentosComCascata(
                                demandaPorFilamentoId: mapaFils,
                                permitirCascataMesmaCor: permitirCascata,
                              );
                              totalBaixado = resFils.totalDescontado;
                              totalFaltante = resFils.totalFaltante;
                            }
                            for (final entry in calcBaixaIns(qtd).entries) {
                              await DbHelper.darBaixaEstoqueInsumo(
                                insumoId: entry.key,
                                quantidade: entry.value,
                              );
                              totalInsumosBaixados += entry.value;
                            }
                          }
                          await _ajustarEstoquePronto(produto, qtd);
                          CloudSyncService.dataVersion.value++;
                          if (!ctx.mounted) return;
                          Navigator.pop(ctx);
                          if (mounted) {
                            final detalheMat = totalBaixado > 0 && totalInsumosBaixados > 0
                                ? ' (-${totalBaixado.toStringAsFixed(2)}g de filamento e -$totalInsumosBaixados insumo(s))'
                                : totalBaixado > 0
                                    ? ' (-${totalBaixado.toStringAsFixed(2)}g de filamento)'
                                    : totalInsumosBaixados > 0
                                        ? ' (-$totalInsumosBaixados insumo(s))'
                                        : '';
                            final avisoFalta = totalFaltante > 0.009
                                ? ' Atenção: faltaram ${totalFaltante.toStringAsFixed(2)}g no estoque.'
                                : '';
                            ScaffoldMessenger.of(this.context).showSnackBar(
                              SnackBar(
                                content: Text(
                                  '+$qtd un adicionadas ao estoque de "${produto['nome']}"$detalheMat!$avisoFalta',
                                ),
                                backgroundColor: totalFaltante > 0.009
                                    ? AppColors.warningDark
                                    : const Color(0xFF16A34A),
                              ),
                            );
                          }
                        } finally {
                          if (ctx.mounted) setDlgState(() => isSaving = false);
                        }
                      },
                icon: const Icon(Icons.add_box_rounded, size: 18),
                label: const Text('Confirmar Entrada'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF16A34A),
                  foregroundColor: Colors.white,
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildBaixaModeSelector({
    required String selected,
    required bool includeAvaria,
    required ValueChanged<String> onSelected,
  }) {
    final opcoes = <(String, String, IconData, Color)>[
      ('VENDA', 'Venda', Icons.point_of_sale_rounded, const Color(0xFF16A34A)),
      ('USO_PROPRIO', 'Uso Próprio', Icons.person_outline_rounded, const Color(0xFF7C3AED)),
      ('PRESENTE', 'Presente', Icons.card_giftcard_rounded, const Color(0xFFEC4899)),
      if (includeAvaria) ('AVARIA', 'Avaria', Icons.warning_amber_rounded, AppColors.dangerDark),
    ];

    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [
        for (final op in opcoes)
          ChoiceChip(
            key: Key('chip_baixa_${op.$1}'),
            avatar: Icon(
              op.$3,
              size: 16,
              color: selected == op.$1 ? Colors.white : op.$4,
            ),
            label: Text(
              op.$2,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: selected == op.$1 ? Colors.white : context.appTextPrimary,
              ),
            ),
            selected: selected == op.$1,
            selectedColor: op.$4,
            checkmarkColor: Colors.white,
            onSelected: (_) => onSelected(op.$1),
          ),
      ],
    );
  }

  Widget _buildBaixaClienteField({
    required TextEditingController controller,
    required VoidCallback onChanged,
  }) {
    final clientesOrdenados = _clientes
        .where((c) => (c['nome'] ?? '').toString().trim().isNotEmpty)
        .toList()
      ..sort((a, b) => (a['nome'] ?? '').toString().toLowerCase().compareTo(
            (b['nome'] ?? '').toString().toLowerCase(),
          ));

    return TextFormField(
      key: const Key('input_baixa_cliente'),
      controller: controller,
      textCapitalization: TextCapitalization.words,
      decoration: InputDecoration(
        labelText: 'Nome do Cliente (Opcional)',
        hintText: 'Digite o nome ou escolha um cadastrado',
        prefixIcon: const Icon(Icons.person_outline_rounded, size: 20),
        suffixIcon: clientesOrdenados.isNotEmpty
            ? PopupMenuButton<String>(
                key: const Key('btn_escolher_cliente_baixa'),
                tooltip: 'Escolher cliente cadastrado',
                icon: const Icon(Icons.arrow_drop_down_circle_outlined, size: 20),
                onSelected: (nome) {
                  controller.text = nome;
                  onChanged();
                },
                itemBuilder: (_) => clientesOrdenados
                    .map(
                      (c) => PopupMenuItem<String>(
                        value: c['nome'].toString().trim(),
                        child: Text(
                          c['nome'].toString().trim(),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    )
                    .toList(),
              )
            : null,
      ),
      onChanged: (_) => onChanged(),
    );
  }

  Widget _buildBaixaPagamentoSelector({
    required BuildContext dialogCtx,
    required bool pagoAgora,
    required double valorTotal,
    required ValueChanged<bool> onChanged,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Situação do Pagamento',
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: dialogCtx.appTextSecondary,
          ),
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            Expanded(
              child: ChoiceChip(
                key: const Key('chip_baixa_pago'),
                avatar: Icon(
                  Icons.check_circle_rounded,
                  size: 16,
                  color: pagoAgora ? Colors.white : const Color(0xFF16A34A),
                ),
                label: Text(
                  'Já Pagou',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: pagoAgora ? Colors.white : dialogCtx.appTextPrimary,
                  ),
                ),
                selected: pagoAgora,
                selectedColor: const Color(0xFF16A34A),
                checkmarkColor: Colors.white,
                onSelected: (_) => onChanged(true),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: ChoiceChip(
                key: const Key('chip_baixa_pendente'),
                avatar: Icon(
                  Icons.schedule_rounded,
                  size: 16,
                  color: !pagoAgora ? Colors.white : AppColors.warningDark,
                ),
                label: Text(
                  'Não Pagou',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: !pagoAgora ? Colors.white : dialogCtx.appTextPrimary,
                  ),
                ),
                selected: !pagoAgora,
                selectedColor: AppColors.warningDark,
                checkmarkColor: Colors.white,
                onSelected: (_) => onChanged(false),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: dialogCtx.appTint(
              pagoAgora ? AppColors.success : AppColors.warningDark,
              lightAlpha: 0.08,
              darkAlpha: 0.16,
            ),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: dialogCtx.appTintBorder(
                pagoAgora ? AppColors.success : AppColors.warningDark,
              ),
            ),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                pagoAgora ? Icons.account_balance_wallet_outlined : Icons.hourglass_bottom_rounded,
                size: 16,
                color: pagoAgora ? AppColors.successDark : AppColors.warningDark,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  pagoAgora
                      ? 'Entra imediatamente no Caixa (${_currencyFormat.format(valorTotal)}).'
                      : 'Baixa o estoque agora e envia ${_currencyFormat.format(valorTotal)} para Financeiro → Pendentes de Pagamento (sem somar no caixa até o cliente pagar).',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: dialogCtx.appTextPrimary,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Future<void> _abrirModalDarBaixa(Map<String, dynamic> produto) async {
    final estoqueAtual = (produto['estoqueProntoUnidades'] as num?)?.toInt() ?? 0;
    final precoSugerido = (produto['precoVendaSugerido'] as num?)?.toDouble() ?? 0.0;
    final custoUnit = BundleService.extractProductCost(produto).custoUnitario;

    if (estoqueAtual <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Produto sem unidades disponíveis na prateleira para baixa.'),
          backgroundColor: AppColors.warningDark,
        ),
      );
      return;
    }

    String tipoBaixa = 'VENDA'; // VENDA | USO_PROPRIO | PRESENTE | AVARIA
    final qtdCtrl = TextEditingController(text: '1');
    final valorUnitCtrl = TextEditingController(text: precoSugerido.toStringAsFixed(2));
    final clienteCtrl = TextEditingController();
    final obsCtrl = TextEditingController();
    String motivoAvaria = 'Defeito de impressão';
    bool pagoAgora = true;
    bool lancarCustoCaixa = custoUnit > 0;
    bool isSaving = false;

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDlgState) {
          final qtd = NumberParser.parseInt(qtdCtrl.text, 0);
          final excedeSaldo = qtd > estoqueAtual;
          final invalido = qtd <= 0 || excedeSaldo;
          final rawUnitPreview = NumberParser.parseDouble(valorUnitCtrl.text, precoSugerido).clamp(0.0, 9999999.0);
          final vendaTotalPreview = qtd > 0 ? double.parse((rawUnitPreview * qtd).toStringAsFixed(2)) : 0.0;
          final custoTotal = qtd > 0 ? double.parse((custoUnit * qtd).toStringAsFixed(2)) : 0.0;

          final Color confirmColor;
          final String confirmLabel;
          switch (tipoBaixa) {
            case 'USO_PROPRIO':
              confirmColor = const Color(0xFF7C3AED);
              confirmLabel = 'Confirmar Uso Próprio';
              break;
            case 'PRESENTE':
              confirmColor = const Color(0xFFEC4899);
              confirmLabel = 'Confirmar Presente';
              break;
            case 'AVARIA':
              confirmColor = AppColors.dangerDark;
              confirmLabel = 'Registrar Avaria';
              break;
            default:
              confirmColor = pagoAgora ? const Color(0xFF16A34A) : AppColors.warningDark;
              confirmLabel = pagoAgora ? 'Confirmar Venda' : 'Registrar Pendente';
          }

          return AlertDialog(
            key: Key('dialog_baixa_produto_${produto['id']}'),
            title: Text('Dar Baixa • ${produto['nome'] ?? 'Produto'}'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Disponível em prateleira: $estoqueAtual un',
                    style: TextStyle(fontSize: 12, color: context.appTextSecondary),
                  ),
                  const SizedBox(height: 12),
                  _buildBaixaModeSelector(
                    selected: tipoBaixa,
                    includeAvaria: true,
                    onSelected: (novo) => setDlgState(() => tipoBaixa = novo),
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    key: const Key('input_baixa_qtd'),
                    controller: qtdCtrl,
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(
                      labelText: 'Quantidade',
                      errorText: excedeSaldo
                          ? 'Máximo disponível: $estoqueAtual un'
                          : (qtd <= 0 ? 'Informe uma quantidade válida' : null),
                    ),
                    onChanged: (_) => setDlgState(() {}),
                  ),
                  const SizedBox(height: 10),
                  if (tipoBaixa == 'VENDA') ...[
                    TextFormField(
                      key: const Key('input_baixa_valor_unit'),
                      controller: valorUnitCtrl,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(
                        labelText: 'Valor Unitário da Venda (R\$)',
                        prefixText: 'R\$ ',
                      ),
                      onChanged: (_) => setDlgState(() {}),
                    ),
                    const SizedBox(height: 10),
                    _buildBaixaClienteField(
                      controller: clienteCtrl,
                      onChanged: () => setDlgState(() {}),
                    ),
                    const SizedBox(height: 10),
                    _buildBaixaPagamentoSelector(
                      dialogCtx: context,
                      pagoAgora: pagoAgora,
                      valorTotal: vendaTotalPreview,
                      onChanged: (v) => setDlgState(() => pagoAgora = v),
                    ),
                  ] else if (tipoBaixa == 'USO_PROPRIO' || tipoBaixa == 'PRESENTE') ...[
                    TextFormField(
                      key: const Key('input_baixa_obs'),
                      controller: obsCtrl,
                      decoration: InputDecoration(
                        labelText: tipoBaixa == 'PRESENTE'
                            ? 'Para quem / Observação (Opcional)'
                            : 'Observação (Opcional)',
                        hintText: tipoBaixa == 'PRESENTE'
                            ? 'Ex: Presente p/ cliente, brinde...'
                            : 'Ex: Uso pessoal / estúdio...',
                      ),
                    ),
                    const SizedBox(height: 8),
                    CheckboxListTile(
                      key: const Key('chk_baixa_lancar_caixa'),
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      value: lancarCustoCaixa,
                      activeColor: confirmColor,
                      title: Text(
                        tipoBaixa == 'PRESENTE'
                            ? 'Lançar custo no Caixa (Presente / Brinde)'
                            : 'Lançar custo no Caixa (Uso Próprio)',
                        style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                      ),
                      subtitle: Text(
                        'Custo estimado: ${_currencyFormat.format(custoTotal)}',
                        style: TextStyle(fontSize: 11.5, color: context.appTextSecondary),
                      ),
                      onChanged: (v) => setDlgState(() => lancarCustoCaixa = v ?? false),
                    ),
                  ] else ...[
                    DropdownButtonFormField<String>(
                      value: motivoAvaria,
                      decoration: const InputDecoration(labelText: 'Motivo da Avaria / Perda'),
                      items: const [
                        DropdownMenuItem(value: 'Defeito de impressão', child: Text('Defeito de impressão')),
                        DropdownMenuItem(value: 'Quebra / Queda', child: Text('Quebra / Queda')),
                        DropdownMenuItem(value: 'Erro de acabamento', child: Text('Erro de acabamento')),
                        DropdownMenuItem(value: 'Outro', child: Text('Outro')),
                      ],
                      onChanged: (v) => setDlgState(() => motivoAvaria = v ?? 'Defeito de impressão'),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Custo real da perda lançado no caixa: ${_currencyFormat.format(custoTotal)}',
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: AppColors.danger,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: isSaving ? null : () => Navigator.pop(ctx),
                child: const Text('Cancelar'),
              ),
              ElevatedButton(
                key: const Key('btn_confirmar_baixa_catalogo'),
                onPressed: (invalido || isSaving)
                    ? null
                    : () async {
                        setDlgState(() => isSaving = true);
                        try {
                          final qtdFinal = qtd.clamp(1, estoqueAtual);
                          final nomeProd = (produto['nome'] ?? 'Produto').toString();
                          final obs = obsCtrl.text.trim();
                          final obsSufixo = obs.isNotEmpty ? ' ($obs)' : '';
                          final clienteNome = clienteCtrl.text.trim();
                          final clienteSufixo = clienteNome.isNotEmpty ? ' • Cliente: $clienteNome' : '';

                          if (tipoBaixa == 'VENDA') {
                            final rawUnit = NumberParser.parseDouble(valorUnitCtrl.text, precoSugerido);
                            final unit = rawUnit.clamp(0.0, 9999999.0);
                            final total = double.parse((unit * qtdFinal).toStringAsFixed(2));
                            await _ajustarEstoquePronto(produto, -qtdFinal);
                            await DbHelper.insert('movimentacoes_caixa', {
                              'tipo': 'ENTRADA',
                              'categoria': 'VENDA',
                              'referenciaId': produto['id'],
                              'descricao': 'Venda Prateleira: ${qtdFinal}x $nomeProd$clienteSufixo',
                              'valor': total,
                              'dataMovimentacao': DateTime.now().toIso8601String(),
                              'status': pagoAgora ? 'PAGO' : 'PENDENTE',
                            });
                          } else if (tipoBaixa == 'USO_PROPRIO' || tipoBaixa == 'PRESENTE') {
                            await _ajustarEstoquePronto(produto, -qtdFinal);
                            final valorCusto = double.parse((custoUnit * qtdFinal).toStringAsFixed(2));
                            if (lancarCustoCaixa && valorCusto > 0) {
                              final rotulo = tipoBaixa == 'PRESENTE' ? 'Presente / Brinde' : 'Uso Próprio';
                              await DbHelper.insert('movimentacoes_caixa', {
                                'tipo': 'SAIDA_DESPESA',
                                'categoria': tipoBaixa,
                                'referenciaId': produto['id'],
                                'descricao': '$rotulo: ${qtdFinal}x $nomeProd$obsSufixo',
                                'valor': valorCusto,
                                'dataMovimentacao': DateTime.now().toIso8601String(),
                                'status': 'PAGO',
                              });
                            }
                          } else {
                            final perdaCustoReal = double.parse((custoUnit * qtdFinal).toStringAsFixed(2));
                            await DbHelper.registrarAvaria(
                              tipoItem: 'PRODUTO',
                              itemId: produto['id'],
                              itemNome: nomeProd,
                              quantidadePerdida: qtdFinal.toDouble(),
                              unidade: 'un',
                              custoEstimadoPerda: perdaCustoReal,
                              motivo: motivoAvaria,
                            );
                            await _carregarProdutos();
                          }

                          CloudSyncService.dataVersion.value++;
                          if (!ctx.mounted) return;
                          Navigator.pop(ctx);
                          if (mounted) {
                            final msg = switch (tipoBaixa) {
                              'VENDA' => pagoAgora
                                  ? 'Baixa de venda registrada (${qtdFinal}x $nomeProd) e lançada no caixa!'
                                  : 'Baixa registrada (${qtdFinal}x $nomeProd) em Financeiro → Pendentes de Pagamento!',
                              'USO_PROPRIO' => 'Baixa de Uso Próprio registrada (${qtdFinal}x $nomeProd)!',
                              'PRESENTE' => 'Baixa de Presente registrada (${qtdFinal}x $nomeProd)!',
                              _ => 'Baixa por avaria registrada (${qtdFinal}x $nomeProd)!',
                            };
                            ScaffoldMessenger.of(this.context).showSnackBar(
                              SnackBar(content: Text(msg), backgroundColor: confirmColor),
                            );
                          }
                        } finally {
                          if (ctx.mounted) setDlgState(() => isSaving = false);
                        }
                      },
                style: ElevatedButton.styleFrom(
                  backgroundColor: confirmColor,
                  foregroundColor: Colors.white,
                ),
                child: Text(confirmLabel),
              ),
            ],
          );
        },
      ),
    );
  }

  Map<String, dynamic> _parseFichaExtra(Map<String, dynamic> produto) {
    final raw = produto['fichaTecnicaJson']?.toString();
    if (raw == null || raw.trim().isEmpty) return {};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
    } catch (_) {}
    return {};
  }

  Future<void> _reabrirNaPrecificacao(Map<String, dynamic> produto) async {
    await PricingDraftState.loadFromCatalogProduct(produto);
    if (!mounted) return;
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const PricingCalculatorScreen()),
    );
    await _carregarProdutos();
  }

  Future<void> _abrirMontarConjunto({Map<String, dynamic>? existingKit}) async {
    final saved = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => BundleBuilderScreen(existingKit: existingKit)),
    );
    if (saved == true && mounted) {
      await _carregarProdutos();
      if (mounted) {
        setState(() {
          _filtroTipo = 'CONJUNTOS';
          _filtroEstoque = 'TODOS';
        });
      }
    }
  }

  Future<void> _venderConjunto(Map<String, dynamic> kit) async {
    final precoSugerido = (kit['precoVendaSugerido'] as num?)?.toDouble() ?? 0.0;
    final custoUnit = BundleService.extractProductCost(kit).custoUnitario;
    final kitItems = BundleService.extractPublicKitItems(kit);
    String tipoBaixa = 'VENDA'; // VENDA | USO_PROPRIO | PRESENTE
    final qtdCtrl = TextEditingController(text: '1');
    final valorCtrl = TextEditingController(text: precoSugerido.toStringAsFixed(2));
    final clienteCtrl = TextEditingController();
    final obsCtrl = TextEditingController();
    bool pagoAgora = true;
    bool lancarCustoCaixa = custoUnit > 0;
    bool isSaving = false;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDlgState) {
          final qtd = NumberParser.parseInt(qtdCtrl.text, 0);
          final invalido = qtd <= 0;
          final rawValPreview = NumberParser.parseDouble(valorCtrl.text, precoSugerido).clamp(0.0, 9999999.0);
          final totalVendaPreview = qtd > 0 ? double.parse((rawValPreview * qtd).toStringAsFixed(2)) : 0.0;
          final custoTotal = qtd > 0 ? double.parse((custoUnit * qtd).toStringAsFixed(2)) : 0.0;
          final Color confirmColor = tipoBaixa == 'USO_PROPRIO'
              ? const Color(0xFF7C3AED)
              : (tipoBaixa == 'PRESENTE'
                  ? const Color(0xFFEC4899)
                  : (pagoAgora ? const Color(0xFF16A34A) : AppColors.warningDark));
          final String confirmLabel = tipoBaixa == 'USO_PROPRIO'
              ? 'Confirmar Uso Próprio'
              : (tipoBaixa == 'PRESENTE'
                  ? 'Confirmar Presente'
                  : (pagoAgora ? 'Confirmar Venda' : 'Registrar Pendente'));
          final IconData confirmIcon = tipoBaixa == 'USO_PROPRIO'
              ? Icons.person_outline_rounded
              : (tipoBaixa == 'PRESENTE'
                  ? Icons.card_giftcard_rounded
                  : (pagoAgora ? Icons.point_of_sale_rounded : Icons.schedule_rounded));

          return AlertDialog(
            key: Key('dialog_baixa_kit_${kit['id']}'),
            title: Text('Dar Baixa • ${kit['nome'] ?? 'Kit'}'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Ao confirmar, o sistema dá baixa automática das peças e insumos do estoque:',
                    style: TextStyle(fontSize: 12.5, color: ctx.appTextSecondary),
                  ),
                  const SizedBox(height: 8),
                  for (final item in kitItems)
                    Text('• ${item.quantidade}x ${item.nome}', style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 12),
                  _buildBaixaModeSelector(
                    selected: tipoBaixa,
                    includeAvaria: false,
                    onSelected: (novo) => setDlgState(() => tipoBaixa = novo),
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    key: const Key('input_baixa_qtd'),
                    controller: qtdCtrl,
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(
                      labelText: 'Quantidade de conjuntos',
                      errorText: invalido ? 'Informe uma quantidade válida' : null,
                    ),
                    onChanged: (_) => setDlgState(() {}),
                  ),
                  const SizedBox(height: 10),
                  if (tipoBaixa == 'VENDA') ...[
                    TextFormField(
                      key: const Key('input_baixa_valor_unit'),
                      controller: valorCtrl,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(
                        labelText: 'Valor Unitário do Conjunto (R\$)',
                        prefixText: 'R\$ ',
                      ),
                      onChanged: (_) => setDlgState(() {}),
                    ),
                    const SizedBox(height: 10),
                    _buildBaixaClienteField(
                      controller: clienteCtrl,
                      onChanged: () => setDlgState(() {}),
                    ),
                    const SizedBox(height: 10),
                    _buildBaixaPagamentoSelector(
                      dialogCtx: context,
                      pagoAgora: pagoAgora,
                      valorTotal: totalVendaPreview,
                      onChanged: (v) => setDlgState(() => pagoAgora = v),
                    ),
                  ] else ...[
                    TextFormField(
                      key: const Key('input_baixa_obs'),
                      controller: obsCtrl,
                      decoration: InputDecoration(
                        labelText: tipoBaixa == 'PRESENTE'
                            ? 'Para quem / Observação (Opcional)'
                            : 'Observação (Opcional)',
                      ),
                    ),
                    const SizedBox(height: 8),
                    CheckboxListTile(
                      key: const Key('chk_baixa_lancar_caixa'),
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      value: lancarCustoCaixa,
                      activeColor: confirmColor,
                      title: Text(
                        tipoBaixa == 'PRESENTE'
                            ? 'Lançar custo no Caixa (Presente / Brinde)'
                            : 'Lançar custo no Caixa (Uso Próprio)',
                        style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                      ),
                      subtitle: Text(
                        'Custo estimado: ${_currencyFormat.format(custoTotal)}',
                        style: TextStyle(fontSize: 11.5, color: context.appTextSecondary),
                      ),
                      onChanged: (v) => setDlgState(() => lancarCustoCaixa = v ?? false),
                    ),
                  ],
                ],
              ),
            ),
            actions: [
              TextButton(onPressed: isSaving ? null : () => Navigator.pop(ctx), child: const Text('Cancelar')),
              ElevatedButton.icon(
                key: const Key('btn_confirmar_baixa_catalogo'),
                onPressed: (invalido || isSaving)
                    ? null
                    : () async {
                        setDlgState(() => isSaving = true);
                        try {
                          final qtdFinal = qtd.clamp(1, 999);
                          final rawValUnit = NumberParser.parseDouble(valorCtrl.text, precoSugerido);
                          final valUnit = rawValUnit.clamp(0.0, 9999999.0);
                          await BundleService.registrarBaixaConjunto(
                            kitProduto: kit,
                            quantidadeKits: qtdFinal,
                            tipoBaixa: tipoBaixa,
                            valorUnitarioKit: valUnit,
                            lancarCustoNoCaixa: lancarCustoCaixa,
                            observacoes: obsCtrl.text.trim(),
                            clienteNome: tipoBaixa == 'VENDA' ? clienteCtrl.text.trim() : null,
                            statusPagamento: pagoAgora ? 'PAGO' : 'PENDENTE',
                          );
                          CloudSyncService.dataVersion.value++;
                          if (!ctx.mounted) return;
                          Navigator.pop(ctx);
                          await _carregarProdutos();
                          if (mounted) {
                            final msg = switch (tipoBaixa) {
                              'USO_PROPRIO' => 'Uso Próprio registrado: ${qtdFinal}x ${kit['nome']}!',
                              'PRESENTE' => 'Presente registrado: ${qtdFinal}x ${kit['nome']}!',
                              _ => pagoAgora
                                  ? 'Venda registrada: ${qtdFinal}x ${kit['nome']} (${_currencyFormat.format(valUnit * qtdFinal)})!'
                                  : 'Baixa registrada: ${qtdFinal}x ${kit['nome']} em Financeiro → Pendentes de Pagamento!',
                            };
                            ScaffoldMessenger.of(this.context).showSnackBar(
                              SnackBar(content: Text(msg), backgroundColor: confirmColor),
                            );
                          }
                        } finally {
                          if (ctx.mounted) setDlgState(() => isSaving = false);
                        }
                      },
                icon: Icon(confirmIcon, size: 18),
                label: Text(confirmLabel),
                style: ElevatedButton.styleFrom(
                  backgroundColor: confirmColor,
                  foregroundColor: Colors.white,
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  /// Remove gramaturas de lote (ex.: "150.66g") para exibição limpa ao cliente no catálogo unitário.
  String _limparPesosLoteMateriais(String raw) {
    return raw
        .replaceAll(RegExp(r'\s+\d+(?:[.,]\d+)?\s*g\b', caseSensitive: false), '')
        .replaceAll(RegExp(r'\s{2,}'), ' ')
        .trim();
  }

  Future<void> _enviarOrcamentoDoCatalogo(Map<String, dynamic> produto) async {
    final extra = _parseFichaExtra(produto);
    final isKit = extra['isKit'] == true;
    final kitItems = isKit ? BundleService.extractPublicKitItems(produto) : const <PublicQuoteKitItem>[];
    final valorOriginalSoma = (extra['valorOriginalSoma'] as num?)?.toDouble();
    final SlicerTechnicalSheet? tech = extra['techSheet'] is Map
        ? SlicerTechnicalSheet.fromMap(Map<String, dynamic>.from(extra['techSheet'] as Map))
        : null;
    final thumbBytes = _decodeThumbnail(extra);
    final pecas = ((produto['quantidadePecasNaMesa'] as num?)?.toInt() ?? 1).clamp(1, 9999);
    final estoque = OrderWorkflowService.getAvailableStock(produto, _produtos, allInsumos: _todosInsumos);
    final precoUnit = (produto['precoVendaSugerido'] as num?)?.toDouble() ?? 0.0;
    // Itens do catálogo sempre compartilham o valor unitário do item (ou do conjunto),
    // nunca multiplicado pela quantidade do lote de impressão na mesa!
    final valorCompartilhado = precoUnit;

    String materiaisResumo = (extra['resumoMateriais'] ?? '').toString().trim();
    if (materiaisResumo.isEmpty) {
      final prodId = produto['id']?.toString();
      final prodFils = (await DbHelper.getAll('produto_filamentos'))
          .where((pf) => pf['produtoId']?.toString() == prodId)
          .toList();
      if (prodFils.isNotEmpty) {
        final allFils = await DbHelper.getAll('filamentos');
        final parts = <String>[];
        for (final pf in prodFils) {
          final match = allFils.where((f) => f['id']?.toString() == pf['filamentoId']?.toString());
          if (match.isNotEmpty) {
            final f = match.first;
            if (!isKit && pecas > 1) {
              parts.add('${f['marca']} - ${f['corNome']} (${f['material']})');
            } else {
              final g = (pf['pesoUtilizadoGramas'] as num?)?.toDouble() ?? 0.0;
              parts.add('${f['marca']} - ${f['corNome']} (${f['material']}) ${g.toStringAsFixed(2)}g');
            }
          }
        }
        materiaisResumo = parts.join(', ');
      }
    } else if (!isKit && pecas > 1) {
      materiaisResumo = _limparPesosLoteMateriais(materiaisResumo);
    }

    if (!mounted) return;
    final validadeDias = _validadePadraoDias;
    final nomeProjeto = (produto['nome'] ?? 'Projeto 3D').toString();
    final tempoMesa = (produto['tempoImpressaoMinutos'] as num?)?.toInt() ?? 0;
    final tempoExibido = (!isKit && pecas > 1 && tempoMesa > 0)
        ? (tempoMesa / pecas).round().clamp(1, 999999)
        : tempoMesa;

    final exportData = QuoteExportData(
      projeto: nomeProjeto,
      materiaisResumo: materiaisResumo,
      tempoMinutos: tempoExibido,
      valorFinal: valorCompartilhado,
      valorOriginalSemDesconto:
          (isKit && valorOriginalSoma != null && valorOriginalSoma > valorCompartilhado + 0.01)
              ? valorOriginalSoma
              : null,
      kitItems: kitItems,
      canalNome: (extra['canalNome'] ?? 'Venda Direta').toString(),
      formaPagamento: (extra['formaPagamento'] ?? 'Pix').toString(),
      validadeDias: validadeDias,
      quantidadePecas: 1,
      valorUnitario: null,
      alturaMm: tech?.maxHeightMm,
      thumbnailBytes: thumbBytes,
      isCatalogItem: true,
      estoqueDisponivel: estoque,
    );

    await QuoteExportService.showExportBottomSheet(
      context,
      exportData,
      onPrepareInteractiveLink: () async {
        final created = await OrderWorkflowService.createQuoteFromCatalogProduct(
          produto: produto,
          valorTotal: valorCompartilhado,
          descontoAplicado: (isKit && valorOriginalSoma != null)
              ? (valorOriginalSoma - valorCompartilhado).clamp(0.0, valorOriginalSoma)
              : 0.0,
          validadeDias: validadeDias,
          quantidadePecas: 1,
          thumbnailBytes: thumbBytes,
          observacoes:
              'Item: $nomeProjeto | Estoque: $estoque un | ${materiaisResumo.isNotEmpty ? "Filamentos: $materiaisResumo | " : ""}Tempo: $tempoExibido min',
        );
        return exportData.copyWith(vendaId: created.vendaId, codigoOrcamento: created.codigoOrcamento);
      },
    );
  }

  Future<void> _renomearProduto(Map<String, dynamic> produto) async {
    final nomeAtual = (produto['nome'] ?? '').toString();
    final nomeCtrl = TextEditingController(text: nomeAtual);
    String? erro;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDlgState) {
          Future<void> salvar() async {
            final novoNome = nomeCtrl.text.trim();
            if (novoNome.isEmpty) {
              setDlgState(() => erro = 'Informe um nome para o item.');
              return;
            }
            final prodId = produto['id']?.toString() ?? '';
            final updated = Map<String, dynamic>.from(produto);
            updated['nome'] = novoNome;
            await DbHelper.update('produtos', updated, prodId);

            // Mantém o nome sincronizado em Conjuntos/Kits que contenham esta peça
            for (final outro in _produtos) {
              if (outro['id']?.toString() == prodId) continue;
              final extraOutro = _parseFichaExtra(outro);
              if (extraOutro['isKit'] != true) continue;
              final rawItems = extraOutro['kitItems'];
              if (rawItems is! List) continue;
              bool alterouKit = false;
              final novosItens = <Map<String, dynamic>>[];
              for (final raw in rawItems) {
                if (raw is! Map) continue;
                final m = Map<String, dynamic>.from(raw);
                if (m['produtoId']?.toString() == prodId) {
                  m['nome'] = novoNome;
                  alterouKit = true;
                }
                novosItens.add(m);
              }
              if (alterouKit) {
                final updatedExtra = Map<String, dynamic>.from(extraOutro);
                updatedExtra['kitItems'] = novosItens;
                updatedExtra['resumoMateriais'] =
                    'Conjunto: ${novosItens.map((i) => "${i['quantidade'] ?? 1}x ${i['nome']}").join(" + ")}';
                final kitUpdated = Map<String, dynamic>.from(outro);
                kitUpdated['fichaTecnicaJson'] = jsonEncode(updatedExtra);
                await DbHelper.update('produtos', kitUpdated, outro['id'].toString());
              }
            }

            CloudSyncService.dataVersion.value++;
            await _carregarProdutos(silent: true);
            if (!ctx.mounted) return;
            Navigator.pop(ctx);
            if (mounted) {
              ScaffoldMessenger.of(this.context).showSnackBar(
                SnackBar(
                  content: Text('Nome atualizado para "$novoNome"!'),
                  backgroundColor: AppColors.success,
                ),
              );
            }
          }

          return AlertDialog(
            title: const Row(
              children: [
                Icon(Icons.drive_file_rename_outline_rounded, color: AppColors.primary),
                SizedBox(width: 8),
                Expanded(child: Text('Renomear Item do Catálogo')),
              ],
            ),
            content: TextFormField(
              key: const Key('input_novo_nome_produto'),
              controller: nomeCtrl,
              autofocus: true,
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(
                labelText: 'Nome do produto',
                errorText: erro,
                prefixIcon: const Icon(Icons.label_outline_rounded),
              ),
              onChanged: (_) {
                if (erro != null) setDlgState(() => erro = null);
              },
              onFieldSubmitted: (_) => salvar(),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancelar'),
              ),
              ElevatedButton.icon(
                key: const Key('btn_confirmar_renomear_produto'),
                onPressed: salvar,
                icon: const Icon(Icons.check_rounded, size: 18),
                label: const Text('Salvar Nome'),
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

  Future<void> _escolherFotoRapidaProduto(Map<String, dynamic> produto) async {
    final choice = await showPhotoSourceChooser(
      context,
      title: 'Foto • ${produto['nome'] ?? 'Produto'}',
      showPasteOption: true,
    );
    if (choice == null || !mounted) return;

    Uint8List? bytes;
    if (choice == 'CAMERA') {
      bytes = await ImagePasteService.captureImageFromCamera();
    } else if (choice == 'GALLERY') {
      bytes = await ImagePasteService.pickImageFromGallery();
    } else if (choice == 'PASTE') {
      bytes = await ImagePasteService.pasteImageFromClipboard();
    }
    if (bytes == null || bytes.isEmpty || !mounted) return;

    final extra = _parseFichaExtra(produto);
    final updatedExtra = Map<String, dynamic>.from(extra);
    final encoded = ImagePasteService.encodeBase64IfValid(bytes);
    if (encoded == null) return;
    updatedExtra['thumbnailBase64'] = encoded;
    final updatedProd = Map<String, dynamic>.from(produto);
    updatedProd['fichaTecnicaJson'] = jsonEncode(updatedExtra);
    await DbHelper.update('produtos', updatedProd, produto['id']);
    await _carregarProdutos(silent: true);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Foto do produto salva no catálogo!'),
          backgroundColor: AppColors.success,
        ),
      );
    }
  }

  Future<void> _editarFotoProduto(Map<String, dynamic> produto) async {
    final extra = _parseFichaExtra(produto);
    Uint8List? fotoBytes = _decodeThumbnail(extra);

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDlgState) => AlertDialog(
          title: Row(
            children: [
              const Icon(Icons.photo_camera_outlined, color: AppColors.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Foto • ${produto['nome'] ?? 'Produto'}',
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          content: SizedBox(
            width: 440,
            child: ProjectPhotoPickerCard(
              imageBytes: fotoBytes,
              title: 'Foto do Produto no Catálogo',
              subtitle: 'Dê Ctrl+V para colar um print/foto da peça impressa ou escolha da galeria.',
              onChanged: (bytes) => setDlgState(() => fotoBytes = bytes),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancelar'),
            ),
            ElevatedButton.icon(
              key: const Key('btn_salvar_foto_produto'),
              onPressed: () async {
                final updatedExtra = Map<String, dynamic>.from(extra);
                final encoded = ImagePasteService.encodeBase64IfValid(fotoBytes);
                if (encoded != null) {
                  updatedExtra['thumbnailBase64'] = encoded;
                } else {
                  updatedExtra.remove('thumbnailBase64');
                }
                final updatedProd = Map<String, dynamic>.from(produto);
                updatedProd['fichaTecnicaJson'] = jsonEncode(updatedExtra);
                await DbHelper.update('produtos', updatedProd, produto['id']);
                if (!ctx.mounted) return;
                Navigator.pop(ctx);
                await _carregarProdutos();
                if (mounted) {
                  ScaffoldMessenger.of(this.context).showSnackBar(
                    const SnackBar(
                      content: Text('Foto do produto atualizada no catálogo!'),
                      backgroundColor: AppColors.success,
                    ),
                  );
                }
              },
              icon: const Icon(Icons.save_rounded, size: 18),
              label: const Text('Salvar Foto'),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primary,
                foregroundColor: Colors.white,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _duplicarProduto(Map<String, dynamic> produto) async {
    final origId = produto['id']?.toString() ?? '';
    final nomeAtual = (produto['nome'] ?? 'Produto 3D').toString().trim();
    final novoNome = '$nomeAtual (Cópia)';
    final stamp = DateTime.now().millisecondsSinceEpoch;
    final novoId = 'prod_${stamp}_dup';
    final novoCodigo = '3D-${stamp.toString().substring(stamp.toString().length - 6)}';

    final copia = Map<String, dynamic>.from(produto);
    copia['id'] = novoId;
    copia['nome'] = novoNome;
    copia['codigoBarrasProduto'] = novoCodigo;
    copia['estoqueProntoUnidades'] = 0;
    await DbHelper.insert('produtos', copia);

    // Clona a receita de filamentos e insumos vinculada à peça original
    final prodFils = (await DbHelper.getAll('produto_filamentos'))
        .where((pf) => pf['produtoId']?.toString() == origId)
        .toList();
    for (int i = 0; i < prodFils.length; i++) {
      final pf = Map<String, dynamic>.from(prodFils[i]);
      pf['id'] = 'pf_${stamp}_${i}_dup';
      pf['produtoId'] = novoId;
      await DbHelper.insert('produto_filamentos', pf);
    }

    final prodIns = (await DbHelper.getAll('produto_insumos'))
        .where((pi) => pi['produtoId']?.toString() == origId)
        .toList();
    for (int i = 0; i < prodIns.length; i++) {
      final pi = Map<String, dynamic>.from(prodIns[i]);
      pi['id'] = 'pi_${stamp}_${i}_dup';
      pi['produtoId'] = novoId;
      await DbHelper.insert('produto_insumos', pi);
    }

    CloudSyncService.dataVersion.value++;
    await _carregarProdutos(silent: true);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('"$novoNome" criado no catálogo com estoque inicial 0!'),
          backgroundColor: AppColors.success,
        ),
      );
    }
  }

  Future<void> _abrirLinkModelo(String rawUrl) async {
    final trimmed = rawUrl.trim();
    if (trimmed.isEmpty) return;
    final lower = trimmed.toLowerCase();
    // Bloqueia esquemas perigosos (javascript:, data:, file:, vbscript:, etc.)
    if (RegExp(r'^[a-z][a-z0-9+\-.]*:').hasMatch(lower) &&
        !lower.startsWith('http://') &&
        !lower.startsWith('https://')) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Link inválido. Use apenas endereços HTTP ou HTTPS.'),
            backgroundColor: AppColors.dangerDark,
          ),
        );
      }
      return;
    }
    final normalized = (lower.startsWith('http://') || lower.startsWith('https://'))
        ? trimmed
        : 'https://$trimmed';
    final uri = Uri.tryParse(normalized);
    if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https') || uri.host.isEmpty) {
      return;
    }
    final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!ok && mounted) {
      await Clipboard.setData(ClipboardData(text: normalized));
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Link do modelo copiado para a área de transferência!'),
          backgroundColor: AppColors.primary,
        ),
      );
    }
  }

  Future<void> _abrirArquivoLocal3mf(String path) async {
    final clean = path.trim();
    if (clean.isEmpty) return;
    if (kIsWeb) {
      await Clipboard.setData(ClipboardData(text: clean));
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Caminho do arquivo .3MF copiado! Cole no Explorador/Bambu Studio.'),
            backgroundColor: AppColors.primary,
          ),
        );
      }
      return;
    }
    final uri = Uri.file(clean);
    final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!ok && mounted) {
      await Clipboard.setData(ClipboardData(text: clean));
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Não foi possível abrir diretamente. Caminho .3MF copiado!'),
          backgroundColor: AppColors.warningDark,
        ),
      );
    }
  }

  Future<void> _editarBibliotecaModelo3D(Map<String, dynamic> produto) async {
    final linkCtrl = TextEditingController(
      text: (produto['linkModeloOriginal'] ?? '').toString(),
    );
    final arquivoNomeCtrl = TextEditingController(
      text: (produto['arquivoFatiadoNome'] ?? '').toString(),
    );
    final pathLocalCtrl = TextEditingController(
      text: (produto['arquivoFatiadoPathLocal'] ?? '').toString(),
    );

    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        key: const Key('dialog_biblioteca_modelo_3d'),
        title: const Row(
          children: [
            Icon(Icons.folder_special_rounded, color: AppColors.primary),
            SizedBox(width: 8),
            Expanded(child: Text('Biblioteca .3MF & Link do Modelo')),
          ],
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Vincule o link do modelo (MakerWorld, Printables, Drive) ou o arquivo .3MF local para reabrir rapidamente no Bambu Studio.',
                style: TextStyle(fontSize: 12.5, color: context.appTextSecondary),
              ),
              const SizedBox(height: 12),
              TextFormField(
                key: const Key('input_link_modelo_3d'),
                controller: linkCtrl,
                keyboardType: TextInputType.url,
                decoration: const InputDecoration(
                  labelText: 'Link do modelo (MakerWorld / Drive)',
                  hintText: 'https://makerworld.com/models/...',
                  prefixIcon: Icon(Icons.link_rounded),
                ),
              ),
              const SizedBox(height: 10),
              TextFormField(
                key: const Key('input_nome_arquivo_3mf'),
                controller: arquivoNomeCtrl,
                decoration: const InputDecoration(
                  labelText: 'Nome do arquivo .3MF / projeto',
                  hintText: 'Ex: Mini_Jesus_PLA_AMS.3mf',
                  prefixIcon: Icon(Icons.insert_drive_file_outlined),
                ),
              ),
              const SizedBox(height: 10),
              TextFormField(
                key: const Key('input_path_3mf_local'),
                controller: pathLocalCtrl,
                decoration: const InputDecoration(
                  labelText: 'Caminho local do .3MF (PC / Bambu Studio)',
                  hintText: r'Ex: D:\Modelos3D\Mini_Jesus.3mf',
                  prefixIcon: Icon(Icons.desktop_windows_rounded),
                ),
              ),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: () async {
                  final files = await FilePicker.pickFiles(
                    type: FileType.custom,
                    allowedExtensions: ['3mf', 'stl', 'gcode'],
                  );
                  if (files.isEmpty) return;
                  final f = files.first;
                  if (f.name.isNotEmpty) arquivoNomeCtrl.text = f.name;
                  if (!kIsWeb && f.path != null && f.path!.isNotEmpty) {
                    pathLocalCtrl.text = f.path!;
                  }
                },
                icon: const Icon(Icons.folder_open_rounded, size: 18),
                label: const Text('Selecionar arquivo .3MF'),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancelar'),
          ),
          ElevatedButton.icon(
            key: const Key('btn_salvar_biblioteca_modelo_3d'),
            onPressed: () async {
              final updated = Map<String, dynamic>.from(produto);
              updated['linkModeloOriginal'] = linkCtrl.text.trim();
              updated['arquivoFatiadoNome'] = arquivoNomeCtrl.text.trim();
              updated['arquivoFatiadoPathLocal'] = pathLocalCtrl.text.trim();
              await DbHelper.update('produtos', updated, produto['id'].toString());
              CloudSyncService.dataVersion.value++;
              await _carregarProdutos(silent: true);
              if (!ctx.mounted) return;
              Navigator.pop(ctx);
              if (mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text('Vínculo .3MF / link do modelo salvo com sucesso!'),
                    backgroundColor: AppColors.success,
                  ),
                );
              }
            },
            icon: const Icon(Icons.save_rounded, size: 18),
            label: const Text('Salvar Vínculo'),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary,
              foregroundColor: Colors.white,
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _abrirModalDesmontarConjunto(Map<String, dynamic> produto) async {
    final estoqueAtual = ((produto['estoqueProntoUnidades'] as num?)?.toInt() ?? 0).clamp(0, 999999);
    if (estoqueAtual <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Sem unidades prontas em prateleira para desmontar e devolver insumos ao estoque.'),
          backgroundColor: AppColors.warningDark,
        ),
      );
      return;
    }

    final pecasMesa = ((produto['quantidadePecasNaMesa'] as num?)?.toInt() ?? 1).clamp(1, 9999);
    final acessorios = BundleService.extractAccessoryLinksForProduct(
      produto,
      allProdutoInsumos: _produtoInsumos,
      allInsumos: _todosInsumos,
    );
    final sugestaoNome = BundleService.sugerirNomePecaDesmontada((produto['nome'] ?? 'Peça 3D').toString());
    final sugestaoPreco = BundleService.sugerirPrecoPecaDesmontada(produto, acessorios);

    final pecasExistentes = _produtos
        .where((p) => p['id']?.toString() != produto['id']?.toString() && !_isConjunto(p))
        .toList();
    String? pecaMatchId;
    for (final p in pecasExistentes) {
      if ((p['nome'] ?? '').toString().trim().toLowerCase() == sugestaoNome.trim().toLowerCase()) {
        pecaMatchId = p['id']?.toString();
        break;
      }
    }

    String modoDestino = pecaMatchId != null ? 'EXISTENTE' : 'NOVA';
    String? pecaExistenteSelecionadaId =
        pecaMatchId ?? (pecasExistentes.isNotEmpty ? pecasExistentes.first['id']?.toString() : null);
    final qtdCtrl = TextEditingController(text: '1');
    final nomePecaCtrl = TextEditingController(text: sugestaoNome);
    final precoPecaCtrl = TextEditingController(text: sugestaoPreco.precoSugerido.toStringAsFixed(2));
    bool removerConjuntoSeZerar = false;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDlgState) {
          final qtd = NumberParser.parseInt(qtdCtrl.text, 0);
          final excede = qtd > estoqueAtual;
          final zerou = qtd == estoqueAtual && estoqueAtual > 0;
          final nomeInvalido = modoDestino == 'NOVA' && nomePecaCtrl.text.trim().isEmpty;
          final destinoInvalido = modoDestino == 'EXISTENTE' && pecaExistenteSelecionadaId == null;
          final invalido = qtd <= 0 || excede || nomeInvalido || destinoInvalido;

          return AlertDialog(
            key: Key('dialog_desmontar_conjunto_${produto['id']}'),
            title: Row(
              children: [
                const Icon(Icons.call_split_rounded, color: AppColors.purple),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Desmontar • ${produto['nome'] ?? 'Conjunto'}',
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
            content: SizedBox(
              width: 440,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'Disponível montado na prateleira: $estoqueAtual un. Ao desmontar, o insumo volta para Insumos e a impressão 3D vai para Peças.',
                      style: TextStyle(fontSize: 12.5, color: context.appTextSecondary),
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      key: const Key('input_desmontar_qtd'),
                      controller: qtdCtrl,
                      keyboardType: TextInputType.number,
                      decoration: InputDecoration(
                        labelText: 'Quantidade de unidades para desmontar',
                        errorText: excede
                            ? 'Máximo disponível: $estoqueAtual un'
                            : (qtd <= 0 ? 'Informe uma quantidade válida' : null),
                      ),
                      onChanged: (_) => setDlgState(() {}),
                    ),
                    if (estoqueAtual > 1) ...[
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        children: [
                          ActionChip(
                            label: const Text('1 un', style: TextStyle(fontSize: 11.5)),
                            onPressed: () => setDlgState(() => qtdCtrl.text = '1'),
                          ),
                          ActionChip(
                            label: Text('Todas ($estoqueAtual un)', style: const TextStyle(fontSize: 11.5)),
                            onPressed: () => setDlgState(() => qtdCtrl.text = estoqueAtual.toString()),
                          ),
                        ],
                      ),
                    ],
                    if (acessorios.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: context.appTint(AppColors.cyan, lightAlpha: 0.08, darkAlpha: 0.18),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: context.appTintBorder(AppColors.cyan)),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Row(
                              children: [
                                Icon(Icons.extension_outlined, size: 16, color: AppColors.cyan),
                                SizedBox(width: 6),
                                Text(
                                  'Volta para Catálogo → Insumos:',
                                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800),
                                ),
                              ],
                            ),
                            const SizedBox(height: 4),
                            for (final a in acessorios)
                              Padding(
                                padding: const EdgeInsets.only(left: 4, top: 2),
                                child: Text(
                                  a.existeNoEstoque
                                      ? '• +${qtd > 0 ? a.quantidadeParaUnidades(qtd, pecasMesa) : 0}x ${a.nome}'
                                      : '• ${a.nome} (insumo não encontrado no estoque)',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: a.existeNoEstoque ? context.appTextPrimary : AppColors.warningDark,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: context.appTint(AppColors.primary, lightAlpha: 0.07, darkAlpha: 0.16),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: context.appTintBorder(AppColors.primary)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              Icon(Icons.view_in_ar_outlined, size: 16, color: context.appPrimary),
                              const SizedBox(width: 6),
                              const Expanded(
                                child: Text(
                                  'Impressão 3D → Catálogo (Peças):',
                                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800),
                                ),
                              ),
                            ],
                          ),
                          if (pecasExistentes.isNotEmpty) ...[
                            const SizedBox(height: 8),
                            SegmentedButton<String>(
                              segments: const [
                                ButtonSegment(value: 'NOVA', label: Text('Nova Peça')),
                                ButtonSegment(value: 'EXISTENTE', label: Text('Peça Existente')),
                              ],
                              selected: {modoDestino},
                              onSelectionChanged: (sel) => setDlgState(() => modoDestino = sel.first),
                            ),
                          ],
                          const SizedBox(height: 10),
                          if (modoDestino == 'NOVA') ...[
                            TextFormField(
                              key: const Key('input_desmontar_nome_peca'),
                              controller: nomePecaCtrl,
                              textCapitalization: TextCapitalization.sentences,
                              decoration: InputDecoration(
                                labelText: 'Nome da Peça (em Peças)',
                                isDense: true,
                                errorText: nomeInvalido ? 'Informe um nome para a peça' : null,
                              ),
                              onChanged: (_) => setDlgState(() {}),
                            ),
                            const SizedBox(height: 8),
                            TextFormField(
                              key: const Key('input_desmontar_preco_peca'),
                              controller: precoPecaCtrl,
                              keyboardType: const TextInputType.numberWithOptions(decimal: true),
                              decoration: InputDecoration(
                                labelText: 'Preço Unitário da Peça sem acessório (R\$)',
                                prefixText: 'R\$ ',
                                isDense: true,
                                helperText:
                                    'Custo estimado sem acessório: ${_currencyFormat.format(sugestaoPreco.custoUnitarioSemAcessorios)}',
                              ),
                            ),
                          ] else ...[
                            DropdownButtonFormField<String>(
                              key: const Key('dropdown_desmontar_peca_existente'),
                              value: pecaExistenteSelecionadaId,
                              isExpanded: true,
                              decoration: const InputDecoration(
                                labelText: 'Somar estoque em qual peça?',
                                isDense: true,
                              ),
                              items: pecasExistentes
                                  .map((p) => DropdownMenuItem<String>(
                                        value: p['id']?.toString(),
                                        child: Text(
                                          '${p['nome']} (${(p['estoqueProntoUnidades'] as num?)?.toInt() ?? 0} un)',
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ))
                                  .toList(),
                              onChanged: (v) => setDlgState(() => pecaExistenteSelecionadaId = v),
                            ),
                          ],
                        ],
                      ),
                    ),
                    if (zerou) ...[
                      const SizedBox(height: 8),
                      CheckboxListTile(
                        key: const Key('chk_desmontar_remover_conjunto'),
                        contentPadding: EdgeInsets.zero,
                        dense: true,
                        controlAffinity: ListTileControlAffinity.leading,
                        value: removerConjuntoSeZerar,
                        title: const Text(
                          'Remover este conjunto do catálogo ao zerar',
                          style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                        ),
                        subtitle: Text(
                          'Desmarcado: mantém o conjunto salvo com 0 un (sob encomenda).',
                          style: TextStyle(fontSize: 11.5, color: context.appTextSecondary),
                        ),
                        onChanged: (v) => setDlgState(() => removerConjuntoSeZerar = v ?? false),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancelar'),
              ),
              ElevatedButton.icon(
                key: const Key('btn_confirmar_desmontar_conjunto'),
                onPressed: invalido
                    ? null
                    : () async {
                        final res = await BundleService.desmontarProdutoComAcessorio(
                          produto: produto,
                          quantidadeDesmontar: qtd,
                          destinoPecaExistenteId: modoDestino == 'EXISTENTE' ? pecaExistenteSelecionadaId : null,
                          nomeNovaPeca: modoDestino == 'NOVA' ? nomePecaCtrl.text.trim() : null,
                          precoNovaPeca: modoDestino == 'NOVA'
                              ? NumberParser.parseDouble(precoPecaCtrl.text, sugestaoPreco.precoSugerido)
                              : null,
                          removerConjuntoSeZerar: zerou && removerConjuntoSeZerar,
                        );
                        _notificarMudancaGlobal();
                        if (!ctx.mounted) return;
                        Navigator.pop(ctx);
                        await _carregarProdutos();
                        if (mounted) {
                          final insResumo = res.insumosDevolvidos.values
                              .map((e) => '+${e.quantidade}x ${e.nome}')
                              .join(', ');
                          final msg = insResumo.isNotEmpty
                              ? 'Desmontado! $insResumo voltou p/ Insumos e +${res.quantidadeDesmontada}x "${res.pecaDestinoNome}" foi p/ Peças.'
                              : 'Desmontado! +${res.quantidadeDesmontada}x "${res.pecaDestinoNome}" enviado p/ Peças.';
                          ScaffoldMessenger.of(this.context).showSnackBar(
                            SnackBar(
                              content: Text(msg),
                              backgroundColor: AppColors.success,
                            ),
                          );
                        }
                      },
                icon: const Icon(Icons.call_split_rounded, size: 18),
                label: const Text('Confirmar Desmontagem'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.purple,
                  foregroundColor: Colors.white,
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _excluirProduto(Map<String, dynamic> produto) async {
    final prodId = (produto['id'] ?? '').toString();
    final nomeProd = (produto['nome'] ?? 'este produto').toString();

    // 1. Kits montados no Montar Conjunto apenas agrupam itens existentes (não dão baixa na montagem)
    if (BundleService.isKitProduct(produto)) {
      final ok = await showConfirmDeleteDialog(
        context,
        title: 'Excluir Conjunto do Catálogo?',
        message:
            'Deseja remover o conjunto "$nomeProd" do catálogo? As peças 3D e insumos que o compõem permanecem intactos no Catálogo e no Estoque.',
      );
      if (!ok) return;
      await DbHelper.delete('produtos', prodId);
      _notificarMudancaGlobal();
      await _carregarProdutos();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Conjunto "$nomeProd" removido do catálogo.'),
            backgroundColor: AppColors.dangerDark,
          ),
        );
      }
      return;
    }

    // 2. Produto individual ou Conjunto montado com insumo via Precificação
    final estoqueAtual = ((produto['estoqueProntoUnidades'] as num?)?.toInt() ?? 0).clamp(0, 999999);
    final pecasMesa = ((produto['quantidadePecasNaMesa'] as num?)?.toInt() ?? 1).clamp(1, 9999);
    final pesoPurgaMesa = (produto['pesoPurgaSuporteGramas'] as num?)?.toDouble() ?? 0.0;

    final acessorios = BundleService.extractAccessoryLinksForProduct(
      produto,
      allProdutoInsumos: _produtoInsumos,
      allInsumos: _todosInsumos,
    ).where((a) => a.existeNoEstoque).toList();

    final Map<String, double> mapaFilsEstorno = {};
    if (estoqueAtual > 0) {
      final prodFils = _produtoFilamentos.where((pf) => pf['produtoId']?.toString() == prodId).toList();
      final extra = _parseFichaExtra(produto);
      final fator = estoqueAtual / pecasMesa;
      bool purgaAplicada = false;

      if (prodFils.isNotEmpty) {
        for (final pf in prodFils) {
          final fId = (pf['filamentoId'] ?? '').toString();
          double peso = (pf['pesoUtilizadoGramas'] as num?)?.toDouble() ?? 0.0;
          if (fId.isEmpty || fId.startsWith('manual_') || peso <= 0) continue;
          if (!purgaAplicada && pesoPurgaMesa > 0) {
            peso += pesoPurgaMesa;
            purgaAplicada = true;
          }
          mapaFilsEstorno[fId] = (mapaFilsEstorno[fId] ?? 0.0) + (peso * fator);
        }
      } else if (extra['filamentosSnapshot'] is List) {
        for (final raw in (extra['filamentosSnapshot'] as List)) {
          if (raw is! Map) continue;
          final fId = (raw['filamentoId'] ?? '').toString();
          double peso = (raw['pesoGramas'] as num?)?.toDouble() ?? 0.0;
          if (fId.isEmpty || fId.startsWith('manual_') || peso <= 0) continue;
          if (!purgaAplicada && pesoPurgaMesa > 0) {
            peso += pesoPurgaMesa;
            purgaAplicada = true;
          }
          mapaFilsEstorno[fId] = (mapaFilsEstorno[fId] ?? 0.0) + (peso * fator);
        }
      }
    }

    final hasDevolucaoOpcao = estoqueAtual > 0 && (acessorios.isNotEmpty || mapaFilsEstorno.isNotEmpty);

    if (!hasDevolucaoOpcao) {
      final ok = await showConfirmDeleteDialog(
        context,
        title: 'Excluir Produto do Catálogo?',
        message:
            'Deseja remover "$nomeProd" permanentemente do catálogo? A ficha técnica salva será apagada.',
      );
      if (!ok) return;
      await DbHelper.deleteProdutoComReceita(prodId);
      _notificarMudancaGlobal();
      await _carregarProdutos();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('"$nomeProd" removido do catálogo.'),
            backgroundColor: AppColors.dangerDark,
          ),
        );
      }
      return;
    }

    bool devolverInsumos = acessorios.isNotEmpty;
    bool devolverFilamentos = false;
    final totalGramasEstorno = mapaFilsEstorno.values.fold<double>(0.0, (s, g) => s + g);

    final confirmado = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDlgState) => AlertDialog(
          key: Key('dialog_excluir_produto_$prodId'),
          title: const Row(
            children: [
              Icon(Icons.delete_outline_rounded, color: AppColors.danger),
              SizedBox(width: 8),
              Expanded(child: Text('Excluir Produto do Catálogo?')),
            ],
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Deseja remover "$nomeProd" ($estoqueAtual un em prateleira) permanentemente do catálogo?',
                  style: TextStyle(fontSize: 13, color: context.appTextPrimary),
                ),
                if (acessorios.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: context.appTint(AppColors.info, lightAlpha: 0.08, darkAlpha: 0.16),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: context.appTintBorder(AppColors.info)),
                    ),
                    child: const Text(
                      'Dica: se quiser manter a impressão 3D em Peças e devolver o insumo, cancele aqui e use "Desmontar".',
                      style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600),
                    ),
                  ),
                  const SizedBox(height: 8),
                  CheckboxListTile(
                    key: const Key('chk_excluir_devolver_insumos'),
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    controlAffinity: ListTileControlAffinity.leading,
                    value: devolverInsumos,
                    title: const Text(
                      'Devolver insumos acessórios ao Estoque',
                      style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                    ),
                    subtitle: Text(
                      acessorios
                          .map((a) => '+${a.quantidadeParaUnidades(estoqueAtual, pecasMesa)}x ${a.nome}')
                          .join(', '),
                      style: TextStyle(fontSize: 11.5, color: context.appTextSecondary),
                    ),
                    onChanged: (v) => setDlgState(() => devolverInsumos = v ?? false),
                  ),
                ],
                if (mapaFilsEstorno.isNotEmpty) ...[
                  CheckboxListTile(
                    key: const Key('chk_excluir_devolver_filamentos'),
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    controlAffinity: ListTileControlAffinity.leading,
                    value: devolverFilamentos,
                    title: Text(
                      'Estornar filamentos (+${totalGramasEstorno.toStringAsFixed(2)}g) aos carretéis',
                      style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                    ),
                    subtitle: Text(
                      'Marque apenas se foi salvo por engano e a peça não chegou a ser impressa.',
                      style: TextStyle(fontSize: 11.5, color: context.appTextSecondary),
                    ),
                    onChanged: (v) => setDlgState(() => devolverFilamentos = v ?? false),
                  ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancelar'),
            ),
            ElevatedButton(
              key: const Key('btn_confirmar_excluir_produto'),
              onPressed: () => Navigator.pop(ctx, true),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.danger,
                foregroundColor: Colors.white,
              ),
              child: const Text('Excluir'),
            ),
          ],
        ),
      ),
    );

    if (confirmado != true) return;

    int totalInsDevolvidos = 0;
    if (devolverInsumos) {
      for (final a in acessorios) {
        final qDev = a.quantidadeParaUnidades(estoqueAtual, pecasMesa);
        if (qDev > 0) {
          await DbHelper.devolverEstoqueInsumo(insumoId: a.insumoId, quantidade: qDev);
          totalInsDevolvidos += qDev;
        }
      }
    }
    if (devolverFilamentos) {
      for (final entry in mapaFilsEstorno.entries) {
        await DbHelper.devolverEstoqueFilamento(
          filamentoId: entry.key,
          pesoGramas: entry.value,
        );
      }
    }

    await DbHelper.deleteProdutoComReceita(prodId);
    _notificarMudancaGlobal();
    await _carregarProdutos();
    if (mounted) {
      final extraMsg = totalInsDevolvidos > 0
          ? ' (+$totalInsDevolvidos insumo(s) devolvido(s) ao estoque)'
          : '';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('"$nomeProd" removido do catálogo$extraMsg.'),
          backgroundColor: AppColors.dangerDark,
        ),
      );
    }
  }

  Future<void> _abrirScanner() async {
    final codigo = await showBarcodeScannerModal(context);
    if (codigo != null && codigo.isNotEmpty && mounted) {
      final alterado = await handleScannedInventoryCode(context, codigo);
      if (alterado && mounted) {
        await _carregarProdutos();
      }
    }
  }

  bool _temArquivoOuLink3mf(Map<String, dynamic> p) {
    final arq = (p['arquivoFatiadoNome'] ?? '').toString().trim();
    final link = (p['linkModeloOriginal'] ?? '').toString().trim();
    final pathLocal = (p['arquivoFatiadoPathLocal'] ?? '').toString().trim();
    return arq.isNotEmpty || link.isNotEmpty || pathLocal.isNotEmpty;
  }

  String _labelOrdenacao(String key) {
    switch (key) {
      case 'MENOR_PRECO':
        return 'Menor preço';
      case 'MAIOR_PRECO':
        return 'Maior preço';
      case 'NOME_AZ':
        return 'Nome A–Z';
      default:
        return 'Em estoque primeiro';
    }
  }

  @override
  Widget build(BuildContext context) {
    final estoquePorId = <String, int>{
      for (final p in _produtos)
        if (p['id'] != null)
          p['id'].toString(): OrderWorkflowService.getAvailableStock(p, _produtos, allInsumos: _todosInsumos),
    };
    int estoqueDe(_CatalogEntry entry) {
      if (entry.isInsumo) {
        return ((entry.data['quantidadeAtual'] as num?)?.toInt() ?? 0).clamp(0, 999999);
      }
      final p = entry.data;
      return estoquePorId[(p['id'] ?? '').toString()] ??
          OrderWorkflowService.getAvailableStock(p, _produtos, allInsumos: _todosInsumos);
    }

    double precoDe(_CatalogEntry entry) {
      if (entry.isInsumo) return InsumoCatalogService.effectiveSellingPrice(entry.data);
      return (entry.data['precoVendaSugerido'] as num?)?.toDouble() ?? 0.0;
    }

    final todosItens = <_CatalogEntry>[
      for (final p in _produtos) _CatalogEntry(isInsumo: false, data: p),
      for (final ins in _insumosAcessorios) _CatalogEntry(isInsumo: true, data: ins),
    ];

    final filtrados = todosItens.where((entry) {
      final isConjunto = !entry.isInsumo && _isConjunto(entry.data);
      if (_filtroTipo == 'PECAS' && (entry.isInsumo || isConjunto)) return false;
      if (_filtroTipo == 'CONJUNTOS' && !isConjunto) return false;
      if (_filtroTipo == 'INSUMOS' && !entry.isInsumo) return false;

      final est = estoqueDe(entry);
      if (_filtroEstoque == 'EM_ESTOQUE' && est <= 0) return false;
      if (_filtroEstoque == 'SEM_ESTOQUE' && est > 0) return false;
      if (_filtroEstoque == 'COM_3MF' && (entry.isInsumo || !_temArquivoOuLink3mf(entry.data))) {
        return false;
      }
      if (_filtroEstoque == 'COM_PEDIDO') {
        final hasPed = entry.isInsumo
            ? _pedidosAprovadosAguardandoInsumo(entry.data).isNotEmpty
            : _pedidosAprovadosAguardandoProduto(entry.data).isNotEmpty;
        if (!hasPed) return false;
      }

      if (_busca.isEmpty) return true;
      final q = _busca.toLowerCase();
      final nome = (entry.data['nome'] ?? '').toString().toLowerCase();
      final cod = entry.isInsumo
          ? (entry.data['codigoBarrasEan'] ?? '').toString().toLowerCase()
          : (entry.data['codigoBarrasProduto'] ?? '').toString().toLowerCase();
      return nome.contains(q) || cod.contains(q);
    }).toList();

    filtrados.sort((a, b) {
      final estA = estoqueDe(a);
      final estB = estoqueDe(b);
      final precoA = precoDe(a);
      final precoB = precoDe(b);
      final nomeA = (a.data['nome'] ?? '').toString().toLowerCase();
      final nomeB = (b.data['nome'] ?? '').toString().toLowerCase();

      switch (_ordenacao) {
        case 'MENOR_PRECO':
          final cmp = precoA.compareTo(precoB);
          if (cmp != 0) return cmp;
          return estB.compareTo(estA);
        case 'MAIOR_PRECO':
          final cmp = precoB.compareTo(precoA);
          if (cmp != 0) return cmp;
          return estB.compareTo(estA);
        case 'NOME_AZ':
          return nomeA.compareTo(nomeB);
        case 'ESTOQUE_PRIMEIRO':
        default:
          // Na visão geral ("Todos"), mantém Produtos/Conjuntos 3D antes de Insumos avulsos
          // para pacotes grandes (ex.: 100 argolas) não soterrarem as peças 3D; dentro de cada grupo, estoque > 0 vem primeiro.
          if (a.isInsumo != b.isInsumo) {
            return a.isInsumo ? 1 : -1;
          }
          final temA = estA > 0 ? 1 : 0;
          final temB = estB > 0 ? 1 : 0;
          if (temA != temB) return temB.compareTo(temA);
          if (estA != estB) return estB.compareTo(estA);
          return nomeA.compareTo(nomeB);
      }
    });

    final totalKits = _produtos.where(_isConjunto).length;
    final totalPecas = _produtos.length - totalKits;
    final totalInsumos = _insumosAcessorios.length;
    final totalTodos = todosItens.length;
    final totalEmEstoque = todosItens.where((e) => estoqueDe(e) > 0).length;
    final totalSemEstoque = todosItens.length - totalEmEstoque;
    final totalCom3mf = _produtos.where(_temArquivoOuLink3mf).length;
    final totalComPedido = todosItens.where((e) {
      return e.isInsumo
          ? _pedidosAprovadosAguardandoInsumo(e.data).isNotEmpty
          : _pedidosAprovadosAguardandoProduto(e.data).isNotEmpty;
    }).length;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Catálogo de Produtos'),
        actions: [
          TextButton.icon(
            key: const Key('btn_montar_conjunto'),
            onPressed: () => _abrirMontarConjunto(),
            icon: const Icon(Icons.workspaces_rounded, color: AppColors.cyanBright, size: 18),
            label: const Text(
              'Montar Conjunto',
              style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 12.5),
            ),
          ),
          IconButton(
            tooltip: 'Ler código de barras',
            icon: const Icon(Icons.qr_code_scanner_rounded),
            onPressed: _abrirScanner,
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () async {
          await Navigator.push(context, MaterialPageRoute(builder: (_) => const PricingCalculatorScreen()));
          _carregarProdutos();
        },
        icon: const Icon(Icons.add),
        label: const Text('Novo Produto (via Precificação)'),
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
                  child: TextField(
                    controller: _buscaCtrl,
                    decoration: InputDecoration(
                      hintText: 'Buscar produto, conjunto ou insumo por nome ou código...',
                      prefixIcon: const Icon(Icons.search),
                      suffixIcon: IconButton(
                        icon: const Icon(Icons.qr_code_scanner_rounded),
                        onPressed: _abrirScanner,
                      ),
                    ),
                    onChanged: (val) => setState(() => _busca = val),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        ChoiceChip(
                          key: const Key('chip_filtro_todos'),
                          label: Text('Todos ($totalTodos)'),
                          selected: _filtroTipo == 'TODOS',
                          onSelected: (_) => setState(() => _filtroTipo = 'TODOS'),
                        ),
                        const SizedBox(width: 8),
                        ChoiceChip(
                          key: const Key('chip_filtro_pecas'),
                          label: Text('Peças ($totalPecas)'),
                          selected: _filtroTipo == 'PECAS',
                          onSelected: (_) => setState(() => _filtroTipo = 'PECAS'),
                        ),
                        const SizedBox(width: 8),
                        ChoiceChip(
                          key: const Key('chip_filtro_conjuntos'),
                          avatar: const Icon(Icons.workspaces_rounded, size: 15),
                          label: Text('Conjuntos ($totalKits)'),
                          selected: _filtroTipo == 'CONJUNTOS',
                          onSelected: (_) => setState(() => _filtroTipo = 'CONJUNTOS'),
                        ),
                        const SizedBox(width: 8),
                        ChoiceChip(
                          key: const Key('chip_filtro_insumos'),
                          avatar: const Icon(Icons.extension_outlined, size: 15),
                          label: Text('Insumos ($totalInsumos)'),
                          selected: _filtroTipo == 'INSUMOS',
                          onSelected: (_) => setState(() => _filtroTipo = 'INSUMOS'),
                        ),
                        const SizedBox(width: 10),
                        ActionChip(
                          key: const Key('btn_montar_conjunto_atalho'),
                          avatar: const Icon(Icons.add_circle_outline_rounded, size: 16, color: AppColors.primary),
                          label: const Text(
                            'Montar Conjunto',
                            style: TextStyle(fontWeight: FontWeight.w700, color: AppColors.primary),
                          ),
                          backgroundColor: context.appTint(AppColors.primary, lightAlpha: 0.10, darkAlpha: 0.22),
                          side: BorderSide(color: context.appTintBorder(AppColors.primary)),
                          onPressed: () => _abrirMontarConjunto(),
                        ),
                      ],
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        FilterChip(
                          key: const Key('chip_filtro_em_estoque'),
                          avatar: Icon(
                            Icons.inventory_2_rounded,
                            size: 15,
                            color: _filtroEstoque == 'EM_ESTOQUE' ? Colors.white : AppColors.successDark,
                          ),
                          label: Text('Em Estoque ($totalEmEstoque)'),
                          selected: _filtroEstoque == 'EM_ESTOQUE',
                          selectedColor: AppColors.successDark,
                          checkmarkColor: Colors.white,
                          labelStyle: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: _filtroEstoque == 'EM_ESTOQUE' ? Colors.white : context.appTextPrimary,
                          ),
                          onSelected: (sel) => setState(
                            () => _filtroEstoque = sel ? 'EM_ESTOQUE' : 'TODOS',
                          ),
                        ),
                        const SizedBox(width: 8),
                        FilterChip(
                          key: const Key('chip_filtro_sem_estoque'),
                          avatar: Icon(
                            Icons.hourglass_empty_rounded,
                            size: 15,
                            color: _filtroEstoque == 'SEM_ESTOQUE' ? Colors.white : AppColors.warningDark,
                          ),
                          label: Text('Sem Estoque ($totalSemEstoque)'),
                          selected: _filtroEstoque == 'SEM_ESTOQUE',
                          selectedColor: AppColors.warningDark,
                          checkmarkColor: Colors.white,
                          labelStyle: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: _filtroEstoque == 'SEM_ESTOQUE' ? Colors.white : context.appTextPrimary,
                          ),
                          onSelected: (sel) => setState(
                            () => _filtroEstoque = sel ? 'SEM_ESTOQUE' : 'TODOS',
                          ),
                        ),
                        if (totalCom3mf > 0) ...[
                          const SizedBox(width: 8),
                          FilterChip(
                            key: const Key('chip_filtro_com_3mf'),
                            avatar: Icon(
                              Icons.folder_special_outlined,
                              size: 15,
                              color: _filtroEstoque == 'COM_3MF' ? Colors.white : AppColors.info,
                            ),
                            label: Text('Com .3MF ($totalCom3mf)'),
                            selected: _filtroEstoque == 'COM_3MF',
                            selectedColor: AppColors.info,
                            checkmarkColor: Colors.white,
                            labelStyle: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: _filtroEstoque == 'COM_3MF' ? Colors.white : context.appTextPrimary,
                            ),
                            onSelected: (sel) => setState(
                              () => _filtroEstoque = sel ? 'COM_3MF' : 'TODOS',
                            ),
                          ),
                        ],
                        if (totalComPedido > 0) ...[
                          const SizedBox(width: 8),
                          FilterChip(
                            key: const Key('chip_filtro_com_pedido'),
                            avatar: Icon(
                              Icons.notifications_active_rounded,
                              size: 15,
                              color: _filtroEstoque == 'COM_PEDIDO' ? Colors.white : AppColors.danger,
                            ),
                            label: Text('Com Pedido ($totalComPedido)'),
                            selected: _filtroEstoque == 'COM_PEDIDO',
                            selectedColor: AppColors.danger,
                            checkmarkColor: Colors.white,
                            labelStyle: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: _filtroEstoque == 'COM_PEDIDO' ? Colors.white : context.appTextPrimary,
                            ),
                            onSelected: (sel) => setState(
                              () => _filtroEstoque = sel ? 'COM_PEDIDO' : 'TODOS',
                            ),
                          ),
                        ],
                        const SizedBox(width: 10),
                        PopupMenuButton<String>(
                          key: const Key('btn_ordenar_catalogo'),
                          tooltip: 'Ordenar catálogo',
                          onSelected: (ord) => setState(() => _ordenacao = ord),
                          itemBuilder: (_) => const [
                            PopupMenuItem(
                              value: 'ESTOQUE_PRIMEIRO',
                              child: Text('Em estoque primeiro'),
                            ),
                            PopupMenuItem(
                              value: 'MENOR_PRECO',
                              child: Text('Menor preço'),
                            ),
                            PopupMenuItem(
                              value: 'MAIOR_PRECO',
                              child: Text('Maior preço'),
                            ),
                            PopupMenuItem(
                              value: 'NOME_AZ',
                              child: Text('Nome (A–Z)'),
                            ),
                          ],
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                            decoration: BoxDecoration(
                              color: context.appSurfaceAlt,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: context.appBorder),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.sort_rounded, size: 16, color: context.appTextSecondary),
                                const SizedBox(width: 5),
                                Text(
                                  _labelOrdenacao(_ordenacao),
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: context.appTextPrimary,
                                  ),
                                ),
                                const SizedBox(width: 2),
                                Icon(Icons.arrow_drop_down_rounded, size: 18, color: context.appTextSecondary),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                Expanded(
                  child: filtrados.isEmpty
                      ? AppEmptyState(
                          icon: _filtroTipo == 'INSUMOS'
                              ? Icons.extension_outlined
                              : Icons.view_in_ar_outlined,
                          title: _filtroTipo == 'INSUMOS'
                              ? 'Nenhum insumo (acessório) no catálogo.'
                              : 'Nenhum produto salvo no catálogo ainda.',
                          subtitle: _filtroTipo == 'INSUMOS'
                              ? 'Cadastre insumos da categoria Acessório em Estoque para vender avulso por aqui (embalagens não entram no catálogo).'
                              : 'Use a Calculadora de Precificação e clique em "Salvar no Catálogo de Produtos".',
                        )
                      : ListView.builder(
                          padding: const EdgeInsets.fromLTRB(16, 0, 16, 88),
                          itemCount: filtrados.length,
                          itemBuilder: (context, index) {
                            final entry = filtrados[index];
                            if (entry.isInsumo) {
                              return _buildInsumoCard(context, entry.data);
                            }
                            final p = entry.data;
                            final preco = (p['precoVendaSugerido'] as num?)?.toDouble() ?? 0.0;
                            final estoque = OrderWorkflowService.getAvailableStock(
                              p,
                              _produtos,
                              allInsumos: _todosInsumos,
                            );
                            final pedidosAguardando = _pedidosAprovadosAguardandoProduto(p);
                            final tempo = (p['tempoImpressaoMinutos'] as num?)?.toInt() ?? 0;
                            final pecasMesa = ((p['quantidadePecasNaMesa'] as num?)?.toInt() ?? 1).clamp(1, 9999);
                            final arquivoNome = (p['arquivoFatiadoNome'] ?? '').toString().trim();
                            final linkModelo = (p['linkModeloOriginal'] ?? '').toString().trim();
                            final pathLocal3mf = (p['arquivoFatiadoPathLocal'] ?? '').toString().trim();
                            final extra = _parseFichaExtra(p);
                            final isKit = extra['isKit'] == true;
                            final isAssembledConjunto = !isKit && _isAssembledConjunto(p);
                            final acessoriosVinculados = isAssembledConjunto
                                ? BundleService.extractAccessoryLinksForProduct(
                                    p,
                                    allProdutoInsumos: _produtoInsumos,
                                    allInsumos: _todosInsumos,
                                  )
                                : const <AccessoryRecipeLink>[];
                            final kitItems = isKit ? BundleService.extractPublicKitItems(p) : const <PublicQuoteKitItem>[];
                            final kitSomaOrig = (extra['valorOriginalSoma'] as num?)?.toDouble();
                            final kitCustoMin = (extra['custoTotalKit'] as num?)?.toDouble();
                            final kitDescPct = (extra['descontoPercentual'] as num?)?.toDouble() ?? 0.0;
                            final thumbBytes = _decodeThumbnail(extra);
                            final SlicerTechnicalSheet? tech = extra['techSheet'] is Map
                                ? SlicerTechnicalSheet.fromMap(Map<String, dynamic>.from(extra['techSheet'] as Map))
                                : null;

                            return Card(
                              margin: const EdgeInsets.only(bottom: 12),
                              child: Padding(
                                padding: const EdgeInsets.all(14),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        if (thumbBytes != null) ...[
                                          InkWell(
                                            onTap: () => _editarFotoProduto(p),
                                            borderRadius: BorderRadius.circular(12),
                                            child: Container(
                                              key: Key('thumb_produto_${p['id']}'),
                                              width: 56,
                                              height: 56,
                                              decoration: BoxDecoration(
                                                color: context.appSurfaceAlt,
                                                borderRadius: BorderRadius.circular(12),
                                                border: Border.all(color: context.appBorder),
                                              ),
                                              clipBehavior: Clip.antiAlias,
                                              child: Image.memory(thumbBytes, fit: BoxFit.cover),
                                            ),
                                          ),
                                          const SizedBox(width: 12),
                                        ] else ...[
                                          InkWell(
                                            key: Key('btn_placeholder_foto_${p['id']}'),
                                            onTap: () => _escolherFotoRapidaProduto(p),
                                            borderRadius: BorderRadius.circular(12),
                                            child: Container(
                                              width: 52,
                                              height: 52,
                                              decoration: BoxDecoration(
                                                color: context.appTint(AppColors.primary, lightAlpha: 0.08, darkAlpha: 0.16),
                                                borderRadius: BorderRadius.circular(12),
                                                border: Border.all(color: context.appBorder),
                                              ),
                                              child: Icon(
                                                Icons.add_a_photo_outlined,
                                                size: 21,
                                                color: context.appPrimary,
                                              ),
                                            ),
                                          ),
                                          const SizedBox(width: 12),
                                        ],
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment: CrossAxisAlignment.start,
                                            children: [
                                              Row(
                                                crossAxisAlignment: CrossAxisAlignment.center,
                                                children: [
                                                  Expanded(
                                                    child: InkWell(
                                                      onTap: () => _renomearProduto(p),
                                                      borderRadius: BorderRadius.circular(6),
                                                      child: Text(
                                                        p['nome'] ?? 'Produto',
                                                        style: const TextStyle(
                                                          fontWeight: FontWeight.w800,
                                                          fontSize: 16,
                                                        ),
                                                        maxLines: 2,
                                                        overflow: TextOverflow.ellipsis,
                                                      ),
                                                    ),
                                                  ),
                                                  const SizedBox(width: 8),
                                                  Text(
                                                    pecasMesa > 1
                                                        ? '${_currencyFormat.format(preco)}/un'
                                                        : _currencyFormat.format(preco),
                                                    style: tabularStyle(
                                                      TextStyle(
                                                        fontWeight: FontWeight.w800,
                                                        fontSize: 17,
                                                        color: context.appPrimary,
                                                      ),
                                                    ),
                                                  ),
                                                  PopupMenuButton<String>(
                                                    key: Key('menu_acoes_produto_${p['id']}'),
                                                    tooltip: 'Mais opções',
                                                    padding: EdgeInsets.zero,
                                                    icon: Icon(
                                                      Icons.more_vert_rounded,
                                                      color: context.appTextSecondary,
                                                    ),
                                                    onSelected: (acao) {
                                                      switch (acao) {
                                                        case 'renomear':
                                                          _renomearProduto(p);
                                                          break;
                                                        case 'foto':
                                                          _editarFotoProduto(p);
                                                          break;
                                                        case 'precificar':
                                                          _reabrirNaPrecificacao(p);
                                                          break;
                                                        case 'editar_kit':
                                                          _abrirMontarConjunto(existingKit: p);
                                                          break;
                                                        case 'desmontar':
                                                          _abrirModalDesmontarConjunto(p);
                                                          break;
                                                        case 'modelo_3d':
                                                          _editarBibliotecaModelo3D(p);
                                                          break;
                                                        case 'duplicar':
                                                          _duplicarProduto(p);
                                                          break;
                                                        case 'etiqueta':
                                                          _mostrarEtiquetaCodigoBarras(p);
                                                          break;
                                                        case 'excluir':
                                                          _excluirProduto(p);
                                                          break;
                                                      }
                                                    },
                                                    itemBuilder: (ctx) => [
                                                      const PopupMenuItem(
                                                        value: 'renomear',
                                                        child: ListTile(
                                                          dense: true,
                                                          contentPadding: EdgeInsets.zero,
                                                          leading: Icon(Icons.drive_file_rename_outline_rounded, size: 20),
                                                          title: Text('Renomear'),
                                                        ),
                                                      ),
                                                      PopupMenuItem(
                                                        value: 'foto',
                                                        child: ListTile(
                                                          dense: true,
                                                          contentPadding: EdgeInsets.zero,
                                                          leading: const Icon(Icons.add_a_photo_outlined, size: 20),
                                                          title: Text(thumbBytes != null ? 'Trocar Foto' : 'Adicionar Foto'),
                                                        ),
                                                      ),
                                                      if (isKit)
                                                        const PopupMenuItem(
                                                          value: 'editar_kit',
                                                          child: ListTile(
                                                            dense: true,
                                                            contentPadding: EdgeInsets.zero,
                                                            leading: Icon(Icons.edit_outlined, size: 20),
                                                            title: Text('Editar Conjunto'),
                                                          ),
                                                        )
                                                      else
                                                        const PopupMenuItem(
                                                          value: 'precificar',
                                                          child: ListTile(
                                                            dense: true,
                                                            contentPadding: EdgeInsets.zero,
                                                            leading: Icon(Icons.calculate_outlined, size: 20),
                                                            title: Text('Reabrir na Precificação'),
                                                          ),
                                                        ),
                                                      if (isAssembledConjunto)
                                                        const PopupMenuItem(
                                                          value: 'desmontar',
                                                          child: ListTile(
                                                            dense: true,
                                                            contentPadding: EdgeInsets.zero,
                                                            leading: Icon(Icons.call_split_rounded, size: 20, color: AppColors.purple),
                                                            title: Text('Desmontar Conjunto'),
                                                          ),
                                                        ),
                                                      if (!isKit)
                                                        const PopupMenuItem(
                                                          value: 'modelo_3d',
                                                          child: ListTile(
                                                            dense: true,
                                                            contentPadding: EdgeInsets.zero,
                                                            leading: Icon(Icons.folder_special_outlined, size: 20),
                                                            title: Text('Link / Arquivo .3MF'),
                                                          ),
                                                        ),
                                                      const PopupMenuItem(
                                                        value: 'duplicar',
                                                        child: ListTile(
                                                          dense: true,
                                                          contentPadding: EdgeInsets.zero,
                                                          leading: Icon(Icons.copy_all_rounded, size: 20),
                                                          title: Text('Duplicar Produto'),
                                                        ),
                                                      ),
                                                      const PopupMenuItem(
                                                        value: 'etiqueta',
                                                        child: ListTile(
                                                          dense: true,
                                                          contentPadding: EdgeInsets.zero,
                                                          leading: Icon(Icons.qr_code_2_rounded, size: 20),
                                                          title: Text('Etiqueta / Código de Barras'),
                                                        ),
                                                      ),
                                                      const PopupMenuDivider(),
                                                      const PopupMenuItem(
                                                        value: 'excluir',
                                                        child: ListTile(
                                                          dense: true,
                                                          contentPadding: EdgeInsets.zero,
                                                          leading: Icon(Icons.delete_outline_rounded, size: 20, color: AppColors.danger),
                                                          title: Text('Excluir do Catálogo', style: TextStyle(color: AppColors.danger)),
                                                        ),
                                                      ),
                                                    ],
                                                  ),
                                                ],
                                              ),
                                              const SizedBox(height: 4),
                                              Text(
                                                'Tempo: $tempo min${pecasMesa > 1 ? " ($pecasMesa un/mesa)" : ""} | Cód: ${p['codigoBarrasProduto'] ?? '-'}',
                                                style: TextStyle(color: context.appTextSecondary, fontSize: 12),
                                              ),
                                              if (arquivoNome.isNotEmpty) ...[
                                                const SizedBox(height: 4),
                                                Row(
                                                  children: [
                                                    Icon(Icons.insert_drive_file_outlined, size: 13, color: context.appTextSecondary),
                                                    const SizedBox(width: 4),
                                                    Expanded(
                                                      child: Text(
                                                        arquivoNome,
                                                        style: TextStyle(fontSize: 11.5, color: context.appTextSecondary),
                                                        maxLines: 1,
                                                        overflow: TextOverflow.ellipsis,
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                              ],
                                              if (linkModelo.isNotEmpty || pathLocal3mf.isNotEmpty) ...[
                                                const SizedBox(height: 6),
                                                Wrap(
                                                  spacing: 6,
                                                  runSpacing: 4,
                                                  children: [
                                                    if (linkModelo.isNotEmpty)
                                                      InkWell(
                                                        key: Key('btn_abrir_link_modelo_${p['id']}'),
                                                        onTap: () => _abrirLinkModelo(linkModelo),
                                                        borderRadius: BorderRadius.circular(8),
                                                        child: Container(
                                                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                                          decoration: BoxDecoration(
                                                            color: context.appTint(AppColors.cyan),
                                                            borderRadius: BorderRadius.circular(8),
                                                            border: Border.all(color: context.appTintBorder(AppColors.cyan)),
                                                          ),
                                                          child: const Row(
                                                            mainAxisSize: MainAxisSize.min,
                                                            children: [
                                                              Icon(Icons.open_in_new_rounded, size: 12, color: AppColors.cyan),
                                                              SizedBox(width: 4),
                                                              Text(
                                                                'Abrir Modelo',
                                                                style: TextStyle(
                                                                  fontSize: 11,
                                                                  fontWeight: FontWeight.w700,
                                                                  color: AppColors.cyan,
                                                                ),
                                                              ),
                                                            ],
                                                          ),
                                                        ),
                                                      ),
                                                    if (pathLocal3mf.isNotEmpty)
                                                      InkWell(
                                                        key: Key('btn_abrir_3mf_local_${p['id']}'),
                                                        onTap: () => _abrirArquivoLocal3mf(pathLocal3mf),
                                                        borderRadius: BorderRadius.circular(8),
                                                        child: Container(
                                                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                                          decoration: BoxDecoration(
                                                            color: context.appTint(AppColors.primary),
                                                            borderRadius: BorderRadius.circular(8),
                                                            border: Border.all(color: context.appTintBorder(AppColors.primary)),
                                                          ),
                                                          child: Row(
                                                            mainAxisSize: MainAxisSize.min,
                                                            children: [
                                                              Icon(Icons.view_in_ar_rounded, size: 12, color: context.appPrimary),
                                                              const SizedBox(width: 4),
                                                              Text(
                                                                'Abrir .3MF',
                                                                style: TextStyle(
                                                                  fontSize: 11,
                                                                  fontWeight: FontWeight.w700,
                                                                  color: context.appPrimary,
                                                                ),
                                                              ),
                                                            ],
                                                          ),
                                                        ),
                                                      ),
                                                  ],
                                                ),
                                              ],
                                            ],
                                          ),
                                        ),
                                      ],
                                    ),
                                    if (isKit) ...[
                                      const SizedBox(height: 8),
                                      Wrap(
                                        spacing: 6,
                                        runSpacing: 6,
                                        children: [
                                          const AppStatusBadge(
                                            label: 'CONJUNTO / KIT',
                                            color: AppColors.purple,
                                            icon: Icons.workspaces_rounded,
                                            compact: true,
                                          ),
                                          if (kitSomaOrig != null && kitSomaOrig > preco + 0.01)
                                            AppStatusBadge(
                                              label: 'De ${_currencyFormat.format(kitSomaOrig)} (-${kitDescPct.toStringAsFixed(0)}%)',
                                              color: AppColors.success,
                                              compact: true,
                                            ),
                                          if (kitCustoMin != null && kitCustoMin > 0)
                                            AppStatusBadge(
                                              label: 'Custo piso: ${_currencyFormat.format(kitCustoMin)}',
                                              color: AppColors.info,
                                              icon: Icons.shield_outlined,
                                              compact: true,
                                            ),
                                        ],
                                      ),
                                      if (kitItems.isNotEmpty) ...[
                                        const SizedBox(height: 8),
                                        Wrap(
                                          spacing: 6,
                                          runSpacing: 6,
                                          children: kitItems
                                              .map((ki) => _CatalogTechChip(
                                                    label: '${ki.quantidade}x ${ki.nome}',
                                                    highlight: true,
                                                  ))
                                              .toList(),
                                        ),
                                      ],
                                    ],
                                    if (isAssembledConjunto) ...[
                                      const SizedBox(height: 8),
                                      Wrap(
                                        spacing: 6,
                                        runSpacing: 6,
                                        children: [
                                          const AppStatusBadge(
                                            label: 'CONJUNTO • COM INSUMO',
                                            color: AppColors.purple,
                                            icon: Icons.workspaces_rounded,
                                            compact: true,
                                          ),
                                          for (final acess in acessoriosVinculados)
                                            _CatalogTechChip(
                                              label: '${acess.quantidadeParaUnidades(1, pecasMesa)}x ${acess.nome}',
                                              highlight: true,
                                            ),
                                        ],
                                      ),
                                    ],
                                    if (tech != null && tech.hasAnyInfo) ...[
                                      const SizedBox(height: 10),
                                      Wrap(
                                        spacing: 6,
                                        runSpacing: 6,
                                        children: [
                                          if (tech.alturaFormatadaCm != null)
                                            _CatalogTechChip(label: 'Altura ${tech.alturaFormatadaCm}', highlight: true),
                                          if (tech.nozzleDiameterMm != null)
                                            _CatalogTechChip(label: 'Bico ${tech.nozzleDiameterMm}mm'),
                                          if (tech.layerHeightMm != null)
                                            _CatalogTechChip(
                                              label: 'Camada ${tech.layerHeightMm}mm'
                                                  '${tech.totalLayers != null ? " (${tech.totalLayers}x)" : ""}',
                                            ),
                                          if (tech.infillDensity != null)
                                            _CatalogTechChip(
                                              label: 'Infill ${tech.infillDensity}'
                                                  '${tech.infillPattern != null ? " ${tech.infillPattern}" : ""}',
                                            ),
                                          if (tech.wallLoops != null)
                                            _CatalogTechChip(label: '${tech.wallLoops} paredes'),
                                          if (tech.hasSupport)
                                            const _CatalogTechChip(label: 'Suporte', warning: true),
                                          if (tech.hasBrim)
                                            const _CatalogTechChip(label: 'Brim', warning: true),
                                        ],
                                      ),
                                    ],
                                    if (pedidosAguardando.isNotEmpty) ...[
                                      const SizedBox(height: 10),
                                      InkWell(
                                        key: Key('banner_pedidos_catalogo_${p['id']}'),
                                        onTap: () => _abrirAcaoPedidoAprovadoCatalogo(p, pedidosAguardando),
                                        borderRadius: BorderRadius.circular(10),
                                        child: Container(
                                          width: double.infinity,
                                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                                          decoration: BoxDecoration(
                                            color: context.appTint(
                                              estoque > 0 ? AppColors.success : AppColors.warningDark,
                                              lightAlpha: 0.10,
                                              darkAlpha: 0.20,
                                            ),
                                            borderRadius: BorderRadius.circular(10),
                                            border: Border.all(
                                              color: context.appTintBorder(
                                                estoque > 0 ? AppColors.success : AppColors.warningDark,
                                              ),
                                            ),
                                          ),
                                          child: Row(
                                            children: [
                                              Icon(
                                                estoque > 0
                                                    ? Icons.inventory_2_rounded
                                                    : Icons.print_rounded,
                                                size: 16,
                                                color: estoque > 0 ? AppColors.success : AppColors.warningDark,
                                              ),
                                              const SizedBox(width: 8),
                                              Expanded(
                                                child: Text(
                                                  estoque > 0
                                                      ? '${pedidosAguardando.length} pedido(s) aprovado(s) aguardando separação ou produção'
                                                      : '${pedidosAguardando.length} pedido(s) aprovado(s) sem estoque • Enviar p/ Produção ou Cancelar',
                                                  style: TextStyle(
                                                    fontSize: 12,
                                                    fontWeight: FontWeight.w700,
                                                    color: context.appTextPrimary,
                                                  ),
                                                ),
                                              ),
                                              Icon(
                                                Icons.chevron_right_rounded,
                                                size: 18,
                                                color: context.appTextSecondary,
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ],
                                    const SizedBox(height: 12),
                                    Wrap(
                                      alignment: WrapAlignment.spaceBetween,
                                      crossAxisAlignment: WrapCrossAlignment.center,
                                      spacing: 8,
                                      runSpacing: 8,
                                      children: [
                                        AppStatusBadge(
                                          label: estoque > 0
                                              ? 'Prateleira: $estoque un'
                                              : 'Sob encomenda (0 un)',
                                          color: estoque > 0 ? AppColors.primary : AppColors.warningDark,
                                          icon: estoque > 0
                                              ? Icons.inventory_2_outlined
                                              : Icons.schedule_rounded,
                                        ),
                                        Wrap(
                                          spacing: 8,
                                          runSpacing: 6,
                                          crossAxisAlignment: WrapCrossAlignment.center,
                                          children: [
                                            if (isKit)
                                              ElevatedButton.icon(
                                                key: Key('btn_vender_kit_${p['id']}'),
                                                onPressed: () => _venderConjunto(p),
                                                icon: const Icon(Icons.point_of_sale_rounded, size: 17),
                                                label: const Text('Dar Baixa'),
                                                style: ElevatedButton.styleFrom(
                                                  backgroundColor: const Color(0xFF16A34A),
                                                  foregroundColor: Colors.white,
                                                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                                ),
                                              )
                                            else ...[
                                              ElevatedButton.icon(
                                                key: Key('btn_dar_entrada_produto_${p['id']}'),
                                                onPressed: () => _abrirModalDarEntrada(p),
                                                icon: const Icon(Icons.add_box_outlined, size: 17),
                                                label: const Text('Dar Entrada'),
                                                style: ElevatedButton.styleFrom(
                                                  backgroundColor: const Color(0xFF16A34A),
                                                  foregroundColor: Colors.white,
                                                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                                ),
                                              ),
                                              ElevatedButton.icon(
                                                key: Key('btn_dar_baixa_produto_${p['id']}'),
                                                onPressed: () => _abrirModalDarBaixa(p),
                                                icon: const Icon(Icons.point_of_sale_rounded, size: 17),
                                                label: const Text('Dar Baixa'),
                                                style: ElevatedButton.styleFrom(
                                                  backgroundColor: AppColors.primary,
                                                  foregroundColor: Colors.white,
                                                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                                ),
                                              ),
                                              if (isAssembledConjunto && estoque > 0)
                                                OutlinedButton.icon(
                                                  key: Key('btn_desmontar_produto_${p['id']}'),
                                                  onPressed: () => _abrirModalDesmontarConjunto(p),
                                                  icon: const Icon(Icons.call_split_rounded, size: 17, color: AppColors.purple),
                                                  label: const Text('Desmontar'),
                                                  style: OutlinedButton.styleFrom(
                                                    foregroundColor: AppColors.purple,
                                                    side: BorderSide(color: context.appTintBorder(AppColors.purple)),
                                                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                                                  ),
                                                ),
                                            ],
                                            OutlinedButton.icon(
                                              key: Key('btn_enviar_orcamento_${p['id']}'),
                                              onPressed: () => _enviarOrcamentoDoCatalogo(p),
                                              icon: const Icon(Icons.share_rounded, size: 17),
                                              label: const Text('Compartilhar'),
                                            ),
                                          ],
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
            ),
    );
  }
}

class _CatalogTechChip extends StatelessWidget {
  final String label;
  final bool highlight;
  final bool warning;

  const _CatalogTechChip({
    required this.label,
    this.highlight = false,
    this.warning = false,
  });

  @override
  Widget build(BuildContext context) {
    final Color color = warning
        ? AppColors.warningDark
        : highlight
            ? AppColors.info
            : AppColors.primary;
    final fg = context.isDark ? Color.lerp(color, Colors.white, 0.35)! : color;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: context.appTint(color, lightAlpha: 0.10, darkAlpha: 0.20),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: context.appTintBorder(color)),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          color: fg,
        ),
      ),
    );
  }
}
