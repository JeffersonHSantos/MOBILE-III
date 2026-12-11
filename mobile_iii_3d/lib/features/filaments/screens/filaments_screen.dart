import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../../database/db_helper.dart';
import '../../../utils/number_parser.dart';
import '../../../widgets/barcode_scanner_modal.dart';
import '../../../widgets/filament_color_picker.dart';

class FilamentsScreen extends StatefulWidget {
  final int initialTabIndex;

  const FilamentsScreen({super.key, this.initialTabIndex = 0});

  @override
  State<FilamentsScreen> createState() => _FilamentsScreenState();
}

class _FilamentsScreenState extends State<FilamentsScreen> with SingleTickerProviderStateMixin {
  final _currencyFormat = NumberFormat.currency(locale: 'pt_BR', symbol: 'R\$');
  late TabController _tabController;
  List<Map<String, dynamic>> _filamentos = [];
  List<Map<String, dynamic>> _insumos = [];
  List<Map<String, dynamic>> _impressoras = [];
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
    _carregarDados();
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  Future<void> _carregarDados() async {
    setState(() => _isLoading = true);
    final fils = await DbHelper.getAll('filamentos');
    final ins = await DbHelper.getAll('insumos');
    final imps = await DbHelper.getAll('impressoras');
    setState(() {
      _filamentos = fils;
      _insumos = ins;
      _impressoras = imps;
      _isLoading = false;
    });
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

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDlgState) => AlertDialog(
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
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
            ElevatedButton(
              onPressed: () async {
                final peso = NumberParser.parseDouble(pesoInicialCtrl.text, 1000.0);
                final preco = NumberParser.parseDouble(precoCtrl.text, 100.0);
                await DbHelper.insert('filamentos', {
                  'marca': marcaCtrl.text.trim(),
                  'material': matCtrl.text.trim(),
                  'corNome': corCtrl.text.trim(),
                  'corHex': selectedCorHex,
                  'pesoInicialGramas': peso,
                  'pesoAtualGramas': peso,
                  'precoPago': preco,
                  'codigoBarrasEan': codigoBarrasCtrl.text.trim(),
                  'alertaEstoqueMinimoGramas': 150.0,
                });
                if (!ctx.mounted) return;
                Navigator.pop(ctx);
                await _carregarDados();
              },
              child: const Text('Salvar Carretel'),
            ),
          ],
        ),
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

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDlgState) => AlertDialog(
          title: const Text('Cadastrar Insumo / Embalagem'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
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
                TextFormField(controller: qtdCtrl, decoration: const InputDecoration(labelText: 'Quantidade Comprada'), keyboardType: TextInputType.number),
                const SizedBox(height: 10),
                TextFormField(
                  controller: precoCtrl,
                  decoration: const InputDecoration(labelText: 'Preço Total Pago (R\$)'),
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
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
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
            ElevatedButton(
              onPressed: () async {
                final qtd = NumberParser.parseInt(qtdCtrl.text, 50);
                final preco = NumberParser.parseDouble(precoCtrl.text, 20.0);
                await DbHelper.insert('insumos', {
                  'nome': nomeCtrl.text.trim(),
                  'categoria': categoria,
                  'quantidadeComprada': qtd,
                  'quantidadeAtual': qtd,
                  'precoPacotePago': preco,
                  'codigoBarrasEan': codigoBarrasCtrl.text.trim(),
                });
                if (!ctx.mounted) return;
                Navigator.pop(ctx);
                await _carregarDados();
              },
              child: const Text('Salvar Insumo'),
            ),
          ],
        ),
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

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDlgState) => AlertDialog(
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
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
            ElevatedButton(
              onPressed: () async {
                final updated = Map<String, dynamic>.from(filamento);
                updated['marca'] = marcaCtrl.text.trim();
                updated['material'] = matCtrl.text.trim();
                updated['corNome'] = corCtrl.text.trim();
                updated['corHex'] = selectedCorHex;
                updated['pesoInicialGramas'] =
                    NumberParser.parseDouble(pesoInicialCtrl.text, 1000.0);
                updated['pesoAtualGramas'] =
                    NumberParser.parseDouble(pesoAtualCtrl.text, 0.0);
                updated['precoPago'] =
                    NumberParser.parseDouble(precoCtrl.text, 100.0);
                updated['alertaEstoqueMinimoGramas'] =
                    NumberParser.parseDouble(alertaCtrl.text, 150.0);
                updated['codigoBarrasEan'] = codigoBarrasCtrl.text.trim();

                await DbHelper.update('filamentos', updated, filamento['id']);
                if (!ctx.mounted) return;
                Navigator.pop(ctx);
                await _carregarDados();
              },
              child: const Text('Salvar Alterações'),
            ),
          ],
        ),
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

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDlgState) => AlertDialog(
          title: const Text('Editar Insumo / Embalagem'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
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
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
            ElevatedButton(
              onPressed: () async {
                final updated = Map<String, dynamic>.from(insumo);
                updated['nome'] = nomeCtrl.text.trim();
                updated['categoria'] = categoria;
                updated['quantidadeComprada'] = NumberParser.parseInt(qtdCompCtrl.text, 1);
                updated['quantidadeAtual'] = NumberParser.parseInt(qtdAtualCtrl.text, 0);
                updated['precoPacotePago'] =
                    NumberParser.parseDouble(precoCtrl.text, 0.0);
                updated['codigoBarrasEan'] = codigoBarrasCtrl.text.trim();

                await DbHelper.update('insumos', updated, insumo['id']);
                if (!ctx.mounted) return;
                Navigator.pop(ctx);
                await _carregarDados();
              },
              child: const Text('Salvar Alterações'),
            ),
          ],
        ),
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
                        if (!ctx.mounted) return;
                        Navigator.pop(ctx);
                        await _carregarDados();
                        if (mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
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

    await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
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
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
          ElevatedButton.icon(
            onPressed: () async {
              final potencia = NumberParser.parseInt(potenciaCtrl.text, 150);
              final valorAq = NumberParser.parseDouble(valorAquisicaoCtrl.text, 2500.0);
              final vidaUtil = NumberParser.parseInt(vidaUtilCtrl.text, 3000);
              final manutencao = NumberParser.parseDouble(manutencaoCtrl.text, 0.80);

              final data = {
                'nome': nomeCtrl.text.trim().isEmpty ? 'Impressora 3D' : nomeCtrl.text.trim(),
                'potenciaWatts': potencia,
                'valorAquisicao': valorAq,
                'vidaUtilHoras': vidaUtil,
                'custoManutencaoHora': manutencao,
                'fornecedorOndeComprou': fornecedorCtrl.text.trim(),
                'linkCompra': linkCtrl.text.trim(),
                'observacoes': obsCtrl.text.trim(),
              };

              if (isEdicao) {
                await DbHelper.update('impressoras', data, impressoraExistente['id']);
              } else {
                await DbHelper.insert('impressoras', data);
              }

              if (!ctx.mounted) return;
              Navigator.pop(ctx);
              await _carregarDados();

              if (mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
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
      ),
    );
  }

  Future<void> _excluirImpressora(String id, String nome) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Excluir Impressora?'),
        content: Text('Deseja realmente remover "$nome" do cadastro?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red, foregroundColor: Colors.white),
            child: const Text('Excluir'),
          ),
        ],
      ),
    );
    if (confirm == true) {
      await DbHelper.delete('impressoras', id);
      await _carregarDados();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Impressora "$nome" removida.'), backgroundColor: Colors.red),
        );
      }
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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Estoque & Equipamentos'),
        backgroundColor: const Color(0xFF4F46E5),
        foregroundColor: Colors.white,
        actions: [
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
          labelColor: Colors.white,
          unselectedLabelColor: Colors.white70,
          indicatorColor: Colors.white,
          tabs: const [
            Tab(text: 'Filamentos'),
            Tab(text: 'Insumos'),
            Tab(text: 'Impressoras 3D'),
          ],
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _onFabPressed,
        backgroundColor: const Color(0xFF4F46E5),
        foregroundColor: Colors.white,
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

  Widget _buildListaFilamentos() {
    return ListView.builder(
      padding: const EdgeInsets.all(16),
      itemCount: _filamentos.length,
      itemBuilder: (context, index) {
        final f = _filamentos[index];
        final pesoInicial = (f['pesoInicialGramas'] as num?)?.toDouble() ?? 1000.0;
        final pesoAtual = (f['pesoAtualGramas'] as num?)?.toDouble() ?? 0.0;
        final preco = (f['precoPago'] as num?)?.toDouble() ?? 100.0;
        final alertaMin = (f['alertaEstoqueMinimoGramas'] as num?)?.toDouble() ?? 150.0;

        final percent = (pesoAtual / pesoInicial).clamp(0.0, 1.0);
        final isBaixo = pesoAtual <= alertaMin;
        final custoGrama = pesoInicial > 0 ? (preco / pesoInicial) : 0.10;

        return Card(
          margin: const EdgeInsets.only(bottom: 12),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(color: isBaixo ? Colors.red : const Color(0xFFE5E7EB)),
          ),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    FilamentColorDot(
                      hex: f['corHex']?.toString(),
                      size: 24,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        '${f['corNome']} • ${f['material']}',
                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                      ),
                    ),
                    if (isBaixo)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(color: Colors.red[50], borderRadius: BorderRadius.circular(12)),
                        child: const Text('Estoque Baixo!', style: TextStyle(color: Colors.red, fontSize: 11, fontWeight: FontWeight.bold)),
                      ),
                    IconButton(
                      tooltip: 'Editar filamento',
                      icon: const Icon(Icons.edit_outlined, size: 20, color: Color(0xFF4F46E5)),
                      onPressed: () => _editarFilamento(f),
                    ),
                    IconButton(
                      tooltip: 'Excluir filamento',
                      icon: const Icon(Icons.delete_outline, size: 20, color: Colors.red),
                      onPressed: () async {
                        await DbHelper.delete('filamentos', f['id']);
                        await _carregarDados();
                      },
                    ),
                  ],
                ),
                Text(
                  '${f['marca']} | ${FilamentColorUtils.toHex(FilamentColorUtils.parseHex(f['corHex']?.toString()))} | Custo: ${_currencyFormat.format(custoGrama)} / grama'
                  '${(f['codigoBarrasEan'] ?? '').toString().isNotEmpty ? ' | Cód: ${f['codigoBarrasEan']}' : ''}',
                  style: const TextStyle(color: Colors.grey, fontSize: 13),
                ),
                const SizedBox(height: 12),
                LinearProgressIndicator(
                  value: percent,
                  minHeight: 8,
                  borderRadius: BorderRadius.circular(4),
                  backgroundColor: const Color(0xFFEEF2FF),
                  color: isBaixo ? Colors.red : const Color(0xFF4F46E5),
                ),
                const SizedBox(height: 8),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text('Saldo: ${pesoAtual.toStringAsFixed(2)}g / ${pesoInicial.toInt()}g', style: const TextStyle(fontWeight: FontWeight.w600)),
                    Text('${(percent * 100).toInt()}% restante', style: TextStyle(color: Colors.grey[600], fontSize: 12)),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildListaInsumos() {
    if (_insumos.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.inventory_2_outlined, size: 64, color: Colors.grey[400]),
            const SizedBox(height: 12),
            const Text('Nenhum insumo cadastrado no estoque.'),
          ],
        ),
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.all(16),
      itemCount: _insumos.length,
      itemBuilder: (context, index) {
        final ins = _insumos[index];
        final qtdAtual = (ins['quantidadeAtual'] as num?)?.toInt() ?? 0;
        final preco = (ins['precoPacotePago'] as num?)?.toDouble() ?? 0.0;
        final qtdComp = (ins['quantidadeComprada'] as num?)?.toInt() ?? 1;
        final baseQtd = qtdComp > 0 ? qtdComp : 1;
        final custoUnit = preco / baseQtd;
        final percent = (qtdAtual / baseQtd).clamp(0.0, 1.0);
        final isBaixo = qtdAtual <= 0 || percent <= 0.15;
        final valorEmEstoque = qtdAtual * custoUnit;

        return Card(
          margin: const EdgeInsets.only(bottom: 12),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(color: isBaixo ? Colors.red : const Color(0xFFE5E7EB)),
          ),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Text(
                        ins['nome'] ?? '',
                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                      ),
                    ),
                    if (isBaixo)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: Colors.red[50],
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          qtdAtual <= 0 ? 'Sem Estoque!' : 'Estoque Baixo!',
                          style: const TextStyle(
                            color: Colors.red,
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    IconButton(
                      tooltip: 'Editar insumo',
                      icon: const Icon(Icons.edit_outlined, size: 20, color: Color(0xFF4F46E5)),
                      onPressed: () => _editarInsumo(ins),
                    ),
                    IconButton(
                      tooltip: 'Excluir insumo',
                      icon: const Icon(Icons.delete_outline, size: 20, color: Colors.red),
                      onPressed: () async {
                        await DbHelper.delete('insumos', ins['id']);
                        await _carregarDados();
                      },
                    ),
                  ],
                ),
                Text(
                  '${ins['categoria']} | Custo: ${_currencyFormat.format(custoUnit)} / un'
                  '${(ins['codigoBarrasEan'] ?? '').toString().isNotEmpty ? ' | Cód: ${ins['codigoBarrasEan']}' : ''}',
                  style: const TextStyle(color: Colors.grey, fontSize: 13),
                ),
                const SizedBox(height: 12),
                LinearProgressIndicator(
                  value: percent,
                  minHeight: 8,
                  borderRadius: BorderRadius.circular(4),
                  backgroundColor: const Color(0xFFEEF2FF),
                  color: isBaixo ? Colors.red : const Color(0xFF4F46E5),
                ),
                const SizedBox(height: 8),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Saldo: $qtdAtual un / $qtdComp un',
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    Text(
                      '${(percent * 100).toInt()}% restante',
                      style: TextStyle(color: Colors.grey[600], fontSize: 12),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Custo em estoque: ${_currencyFormat.format(valorEmEstoque)}',
                      style: TextStyle(
                        color: Colors.grey[700],
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    OutlinedButton.icon(
                      onPressed: qtdAtual > 0 ? () => _darBaixaManualInsumo(ins) : null,
                      icon: const Icon(Icons.remove_shopping_cart_outlined, size: 16),
                      label: const Text('Dar baixa'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: const Color(0xFF4F46E5),
                        side: BorderSide(
                          color: qtdAtual > 0 ? const Color(0xFF4F46E5) : Colors.grey.shade300,
                        ),
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                        visualDensity: VisualDensity.compact,
                      ),
                    ),
                  ],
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
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.precision_manufacturing_outlined, size: 64, color: Colors.grey[400]),
            const SizedBox(height: 12),
            const Text('Nenhuma impressora 3D cadastrada.'),
            const SizedBox(height: 8),
            ElevatedButton(
              onPressed: _adicionarNovaImpressora,
              child: const Text('Cadastrar Primeira Impressora'),
            ),
          ],
        ),
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.all(16),
      itemCount: _impressoras.length,
      itemBuilder: (context, index) {
        final imp = _impressoras[index];
        final potencia = (imp['potenciaWatts'] as num?)?.toInt() ?? 150;
        final valorAq = (imp['valorAquisicao'] as num?)?.toDouble() ?? 2500.0;
        final vidaUtil = (imp['vidaUtilHoras'] as num?)?.toInt() ?? 3000;
        final manutencao = (imp['custoManutencaoHora'] as num?)?.toDouble() ?? 0.80;

        final amortizacaoHora = vidaUtil > 0 ? (valorAq / vidaUtil) : 0.0;
        final custoHoraTotal = amortizacaoHora + manutencao;

        return Card(
          margin: const EdgeInsets.only(bottom: 14),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: const BorderSide(color: Color(0xFFE5E7EB)),
          ),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Cabeçalho com nome + botões ações
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: const Color(0xFFEEF2FF),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Icon(
                        Icons.precision_manufacturing_rounded,
                        color: Color(0xFF4F46E5),
                        size: 22,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        imp['nome'] ?? 'Impressora',
                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(
                        color: const Color(0xFFEEF2FF),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        '$potencia W',
                        style: const TextStyle(
                          color: Color(0xFF4F46E5),
                          fontWeight: FontWeight.bold,
                          fontSize: 12,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Editar impressora',
                      icon: const Icon(Icons.edit_outlined, size: 20, color: Color(0xFF4F46E5)),
                      onPressed: () => _adicionarNovaImpressora(imp),
                    ),
                    IconButton(
                      tooltip: 'Excluir impressora',
                      icon: const Icon(Icons.delete_outline, size: 20, color: Colors.red),
                      onPressed: () => _excluirImpressora(imp['id'], imp['nome'] ?? 'Impressora'),
                    ),
                  ],
                ),
                // Observações
                if ((imp['observacoes'] ?? '').toString().isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    imp['observacoes'],
                    style: const TextStyle(color: Color(0xFF6B7280), fontSize: 13),
                  ),
                ],
                if ((imp['fornecedorOndeComprou'] ?? '').toString().isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    '🏪 ${imp['fornecedorOndeComprou']}',
                    style: const TextStyle(color: Color(0xFF9CA3AF), fontSize: 12),
                  ),
                ],
                const SizedBox(height: 12),
                // Métricas financeiras
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
                    borderRadius: BorderRadius.circular(12),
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
              ],
            ),
          ),
        );
      },
    );
  }
}

// Widget auxiliar para estatísticas da impressora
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
            color: highlight ? const Color(0xFF4F46E5) : Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.5),
            fontWeight: highlight ? FontWeight.bold : FontWeight.normal,
          ),
        ),
        Text(
          value,
          style: TextStyle(
            fontWeight: FontWeight.w700,
            fontSize: highlight ? 14 : 13,
            color: highlight ? const Color(0xFF4F46E5) : Theme.of(context).colorScheme.onSurface,
          ),
        ),
      ],
    );
  }
}
