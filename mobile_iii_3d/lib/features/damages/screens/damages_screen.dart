import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../../database/db_helper.dart';
import '../../../services/bundle_service.dart';
import '../../../services/cloud_sync_service.dart';
import '../../../utils/number_parser.dart';
import '../../../widgets/app_ui.dart';

class DamagesScreen extends StatefulWidget {
  const DamagesScreen({super.key});

  @override
  State<DamagesScreen> createState() => _DamagesScreenState();
}

class _DamagesScreenState extends State<DamagesScreen> {
  final _currencyFormat = NumberFormat.currency(locale: 'pt_BR', symbol: 'R\$');
  List<Map<String, dynamic>> _avarias = [];
  List<Map<String, dynamic>> _filamentos = [];
  List<Map<String, dynamic>> _insumos = [];
  List<Map<String, dynamic>> _produtos = [];
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    CloudSyncService.dataVersion.addListener(_onCloudSync);
    _carregarDados();
  }

  @override
  void dispose() {
    CloudSyncService.dataVersion.removeListener(_onCloudSync);
    super.dispose();
  }

  void _onCloudSync() {
    if (mounted) _carregarDados();
  }

  Future<void> _carregarDados() async {
    setState(() => _isLoading = true);
    final avs = await DbHelper.getAll('avarias');
    final fils = await DbHelper.getAll('filamentos');
    final ins = await DbHelper.getAll('insumos');
    final prods = await DbHelper.getAll('produtos');

    if (mounted) {
      setState(() {
        _avarias = avs;
        _filamentos = fils;
        _insumos = ins;
        _produtos = prods;
        _isLoading = false;
      });
    }
  }

  double _calcularTotalPrejuizo() {
    double total = 0.0;
    for (final a in _avarias) {
      total += (a['custoEstimadoPerda'] as num?)?.toDouble() ?? 0.0;
    }
    return total;
  }

  Future<void> _abrirModalNovaAvaria() async {
    String tipoSelecionado = 'FILAMENTO';
    String? itemIdSelecionado;
    final qtdController = TextEditingController(text: '50');
    final motivoController = TextEditingController(text: 'Falha de impressão / clog');
    final obsController = TextEditingController();

    if (_filamentos.isNotEmpty) {
      itemIdSelecionado = _filamentos.first['id'];
    }

    await showDialog(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (context, setDlgState) {
            double custoEstimado = 0.0;
            String unidade = 'g';
            String itemNome = 'Item Selecionado';

            final qtd = NumberParser.parseDouble(qtdController.text, 0.0);

            if (tipoSelecionado == 'FILAMENTO') {
              unidade = 'g';
              final fil = _filamentos.firstWhere(
                (f) => f['id'] == itemIdSelecionado,
                orElse: () => {},
              );
              if (fil.isNotEmpty) {
                itemNome = '${fil['marca']} ${fil['material']} ${fil['corNome']}';
                final precoPago = (fil['precoPago'] as num?)?.toDouble() ?? 100.0;
                final pesoInicial = (fil['pesoInicialGramas'] as num?)?.toDouble() ?? 1000.0;
                final basePeso = pesoInicial > 0 ? pesoInicial : 1000.0;
                custoEstimado = qtd * (precoPago / basePeso);
              }
            } else if (tipoSelecionado == 'INSUMO') {
              unidade = 'un';
              final ins = _insumos.firstWhere(
                (i) => i['id'] == itemIdSelecionado,
                orElse: () => {},
              );
              if (ins.isNotEmpty) {
                itemNome = ins['nome'] ?? '';
                final precoPct = (ins['precoPacotePago'] as num?)?.toDouble() ?? 30.0;
                final qtdPct = (ins['quantidadeComprada'] as num?)?.toInt() ?? 50;
                final custoUnit = qtdPct > 0 ? (precoPct / qtdPct) : 1.0;
                custoEstimado = qtd * custoUnit;
              }
            } else {
              unidade = 'peças';
              final prod = _produtos.firstWhere(
                (p) => p['id'] == itemIdSelecionado,
                orElse: () => {},
              );
              if (prod.isNotEmpty) {
                itemNome = prod['nome'] ?? '';
                final custoUnit = BundleService.extractProductCost(prod).custoUnitario;
                custoEstimado = qtd * custoUnit;
              }
            }

            final listaAtualVazia = (tipoSelecionado == 'FILAMENTO' && _filamentos.isEmpty) ||
                (tipoSelecionado == 'INSUMO' && _insumos.isEmpty) ||
                (tipoSelecionado == 'PRODUTO' && _produtos.isEmpty);
            final podeConfirmar = !listaAtualVazia && itemIdSelecionado != null && qtd > 0;

            final dangerFg = context.isDark ? const Color(0xFFFCA5A5) : const Color(0xFF991B1B);

            return AlertDialog(
              title: const Text('Registrar Avaria / Baixa por Perda'),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Categoria do item com avaria:', style: TextStyle(fontWeight: FontWeight.w600)),
                    const SizedBox(height: 6),
                    SegmentedButton<String>(
                      segments: const [
                        ButtonSegment(value: 'FILAMENTO', label: Text('Filamento')),
                        ButtonSegment(value: 'INSUMO', label: Text('Insumo')),
                        ButtonSegment(value: 'PRODUTO', label: Text('Peça')),
                      ],
                      selected: {tipoSelecionado},
                      onSelectionChanged: (val) {
                        setDlgState(() {
                          tipoSelecionado = val.first;
                          if (tipoSelecionado == 'FILAMENTO') {
                            itemIdSelecionado = _filamentos.isNotEmpty ? _filamentos.first['id']?.toString() : null;
                            qtdController.text = '50';
                          } else if (tipoSelecionado == 'INSUMO') {
                            itemIdSelecionado = _insumos.isNotEmpty ? _insumos.first['id']?.toString() : null;
                            qtdController.text = '2';
                          } else {
                            itemIdSelecionado = _produtos.isNotEmpty ? _produtos.first['id']?.toString() : null;
                            qtdController.text = '1';
                          }
                        });
                      },
                    ),
                    const SizedBox(height: 14),
                    if (tipoSelecionado == 'FILAMENTO')
                      _filamentos.isEmpty
                          ? Text(
                              'Nenhum carretel de filamento cadastrado no estoque.',
                              style: TextStyle(color: context.appTextSecondary, fontSize: 12.5),
                            )
                          : DropdownButtonFormField<String>(
                              key: const Key('dropdown_avaria_filamento'),
                              value: _filamentos.any((f) => f['id']?.toString() == itemIdSelecionado)
                                  ? itemIdSelecionado
                                  : null,
                              isExpanded: true,
                              decoration: const InputDecoration(labelText: 'Carretel de Filamento'),
                              items: _filamentos.map((f) {
                                return DropdownMenuItem<String>(
                                  value: f['id']?.toString(),
                                  child: Text(
                                    '${f['corNome']} (${f['material']} - Saldo: ${f['pesoAtualGramas']}g)',
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                );
                              }).toList(),
                              onChanged: (val) => setDlgState(() => itemIdSelecionado = val),
                            ),
                    if (tipoSelecionado == 'INSUMO')
                      _insumos.isEmpty
                          ? Text(
                              'Nenhum insumo ou embalagem cadastrado no estoque.',
                              style: TextStyle(color: context.appTextSecondary, fontSize: 12.5),
                            )
                          : DropdownButtonFormField<String>(
                              key: const Key('dropdown_avaria_insumo'),
                              value: _insumos.any((i) => i['id']?.toString() == itemIdSelecionado)
                                  ? itemIdSelecionado
                                  : null,
                              isExpanded: true,
                              decoration: const InputDecoration(labelText: 'Insumo / Embalagem'),
                              items: _insumos.map((i) {
                                return DropdownMenuItem<String>(
                                  value: i['id']?.toString(),
                                  child: Text(
                                    '${i['nome']} (Saldo: ${i['quantidadeAtual']} un)',
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                );
                              }).toList(),
                              onChanged: (val) => setDlgState(() => itemIdSelecionado = val),
                            ),
                    if (tipoSelecionado == 'PRODUTO')
                      _produtos.isEmpty
                          ? Text(
                              'Nenhuma peça cadastrada no Catálogo.',
                              style: TextStyle(color: context.appTextSecondary, fontSize: 12.5),
                            )
                          : DropdownButtonFormField<String>(
                              key: const Key('dropdown_avaria_produto'),
                              value: _produtos.any((p) => p['id']?.toString() == itemIdSelecionado)
                                  ? itemIdSelecionado
                                  : null,
                              isExpanded: true,
                              decoration: const InputDecoration(labelText: 'Peça do Catálogo'),
                              items: _produtos.map((p) {
                                return DropdownMenuItem<String>(
                                  value: p['id']?.toString(),
                                  child: Text(
                                    '${p['nome']} (Prateleira: ${p['estoqueProntoUnidades'] ?? 0} un)',
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                );
                              }).toList(),
                              onChanged: (val) => setDlgState(() => itemIdSelecionado = val),
                            ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: qtdController,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: InputDecoration(labelText: 'Quantidade Perdida ($unidade)'),
                      onChanged: (_) => setDlgState(() {}),
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: motivoController,
                      decoration: const InputDecoration(
                        labelText: 'Motivo da Perda / Avaria',
                        hintText: 'Ex: Carretel embolou, umidade, deslocou camada...',
                      ),
                    ),
                    const SizedBox(height: 14),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: context.appTint(AppColors.danger, lightAlpha: 0.09, darkAlpha: 0.16),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: context.appTintBorder(AppColors.danger)),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text('Custo Estimado da Perda:', style: TextStyle(color: dangerFg, fontWeight: FontWeight.w600)),
                          Text(
                            _currencyFormat.format(custoEstimado),
                            style: tabularStyle(
                              const TextStyle(fontWeight: FontWeight.w800),
                              color: AppColors.danger,
                            ),
                          ),
                        ],
                      ),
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
                  key: const Key('btn_confirmar_avaria_modal'),
                  onPressed: !podeConfirmar
                      ? null
                      : () async {
                          await DbHelper.registrarAvaria(
                            tipoItem: tipoSelecionado,
                            itemId: itemIdSelecionado!,
                            itemNome: itemNome,
                            quantidadePerdida: qtd,
                            unidade: unidade,
                            custoEstimadoPerda: double.parse(custoEstimado.toStringAsFixed(2)),
                            motivo: motivoController.text,
                            observacoes: obsController.text,
                          );
                          CloudSyncService.dataVersion.value++;

                          if (!ctx.mounted) return;
                          Navigator.pop(ctx);
                          await _carregarDados();

                          if (!mounted) return;
                          ScaffoldMessenger.of(this.context).showSnackBar(
                            SnackBar(
                              content: Text('Avaria registrada com sucesso! Baixa de $qtd$unidade efetuada no estoque.'),
                              backgroundColor: AppColors.dangerDark,
                            ),
                          );
                        },
                  style: ElevatedButton.styleFrom(backgroundColor: AppColors.dangerDark, foregroundColor: Colors.white),
                  child: const Text('Confirmar Baixa por Avaria'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final totalPrejuizo = _calcularTotalPrejuizo();
    final isDark = context.isDark;
    final dangerTitle = isDark ? const Color(0xFFFCA5A5) : const Color(0xFF991B1B);
    final dangerValue = isDark ? const Color(0xFFFEE2E2) : const Color(0xFF7F1D1D);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Gestão de Avarias e Perdas'),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _abrirModalNovaAvaria,
        backgroundColor: AppColors.dangerDark,
        foregroundColor: Colors.white,
        icon: const Icon(Icons.warning_amber_rounded),
        label: const Text('Registrar Avaria'),
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                Container(
                  margin: const EdgeInsets.all(16),
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(
                    color: context.appTint(AppColors.danger, lightAlpha: 0.08, darkAlpha: 0.14),
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: context.appTintBorder(AppColors.danger)),
                  ),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: context.appCardBg,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: context.appTintBorder(AppColors.danger)),
                        ),
                        child: const Icon(Icons.trending_down_rounded, color: AppColors.danger, size: 28),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Total de Prejuízo Acumulado (Avarias)',
                              style: TextStyle(color: dangerTitle, fontSize: 13, fontWeight: FontWeight.w600),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              _currencyFormat.format(totalPrejuizo),
                              style: tabularStyle(
                                TextStyle(
                                  fontSize: 24,
                                  fontWeight: FontWeight.w900,
                                  color: dangerValue,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      AppStatusBadge(
                        label: '${_avarias.length} ocorrência(s)',
                        color: AppColors.danger,
                        compact: true,
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: _avarias.isEmpty
                      ? const AppEmptyState(
                          icon: Icons.verified_rounded,
                          iconColor: AppColors.success,
                          title: 'Nenhuma avaria registrada.',
                          subtitle: 'Operação 100% eficiente até o momento!',
                        )
                      : ListView.builder(
                          padding: const EdgeInsets.fromLTRB(16, 0, 16, 88),
                          itemCount: _avarias.length,
                          itemBuilder: (context, index) {
                            final av = _avarias[index];
                            final tipo = av['tipoItem'] ?? 'FILAMENTO';
                            final itemNome = av['itemNome'] ?? 'Item';
                            final qtd = (av['quantidadePerdida'] as num?)?.toDouble() ?? 0.0;
                            final unidade = av['unidade'] ?? 'g';
                            final custo = (av['custoEstimadoPerda'] as num?)?.toDouble() ?? 0.0;
                            final motivo = av['motivo'] ?? 'Sem motivo informado';
                            final parsedData = av['dataAvaria'] != null
                                ? DateTime.tryParse(av['dataAvaria'].toString())
                                : null;
                            final dataStr = parsedData != null
                                ? DateFormat('dd/MM/yyyy HH:mm').format(parsedData)
                                : '';

                            return Card(
                              margin: const EdgeInsets.only(bottom: 12),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                                side: BorderSide(color: context.appTintBorder(AppColors.danger, lightAlpha: 0.25, darkAlpha: 0.35)),
                              ),
                              child: ListTile(
                                leading: CircleAvatar(
                                  backgroundColor: context.appTint(AppColors.danger),
                                  child: Icon(
                                    tipo == 'FILAMENTO'
                                        ? Icons.album_rounded
                                        : tipo == 'INSUMO'
                                            ? Icons.inventory_2_rounded
                                            : Icons.view_in_ar_rounded,
                                    color: AppColors.danger,
                                    size: 20,
                                  ),
                                ),
                                title: Text(
                                  itemNome,
                                  style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
                                ),
                                subtitle: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const SizedBox(height: 4),
                                    Text('Perda: $qtd$unidade | Motivo: $motivo'),
                                    if (dataStr.isNotEmpty)
                                      Text(dataStr, style: TextStyle(fontSize: 11, color: context.appTextSecondary)),
                                  ],
                                ),
                                trailing: Text(
                                  _currencyFormat.format(custo),
                                  style: tabularStyle(
                                    const TextStyle(
                                      color: AppColors.danger,
                                      fontWeight: FontWeight.w800,
                                      fontSize: 15.5,
                                    ),
                                  ),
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
