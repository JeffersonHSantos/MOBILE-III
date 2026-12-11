import 'dart:convert';
import 'package:barcode_widget/barcode_widget.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../../database/db_helper.dart';
import '../../../services/quote_export_service.dart';
import '../../../services/slicer_parser_service.dart';
import '../../../widgets/barcode_scanner_modal.dart';
import '../../pricing/screens/pricing_calculator_screen.dart';

class ProductsScreen extends StatefulWidget {
  const ProductsScreen({super.key});

  @override
  State<ProductsScreen> createState() => _ProductsScreenState();
}

class _ProductsScreenState extends State<ProductsScreen> {
  final _currencyFormat = NumberFormat.currency(locale: 'pt_BR', symbol: 'R\$');
  List<Map<String, dynamic>> _produtos = [];
  String _busca = '';
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _carregarProdutos();
  }

  Future<void> _carregarProdutos() async {
    setState(() => _isLoading = true);
    final list = await DbHelper.getAll('produtos');
    if (mounted) {
      setState(() {
        _produtos = list;
        _isLoading = false;
      });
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
            Text(_currencyFormat.format(preco), style: const TextStyle(fontSize: 18, color: Color(0xFF4F46E5), fontWeight: FontWeight.w800)),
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
    final qtdCtrl = TextEditingController(text: '1');

    await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Dar Entrada • ${produto['nome'] ?? 'Produto'}'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Saldo atual em prateleira: $estoqueAtual un',
              style: const TextStyle(fontSize: 12, color: Color(0xFF64748B)),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: qtdCtrl,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'Quantidade para adicionar ao estoque',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancelar'),
          ),
          ElevatedButton.icon(
            onPressed: () async {
              final qtd = int.tryParse(qtdCtrl.text.trim()) ?? 0;
              if (qtd <= 0) return;
              await _ajustarEstoquePronto(produto, qtd);
              if (!ctx.mounted) return;
              Navigator.pop(ctx);
              if (mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text('+$qtd un adicionadas ao estoque de "${produto['nome']}"!'),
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
          backgroundColor: Color(0xFFD97706),
        ),
      );
      return;
    }

    String tipoBaixa = 'VENDA'; // 'VENDA' ou 'AVARIA'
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
                  style: const TextStyle(fontSize: 12, color: Color(0xFF64748B)),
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
                  decoration: const InputDecoration(
                    labelText: 'Quantidade',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                if (tipoBaixa == 'VENDA')
                  TextFormField(
                    controller: valorUnitCtrl,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(
                      labelText: 'Valor Unitário da Venda (R\$)',
                      border: OutlineInputBorder(),
                    ),
                  )
                else
                  DropdownButtonFormField<String>(
                    value: motivoAvaria,
                    decoration: const InputDecoration(
                      labelText: 'Motivo da Avaria / Perda',
                      border: OutlineInputBorder(),
                    ),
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
                  final unit = double.tryParse(valorUnitCtrl.text.replaceAll(',', '.')) ?? precoSugerido;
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
                  final unit = double.tryParse(valorUnitCtrl.text.replaceAll(',', '.')) ?? precoSugerido;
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
                          : const Color(0xFFDC2626),
                    ),
                  );
                }
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: tipoBaixa == 'VENDA'
                    ? const Color(0xFF16A34A)
                    : const Color(0xFFDC2626),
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

  Future<void> _enviarOrcamentoDoCatalogo(Map<String, dynamic> produto) async {
    final extra = _parseFichaExtra(produto);
    final SlicerTechnicalSheet? tech = extra['techSheet'] is Map
        ? SlicerTechnicalSheet.fromMap(Map<String, dynamic>.from(extra['techSheet'] as Map))
        : null;
    final pecas = ((produto['quantidadePecasNaMesa'] as num?)?.toInt() ?? 1).clamp(1, 9999);
    final precoUnit = (produto['precoVendaSugerido'] as num?)?.toDouble() ?? 0.0;
    final valorMesa = (extra['valorMesaTotal'] as num?)?.toDouble() ??
        (pecas > 1 ? precoUnit * pecas : precoUnit);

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
            final g = (pf['pesoUtilizadoGramas'] as num?)?.toDouble() ?? 0.0;
            parts.add('${f['marca']} - ${f['corNome']} (${f['material']}) ${g.toStringAsFixed(2)}g');
          }
        }
        materiaisResumo = parts.join(', ');
      }
    }

    if (!mounted) return;
    final exportData = QuoteExportData(
      projeto: (produto['nome'] ?? 'Projeto 3D').toString(),
      materiaisResumo: materiaisResumo,
      tempoMinutos: (produto['tempoImpressaoMinutos'] as num?)?.toInt() ?? 0,
      valorFinal: valorMesa,
      canalNome: (extra['canalNome'] ?? 'Venda Direta').toString(),
      formaPagamento: (extra['formaPagamento'] ?? 'Pix').toString(),
      quantidadePecas: pecas,
      valorUnitario: pecas > 1 ? (valorMesa / pecas) : null,
      alturaMm: tech?.maxHeightMm,
    );
    await QuoteExportService.showExportBottomSheet(context, exportData);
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

  @override
  Widget build(BuildContext context) {
    final filtrados = _produtos.where((p) {
      if (_busca.isEmpty) return true;
      final q = _busca.toLowerCase();
      return (p['nome'] ?? '').toString().toLowerCase().contains(q) ||
          (p['codigoBarrasProduto'] ?? '').toString().toLowerCase().contains(q);
    }).toList();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Catálogo de Produtos'),
        backgroundColor: const Color(0xFF4F46E5),
        foregroundColor: Colors.white,
        actions: [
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
        backgroundColor: const Color(0xFF4F46E5),
        foregroundColor: Colors.white,
        icon: const Icon(Icons.add),
        label: const Text('Novo Produto (via Precificação)'),
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: TextField(
                    controller: TextEditingController.fromValue(
                      TextEditingValue(text: _busca, selection: TextSelection.collapsed(offset: _busca.length)),
                    ),
                    decoration: InputDecoration(
                      hintText: 'Buscar produto por nome ou código de barras...',
                      prefixIcon: const Icon(Icons.search),
                      suffixIcon: IconButton(
                        icon: const Icon(Icons.qr_code_scanner_rounded),
                        onPressed: _abrirScanner,
                      ),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    onChanged: (val) => setState(() => _busca = val),
                  ),
                ),
                Expanded(
                  child: filtrados.isEmpty
                      ? Center(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(Icons.view_in_ar_outlined, size: 64, color: Colors.grey[400]),
                              const SizedBox(height: 12),
                              const Text('Nenhum produto salvo no catálogo ainda.'),
                              const SizedBox(height: 6),
                              const Text(
                                'Use a Calculadora de Precificação e clique em "Salvar no Catálogo de Produtos".',
                                style: TextStyle(color: Colors.grey, fontSize: 13),
                              ),
                            ],
                          ),
                        )
                      : ListView.builder(
                          padding: const EdgeInsets.fromLTRB(16, 0, 16, 88),
                          itemCount: filtrados.length,
                          itemBuilder: (context, index) {
                            final p = filtrados[index];
                            final preco = (p['precoVendaSugerido'] as num?)?.toDouble() ?? 0.0;
                            final estoque = (p['estoqueProntoUnidades'] as num?)?.toInt() ?? 0;
                            final tempo = (p['tempoImpressaoMinutos'] as num?)?.toInt() ?? 0;
                            final pecasMesa = ((p['quantidadePecasNaMesa'] as num?)?.toInt() ?? 1).clamp(1, 9999);
                            final arquivoNome = (p['arquivoFatiadoNome'] ?? '').toString().trim();
                            final extra = _parseFichaExtra(p);
                            final SlicerTechnicalSheet? tech = extra['techSheet'] is Map
                                ? SlicerTechnicalSheet.fromMap(Map<String, dynamic>.from(extra['techSheet'] as Map))
                                : null;

                            return Card(
                              margin: const EdgeInsets.only(bottom: 12),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                                side: const BorderSide(color: Color(0xFFE5E7EB)),
                              ),
                              child: Padding(
                                padding: const EdgeInsets.all(14),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                      children: [
                                        Expanded(
                                          child: Text(
                                            p['nome'] ?? 'Produto',
                                            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                                          ),
                                        ),
                                        Text(
                                          pecasMesa > 1
                                              ? '${_currencyFormat.format(preco)}/un'
                                              : _currencyFormat.format(preco),
                                          style: const TextStyle(
                                            fontWeight: FontWeight.w800,
                                            fontSize: 18,
                                            color: Color(0xFF4F46E5),
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      'Tempo: $tempo min${pecasMesa > 1 ? " ($pecasMesa un/mesa)" : ""} | Cód: ${p['codigoBarrasProduto'] ?? '-'}',
                                      style: const TextStyle(color: Colors.grey, fontSize: 12),
                                    ),
                                    if (arquivoNome.isNotEmpty) ...[
                                      const SizedBox(height: 4),
                                      Row(
                                        children: [
                                          const Icon(Icons.insert_drive_file_outlined, size: 13, color: Color(0xFF64748B)),
                                          const SizedBox(width: 4),
                                          Expanded(
                                            child: Text(
                                              arquivoNome,
                                              style: const TextStyle(fontSize: 11.5, color: Color(0xFF64748B)),
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ],
                                    if (tech != null && tech.hasAnyInfo) ...[
                                      const SizedBox(height: 8),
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
                                    const SizedBox(height: 10),
                                    Wrap(
                                      alignment: WrapAlignment.spaceBetween,
                                      crossAxisAlignment: WrapCrossAlignment.center,
                                      spacing: 8,
                                      runSpacing: 8,
                                      children: [
                                        Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                          decoration: BoxDecoration(
                                            color: const Color(0xFFEEF2FF),
                                            borderRadius: BorderRadius.circular(10),
                                          ),
                                          child: Text(
                                            'Prateleira: $estoque un',
                                            style: const TextStyle(
                                              fontWeight: FontWeight.w700,
                                              color: Color(0xFF1E1B4B),
                                            ),
                                          ),
                                        ),
                                        Wrap(
                                          spacing: 8,
                                          runSpacing: 6,
                                          crossAxisAlignment: WrapCrossAlignment.center,
                                          children: [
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
                                                backgroundColor: const Color(0xFF4F46E5),
                                                foregroundColor: Colors.white,
                                                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                              ),
                                            ),
                                            OutlinedButton.icon(
                                              key: Key('btn_enviar_orcamento_${p['id']}'),
                                              onPressed: () => _enviarOrcamentoDoCatalogo(p),
                                              icon: const Icon(Icons.share_rounded, size: 17),
                                              label: const Text('Enviar Orçamento'),
                                            ),
                                            OutlinedButton.icon(
                                              key: Key('btn_reabrir_precificacao_${p['id']}'),
                                              onPressed: () => _reabrirNaPrecificacao(p),
                                              icon: const Icon(Icons.calculate_outlined, size: 17),
                                              label: const Text('Precificar'),
                                            ),
                                            OutlinedButton.icon(
                                              onPressed: () => _mostrarEtiquetaCodigoBarras(p),
                                              icon: const Icon(Icons.qr_code_2_rounded, size: 18),
                                              label: const Text('Etiqueta'),
                                            ),
                                            IconButton(
                                              icon: const Icon(Icons.delete_outline, color: Colors.red),
                                              onPressed: () async {
                                                await DbHelper.delete('produtos', p['id']);
                                                await _carregarProdutos();
                                              },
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
        ? const Color(0xFFD97706)
        : highlight
            ? const Color(0xFF0284C7)
            : const Color(0xFF4F46E5);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          color: color,
        ),
      ),
    );
  }
}
