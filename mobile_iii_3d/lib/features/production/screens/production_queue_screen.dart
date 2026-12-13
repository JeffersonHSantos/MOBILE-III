import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../../database/db_helper.dart';
import '../../../services/bambu_history_import_service.dart';
import '../../../services/cloud_sync_service.dart';
import '../../../services/delivery_label_service.dart';
import '../../../services/order_workflow_service.dart';
import '../../../utils/number_parser.dart';
import '../../../widgets/app_ui.dart';
import '../../damages/screens/damages_screen.dart';
import 'bambu_history_import_screen.dart';

class ProductionQueueScreen extends StatefulWidget {
  const ProductionQueueScreen({super.key});

  @override
  State<ProductionQueueScreen> createState() => _ProductionQueueScreenState();
}

class _ProductionQueueScreenState extends State<ProductionQueueScreen> {
  final _currencyFormat = NumberFormat.currency(locale: 'pt_BR', symbol: 'R\$');
  List<Map<String, dynamic>> _producoes = [];
  List<Map<String, dynamic>> _impressoras = [];
  Map<String, Map<String, dynamic>> _vendasPorId = {};
  Map<String, Map<String, dynamic>> _clientesPorId = {};
  String _filtroStatus = 'ATIVAS'; // 'ATIVAS', 'CONCLUIDAS', 'FALHAS', 'TODAS'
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
    final prods = await DbHelper.getAll('historico_producao');
    final imps = await DbHelper.getAll('impressoras');
    final vendas = await DbHelper.getAll('vendas');
    final clientes = await DbHelper.getAll('clientes');
    if (mounted) {
      setState(() {
        _producoes = prods.reversed.toList();
        _impressoras = imps;
        _vendasPorId = {
          for (final v in vendas)
            if (v['id'] != null) v['id'].toString(): v,
        };
        _clientesPorId = {
          for (final c in clientes)
            if (c['id'] != null) c['id'].toString(): c,
        };
        _isLoading = false;
      });
    }
  }

  Future<void> _gerarEtiquetaProducao(Map<String, dynamic> item) async {
    final venda = item['vendaId'] != null ? _vendasPorId[item['vendaId'].toString()] : null;
    final clienteId = venda?['clienteId']?.toString();
    final cliente = clienteId != null ? _clientesPorId[clienteId] : null;
    final nomeImp = _getNomeImpressora(item['impressoraId']?.toString());

    final data = DeliveryLabelData.fromRecords(
      venda: venda,
      producao: item,
      cliente: cliente,
      impressoraNome: nomeImp,
    );
    await DeliveryLabelService.exportLabelPdf(context, data);
  }

  String _getNomeImpressora(String? impressoraId) {
    final imp = _impressoras.firstWhere((i) => i['id'] == impressoraId, orElse: () => {});
    return imp['nome'] ?? 'Impressora Padrão';
  }

  Future<void> _trocarImpressora(Map<String, dynamic> item) async {
    if (_impressoras.isEmpty) return;
    String? selecionada = _impressoras.any((i) => i['id'] == item['impressoraId'])
        ? item['impressoraId']?.toString()
        : _impressoras.first['id']?.toString();

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDlgState) => AlertDialog(
          title: const Text('Trocar Impressora da Ordem'),
          content: DropdownButtonFormField<String>(
            value: selecionada,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Impressora 3D'),
            items: _impressoras
                .map((i) => DropdownMenuItem<String>(
                      value: i['id']?.toString(),
                      child: Text(
                        '${i['nome']} (${i['potenciaWatts'] ?? 150}W)',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ))
                .toList(),
            onChanged: (v) => setDlgState(() => selecionada = v),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
            ElevatedButton(
              key: const Key('btn_confirmar_troca_impressora'),
              onPressed: () async {
                if (selecionada == null) return;
                final updated = Map<String, dynamic>.from(item);
                updated['impressoraId'] = selecionada;
                await DbHelper.update('historico_producao', updated, item['id']);
                if (!ctx.mounted) return;
                Navigator.pop(ctx);
                await _carregarDados();
                if (mounted) {
                  ScaffoldMessenger.of(this.context).showSnackBar(
                    SnackBar(
                      content: Text('Ordem transferida para "${_getNomeImpressora(selecionada)}"!'),
                      backgroundColor: AppColors.primary,
                    ),
                  );
                }
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primary,
                foregroundColor: Colors.white,
              ),
              child: const Text('Transferir'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _reenviarParaFila(Map<String, dynamic> item) async {
    await DbHelper.insert('historico_producao', {
      'vendaId': item['vendaId'],
      'produtoId': item['produtoId'],
      'impressoraId': item['impressoraId'] ?? (_impressoras.isNotEmpty ? _impressoras.first['id'] : 'imp_1'),
      'dataProducao': DateTime.now().toIso8601String(),
      'quantidadeProduzida': item['quantidadeProduzida'] ?? 1,
      'status': 'AGUARDANDO_IMPRESSAO',
      'custoTotalProducao': item['custoTotalProducao'] ?? 0.0,
      'tempoImpressaoMinutos': item['tempoImpressaoMinutos'] ?? 0,
      'tipoOrdem': item['tipoOrdem'] ?? 'VENDA',
      'filamentosJson': item['filamentosJson'],
      'insumosJson': item['insumosJson'],
      'observacoes': item['observacoes'] ?? 'Reimpressão enviada pela fila',
    });

    final vendaId = item['vendaId'];
    if (vendaId != null) {
      final v = await DbHelper.getById('vendas', vendaId);
      if (v != null) {
        final upV = Map<String, dynamic>.from(v);
        upV['statusOrcamento'] = 'APROVADO';
        upV['statusProducao'] = 'AGUARDANDO_IMPRESSAO';
        await DbHelper.update('vendas', upV, vendaId);
      }
    }

    setState(() => _filtroStatus = 'ATIVAS');
    await _carregarDados();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Nova ordem de reimpressão adicionada à fila ativa!'),
          backgroundColor: AppColors.primary,
        ),
      );
    }
  }

  Future<void> _iniciarImpressao(String id) async {
    final item = await DbHelper.getById('historico_producao', id);
    if (item == null) return;

    final updated = Map<String, dynamic>.from(item);
    updated['status'] = 'IMPRIMINDO';
    await DbHelper.update('historico_producao', updated, id);

    final vendaId = item['vendaId'];
    if (vendaId != null) {
      final v = await DbHelper.getById('vendas', vendaId);
      if (v != null) {
        final upV = Map<String, dynamic>.from(v);
        upV['statusProducao'] = 'IMPRIMINDO';
        await DbHelper.update('vendas', upV, vendaId);
      }
    }

    await _carregarDados();
  }

  Future<void> _concluirComSucesso(Map<String, dynamic> item) async {
    final id = item['id'];
    final updated = Map<String, dynamic>.from(item);
    updated['status'] = 'SUCESSO';
    await DbHelper.update('historico_producao', updated, id);

    Map<String, dynamic>? venda;

    final vendaId = item['vendaId'];
    if (vendaId != null) {
      final v = await DbHelper.getById('vendas', vendaId);
      if (v != null) {
        venda = v;
        final upV = Map<String, dynamic>.from(v);
        // Concluir impressão NÃO confirma pagamento nem lança caixa automaticamente:
        // o pagamento é controlado de forma independente (antes, durante ou após a produção).
        upV['statusProducao'] = 'CONCLUIDO';
        await DbHelper.update('vendas', upV, vendaId);
      }
    }

    bool baixouFilamentoEstruturado = false;
    final filJsonVenda = venda?['filamentosJson']?.toString();
    final filJson = (filJsonVenda != null && filJsonVenda.trim().isNotEmpty && filJsonVenda.trim() != '[]')
        ? filJsonVenda
        : item['filamentosJson']?.toString();
    if (filJson != null && filJson.trim().isNotEmpty) {
      try {
        final decoded = jsonDecode(filJson);
        if (decoded is List && decoded.isNotEmpty) {
          for (final entry in decoded) {
            if (entry is Map) {
              final filId = entry['filamentoId']?.toString();
              final peso = (entry['pesoGramas'] as num?)?.toDouble() ?? 0.0;
              if (filId != null && filId.isNotEmpty && peso > 0) {
                await DbHelper.darBaixaEstoqueFilamento(
                  filamentoId: filId,
                  pesoGramas: peso,
                );
                baixouFilamentoEstruturado = true;
              }
            }
          }
        }
      } catch (e) {
        debugPrint('Aviso ao processar filamentosJson na baixa: $e');
      }
    }

    if (!baixouFilamentoEstruturado) {
      final filamentos = await DbHelper.getAll('filamentos');
      if (filamentos.isNotEmpty && mounted) {
        String selectedFilId = filamentos.first['id'].toString();
        final gramasCtrl = TextEditingController();
        final confirmed = await showDialog<bool>(
          context: context,
          builder: (ctx) => StatefulBuilder(
            builder: (dlgCtx, setDlgState) => AlertDialog(
              key: const Key('dialog_baixa_manual_producao'),
              title: const Text('Baixa Manual de Filamento'),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Esta ordem não possui receita de filamento vinculada. Informe o carretel e as gramas usadas ou pule esta etapa.',
                    style: TextStyle(fontSize: 13),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    value: selectedFilId,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Carretel utilizado'),
                    items: filamentos
                        .map((f) => DropdownMenuItem<String>(
                              value: f['id'].toString(),
                              child: Text(
                                '${f['marca'] ?? ''} ${f['corNome'] ?? ''} (${((f['pesoAtualGramas'] as num?)?.toDouble() ?? 0).toStringAsFixed(0)}g)',
                                overflow: TextOverflow.ellipsis,
                              ),
                            ))
                        .toList(),
                    onChanged: (v) {
                      if (v != null) setDlgState(() => selectedFilId = v);
                    },
                  ),
                  const SizedBox(height: 10),
                  TextFormField(
                    key: const Key('input_gramas_baixa_manual'),
                    controller: gramasCtrl,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(
                      labelText: 'Peso usado (gramas)',
                      hintText: 'Ex: 45,5',
                      suffixText: 'g',
                    ),
                  ),
                ],
              ),
              actions: [
                TextButton(
                  key: const Key('btn_pular_baixa_producao'),
                  onPressed: () => Navigator.pop(ctx, false),
                  child: const Text('Pular baixa'),
                ),
                ElevatedButton(
                  key: const Key('btn_confirmar_baixa_producao'),
                  onPressed: () => Navigator.pop(ctx, true),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: Colors.white,
                  ),
                  child: const Text('Abater Estoque'),
                ),
              ],
            ),
          ),
        );

        final pesoInformado = NumberParser.parseDouble(gramasCtrl.text, 0.0);
        if (confirmed == true && pesoInformado > 0) {
          await DbHelper.darBaixaEstoqueFilamento(
            filamentoId: selectedFilId,
            pesoGramas: pesoInformado,
          );
          baixouFilamentoEstruturado = true;
        }
      }
    }

    int qtdInsumosBaixados = 0;
    final insJsonVenda = venda?['insumosJson']?.toString();
    final insJson = (insJsonVenda != null && insJsonVenda.trim().isNotEmpty && insJsonVenda.trim() != '[]')
        ? insJsonVenda
        : item['insumosJson']?.toString();
    if (insJson != null && insJson.trim().isNotEmpty) {
      try {
        final decoded = jsonDecode(insJson);
        if (decoded is List && decoded.isNotEmpty) {
          for (final entry in decoded) {
            if (entry is Map) {
              final insId = entry['insumoId']?.toString();
              final qtd = (entry['quantidade'] as num?)?.toInt() ?? 0;
              if (insId != null && insId.isNotEmpty && qtd > 0) {
                await DbHelper.darBaixaEstoqueInsumo(
                  insumoId: insId,
                  quantidade: qtd,
                );
                qtdInsumosBaixados += qtd;
              }
            }
          }
        }
      } catch (e) {
        debugPrint('Aviso ao processar insumosJson na baixa: $e');
      }
    }

    if (qtdInsumosBaixados == 0) {
      final obs = (venda?['observacoes'] ?? item['observacoes'] ?? '').toString();
      final insMatch = RegExp(r'Insumos:\s*([^|]+)').firstMatch(obs);
      if (insMatch != null) {
        final insumosEstoque = await DbHelper.getAll('insumos');
        final partes = insMatch.group(1)!.split(',');
        for (final parte in partes) {
          final m = RegExp(r'^\s*(\d+)x\s+(.+?)\s*$').firstMatch(parte);
          if (m == null) continue;
          final qtd = int.tryParse(m.group(1)!) ?? 0;
          final nome = m.group(2)!.trim().toLowerCase();
          if (qtd <= 0 || nome.isEmpty) continue;

          final encontrado = insumosEstoque.where(
            (i) => (i['nome'] ?? '').toString().trim().toLowerCase() == nome,
          );
          if (encontrado.isNotEmpty) {
            await DbHelper.darBaixaEstoqueInsumo(
              insumoId: encontrado.first['id'],
              quantidade: qtd,
            );
            qtdInsumosBaixados += qtd;
          }
        }
      }
    }

    final tipoOrdem = (item['tipoOrdem'] ?? 'VENDA').toString().toUpperCase();
    bool lancouCustoInterno = false;
    if (venda == null && (tipoOrdem == 'USO_PROPRIO' || tipoOrdem == 'PRESENTE')) {
      final custoProd = (item['custoTotalProducao'] as num?)?.toDouble() ?? 0.0;
      if (custoProd > 0) {
        final movsExistentes = await DbHelper.getAll('movimentacoes_caixa');
        final jaLancado = movsExistentes.any(
          (m) => m['referenciaId']?.toString() == id.toString() && m['categoria']?.toString() == tipoOrdem,
        );
        if (!jaLancado) {
          final rotuloTipo = tipoOrdem == 'PRESENTE' ? 'Presente / Brinde' : 'Uso Próprio';
          final obsRaw = (item['observacoes'] ?? '').toString();
          final itemMatch = RegExp(r'Item:\s*([^|]+)').firstMatch(obsRaw);
          final nomeItem = itemMatch?.group(1)?.trim() ?? (obsRaw.isEmpty ? 'Impressão 3D' : obsRaw);
          await DbHelper.insert('movimentacoes_caixa', {
            'tipo': 'SAIDA_DESPESA',
            'categoria': tipoOrdem,
            'referenciaId': id.toString(),
            'descricao': '$rotuloTipo: $nomeItem',
            'valor': custoProd,
            'dataMovimentacao': DateTime.now().toIso8601String(),
            'status': 'PAGO',
          });
          lancouCustoInterno = true;
        }
      }
    }

    CloudSyncService.dataVersion.value++;
    await _carregarDados();

    if (mounted) {
      final jaPago = venda != null && OrderWorkflowService.statusPagamento(venda) == 'PAGO';
      final sufixoPag = venda == null
          ? (lancouCustoInterno
              ? ' Custo lançado em ${tipoOrdem == 'PRESENTE' ? 'Presente / Brinde' : 'Uso Próprio'} no Financeiro.'
              : '')
          : (jaPago
              ? ' Pedido já consta como pago.'
              : ' Confirme o pagamento em Orçamentos quando o cliente quitar.');
      final String msg;
      if (baixouFilamentoEstruturado && qtdInsumosBaixados > 0) {
        msg = 'Produção concluída! Filamentos e $qtdInsumosBaixados insumo(s) baixados do estoque.$sufixoPag';
      } else if (baixouFilamentoEstruturado) {
        msg = 'Produção concluída! Filamentos baixados do estoque.$sufixoPag';
      } else {
        msg = 'Produção concluída (sem baixa de filamento).$sufixoPag';
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(msg),
          backgroundColor: AppColors.success,
        ),
      );
    }
  }

  Future<void> _registrarFalha(Map<String, dynamic> item) async {
    final id = item['id'];
    final updated = Map<String, dynamic>.from(item);
    updated['status'] = 'FALHA';
    await DbHelper.update('historico_producao', updated, id);

    await _carregarDados();

    if (!mounted) return;

    final bool? abrirAvarias = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Registrar Avaria / Desperdício?'),
        content: const Text(
          'Deseja registrar o material desperdiçado nesta falha de impressão no módulo de Avarias?',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Não')),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.dangerDark, foregroundColor: Colors.white),
            child: const Text('Registrar Avaria'),
          ),
        ],
      ),
    );

    if (abrirAvarias == true && mounted) {
      await Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const DamagesScreen()),
      );
      _carregarDados();
    }
  }

  Future<void> _cancelarProducao(Map<String, dynamic> item) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Cancelar Produção?'),
        content: const Text(
          'Caso o cliente tenha desistido, esta ordem será cancelada na fila de produção e no orçamento vinculado.',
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

    final id = item['id'];
    final vendaId = item['vendaId'];
    if (vendaId != null) {
      final v = await DbHelper.getById('vendas', vendaId.toString());
      if (v != null) {
        await OrderWorkflowService.cancelOrder(orcamento: v);
      } else {
        final updated = Map<String, dynamic>.from(item);
        updated['status'] = 'CANCELADO';
        await DbHelper.update('historico_producao', updated, id);
      }
    } else {
      final updated = Map<String, dynamic>.from(item);
      updated['status'] = 'CANCELADO';
      await DbHelper.update('historico_producao', updated, id);
    }

    CloudSyncService.dataVersion.value++;
    await _carregarDados();

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Ordem de produção cancelada.'),
          backgroundColor: AppColors.dangerDark,
        ),
      );
    }
  }

  ({String label, Color color, IconData icon})? _tipoOrdemMeta(String? tipoRaw) {
    switch ((tipoRaw ?? '').toUpperCase()) {
      case 'USO_PROPRIO':
        return (
          label: 'Uso Próprio',
          color: const Color(0xFF8B5CF6),
          icon: Icons.home_repair_service_outlined,
        );
      case 'PRESENTE':
        return (
          label: 'Presente / Brinde',
          color: const Color(0xFFEC4899),
          icon: Icons.card_giftcard_rounded,
        );
      case 'CALIBRACAO':
        return (
          label: 'Calibração',
          color: const Color(0xFF0EA5E9),
          icon: Icons.tune_rounded,
        );
      case 'HISTORICO':
        return (
          label: 'Histórico Bambu',
          color: const Color(0xFF64748B),
          icon: Icons.history_rounded,
        );
      default:
        return null;
    }
  }

  String _formatarTempoCurto(int minutos) {
    if (minutos <= 0) return '';
    final h = minutos ~/ 60;
    final m = minutos % 60;
    if (h == 0) return '${m}min';
    if (m == 0) return '${h}h';
    return '${h}h ${m}m';
  }

  String _formatarStatusProducao(String status) {
    switch (status) {
      case 'AGUARDANDO_IMPRESSAO':
        return 'Aguardando';
      case 'IMPRIMINDO':
        return 'Imprimindo';
      case 'SUCESSO':
        return 'Concluído';
      case 'FALHA':
        return 'Falha';
      case 'CANCELADO':
        return 'Cancelado';
      default:
        return status;
    }
  }

  List<Map<String, dynamic>> _filtrarOrdens() {
    switch (_filtroStatus) {
      case 'ATIVAS':
        return _producoes
            .where((p) => p['status'] == 'AGUARDANDO_IMPRESSAO' || p['status'] == 'IMPRIMINDO')
            .toList();
      case 'CONCLUIDAS':
        return _producoes.where((p) => p['status'] == 'SUCESSO').toList();
      case 'FALHAS':
        return _producoes.where((p) => p['status'] == 'FALHA' || p['status'] == 'CANCELADO').toList();
      default:
        return _producoes;
    }
  }

  @override
  Widget build(BuildContext context) {
    final imprimindoCount = _producoes.where((p) => p['status'] == 'IMPRIMINDO').length;
    final aguardandoCount = _producoes.where((p) => p['status'] == 'AGUARDANDO_IMPRESSAO').length;
    final concluidasCount = _producoes.where((p) => p['status'] == 'SUCESSO').length;
    final falhasCount =
        _producoes.where((p) => p['status'] == 'FALHA' || p['status'] == 'CANCELADO').length;
    final filtradas = _filtrarOrdens();

    final filtros = [
      ('ATIVAS', 'Ativas (${imprimindoCount + aguardandoCount})'),
      ('CONCLUIDAS', 'Concluídas ($concluidasCount)'),
      ('FALHAS', 'Falhas/Cancel. ($falhasCount)'),
      ('TODAS', 'Todas (${_producoes.length})'),
    ];

    return Scaffold(
      appBar: AppBar(
        title: const Text('Fila de Produção'),
        actions: [
          TextButton.icon(
            key: const Key('btn_importar_historico_bambu'),
            onPressed: () async {
              final res = await Navigator.push<BambuHistoryImportResult>(
                context,
                MaterialPageRoute(builder: (_) => const BambuHistoryImportScreen()),
              );
              if (res != null && mounted) {
                await _carregarDados();
                if (!context.mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(
                      '${res.importados} impressão(ões) do Bambu Studio importadas (${res.totalHoras.toStringAsFixed(1)}h'
                      '${res.totalGramasBaixadas > 0 ? ' • -${res.totalGramasBaixadas.toStringAsFixed(0)}g no estoque' : ''})!',
                    ),
                    backgroundColor: AppColors.success,
                  ),
                );
              }
            },
            icon: const Icon(Icons.file_upload_outlined, size: 18),
            label: const Text('Importar Bambu'),
          ),
          IconButton(
            tooltip: 'Atualizar fila',
            icon: const Icon(Icons.refresh_rounded),
            onPressed: _carregarDados,
          ),
        ],
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                // Mini-resumo do chão de fábrica
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: _QueueStatChip(
                          label: 'Imprimindo',
                          value: '$imprimindoCount',
                          color: AppColors.info,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _QueueStatChip(
                          label: 'Aguardando',
                          value: '$aguardandoCount',
                          color: AppColors.warningDark,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _QueueStatChip(
                          label: 'Concluídas',
                          value: '$concluidasCount',
                          color: AppColors.success,
                        ),
                      ),
                    ],
                  ),
                ),

                // Filtros de status
                SizedBox(
                  height: 44,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
                    itemCount: filtros.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 8),
                    itemBuilder: (context, idx) {
                      final f = filtros[idx];
                      final selected = _filtroStatus == f.$1;
                      return ChoiceChip(
                        key: Key('chip_prod_${f.$1}'),
                        label: Text(f.$2),
                        selected: selected,
                        onSelected: (_) => setState(() => _filtroStatus = f.$1),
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

                Expanded(
                  child: filtradas.isEmpty
                      ? AppEmptyState(
                          icon: Icons.precision_manufacturing_outlined,
                          title: _producoes.isEmpty
                              ? 'Nenhuma ordem na fila de produção.'
                              : 'Nenhuma ordem neste filtro.',
                          subtitle: _producoes.isEmpty
                              ? 'Aprove orçamentos na aba "Orçamentos" para enviar peças aqui.'
                              : 'Altere o filtro acima para visualizar ordens concluídas ou canceladas.',
                          action: _producoes.isNotEmpty && _filtroStatus != 'TODAS'
                              ? OutlinedButton(
                                  onPressed: () => setState(() => _filtroStatus = 'TODAS'),
                                  child: const Text('Ver histórico completo'),
                                )
                              : null,
                        )
                      : ListView.builder(
                          padding: const EdgeInsets.all(16),
                          itemCount: filtradas.length,
                          itemBuilder: (context, index) {
                            final item = filtradas[index];
                            final status = item['status'] ?? 'AGUARDANDO_IMPRESSAO';
                            final nomeImp = _getNomeImpressora(item['impressoraId']?.toString());
                            final valor = (item['custoTotalProducao'] as num?)?.toDouble() ?? 0.0;
                            final vendaVinculada = item['vendaId'] != null
                                ? _vendasPorId[item['vendaId'].toString()]
                                : null;
                            final tipoOrdemStr = (item['tipoOrdem'] ?? 'VENDA').toString().toUpperCase();
                            final tipoMeta = _tipoOrdemMeta(tipoOrdemStr);
                            final tempoMin = (item['tempoImpressaoMinutos'] as num?)?.toInt() ?? 0;
                            final isSemVenda = vendaVinculada == null && tipoMeta != null;
                            final statusPagVenda = vendaVinculada != null
                                ? OrderWorkflowService.statusPagamento(vendaVinculada)
                                : null;
                            final statusOrcVenda = vendaVinculada != null
                                ? OrderWorkflowService.statusOrcamento(vendaVinculada)
                                : null;

                            Color statusColor = AppColors.warningDark;
                            if (status == 'IMPRIMINDO') statusColor = AppColors.info;
                            if (status == 'SUCESSO') statusColor = AppColors.success;
                            if (status == 'FALHA' || status == 'CANCELADO') {
                              statusColor = AppColors.danger;
                            }

                            final podeTrocarImp =
                                (status == 'AGUARDANDO_IMPRESSAO' || status == 'IMPRIMINDO') &&
                                    _impressoras.isNotEmpty;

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
                                              Icon(Icons.print_rounded, size: 18, color: context.appPrimary),
                                              const SizedBox(width: 6),
                                              Flexible(
                                                child: Text(
                                                  'Máquina: $nomeImp',
                                                  style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
                                                  maxLines: 1,
                                                  overflow: TextOverflow.ellipsis,
                                                ),
                                              ),
                                              if (podeTrocarImp)
                                                IconButton(
                                                  key: Key('btn_trocar_imp_${item['id']}'),
                                                  tooltip: 'Trocar impressora',
                                                  visualDensity: VisualDensity.compact,
                                                  icon: Icon(Icons.swap_horiz_rounded, size: 19, color: context.appPrimary),
                                                  onPressed: () => _trocarImpressora(item),
                                                ),
                                            ],
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        AppStatusBadge(
                                          label: _formatarStatusProducao(status),
                                          color: statusColor,
                                          compact: true,
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 8),
                                    Text(
                                      item['observacoes'] ?? 'Sem detalhes',
                                      style: TextStyle(color: context.appTextSecondary, fontSize: 13),
                                    ),
                                    if (vendaVinculada != null || tipoMeta != null || tempoMin > 0) ...[
                                      const SizedBox(height: 8),
                                      Wrap(
                                        spacing: 6,
                                        runSpacing: 6,
                                        children: [
                                          if (tipoMeta != null)
                                            AppStatusBadge(
                                              label: tipoMeta.label,
                                              color: tipoMeta.color,
                                              icon: tipoMeta.icon,
                                              compact: true,
                                            ),
                                          if (tempoMin > 0)
                                            AppStatusBadge(
                                              label: _formatarTempoCurto(tempoMin),
                                              color: AppColors.info,
                                              icon: Icons.schedule_rounded,
                                              compact: true,
                                            ),
                                          if (vendaVinculada != null &&
                                              (vendaVinculada['codigoOrcamento'] ?? '').toString().isNotEmpty)
                                            AppStatusBadge(
                                              label: vendaVinculada['codigoOrcamento'].toString(),
                                              color: AppColors.primary,
                                              icon: Icons.receipt_long_outlined,
                                              compact: true,
                                            ),
                                          if (vendaVinculada != null && statusOrcVenda == 'CANCELADO')
                                            const AppStatusBadge(
                                              label: 'Pedido Cancelado',
                                              color: AppColors.danger,
                                              icon: Icons.block_rounded,
                                              compact: true,
                                            )
                                          else if (vendaVinculada != null && statusPagVenda == 'PAGO')
                                            const AppStatusBadge(
                                              label: 'Pago integralmente',
                                              color: AppColors.successDark,
                                              icon: Icons.payments_outlined,
                                              compact: true,
                                            )
                                          else if (vendaVinculada != null && statusPagVenda == 'PARCIAL')
                                            AppStatusBadge(
                                              label:
                                                  'Sinal ${_currencyFormat.format(OrderWorkflowService.valorJaPago(vendaVinculada))} • Falta ${_currencyFormat.format(OrderWorkflowService.valorRestante(vendaVinculada))}',
                                              color: AppColors.info,
                                              icon: Icons.payments_outlined,
                                              compact: true,
                                            )
                                          else if (vendaVinculada != null)
                                            const AppStatusBadge(
                                              label: 'Aguardando pagamento',
                                              color: AppColors.warningDark,
                                              icon: Icons.hourglass_bottom_rounded,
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
                                            isSemVenda
                                                ? (valor > 0
                                                    ? 'Custo: ${_currencyFormat.format(valor)}'
                                                    : 'Sem receita')
                                                : _currencyFormat.format(valor),
                                            style: tabularStyle(
                                              TextStyle(
                                                fontSize: isSemVenda ? 15 : 18,
                                                fontWeight: FontWeight.w800,
                                                color: isSemVenda ? tipoMeta.color : context.appPrimary,
                                              ),
                                            ),
                                          ),
                                          Wrap(
                                            spacing: 8,
                                            runSpacing: 8,
                                            crossAxisAlignment: WrapCrossAlignment.center,
                                            children: [
                                              if (status == 'AGUARDANDO_IMPRESSAO') ...[
                                                OutlinedButton.icon(
                                                  onPressed: () => _cancelarProducao(item),
                                                  icon: const Icon(Icons.cancel_outlined, size: 16, color: AppColors.danger),
                                                  label: const Text('Cancelar', style: TextStyle(color: AppColors.danger)),
                                                  style: OutlinedButton.styleFrom(foregroundColor: AppColors.danger),
                                                ),
                                                ElevatedButton.icon(
                                                  onPressed: () => _iniciarImpressao(item['id']),
                                                  icon: const Icon(Icons.play_arrow_rounded, size: 18),
                                                  label: const Text('Iniciar Impressão'),
                                                  style: ElevatedButton.styleFrom(
                                                    backgroundColor: const Color(0xFF2563EB),
                                                    foregroundColor: Colors.white,
                                                  ),
                                                ),
                                              ],
                                              if (status == 'IMPRIMINDO') ...[
                                                OutlinedButton.icon(
                                                  onPressed: () => _cancelarProducao(item),
                                                  icon: const Icon(Icons.cancel_outlined, size: 16, color: AppColors.danger),
                                                  label: const Text('Cancelar', style: TextStyle(color: AppColors.danger)),
                                                  style: OutlinedButton.styleFrom(foregroundColor: AppColors.danger),
                                                ),
                                                OutlinedButton.icon(
                                                  onPressed: () => _registrarFalha(item),
                                                  icon: const Icon(Icons.close_rounded, size: 16, color: AppColors.danger),
                                                  label: const Text('Falha', style: TextStyle(color: AppColors.danger)),
                                                ),
                                                ElevatedButton.icon(
                                                  onPressed: () => _concluirComSucesso(item),
                                                  icon: const Icon(Icons.check_circle_outline, size: 18),
                                                  label: const Text('Confirmar Sucesso'),
                                                  style: ElevatedButton.styleFrom(
                                                    backgroundColor: AppColors.success,
                                                    foregroundColor: Colors.white,
                                                  ),
                                                ),
                                              ],
                                              if (status == 'FALHA' || status == 'CANCELADO')
                                                OutlinedButton.icon(
                                                  key: Key('btn_reenviar_prod_${item['id']}'),
                                                  onPressed: () => _reenviarParaFila(item),
                                                  icon: const Icon(Icons.replay_rounded, size: 16),
                                                  label: const Text('Reenviar para Fila'),
                                                )
                                              else
                                                OutlinedButton.icon(
                                                  key: Key('btn_etiqueta_prod_${item['id']}'),
                                                  onPressed: () => _gerarEtiquetaProducao(item),
                                                  icon: const Icon(Icons.local_shipping_outlined, size: 16),
                                                  label: const Text('Etiqueta'),
                                                ),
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
                        ),
                ),
              ],
            ),
    );
  }
}

class _QueueStatChip extends StatelessWidget {
  final String label;
  final String value;
  final Color color;

  const _QueueStatChip({
    required this.label,
    required this.value,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: context.appCardBg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: context.appBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(fontSize: 11, color: context.appTextSecondary, fontWeight: FontWeight.w600),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 2),
          Text(
            value,
            style: tabularStyle(TextStyle(fontSize: 19, fontWeight: FontWeight.w900, color: color)),
          ),
        ],
      ),
    );
  }
}
