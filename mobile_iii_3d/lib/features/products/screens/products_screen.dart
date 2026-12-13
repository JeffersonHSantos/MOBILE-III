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
import '../../../services/order_workflow_service.dart';
import '../../../services/public_quote_service.dart';
import '../../../services/quote_export_service.dart';
import '../../../services/slicer_parser_service.dart';
import '../../../widgets/app_ui.dart';
import '../../../widgets/barcode_scanner_modal.dart';
import '../../../widgets/project_photo_picker.dart';
import '../../pricing/screens/pricing_calculator_screen.dart';
import 'bundle_builder_screen.dart';

class ProductsScreen extends StatefulWidget {
  const ProductsScreen({super.key});

  @override
  State<ProductsScreen> createState() => _ProductsScreenState();
}

class _ProductsScreenState extends State<ProductsScreen> {
  final _currencyFormat = NumberFormat.currency(locale: 'pt_BR', symbol: 'R\$');
  final _buscaCtrl = TextEditingController();
  List<Map<String, dynamic>> _produtos = [];
  List<Map<String, dynamic>> _vendas = [];
  String _busca = '';
  String _filtroTipo = 'TODOS'; // TODOS | PECAS | CONJUNTOS
  String _filtroEstoque = 'TODOS'; // TODOS | EM_ESTOQUE | SEM_ESTOQUE | COM_3MF | COM_PEDIDO
  String _ordenacao = 'ESTOQUE_PRIMEIRO'; // ESTOQUE_PRIMEIRO | MENOR_PRECO | MAIOR_PRECO | NOME_AZ
  int _validadePadraoDias = 15;
  bool _isLoading = true;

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
    if (mounted) _carregarProdutos(silent: true);
  }

  Future<void> _carregarProdutos({bool silent = false}) async {
    if (!silent) setState(() => _isLoading = true);
    final validadeDias = await DbHelper.getValidadeOrcamentoPadraoDias();
    final list = await DbHelper.getAll('produtos');
    final vendas = await DbHelper.getAll('vendas');
    if (mounted) {
      setState(() {
        _validadePadraoDias = validadeDias;
        _produtos = list;
        _vendas = vendas;
        _isLoading = false;
      });
    }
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
    final estoque = OrderWorkflowService.getAvailableStock(produto, _produtos);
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
    final qtdCtrl = TextEditingController(text: pecasMesa > 1 ? pecasMesa.toString() : '1');

    Map<String, double> calcBaixaFils(int qtd) {
      if (qtd <= 0) return {};
      final fator = qtd / pecasMesa;
      final Map<String, double> out = {};
      bool purgaAplicada = false;
      for (final r in receitaFilamentos) {
        double pesoSlot = r.pesoMesa;
        if (!purgaAplicada && pesoPurgaMesa > 0) {
          pesoSlot += pesoPurgaMesa;
          purgaAplicada = true;
        }
        final desconto = pesoSlot * fator;
        if (desconto > 0) {
          out[r.filamentoId] = (out[r.filamentoId] ?? 0.0) + desconto;
        }
      }
      return out;
    }

    Map<String, int> calcBaixaIns(int qtd) {
      if (qtd <= 0) return {};
      final fator = qtd / pecasMesa;
      final Map<String, int> out = {};
      for (final r in receitaInsumos) {
        final q = (r.qtdMesa * fator).round();
        if (q > 0) {
          out[r.insumoId] = (out[r.insumoId] ?? 0) + q;
        }
      }
      return out;
    }

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDlgState) {
          final qtdAtual = int.tryParse(qtdCtrl.text.trim()) ?? 0;
          final mapaFils = calcBaixaFils(qtdAtual);
          final mapaIns = calcBaixaIns(qtdAtual);
          final totalG = mapaFils.values.fold<double>(0.0, (s, g) => s + g);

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
                              title: const Text(
                                'Dar baixa proporcional nos filamentos do estoque',
                                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                              ),
                              subtitle: Text(
                                darBaixaFilamentos && totalG > 0
                                    ? 'Abaterá -${totalG.toStringAsFixed(2)}g dos carretéis vinculados'
                                    : 'Apenas ajusta o estoque de prateleira sem abater filamentos.',
                                style: TextStyle(fontSize: 11.5, color: context.appTextSecondary),
                              ),
                            ),
                          ),
                          if (darBaixaFilamentos && mapaFils.isNotEmpty)
                            for (final entry in mapaFils.entries)
                              Builder(
                                builder: (_) {
                                  final m = allFils.where((f) => f['id'] == entry.key);
                                  final f = m.isNotEmpty ? m.first : null;
                                  final label = f != null
                                      ? '${f['marca']} - ${f['corNome']}'
                                      : 'Filamento';
                                  return Padding(
                                    padding: const EdgeInsets.only(left: 10, top: 2),
                                    child: Text(
                                      '• $label: -${entry.value.toStringAsFixed(2)}g',
                                      style: const TextStyle(fontSize: 11.5),
                                    ),
                                  );
                                },
                              ),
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
                onPressed: () async {
                  final qtd = int.tryParse(qtdCtrl.text.trim()) ?? 0;
                  if (qtd <= 0) return;
                  await _ajustarEstoquePronto(produto, qtd);
                  double totalBaixado = 0.0;
                  if (darBaixaFilamentos) {
                    for (final entry in calcBaixaFils(qtd).entries) {
                      await DbHelper.darBaixaEstoqueFilamento(
                        filamentoId: entry.key,
                        pesoGramas: entry.value,
                      );
                      totalBaixado += entry.value;
                    }
                    for (final entry in calcBaixaIns(qtd).entries) {
                      await DbHelper.darBaixaEstoqueInsumo(
                        insumoId: entry.key,
                        quantidade: entry.value,
                      );
                    }
                    CloudSyncService.dataVersion.value++;
                  }
                  if (!ctx.mounted) return;
                  Navigator.pop(ctx);
                  if (mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          totalBaixado > 0
                              ? '+$qtd un adicionadas a "${produto['nome']}" (-${totalBaixado.toStringAsFixed(2)}g de filamento)! '
                              : '+$qtd un adicionadas ao estoque de "${produto['nome']}"!',
                        ),
                        backgroundColor: const Color(0xFF16A34A),
                      ),
                    );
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

  Future<void> _abrirModalDarBaixa(Map<String, dynamic> produto) async {
    final estoqueAtual = (produto['estoqueProntoUnidades'] as num?)?.toInt() ?? 0;
    final precoSugerido = (produto['precoVendaSugerido'] as num?)?.toDouble() ?? 0.0;

    if (estoqueAtual <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Produto sem unidades disponíveis na prateleira para baixa.'),
          backgroundColor: AppColors.warningDark,
        ),
      );
      return;
    }

    String tipoBaixa = 'VENDA';
    final qtdCtrl = TextEditingController(text: '1');
    final valorUnitCtrl = TextEditingController(text: precoSugerido.toStringAsFixed(2));
    String motivoAvaria = 'Defeito de impressão';

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDlgState) => AlertDialog(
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
                SegmentedButton<String>(
                  segments: const [
                    ButtonSegment(
                      value: 'VENDA',
                      icon: Icon(Icons.point_of_sale_rounded, size: 18),
                      label: Text('Venda'),
                    ),
                    ButtonSegment(
                      value: 'AVARIA',
                      icon: Icon(Icons.warning_amber_rounded, size: 18),
                      label: Text('Avaria'),
                    ),
                  ],
                  selected: {tipoBaixa},
                  onSelectionChanged: (s) => setDlgState(() => tipoBaixa = s.first),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: qtdCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Quantidade'),
                ),
                const SizedBox(height: 10),
                if (tipoBaixa == 'VENDA')
                  TextFormField(
                    controller: valorUnitCtrl,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(labelText: 'Valor Unitário da Venda (R\$)'),
                  )
                else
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
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancelar'),
            ),
            ElevatedButton(
              onPressed: () async {
                final qtd = (int.tryParse(qtdCtrl.text.trim()) ?? 0).clamp(1, estoqueAtual);
                final nomeProd = (produto['nome'] ?? 'Produto').toString();

                if (tipoBaixa == 'VENDA') {
                  final rawUnit = double.tryParse(valorUnitCtrl.text.replaceAll(',', '.')) ?? precoSugerido;
                  final unit = rawUnit.clamp(0.0, 9999999.0);
                  final total = unit * qtd;
                  await _ajustarEstoquePronto(produto, -qtd);
                  await DbHelper.insert('movimentacoes_caixa', {
                    'tipo': 'ENTRADA',
                    'categoria': 'VENDA',
                    'referenciaId': produto['id'],
                    'descricao': 'Venda Prateleira: ${qtd}x $nomeProd',
                    'valor': total,
                    'dataMovimentacao': DateTime.now().toIso8601String(),
                    'status': 'PAGO',
                  });
                } else {
                  final rawUnit = double.tryParse(valorUnitCtrl.text.replaceAll(',', '.')) ?? precoSugerido;
                  final unit = rawUnit.clamp(0.0, 9999999.0);
                  await DbHelper.registrarAvaria(
                    tipoItem: 'PRODUTO',
                    itemId: produto['id'],
                    itemNome: nomeProd,
                    quantidadePerdida: qtd.toDouble(),
                    unidade: 'un',
                    custoEstimadoPerda: unit * qtd,
                    motivo: motivoAvaria,
                  );
                  await _carregarProdutos();
                }

                if (!ctx.mounted) return;
                Navigator.pop(ctx);
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(
                        tipoBaixa == 'VENDA'
                            ? 'Baixa de venda registrada (${qtd}x $nomeProd) e lançada no caixa!'
                            : 'Baixa por avaria registrada (${qtd}x $nomeProd)!',
                      ),
                      backgroundColor: tipoBaixa == 'VENDA'
                          ? const Color(0xFF16A34A)
                          : AppColors.dangerDark,
                    ),
                  );
                }
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: tipoBaixa == 'VENDA'
                    ? const Color(0xFF16A34A)
                    : AppColors.dangerDark,
                foregroundColor: Colors.white,
              ),
              child: Text(tipoBaixa == 'VENDA' ? 'Confirmar Venda' : 'Registrar Avaria'),
            ),
          ],
        ),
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
    final kitItems = BundleService.extractPublicKitItems(kit);
    final qtdCtrl = TextEditingController(text: '1');
    final valorCtrl = TextEditingController(text: precoSugerido.toStringAsFixed(2));

    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Vender Conjunto • ${kit['nome'] ?? 'Kit'}'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Ao confirmar, o sistema lança a entrada no Caixa e dá baixa automática das peças prontas em estoque:',
                style: TextStyle(fontSize: 12.5, color: ctx.appTextSecondary),
              ),
              const SizedBox(height: 8),
              for (final item in kitItems)
                Text('• ${item.quantidade}x ${item.nome}', style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
              const SizedBox(height: 12),
              TextFormField(
                controller: qtdCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Quantidade de conjuntos vendidos'),
              ),
              const SizedBox(height: 10),
              TextFormField(
                controller: valorCtrl,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(labelText: 'Valor Unitário do Conjunto (R\$)'),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
          ElevatedButton.icon(
            onPressed: () async {
              final qtd = (int.tryParse(qtdCtrl.text.trim()) ?? 1).clamp(1, 999);
              final rawValUnit = double.tryParse(valorCtrl.text.replaceAll(',', '.')) ?? precoSugerido;
              final valUnit = rawValUnit.clamp(0.0, 9999999.0);
              await BundleService.registrarVendaConjunto(
                kitProduto: kit,
                quantidadeKits: qtd,
                valorUnitarioKit: valUnit,
              );
              if (!ctx.mounted) return;
              Navigator.pop(ctx);
              await _carregarProdutos();
              if (mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text('Venda registrada: ${qtd}x ${kit['nome']} (${_currencyFormat.format(valUnit * qtd)})!'),
                    backgroundColor: const Color(0xFF16A34A),
                  ),
                );
              }
            },
            icon: const Icon(Icons.point_of_sale_rounded, size: 18),
            label: const Text('Confirmar Venda'),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF16A34A),
              foregroundColor: Colors.white,
            ),
          ),
        ],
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
    final estoque = OrderWorkflowService.getAvailableStock(produto, _produtos);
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

  Future<void> _excluirProduto(Map<String, dynamic> produto) async {
    final ok = await showConfirmDeleteDialog(
      context,
      title: 'Excluir Produto do Catálogo?',
      message:
          'Deseja remover "${produto['nome'] ?? 'este produto'}" permanentemente do catálogo? A ficha técnica salva será apagada.',
    );
    if (!ok) return;
    await DbHelper.delete('produtos', produto['id']);
    await _carregarProdutos();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('"${produto['nome']}" removido do catálogo.'),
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
          p['id'].toString(): OrderWorkflowService.getAvailableStock(p, _produtos),
    };
    int estoqueDe(Map<String, dynamic> p) =>
        estoquePorId[(p['id'] ?? '').toString()] ??
        OrderWorkflowService.getAvailableStock(p, _produtos);

    final filtrados = _produtos.where((p) {
      final isKit = BundleService.isKitProduct(p);
      if (_filtroTipo == 'PECAS' && isKit) return false;
      if (_filtroTipo == 'CONJUNTOS' && !isKit) return false;

      final est = estoqueDe(p);
      if (_filtroEstoque == 'EM_ESTOQUE' && est <= 0) return false;
      if (_filtroEstoque == 'SEM_ESTOQUE' && est > 0) return false;
      if (_filtroEstoque == 'COM_3MF' && !_temArquivoOuLink3mf(p)) return false;
      if (_filtroEstoque == 'COM_PEDIDO' && _pedidosAprovadosAguardandoProduto(p).isEmpty) {
        return false;
      }

      if (_busca.isEmpty) return true;
      final q = _busca.toLowerCase();
      return (p['nome'] ?? '').toString().toLowerCase().contains(q) ||
          (p['codigoBarrasProduto'] ?? '').toString().toLowerCase().contains(q);
    }).toList();

    filtrados.sort((a, b) {
      final estA = estoqueDe(a);
      final estB = estoqueDe(b);
      final precoA = (a['precoVendaSugerido'] as num?)?.toDouble() ?? 0.0;
      final precoB = (b['precoVendaSugerido'] as num?)?.toDouble() ?? 0.0;
      final nomeA = (a['nome'] ?? '').toString().toLowerCase();
      final nomeB = (b['nome'] ?? '').toString().toLowerCase();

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
          // Itens com estoque (> 0) sempre vêm antes de itens com 0 estoque
          final temA = estA > 0 ? 1 : 0;
          final temB = estB > 0 ? 1 : 0;
          if (temA != temB) return temB.compareTo(temA);
          if (estA != estB) return estB.compareTo(estA);
          return nomeA.compareTo(nomeB);
      }
    });

    final totalKits = _produtos.where(BundleService.isKitProduct).length;
    final totalEmEstoque = _produtos.where((p) => estoqueDe(p) > 0).length;
    final totalSemEstoque = _produtos.length - totalEmEstoque;
    final totalCom3mf = _produtos.where(_temArquivoOuLink3mf).length;
    final totalComPedido = _produtos.where((p) => _pedidosAprovadosAguardandoProduto(p).isNotEmpty).length;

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
                      hintText: 'Buscar produto ou conjunto por nome ou código de barras...',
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
                          label: Text('Todos (${_produtos.length})'),
                          selected: _filtroTipo == 'TODOS',
                          onSelected: (_) => setState(() => _filtroTipo = 'TODOS'),
                        ),
                        const SizedBox(width: 8),
                        ChoiceChip(
                          label: Text('Peças (${_produtos.length - totalKits})'),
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
                      ? const AppEmptyState(
                          icon: Icons.view_in_ar_outlined,
                          title: 'Nenhum produto salvo no catálogo ainda.',
                          subtitle:
                              'Use a Calculadora de Precificação e clique em "Salvar no Catálogo de Produtos".',
                        )
                      : ListView.builder(
                          padding: const EdgeInsets.fromLTRB(16, 0, 16, 88),
                          itemCount: filtrados.length,
                          itemBuilder: (context, index) {
                            final p = filtrados[index];
                            final preco = (p['precoVendaSugerido'] as num?)?.toDouble() ?? 0.0;
                            final estoque = OrderWorkflowService.getAvailableStock(p, _produtos);
                            final pedidosAguardando = _pedidosAprovadosAguardandoProduto(p);
                            final tempo = (p['tempoImpressaoMinutos'] as num?)?.toInt() ?? 0;
                            final pecasMesa = ((p['quantidadePecasNaMesa'] as num?)?.toInt() ?? 1).clamp(1, 9999);
                            final arquivoNome = (p['arquivoFatiadoNome'] ?? '').toString().trim();
                            final linkModelo = (p['linkModeloOriginal'] ?? '').toString().trim();
                            final pathLocal3mf = (p['arquivoFatiadoPathLocal'] ?? '').toString().trim();
                            final extra = _parseFichaExtra(p);
                            final isKit = extra['isKit'] == true;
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
                                                label: const Text('Vender Conjunto'),
                                                style: ElevatedButton.styleFrom(
                                                  backgroundColor: const Color(0xFF16A34A),
                                                  foregroundColor: Colors.white,
                                                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                                ),
                                              )
                                            else ...[
                                              ElevatedButton.icon(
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
                                                onPressed: () => _abrirModalDarBaixa(p),
                                                icon: const Icon(Icons.point_of_sale_rounded, size: 17),
                                                label: const Text('Dar Baixa'),
                                                style: ElevatedButton.styleFrom(
                                                  backgroundColor: AppColors.primary,
                                                  foregroundColor: Colors.white,
                                                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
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
