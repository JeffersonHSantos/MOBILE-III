import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../database/db_helper.dart';
import '../../../services/bundle_service.dart';
import '../../../services/image_paste_service.dart';
import '../../../services/insumo_catalog_service.dart';
import '../../../services/order_workflow_service.dart';
import '../../../services/pricing_calculator_service.dart';
import '../../../services/public_quote_service.dart';
import '../../../services/quote_export_service.dart';
import '../../../utils/number_parser.dart';
import '../../../widgets/app_ui.dart';
import '../../../widgets/project_photo_picker.dart';

/// Tela para montar ou editar um Conjunto (Kit) combinando peças do Catálogo/Estoque,
/// somando seus valores automaticamente e permitindo descontos blindados contra prejuízo.
class BundleBuilderScreen extends StatefulWidget {
  final Map<String, dynamic>? existingKit;

  const BundleBuilderScreen({super.key, this.existingKit});

  @override
  State<BundleBuilderScreen> createState() => _BundleBuilderScreenState();
}

class _BundleBuilderScreenState extends State<BundleBuilderScreen> {
  final _currency = NumberFormat.currency(locale: 'pt_BR', symbol: 'R\$');
  final _nomeCtrl = TextEditingController();
  final _buscaCtrl = TextEditingController();
  final _descontoCtrl = TextEditingController(text: '0');

  List<Map<String, dynamic>> _pecasDisponiveis = [];
  List<Map<String, dynamic>> _insumosDisponiveis = [];
  final Map<String, BundleItemSelection> _selecionados = {};
  Uint8List? _fotoBytes;
  String _busca = '';
  String _filtroOrigem = 'TODOS'; // 'TODOS' | 'PECAS' | 'INSUMOS'
  bool _somenteEmEstoque = false;
  String _modoDesconto = 'PCT'; // 'PCT' ou 'BRL'
  double _descontoPctSolicitado = 0.0;
  double? _descontoValorSolicitado;
  CommercialRoundingMode _roundingMode = CommercialRoundingMode.none;
  bool _isLoading = true;
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    _carregarPecas();
  }

  @override
  void dispose() {
    _nomeCtrl.dispose();
    _buscaCtrl.dispose();
    _descontoCtrl.dispose();
    super.dispose();
  }

  Future<void> _carregarPecas() async {
    setState(() => _isLoading = true);
    final todos = await DbHelper.getAll('produtos');
    final allInsumos = await DbHelper.getAll('insumos');
    final individuais = todos.where((p) => !BundleService.isKitProduct(p)).toList();
    final acessorios = allInsumos.where(InsumoCatalogService.isCatalogAccessory).toList();
    // Itens em estoque (> 0) sempre aparecem primeiro na seleção
    individuais.sort((a, b) {
      final estA = (a['estoqueProntoUnidades'] as num?)?.toInt() ?? 0;
      final estB = (b['estoqueProntoUnidades'] as num?)?.toInt() ?? 0;
      final temA = estA > 0 ? 1 : 0;
      final temB = estB > 0 ? 1 : 0;
      if (temA != temB) return temB.compareTo(temA);
      if (estA != estB) return estB.compareTo(estA);
      return (a['nome'] ?? '').toString().toLowerCase().compareTo(
            (b['nome'] ?? '').toString().toLowerCase(),
          );
    });
    acessorios.sort((a, b) {
      final estA = (a['quantidadeAtual'] as num?)?.toInt() ?? 0;
      final estB = (b['quantidadeAtual'] as num?)?.toInt() ?? 0;
      final temA = estA > 0 ? 1 : 0;
      final temB = estB > 0 ? 1 : 0;
      if (temA != temB) return temB.compareTo(temA);
      if (estA != estB) return estB.compareTo(estA);
      return (a['nome'] ?? '').toString().toLowerCase().compareTo(
            (b['nome'] ?? '').toString().toLowerCase(),
          );
    });

    if (widget.existingKit != null) {
      final kit = widget.existingKit!;
      final extra = BundleService.parseExtra(kit);
      _nomeCtrl.text = (kit['nome'] ?? '').toString();
      _fotoBytes = ImagePasteService.decodeBase64Safe(extra['thumbnailBase64']);
      final savedPct = (extra['descontoPercentual'] as num?)?.toDouble() ?? 0.0;
      _modoDesconto = 'PCT';
      _descontoPctSolicitado = savedPct;
      _descontoCtrl.text = savedPct.toStringAsFixed(1);

      final rawItems = extra['kitItems'];
      if (rawItems is List) {
        for (final raw in rawItems) {
          if (raw is! Map) continue;
          final m = Map<String, dynamic>.from(raw);
          final linkedInsId = BundleService.extractKitItemInsumoId(m);
          if (linkedInsId != null) {
            final keyId = InsumoCatalogService.catalogProductIdForInsumo(linkedInsId);
            final matchIns = acessorios.where((i) => i['id']?.toString() == linkedInsId);
            final estoque = matchIns.isNotEmpty
                ? ((matchIns.first['quantidadeAtual'] as num?)?.toInt() ?? 0)
                : 0;
            final thumb = matchIns.isNotEmpty
                ? InsumoCatalogService.decodeThumbnail(matchIns.first)
                : null;
            _selecionados[keyId] = BundleItemSelection(
              produtoId: keyId,
              nome: (m['nome'] ?? 'Acessório').toString(),
              quantidade: ((m['quantidade'] as num?)?.toInt() ?? 1).clamp(1, 9999),
              precoUnitario: (m['precoUnitario'] as num?)?.toDouble() ?? 0.0,
              custoUnitario: (m['custoUnitario'] as num?)?.toDouble() ?? 0.0,
              tempoUnitarioMinutos: 0,
              estoqueProntoUnidades: estoque,
              thumbnailBytes: thumb,
              isInsumo: true,
            );
            continue;
          }
          final prodId = (m['produtoId'] ?? '').toString();
          if (prodId.isEmpty) continue;
          final match = individuais.where((p) => p['id']?.toString() == prodId);
          final estoque = match.isNotEmpty
              ? ((match.first['estoqueProntoUnidades'] as num?)?.toInt() ?? 0)
              : 0;
          final thumb = match.isNotEmpty
              ? ImagePasteService.decodeBase64Safe(BundleService.parseExtra(match.first)['thumbnailBase64'])
              : null;
          _selecionados[prodId] = BundleItemSelection(
            produtoId: prodId,
            nome: (m['nome'] ?? 'Peça 3D').toString(),
            quantidade: ((m['quantidade'] as num?)?.toInt() ?? 1).clamp(1, 9999),
            precoUnitario: (m['precoUnitario'] as num?)?.toDouble() ?? 0.0,
            custoUnitario: (m['custoUnitario'] as num?)?.toDouble() ?? 0.0,
            tempoUnitarioMinutos: (m['tempoUnitarioMinutos'] as num?)?.toInt() ?? 0,
            estoqueProntoUnidades: estoque,
            thumbnailBytes: thumb,
          );
        }
      }
    }

    if (mounted) {
      setState(() {
        _pecasDisponiveis = individuais;
        _insumosDisponiveis = acessorios;
        _isLoading = false;
      });
    }
  }

  BundleCalculationResult _calcular() {
    return BundleService.calculate(
      items: _selecionados.values.toList(),
      descontoPercentualSolicitado: _modoDesconto == 'PCT' ? _descontoPctSolicitado : 0.0,
      descontoValorSolicitado: _modoDesconto == 'BRL' ? (_descontoValorSolicitado ?? 0.0) : null,
      roundingMode: _roundingMode,
    );
  }

  void _selecionarTudoEmEstoque({bool usarQuantidadeTotalEstoque = false}) {
    final emEstoque = _pecasDisponiveis
        .where((p) => ((p['estoqueProntoUnidades'] as num?)?.toInt() ?? 0) > 0)
        .toList();
    if (emEstoque.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Nenhuma peça com estoque disponível (> 0 un) no catálogo.'),
          backgroundColor: AppColors.warningDark,
        ),
      );
      return;
    }

    setState(() {
      for (final prod in emEstoque) {
        final prodId = (prod['id'] ?? '').toString();
        if (prodId.isEmpty) continue;
        final estoque = ((prod['estoqueProntoUnidades'] as num?)?.toInt() ?? 0).clamp(1, 9999);
        final qtdDesejada = usarQuantidadeTotalEstoque ? estoque : 1;
        final existing = _selecionados[prodId];
        if (existing != null) {
          _selecionados[prodId] = existing.copyWith(
            quantidade: usarQuantidadeTotalEstoque ? estoque : existing.quantidade,
          );
        } else {
          final costInfo = BundleService.extractProductCost(prod);
          final extra = BundleService.parseExtra(prod);
          final pecasMesa = ((prod['quantidadePecasNaMesa'] as num?)?.toInt() ?? 1).clamp(1, 9999);
          final tempoMesa = (prod['tempoImpressaoMinutos'] as num?)?.toInt() ?? 0;
          final tempoUnit = pecasMesa > 1 ? (tempoMesa / pecasMesa).round() : tempoMesa;
          final thumb = ImagePasteService.decodeBase64Safe(extra['thumbnailBase64']);

          _selecionados[prodId] = BundleItemSelection(
            produtoId: prodId,
            nome: (prod['nome'] ?? 'Peça 3D').toString(),
            quantidade: qtdDesejada,
            precoUnitario: (prod['precoVendaSugerido'] as num?)?.toDouble() ?? 0.0,
            custoUnitario: costInfo.custoUnitario,
            custoEstimado: costInfo.estimado,
            tempoUnitarioMinutos: tempoUnit,
            estoqueProntoUnidades: estoque,
            thumbnailBytes: thumb,
          );
          _fotoBytes ??= thumb;
        }
      }
    });

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          usarQuantidadeTotalEstoque
              ? '${emEstoque.length} item(ns) selecionados com toda a quantidade em estoque!'
              : '${emEstoque.length} item(ns) em estoque adicionados ao conjunto!',
        ),
        backgroundColor: AppColors.success,
      ),
    );
  }

  void _alterarQuantidadePeca(Map<String, dynamic> prod, int delta) {
    final prodId = (prod['id'] ?? '').toString();
    if (prodId.isEmpty) return;

    setState(() {
      final existing = _selecionados[prodId];
      if (existing != null) {
        final novaQtd = existing.quantidade + delta;
        if (novaQtd <= 0) {
          _selecionados.remove(prodId);
        } else {
          _selecionados[prodId] = existing.copyWith(quantidade: novaQtd);
        }
      } else if (delta > 0) {
        final costInfo = BundleService.extractProductCost(prod);
        final extra = BundleService.parseExtra(prod);
        final pecasMesa = ((prod['quantidadePecasNaMesa'] as num?)?.toInt() ?? 1).clamp(1, 9999);
        final tempoMesa = (prod['tempoImpressaoMinutos'] as num?)?.toInt() ?? 0;
        final tempoUnit = pecasMesa > 1 ? (tempoMesa / pecasMesa).round() : tempoMesa;
        final thumb = ImagePasteService.decodeBase64Safe(extra['thumbnailBase64']);

        _selecionados[prodId] = BundleItemSelection(
          produtoId: prodId,
          nome: (prod['nome'] ?? 'Peça 3D').toString(),
          quantidade: delta,
          precoUnitario: (prod['precoVendaSugerido'] as num?)?.toDouble() ?? 0.0,
          custoUnitario: costInfo.custoUnitario,
          custoEstimado: costInfo.estimado,
          tempoUnitarioMinutos: tempoUnit,
          estoqueProntoUnidades: (prod['estoqueProntoUnidades'] as num?)?.toInt() ?? 0,
          thumbnailBytes: thumb,
        );
        // Se ainda não há foto no conjunto, sugere a primeira peça com foto
        _fotoBytes ??= thumb;
      }
    });
  }

  void _alterarQuantidadeInsumo(Map<String, dynamic> ins, int delta) {
    final insId = (ins['id'] ?? '').toString();
    if (insId.isEmpty) return;
    final keyId = InsumoCatalogService.catalogProductIdForInsumo(insId);

    setState(() {
      final existing = _selecionados[keyId];
      if (existing != null) {
        final novaQtd = existing.quantidade + delta;
        if (novaQtd <= 0) {
          _selecionados.remove(keyId);
        } else {
          _selecionados[keyId] = existing.copyWith(quantidade: novaQtd);
        }
      } else if (delta > 0) {
        final preco = InsumoCatalogService.effectiveSellingPrice(ins);
        final custo = InsumoCatalogService.unitCost(ins);
        final estoque = ((ins['quantidadeAtual'] as num?)?.toInt() ?? 0).clamp(0, 999999);
        final thumb = InsumoCatalogService.decodeThumbnail(ins);

        _selecionados[keyId] = BundleItemSelection(
          produtoId: keyId,
          nome: (ins['nome'] ?? 'Acessório').toString(),
          quantidade: delta,
          precoUnitario: preco,
          custoUnitario: custo,
          custoEstimado: false,
          tempoUnitarioMinutos: 0,
          estoqueProntoUnidades: estoque,
          thumbnailBytes: thumb,
          isInsumo: true,
        );
        _fotoBytes ??= thumb;
      }
    });
  }

  Future<void> _editarCustoUnitario(BundleItemSelection item) async {
    final ctrl = TextEditingController(text: item.custoUnitario.toStringAsFixed(2));
    final novo = await showDialog<double>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Custo Unitário • ${item.nome}'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Este valor define o piso mínimo protegido contra prejuízo ao aplicar descontos no conjunto.',
              style: TextStyle(fontSize: 12.5, color: ctx.appTextSecondary),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: ctrl,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              autofocus: true,
              decoration: const InputDecoration(
                labelText: 'Custo de Produção Unitário (R\$)',
                prefixIcon: Icon(Icons.shield_outlined),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
          ElevatedButton(
            onPressed: () {
              final val = NumberParser.parseDouble(ctrl.text, item.custoUnitario).clamp(0.0, 999999.0);
              Navigator.pop(ctx, val);
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary,
              foregroundColor: Colors.white,
            ),
            child: const Text('Aplicar'),
          ),
        ],
      ),
    );
    if (novo != null && mounted) {
      setState(() {
        _selecionados[item.produtoId] = item.copyWith(
          custoUnitario: novo,
          custoEstimado: false,
        );
      });
    }
  }

  Future<void> _salvarConjunto({bool enviarOrcamentoApos = false}) async {
    final nome = _nomeCtrl.text.trim();
    if (nome.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Informe um nome para o conjunto (ex.: Kit 3 Vasos).'),
          backgroundColor: AppColors.warningDark,
        ),
      );
      return;
    }
    if (_selecionados.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Selecione pelo menos 1 peça ou insumo do catálogo para montar o conjunto.'),
          backgroundColor: AppColors.warningDark,
        ),
      );
      return;
    }

    setState(() => _isSaving = true);
    try {
      final calc = _calcular();
      final items = _selecionados.values.toList();
      final savedKit = await BundleService.saveKitToCatalog(
        existingKitId: widget.existingKit?['id']?.toString(),
        nome: nome,
        items: items,
        calc: calc,
        thumbnailBytes: _fotoBytes,
        codigoBarras: widget.existingKit?['codigoBarrasProduto']?.toString(),
      );

      if (!mounted) return;
      if (enviarOrcamentoApos) {
        final validadeDias = await DbHelper.getValidadeOrcamentoPadraoDias();
        if (!mounted) return;
        final kitLines = items
            .map((i) => PublicQuoteKitItem(
                  nome: i.nome,
                  quantidade: i.quantidade,
                  precoUnitario: i.precoUnitario,
                ))
            .toList();
        final exportData = QuoteExportData(
          projeto: nome,
          materiaisResumo: 'Conjunto: ${items.map((i) => "${i.quantidade}x ${i.nome}").join(" + ")}',
          tempoMinutos: calc.tempoTotalMinutos,
          valorFinal: calc.precoFinalConjunto,
          valorOriginalSemDesconto: calc.descontoAplicadoValor > 0.01 ? calc.somaPrecosOriginais : null,
          kitItems: kitLines,
          canalNome: 'Venda Direta',
          formaPagamento: 'Pix',
          validadeDias: validadeDias,
          quantidadePecas: 1,
          thumbnailBytes: _fotoBytes,
          isCatalogItem: true,
          estoqueDisponivel: calc.kitsMontaveisEmPrateleira,
        );

        await QuoteExportService.showExportBottomSheet(
          context,
          exportData,
          onPrepareInteractiveLink: () async {
            final created = await OrderWorkflowService.createQuoteFromCatalogProduct(
              produto: savedKit,
              valorTotal: calc.precoFinalConjunto,
              descontoAplicado: calc.descontoAplicadoValor,
              validadeDias: validadeDias,
              quantidadePecas: 1,
              thumbnailBytes: _fotoBytes,
              observacoes:
                  'Item: $nome | Estoque: ${calc.kitsMontaveisEmPrateleira} un | Conjunto (${calc.totalPecasNoConjunto} peças): ${items.map((i) => "${i.quantidade}x ${i.nome}").join(" + ")} | Tempo: ${calc.tempoTotalMinutos} min',
            );
            return exportData.copyWith(vendaId: created.vendaId, codigoOrcamento: created.codigoOrcamento);
          },
        );
      }

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Conjunto "${savedKit['nome']}" salvo no Catálogo!'),
          backgroundColor: AppColors.success,
        ),
      );
      Navigator.pop(context, true);
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final calc = _calcular();
    final totalPecasEmEstoque = _pecasDisponiveis
        .where((p) => ((p['estoqueProntoUnidades'] as num?)?.toInt() ?? 0) > 0)
        .length;
    final totalInsumosEmEstoque = _insumosDisponiveis
        .where((i) => ((i['quantidadeAtual'] as num?)?.toInt() ?? 0) > 0)
        .length;
    final totalEmEstoque = totalPecasEmEstoque + totalInsumosEmEstoque;

    final filtradasPecas = _filtroOrigem == 'INSUMOS'
        ? const <Map<String, dynamic>>[]
        : _pecasDisponiveis.where((p) {
            if (_somenteEmEstoque) {
              final est = (p['estoqueProntoUnidades'] as num?)?.toInt() ?? 0;
              if (est <= 0) return false;
            }
            if (_busca.trim().isEmpty) return true;
            return (p['nome'] ?? '').toString().toLowerCase().contains(_busca.trim().toLowerCase());
          }).toList();

    final filtradosInsumos = _filtroOrigem == 'PECAS'
        ? const <Map<String, dynamic>>[]
        : _insumosDisponiveis.where((ins) {
            if (_somenteEmEstoque) {
              final est = (ins['quantidadeAtual'] as num?)?.toInt() ?? 0;
              if (est <= 0) return false;
            }
            if (_busca.trim().isEmpty) return true;
            return (ins['nome'] ?? '').toString().toLowerCase().contains(_busca.trim().toLowerCase());
          }).toList();

    final itensVisiveis = <({bool isInsumo, Map<String, dynamic> data})>[
      for (final p in filtradasPecas) (isInsumo: false, data: p),
      for (final ins in filtradosInsumos) (isInsumo: true, data: ins),
    ];

    final maxSliderPct = calc.descontoMaximoSeguroPercentual.clamp(0.0, 100.0);
    final currentSliderPct = (_modoDesconto == 'PCT'
            ? _descontoPctSolicitado
            : calc.descontoAplicadoPercentual)
        .clamp(0.0, maxSliderPct);

    return Scaffold(
      appBar: AppBar(
        title: Text(widget.existingKit != null ? 'Editar Conjunto (Kit)' : 'Montar Conjunto (Kit)'),
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(18, 18, 18, 36),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 880),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // 1. NOME E FOTO DO CONJUNTO
                      const AppSectionHeader(
                        icon: Icons.workspaces_rounded,
                        iconColor: AppColors.primary,
                        title: '1. Identidade & Foto do Conjunto',
                        subtitle: 'Salvo automaticamente na categoria Conjuntos do Catálogo',
                        trailing: AppStatusBadge(
                          label: 'Categoria: Conjunto',
                          color: AppColors.primary,
                          compact: true,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Card(
                        margin: const EdgeInsets.only(bottom: 18),
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              TextFormField(
                                key: const Key('input_kit_nome'),
                                controller: _nomeCtrl,
                                decoration: const InputDecoration(
                                  labelText: 'Nome do Conjunto / Kit',
                                  hintText: 'Ex: Kit Presépio 5 Peças ou Conjunto 3 Vasos',
                                  prefixIcon: Icon(Icons.layers_rounded),
                                ),
                              ),
                              const SizedBox(height: 12),
                              ProjectPhotoPickerCard(
                                imageBytes: _fotoBytes,
                                title: 'Foto do Conjunto',
                                subtitle:
                                    'Dê Ctrl+V para colar um print/foto do kit montado ou escolha da galeria.',
                                onChanged: (bytes) => setState(() => _fotoBytes = bytes),
                              ),
                            ],
                          ),
                        ),
                      ),

                      // 2. ESCOLHER PEÇAS E INSUMOS DO CATÁLOGO / ESTOQUE
                      AppSectionHeader(
                        icon: Icons.inventory_2_rounded,
                        iconColor: AppColors.cyan,
                        title: '2. Selecionar Peças e Insumos do Catálogo',
                        subtitle: _selecionados.isEmpty
                            ? 'Combine peças 3D e/ou insumos acessórios tocando no +'
                            : (_selecionados.values.any((i) => i.isInsumo)
                                ? '${_selecionados.length} item(ns) • ${calc.totalPecasNoConjunto} unidade(s) selecionadas'
                                : '${_selecionados.length} modelo(s) • ${calc.totalPecasNoConjunto} peça(s) selecionadas'),
                      ),
                      const SizedBox(height: 10),
                      Card(
                        margin: const EdgeInsets.only(bottom: 18),
                        child: Padding(
                          padding: const EdgeInsets.all(14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              TextField(
                                controller: _buscaCtrl,
                                decoration: const InputDecoration(
                                  hintText: 'Filtrar peças ou insumos acessórios...',
                                  prefixIcon: Icon(Icons.search),
                                  isDense: true,
                                ),
                                onChanged: (v) => setState(() => _busca = v),
                              ),
                              const SizedBox(height: 10),
                              Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  ChoiceChip(
                                    key: const Key('chip_bundle_origem_todos'),
                                    label: Text('Todos (${_pecasDisponiveis.length + _insumosDisponiveis.length})'),
                                    selected: _filtroOrigem == 'TODOS',
                                    onSelected: (_) => setState(() => _filtroOrigem = 'TODOS'),
                                  ),
                                  ChoiceChip(
                                    key: const Key('chip_bundle_origem_pecas'),
                                    label: Text('Peças (${_pecasDisponiveis.length})'),
                                    selected: _filtroOrigem == 'PECAS',
                                    onSelected: (_) => setState(() => _filtroOrigem = 'PECAS'),
                                  ),
                                  ChoiceChip(
                                    key: const Key('chip_bundle_origem_insumos'),
                                    avatar: const Icon(Icons.extension_outlined, size: 15),
                                    label: Text('Insumos (${_insumosDisponiveis.length})'),
                                    selected: _filtroOrigem == 'INSUMOS',
                                    onSelected: (_) => setState(() => _filtroOrigem = 'INSUMOS'),
                                  ),
                                  FilterChip(
                                    key: const Key('chip_bundle_somente_estoque'),
                                    avatar: Icon(
                                      Icons.inventory_2_rounded,
                                      size: 15,
                                      color: _somenteEmEstoque ? Colors.white : AppColors.successDark,
                                    ),
                                    label: Text('Somente em estoque ($totalEmEstoque)'),
                                    selected: _somenteEmEstoque,
                                    selectedColor: AppColors.successDark,
                                    checkmarkColor: Colors.white,
                                    labelStyle: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                      color: _somenteEmEstoque ? Colors.white : context.appTextPrimary,
                                    ),
                                    onSelected: (v) => setState(() => _somenteEmEstoque = v),
                                  ),
                                  if (totalPecasEmEstoque > 0)
                                    FilledButton.tonalIcon(
                                      key: const Key('btn_selecionar_tudo_estoque'),
                                      onPressed: () => _selecionarTudoEmEstoque(),
                                      icon: const Icon(Icons.done_all_rounded, size: 16),
                                      label: const Text('Selecionar tudo em estoque'),
                                      style: FilledButton.styleFrom(
                                        visualDensity: VisualDensity.compact,
                                        backgroundColor: context.appTint(AppColors.primary, lightAlpha: 0.14, darkAlpha: 0.28),
                                        foregroundColor: context.appPrimary,
                                      ),
                                    ),
                                  if (totalPecasEmEstoque > 0 && _selecionados.isNotEmpty)
                                    OutlinedButton.icon(
                                      key: const Key('btn_usar_qtd_total_estoque'),
                                      onPressed: () => _selecionarTudoEmEstoque(usarQuantidadeTotalEstoque: true),
                                      icon: const Icon(Icons.layers_rounded, size: 15),
                                      label: const Text('Usar qtd. total em estoque'),
                                      style: OutlinedButton.styleFrom(
                                        visualDensity: VisualDensity.compact,
                                      ),
                                    ),
                                  if (_selecionados.isNotEmpty)
                                    TextButton.icon(
                                      key: const Key('btn_limpar_selecao_conjunto'),
                                      onPressed: () => setState(() => _selecionados.clear()),
                                      icon: const Icon(Icons.clear_all_rounded, size: 16, color: AppColors.danger),
                                      label: const Text('Limpar', style: TextStyle(color: AppColors.danger)),
                                      style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
                                    ),
                                ],
                              ),
                              const SizedBox(height: 12),
                              if (itensVisiveis.isEmpty)
                                const Padding(
                                  padding: EdgeInsets.symmetric(vertical: 18),
                                  child: AppEmptyState(
                                    icon: Icons.view_in_ar_outlined,
                                    title: 'Nenhuma peça ou insumo encontrado',
                                    subtitle:
                                        'Salve peças pela Calculadora de Precificação ou cadastre insumos Acessórios no Estoque para montar conjuntos.',
                                  ),
                                )
                              else
                                for (int i = 0; i < itensVisiveis.length; i++) ...[
                                  if (i > 0) Divider(height: 14, color: context.appBorder),
                                  Builder(
                                    builder: (context) {
                                      final entry = itensVisiveis[i];
                                      if (entry.isInsumo) {
                                        final ins = entry.data;
                                        final insId = (ins['id'] ?? '').toString();
                                        final keyId = InsumoCatalogService.catalogProductIdForInsumo(insId);
                                        final sel = _selecionados[keyId];
                                        final qtd = sel?.quantidade ?? 0;
                                        final preco = InsumoCatalogService.effectiveSellingPrice(ins);
                                        final custo = sel?.custoUnitario ?? InsumoCatalogService.unitCost(ins);
                                        final estoque = ((ins['quantidadeAtual'] as num?)?.toInt() ?? 0).clamp(0, 999999);
                                        final thumb = InsumoCatalogService.decodeThumbnail(ins);

                                        return Row(
                                          children: [
                                            Container(
                                              width: 46,
                                              height: 46,
                                              decoration: BoxDecoration(
                                                color: context.appTint(AppColors.cyan, lightAlpha: 0.09, darkAlpha: 0.18),
                                                borderRadius: BorderRadius.circular(10),
                                                border: Border.all(
                                                  color: qtd > 0 ? AppColors.cyan : context.appBorder,
                                                  width: qtd > 0 ? 1.6 : 1,
                                                ),
                                              ),
                                              clipBehavior: Clip.antiAlias,
                                              child: thumb != null
                                                  ? Image.memory(thumb, fit: BoxFit.cover)
                                                  : const Icon(Icons.extension_outlined, color: AppColors.cyan, size: 22),
                                            ),
                                            const SizedBox(width: 10),
                                            Expanded(
                                              child: Column(
                                                crossAxisAlignment: CrossAxisAlignment.start,
                                                children: [
                                                  Row(
                                                    children: [
                                                      Expanded(
                                                        child: Text(
                                                          (ins['nome'] ?? 'Acessório').toString(),
                                                          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5),
                                                          maxLines: 1,
                                                          overflow: TextOverflow.ellipsis,
                                                        ),
                                                      ),
                                                      const SizedBox(width: 6),
                                                      const AppStatusBadge(
                                                        label: 'INSUMO',
                                                        color: AppColors.cyan,
                                                        compact: true,
                                                      ),
                                                    ],
                                                  ),
                                                  const SizedBox(height: 2),
                                                  Wrap(
                                                    spacing: 8,
                                                    runSpacing: 2,
                                                    children: [
                                                      Text(
                                                        'Venda: ${_currency.format(preco)}',
                                                        style: TextStyle(
                                                          fontSize: 11.5,
                                                          fontWeight: FontWeight.w700,
                                                          color: context.appPrimary,
                                                        ),
                                                      ),
                                                      InkWell(
                                                        onTap: sel != null ? () => _editarCustoUnitario(sel) : null,
                                                        child: Text(
                                                          'Custo: ${_currency.format(custo)}${sel != null ? " ✎" : ""}',
                                                          style: TextStyle(
                                                            fontSize: 11.5,
                                                            color: context.appTextSecondary,
                                                            decoration: sel != null ? TextDecoration.underline : null,
                                                          ),
                                                        ),
                                                      ),
                                                      Text(
                                                        'Estoque: $estoque un',
                                                        style: TextStyle(
                                                          fontSize: 11.5,
                                                          color: estoque > 0 ? AppColors.success : AppColors.warningDark,
                                                          fontWeight: FontWeight.w600,
                                                        ),
                                                      ),
                                                    ],
                                                  ),
                                                ],
                                              ),
                                            ),
                                            const SizedBox(width: 8),
                                            Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                IconButton(
                                                  key: Key('btn_kit_rem_insumo_$insId'),
                                                  visualDensity: VisualDensity.compact,
                                                  onPressed: qtd > 0 ? () => _alterarQuantidadeInsumo(ins, -1) : null,
                                                  icon: const Icon(Icons.remove_circle_outline_rounded),
                                                ),
                                                SizedBox(
                                                  width: 24,
                                                  child: Text(
                                                    '$qtd',
                                                    textAlign: TextAlign.center,
                                                    style: tabularStyle(
                                                      TextStyle(
                                                        fontWeight: FontWeight.w800,
                                                        fontSize: 14,
                                                        color: qtd > 0 ? AppColors.cyan : context.appTextSecondary,
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                                IconButton(
                                                  key: Key('btn_kit_add_insumo_$insId'),
                                                  visualDensity: VisualDensity.compact,
                                                  onPressed: () => _alterarQuantidadeInsumo(ins, 1),
                                                  icon: const Icon(Icons.add_circle_rounded, color: AppColors.cyan),
                                                ),
                                              ],
                                            ),
                                          ],
                                        );
                                      }

                                      final p = entry.data;
                                      final pId = (p['id'] ?? '').toString();
                                      final sel = _selecionados[pId];
                                      final qtd = sel?.quantidade ?? 0;
                                      final preco = (p['precoVendaSugerido'] as num?)?.toDouble() ?? 0.0;
                                      final estoque = (p['estoqueProntoUnidades'] as num?)?.toInt() ?? 0;
                                      final costInfo = sel != null
                                          ? (custoUnitario: sel.custoUnitario, estimado: sel.custoEstimado)
                                          : BundleService.extractProductCost(p);
                                      final thumb = ImagePasteService.decodeBase64Safe(
                                        BundleService.parseExtra(p)['thumbnailBase64'],
                                      );

                                      return Row(
                                        children: [
                                          Container(
                                            width: 46,
                                            height: 46,
                                            decoration: BoxDecoration(
                                              color: context.appSurfaceAlt,
                                              borderRadius: BorderRadius.circular(10),
                                              border: Border.all(
                                                color: qtd > 0 ? context.appPrimary : context.appBorder,
                                                width: qtd > 0 ? 1.6 : 1,
                                              ),
                                            ),
                                            clipBehavior: Clip.antiAlias,
                                            child: thumb != null
                                                ? Image.memory(thumb, fit: BoxFit.cover)
                                                : Icon(Icons.view_in_ar_outlined,
                                                    color: context.appTextSecondary, size: 22),
                                          ),
                                          const SizedBox(width: 10),
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment: CrossAxisAlignment.start,
                                              children: [
                                                Text(
                                                  (p['nome'] ?? 'Peça').toString(),
                                                  style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5),
                                                  maxLines: 1,
                                                  overflow: TextOverflow.ellipsis,
                                                ),
                                                const SizedBox(height: 2),
                                                Wrap(
                                                  spacing: 8,
                                                  runSpacing: 2,
                                                  children: [
                                                    Text(
                                                      'Venda: ${_currency.format(preco)}',
                                                      style: TextStyle(
                                                        fontSize: 11.5,
                                                        fontWeight: FontWeight.w700,
                                                        color: context.appPrimary,
                                                      ),
                                                    ),
                                                    InkWell(
                                                      onTap: sel != null ? () => _editarCustoUnitario(sel) : null,
                                                      child: Text(
                                                        'Custo${costInfo.estimado ? " est." : ""}: ${_currency.format(costInfo.custoUnitario)}${sel != null ? " ✎" : ""}',
                                                        style: TextStyle(
                                                          fontSize: 11.5,
                                                          color: context.appTextSecondary,
                                                          decoration: sel != null ? TextDecoration.underline : null,
                                                        ),
                                                      ),
                                                    ),
                                                    Text(
                                                      'Estoque: $estoque un',
                                                      style: TextStyle(
                                                        fontSize: 11.5,
                                                        color: estoque > 0 ? AppColors.success : AppColors.warningDark,
                                                        fontWeight: FontWeight.w600,
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                              ],
                                            ),
                                          ),
                                          const SizedBox(width: 8),
                                          Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              IconButton(
                                                key: Key('btn_kit_rem_$pId'),
                                                visualDensity: VisualDensity.compact,
                                                onPressed: qtd > 0 ? () => _alterarQuantidadePeca(p, -1) : null,
                                                icon: const Icon(Icons.remove_circle_outline_rounded),
                                              ),
                                              SizedBox(
                                                width: 24,
                                                child: Text(
                                                  '$qtd',
                                                  textAlign: TextAlign.center,
                                                  style: tabularStyle(
                                                    TextStyle(
                                                      fontWeight: FontWeight.w800,
                                                      fontSize: 14,
                                                      color: qtd > 0 ? context.appPrimary : context.appTextSecondary,
                                                    ),
                                                  ),
                                                ),
                                              ),
                                              IconButton(
                                                key: Key('btn_kit_add_$pId'),
                                                visualDensity: VisualDensity.compact,
                                                onPressed: () => _alterarQuantidadePeca(p, 1),
                                                icon: Icon(Icons.add_circle_rounded, color: context.appPrimary),
                                              ),
                                            ],
                                          ),
                                        ],
                                      );
                                    },
                                  ),
                                ],
                            ],
                          ),
                        ),
                      ),

                      // 3. SOMA AUTOMÁTICA E DESCONTO BLINDADO CONTRA PREJUÍZO
                      const AppSectionHeader(
                        icon: Icons.shield_rounded,
                        iconColor: AppColors.success,
                        title: '3. Preço do Conjunto & Desconto Blindado',
                        subtitle: 'A trava automática impede que o desconto ultrapasse o custo total das peças',
                      ),
                      const SizedBox(height: 10),
                      Card(
                        key: const Key('card_kit_pricing'),
                        margin: const EdgeInsets.only(bottom: 18),
                        child: Padding(
                          padding: const EdgeInsets.all(18),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              // Métricas-chave (Soma x Piso de Custo x Desconto Máximo)
                              Wrap(
                                spacing: 10,
                                runSpacing: 10,
                                children: [
                                  _KitMetricPill(
                                    label: 'Soma Avulsa',
                                    value: _currency.format(calc.somaPrecosOriginais),
                                    color: AppColors.primary,
                                  ),
                                  _KitMetricPill(
                                    label: 'Custo Mínimo (Piso)',
                                    value: _currency.format(calc.custoTotalMinimo),
                                    color: AppColors.danger,
                                  ),
                                  _KitMetricPill(
                                    label: 'Desconto Máx. Seguro',
                                    value:
                                        '${_currency.format(calc.descontoMaximoSeguroValor)} (${calc.descontoMaximoSeguroPercentual.toStringAsFixed(1)}%)',
                                    color: AppColors.warningDark,
                                  ),
                                  _KitMetricPill(
                                    label: 'Kits Pronta Entrega',
                                    value: '${calc.kitsMontaveisEmPrateleira} kit(s)',
                                    color: AppColors.cyan,
                                  ),
                                ],
                              ),
                              const SizedBox(height: 16),

                              // Seletor de tipo de desconto (% ou R$)
                              Row(
                                children: [
                                  Expanded(
                                    child: SegmentedButton<String>(
                                      segments: const [
                                        ButtonSegment(
                                          value: 'PCT',
                                          label: Text('Desconto (%)'),
                                          icon: Icon(Icons.percent_rounded, size: 16),
                                        ),
                                        ButtonSegment(
                                          value: 'BRL',
                                          label: Text('Desconto (R\$)'),
                                          icon: Icon(Icons.attach_money_rounded, size: 16),
                                        ),
                                      ],
                                      selected: {_modoDesconto},
                                      onSelectionChanged: (sel) {
                                        setState(() {
                                          _modoDesconto = sel.first;
                                          if (_modoDesconto == 'PCT') {
                                            _descontoPctSolicitado = calc.descontoAplicadoPercentual;
                                            _descontoValorSolicitado = null;
                                            _descontoCtrl.text = _descontoPctSolicitado.toStringAsFixed(1);
                                          } else {
                                            _descontoValorSolicitado = calc.descontoAplicadoValor;
                                            _descontoCtrl.text = _descontoValorSolicitado!.toStringAsFixed(2);
                                          }
                                        });
                                      },
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 12),

                              Row(
                                children: [
                                  Expanded(
                                    flex: 2,
                                    child: TextFormField(
                                      key: const Key('input_kit_desconto'),
                                      controller: _descontoCtrl,
                                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                      decoration: InputDecoration(
                                        labelText: _modoDesconto == 'PCT'
                                            ? 'Desconto desejado (%)'
                                            : 'Desconto desejado (R\$)',
                                        suffixText: _modoDesconto == 'PCT' ? '%' : 'R\$',
                                      ),
                                      onChanged: (v) {
                                        final parsed = NumberParser.parseDouble(v, 0.0).clamp(0.0, 999999.0);
                                        setState(() {
                                          if (_modoDesconto == 'PCT') {
                                            _descontoPctSolicitado = parsed;
                                            _descontoValorSolicitado = null;
                                          } else {
                                            _descontoValorSolicitado = parsed;
                                          }
                                        });
                                      },
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    flex: 3,
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          'Ajuste rápido (${currentSliderPct.toStringAsFixed(1)}% de até ${maxSliderPct.toStringAsFixed(1)}%)',
                                          style: TextStyle(fontSize: 11.5, color: context.appTextSecondary),
                                        ),
                                        Slider(
                                          value: currentSliderPct,
                                          min: 0.0,
                                          max: maxSliderPct > 0 ? maxSliderPct : 1.0,
                                          onChanged: maxSliderPct > 0
                                              ? (val) {
                                                  setState(() {
                                                    _modoDesconto = 'PCT';
                                                    _descontoPctSolicitado = val;
                                                    _descontoValorSolicitado = null;
                                                    _descontoCtrl.text = val.toStringAsFixed(1);
                                                  });
                                                }
                                              : null,
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),

                              // Preço comercial (,90 / ,99)
                              const SizedBox(height: 6),
                              Wrap(
                                spacing: 8,
                                runSpacing: 6,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  Text(
                                    'Preço comercial:',
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                      color: context.appTextSecondary,
                                    ),
                                  ),
                                  ChoiceChip(
                                    label: const Text('Exato'),
                                    selected: _roundingMode == CommercialRoundingMode.none,
                                    onSelected: (_) => setState(() => _roundingMode = CommercialRoundingMode.none),
                                  ),
                                  ChoiceChip(
                                    label: const Text('Final ,90'),
                                    selected: _roundingMode == CommercialRoundingMode.ending90,
                                    onSelected: (_) => setState(() => _roundingMode = CommercialRoundingMode.ending90),
                                  ),
                                  ChoiceChip(
                                    label: const Text('Final ,99'),
                                    selected: _roundingMode == CommercialRoundingMode.ending99,
                                    onSelected: (_) => setState(() => _roundingMode = CommercialRoundingMode.ending99),
                                  ),
                                ],
                              ),

                              // Aviso de TRAVA DE CUSTO ATIVADA
                              if (calc.bloqueadoPeloCusto) ...[
                                const SizedBox(height: 12),
                                Container(
                                  key: const Key('banner_trava_custo_kit'),
                                  padding: const EdgeInsets.all(12),
                                  decoration: BoxDecoration(
                                    color: context.appTint(AppColors.danger, lightAlpha: 0.10, darkAlpha: 0.20),
                                    borderRadius: BorderRadius.circular(12),
                                    border: Border.all(color: context.appTintBorder(AppColors.danger)),
                                  ),
                                  child: Row(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      const Icon(Icons.gpp_good_rounded, color: AppColors.danger, size: 20),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Text(
                                          'Trava de custo ativada! O desconto foi limitado automaticamente a ${_currency.format(calc.descontoMaximoSeguroValor)} (${calc.descontoMaximoSeguroPercentual.toStringAsFixed(1)}%) para nunca vender abaixo do custo de ${_currency.format(calc.custoTotalMinimo)}.',
                                          style: TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w700,
                                            color: context.appTextPrimary,
                                            height: 1.35,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],

                              const SizedBox(height: 16),

                              // Card Final do Preço do Conjunto
                              Container(
                                padding: const EdgeInsets.all(18),
                                decoration: BoxDecoration(
                                  gradient: const LinearGradient(
                                    begin: Alignment.topLeft,
                                    end: Alignment.bottomRight,
                                    colors: [Color(0xFF0F172A), Color(0xFF1E1B4B), Color(0xFF3730A3)],
                                  ),
                                  borderRadius: BorderRadius.circular(18),
                                ),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          const Text(
                                            'PREÇO FINAL DO CONJUNTO',
                                            style: TextStyle(
                                              color: AppColors.cyanBright,
                                              fontSize: 10.5,
                                              fontWeight: FontWeight.w800,
                                              letterSpacing: 0.9,
                                            ),
                                          ),
                                          const SizedBox(height: 4),
                                          Text(
                                            calc.descontoAplicadoValor > 0.01
                                                ? 'Economia p/ cliente: ${_currency.format(calc.descontoAplicadoValor)} (${calc.descontoAplicadoPercentual.toStringAsFixed(1)}%)'
                                                : 'Sem desconto aplicado (soma cheia)',
                                            style: const TextStyle(
                                              color: Color(0xFF34D399),
                                              fontSize: 12,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            'Lucro líquido estimado: ${_currency.format(calc.lucroLiquidoEstimado)} (+${calc.margemSobreCustoPercentual.toStringAsFixed(0)}%)',
                                            style: const TextStyle(color: Color(0xFFC7D2FE), fontSize: 12),
                                          ),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    Text(
                                      _currency.format(calc.precoFinalConjunto),
                                      key: const Key('txt_kit_preco_final'),
                                      style: tabularStyle(
                                        const TextStyle(
                                          fontSize: 26,
                                          fontWeight: FontWeight.w900,
                                          color: Colors.white,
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

                      // BOTÕES FINAIS
                      Wrap(
                        spacing: 10,
                        runSpacing: 10,
                        children: [
                          SizedBox(
                            width: double.infinity,
                            child: ElevatedButton.icon(
                              key: const Key('btn_salvar_conjunto'),
                              onPressed: _isSaving ? null : () => _salvarConjunto(enviarOrcamentoApos: false),
                              icon: const Icon(Icons.save_rounded),
                              label: Text(
                                _isSaving
                                    ? 'Salvando...'
                                    : (widget.existingKit != null
                                        ? 'Atualizar Conjunto no Catálogo'
                                        : 'Salvar Conjunto no Catálogo'),
                              ),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: AppColors.primary,
                                foregroundColor: Colors.white,
                                padding: const EdgeInsets.symmetric(vertical: 14),
                              ),
                            ),
                          ),
                          SizedBox(
                            width: double.infinity,
                            child: OutlinedButton.icon(
                              key: const Key('btn_salvar_enviar_conjunto'),
                              onPressed: _isSaving ? null : () => _salvarConjunto(enviarOrcamentoApos: true),
                              icon: const Icon(Icons.share_rounded),
                              label: const Text('Salvar e Enviar Orçamento (WhatsApp / .PDF / Link)'),
                              style: OutlinedButton.styleFrom(
                                padding: const EdgeInsets.symmetric(vertical: 14),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
    );
  }
}

class _KitMetricPill extends StatelessWidget {
  final String label;
  final String value;
  final Color color;

  const _KitMetricPill({
    required this.label,
    required this.value,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    final fg = context.isDark ? Color.lerp(color, Colors.white, 0.35)! : color;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: context.appTint(color, lightAlpha: 0.08, darkAlpha: 0.18),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: context.appTintBorder(color)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label.toUpperCase(),
            style: TextStyle(
              fontSize: 9.5,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.5,
              color: context.appTextSecondary,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            style: tabularStyle(
              TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: fg),
            ),
          ),
        ],
      ),
    );
  }
}
