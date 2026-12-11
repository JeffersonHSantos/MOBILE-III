import 'dart:convert';
import 'dart:typed_data';
import 'package:barcode_widget/barcode_widget.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../../database/db_helper.dart';
import '../../../services/bundle_service.dart';
import '../../../services/cloud_sync_service.dart';
import '../../../services/image_paste_service.dart';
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
  String _busca = '';
  String _filtroTipo = 'TODOS'; // TODOS | PECAS | CONJUNTOS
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
    if (mounted) _carregarProdutos();
  }

  Future<void> _carregarProdutos() async {
    setState(() => _isLoading = true);
    final validadeDias = await DbHelper.getValidadeOrcamentoPadraoDias();
    final list = await DbHelper.getAll('produtos');
    if (mounted) {
      setState(() {
        _validadePadraoDias = validadeDias;
        _produtos = list;
        _isLoading = false;
      });
    }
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
              style: TextStyle(fontSize: 12, color: ctx.appTextSecondary),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: qtdCtrl,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'Quantidade para adicionar ao estoque',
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
              final valUnit = double.tryParse(valorCtrl.text.replaceAll(',', '.')) ?? precoSugerido;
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
    final precoUnit = (produto['precoVendaSugerido'] as num?)?.toDouble() ?? 0.0;
    final valorMesa = isKit
        ? precoUnit
        : ((extra['valorMesaTotal'] as num?)?.toDouble() ??
            (pecas > 1 ? precoUnit * pecas : precoUnit));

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
    final validadeDias = _validadePadraoDias;
    final nomeProjeto = (produto['nome'] ?? 'Projeto 3D').toString();
    final tempoMin = (produto['tempoImpressaoMinutos'] as num?)?.toInt() ?? 0;
    final exportData = QuoteExportData(
      projeto: nomeProjeto,
      materiaisResumo: materiaisResumo,
      tempoMinutos: tempoMin,
      valorFinal: valorMesa,
      valorOriginalSemDesconto: (isKit && valorOriginalSoma != null && valorOriginalSoma > valorMesa + 0.01)
          ? valorOriginalSoma
          : null,
      kitItems: kitItems,
      canalNome: (extra['canalNome'] ?? 'Venda Direta').toString(),
      formaPagamento: (extra['formaPagamento'] ?? 'Pix').toString(),
      validadeDias: validadeDias,
      quantidadePecas: pecas,
      valorUnitario: pecas > 1 ? (valorMesa / pecas) : null,
      alturaMm: tech?.maxHeightMm,
      thumbnailBytes: thumbBytes,
    );

    await QuoteExportService.showExportBottomSheet(
      context,
      exportData,
      onPrepareInteractiveLink: () async {
        final stamp = DateTime.now().millisecondsSinceEpoch.toString();
        final vendaId = 'venda_$stamp';
        final codigo = 'ORC-${stamp.substring(stamp.length - 6)}';
        await DbHelper.insert('vendas', {
          'id': vendaId,
          'codigoOrcamento': codigo,
          'clienteId': null,
          'canalVendaId': 'canal_1',
          'formaPagamentoId': 'fp_1',
          'dataCriacao': DateTime.now().toIso8601String(),
          'dataValidade': DateTime.now().add(Duration(days: validadeDias)).toIso8601String(),
          'valorTotal': valorMesa,
          'descontoAplicado': (isKit && valorOriginalSoma != null)
              ? (valorOriginalSoma - valorMesa).clamp(0.0, valorOriginalSoma)
              : 0.0,
          'valorJaPago': 0.0,
          'statusOrcamento': 'PENDENTE',
          'statusProducao': 'ORCAMENTO',
          'statusPagamento': 'PENDENTE',
          'observacoes':
              'Item: $nomeProjeto | ${materiaisResumo.isNotEmpty ? "Filamentos: $materiaisResumo | " : ""}Tempo: $tempoMin min',
          if (ImagePasteService.encodeBase64IfValid(thumbBytes) != null)
            'thumbnailBase64': ImagePasteService.encodeBase64IfValid(thumbBytes),
        });
        CloudSyncService.dataVersion.value++;
        return exportData.copyWith(vendaId: vendaId, codigoOrcamento: codigo);
      },
    );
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

  @override
  Widget build(BuildContext context) {
    final filtrados = _produtos.where((p) {
      final isKit = BundleService.isKitProduct(p);
      if (_filtroTipo == 'PECAS' && isKit) return false;
      if (_filtroTipo == 'CONJUNTOS' && !isKit) return false;
      if (_busca.isEmpty) return true;
      final q = _busca.toLowerCase();
      return (p['nome'] ?? '').toString().toLowerCase().contains(q) ||
          (p['codigoBarrasProduto'] ?? '').toString().toLowerCase().contains(q);
    }).toList();
    final totalKits = _produtos.where(BundleService.isKitProduct).length;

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
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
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
                            final estoque = (p['estoqueProntoUnidades'] as num?)?.toInt() ?? 0;
                            final tempo = (p['tempoImpressaoMinutos'] as num?)?.toInt() ?? 0;
                            final pecasMesa = ((p['quantidadePecasNaMesa'] as num?)?.toInt() ?? 1).clamp(1, 9999);
                            final arquivoNome = (p['arquivoFatiadoNome'] ?? '').toString().trim();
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
                                        ],
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment: CrossAxisAlignment.start,
                                            children: [
                                              Row(
                                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                                children: [
                                                  Expanded(
                                                    child: Text(
                                                      p['nome'] ?? 'Produto',
                                                      style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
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
                                    const SizedBox(height: 12),
                                    Wrap(
                                      alignment: WrapAlignment.spaceBetween,
                                      crossAxisAlignment: WrapCrossAlignment.center,
                                      spacing: 8,
                                      runSpacing: 8,
                                      children: [
                                        AppStatusBadge(
                                          label: 'Prateleira: $estoque un',
                                          color: estoque > 0 ? AppColors.primary : const Color(0xFF64748B),
                                          icon: Icons.inventory_2_outlined,
                                        ),
                                        Wrap(
                                          spacing: 8,
                                          runSpacing: 6,
                                          crossAxisAlignment: WrapCrossAlignment.center,
                                          children: [
                                            if (isKit) ...[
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
                                              ),
                                              OutlinedButton.icon(
                                                key: Key('btn_editar_kit_${p['id']}'),
                                                onPressed: () => _abrirMontarConjunto(existingKit: p),
                                                icon: const Icon(Icons.edit_outlined, size: 17),
                                                label: const Text('Editar Conjunto'),
                                              ),
                                            ] else ...[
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
                                              key: Key('btn_foto_produto_${p['id']}'),
                                              onPressed: () => _editarFotoProduto(p),
                                              icon: const Icon(Icons.add_a_photo_outlined, size: 17),
                                              label: Text(thumbBytes != null ? 'Trocar Foto' : 'Foto'),
                                            ),
                                            OutlinedButton.icon(
                                              key: Key('btn_enviar_orcamento_${p['id']}'),
                                              onPressed: () => _enviarOrcamentoDoCatalogo(p),
                                              icon: const Icon(Icons.share_rounded, size: 17),
                                              label: const Text('Enviar Orçamento'),
                                            ),
                                            if (!isKit)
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
                                              key: Key('btn_excluir_produto_${p['id']}'),
                                              tooltip: 'Excluir produto',
                                              icon: const Icon(Icons.delete_outline, color: AppColors.danger),
                                              onPressed: () => _excluirProduto(p),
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
