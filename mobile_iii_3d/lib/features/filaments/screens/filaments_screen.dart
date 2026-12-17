import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../database/db_helper.dart';
import '../../../services/cloud_sync_service.dart';
import '../../../services/commercial_tools_service.dart';
import '../../../services/company_settings_service.dart';
import '../../../services/filament_calibration_service.dart';
import '../../../services/filament_catalog_pdf_service.dart';
import '../../../services/image_paste_service.dart';
import '../../../services/insumo_catalog_service.dart';
import '../../../services/stock_purchase_finance_service.dart';
import '../../../utils/number_parser.dart';
import '../../../widgets/app_ui.dart';
import '../../../widgets/barcode_scanner_modal.dart';
import '../../../widgets/filament_color_picker.dart';
import '../../../widgets/project_photo_picker.dart';

class PrinterMaintenanceSummary {
  final double horasTrabalhadas;
  final int impressoesConcluidas;
  final double horasAteLubrificacao;
  final double horasAteRevisaoBico;
  final bool alertaLubrificacao;
  final bool alertaRevisaoBico;

  const PrinterMaintenanceSummary({
    required this.horasTrabalhadas,
    required this.impressoesConcluidas,
    required this.horasAteLubrificacao,
    required this.horasAteRevisaoBico,
    required this.alertaLubrificacao,
    required this.alertaRevisaoBico,
  });
}

class FilamentsScreen extends StatefulWidget {
  final int initialTabIndex;

  const FilamentsScreen({super.key, this.initialTabIndex = 0});

  static const double cicloLubrificacaoHoras = 300.0;
  static const double cicloRevisaoBicoHoras = 500.0;

  /// Interpreta pesos em gramas aceitando separador de milhar BR ("1.000" -> 1000.0)
  /// e decimais com vírgula ou ponto ("500,5" -> 500.5, "1.250,5" -> 1250.5).
  static double parseGramasSeguro(String raw, double fallback) {
    final cleaned = raw.trim().replaceAll(' ', '');
    if (cleaned.isEmpty) return fallback;
    if (RegExp(r'^\d{1,3}(\.\d{3})+$').hasMatch(cleaned)) {
      return double.tryParse(cleaned.replaceAll('.', '')) ?? fallback;
    }
    return NumberParser.parseDouble(cleaned, fallback);
  }

  /// Calcula horas trabalhadas por impressora a partir da fila concluída e estima alertas preventivos.
  static PrinterMaintenanceSummary computePrinterMaintenance({
    required String impressoraId,
    required List<Map<String, dynamic>> producoes,
    required List<Map<String, dynamic>> vendas,
  }) {
    final vendasPorId = <String, Map<String, dynamic>>{
      for (final v in vendas)
        if (v['id'] != null) v['id'].toString(): v,
    };

    double totalMinutos = 0.0;
    int concluidas = 0;

    for (final p in producoes) {
      if (p['impressoraId']?.toString() != impressoraId) continue;
      if ((p['status'] ?? '').toString().toUpperCase() != 'SUCESSO') continue;
      concluidas++;

      double minutos = (p['tempoImpressaoMinutos'] as num?)?.toDouble() ?? 0.0;
      if (minutos <= 0) {
        final venda = p['vendaId'] != null ? vendasPorId[p['vendaId'].toString()] : null;
        final texto = '${venda?['observacoes'] ?? ''} ${p['observacoes'] ?? ''}';
        final mMin = RegExp(r'Tempo:\s*(\d+)\s*min', caseSensitive: false).firstMatch(texto);
        if (mMin != null) {
          minutos = double.tryParse(mMin.group(1)!) ?? 0.0;
        } else {
          final mHm = RegExp(r'(\d+)\s*h\s*(\d+)?\s*m', caseSensitive: false).firstMatch(texto);
          if (mHm != null) {
            final h = double.tryParse(mHm.group(1)!) ?? 0.0;
            final m = double.tryParse(mHm.group(2) ?? '0') ?? 0.0;
            minutos = (h * 60.0) + m;
          }
        }
      }
      totalMinutos += minutos;
    }

    final horas = totalMinutos / 60.0;
    final remLub = horas <= 0
        ? cicloLubrificacaoHoras
        : (cicloLubrificacaoHoras - (horas % cicloLubrificacaoHoras));
    final remBico = horas <= 0
        ? cicloRevisaoBicoHoras
        : (cicloRevisaoBicoHoras - (horas % cicloRevisaoBicoHoras));

    final alertaLub = horas >= (cicloLubrificacaoHoras - 20.0) &&
        (remLub <= 20.0 || (horas % cicloLubrificacaoHoras) < 0.01);
    final alertaBico = horas >= (cicloRevisaoBicoHoras - 25.0) &&
        (remBico <= 25.0 || (horas % cicloRevisaoBicoHoras) < 0.01);

    return PrinterMaintenanceSummary(
      horasTrabalhadas: horas,
      impressoesConcluidas: concluidas,
      horasAteLubrificacao: remLub,
      horasAteRevisaoBico: remBico,
      alertaLubrificacao: alertaLub,
      alertaRevisaoBico: alertaBico,
    );
  }

  @override
  State<FilamentsScreen> createState() => _FilamentsScreenState();
}

class _FilamentsScreenState extends State<FilamentsScreen> with SingleTickerProviderStateMixin {
  final _currencyFormat = NumberFormat.currency(locale: 'pt_BR', symbol: 'R\$');
  late TabController _tabController;
  List<Map<String, dynamic>> _filamentos = [];
  List<Map<String, dynamic>> _insumos = [];
  List<Map<String, dynamic>> _impressoras = [];
  List<Map<String, dynamic>> _producoes = [];
  List<Map<String, dynamic>> _vendas = [];
  String _filtroMaterial = 'Todos';
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(
      length: 3,
      vsync: this,
      initialIndex: widget.initialTabIndex.clamp(0, 2),
    );
    _tabController.addListener(() {
      if (mounted) setState(() {});
    });
    CloudSyncService.dataVersion.addListener(_onCloudSync);
    _carregarDados();
  }

  @override
  void dispose() {
    CloudSyncService.dataVersion.removeListener(_onCloudSync);
    _tabController.dispose();
    super.dispose();
  }

  void _onCloudSync() {
    if (mounted) _carregarDados();
  }

  Future<void> _carregarDados() async {
    setState(() => _isLoading = true);
    final fils = await DbHelper.getAll('filamentos');
    final ins = await DbHelper.getAll('insumos');
    final imps = await DbHelper.getAll('impressoras');
    final prods = await DbHelper.getAll('historico_producao');
    final vendas = await DbHelper.getAll('vendas');
    if (!mounted) return;
    setState(() {
      _filamentos = fils;
      _insumos = ins;
      _impressoras = imps;
      _producoes = prods;
      _vendas = vendas;
      _isLoading = false;
    });
  }

  Widget _buildPurchaseFinanceSection({
    required BuildContext dialogCtx,
    required double valorTotal,
    required DateTime dataCompra,
    required int parcelas,
    required bool lancarNoFinanceiro,
    required bool isEdicao,
    required String categoriaLabel,
    required ValueChanged<DateTime> onDataChanged,
    required ValueChanged<int> onParcelasChanged,
    required ValueChanged<bool> onLancarChanged,
  }) {
    final opcoes = List<int>.from(StockPurchaseFinanceService.parcelasPadrao);
    if (!opcoes.contains(parcelas)) {
      opcoes.add(parcelas);
      opcoes.sort();
    }
    final previews = StockPurchaseFinanceService.buildInstallments(
      valorTotal: valorTotal,
      dataCompra: dataCompra,
      parcelas: parcelas,
    );
    final pagasCount = previews.where((p) => p.isPaga).length;
    final futurasCount = previews.where((p) => p.isFutura).length;
    final valorParcela = parcelas > 0 ? (valorTotal / parcelas) : valorTotal;

    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Material(
        color: dialogCtx.appSurfaceAlt,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: dialogCtx.appBorder),
        ),
        clipBehavior: Clip.antiAlias,
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
          Row(
            children: [
              Icon(Icons.credit_card_rounded, size: 16, color: dialogCtx.appPrimary),
              const SizedBox(width: 6),
              const Expanded(
                child: Text(
                  'Pagamento & Lançamento no Financeiro',
                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                flex: 5,
                child: OutlinedButton.icon(
                  key: const Key('btn_data_compra_estoque'),
                  onPressed: () async {
                    final picked = await showDatePicker(
                      context: dialogCtx,
                      initialDate: dataCompra,
                      firstDate: DateTime(2020),
                      lastDate: DateTime.now().add(const Duration(days: 365)),
                    );
                    if (picked != null) {
                      onDataChanged(DateTime(picked.year, picked.month, picked.day, 12));
                    }
                  },
                  icon: const Icon(Icons.calendar_today_rounded, size: 14),
                  label: Text(
                    DateFormat('dd/MM/yyyy').format(dataCompra),
                    style: const TextStyle(fontSize: 12),
                  ),
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                flex: 6,
                child: DropdownButtonFormField<int>(
                  key: const Key('dropdown_parcelas_estoque'),
                  value: parcelas,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Parcelas',
                    isDense: true,
                    contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                  ),
                  items: opcoes
                      .map(
                        (n) => DropdownMenuItem<int>(
                          value: n,
                          child: Text(
                            n == 1 ? 'À vista (1x)' : '${n}x mensal',
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 12.5),
                          ),
                        ),
                      )
                      .toList(),
                  onChanged: (v) {
                    if (v != null) onParcelasChanged(v);
                  },
                ),
              ),
            ],
          ),
          if (valorTotal > 0.009) ...[
            const SizedBox(height: 6),
            Text(
              parcelas == 1
                  ? 'Pagamento único de ${_currencyFormat.format(valorTotal)} em ${DateFormat('dd/MM/yyyy').format(dataCompra)}'
                  : '${parcelas}x de ${_currencyFormat.format(valorParcela)}/mês • $pagasCount paga(s) até hoje, $futurasCount futura(s) em A Pagar',
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: dialogCtx.appPrimary,
              ),
            ),
          ],
          CheckboxListTile(
            key: const Key('chk_lancar_compra_financeiro'),
            contentPadding: EdgeInsets.zero,
            dense: true,
            controlAffinity: ListTileControlAffinity.leading,
            value: lancarNoFinanceiro,
            activeColor: AppColors.primary,
            title: Text(
              isEdicao
                  ? 'Atualizar lançamento em Financeiro ($categoriaLabel)'
                  : 'Lançar compra em Financeiro ($categoriaLabel)',
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
            ),
            subtitle: Text(
              isEdicao
                  ? 'Recria as parcelas sem duplicar no Caixa.'
                  : 'Desmarque se for estoque antigo já contabilizado.',
              style: TextStyle(fontSize: 11, color: dialogCtx.appTextSecondary),
            ),
            onChanged: (v) => onLancarChanged(v ?? false),
          ),
        ],
      ),
        ),
      ),
    );
  }

  // ==========================================
  // MODAL CADASTRO: FILAMENTO
  // ==========================================
  Future<void> _adicionarNovoFilamento() async {
    final marcaCtrl = TextEditingController(text: 'Bambu Lab');
    final matCtrl = TextEditingController(text: 'PLA Basic');
    final corCtrl = TextEditingController(text: 'Preto');
    final pesoInicialCtrl = TextEditingController(text: '1000');
    final precoCtrl = TextEditingController(text: '120.00');
    final codigoBarrasCtrl = TextEditingController();
    String selectedCorHex = '#111827';
    String lastAutoCorNome = 'Preto';
    Uint8List? fotoBytes;
    DateTime dataCompra = DateTime.now();
    int parcelas = 1;
    bool lancarNoFinanceiro = true;

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDlgState) {
          final precoPreview = NumberParser.parseDouble(precoCtrl.text, 0.0).clamp(0.0, 9999999.0);
          return AlertDialog(
            title: const Text('Cadastrar Novo Carretel'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextFormField(controller: marcaCtrl, decoration: const InputDecoration(labelText: 'Marca')),
                  const SizedBox(height: 8),
                  TextFormField(controller: matCtrl, decoration: const InputDecoration(labelText: 'Material (PLA, PETG, TPU...)')),
                  const SizedBox(height: 8),
                  TextFormField(controller: corCtrl, decoration: const InputDecoration(labelText: 'Nome da Cor')),
                  const SizedBox(height: 10),
                  FilamentColorField(
                    selectedHex: selectedCorHex,
                    onColorChanged: (hex) => setDlgState(() => selectedCorHex = hex),
                    onSuggestedName: (suggested) {
                      final current = corCtrl.text.trim();
                      if (current.isEmpty || current == lastAutoCorNome) {
                        corCtrl.text = suggested;
                        lastAutoCorNome = suggested;
                      }
                    },
                  ),
                  const SizedBox(height: 8),
                  TextFormField(
                    controller: pesoInicialCtrl,
                    decoration: const InputDecoration(labelText: 'Peso Inicial (g)'),
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  ),
                  const SizedBox(height: 8),
                  TextFormField(
                    controller: precoCtrl,
                    decoration: const InputDecoration(labelText: 'Preço Pago (R\$)'),
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    onChanged: (_) => setDlgState(() {}),
                  ),
                  const SizedBox(height: 8),
                  TextFormField(
                    controller: codigoBarrasCtrl,
                    decoration: InputDecoration(
                      labelText: 'Código de Barras / EAN (Opcional)',
                      suffixIcon: IconButton(
                        tooltip: 'Bipar código',
                        icon: const Icon(Icons.qr_code_scanner_rounded),
                        onPressed: () async {
                          final code = await showBarcodeScannerModal(ctx);
                          if (code != null && code.isNotEmpty) {
                            codigoBarrasCtrl.text = code;
                          }
                        },
                      ),
                    ),
                  ),
                  _buildPurchaseFinanceSection(
                    dialogCtx: context,
                    valorTotal: precoPreview,
                    dataCompra: dataCompra,
                    parcelas: parcelas,
                    lancarNoFinanceiro: lancarNoFinanceiro,
                    isEdicao: false,
                    categoriaLabel: 'Filamentos',
                    onDataChanged: (d) => setDlgState(() => dataCompra = d),
                    onParcelasChanged: (p) => setDlgState(() => parcelas = p),
                    onLancarChanged: (v) => setDlgState(() => lancarNoFinanceiro = v),
                  ),
                  const SizedBox(height: 12),
                  ProjectPhotoPickerCard(
                    key: const Key('picker_foto_filamento'),
                    imageBytes: fotoBytes,
                    compact: true,
                    title: 'Foto da Cor / Filamento (Opcional)',
                    subtitle: 'Aparece no Catálogo de Cores (.PDF) enviado aos clientes.',
                    onChanged: (bytes) => setDlgState(() => fotoBytes = bytes),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
              ElevatedButton(
                onPressed: () async {
                  final rawPeso = FilamentsScreen.parseGramasSeguro(pesoInicialCtrl.text, 1000.0);
                  final peso = rawPeso >= 1.0 ? rawPeso : 1.0;
                  final rawPreco = NumberParser.parseDouble(precoCtrl.text, 100.0);
                  final preco = rawPreco >= 0.0 ? rawPreco : 0.0;
                  final newId = DbHelper.generateId();
                  final marca = marcaCtrl.text.trim();
                  final mat = matCtrl.text.trim();
                  final cor = corCtrl.text.trim();

                  await DbHelper.insert('filamentos', {
                    'id': newId,
                    'marca': marca,
                    'material': mat,
                    'corNome': cor,
                    'corHex': selectedCorHex,
                    'pesoInicialGramas': peso,
                    'pesoAtualGramas': peso,
                    'precoPago': preco,
                    'codigoBarrasEan': codigoBarrasCtrl.text.trim(),
                    'alertaEstoqueMinimoGramas': 150.0,
                    'fotoBase64': ImagePasteService.encodeBase64IfValid(fotoBytes) ?? '',
                    'dataCompra': dataCompra.toIso8601String(),
                    'parcelas': parcelas,
                  });
                  if (lancarNoFinanceiro && preco > 0.009) {
                    await StockPurchaseFinanceService.registrarCompraNoFinanceiro(
                      itemTipo: 'FILAMENTO',
                      itemId: newId,
                      tituloItem: '$marca $cor ($mat)'.trim(),
                      valorTotal: preco,
                      dataCompra: dataCompra,
                      parcelas: parcelas,
                    );
                  }
                  CloudSyncService.dataVersion.value++;
                  if (!ctx.mounted) return;
                  Navigator.pop(ctx);
                  await _carregarDados();
                },
                child: const Text('Salvar Carretel'),
              ),
            ],
          );
        },
      ),
    );
  }

  // ==========================================
  // MODAL CADASTRO: INSUMO
  // ==========================================
  Future<void> _adicionarNovoInsumo() async {
    final nomeCtrl = TextEditingController(text: 'Argola de Chaveiro 25mm');
    String categoria = 'ACESSORIO';
    final qtdCtrl = TextEditingController(text: '100');
    final precoCtrl = TextEditingController(text: '25.00');
    final codigoBarrasCtrl = TextEditingController();
    final precoVendaCtrl = TextEditingController();
    DateTime dataCompra = DateTime.now();
    int parcelas = 1;
    bool lancarNoFinanceiro = true;

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDlgState) {
          final qtdAtualCalc = NumberParser.parseInt(qtdCtrl.text, 1).clamp(1, 999999);
          final precoCalc = NumberParser.parseDouble(precoCtrl.text, 0.0).clamp(0.0, 9999999.0);
          final custoMinUnit = double.parse((precoCalc / qtdAtualCalc).toStringAsFixed(2));
          final rawVendaTxt = precoVendaCtrl.text.trim();
          final vendaDigitada = rawVendaTxt.isNotEmpty ? NumberParser.parseDouble(rawVendaTxt, -1.0) : null;
          final vendaAbaixoCusto = categoria == 'ACESSORIO' &&
              vendaDigitada != null &&
              vendaDigitada + 0.0001 < custoMinUnit;

          return AlertDialog(
            title: const Text('Cadastrar Insumo / Embalagem'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextFormField(controller: nomeCtrl, decoration: const InputDecoration(labelText: 'Nome do Insumo')),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String>(
                    value: categoria,
                    decoration: const InputDecoration(labelText: 'Categoria'),
                    items: const [
                      DropdownMenuItem(value: 'ACESSORIO', child: Text('Acessório (Ímã, argola, parafuso...)')),
                      DropdownMenuItem(value: 'EMBALAGEM', child: Text('Embalagem (Caixa, saco bolha, fita...)')),
                    ],
                    onChanged: (val) => setDlgState(() => categoria = val ?? 'ACESSORIO'),
                  ),
                  const SizedBox(height: 10),
                  TextFormField(
                    controller: qtdCtrl,
                    decoration: const InputDecoration(labelText: 'Quantidade Comprada'),
                    keyboardType: TextInputType.number,
                    onChanged: (_) => setDlgState(() {}),
                  ),
                  const SizedBox(height: 10),
                  TextFormField(
                    controller: precoCtrl,
                    decoration: const InputDecoration(labelText: 'Preço Total Pago (R\$)'),
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    onChanged: (_) => setDlgState(() {}),
                  ),
                  const SizedBox(height: 10),
                  TextFormField(
                    controller: codigoBarrasCtrl,
                    decoration: InputDecoration(
                      labelText: 'Código de Barras / EAN (Opcional)',
                      suffixIcon: IconButton(
                        tooltip: 'Bipar código',
                        icon: const Icon(Icons.qr_code_scanner_rounded),
                        onPressed: () async {
                          final code = await showBarcodeScannerModal(ctx);
                          if (code != null && code.isNotEmpty) {
                            codigoBarrasCtrl.text = code;
                          }
                        },
                      ),
                    ),
                  ),
                  if (categoria == 'ACESSORIO') ...[
                    const SizedBox(height: 10),
                    TextFormField(
                      key: const Key('input_insumo_preco_venda_avulso'),
                      controller: precoVendaCtrl,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: InputDecoration(
                        labelText: 'Preço de Venda Avulso no Catálogo (R\$)',
                        prefixText: 'R\$ ',
                        hintText: custoMinUnit.toStringAsFixed(2),
                        helperText: 'Entra no Catálogo (Insumos) • Mínimo (custo): ${_currencyFormat.format(custoMinUnit)}',
                        helperMaxLines: 2,
                        errorText: vendaAbaixoCusto
                            ? 'Valor mínimo permitido: ${_currencyFormat.format(custoMinUnit)} (custo)'
                            : null,
                      ),
                      onChanged: (_) => setDlgState(() {}),
                    ),
                  ],
                  _buildPurchaseFinanceSection(
                    dialogCtx: context,
                    valorTotal: precoCalc,
                    dataCompra: dataCompra,
                    parcelas: parcelas,
                    lancarNoFinanceiro: lancarNoFinanceiro,
                    isEdicao: false,
                    categoriaLabel: 'Insumos',
                    onDataChanged: (d) => setDlgState(() => dataCompra = d),
                    onParcelasChanged: (p) => setDlgState(() => parcelas = p),
                    onLancarChanged: (v) => setDlgState(() => lancarNoFinanceiro = v),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
              ElevatedButton(
                onPressed: vendaAbaixoCusto
                    ? null
                    : () async {
                        final qtd = NumberParser.parseInt(qtdCtrl.text, 50);
                        final preco = NumberParser.parseDouble(precoCtrl.text, 20.0);
                        final newId = DbHelper.generateId();
                        final nomeIns = nomeCtrl.text.trim();
                        final payload = <String, dynamic>{
                          'id': newId,
                          'nome': nomeIns,
                          'categoria': categoria,
                          'quantidadeComprada': qtd,
                          'quantidadeAtual': qtd,
                          'precoPacotePago': preco,
                          'codigoBarrasEan': codigoBarrasCtrl.text.trim(),
                          'dataCompra': dataCompra.toIso8601String(),
                          'parcelas': parcelas,
                        };
                        if (categoria == 'ACESSORIO' && precoVendaCtrl.text.trim().isNotEmpty) {
                          final rawP = NumberParser.parseDouble(precoVendaCtrl.text, 0.0);
                          payload['precoVendaAvulso'] = InsumoCatalogService.clampSellingPrice(rawP, payload);
                        }
                        await DbHelper.insert('insumos', payload);
                        if (lancarNoFinanceiro && preco > 0.009) {
                          await StockPurchaseFinanceService.registrarCompraNoFinanceiro(
                            itemTipo: 'INSUMO',
                            itemId: newId,
                            tituloItem: '$nomeIns ($qtd un)',
                            valorTotal: preco,
                            dataCompra: dataCompra,
                            parcelas: parcelas,
                          );
                        }
                        CloudSyncService.dataVersion.value++;
                        if (!ctx.mounted) return;
                        Navigator.pop(ctx);
                        await _carregarDados();
                      },
                child: const Text('Salvar Insumo'),
              ),
            ],
          );
        },
      ),
    );
  }

  // ==========================================
  // MODAL EDIÇÃO: FILAMENTO
  // ==========================================
  Future<void> _editarFilamento(Map<String, dynamic> filamento) async {
    final marcaCtrl = TextEditingController(text: (filamento['marca'] ?? '').toString());
    final matCtrl = TextEditingController(text: (filamento['material'] ?? '').toString());
    final corCtrl = TextEditingController(text: (filamento['corNome'] ?? '').toString());
    final pesoInicialCtrl = TextEditingController(
      text: ((filamento['pesoInicialGramas'] as num?)?.toDouble() ?? 1000.0).toStringAsFixed(0),
    );
    final pesoAtualCtrl = TextEditingController(
      text: ((filamento['pesoAtualGramas'] as num?)?.toDouble() ?? 1000.0).toStringAsFixed(2),
    );
    final precoCtrl = TextEditingController(
      text: ((filamento['precoPago'] as num?)?.toDouble() ?? 100.0).toStringAsFixed(2),
    );
    final alertaCtrl = TextEditingController(
      text: ((filamento['alertaEstoqueMinimoGramas'] as num?)?.toDouble() ?? 150.0).toStringAsFixed(0),
    );
    final codigoBarrasCtrl = TextEditingController(
      text: (filamento['codigoBarrasEan'] ?? '').toString(),
    );
    String selectedCorHex = FilamentColorUtils.toHex(
      FilamentColorUtils.parseHex(filamento['corHex']?.toString()),
    );
    Uint8List? fotoBytes = ImagePasteService.decodeBase64Safe(filamento['fotoBase64']);
    DateTime dataCompra = DateTime.tryParse((filamento['dataCompra'] ?? '').toString()) ?? DateTime.now();
    int parcelas = ((filamento['parcelas'] as num?)?.toInt() ?? 1).clamp(1, 60);
    bool lancarNoFinanceiro = false;

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDlgState) {
          final precoPreview = NumberParser.parseDouble(precoCtrl.text, 0.0).clamp(0.0, 9999999.0);
          return AlertDialog(
            title: const Text('Editar Filamento'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextFormField(controller: marcaCtrl, decoration: const InputDecoration(labelText: 'Marca')),
                  const SizedBox(height: 8),
                  TextFormField(controller: matCtrl, decoration: const InputDecoration(labelText: 'Material (PLA, PETG, TPU...)')),
                  const SizedBox(height: 8),
                  TextFormField(controller: corCtrl, decoration: const InputDecoration(labelText: 'Nome da Cor')),
                  const SizedBox(height: 10),
                  FilamentColorField(
                    selectedHex: selectedCorHex,
                    onColorChanged: (hex) => setDlgState(() => selectedCorHex = hex),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: TextFormField(
                          controller: pesoInicialCtrl,
                          decoration: const InputDecoration(labelText: 'Peso Inicial (g)'),
                          keyboardType: TextInputType.number,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextFormField(
                          controller: pesoAtualCtrl,
                          decoration: const InputDecoration(labelText: 'Saldo Atual (g)'),
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: TextFormField(
                          controller: precoCtrl,
                          decoration: const InputDecoration(labelText: 'Preço Pago (R\$)'),
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          onChanged: (_) => setDlgState(() {}),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextFormField(
                          controller: alertaCtrl,
                          decoration: const InputDecoration(labelText: 'Alerta Mín. (g)'),
                          keyboardType: TextInputType.number,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  TextFormField(
                    controller: codigoBarrasCtrl,
                    decoration: InputDecoration(
                      labelText: 'Código de Barras / EAN (Opcional)',
                      suffixIcon: IconButton(
                        tooltip: 'Bipar código',
                        icon: const Icon(Icons.qr_code_scanner_rounded),
                        onPressed: () async {
                          final code = await showBarcodeScannerModal(ctx);
                          if (code != null && code.isNotEmpty) {
                            codigoBarrasCtrl.text = code;
                          }
                        },
                      ),
                    ),
                  ),
                  _buildPurchaseFinanceSection(
                    dialogCtx: context,
                    valorTotal: precoPreview,
                    dataCompra: dataCompra,
                    parcelas: parcelas,
                    lancarNoFinanceiro: lancarNoFinanceiro,
                    isEdicao: true,
                    categoriaLabel: 'Filamentos',
                    onDataChanged: (d) => setDlgState(() {
                      dataCompra = d;
                      lancarNoFinanceiro = true;
                    }),
                    onParcelasChanged: (p) => setDlgState(() {
                      parcelas = p;
                      lancarNoFinanceiro = true;
                    }),
                    onLancarChanged: (v) => setDlgState(() => lancarNoFinanceiro = v),
                  ),
                  const SizedBox(height: 12),
                  ProjectPhotoPickerCard(
                    key: const Key('picker_foto_filamento'),
                    imageBytes: fotoBytes,
                    compact: true,
                    title: 'Foto da Cor / Filamento (Opcional)',
                    subtitle: 'Aparece no card e no Catálogo de Cores (.PDF) para clientes.',
                    onChanged: (bytes) => setDlgState(() => fotoBytes = bytes),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
              ElevatedButton(
                onPressed: () async {
                  final rawPesoInicial = FilamentsScreen.parseGramasSeguro(pesoInicialCtrl.text, 1000.0);
                  final rawPesoAtual = FilamentsScreen.parseGramasSeguro(pesoAtualCtrl.text, 0.0);
                  final rawPreco = NumberParser.parseDouble(precoCtrl.text, 100.0);
                  final rawAlerta = FilamentsScreen.parseGramasSeguro(alertaCtrl.text, 150.0);
                  final precoFinal = rawPreco >= 0.0 ? rawPreco : 0.0;

                  final updated = Map<String, dynamic>.from(filamento);
                  updated['marca'] = marcaCtrl.text.trim();
                  updated['material'] = matCtrl.text.trim();
                  updated['corNome'] = corCtrl.text.trim();
                  updated['corHex'] = selectedCorHex;
                  updated['pesoInicialGramas'] = rawPesoInicial >= 1.0 ? rawPesoInicial : 1.0;
                  updated['pesoAtualGramas'] = rawPesoAtual >= 0.0 ? rawPesoAtual : 0.0;
                  updated['precoPago'] = precoFinal;
                  updated['alertaEstoqueMinimoGramas'] = rawAlerta >= 0.0 ? rawAlerta : 0.0;
                  updated['codigoBarrasEan'] = codigoBarrasCtrl.text.trim();
                  updated['fotoBase64'] = ImagePasteService.encodeBase64IfValid(fotoBytes) ?? '';
                  updated['dataCompra'] = dataCompra.toIso8601String();
                  updated['parcelas'] = parcelas;

                  await DbHelper.update('filamentos', updated, filamento['id']);
                  if (lancarNoFinanceiro && precoFinal > 0.009) {
                    await StockPurchaseFinanceService.registrarCompraNoFinanceiro(
                      itemTipo: 'FILAMENTO',
                      itemId: filamento['id'].toString(),
                      tituloItem: '${updated['marca']} ${updated['corNome']} (${updated['material']})'.trim(),
                      valorTotal: precoFinal,
                      dataCompra: dataCompra,
                      parcelas: parcelas,
                    );
                  }
                  CloudSyncService.dataVersion.value++;
                  if (!ctx.mounted) return;
                  Navigator.pop(ctx);
                  await _carregarDados();
                },
                child: const Text('Salvar Alterações'),
              ),
            ],
          );
        },
      ),
    );
  }

  // ==========================================
  // MODAL EDIÇÃO: INSUMO
  // ==========================================
  Future<void> _editarInsumo(Map<String, dynamic> insumo) async {
    final nomeCtrl = TextEditingController(text: (insumo['nome'] ?? '').toString());
    String categoria = (insumo['categoria'] ?? 'ACESSORIO').toString();
    if (categoria != 'ACESSORIO' && categoria != 'EMBALAGEM') {
      categoria = 'ACESSORIO';
    }
    final qtdCompCtrl = TextEditingController(
      text: ((insumo['quantidadeComprada'] as num?)?.toInt() ?? 1).toString(),
    );
    final qtdAtualCtrl = TextEditingController(
      text: ((insumo['quantidadeAtual'] as num?)?.toInt() ?? 0).toString(),
    );
    final precoCtrl = TextEditingController(
      text: ((insumo['precoPacotePago'] as num?)?.toDouble() ?? 0.0).toStringAsFixed(2),
    );
    final codigoBarrasCtrl = TextEditingController(
      text: (insumo['codigoBarrasEan'] ?? '').toString(),
    );
    final savedAvulso = InsumoCatalogService.savedSellingPrice(insumo);
    final precoVendaCtrl = TextEditingController(
      text: savedAvulso != null ? savedAvulso.toStringAsFixed(2) : '',
    );
    DateTime dataCompra = DateTime.tryParse((insumo['dataCompra'] ?? '').toString()) ?? DateTime.now();
    int parcelas = ((insumo['parcelas'] as num?)?.toInt() ?? 1).clamp(1, 60);
    bool lancarNoFinanceiro = false;

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDlgState) {
          final qtdCompCalc = NumberParser.parseInt(qtdCompCtrl.text, 1).clamp(1, 999999);
          final precoCalc = NumberParser.parseDouble(precoCtrl.text, 0.0).clamp(0.0, 9999999.0);
          final custoMinUnit = double.parse((precoCalc / qtdCompCalc).toStringAsFixed(2));
          final rawVendaTxt = precoVendaCtrl.text.trim();
          final vendaDigitada = rawVendaTxt.isNotEmpty ? NumberParser.parseDouble(rawVendaTxt, -1.0) : null;
          final vendaAbaixoCusto = categoria == 'ACESSORIO' &&
              vendaDigitada != null &&
              vendaDigitada + 0.0001 < custoMinUnit;

          return AlertDialog(
            title: const Text('Editar Insumo / Embalagem'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextFormField(controller: nomeCtrl, decoration: const InputDecoration(labelText: 'Nome do Insumo')),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String>(
                    value: categoria,
                    decoration: const InputDecoration(labelText: 'Categoria'),
                    items: const [
                      DropdownMenuItem(value: 'ACESSORIO', child: Text('Acessório (Ímã, argola, parafuso...)')),
                      DropdownMenuItem(value: 'EMBALAGEM', child: Text('Embalagem (Caixa, saco bolha, fita...)')),
                    ],
                    onChanged: (val) => setDlgState(() => categoria = val ?? 'ACESSORIO'),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextFormField(
                          controller: qtdCompCtrl,
                          decoration: const InputDecoration(labelText: 'Qtd. Comprada'),
                          keyboardType: TextInputType.number,
                          onChanged: (_) => setDlgState(() {}),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextFormField(
                          controller: qtdAtualCtrl,
                          decoration: const InputDecoration(labelText: 'Saldo Atual'),
                          keyboardType: TextInputType.number,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  TextFormField(
                    controller: precoCtrl,
                    decoration: const InputDecoration(labelText: 'Preço Total Pago (R\$)'),
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    onChanged: (_) => setDlgState(() {}),
                  ),
                  const SizedBox(height: 10),
                  TextFormField(
                    controller: codigoBarrasCtrl,
                    decoration: InputDecoration(
                      labelText: 'Código de Barras / EAN (Opcional)',
                      suffixIcon: IconButton(
                        tooltip: 'Bipar código',
                        icon: const Icon(Icons.qr_code_scanner_rounded),
                        onPressed: () async {
                          final code = await showBarcodeScannerModal(ctx);
                          if (code != null && code.isNotEmpty) {
                            codigoBarrasCtrl.text = code;
                          }
                        },
                      ),
                    ),
                  ),
                  if (categoria == 'ACESSORIO') ...[
                    const SizedBox(height: 10),
                    TextFormField(
                      key: const Key('input_editar_insumo_preco_venda_avulso'),
                      controller: precoVendaCtrl,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: InputDecoration(
                        labelText: 'Preço de Venda Avulso no Catálogo (R\$)',
                        prefixText: 'R\$ ',
                        hintText: custoMinUnit.toStringAsFixed(2),
                        helperText: 'Mínimo permitido (custo): ${_currencyFormat.format(custoMinUnit)}',
                        errorText: vendaAbaixoCusto
                            ? 'Não pode ficar abaixo do custo (${_currencyFormat.format(custoMinUnit)})'
                            : null,
                      ),
                      onChanged: (_) => setDlgState(() {}),
                    ),
                  ],
                  _buildPurchaseFinanceSection(
                    dialogCtx: context,
                    valorTotal: precoCalc,
                    dataCompra: dataCompra,
                    parcelas: parcelas,
                    lancarNoFinanceiro: lancarNoFinanceiro,
                    isEdicao: true,
                    categoriaLabel: 'Insumos',
                    onDataChanged: (d) => setDlgState(() {
                      dataCompra = d;
                      lancarNoFinanceiro = true;
                    }),
                    onParcelasChanged: (p) => setDlgState(() {
                      parcelas = p;
                      lancarNoFinanceiro = true;
                    }),
                    onLancarChanged: (v) => setDlgState(() => lancarNoFinanceiro = v),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
              ElevatedButton(
                onPressed: vendaAbaixoCusto
                    ? null
                    : () async {
                        final precoFinal = NumberParser.parseDouble(precoCtrl.text, 0.0).clamp(0.0, 9999999.0);
                        final updated = Map<String, dynamic>.from(insumo);
                        updated['nome'] = nomeCtrl.text.trim();
                        updated['categoria'] = categoria;
                        updated['quantidadeComprada'] = NumberParser.parseInt(qtdCompCtrl.text, 1);
                        updated['quantidadeAtual'] = NumberParser.parseInt(qtdAtualCtrl.text, 0);
                        updated['precoPacotePago'] = precoFinal;
                        updated['codigoBarrasEan'] = codigoBarrasCtrl.text.trim();
                        updated['dataCompra'] = dataCompra.toIso8601String();
                        updated['parcelas'] = parcelas;
                        if (categoria == 'ACESSORIO') {
                          if (precoVendaCtrl.text.trim().isNotEmpty) {
                            final rawP = NumberParser.parseDouble(precoVendaCtrl.text, 0.0);
                            updated['precoVendaAvulso'] =
                                InsumoCatalogService.clampSellingPrice(rawP, updated);
                          } else {
                            updated['precoVendaAvulso'] = null;
                          }
                        } else {
                          updated['precoVendaAvulso'] = null;
                        }

                        await DbHelper.update('insumos', updated, insumo['id']);
                        if (lancarNoFinanceiro && precoFinal > 0.009) {
                          await StockPurchaseFinanceService.registrarCompraNoFinanceiro(
                            itemTipo: 'INSUMO',
                            itemId: insumo['id'].toString(),
                            tituloItem: '${updated['nome']} (${updated['quantidadeComprada']} un)',
                            valorTotal: precoFinal,
                            dataCompra: dataCompra,
                            parcelas: parcelas,
                          );
                        }
                        CloudSyncService.dataVersion.value++;
                        if (!ctx.mounted) return;
                        Navigator.pop(ctx);
                        await _carregarDados();
                      },
                child: const Text('Salvar Alterações'),
              ),
            ],
          );
        },
      ),
    );
  }

  // ==========================================
  // MODAL REGISTRAR AVARIA: INSUMO (QUEBRA / PERDA)
  // ==========================================
  Future<void> _registrarAvariaInsumo(Map<String, dynamic> insumo) async {
    final nome = (insumo['nome'] ?? 'Insumo').toString();
    final qtdAtual = (insumo['quantidadeAtual'] as num?)?.toInt() ?? 0;
    final custoUnit = InsumoCatalogService.unitCost(insumo);

    if (qtdAtual <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('"$nome" está sem saldo em estoque para registrar avaria.'),
          backgroundColor: AppColors.warningDark,
        ),
      );
      return;
    }

    final qtdCtrl = TextEditingController(text: '1');
    final obsCtrl = TextEditingController();
    String motivo = 'Quebra / Defeito';

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDlgState) {
          final qtd = NumberParser.parseInt(qtdCtrl.text, 0);
          final excedeSaldo = qtd > qtdAtual;
          final invalido = qtd <= 0 || excedeSaldo;
          final custoPerda = qtd > 0 ? double.parse((qtd * custoUnit).toStringAsFixed(2)) : 0.0;

          return AlertDialog(
            key: Key('dialog_avaria_insumo_${insumo['id']}'),
            title: const Row(
              children: [
                Icon(Icons.warning_amber_rounded, color: AppColors.danger),
                SizedBox(width: 8),
                Expanded(child: Text('Baixa por Avaria / Quebra')),
              ],
            ),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(nome, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                  const SizedBox(height: 4),
                  Text(
                    'Saldo atual: $qtdAtual un • Custo unitário: ${_currencyFormat.format(custoUnit)}',
                    style: TextStyle(color: context.appTextSecondary, fontSize: 12.5),
                  ),
                  const SizedBox(height: 14),
                  TextFormField(
                    key: const Key('input_avaria_insumo_qtd'),
                    controller: qtdCtrl,
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(
                      labelText: 'Quantidade perdida / quebrada (un)',
                      errorText: excedeSaldo
                          ? 'Máximo disponível: $qtdAtual un'
                          : (qtd <= 0 ? 'Informe uma quantidade válida' : null),
                    ),
                    onChanged: (_) => setDlgState(() {}),
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String>(
                    value: motivo,
                    decoration: const InputDecoration(labelText: 'Motivo da Avaria'),
                    items: const [
                      DropdownMenuItem(value: 'Quebra / Defeito', child: Text('Quebra / Defeito')),
                      DropdownMenuItem(value: 'Perda / Extravio', child: Text('Perda / Extravio')),
                      DropdownMenuItem(value: 'Oxidação / Umidade', child: Text('Oxidação / Umidade')),
                      DropdownMenuItem(value: 'Embalagem rasgada', child: Text('Embalagem rasgada')),
                      DropdownMenuItem(value: 'Outro', child: Text('Outro')),
                    ],
                    onChanged: (v) => setDlgState(() => motivo = v ?? 'Quebra / Defeito'),
                  ),
                  const SizedBox(height: 10),
                  TextFormField(
                    controller: obsCtrl,
                    decoration: const InputDecoration(labelText: 'Observação (Opcional)'),
                  ),
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: context.appTint(AppColors.danger, lightAlpha: 0.09, darkAlpha: 0.16),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: context.appTintBorder(AppColors.danger)),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text(
                          'Custo da perda:',
                          style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5),
                        ),
                        Text(
                          _currencyFormat.format(custoPerda),
                          style: tabularStyle(
                            const TextStyle(
                              fontWeight: FontWeight.w800,
                              color: AppColors.danger,
                              fontSize: 14,
                            ),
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
              ElevatedButton.icon(
                key: const Key('btn_confirmar_avaria_insumo'),
                onPressed: invalido
                    ? null
                    : () async {
                        await DbHelper.registrarAvaria(
                          tipoItem: 'INSUMO',
                          itemId: insumo['id'].toString(),
                          itemNome: nome,
                          quantidadePerdida: qtd.toDouble(),
                          unidade: 'un',
                          custoEstimadoPerda: custoPerda,
                          motivo: motivo,
                          observacoes: obsCtrl.text.trim(),
                        );
                        CloudSyncService.dataVersion.value++;
                        if (!ctx.mounted) return;
                        Navigator.pop(ctx);
                        await _carregarDados();
                        if (mounted) {
                          ScaffoldMessenger.of(this.context).showSnackBar(
                            SnackBar(
                              content: Text('Avaria registrada: -$qtd un de "$nome" (${_currencyFormat.format(custoPerda)}).'),
                              backgroundColor: AppColors.dangerDark,
                            ),
                          );
                        }
                      },
                icon: const Icon(Icons.warning_amber_rounded, size: 18),
                label: const Text('Confirmar Avaria'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.dangerDark,
                  foregroundColor: Colors.white,
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  // ==========================================
  // MODAL DAR BAIXA MANUAL: INSUMO (VENDA AVULSA / USO)
  // ==========================================
  Future<void> _darBaixaManualInsumo(Map<String, dynamic> insumo) async {
    final nome = (insumo['nome'] ?? 'Insumo').toString();
    final qtdAtual = (insumo['quantidadeAtual'] as num?)?.toInt() ?? 0;
    final qtdComp = (insumo['quantidadeComprada'] as num?)?.toInt() ?? 1;
    final precoPacote = (insumo['precoPacotePago'] as num?)?.toDouble() ?? 0.0;
    final custoUnit = qtdComp > 0 ? (precoPacote / qtdComp) : 0.0;

    if (qtdAtual <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('"$nome" está sem saldo em estoque para dar baixa.'),
          backgroundColor: const Color(0xFFD97706),
        ),
      );
      return;
    }

    final qtdCtrl = TextEditingController(text: '1');
    final valorVendaCtrl = TextEditingController(text: custoUnit.toStringAsFixed(2));
    final obsCtrl = TextEditingController(text: 'Venda avulsa');
    bool registrarNoCaixa = false;

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDlgState) {
          final qtdInformada = NumberParser.parseInt(qtdCtrl.text, 0);
          final excedeSaldo = qtdInformada > qtdAtual;
          final invalido = qtdInformada <= 0 || excedeSaldo;
          final custoTotalBaixa = qtdInformada > 0 ? (qtdInformada * custoUnit) : 0.0;

          return AlertDialog(
            title: const Row(
              children: [
                Icon(Icons.remove_circle_outline_rounded, color: Color(0xFF4F46E5)),
                SizedBox(width: 8),
                Expanded(child: Text('Dar Baixa no Insumo')),
              ],
            ),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(nome, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                  const SizedBox(height: 4),
                  Text(
                    'Saldo atual: $qtdAtual un • Custo unitário: ${_currencyFormat.format(custoUnit)}',
                    style: const TextStyle(color: Colors.grey, fontSize: 13),
                  ),
                  const SizedBox(height: 14),
                  TextFormField(
                    controller: qtdCtrl,
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(
                      labelText: 'Quantidade para dar baixa (un)',
                      border: const OutlineInputBorder(),
                      errorText: excedeSaldo
                          ? 'Máximo disponível: $qtdAtual un'
                          : (qtdInformada <= 0 ? 'Informe uma quantidade válida' : null),
                    ),
                    onChanged: (val) {
                      final q = NumberParser.parseInt(val, 0);
                      if (!registrarNoCaixa && q > 0) {
                        valorVendaCtrl.text = (q * custoUnit).toStringAsFixed(2);
                      }
                      setDlgState(() {});
                    },
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Custo dos itens baixados: ${_currencyFormat.format(custoTotalBaixa)}',
                    style: const TextStyle(
                      color: Color(0xFF4F46E5),
                      fontWeight: FontWeight.w600,
                      fontSize: 13,
                    ),
                  ),
                  const SizedBox(height: 10),
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    value: registrarNoCaixa,
                    activeColor: const Color(0xFF4F46E5),
                    title: const Text('Lançar como venda avulsa no Caixa'),
                    subtitle: const Text('Registra entrada financeira no módulo Caixa'),
                    onChanged: (val) {
                      setDlgState(() {
                        registrarNoCaixa = val ?? false;
                        if (registrarNoCaixa && qtdInformada > 0) {
                          valorVendaCtrl.text = (qtdInformada * custoUnit).toStringAsFixed(2);
                        }
                      });
                    },
                  ),
                  if (registrarNoCaixa) ...[
                    const SizedBox(height: 8),
                    TextFormField(
                      controller: valorVendaCtrl,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(
                        labelText: 'Valor total da venda (R\$)',
                        border: OutlineInputBorder(),
                        prefixText: 'R\$ ',
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextFormField(
                      controller: obsCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Observação (Opcional)',
                        border: OutlineInputBorder(),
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
                onPressed: invalido
                    ? null
                    : () async {
                        final valorVenda = registrarNoCaixa
                            ? NumberParser.parseDouble(valorVendaCtrl.text, 0.0)
                            : 0.0;
                        await DbHelper.darBaixaManualInsumo(
                          insumoId: insumo['id'],
                          insumoNome: nome,
                          quantidade: qtdInformada,
                          registrarVendaNoCaixa: registrarNoCaixa,
                          valorVendaTotal: valorVenda,
                          observacoes: obsCtrl.text.trim(),
                        );
                        CloudSyncService.dataVersion.value++;
                        if (!ctx.mounted) return;
                        Navigator.pop(ctx);
                        await _carregarDados();
                        if (mounted) {
                          ScaffoldMessenger.of(this.context).showSnackBar(
                            SnackBar(
                              content: Text(
                                registrarNoCaixa && valorVenda > 0
                                    ? 'Baixa de $qtdInformada un de "$nome" concluída e venda lançada no Caixa!'
                                    : 'Baixa de $qtdInformada un de "$nome" registrada no estoque!',
                              ),
                              backgroundColor: const Color(0xFF10B981),
                            ),
                          );
                        }
                      },
                icon: const Icon(Icons.check_rounded, size: 18),
                label: const Text('Confirmar Baixa'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF4F46E5),
                  foregroundColor: Colors.white,
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  // ==========================================
  // MODAL CADASTRO / EDIÇÃO: IMPRESSORA
  // ==========================================
  Future<void> _adicionarNovaImpressora([Map<String, dynamic>? impressoraExistente]) async {
    final isEdicao = impressoraExistente != null;
    final nomeCtrl = TextEditingController(text: impressoraExistente?['nome'] ?? 'Bambu Lab P1S');
    final potenciaCtrl = TextEditingController(
      text: (impressoraExistente?['potenciaWatts'] ?? 160).toString(),
    );
    final valorAquisicaoCtrl = TextEditingController(
      text: ((impressoraExistente?['valorAquisicao'] as num?)?.toDouble() ?? 3900.0).toStringAsFixed(2),
    );
    final vidaUtilCtrl = TextEditingController(
      text: (impressoraExistente?['vidaUtilHoras'] ?? 4000).toString(),
    );
    final manutencaoCtrl = TextEditingController(
      text: ((impressoraExistente?['custoManutencaoHora'] as num?)?.toDouble() ?? 0.85).toStringAsFixed(2),
    );
    final fornecedorCtrl = TextEditingController(
      text: impressoraExistente?['fornecedorOndeComprou'] ?? 'Loja Oficial',
    );
    final linkCtrl = TextEditingController(
      text: impressoraExistente?['linkCompra'] ?? '',
    );
    final obsCtrl = TextEditingController(
      text: impressoraExistente?['observacoes'] ?? 'Equipada com AMS',
    );
    DateTime dataCompra =
        DateTime.tryParse((impressoraExistente?['dataCompra'] ?? '').toString()) ?? DateTime.now();
    int parcelas = ((impressoraExistente?['parcelas'] as num?)?.toInt() ?? 1).clamp(1, 60);
    bool lancarNoFinanceiro = !isEdicao;

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDlgState) {
          final valorAqPreview = NumberParser.parseDouble(valorAquisicaoCtrl.text, 0.0).clamp(0.0, 9999999.0);
          return AlertDialog(
            title: Text(isEdicao ? 'Editar Impressora 3D' : 'Cadastrar Nova Impressora 3D'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextFormField(
                    controller: nomeCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Modelo / Nome da Impressora',
                      hintText: 'Ex: Bambu Lab A1, Ender 3, K1 Max...',
                      border: OutlineInputBorder(),
                      prefixIcon: Icon(Icons.precision_manufacturing_rounded),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextFormField(
                          controller: potenciaCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Potência Média (W)',
                            hintText: 'Ex: 150',
                            border: OutlineInputBorder(),
                            suffixText: 'W',
                          ),
                          keyboardType: TextInputType.number,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextFormField(
                          controller: valorAquisicaoCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Preço Pago (R\$)',
                            hintText: 'Ex: 2500.00',
                            border: OutlineInputBorder(),
                          ),
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          onChanged: (_) => setDlgState(() {}),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextFormField(
                          controller: vidaUtilCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Vida Útil (Horas)',
                            hintText: 'Ex: 4000',
                            border: OutlineInputBorder(),
                            suffixText: 'h',
                          ),
                          keyboardType: TextInputType.number,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextFormField(
                          controller: manutencaoCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Manutenção/h (R\$)',
                            hintText: 'Ex: 0.80',
                            border: OutlineInputBorder(),
                            prefixText: 'R\$ ',
                          ),
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  TextFormField(
                    controller: fornecedorCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Fornecedor / Onde Comprou',
                      border: OutlineInputBorder(),
                      prefixIcon: Icon(Icons.storefront_outlined),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextFormField(
                    controller: linkCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Link de Compra / Peças (Opcional)',
                      border: OutlineInputBorder(),
                      prefixIcon: Icon(Icons.link_rounded),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextFormField(
                    controller: obsCtrl,
                    maxLines: 2,
                    decoration: const InputDecoration(
                      labelText: 'Observações (AMS, Bico 0.4mm, etc.)',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  _buildPurchaseFinanceSection(
                    dialogCtx: context,
                    valorTotal: valorAqPreview,
                    dataCompra: dataCompra,
                    parcelas: parcelas,
                    lancarNoFinanceiro: lancarNoFinanceiro,
                    isEdicao: isEdicao,
                    categoriaLabel: 'Investimentos',
                    onDataChanged: (d) => setDlgState(() {
                      dataCompra = d;
                      if (isEdicao) lancarNoFinanceiro = true;
                    }),
                    onParcelasChanged: (p) => setDlgState(() {
                      parcelas = p;
                      if (isEdicao) lancarNoFinanceiro = true;
                    }),
                    onLancarChanged: (v) => setDlgState(() => lancarNoFinanceiro = v),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
              ElevatedButton.icon(
                onPressed: () async {
                  final potencia = NumberParser.parseInt(potenciaCtrl.text, 150);
                  final valorAq = NumberParser.parseDouble(valorAquisicaoCtrl.text, 2500.0).clamp(0.0, 9999999.0);
                  final vidaUtil = NumberParser.parseInt(vidaUtilCtrl.text, 3000);
                  final manutencao = NumberParser.parseDouble(manutencaoCtrl.text, 0.80);
                  final itemId = isEdicao
                      ? impressoraExistente['id'].toString()
                      : DbHelper.generateId();
                  final nomeImp = nomeCtrl.text.trim().isEmpty ? 'Impressora 3D' : nomeCtrl.text.trim();

                  final data = {
                    'id': itemId,
                    'nome': nomeImp,
                    'potenciaWatts': potencia,
                    'valorAquisicao': valorAq,
                    'vidaUtilHoras': vidaUtil,
                    'custoManutencaoHora': manutencao,
                    'fornecedorOndeComprou': fornecedorCtrl.text.trim(),
                    'linkCompra': linkCtrl.text.trim(),
                    'observacoes': obsCtrl.text.trim(),
                    'dataCompra': dataCompra.toIso8601String(),
                    'parcelas': parcelas,
                  };

                  if (isEdicao) {
                    await DbHelper.update('impressoras', data, itemId);
                  } else {
                    await DbHelper.insert('impressoras', data);
                  }
                  if (lancarNoFinanceiro && valorAq > 0.009) {
                    await StockPurchaseFinanceService.registrarCompraNoFinanceiro(
                      itemTipo: 'IMPRESSORA',
                      itemId: itemId,
                      tituloItem: nomeImp,
                      valorTotal: valorAq,
                      dataCompra: dataCompra,
                      parcelas: parcelas,
                    );
                  }
                  CloudSyncService.dataVersion.value++;

                  if (!ctx.mounted) return;
                  Navigator.pop(ctx);
                  await _carregarDados();

                  if (mounted) {
                    ScaffoldMessenger.of(this.context).showSnackBar(
                      SnackBar(
                        content: Text(
                          isEdicao
                              ? 'Impressora atualizada com sucesso!'
                              : 'Impressora "${data['nome']}" cadastrada com sucesso!',
                        ),
                        backgroundColor: const Color(0xFF10B981),
                      ),
                    );
                  }
                },
                icon: const Icon(Icons.check_rounded),
                label: Text(isEdicao ? 'Salvar Alterações' : 'Salvar Impressora'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF4F46E5),
                  foregroundColor: Colors.white,
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _excluirImpressora(String id, String nome) async {
    final confirm = await showConfirmDeleteDialog(
      context,
      title: 'Excluir Impressora?',
      message: 'Deseja realmente remover "$nome" do cadastro?',
    );
    if (confirm) {
      await DbHelper.delete('impressoras', id);
      CloudSyncService.dataVersion.value++;
      await _carregarDados();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Impressora "$nome" removida.'), backgroundColor: AppColors.dangerDark),
        );
      }
    }
  }

  Future<void> _abrirFichaCalibracao(Map<String, dynamic> filamento) async {
    final fichaAtual = FilamentCalibrationData.decode(filamento['calibracaoJson']);
    final configList = await DbHelper.getAll('configuracoes_gerais');
    final custoKwh = configList.isNotEmpty
        ? ((configList.first['valorKwh'] as num?)?.toDouble() ?? 0.95)
        : 0.95;
    if (!mounted) return;

    bool calibrado = fichaAtual.calibrado;
    final fatorKCtrl = TextEditingController(
      text: fichaAtual.fatorK != null ? fichaAtual.fatorK!.toStringAsFixed(3) : '',
    );
    final vazaoCtrl = TextEditingController(
      text: fichaAtual.vazaoFlowRatio != null ? fichaAtual.vazaoFlowRatio!.toStringAsFixed(2) : '',
    );
    final tempBicoCtrl = TextEditingController(
      text: fichaAtual.tempBicoC != null ? fichaAtual.tempBicoC.toString() : '',
    );
    final tempMesaCtrl = TextEditingController(
      text: fichaAtual.tempMesaC != null ? fichaAtual.tempMesaC.toString() : '',
    );
    final velVolCtrl = TextEditingController(
      text: fichaAtual.velVolumetricaMax != null ? fichaAtual.velVolumetricaMax!.toStringAsFixed(1) : '',
    );
    final notasCtrl = TextEditingController(text: fichaAtual.retracaoNotas ?? '');
    final testesSelecionados = Set<String>.from(fichaAtual.testesRealizados);

    // Campos de consumo da rodada de calibração
    final gramasTesteCtrl = TextEditingController();
    final tempoTesteCtrl = TextEditingController();
    String? impressoraSelecionadaId =
        _impressoras.isNotEmpty ? _impressoras.first['id']?.toString() : null;
    bool darBaixaCarretel = true;
    bool lancarFinanceiro = true;

    final pesoInicial = (filamento['pesoInicialGramas'] as num?)?.toDouble() ?? 1000.0;
    final precoPago = (filamento['precoPago'] as num?)?.toDouble() ?? 100.0;
    final custoGrama = pesoInicial > 0 ? (precoPago / pesoInicial) : 0.10;

    FilamentCalibrationData montarFicha() {
      double? parseOptDouble(String s) {
        final trimmed = s.trim().replaceAll(',', '.');
        if (trimmed.isEmpty) return null;
        return double.tryParse(trimmed);
      }

      int? parseOptInt(String s) {
        final trimmed = s.trim();
        if (trimmed.isEmpty) return null;
        return int.tryParse(trimmed);
      }

      return FilamentCalibrationData(
        calibrado: calibrado,
        dataCalibracao: fichaAtual.dataCalibracao,
        fatorK: parseOptDouble(fatorKCtrl.text),
        vazaoFlowRatio: parseOptDouble(vazaoCtrl.text),
        tempBicoC: parseOptInt(tempBicoCtrl.text),
        tempMesaC: parseOptInt(tempMesaCtrl.text),
        velVolumetricaMax: parseOptDouble(velVolCtrl.text),
        retracaoNotas: notasCtrl.text.trim().isEmpty ? null : notasCtrl.text.trim(),
        testesRealizados: testesSelecionados.toList(),
        totalGramasCalibracao: fichaAtual.totalGramasCalibracao,
        totalCustoCalibracao: fichaAtual.totalCustoCalibracao,
      );
    }

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (sheetCtx, setSheetState) {
          final gramasDigitadas = NumberParser.parseDouble(gramasTesteCtrl.text, 0.0).clamp(0.0, 99999.0);
          final minutosDigitados = (int.tryParse(tempoTesteCtrl.text.trim()) ?? 0).clamp(0, 99999);
          final impSel = _impressoras.firstWhere(
            (i) => i['id']?.toString() == impressoraSelecionadaId,
            orElse: () => {'potenciaWatts': 150},
          );
          final watts = (impSel['potenciaWatts'] as num?)?.toInt() ?? 150;
          final custoEstMaterial = gramasDigitadas * custoGrama;
          final custoEstEnergia = minutosDigitados > 0
              ? (watts / 1000.0) * (minutosDigitados / 60.0) * custoKwh
              : 0.0;
          final custoEstimado = custoEstMaterial + custoEstEnergia;
          final bottomInset = MediaQuery.of(sheetCtx).viewInsets.bottom;

          return SafeArea(
            child: Padding(
              padding: EdgeInsets.fromLTRB(20, 16, 20, 16 + bottomInset),
              child: ConstrainedBox(
                constraints: BoxConstraints(maxHeight: MediaQuery.of(sheetCtx).size.height * 0.86),
                child: SingleChildScrollView(
                  key: const Key('dialog_calibracao_filamento'),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          FilamentColorDot(hex: filamento['corHex']?.toString(), size: 22),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'Ficha Técnica & Calibração',
                                  style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800),
                                ),
                                Text(
                                  '${filamento['marca'] ?? ''} • ${filamento['corNome'] ?? ''} (${filamento['material'] ?? ''})',
                                  style: TextStyle(fontSize: 12, color: sheetCtx.appTextSecondary),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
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
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                        decoration: BoxDecoration(
                          color: calibrado
                              ? sheetCtx.appTint(AppColors.success, lightAlpha: 0.09, darkAlpha: 0.16)
                              : sheetCtx.appSurfaceAlt,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: calibrado ? sheetCtx.appTintBorder(AppColors.success) : sheetCtx.appBorder,
                          ),
                        ),
                        child: Material(
                          type: MaterialType.transparency,
                          child: SwitchListTile(
                            key: const Key('switch_filamento_calibrado'),
                            value: calibrado,
                            onChanged: (v) => setSheetState(() => calibrado = v),
                            contentPadding: EdgeInsets.zero,
                            dense: true,
                            activeThumbColor: AppColors.success,
                            title: Text(
                              calibrado ? 'Filamento Calibrado ✓' : 'Ainda não calibrado',
                              style: TextStyle(
                                fontWeight: FontWeight.w800,
                                fontSize: 13.5,
                                color: calibrado ? AppColors.successDark : sheetCtx.appTextPrimary,
                              ),
                            ),
                            subtitle: Text(
                              fichaAtual.totalGramasCalibracao > 0
                                  ? 'Histórico de calibração: ${fichaAtual.totalGramasCalibracao.toStringAsFixed(1)}g (${_currencyFormat.format(fichaAtual.totalCustoCalibracao)})'
                                  : 'Salve os parâmetros ideais encontrados no Bambu Studio',
                              style: TextStyle(fontSize: 11.5, color: sheetCtx.appTextSecondary),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: TextFormField(
                              key: const Key('input_cal_fator_k'),
                              controller: fatorKCtrl,
                              keyboardType: const TextInputType.numberWithOptions(decimal: true),
                              decoration: const InputDecoration(
                                labelText: 'Fator K (Fluxo)',
                                hintText: 'Ex: 0.024',
                                border: OutlineInputBorder(),
                                isDense: true,
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: TextFormField(
                              key: const Key('input_cal_vazao'),
                              controller: vazaoCtrl,
                              keyboardType: const TextInputType.numberWithOptions(decimal: true),
                              decoration: const InputDecoration(
                                labelText: 'Vazão (Flow Ratio)',
                                hintText: 'Ex: 0.98',
                                border: OutlineInputBorder(),
                                isDense: true,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: TextFormField(
                              key: const Key('input_cal_temp_bico'),
                              controller: tempBicoCtrl,
                              keyboardType: TextInputType.number,
                              decoration: const InputDecoration(
                                labelText: 'Bico (°C)',
                                hintText: 'Ex: 215',
                                border: OutlineInputBorder(),
                                isDense: true,
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: TextFormField(
                              key: const Key('input_cal_temp_mesa'),
                              controller: tempMesaCtrl,
                              keyboardType: TextInputType.number,
                              decoration: const InputDecoration(
                                labelText: 'Mesa (°C)',
                                hintText: 'Ex: 60',
                                border: OutlineInputBorder(),
                                isDense: true,
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: TextFormField(
                              key: const Key('input_cal_vel_vol'),
                              controller: velVolCtrl,
                              keyboardType: const TextInputType.numberWithOptions(decimal: true),
                              decoration: const InputDecoration(
                                labelText: 'Max mm³/s',
                                hintText: 'Ex: 18',
                                border: OutlineInputBorder(),
                                isDense: true,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      TextFormField(
                        key: const Key('input_cal_notas'),
                        controller: notasCtrl,
                        textCapitalization: TextCapitalization.sentences,
                        decoration: const InputDecoration(
                          labelText: 'Retração / Ventoinha / Observações',
                          hintText: 'Ex: Retração 0.8mm • Secar 4h a 50°C • Sem stringing',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                      const SizedBox(height: 10),
                      const Text(
                        'Testes Realizados',
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: FilamentCalibrationData.defaultTests.map((teste) {
                          final sel = testesSelecionados.contains(teste);
                          return FilterChip(
                            label: Text(teste, style: const TextStyle(fontSize: 11.5)),
                            selected: sel,
                            selectedColor: AppColors.primary.withValues(alpha: 0.18),
                            checkmarkColor: AppColors.primary,
                            onSelected: (v) {
                              setSheetState(() {
                                if (v) {
                                  testesSelecionados.add(teste);
                                } else {
                                  testesSelecionados.remove(teste);
                                }
                              });
                            },
                          );
                        }).toList(),
                      ),
                      const SizedBox(height: 12),
                      OutlinedButton.icon(
                        key: const Key('btn_salvar_ficha_calibracao'),
                        onPressed: () async {
                          await FilamentCalibrationService.salvarFicha(
                            filamento: filamento,
                            ficha: montarFicha(),
                          );
                          if (!ctx.mounted) return;
                          Navigator.pop(ctx);
                          await _carregarDados();
                          if (mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text('Ficha técnica de calibração salva!'),
                                backgroundColor: AppColors.success,
                              ),
                            );
                          }
                        },
                        icon: const Icon(Icons.save_outlined, size: 18),
                        label: const Text('Salvar Apenas a Ficha Técnica'),
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 12),
                        ),
                      ),
                      const Divider(height: 24),
                      // SEÇÃO 2: CONSUMO DA CALIBRAÇÃO
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: sheetCtx.appTint(AppColors.info, lightAlpha: 0.06, darkAlpha: 0.14),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: sheetCtx.appTintBorder(AppColors.info)),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            const Row(
                              children: [
                                Icon(Icons.science_outlined, size: 18, color: AppColors.info),
                                SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    'Registrar Consumo da Calibração',
                                    style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'Abate o filamento usado nos testes (Benchy, fluxo, vazão), soma as horas na impressora e lança em Calibração (Caixinha de Manutenção & Calibração — sem entrar em Avarias).',
                              style: TextStyle(fontSize: 11.5, color: sheetCtx.appTextSecondary),
                            ),
                            const SizedBox(height: 10),
                            Row(
                              children: [
                                Expanded(
                                  child: TextFormField(
                                    key: const Key('input_cal_gramas'),
                                    controller: gramasTesteCtrl,
                                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                    decoration: const InputDecoration(
                                      labelText: 'Gramas usadas (g)',
                                      hintText: 'Ex: 18.5',
                                      border: OutlineInputBorder(),
                                      isDense: true,
                                    ),
                                    onChanged: (_) => setSheetState(() {}),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: TextFormField(
                                    key: const Key('input_cal_minutos'),
                                    controller: tempoTesteCtrl,
                                    keyboardType: TextInputType.number,
                                    decoration: const InputDecoration(
                                      labelText: 'Tempo (min, opc.)',
                                      hintText: 'Ex: 35',
                                      border: OutlineInputBorder(),
                                      isDense: true,
                                    ),
                                    onChanged: (_) => setSheetState(() {}),
                                  ),
                                ),
                              ],
                            ),
                            if (_impressoras.isNotEmpty) ...[
                              const SizedBox(height: 10),
                              DropdownButtonFormField<String>(
                                value: impressoraSelecionadaId,
                                isExpanded: true,
                                decoration: const InputDecoration(
                                  labelText: 'Impressora utilizada',
                                  border: OutlineInputBorder(),
                                  isDense: true,
                                ),
                                items: _impressoras
                                    .map(
                                      (imp) => DropdownMenuItem<String>(
                                        value: imp['id']?.toString(),
                                        child: Text(
                                          (imp['nome'] ?? 'Impressora').toString(),
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                    )
                                    .toList(),
                                onChanged: (v) => setSheetState(() => impressoraSelecionadaId = v),
                              ),
                            ],
                            Material(
                              type: MaterialType.transparency,
                              child: Column(
                                children: [
                                  CheckboxListTile(
                                    value: darBaixaCarretel,
                                    onChanged: (v) => setSheetState(() => darBaixaCarretel = v ?? true),
                                    contentPadding: EdgeInsets.zero,
                                    dense: true,
                                    controlAffinity: ListTileControlAffinity.leading,
                                    title: const Text(
                                      'Descontar gramas deste carretel',
                                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                                    ),
                                  ),
                                  CheckboxListTile(
                                    value: lancarFinanceiro,
                                    onChanged: (v) => setSheetState(() => lancarFinanceiro = v ?? true),
                                    contentPadding: EdgeInsets.zero,
                                    dense: true,
                                    controlAffinity: ListTileControlAffinity.leading,
                                    title: Text(
                                      'Lançar custo (~${_currencyFormat.format(custoEstimado)}) na Caixinha de Manutenção & Calibração',
                                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 6),
                            ElevatedButton.icon(
                              key: const Key('btn_registrar_consumo_calibracao'),
                              onPressed: gramasDigitadas <= 0
                                  ? null
                                  : () async {
                                      final res = await FilamentCalibrationService.registrarConsumo(
                                        filamento: filamento,
                                        fichaBase: montarFicha(),
                                        gramasGastas: gramasDigitadas,
                                        tempoMinutos: minutosDigitados,
                                        impressoraId: impressoraSelecionadaId,
                                        darBaixaNoCarretel: darBaixaCarretel,
                                        lancarNoFinanceiro: lancarFinanceiro,
                                        marcarComoCalibrado: true,
                                        custoKwh: custoKwh,
                                        potenciaWatts: watts,
                                      );
                                      if (!ctx.mounted) return;
                                      Navigator.pop(ctx);
                                      await _carregarDados();
                                      if (mounted) {
                                        ScaffoldMessenger.of(context).showSnackBar(
                                          SnackBar(
                                            content: Text(
                                              'Calibração registrada (-${gramasDigitadas.toStringAsFixed(1)}g • ${_currencyFormat.format(res.custoRegistrado)})!',
                                            ),
                                            backgroundColor: AppColors.success,
                                          ),
                                        );
                                      }
                                    },
                              icon: const Icon(Icons.check_circle_outline, size: 18),
                              label: Text(
                                gramasDigitadas > 0
                                    ? 'Salvar Ficha + Registrar (-${gramasDigitadas.toStringAsFixed(1)}g)'
                                    : 'Informe as gramas gastas para registrar',
                              ),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: AppColors.info,
                                foregroundColor: Colors.white,
                                padding: const EdgeInsets.symmetric(vertical: 12),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Future<void> _excluirFilamento(Map<String, dynamic> fil) async {
    final nome = '${fil['marca'] ?? ''} ${fil['corNome'] ?? ''} (${fil['material'] ?? ''})'.trim();
    final confirm = await showConfirmDeleteDialog(
      context,
      title: 'Excluir Filamento?',
      message: 'Deseja realmente remover o carretel "$nome" do estoque?',
    );
    if (!confirm) return;
    await DbHelper.delete('filamentos', fil['id']);
    CloudSyncService.dataVersion.value++;
    await _carregarDados();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Filamento "$nome" removido.'), backgroundColor: AppColors.dangerDark),
      );
    }
  }

  Future<void> _excluirInsumo(Map<String, dynamic> ins) async {
    final nome = (ins['nome'] ?? 'Insumo').toString();
    final confirm = await showConfirmDeleteDialog(
      context,
      title: 'Excluir Insumo?',
      message: 'Deseja realmente remover "$nome" do estoque de insumos?',
    );
    if (!confirm) return;
    await DbHelper.delete('insumos', ins['id']);
    CloudSyncService.dataVersion.value++;
    await _carregarDados();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Insumo "$nome" removido.'), backgroundColor: AppColors.dangerDark),
      );
    }
  }

  void _onFabPressed() {
    switch (_tabController.index) {
      case 0:
        _adicionarNovoFilamento();
        break;
      case 1:
        _adicionarNovoInsumo();
        break;
      case 2:
        _adicionarNovaImpressora();
        break;
    }
  }

  String _getFabLabel() {
    switch (_tabController.index) {
      case 0:
        return 'Novo Carretel';
      case 1:
        return 'Novo Insumo';
      case 2:
        return 'Nova Impressora';
      default:
        return 'Adicionar';
    }
  }

  Color _parseHexColorSafe(String? hex) {
    final cleaned = (hex ?? '').replaceAll('#', '').trim();
    if (cleaned.length == 6) {
      final parsed = int.tryParse('FF$cleaned', radix: 16);
      if (parsed != null) return Color(parsed);
    }
    return AppColors.primary;
  }

  Future<void> _abrirListaComprasModal() async {
    final report = CommercialToolsService.buildStockShoppingList(
      filamentos: _filamentos,
      insumos: _insumos,
      producoes: _producoes,
      vendas: _vendas,
    );
    final company = await CompanySettingsService.load();
    if (!mounted) return;
    final textoLista = CommercialToolsService.buildShoppingListWhatsAppText(
      report,
      empresaNome: company.empresaNome,
    );

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) {
        final maxHeight = MediaQuery.of(ctx).size.height * 0.82;
        return SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: maxHeight),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.shopping_cart_checkout_rounded, color: AppColors.primary),
                      const SizedBox(width: 8),
                      const Expanded(
                        child: Text(
                          'Lista de Compras Automática',
                          style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
                        ),
                      ),
                      IconButton(
                        onPressed: () => Navigator.pop(ctx),
                        icon: const Icon(Icons.close_rounded),
                      ),
                    ],
                  ),
                  Text(
                    'Cruza o estoque mínimo configurado com o material reservado na Fila de Produção ativa.',
                    style: TextStyle(fontSize: 12, color: ctx.appTextSecondary),
                  ),
                  const SizedBox(height: 12),
                  if (report.isEmpty)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 28),
                      child: AppEmptyState(
                        icon: Icons.verified_rounded,
                        title: 'Estoque em dia!',
                        subtitle:
                            'Nenhum filamento ou insumo está abaixo do mínimo ou faltando para a fila de produção ativa.',
                      ),
                    )
                  else ...[
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        AppStatusBadge(
                          label: '${report.totalItens} item(ns) para repor',
                          color: AppColors.primary,
                          icon: Icons.list_alt_rounded,
                          compact: true,
                        ),
                        if (report.totalCriticos > 0)
                          AppStatusBadge(
                            label: '${report.totalCriticos} crítico(s)',
                            color: AppColors.danger,
                            icon: Icons.priority_high_rounded,
                            compact: true,
                          ),
                        if (report.custoTotalEstimado > 0)
                          AppStatusBadge(
                            label: 'Estimativa: ${_currencyFormat.format(report.custoTotalEstimado)}',
                            color: AppColors.successDark,
                            icon: Icons.payments_outlined,
                            compact: true,
                          ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Flexible(
                      child: ListView.separated(
                        shrinkWrap: true,
                        itemCount: report.itens.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 8),
                        itemBuilder: (itemCtx, index) {
                          final item = report.itens[index];
                          final isCritico = item.urgencia == ShoppingItemUrgency.critico;
                          final badgeColor = isCritico ? AppColors.danger : AppColors.warningDark;
                          final unidadePacote = item.isFilament
                              ? (item.quantidadeComprarPacotes == 1 ? 'carretel' : 'carretéis')
                              : (item.quantidadeComprarPacotes == 1 ? 'pacote' : 'pacotes');
                          final saldoStr = item.isFilament
                              ? '${item.estoqueAtual.toStringAsFixed(0)}g'
                              : '${item.estoqueAtual.toStringAsFixed(0)} un';
                          final filaStr = item.demandaFila > 0
                              ? (item.isFilament
                                  ? ' • Fila: ${item.demandaFila.toStringAsFixed(0)}g'
                                  : ' • Fila: ${item.demandaFila.toStringAsFixed(0)} un')
                              : '';

                          return Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: itemCtx.appSurfaceAlt,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: itemCtx.appTintBorder(badgeColor)),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    if (item.isFilament)
                                      Container(
                                        width: 14,
                                        height: 14,
                                        margin: const EdgeInsets.only(right: 8),
                                        decoration: BoxDecoration(
                                          color: _parseHexColorSafe(item.corHex),
                                          shape: BoxShape.circle,
                                          border: Border.all(color: itemCtx.appBorder),
                                        ),
                                      )
                                    else
                                      const Padding(
                                        padding: EdgeInsets.only(right: 8),
                                        child: Icon(Icons.extension_rounded, size: 16, color: AppColors.primary),
                                      ),
                                    Expanded(
                                      child: Text(
                                        item.titulo,
                                        style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                    AppStatusBadge(
                                      label: isCritico ? 'CRÍTICO' : 'BAIXO',
                                      color: badgeColor,
                                      compact: true,
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  'Saldo: $saldoStr$filaStr • ${item.motivoResumo}',
                                  style: TextStyle(fontSize: 12, color: itemCtx.appTextSecondary),
                                ),
                                const SizedBox(height: 6),
                                Wrap(
                                  spacing: 10,
                                  runSpacing: 6,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    Text(
                                      'Comprar: ${item.quantidadeComprarPacotes}x $unidadePacote'
                                      '${item.custoEstimado > 0 ? ' (~${_currencyFormat.format(item.custoEstimado)})' : ''}',
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w700,
                                        fontSize: 12.5,
                                        color: AppColors.primary,
                                      ),
                                    ),
                                    if (item.fornecedor != null)
                                      Text(
                                        'Fornecedor: ${item.fornecedor}',
                                        style: TextStyle(fontSize: 11.5, color: itemCtx.appTextSecondary),
                                      ),
                                    if (item.linkCompra != null &&
                                        (item.linkCompra!.startsWith('http://') ||
                                            item.linkCompra!.startsWith('https://')))
                                      InkWell(
                                        onTap: () {
                                          final uri = Uri.tryParse(item.linkCompra!);
                                          if (uri != null) {
                                            launchUrl(uri, mode: LaunchMode.externalApplication);
                                          }
                                        },
                                        child: const Text(
                                          'Abrir link',
                                          style: TextStyle(
                                            fontSize: 11.5,
                                            fontWeight: FontWeight.w700,
                                            color: AppColors.info,
                                            decoration: TextDecoration.underline,
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                    ),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            key: const Key('btn_copiar_lista_compras'),
                            onPressed: () async {
                              await Clipboard.setData(ClipboardData(text: textoLista));
                              if (!ctx.mounted) return;
                              Navigator.pop(ctx);
                              if (mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                    content: Text('Lista de compras copiada para a área de transferência!'),
                                    backgroundColor: AppColors.primary,
                                  ),
                                );
                              }
                            },
                            icon: const Icon(Icons.copy_rounded, size: 18),
                            label: const Text('Copiar Lista'),
                            style: OutlinedButton.styleFrom(
                              padding: const EdgeInsets.symmetric(vertical: 12),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: ElevatedButton.icon(
                            key: const Key('btn_whatsapp_lista_compras'),
                            onPressed: () async {
                              await Clipboard.setData(ClipboardData(text: textoLista));
                              final uri = CommercialToolsService.buildWhatsAppUri(message: textoLista);
                              await launchUrl(uri, mode: LaunchMode.externalApplication);
                              if (!ctx.mounted) return;
                              Navigator.pop(ctx);
                              if (mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                    content: Text('Lista aberta no WhatsApp (e copiada)!'),
                                    backgroundColor: AppColors.success,
                                  ),
                                );
                              }
                            },
                            icon: const Icon(Icons.chat_rounded, size: 18),
                            label: const Text('WhatsApp'),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppColors.success,
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(vertical: 12),
                            ),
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

  Future<void> _abrirFotoFilamentoPreview(Map<String, dynamic> filamento, Uint8List fotoBytes) async {
    final titulo = '${filamento['corNome'] ?? 'Cor'} • ${filamento['material'] ?? ''}';
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        contentPadding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
        title: Row(
          children: [
            FilamentColorDot(hex: filamento['corHex']?.toString(), size: 22),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                titulo,
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
              ),
            ),
          ],
        ),
        content: ClipRRect(
          borderRadius: BorderRadius.circular(14),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 360, maxWidth: 360),
            child: Image.memory(fotoBytes, fit: BoxFit.contain),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Fechar'),
          ),
          ElevatedButton.icon(
            onPressed: () {
              Navigator.pop(ctx);
              _editarFilamento(filamento);
            },
            icon: const Icon(Icons.edit_outlined, size: 16),
            label: const Text('Editar Foto / Dados'),
          ),
        ],
      ),
    );
  }

  Future<void> _abrirModalCatalogoCoresPdf() async {
    const categorias = ['Todos', 'PLA', 'PETG', 'ABS', 'TPU', 'Outros'];
    String matSelecionado = _filtroMaterial;
    bool somenteDisponiveis = true;
    bool mostrarMarca = false;
    bool gerando = false;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (modalCtx, setModalState) {
          final selecionados = FilamentCatalogPdfService.filterFilamentsForCatalog(
            filamentos: _filamentos,
            filtroMaterial: matSelecionado,
            somenteDisponiveis: somenteDisponiveis,
          );
          final comFoto = selecionados
              .where((f) => ImagePasteService.decodeBase64Safe(f['fotoBase64']) != null)
              .length;

          return SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: modalCtx.appTint(AppColors.primary),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: const Icon(Icons.palette_rounded, color: AppColors.primary, size: 22),
                        ),
                        const SizedBox(width: 12),
                        const Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Catálogo de Cores (.PDF)',
                                style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
                              ),
                              SizedBox(height: 2),
                              Text(
                                'Vitrine visual limpa para enviar aos clientes',
                                style: TextStyle(fontSize: 12.5, color: Colors.grey),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: modalCtx.appTint(AppColors.info, lightAlpha: 0.08, darkAlpha: 0.16),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: modalCtx.appTintBorder(AppColors.info)),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.verified_user_outlined, color: AppColors.info, size: 18),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Exibe apenas fotos reais (ou amostra de cor), nome da cor, material e disponibilidade — nunca mostra preços, custos ou gramas internas.',
                              style: TextStyle(fontSize: 12, color: modalCtx.appTextPrimary),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                    const Text(
                      'Filtrar por Material',
                      style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: categorias.map((cat) {
                        final count = FilamentCatalogPdfService.filterFilamentsForCatalog(
                          filamentos: _filamentos,
                          filtroMaterial: cat,
                          somenteDisponiveis: somenteDisponiveis,
                        ).length;
                        final selected = matSelecionado == cat;
                        return ChoiceChip(
                          key: Key('chip_pdf_material_$cat'),
                          label: Text('$cat ($count)'),
                          selected: selected,
                          onSelected: (_) => setModalState(() => matSelecionado = cat),
                          selectedColor: AppColors.primary,
                          labelStyle: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: selected ? Colors.white : modalCtx.appTextPrimary,
                          ),
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 8),
                    SwitchListTile(
                      key: const Key('switch_catalogo_cores_disponiveis'),
                      contentPadding: EdgeInsets.zero,
                      title: const Text(
                        'Somente cores disponíveis em estoque',
                        style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
                      ),
                      subtitle: const Text(
                        'Oculta carretéis zerados (0g). Desmarque para listar como "Sob consulta".',
                        style: TextStyle(fontSize: 11.5),
                      ),
                      value: somenteDisponiveis,
                      onChanged: (v) => setModalState(() => somenteDisponiveis = v),
                    ),
                    SwitchListTile(
                      key: const Key('switch_catalogo_cores_marca'),
                      contentPadding: EdgeInsets.zero,
                      title: const Text(
                        'Exibir marca do filamento',
                        style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
                      ),
                      subtitle: const Text(
                        'Opcional: inclui a marca (ex: Bambu Lab, 3D Lab) abaixo do material.',
                        style: TextStyle(fontSize: 11.5),
                      ),
                      value: mostrarMarca,
                      onChanged: (v) => setModalState(() => mostrarMarca = v),
                    ),
                    const SizedBox(height: 8),
                    Container(
                      key: const Key('resumo_catalogo_cores_pdf'),
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      decoration: BoxDecoration(
                        color: modalCtx.appSurfaceAlt,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: modalCtx.appBorder),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${selecionados.length} cor(es) selecionada(s) • $comFoto com foto real cadastrada',
                            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                          ),
                          if (selecionados.isNotEmpty && comFoto < selecionados.length)
                            Padding(
                              padding: const EdgeInsets.only(top: 3),
                              child: Text(
                                'As demais ${selecionados.length - comFoto} cor(es) aparecerão com amostra visual da cor selecionada.',
                                style: TextStyle(fontSize: 11.5, color: modalCtx.appTextSecondary),
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                    ElevatedButton.icon(
                      key: const Key('btn_confirmar_catalogo_cores_pdf'),
                      onPressed: (selecionados.isEmpty || gerando)
                          ? null
                          : () async {
                              setModalState(() => gerando = true);
                              try {
                                await FilamentCatalogPdfService.shareCatalogPdf(
                                  ctx,
                                  filamentos: _filamentos,
                                  filtroMaterial: matSelecionado,
                                  somenteDisponiveis: somenteDisponiveis,
                                  mostrarMarca: mostrarMarca,
                                );
                                if (ctx.mounted) Navigator.pop(ctx);
                              } finally {
                                if (modalCtx.mounted) {
                                  setModalState(() => gerando = false);
                                }
                              }
                            },
                      icon: gerando
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                            )
                          : const Icon(Icons.picture_as_pdf_rounded),
                      label: Text(
                        gerando
                            ? 'Gerando Catálogo .PDF...'
                            : 'Gerar Catálogo de Cores (.PDF)',
                      ),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.primary,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final shoppingReport = CommercialToolsService.buildStockShoppingList(
      filamentos: _filamentos,
      insumos: _insumos,
      producoes: _producoes,
      vendas: _vendas,
    );

    return Scaffold(
      appBar: AppBar(
        title: const Text('Estoque & Equipamentos'),
        actions: [
          IconButton(
            key: const Key('btn_catalogo_cores_pdf'),
            tooltip: 'Catálogo de Cores (.PDF) para clientes',
            icon: const Icon(Icons.palette_outlined),
            onPressed: _abrirModalCatalogoCoresPdf,
          ),
          IconButton(
            key: const Key('btn_lista_compras_estoque'),
            tooltip: shoppingReport.isEmpty
                ? 'Lista de Compras (estoque em dia)'
                : 'Lista de Compras (${shoppingReport.totalItens} item(ns))',
            onPressed: _abrirListaComprasModal,
            icon: Badge(
              isLabelVisible: !shoppingReport.isEmpty,
              label: Text('${shoppingReport.totalItens}'),
              backgroundColor:
                  shoppingReport.totalCriticos > 0 ? AppColors.danger : AppColors.warningDark,
              child: const Icon(Icons.shopping_cart_checkout_rounded),
            ),
          ),
          IconButton(
            tooltip: 'Bipar código de barras / QR',
            icon: const Icon(Icons.qr_code_scanner_rounded),
            onPressed: () async {
              final code = await showBarcodeScannerModal(context);
              if (code != null && code.isNotEmpty && context.mounted) {
                final alterado = await handleScannedInventoryCode(context, code);
                if (alterado && mounted) {
                  await _carregarDados();
                }
              }
            },
          ),
        ],
        bottom: TabBar(
          controller: _tabController,
          tabs: const [
            Tab(text: 'Filamentos'),
            Tab(text: 'Insumos'),
            Tab(text: 'Impressoras 3D'),
          ],
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _onFabPressed,
        icon: const Icon(Icons.add),
        label: Text(_getFabLabel()),
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : TabBarView(
              controller: _tabController,
              children: [
                _buildListaFilamentos(),
                _buildListaInsumos(),
                _buildListaImpressoras(),
              ],
            ),
    );
  }

  bool _matchesMaterialFilter(Map<String, dynamic> f, String filtro) {
    if (filtro == 'Todos') return true;
    final mat = (f['material'] ?? '').toString().toUpperCase();
    if (filtro == 'Outros') {
      return !mat.contains('PLA') && !mat.contains('PETG') && !mat.contains('ABS') && !mat.contains('TPU');
    }
    return mat.contains(filtro.toUpperCase());
  }

  Widget _buildListaFilamentos() {
    const categorias = ['Todos', 'PLA', 'PETG', 'ABS', 'TPU', 'Outros'];
    final filtrados = _filamentos.where((f) => _matchesMaterialFilter(f, _filtroMaterial)).toList();

    return Column(
      children: [
        if (_filamentos.isNotEmpty) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
            child: InkWell(
              key: const Key('btn_gerar_catalogo_cores_tab'),
              onTap: _abrirModalCatalogoCoresPdf,
              borderRadius: BorderRadius.circular(12),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                decoration: BoxDecoration(
                  color: context.appTint(AppColors.primary, lightAlpha: 0.08, darkAlpha: 0.16),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: context.appTintBorder(AppColors.primary)),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.picture_as_pdf_rounded, size: 18, color: AppColors.primary),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Catálogo de Cores (.PDF) para clientes (${_filamentos.where((f) => ImagePasteService.decodeBase64Safe(f['fotoBase64']) != null).length}/${_filamentos.length} com foto)',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: context.appTextPrimary,
                        ),
                      ),
                    ),
                    const Icon(Icons.chevron_right_rounded, size: 18, color: AppColors.primary),
                  ],
                ),
              ),
            ),
          ),
          SizedBox(
            height: 52,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              physics: const BouncingScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
              itemCount: categorias.length,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (context, idx) {
                final cat = categorias[idx];
                final count = _filamentos.where((f) => _matchesMaterialFilter(f, cat)).length;
                final selected = _filtroMaterial == cat;
                return ChoiceChip(
                  key: Key('chip_filtro_material_$cat'),
                  label: Text(cat == 'Todos' ? 'Todos ($count)' : '$cat ($count)'),
                  selected: selected,
                  onSelected: (_) => setState(() => _filtroMaterial = cat),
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
        ],
        Expanded(
          child: filtrados.isEmpty
              ? AppEmptyState(
                  icon: Icons.album_outlined,
                  title: _filamentos.isEmpty
                      ? 'Nenhum carretel cadastrado ainda.'
                      : 'Nenhum filamento "$_filtroMaterial" encontrado.',
                  subtitle: _filamentos.isEmpty
                      ? 'Toque em "Novo Carretel" para registrar seus filamentos com cor, peso e preço.'
                      : 'Selecione outra categoria acima para visualizar seus demais carretéis.',
                )
              : ListView.builder(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 88),
                  itemCount: filtrados.length,
                  itemBuilder: (context, index) {
                    final f = filtrados[index];
                    final pesoInicial = (f['pesoInicialGramas'] as num?)?.toDouble() ?? 1000.0;
                    final pesoAtual = (f['pesoAtualGramas'] as num?)?.toDouble() ?? 0.0;
                    final preco = (f['precoPago'] as num?)?.toDouble() ?? 100.0;
                    final alertaMin = (f['alertaEstoqueMinimoGramas'] as num?)?.toDouble() ?? 150.0;

                    final percent = pesoInicial > 0 ? (pesoAtual / pesoInicial).clamp(0.0, 1.0) : 0.0;
                    final isBaixo = pesoAtual <= alertaMin;
                    final custoGrama = pesoInicial > 0 ? (preco / pesoInicial) : 0.10;
                    final spoolColor = FilamentColorUtils.parseHex(f['corHex']?.toString());
                    final fotoBytes = ImagePasteService.decodeBase64Safe(f['fotoBase64']);
                    final calibracao = FilamentCalibrationData.decode(f['calibracaoJson']);
                    final resumoCal = calibracao.resumoCurto();
                    final barColor = isBaixo
                        ? AppColors.danger
                        : (spoolColor.computeLuminance() > 0.85 || spoolColor.computeLuminance() < 0.05)
                            ? context.appPrimary
                            : spoolColor;

                    return Card(
                      margin: const EdgeInsets.only(bottom: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                        side: BorderSide(
                          color: isBaixo ? AppColors.danger : context.appBorder,
                          width: isBaixo ? 1.4 : 1,
                        ),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                if (fotoBytes != null && fotoBytes.isNotEmpty)
                                  InkWell(
                                    key: Key('thumb_filamento_${f['id']}'),
                                    onTap: () => _abrirFotoFilamentoPreview(f, fotoBytes),
                                    borderRadius: BorderRadius.circular(10),
                                    child: Stack(
                                      clipBehavior: Clip.none,
                                      children: [
                                        ClipRRect(
                                          borderRadius: BorderRadius.circular(10),
                                          child: Image.memory(
                                            fotoBytes,
                                            width: 42,
                                            height: 42,
                                            fit: BoxFit.cover,
                                          ),
                                        ),
                                        Positioned(
                                          right: -3,
                                          bottom: -3,
                                          child: FilamentColorDot(
                                            hex: f['corHex']?.toString(),
                                            size: 14,
                                          ),
                                        ),
                                      ],
                                    ),
                                  )
                                else
                                  FilamentColorDot(
                                    hex: f['corHex']?.toString(),
                                    size: 26,
                                  ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    '${f['corNome']} • ${f['material']}',
                                    style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15.5),
                                  ),
                                ),
                                if (calibracao.calibrado)
                                  Padding(
                                    padding: const EdgeInsets.only(right: 4),
                                    child: AppStatusBadge(
                                      key: Key('badge_calibrado_${f['id']}'),
                                      label: 'Calibrado',
                                      color: AppColors.successDark,
                                      icon: Icons.verified_rounded,
                                      compact: true,
                                    ),
                                  ),
                                if (isBaixo)
                                  const Padding(
                                    padding: EdgeInsets.only(right: 4),
                                    child: AppStatusBadge(
                                      label: 'Estoque Baixo!',
                                      color: AppColors.danger,
                                      compact: true,
                                    ),
                                  ),
                                IconButton(
                                  key: Key('btn_calibracao_filamento_${f['id']}'),
                                  tooltip: 'Ficha Técnica & Calibração',
                                  icon: Icon(
                                    Icons.tune_rounded,
                                    size: 20,
                                    color: calibracao.calibrado ? AppColors.successDark : AppColors.info,
                                  ),
                                  onPressed: () => _abrirFichaCalibracao(f),
                                ),
                                IconButton(
                                  tooltip: 'Editar filamento',
                                  icon: Icon(Icons.edit_outlined, size: 20, color: context.appPrimary),
                                  onPressed: () => _editarFilamento(f),
                                ),
                                IconButton(
                                  key: Key('btn_excluir_filamento_${f['id']}'),
                                  tooltip: 'Excluir filamento',
                                  icon: const Icon(Icons.delete_outline, size: 20, color: AppColors.danger),
                                  onPressed: () => _excluirFilamento(f),
                                ),
                              ],
                            ),
                            Text(
                              '${f['marca']} | ${FilamentColorUtils.toHex(spoolColor)} | Valor pago: ${_currencyFormat.format(preco)}'
                              '${(((f['parcelas'] as num?)?.toInt() ?? 1) > 1) ? ' (${(f['parcelas'] as num).toInt()}x de ${_currencyFormat.format(preco / (f['parcelas'] as num).toInt())})' : ''}'
                              ' | Custo: ${_currencyFormat.format(custoGrama)} / g'
                              '${(f['codigoBarrasEan'] ?? '').toString().isNotEmpty ? ' | Cód: ${f['codigoBarrasEan']}' : ''}',
                              style: TextStyle(color: context.appTextSecondary, fontSize: 12.5),
                            ),
                            if (resumoCal.isNotEmpty || calibracao.totalGramasCalibracao > 0) ...[
                              const SizedBox(height: 8),
                              InkWell(
                                onTap: () => _abrirFichaCalibracao(f),
                                borderRadius: BorderRadius.circular(10),
                                child: Container(
                                  width: double.infinity,
                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                                  decoration: BoxDecoration(
                                    color: context.appTint(
                                      calibracao.calibrado ? AppColors.success : AppColors.info,
                                      lightAlpha: 0.07,
                                      darkAlpha: 0.14,
                                    ),
                                    borderRadius: BorderRadius.circular(10),
                                    border: Border.all(
                                      color: context.appTintBorder(
                                        calibracao.calibrado ? AppColors.success : AppColors.info,
                                      ),
                                    ),
                                  ),
                                  child: Row(
                                    children: [
                                      Icon(
                                        Icons.tune_rounded,
                                        size: 14,
                                        color: calibracao.calibrado ? AppColors.successDark : AppColors.info,
                                      ),
                                      const SizedBox(width: 6),
                                      Expanded(
                                        child: Text(
                                          resumoCal.isNotEmpty
                                              ? '$resumoCal${calibracao.totalGramasCalibracao > 0 ? ' • Testes: ${calibracao.totalGramasCalibracao.toStringAsFixed(0)}g' : ''}'
                                              : 'Calibração acumulada: ${calibracao.totalGramasCalibracao.toStringAsFixed(1)}g (${_currencyFormat.format(calibracao.totalCustoCalibracao)})',
                                          style: TextStyle(
                                            fontSize: 11.5,
                                            fontWeight: FontWeight.w700,
                                            color: context.appTextPrimary,
                                          ),
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                            const SizedBox(height: 12),
                            ClipRRect(
                              borderRadius: BorderRadius.circular(6),
                              child: LinearProgressIndicator(
                                value: percent,
                                minHeight: 8,
                                backgroundColor: context.appSurfaceAlt,
                                color: barColor,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  'Saldo: ${pesoAtual.toStringAsFixed(2)}g / ${pesoInicial.toInt()}g',
                                  style: tabularStyle(const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                                ),
                                Text(
                                  '${(percent * 100).toInt()}% restante',
                                  style: TextStyle(color: context.appTextSecondary, fontSize: 12),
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

  Widget _buildListaInsumos() {
    if (_insumos.isEmpty) {
      return const AppEmptyState(
        icon: Icons.inventory_2_outlined,
        title: 'Nenhum insumo cadastrado no estoque.',
        subtitle: 'Cadastre ímãs, argolas, embalagens ou acessórios para incluir na precificação.',
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 88),
      itemCount: _insumos.length,
      itemBuilder: (context, index) {
        final ins = _insumos[index];
        final isAcessorio = InsumoCatalogService.isCatalogAccessory(ins);
        final qtdAtual = (ins['quantidadeAtual'] as num?)?.toInt() ?? 0;
        final preco = (ins['precoPacotePago'] as num?)?.toDouble() ?? 0.0;
        final qtdComp = (ins['quantidadeComprada'] as num?)?.toInt() ?? 1;
        final baseQtd = qtdComp > 0 ? qtdComp : 1;
        final custoUnit = preco / baseQtd;
        final precoAvulso = isAcessorio ? InsumoCatalogService.effectiveSellingPrice(ins) : null;
        final percent = (qtdAtual / baseQtd).clamp(0.0, 1.0);
        final isBaixo = qtdAtual <= 0 || percent <= 0.15;
        final valorEmEstoque = qtdAtual * custoUnit;

        return Card(
          margin: const EdgeInsets.only(bottom: 12),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(color: isBaixo ? AppColors.danger : context.appBorder),
          ),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        ins['nome'] ?? '',
                        style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15.5),
                      ),
                    ),
                    if (isAcessorio)
                      const Padding(
                        padding: EdgeInsets.only(right: 4),
                        child: AppStatusBadge(
                          label: 'No Catálogo',
                          color: AppColors.cyan,
                          compact: true,
                        ),
                      ),
                    if (isBaixo)
                      Padding(
                        padding: const EdgeInsets.only(right: 4),
                        child: AppStatusBadge(
                          label: qtdAtual <= 0 ? 'Sem Estoque!' : 'Estoque Baixo!',
                          color: AppColors.danger,
                          compact: true,
                        ),
                      ),
                    IconButton(
                      tooltip: 'Editar insumo',
                      icon: Icon(Icons.edit_outlined, size: 20, color: context.appPrimary),
                      onPressed: () => _editarInsumo(ins),
                    ),
                    IconButton(
                      key: Key('btn_excluir_insumo_${ins['id']}'),
                      tooltip: 'Excluir insumo',
                      icon: const Icon(Icons.delete_outline, size: 20, color: AppColors.danger),
                      onPressed: () => _excluirInsumo(ins),
                    ),
                  ],
                ),
                Text(
                  '${ins['categoria']} | Valor pago: ${_currencyFormat.format(preco)}'
                  '${(((ins['parcelas'] as num?)?.toInt() ?? 1) > 1) ? ' (${(ins['parcelas'] as num).toInt()}x de ${_currencyFormat.format(preco / (ins['parcelas'] as num).toInt())})' : ''}'
                  ' | Custo: ${_currencyFormat.format(custoUnit)} / un'
                  '${precoAvulso != null ? ' | Venda: ${_currencyFormat.format(precoAvulso)} / un' : ''}'
                  '${(ins['codigoBarrasEan'] ?? '').toString().isNotEmpty ? ' | Cód: ${ins['codigoBarrasEan']}' : ''}',
                  style: TextStyle(color: context.appTextSecondary, fontSize: 12.5),
                ),
                const SizedBox(height: 12),
                ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: LinearProgressIndicator(
                    value: percent,
                    minHeight: 8,
                    backgroundColor: context.appSurfaceAlt,
                    color: isBaixo ? AppColors.danger : context.appPrimary,
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Saldo: $qtdAtual un / $qtdComp un',
                      style: tabularStyle(const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                    ),
                    Text(
                      '${(percent * 100).toInt()}% restante',
                      style: TextStyle(color: context.appTextSecondary, fontSize: 12),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  child: Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Custo em estoque: ${_currencyFormat.format(valorEmEstoque)}',
                            style: TextStyle(
                              color: context.appTextSecondary,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          if (isAcessorio)
                            Text(
                              'Venda / baixa avulsa pelo Catálogo (aba Insumos)',
                              style: TextStyle(
                                color: context.appPrimary,
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                        ],
                      ),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          OutlinedButton.icon(
                            key: Key('btn_avaria_insumo_${ins['id']}'),
                            onPressed: qtdAtual > 0 ? () => _registrarAvariaInsumo(ins) : null,
                            icon: const Icon(Icons.warning_amber_rounded, size: 16),
                            label: const Text('Avaria'),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: AppColors.danger,
                              side: BorderSide(color: context.appTintBorder(AppColors.danger)),
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                              visualDensity: VisualDensity.compact,
                            ),
                          ),
                          if (!isAcessorio)
                            OutlinedButton.icon(
                              key: Key('btn_baixa_insumo_${ins['id']}'),
                              onPressed: qtdAtual > 0 ? () => _darBaixaManualInsumo(ins) : null,
                              icon: const Icon(Icons.remove_shopping_cart_outlined, size: 16),
                              label: const Text('Dar baixa'),
                              style: OutlinedButton.styleFrom(
                                foregroundColor: context.appPrimary,
                                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                                visualDensity: VisualDensity.compact,
                              ),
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
    );
  }

  Widget _buildListaImpressoras() {
    if (_impressoras.isEmpty) {
      return AppEmptyState(
        icon: Icons.precision_manufacturing_outlined,
        title: 'Nenhuma impressora 3D cadastrada.',
        subtitle: 'Cadastre suas máquinas para calcular energia, depreciação e manutenção/h automaticamente.',
        action: ElevatedButton.icon(
          onPressed: _adicionarNovaImpressora,
          icon: const Icon(Icons.add),
          label: const Text('Cadastrar Primeira Impressora'),
          style: ElevatedButton.styleFrom(
            backgroundColor: AppColors.primary,
            foregroundColor: Colors.white,
          ),
        ),
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 88),
      itemCount: _impressoras.length,
      itemBuilder: (context, index) {
        final imp = _impressoras[index];
        final potencia = (imp['potenciaWatts'] as num?)?.toInt() ?? 150;
        final valorAq = (imp['valorAquisicao'] as num?)?.toDouble() ?? 2500.0;
        final vidaUtil = (imp['vidaUtilHoras'] as num?)?.toInt() ?? 3000;
        final manutencao = (imp['custoManutencaoHora'] as num?)?.toDouble() ?? 0.80;

        final amortizacaoHora = vidaUtil > 0 ? (valorAq / vidaUtil) : 0.0;
        final custoHoraTotal = amortizacaoHora + manutencao;
        final maint = FilamentsScreen.computePrinterMaintenance(
          impressoraId: (imp['id'] ?? '').toString(),
          producoes: _producoes,
          vendas: _vendas,
        );
        final usoVidaPct = vidaUtil > 0 ? (maint.horasTrabalhadas / vidaUtil).clamp(0.0, 1.0) : 0.0;
        final precisaManutencao = maint.alertaLubrificacao || maint.alertaRevisaoBico;

        return Card(
          margin: const EdgeInsets.only(bottom: 14),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: context.appTint(AppColors.primary),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Icon(
                        Icons.precision_manufacturing_rounded,
                        color: context.appPrimary,
                        size: 22,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        imp['nome'] ?? 'Impressora',
                        style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
                      ),
                    ),
                    AppStatusBadge(label: '$potencia W', color: AppColors.primary, compact: true),
                    IconButton(
                      tooltip: 'Editar impressora',
                      icon: Icon(Icons.edit_outlined, size: 20, color: context.appPrimary),
                      onPressed: () => _adicionarNovaImpressora(imp),
                    ),
                    IconButton(
                      tooltip: 'Excluir impressora',
                      icon: const Icon(Icons.delete_outline, size: 20, color: AppColors.danger),
                      onPressed: () => _excluirImpressora(imp['id'], imp['nome'] ?? 'Impressora'),
                    ),
                  ],
                ),
                if ((imp['observacoes'] ?? '').toString().isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(
                    imp['observacoes'],
                    style: TextStyle(color: context.appTextSecondary, fontSize: 13),
                  ),
                ],
                if ((imp['fornecedorOndeComprou'] ?? '').toString().isNotEmpty ||
                    (((imp['parcelas'] as num?)?.toInt() ?? 1) > 1)) ...[
                  const SizedBox(height: 2),
                  Text(
                    [
                      if ((imp['fornecedorOndeComprou'] ?? '').toString().isNotEmpty)
                        'Fornecedor: ${imp['fornecedorOndeComprou']}',
                      if ((((imp['parcelas'] as num?)?.toInt() ?? 1) > 1))
                        'Parcelado em ${(imp['parcelas'] as num).toInt()}x de ${_currencyFormat.format(valorAq / (imp['parcelas'] as num).toInt())}/mês',
                    ].join(' • '),
                    style: TextStyle(color: context.appTextSecondary, fontSize: 12),
                  ),
                ],
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: context.appSurfaceAlt,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: context.appBorder),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceAround,
                    children: [
                      _PrinterStat(label: 'Valor Aquisição', value: _currencyFormat.format(valorAq)),
                      _PrinterStat(label: 'Vida Útil', value: '$vidaUtil h'),
                      _PrinterStat(label: 'Manutenção/h', value: _currencyFormat.format(manutencao)),
                      _PrinterStat(
                        label: 'Custo/h Total',
                        value: '${_currencyFormat.format(custoHoraTotal)}/h',
                        highlight: true,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                Container(
                  key: Key('printer_hours_${imp['id']}'),
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  decoration: BoxDecoration(
                    color: precisaManutencao
                        ? context.appTint(AppColors.warning)
                        : context.appSurfaceAlt,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: precisaManutencao
                          ? context.appTintBorder(AppColors.warning)
                          : context.appBorder,
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            precisaManutencao ? Icons.build_circle_rounded : Icons.schedule_rounded,
                            size: 16,
                            color: precisaManutencao ? AppColors.warning : context.appPrimary,
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              '${maint.horasTrabalhadas.toStringAsFixed(1)}h trabalhadas (${maint.impressoesConcluidas} impressão(ões))',
                              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5),
                            ),
                          ),
                          if (precisaManutencao)
                            const AppStatusBadge(
                              label: 'MANUTENÇÃO',
                              color: AppColors.warning,
                              compact: true,
                            ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(6),
                        child: LinearProgressIndicator(
                          value: usoVidaPct,
                          minHeight: 6,
                          backgroundColor: context.appBorder,
                          valueColor: AlwaysStoppedAnimation<Color>(
                            precisaManutencao ? AppColors.warning : AppColors.cyan,
                          ),
                        ),
                      ),
                      const SizedBox(height: 5),
                      Text(
                        maint.alertaRevisaoBico
                            ? 'Atenção: revisão/troca de bico recomendada (ciclo 500h).'
                            : maint.alertaLubrificacao
                                ? 'Atenção: lubrificação preventiva recomendada (ciclo 300h).'
                                : 'Próx. lubrificação (300h): em ${maint.horasAteLubrificacao.toStringAsFixed(0)}h • Bico (500h): em ${maint.horasAteRevisaoBico.toStringAsFixed(0)}h',
                        style: TextStyle(fontSize: 11.5, color: context.appTextSecondary),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _PrinterStat extends StatelessWidget {
  final String label;
  final String value;
  final bool highlight;

  const _PrinterStat({
    required this.label,
    required this.value,
    this.highlight = false,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: 10,
            color: highlight ? context.appPrimary : context.appTextSecondary,
            fontWeight: highlight ? FontWeight.w700 : FontWeight.w500,
          ),
        ),
        Text(
          value,
          style: tabularStyle(
            TextStyle(
              fontWeight: FontWeight.w800,
              fontSize: highlight ? 14 : 13,
              color: highlight ? context.appPrimary : context.appTextPrimary,
            ),
          ),
        ),
      ],
    );
  }
}
