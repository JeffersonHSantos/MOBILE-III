import 'dart:convert';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../../database/db_helper.dart';
import '../../../services/bambu_history_import_service.dart';
import '../../../utils/number_parser.dart';
import '../../../widgets/app_ui.dart';
import '../../../widgets/filament_color_picker.dart';

class BambuHistoryImportScreen extends StatefulWidget {
  const BambuHistoryImportScreen({super.key});

  @override
  State<BambuHistoryImportScreen> createState() => _BambuHistoryImportScreenState();
}

class _BambuHistoryImportScreenState extends State<BambuHistoryImportScreen> {
  final _currencyFormat = NumberFormat.currency(locale: 'pt_BR', symbol: 'R\$');
  final _dateFormat = DateFormat('dd/MM/yyyy');

  List<Map<String, dynamic>> _filamentos = [];
  List<Map<String, dynamic>> _impressoras = [];
  Map<String, dynamic>? _configGeral;
  final List<BambuHistoryDraftItem> _drafts = [];
  final Map<String, TextEditingController> _vendaPriceCtrls = {};

  bool _isLoading = true;
  bool _isImporting = false;
  bool _bulkDescontarEstoque = true;
  String? _bulkImpressoraId;

  @override
  void initState() {
    super.initState();
    _carregarBase();
  }

  @override
  void dispose() {
    for (final c in _vendaPriceCtrls.values) {
      c.dispose();
    }
    super.dispose();
  }

  TextEditingController _priceControllerFor(BambuHistoryDraftItem item) {
    return _vendaPriceCtrls.putIfAbsent(
      item.id,
      () => TextEditingController(
        text: item.valorVenda > 0 ? item.valorVenda.toStringAsFixed(2) : '',
      ),
    );
  }

  Future<void> _carregarBase() async {
    setState(() => _isLoading = true);
    final fils = await DbHelper.getAll('filamentos');
    final imps = await DbHelper.getAll('impressoras');
    final cfgs = await DbHelper.getAll('configuracoes_gerais');
    if (!mounted) return;
    setState(() {
      _filamentos = fils;
      _impressoras = imps;
      _configGeral = cfgs.isNotEmpty ? cfgs.first : null;
      _bulkImpressoraId = imps.isNotEmpty ? imps.first['id']?.toString() : null;
      _isLoading = false;
    });
  }

  Future<void> _selecionarArquivosSlicer() async {
    try {
      final files = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['3mf', 'gcode', 'gco', 'g'],
      );
      if (files.isEmpty) return;

      int adicionados = 0;
      for (final file in files) {
        final bytes = await file.xFile.readAsBytes();
        if (bytes.isEmpty) continue;
        final draft = BambuHistoryImportService.parseFromSlicerBytes(
          fileName: file.name,
          bytes: bytes,
          filamentos: _filamentos,
          impressoras: _impressoras,
        );
        draft.descontarEstoque = _bulkDescontarEstoque;
        if (draft.impressoraId == null && _bulkImpressoraId != null) {
          draft.impressoraId = _bulkImpressoraId;
        }
        _drafts.add(draft);
        adicionados++;
      }

      if (mounted) {
        setState(() {});
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('$adicionados arquivo(s) lido(s)! Revise os filamentos e o destino antes de importar.'),
            backgroundColor: AppColors.primary,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Não foi possível ler os arquivos: $e'),
            backgroundColor: AppColors.dangerDark,
          ),
        );
      }
    }
  }

  Future<void> _abrirModalImportarJson() async {
    final jsonCtrl = TextEditingController();
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        key: const Key('dialog_bambu_json'),
        title: const Row(
          children: [
            Icon(Icons.data_object_rounded, color: AppColors.primary),
            SizedBox(width: 8),
            Expanded(child: Text('Importar JSON do Bambu Studio')),
          ],
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Cole o JSON exportado do histórico do Bambu Cloud/Studio (ou selecione o arquivo .json). '
                'Somente impressões com status "Sucesso" (status 2 / FINISH) serão importadas.',
                style: TextStyle(fontSize: 12.5, color: ctx.appTextSecondary),
              ),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: () async {
                  final picked = await FilePicker.pickFile(
                    type: FileType.custom,
                    allowedExtensions: ['json', 'txt'],
                  );
                  if (picked != null) {
                    final bytes = await picked.xFile.readAsBytes();
                    if (bytes.isNotEmpty) {
                      jsonCtrl.text = utf8.decode(bytes, allowMalformed: true);
                    }
                  }
                },
                icon: const Icon(Icons.folder_open_rounded, size: 17),
                label: const Text('Escolher arquivo .JSON'),
              ),
              const SizedBox(height: 10),
              TextFormField(
                key: const Key('input_bambu_json_texto'),
                controller: jsonCtrl,
                maxLines: 7,
                decoration: const InputDecoration(
                  labelText: 'Conteúdo JSON do histórico',
                  hintText: '{"hits": [{"title": "Pill Buddy", "status": 2, "costTime": 4680, "weight": 42.5, "deviceName": "Nossa-Bambu(A1)"}]}',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
          ElevatedButton.icon(
            key: const Key('btn_confirmar_parse_json'),
            onPressed: () {
              try {
                final parsed = BambuHistoryImportService.parseFromBambuHistoryJson(
                  jsonCtrl.text,
                  filamentos: _filamentos,
                  impressoras: _impressoras,
                );
                for (final item in parsed.items) {
                  item.descontarEstoque = _bulkDescontarEstoque;
                  if (item.impressoraId == null && _bulkImpressoraId != null) {
                    item.impressoraId = _bulkImpressoraId;
                  }
                }
                setState(() => _drafts.addAll(parsed.items));
                Navigator.pop(ctx);
                if (mounted) {
                  final msg = parsed.ignoradosNaoSucesso > 0
                      ? '${parsed.items.length} impressão(ões) com Sucesso carregadas (${parsed.ignoradosNaoSucesso} falha(s)/canceladas ignoradas).'
                      : '${parsed.items.length} impressão(ões) com Sucesso carregadas!';
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(msg),
                      backgroundColor: AppColors.success,
                      behavior: SnackBarBehavior.floating,
                      margin: const EdgeInsets.fromLTRB(16, 0, 16, 80),
                      duration: const Duration(seconds: 2),
                    ),
                  );
                }
              } catch (e) {
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text('JSON inválido: $e'),
                      backgroundColor: AppColors.dangerDark,
                    ),
                  );
                }
              }
            },
            icon: const Icon(Icons.check_rounded, size: 18),
            label: const Text('Carregar Impressões'),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary,
              foregroundColor: Colors.white,
            ),
          ),
        ],
      ),
    );
  }

  int _parseTempoManualMinutos(String raw) {
    final s = raw.trim().toLowerCase();
    if (s.isEmpty) return 0;
    // Formato hh:mm (ex: 1:30 ou 39:12)
    final colonMatch = RegExp(r'^(\d+)\s*:\s*(\d{1,2})$').firstMatch(s);
    if (colonMatch != null) {
      final h = int.tryParse(colonMatch.group(1)!) ?? 0;
      final m = int.tryParse(colonMatch.group(2)!) ?? 0;
      return (h * 60 + m).clamp(0, 999999);
    }
    // Formato "2h 15m" ou "36min"
    if (s.contains('h') || s.contains('m')) {
      final hMatch = RegExp(r'([\d\.,]+)\s*h').firstMatch(s);
      final mMatch = RegExp(r'(\d+)\s*m').firstMatch(s);
      double total = 0.0;
      if (hMatch != null) {
        total += NumberParser.parseDouble(hMatch.group(1)!, 0.0) * 60.0;
      }
      if (mMatch != null) {
        total += double.tryParse(mMatch.group(1)!) ?? 0.0;
      }
      if (total > 0) return total.round().clamp(0, 999999);
    }
    // Número decimal em horas (ex: 1.5 -> 90 min, 39.2 -> 2352 min)
    final horas = NumberParser.parseDouble(s, 0.0).clamp(0.0, 9999.0);
    return (horas * 60.0).round();
  }

  Future<void> _adicionarLinhaManual() async {
    final tituloCtrl = TextEditingController();
    final horasCtrl = TextEditingController(text: '1.5');
    final qtdCtrl = TextEditingController(text: '1');
    final purgaCtrl = TextEditingController(text: '0');
    final valorVendaCtrl = TextEditingController();

    DateTime dataSel = DateTime.now();
    String? impSel = _bulkImpressoraId ??
        (_impressoras.isNotEmpty ? _impressoras.first['id']?.toString() : null);
    String modoDestino = 'HISTORICO';
    bool lancarNoCaixa = false;
    bool descontarEstoque = _bulkDescontarEstoque;

    // Lista dinâmica de múltiplos filamentos (AMS / multicolor)
    final List<({String? filamentoId, TextEditingController gramasCtrl})> filRows = [
      (
        filamentoId: _filamentos.isNotEmpty ? _filamentos.first['id']?.toString() : null,
        gramasCtrl: TextEditingController(text: '45'),
      ),
    ];

    List<BambuHistorySlotDraft> buildManualSlots() {
      final slots = <BambuHistorySlotDraft>[];
      for (final row in filRows) {
        final g = NumberParser.parseDouble(row.gramasCtrl.text, 0.0).clamp(0.0, 99999.0);
        if (g <= 0) continue;
        final filMatch = _filamentos.where((f) => f['id']?.toString() == row.filamentoId);
        final fil = filMatch.isNotEmpty ? filMatch.first : null;
        slots.add(
          BambuHistorySlotDraft(
            material: (fil?['material'] ?? 'PLA').toString(),
            colorHex: (fil?['corHex'] ?? '#111827').toString(),
            weightGrams: g,
            filamentoId: row.filamentoId,
          ),
        );
      }
      return slots;
    }

    BambuHistoryDraftItem buildPreviewDraft() {
      final slots = buildManualSlots();
      final totalG = slots.fold<double>(0.0, (s, sl) => s + sl.weightGrams);
      final purga = NumberParser.parseDouble(purgaCtrl.text, 0.0).clamp(0.0, 9999.0);
      final qtd = (int.tryParse(qtdCtrl.text.trim()) ?? 1).clamp(1, 9999);
      return BambuHistoryDraftItem(
        id: 'preview',
        titulo: tituloCtrl.text.trim().isEmpty ? 'Impressão Bambu' : tituloCtrl.text.trim(),
        dataImpressao: dataSel,
        tempoMinutos: _parseTempoManualMinutos(horasCtrl.text),
        pesoTotalGramas: totalG,
        pesoPurgaGramas: purga,
        quantidadePecas: qtd,
        slots: slots,
        impressoraId: impSel,
        modoDestino: modoDestino,
        valorVenda: NumberParser.parseDouble(valorVendaCtrl.text, 0.0).clamp(0.0, 9999999.0),
        lancarNoCaixa: lancarNoCaixa,
        descontarEstoque: descontarEstoque,
        origem: 'MANUAL',
      );
    }

    String? pickNextUnusedFilamentId() {
      if (_filamentos.isEmpty) return null;
      final used = filRows.map((r) => r.filamentoId).toSet();
      for (final f in _filamentos) {
        final id = f['id']?.toString();
        if (id != null && !used.contains(id)) return id;
      }
      return _filamentos.first['id']?.toString();
    }

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (dlgCtx, setDlgState) {
          final preview = buildPreviewDraft();
          final calc = BambuHistoryImportService.calculateDraftMetrics(
            item: preview,
            filamentos: _filamentos,
            impressoras: _impressoras,
            configGeral: _configGeral,
          );
          final custoDireto = (calc.custoBaseTotal - calc.custoMaoDeObra) > 0.009
              ? (calc.custoBaseTotal - calc.custoMaoDeObra)
              : calc.custoBaseTotal;
          final totalGramas = preview.pesoEfetivoTotalGramas;

          Widget destinoChipManual(String code, String label, Color color) {
            final selected = modoDestino == code;
            return ChoiceChip(
              key: Key('chip_manual_destino_$code'),
              label: Text(label, style: const TextStyle(fontSize: 11.5)),
              selected: selected,
              selectedColor: color,
              labelStyle: TextStyle(
                fontWeight: FontWeight.w700,
                color: selected ? Colors.white : dlgCtx.appTextPrimary,
              ),
              onSelected: (_) {
                setDlgState(() {
                  modoDestino = code;
                  lancarNoCaixa = code != 'HISTORICO';
                });
              },
            );
          }

          return AlertDialog(
            key: const Key('dialog_bambu_manual'),
            title: const Row(
              children: [
                Icon(Icons.add_circle_outline_rounded, color: AppColors.primary),
                SizedBox(width: 8),
                Expanded(
                  child: Text('Adicionar Impressão Manual', style: TextStyle(fontSize: 17)),
                ),
              ],
            ),
            content: SizedBox(
              width: 480,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TextFormField(
                      key: const Key('input_bambu_manual_titulo'),
                      controller: tituloCtrl,
                      textCapitalization: TextCapitalization.sentences,
                      decoration: const InputDecoration(
                        labelText: 'Nome da Peça / Projeto',
                        hintText: 'Ex: Mini Jesus - Monitor (Placa 1)',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          flex: 2,
                          child: TextFormField(
                            key: const Key('input_bambu_manual_horas'),
                            controller: horasCtrl,
                            decoration: const InputDecoration(
                              labelText: 'Tempo (h ou hh:mm)',
                              hintText: 'Ex: 39.2 ou 1:30',
                              border: OutlineInputBorder(),
                              isDense: true,
                            ),
                            onChanged: (_) => setDlgState(() {}),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextFormField(
                            key: const Key('input_bambu_manual_qtd'),
                            controller: qtdCtrl,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              labelText: 'Peças',
                              border: OutlineInputBorder(),
                              isDense: true,
                            ),
                            onChanged: (_) => setDlgState(() {}),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextFormField(
                            key: const Key('input_bambu_manual_purga'),
                            controller: purgaCtrl,
                            keyboardType: const TextInputType.numberWithOptions(decimal: true),
                            decoration: const InputDecoration(
                              labelText: 'Purga (g)',
                              border: OutlineInputBorder(),
                              isDense: true,
                            ),
                            onChanged: (_) => setDlgState(() {}),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        if (_impressoras.isNotEmpty) ...[
                          Expanded(
                            flex: 3,
                            child: DropdownButtonFormField<String?>(
                              value: _impressoras.any((i) => i['id']?.toString() == impSel)
                                  ? impSel
                                  : _impressoras.first['id']?.toString(),
                              isExpanded: true,
                              decoration: const InputDecoration(
                                labelText: 'Impressora',
                                border: OutlineInputBorder(),
                                isDense: true,
                              ),
                              items: _impressoras
                                  .map(
                                    (imp) => DropdownMenuItem<String?>(
                                      value: imp['id']?.toString(),
                                      child: Text(
                                        (imp['nome'] ?? 'Impressora').toString(),
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(fontSize: 12.5),
                                      ),
                                    ),
                                  )
                                  .toList(),
                              onChanged: (v) => setDlgState(() => impSel = v),
                            ),
                          ),
                          const SizedBox(width: 8),
                        ],
                        Expanded(
                          flex: 2,
                          child: InkWell(
                            onTap: () async {
                              final picked = await showDatePicker(
                                context: dlgCtx,
                                initialDate: dataSel,
                                firstDate: DateTime(2020),
                                lastDate: DateTime.now().add(const Duration(days: 1)),
                              );
                              if (picked != null) setDlgState(() => dataSel = picked);
                            },
                            borderRadius: BorderRadius.circular(10),
                            child: InputDecorator(
                              decoration: const InputDecoration(
                                labelText: 'Data',
                                border: OutlineInputBorder(),
                                isDense: true,
                                suffixIcon: Icon(Icons.calendar_today_rounded, size: 16),
                              ),
                              child: Text(
                                _dateFormat.format(dataSel),
                                style: const TextStyle(fontSize: 12.5),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),

                    // SEÇÃO MÚLTIPLOS FILAMENTOS (AMS / MULTICOLOR)
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: dlgCtx.appSurfaceAlt,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: dlgCtx.appBorder),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              const Icon(Icons.palette_outlined, size: 16, color: AppColors.primary),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  'Filamentos (${filRows.length}) • Total: ${totalGramas.toStringAsFixed(1)}g',
                                  style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800),
                                ),
                              ),
                              TextButton.icon(
                                key: const Key('btn_bambu_manual_add_filamento'),
                                onPressed: () {
                                  setDlgState(() {
                                    filRows.add((
                                      filamentoId: pickNextUnusedFilamentId(),
                                      gramasCtrl: TextEditingController(text: '20'),
                                    ));
                                  });
                                },
                                style: TextButton.styleFrom(
                                  visualDensity: VisualDensity.compact,
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                ),
                                icon: const Icon(Icons.add_rounded, size: 16),
                                label: const Text('Filamento', style: TextStyle(fontSize: 12)),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          for (int i = 0; i < filRows.length; i++) ...[
                            Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.center,
                                children: [
                                  Expanded(
                                    flex: 3,
                                    child: DropdownButtonFormField<String?>(
                                      key: Key('dropdown_manual_filamento_$i'),
                                      value: _filamentos.any((f) => f['id']?.toString() == filRows[i].filamentoId)
                                          ? filRows[i].filamentoId
                                          : null,
                                      isExpanded: true,
                                      decoration: InputDecoration(
                                        labelText: 'Cor / Carretel ${i + 1}',
                                        border: const OutlineInputBorder(),
                                        isDense: true,
                                        contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
                                      ),
                                      items: [
                                        const DropdownMenuItem<String?>(
                                          value: null,
                                          child: Text('Sem vínculo (avulso)', style: TextStyle(fontSize: 12)),
                                        ),
                                        ..._filamentos.map(
                                          (f) => DropdownMenuItem<String?>(
                                            value: f['id']?.toString(),
                                            child: Row(
                                              children: [
                                                FilamentColorDot(hex: f['corHex']?.toString(), size: 12),
                                                const SizedBox(width: 6),
                                                Expanded(
                                                  child: Text(
                                                    '${f['marca'] ?? ''} ${f['corNome'] ?? ''} (${f['material'] ?? ''})',
                                                    overflow: TextOverflow.ellipsis,
                                                    style: const TextStyle(fontSize: 12),
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ),
                                      ],
                                      onChanged: (v) {
                                        setDlgState(() {
                                          filRows[i] = (filamentoId: v, gramasCtrl: filRows[i].gramasCtrl);
                                        });
                                      },
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  SizedBox(
                                    width: 86,
                                    child: TextFormField(
                                      key: Key('input_bambu_manual_gramas_$i'),
                                      controller: filRows[i].gramasCtrl,
                                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                      decoration: const InputDecoration(
                                        labelText: 'Gramas',
                                        suffixText: 'g',
                                        border: OutlineInputBorder(),
                                        isDense: true,
                                        contentPadding: EdgeInsets.symmetric(horizontal: 8, vertical: 9),
                                      ),
                                      onChanged: (_) => setDlgState(() {}),
                                    ),
                                  ),
                                  if (filRows.length > 1)
                                    IconButton(
                                      key: Key('btn_bambu_manual_rm_filamento_$i'),
                                      tooltip: 'Remover filamento',
                                      visualDensity: VisualDensity.compact,
                                      icon: const Icon(Icons.close_rounded, size: 18, color: AppColors.danger),
                                      onPressed: () {
                                        setDlgState(() {
                                          filRows[i].gramasCtrl.dispose();
                                          filRows.removeAt(i);
                                        });
                                      },
                                    ),
                                ],
                              ),
                            ),
                          ],
                          Material(
                            type: MaterialType.transparency,
                            child: CheckboxListTile(
                              key: const Key('chk_manual_descontar_estoque'),
                              value: descontarEstoque,
                              onChanged: (v) => setDlgState(() => descontarEstoque = v ?? true),
                              contentPadding: EdgeInsets.zero,
                              dense: true,
                              controlAffinity: ListTileControlAffinity.leading,
                              title: const Text(
                                'Descontar estes filamentos do estoque atual',
                                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),

                    // DESTINO DA IMPRESSÃO
                    const Text(
                      'Tipo / Destino da Impressão',
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        destinoChipManual('HISTORICO', 'Só Histórico', const Color(0xFF64748B)),
                        destinoChipManual('VENDA', 'Venda', AppColors.successDark),
                        destinoChipManual('USO_PROPRIO', 'Uso Próprio', const Color(0xFF8B5CF6)),
                        destinoChipManual('PRESENTE', 'Presente', const Color(0xFFEC4899)),
                      ],
                    ),

                    if (modoDestino == 'VENDA') ...[
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: TextFormField(
                              key: const Key('input_bambu_manual_valor_venda'),
                              controller: valorVendaCtrl,
                              keyboardType: const TextInputType.numberWithOptions(decimal: true),
                              decoration: InputDecoration(
                                labelText: 'Valor da Venda (R\$)',
                                hintText: 'Sugerido: ${calc.precoVendaDiretaSugerido.toStringAsFixed(2)}',
                                border: const OutlineInputBorder(),
                                isDense: true,
                              ),
                              onChanged: (_) => setDlgState(() {}),
                            ),
                          ),
                          const SizedBox(width: 8),
                          OutlinedButton.icon(
                            key: const Key('btn_bambu_manual_sugerir_valor'),
                            onPressed: () {
                              setDlgState(() {
                                valorVendaCtrl.text = calc.precoVendaDiretaSugerido.toStringAsFixed(2);
                              });
                            },
                            icon: const Icon(Icons.auto_fix_high_rounded, size: 15),
                            label: Text(_currencyFormat.format(calc.precoVendaDiretaSugerido)),
                          ),
                        ],
                      ),
                      CheckboxListTile(
                        key: const Key('chk_manual_lancar_caixa'),
                        value: lancarNoCaixa,
                        onChanged: (v) => setDlgState(() => lancarNoCaixa = v ?? false),
                        contentPadding: EdgeInsets.zero,
                        dense: true,
                        controlAffinity: ListTileControlAffinity.leading,
                        title: const Text(
                          'Lançar esta venda no Extrato do Caixa',
                          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                        ),
                      ),
                    ] else if (modoDestino == 'USO_PROPRIO' || modoDestino == 'PRESENTE') ...[
                      const SizedBox(height: 6),
                      CheckboxListTile(
                        key: const Key('chk_manual_lancar_caixa'),
                        value: lancarNoCaixa,
                        onChanged: (v) => setDlgState(() => lancarNoCaixa = v ?? false),
                        contentPadding: EdgeInsets.zero,
                        dense: true,
                        controlAffinity: ListTileControlAffinity.leading,
                        title: Text(
                          'Lançar custo direto (${_currencyFormat.format(custoDireto)}) no Financeiro',
                          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                        ),
                      ),
                    ] else ...[
                      const SizedBox(height: 6),
                      Text(
                        'Apenas registra horas da impressora e baixa de estoque (sem alterar o Financeiro).',
                        style: TextStyle(fontSize: 11.5, color: dlgCtx.appTextSecondary),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
              ElevatedButton.icon(
                key: const Key('btn_confirmar_bambu_manual'),
                onPressed: () {
                  final titulo = tituloCtrl.text.trim().isEmpty ? 'Impressão Bambu' : tituloCtrl.text.trim();
                  final tempoMin = _parseTempoManualMinutos(horasCtrl.text);
                  final qtd = (int.tryParse(qtdCtrl.text.trim()) ?? 1).clamp(1, 9999);
                  final purga = NumberParser.parseDouble(purgaCtrl.text, 0.0).clamp(0.0, 9999.0);
                  final slots = buildManualSlots();
                  final totalG = slots.fold<double>(0.0, (s, sl) => s + sl.weightGrams);
                  final valorVenda = modoDestino == 'VENDA'
                      ? NumberParser.parseDouble(valorVendaCtrl.text, calc.precoVendaDiretaSugerido)
                          .clamp(0.0, 9999999.0)
                      : 0.0;

                  final novoDraft = BambuHistoryDraftItem(
                    id: 'manual_${DateTime.now().millisecondsSinceEpoch}_${_drafts.length}',
                    titulo: titulo,
                    dataImpressao: dataSel,
                    tempoMinutos: tempoMin,
                    pesoTotalGramas: totalG,
                    pesoPurgaGramas: purga,
                    quantidadePecas: qtd,
                    slots: slots,
                    impressoraId: impSel,
                    modoDestino: modoDestino,
                    valorVenda: valorVenda,
                    lancarNoCaixa: lancarNoCaixa,
                    descontarEstoque: descontarEstoque,
                    selecionado: true,
                    origem: 'MANUAL',
                  );

                  setState(() {
                    _drafts.add(novoDraft);
                    if (valorVenda > 0) {
                      _priceControllerFor(novoDraft).text = valorVenda.toStringAsFixed(2);
                    }
                  });
                  Navigator.pop(ctx);
                },
                icon: const Icon(Icons.check_rounded, size: 18),
                label: const Text('Adicionar à Lista'),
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

  void _aplicarDestinoEmTodos(String modo) {
    setState(() {
      for (final d in _drafts) {
        d.modoDestino = modo;
        if (modo == 'HISTORICO') {
          d.lancarNoCaixa = false;
        } else if (modo == 'VENDA') {
          d.lancarNoCaixa = true;
          if (d.valorVenda <= 0) {
            final calc = BambuHistoryImportService.calculateDraftMetrics(
              item: d,
              filamentos: _filamentos,
              impressoras: _impressoras,
              configGeral: _configGeral,
            );
            d.valorVenda = double.parse(calc.precoVendaDiretaSugerido.toStringAsFixed(2));
            _priceControllerFor(d).text = d.valorVenda.toStringAsFixed(2);
          }
        } else {
          d.lancarNoCaixa = true;
        }
      }
    });
  }

  Future<void> _confirmarImportacao() async {
    final selecionados = _drafts.where((d) => d.selecionado).toList();
    if (selecionados.isEmpty) return;

    setState(() => _isImporting = true);
    try {
      final res = await BambuHistoryImportService.commitBatchImport(
        items: selecionados,
        filamentos: _filamentos,
        impressoras: _impressoras,
        configGeral: _configGeral,
      );
      if (!mounted) return;
      Navigator.pop(context, res);
    } finally {
      if (mounted) setState(() => _isImporting = false);
    }
  }

  String _formatHorasMin(int minutos) {
    if (minutos <= 0) return '0min';
    final h = minutos ~/ 60;
    final m = minutos % 60;
    if (h == 0) return '${m}min';
    if (m == 0) return '${h}h';
    return '${h}h ${m}m';
  }

  @override
  Widget build(BuildContext context) {
    final selecionados = _drafts.where((d) => d.selecionado).toList();
    final totalMin = selecionados.fold<int>(0, (s, d) => s + d.tempoMinutos);
    final totalGramasEstoque = selecionados
        .where((d) => d.descontarEstoque)
        .fold<double>(
          0.0,
          (s, d) =>
              s +
              d.slots
                  .where((sl) => sl.filamentoId != null && sl.filamentoId!.isNotEmpty)
                  .fold<double>(0.0, (a, sl) => a + sl.weightGrams),
        );

    return Scaffold(
      appBar: AppBar(
        title: const Text('Importar Histórico Bambu Studio'),
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                // Cabeçalho com fontes de importação
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                  decoration: BoxDecoration(
                    color: context.appCardBg,
                    border: Border(bottom: BorderSide(color: context.appBorder)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Traga suas impressões concluídas com Sucesso para atualizar as horas da impressora e acertar o saldo real dos carretéis.',
                        style: TextStyle(fontSize: 12.5, color: context.appTextSecondary),
                      ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          ElevatedButton.icon(
                            key: const Key('btn_bambu_pick_files'),
                            onPressed: _selecionarArquivosSlicer,
                            icon: const Icon(Icons.file_upload_outlined, size: 17),
                            label: const Text('Arquivos .3MF / .GCODE (Lote)'),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppColors.primary,
                              foregroundColor: Colors.white,
                            ),
                          ),
                          OutlinedButton.icon(
                            key: const Key('btn_bambu_pick_json'),
                            onPressed: _abrirModalImportarJson,
                            icon: const Icon(Icons.data_object_rounded, size: 17),
                            label: const Text('JSON Bambu Studio'),
                          ),
                          OutlinedButton.icon(
                            key: const Key('btn_bambu_add_manual'),
                            onPressed: _adicionarLinhaManual,
                            icon: const Icon(Icons.add_rounded, size: 17),
                            label: const Text('Adicionar Manual'),
                          ),
                        ],
                      ),
                      if (_drafts.isNotEmpty) ...[
                        const SizedBox(height: 10),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                          decoration: BoxDecoration(
                            color: context.appSurfaceAlt,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: context.appBorder),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Material(
                                      type: MaterialType.transparency,
                                      child: CheckboxListTile(
                                        key: const Key('switch_bambu_bulk_estoque'),
                                        value: _bulkDescontarEstoque,
                                        onChanged: (v) {
                                          final next = v ?? true;
                                          setState(() {
                                            _bulkDescontarEstoque = next;
                                            for (final d in _drafts) {
                                              d.descontarEstoque = next;
                                            }
                                          });
                                        },
                                        contentPadding: EdgeInsets.zero,
                                        dense: true,
                                        controlAffinity: ListTileControlAffinity.leading,
                                        title: const Text(
                                          'Descontar filamentos do estoque atual (todos)',
                                          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              Wrap(
                                spacing: 6,
                                runSpacing: 6,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  Text(
                                    'Aplicar destino em lote:',
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                      color: context.appTextSecondary,
                                    ),
                                  ),
                                  ActionChip(
                                    label: const Text('Só Histórico', style: TextStyle(fontSize: 11)),
                                    onPressed: () => _aplicarDestinoEmTodos('HISTORICO'),
                                  ),
                                  ActionChip(
                                    label: const Text('Venda (sugerir R\$)', style: TextStyle(fontSize: 11)),
                                    onPressed: () => _aplicarDestinoEmTodos('VENDA'),
                                  ),
                                  ActionChip(
                                    label: const Text('Uso Próprio', style: TextStyle(fontSize: 11)),
                                    onPressed: () => _aplicarDestinoEmTodos('USO_PROPRIO'),
                                  ),
                                  ActionChip(
                                    label: const Text('Presente', style: TextStyle(fontSize: 11)),
                                    onPressed: () => _aplicarDestinoEmTodos('PRESENTE'),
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

                // Lista de rascunhos
                Expanded(
                  child: _drafts.isEmpty
                      ? const AppEmptyState(
                          icon: Icons.history_edu_rounded,
                          title: 'Nenhuma impressão carregada ainda',
                          subtitle:
                              'Selecione vários arquivos .3MF/.GCODE do Bambu Studio, cole o JSON do histórico de tarefas (apenas Sucesso) ou adicione manualmente acima.',
                        )
                      : ListView.builder(
                          padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
                          itemCount: _drafts.length,
                          itemBuilder: (context, idx) => _buildDraftCard(_drafts[idx], idx),
                        ),
                ),

                // Rodapé de confirmação
                if (_drafts.isNotEmpty)
                  SafeArea(
                    top: false,
                    child: Container(
                      padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
                      decoration: BoxDecoration(
                        color: context.appCardBg,
                        border: Border(top: BorderSide(color: context.appBorder)),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  '${selecionados.length} impressão(ões) • ${_formatHorasMin(totalMin)}',
                                  style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5),
                                ),
                                Text(
                                  totalGramasEstoque > 0
                                      ? 'Baixa prevista nos carretéis: -${totalGramasEstoque.toStringAsFixed(1)}g'
                                      : 'Sem baixa de carretéis selecionada',
                                  style: TextStyle(fontSize: 11.5, color: context.appTextSecondary),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 10),
                          ElevatedButton.icon(
                            key: const Key('btn_bambu_confirmar_importacao'),
                            onPressed: (_isImporting || selecionados.isEmpty) ? null : _confirmarImportacao,
                            icon: _isImporting
                                ? const SizedBox(
                                    width: 16,
                                    height: 16,
                                    child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                                  )
                                : const Icon(Icons.check_circle_outline, size: 18),
                            label: Text('Importar (${selecionados.length})'),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppColors.success,
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
    );
  }

  Widget _buildDraftCard(BambuHistoryDraftItem item, int idx) {
    final calc = BambuHistoryImportService.calculateDraftMetrics(
      item: item,
      filamentos: _filamentos,
      impressoras: _impressoras,
      configGeral: _configGeral,
    );
    final custoDireto = (calc.custoBaseTotal - calc.custoMaoDeObra) > 0.009
        ? (calc.custoBaseTotal - calc.custoMaoDeObra)
        : calc.custoBaseTotal;

    return Card(
      key: Key('card_bambu_draft_$idx'),
      margin: const EdgeInsets.only(bottom: 12),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: item.selecionado ? context.appBorder : context.appBorder.withValues(alpha: 0.4),
        ),
      ),
      child: Opacity(
        opacity: item.selecionado ? 1.0 : 0.55,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Checkbox(
                    value: item.selecionado,
                    onChanged: (v) => setState(() => item.selecionado = v ?? true),
                  ),
                  if (item.thumbnailBytes != null && item.thumbnailBytes!.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(right: 10),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: Image.memory(
                          item.thumbnailBytes!,
                          width: 48,
                          height: 48,
                          fit: BoxFit.cover,
                          errorBuilder: (_, _, _) => const SizedBox.shrink(),
                        ),
                      ),
                    ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          item.titulo,
                          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 4),
                        Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          children: [
                            AppStatusBadge(
                              label: _formatHorasMin(item.tempoMinutos),
                              color: AppColors.info,
                              icon: Icons.schedule_rounded,
                              compact: true,
                            ),
                            AppStatusBadge(
                              label: '${item.pesoEfetivoTotalGramas.toStringAsFixed(1)}g',
                              color: AppColors.primary,
                              icon: Icons.scale_outlined,
                              compact: true,
                            ),
                            InkWell(
                              onTap: () async {
                                final picked = await showDatePicker(
                                  context: context,
                                  initialDate: item.dataImpressao,
                                  firstDate: DateTime(2020),
                                  lastDate: DateTime.now().add(const Duration(days: 1)),
                                );
                                if (picked != null) {
                                  setState(() => item.dataImpressao = picked);
                                }
                              },
                              child: AppStatusBadge(
                                label: _dateFormat.format(item.dataImpressao),
                                color: const Color(0xFF64748B),
                                icon: Icons.calendar_today_rounded,
                                compact: true,
                              ),
                            ),
                            AppStatusBadge(
                              label: item.origem,
                              color: AppColors.successDark,
                              compact: true,
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Remover da lista',
                    icon: const Icon(Icons.delete_outline, size: 19, color: AppColors.danger),
                    onPressed: () => setState(() => _drafts.removeAt(idx)),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              // Impressora + checkbox de desconto de estoque
              Row(
                children: [
                  if (_impressoras.isNotEmpty)
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        value: _impressoras.any((i) => i['id']?.toString() == item.impressoraId)
                            ? item.impressoraId
                            : _impressoras.first['id']?.toString(),
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Impressora',
                          isDense: true,
                          border: OutlineInputBorder(),
                        ),
                        items: _impressoras
                            .map(
                              (imp) => DropdownMenuItem<String>(
                                value: imp['id']?.toString(),
                                child: Text(
                                  (imp['nome'] ?? 'Impressora').toString(),
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontSize: 12.5),
                                ),
                              ),
                            )
                            .toList(),
                        onChanged: (v) => setState(() => item.impressoraId = v),
                      ),
                    ),
                  const SizedBox(width: 8),
                  FilterChip(
                    label: const Text('Baixar estoque', style: TextStyle(fontSize: 11.5)),
                    selected: item.descontarEstoque,
                    selectedColor: AppColors.warning.withValues(alpha: 0.2),
                    checkmarkColor: AppColors.warningDark,
                    onSelected: (v) => setState(() => item.descontarEstoque = v),
                  ),
                ],
              ),

              // Mapeamento de carretéis (slots)
              if (item.slots.isNotEmpty) ...[
                const SizedBox(height: 8),
                for (int sIdx = 0; sIdx < item.slots.length; sIdx++) ...[
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Row(
                      children: [
                        FilamentColorDot(hex: item.slots[sIdx].colorHex, size: 16),
                        const SizedBox(width: 6),
                        SizedBox(
                          width: 72,
                          child: Text(
                            '${item.slots[sIdx].material}\n${item.slots[sIdx].weightGrams.toStringAsFixed(1)}g',
                            style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: DropdownButtonFormField<String?>(
                            value: _filamentos.any((f) => f['id']?.toString() == item.slots[sIdx].filamentoId)
                                ? item.slots[sIdx].filamentoId
                                : null,
                            isExpanded: true,
                            decoration: const InputDecoration(
                              isDense: true,
                              contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                              border: OutlineInputBorder(),
                            ),
                            items: [
                              const DropdownMenuItem<String?>(
                                value: null,
                                child: Text('Não vincular (sem baixa)', style: TextStyle(fontSize: 12)),
                              ),
                              ..._filamentos.map(
                                (f) => DropdownMenuItem<String?>(
                                  value: f['id']?.toString(),
                                  child: Text(
                                    '${f['marca'] ?? ''} ${f['corNome'] ?? ''} (${((f['pesoAtualGramas'] as num?)?.toDouble() ?? 0).toStringAsFixed(0)}g)',
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(fontSize: 12),
                                  ),
                                ),
                              ),
                            ],
                            onChanged: (v) {
                              setState(() {
                                item.slots[sIdx].filamentoId = v;
                                final match = _filamentos.where((f) => f['id']?.toString() == v);
                                if (match.isNotEmpty) {
                                  item.slots[sIdx].colorHex = (match.first['corHex'] ?? '#111827').toString();
                                  item.slots[sIdx].material = (match.first['material'] ?? 'PLA').toString();
                                }
                              });
                            },
                          ),
                        ),
                        if (item.slots.length > 1)
                          IconButton(
                            tooltip: 'Remover filamento',
                            visualDensity: VisualDensity.compact,
                            icon: const Icon(Icons.close_rounded, size: 17, color: AppColors.danger),
                            onPressed: () {
                              setState(() {
                                item.slots.removeAt(sIdx);
                                item.pesoTotalGramas = item.slots.fold<double>(0.0, (s, sl) => s + sl.weightGrams);
                              });
                            },
                          ),
                      ],
                    ),
                  ),
                ],
              ],
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: () async {
                    final gCtrl = TextEditingController(text: '20');
                    String? newFilId = _filamentos.isNotEmpty ? _filamentos.first['id']?.toString() : null;
                    final ok = await showDialog<bool>(
                      context: context,
                      builder: (ctx) => StatefulBuilder(
                        builder: (dlgCtx, setDlgState) => AlertDialog(
                          title: const Text('Adicionar Filamento à Impressão'),
                          content: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (_filamentos.isNotEmpty)
                                DropdownButtonFormField<String?>(
                                  value: newFilId,
                                  isExpanded: true,
                                  decoration: const InputDecoration(
                                    labelText: 'Carretel',
                                    border: OutlineInputBorder(),
                                  ),
                                  items: [
                                    const DropdownMenuItem<String?>(value: null, child: Text('Sem vínculo')),
                                    ..._filamentos.map(
                                      (f) => DropdownMenuItem<String?>(
                                        value: f['id']?.toString(),
                                        child: Text(
                                          '${f['marca'] ?? ''} ${f['corNome'] ?? ''} (${f['material'] ?? ''})',
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                    ),
                                  ],
                                  onChanged: (v) => setDlgState(() => newFilId = v),
                                ),
                              const SizedBox(height: 10),
                              TextFormField(
                                controller: gCtrl,
                                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                decoration: const InputDecoration(
                                  labelText: 'Peso usado (g)',
                                  border: OutlineInputBorder(),
                                ),
                              ),
                            ],
                          ),
                          actions: [
                            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
                            ElevatedButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Adicionar')),
                          ],
                        ),
                      ),
                    );
                    if (ok == true) {
                      final g = NumberParser.parseDouble(gCtrl.text, 0.0).clamp(0.0, 99999.0);
                      if (g > 0) {
                        final match = _filamentos.where((f) => f['id']?.toString() == newFilId);
                        final fil = match.isNotEmpty ? match.first : null;
                        setState(() {
                          item.slots.add(
                            BambuHistorySlotDraft(
                              material: (fil?['material'] ?? 'PLA').toString(),
                              colorHex: (fil?['corHex'] ?? '#111827').toString(),
                              weightGrams: g,
                              filamentoId: newFilId,
                            ),
                          );
                          item.pesoTotalGramas = item.slots.fold<double>(0.0, (s, sl) => s + sl.weightGrams);
                        });
                      }
                    }
                  },
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  ),
                  icon: const Icon(Icons.add_rounded, size: 16),
                  label: const Text('Adicionar outro filamento', style: TextStyle(fontSize: 12)),
                ),
              ),

              const SizedBox(height: 8),
              // Destino da impressão
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  _destinoChip(item, 'HISTORICO', 'Só Histórico', const Color(0xFF64748B)),
                  _destinoChip(item, 'VENDA', 'Venda', AppColors.successDark),
                  _destinoChip(item, 'USO_PROPRIO', 'Uso Próprio', const Color(0xFF8B5CF6)),
                  _destinoChip(item, 'PRESENTE', 'Presente', const Color(0xFFEC4899)),
                ],
              ),

              if (item.modoDestino == 'VENDA') ...[
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextFormField(
                        key: Key('input_bambu_valor_venda_$idx'),
                        controller: _priceControllerFor(item),
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        decoration: InputDecoration(
                          labelText: 'Valor vendido (R\$)',
                          hintText: 'Sugerido: ${calc.precoVendaDiretaSugerido.toStringAsFixed(2)}',
                          isDense: true,
                          border: const OutlineInputBorder(),
                        ),
                        onChanged: (txt) {
                          item.valorVenda = NumberParser.parseDouble(txt, 0.0).clamp(0.0, 9999999.0);
                        },
                      ),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton.icon(
                      key: Key('btn_bambu_sugerir_$idx'),
                      onPressed: () {
                        setState(() {
                          item.valorVenda = double.parse(calc.precoVendaDiretaSugerido.toStringAsFixed(2));
                          _priceControllerFor(item).text = item.valorVenda.toStringAsFixed(2);
                        });
                      },
                      icon: const Icon(Icons.auto_fix_high_rounded, size: 15),
                      label: Text(_currencyFormat.format(calc.precoVendaDiretaSugerido)),
                    ),
                  ],
                ),
                CheckboxListTile(
                  value: item.lancarNoCaixa,
                  onChanged: (v) => setState(() => item.lancarNoCaixa = v ?? false),
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  controlAffinity: ListTileControlAffinity.leading,
                  title: const Text(
                    'Lançar esta venda também no Extrato do Caixa',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                  ),
                ),
              ] else if (item.modoDestino == 'USO_PROPRIO' || item.modoDestino == 'PRESENTE') ...[
                const SizedBox(height: 6),
                CheckboxListTile(
                  value: item.lancarNoCaixa,
                  onChanged: (v) => setState(() => item.lancarNoCaixa = v ?? false),
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  controlAffinity: ListTileControlAffinity.leading,
                  title: Text(
                    'Lançar custo direto (${_currencyFormat.format(custoDireto)}) no Financeiro',
                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _destinoChip(BambuHistoryDraftItem item, String code, String label, Color color) {
    final selected = item.modoDestino == code;
    return ChoiceChip(
      label: Text(label, style: const TextStyle(fontSize: 11.5)),
      selected: selected,
      selectedColor: color,
      labelStyle: TextStyle(
        fontWeight: FontWeight.w700,
        color: selected ? Colors.white : context.appTextPrimary,
      ),
      onSelected: (_) {
        setState(() {
          item.modoDestino = code;
          item.lancarNoCaixa = code != 'HISTORICO';
        });
      },
    );
  }
}
