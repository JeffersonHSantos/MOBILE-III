import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import '../database/db_helper.dart';
import '../services/bundle_service.dart';
import '../services/cloud_sync_service.dart';
import '../services/insumo_catalog_service.dart';
import '../utils/number_parser.dart';

Future<String?> showBarcodeScannerModal(BuildContext context) async {
  return showDialog<String>(
    context: context,
    builder: (ctx) => const _BarcodeScannerDialog(),
  );
}

/// Busca o código lido no estoque (Insumos, Produtos e Filamentos) e abre o modal
/// de ação (Dar Entrada / Dar Baixa). Retorna `true` se o estoque foi alterado.
Future<bool> handleScannedInventoryCode(
  BuildContext context,
  String code,
) async {
  final cleanCode = code.trim();
  if (cleanCode.isEmpty) return false;

  final match = await DbHelper.buscarItemPorCodigo(cleanCode);
  if (!context.mounted) return false;

  if (match == null) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Nenhum item encontrado no estoque com o código "$cleanCode".'),
        backgroundColor: const Color(0xFFD97706),
      ),
    );
    return false;
  }

  final tipo = match['tipo'] as String;
  final item = Map<String, dynamic>.from(match['item'] as Map);
  final currency = NumberFormat.currency(locale: 'pt_BR', symbol: 'R\$');

  String titulo = '';
  String subtitulo = '';
  String saldoTexto = '';
  bool podeDarBaixa = tipo != 'FILAMENTO';
  bool semSaldoParaBaixa = false;

  if (tipo == 'INSUMO') {
    final qtdAtual = (item['quantidadeAtual'] as num?)?.toInt() ?? 0;
    final qtdComp = (item['quantidadeComprada'] as num?)?.toInt() ?? 1;
    final custoUnit = InsumoCatalogService.unitCost(item);
    final isAcessorio = InsumoCatalogService.isCatalogAccessory(item);
    final precoAvulso = InsumoCatalogService.effectiveSellingPrice(item);
    titulo = (item['nome'] ?? 'Insumo').toString();
    subtitulo = isAcessorio
        ? 'ACESSORIO • Preço avulso: ${currency.format(precoAvulso)}/un (Custo: ${currency.format(custoUnit)})'
        : '${item['categoria'] ?? 'INSUMO'} • Custo: ${currency.format(custoUnit)}/un';
    saldoTexto = 'Saldo atual: $qtdAtual un / $qtdComp un';
    semSaldoParaBaixa = qtdAtual <= 0;
  } else if (tipo == 'PRODUTO') {
    final estoque = (item['estoqueProntoUnidades'] as num?)?.toInt() ?? 0;
    final preco = (item['precoVendaSugerido'] as num?)?.toDouble() ?? 0.0;
    titulo = (item['nome'] ?? 'Produto').toString();
    subtitulo = 'Preço sugerido: ${currency.format(preco)}/un';
    saldoTexto = 'Saldo em prateleira: $estoque un';
    semSaldoParaBaixa = estoque <= 0;
  } else {
    final pesoAtual = (item['pesoAtualGramas'] as num?)?.toDouble() ?? 0.0;
    final pesoInicial = (item['pesoInicialGramas'] as num?)?.toDouble() ?? 1000.0;
    titulo = '${item['marca'] ?? ''} • ${item['corNome'] ?? 'Filamento'}'.trim();
    subtitulo = 'Material: ${item['material'] ?? 'PLA'}';
    saldoTexto = 'Saldo atual: ${pesoAtual.toStringAsFixed(2)}g / ${pesoInicial.toInt()}g';
  }

  final acao = await showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Row(
        children: [
          const Icon(Icons.qr_code_2_rounded, color: Color(0xFF4F46E5)),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              tipo == 'INSUMO'
                  ? 'Insumo Encontrado'
                  : tipo == 'PRODUTO'
                      ? 'Produto Encontrado'
                      : 'Filamento Encontrado',
            ),
          ),
        ],
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: const Color(0xFFEEF2FF),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Text(
              'Código: $cleanCode',
              style: const TextStyle(
                color: Color(0xFF4F46E5),
                fontWeight: FontWeight.w600,
                fontSize: 12,
              ),
            ),
          ),
          const SizedBox(height: 10),
          Text(
            titulo,
            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
          ),
          const SizedBox(height: 4),
          Text(
            subtitulo,
            style: const TextStyle(color: Colors.grey, fontSize: 13),
          ),
          const SizedBox(height: 6),
          Text(
            saldoTexto,
            style: const TextStyle(
              fontWeight: FontWeight.w700,
              color: Color(0xFF1E1B4B),
              fontSize: 14,
            ),
          ),
          const SizedBox(height: 12),
          const Text(
            'O que deseja fazer com este item?',
            style: TextStyle(fontSize: 13),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('Fechar'),
        ),
        ElevatedButton.icon(
          onPressed: () => Navigator.pop(ctx, 'ENTRADA'),
          icon: const Icon(Icons.add_box_rounded, size: 18),
          label: const Text('Dar Entrada'),
          style: ElevatedButton.styleFrom(
            backgroundColor: const Color(0xFF16A34A),
            foregroundColor: Colors.white,
          ),
        ),
        if (podeDarBaixa)
          ElevatedButton.icon(
            onPressed: semSaldoParaBaixa ? null : () => Navigator.pop(ctx, 'BAIXA'),
            icon: const Icon(Icons.remove_shopping_cart_outlined, size: 18),
            label: const Text('Dar Baixa'),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF4F46E5),
              foregroundColor: Colors.white,
            ),
          ),
      ],
    ),
  );

  if (acao == null || !context.mounted) return false;

  if (acao == 'ENTRADA') {
    return _abrirModalEntradaItem(context, tipo, item, currency);
  } else if (acao == 'BAIXA' && podeDarBaixa) {
    return _abrirModalBaixaItem(context, tipo, item, currency);
  }
  return false;
}

Future<bool> _abrirModalEntradaItem(
  BuildContext context,
  String tipo,
  Map<String, dynamic> item,
  NumberFormat currency,
) async {
  bool alterado = false;

  if (tipo == 'FILAMENTO') {
    final nome = '${item['marca'] ?? ''} ${item['corNome'] ?? 'Filamento'}'.trim();
    final pesoAtual = (item['pesoAtualGramas'] as num?)?.toDouble() ?? 0.0;
    final pesoCtrl = TextEditingController(text: '1000');

    await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Dar Entrada • Filamento'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(nome, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
            const SizedBox(height: 4),
            Text(
              'Saldo atual: ${pesoAtual.toStringAsFixed(2)}g',
              style: const TextStyle(color: Colors.grey, fontSize: 13),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: pesoCtrl,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(
                labelText: 'Peso para adicionar (g)',
                border: OutlineInputBorder(),
                suffixText: 'g',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
          ElevatedButton.icon(
            onPressed: () async {
              final peso = NumberParser.parseDouble(pesoCtrl.text, 0.0);
              if (peso <= 0) return;
              await DbHelper.darEntradaEstoqueFilamento(
                filamentoId: item['id'],
                pesoGramas: peso,
              );
              CloudSyncService.dataVersion.value++;
              alterado = true;
              if (!ctx.mounted) return;
              Navigator.pop(ctx);
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text('+${peso.toStringAsFixed(0)}g adicionados em "$nome"!'),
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
    return alterado;
  }

  final isInsumo = tipo == 'INSUMO';
  final nome = (item['nome'] ?? (isInsumo ? 'Insumo' : 'Produto')).toString();

  if (!isInsumo && BundleService.isKitProduct(item)) {
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Conjunto (Kit) no Catálogo'),
        content: Text(
          '"$nome" é um Conjunto composto por outras peças/acessórios. O estoque dele é calculado automaticamente a partir dos componentes individuais.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Entendi')),
        ],
      ),
    );
    return false;
  }

  final saldoAtual = isInsumo
      ? ((item['quantidadeAtual'] as num?)?.toInt() ?? 0)
      : ((item['estoqueProntoUnidades'] as num?)?.toInt() ?? 0);
  final qtdComp = (item['quantidadeComprada'] as num?)?.toInt() ?? 1;
  final precoPacote = (item['precoPacotePago'] as num?)?.toDouble() ?? 0.0;
  final custoUnit = isInsumo && qtdComp > 0 ? (precoPacote / qtdComp) : 0.0;

  // Carrega receita de filamentos e insumos quando for entrada de Produto do Catálogo
  final int pecasMesa = isInsumo
      ? 1
      : ((item['quantidadePecasNaMesa'] as num?)?.toInt() ?? 1).clamp(1, 9999);
  final double pesoPurgaMesa =
      isInsumo ? 0.0 : ((item['pesoPurgaSuporteGramas'] as num?)?.toDouble() ?? 0.0);
  final List<({String filamentoId, double pesoMesa})> receitaFils = [];
  final List<({String insumoId, int qtdMesa})> receitaIns = [];
  List<Map<String, dynamic>> allFils = const [];
  if (!isInsumo) {
    final prodId = item['id']?.toString() ?? '';
    final allProdFils = await DbHelper.getAll('produto_filamentos');
    final prodFils = allProdFils.where((pf) => pf['produtoId']?.toString() == prodId).toList();
    final allProdIns = await DbHelper.getAll('produto_insumos');
    final prodIns = allProdIns.where((pi) => pi['produtoId']?.toString() == prodId).toList();
    allFils = await DbHelper.getAll('filamentos');
    if (!context.mounted) return false;

    if (prodFils.isNotEmpty) {
      for (final pf in prodFils) {
        final fId = pf['filamentoId']?.toString() ?? '';
        final p = (pf['pesoUtilizadoGramas'] as num?)?.toDouble() ?? 0.0;
        if (fId.isNotEmpty && !fId.startsWith('manual_') && p > 0) {
          receitaFils.add((filamentoId: fId, pesoMesa: p));
        }
      }
    } else {
      final extra = BundleService.parseExtra(item);
      if (extra['filamentosSnapshot'] is List) {
        for (final raw in (extra['filamentosSnapshot'] as List)) {
          if (raw is! Map) continue;
          final fId = raw['filamentoId']?.toString() ?? '';
          final p = (raw['pesoGramas'] as num?)?.toDouble() ?? 0.0;
          if (fId.isNotEmpty && !fId.startsWith('manual_') && p > 0) {
            receitaFils.add((filamentoId: fId, pesoMesa: p));
          }
        }
      }
    }
    for (final pi in prodIns) {
      final insId = pi['insumoId']?.toString() ?? '';
      final q = (pi['quantidadeUtilizada'] as num?)?.toInt() ?? 0;
      if (insId.isNotEmpty && q > 0) {
        receitaIns.add((insumoId: insId, qtdMesa: q));
      }
    }
  }

  final hasReceitaProduto = !isInsumo && (receitaFils.isNotEmpty || receitaIns.isNotEmpty);
  bool darBaixaReceita = hasReceitaProduto;
  final qtdCtrl = TextEditingController(text: '1');
  final valorPagoCtrl = TextEditingController(text: custoUnit.toStringAsFixed(2));

  Map<String, double> calcBaixaFils(int qtd) {
    if (qtd <= 0 || receitaFils.isEmpty) return {};
    return DbHelper.distribuirBaixaFilamentosComPurga(
      slotsVinculados: receitaFils,
      pesoPurgaMesa: pesoPurgaMesa,
      fatorMultiplicador: qtd / pecasMesa,
    );
  }

  Map<String, int> calcBaixaIns(int qtd) {
    if (qtd <= 0 || receitaIns.isEmpty) return {};
    final fator = qtd / pecasMesa;
    final out = <String, int>{};
    for (final r in receitaIns) {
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
        final qtd = NumberParser.parseInt(qtdCtrl.text, 0).clamp(0, 999999);
        final mapaFils = hasReceitaProduto ? calcBaixaFils(qtd) : const <String, double>{};
        final planFils = hasReceitaProduto
            ? DbHelper.planFilamentDeduction(
                demandaPorFilamentoId: mapaFils,
                filamentosEstoque: allFils,
                permitirCascataMesmaCor: true,
              )
            : null;
        final totalG = mapaFils.values.fold<double>(0.0, (s, g) => s + g);

        return AlertDialog(
          title: Text('Dar Entrada • ${isInsumo ? 'Insumo' : 'Produto'}'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(nome, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                const SizedBox(height: 4),
                Text(
                  'Saldo atual: $saldoAtual un${isInsumo ? ' • Custo atual: ${currency.format(custoUnit)}/un' : ''}',
                  style: const TextStyle(color: Colors.grey, fontSize: 13),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: qtdCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Quantidade para adicionar (un)',
                    border: OutlineInputBorder(),
                  ),
                  onChanged: (val) {
                    final q = NumberParser.parseInt(val, 0);
                    if (isInsumo && q > 0) {
                      valorPagoCtrl.text = (q * custoUnit).toStringAsFixed(2);
                    }
                    setDlgState(() {});
                  },
                ),
                if (isInsumo) ...[
                  const SizedBox(height: 10),
                  TextFormField(
                    controller: valorPagoCtrl,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(
                      labelText: 'Valor pago nesta entrada (R\$)',
                      border: OutlineInputBorder(),
                      prefixText: 'R\$ ',
                    ),
                  ),
                ],
                if (hasReceitaProduto) ...[
                  const SizedBox(height: 10),
                  CheckboxListTile(
                    key: const Key('chk_baixa_filamento_scanner'),
                    value: darBaixaReceita,
                    onChanged: (v) => setDlgState(() => darBaixaReceita = v ?? false),
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    controlAffinity: ListTileControlAffinity.leading,
                    title: const Text(
                      'Dar baixa proporcional nos filamentos/insumos usados',
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                    ),
                    subtitle: Text(
                      darBaixaReceita && totalG > 0
                          ? 'Abaterá -${totalG.toStringAsFixed(2)}g dos carretéis vinculados'
                          : 'Apenas ajusta o saldo de prateleira.',
                      style: const TextStyle(fontSize: 11.5),
                    ),
                  ),
                  if (darBaixaReceita && planFils != null && planFils.insuficientes.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        'Atenção: faltam ${planFils.totalFaltante.toStringAsFixed(2)}g no estoque de filamentos!',
                        style: const TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: Colors.redAccent,
                        ),
                      ),
                    ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
            ElevatedButton.icon(
              onPressed: qtd <= 0
                  ? null
                  : () async {
                      double totalGramasBaixadas = 0.0;
                      if (isInsumo) {
                        final valorAdicional = NumberParser.parseDouble(valorPagoCtrl.text, 0.0);
                        await DbHelper.darEntradaEstoqueInsumo(
                          insumoId: item['id'],
                          quantidade: qtd,
                          valorPagoAdicional: valorAdicional > 0 ? valorAdicional : null,
                        );
                      } else {
                        await DbHelper.darEntradaEstoqueProduto(
                          produtoId: item['id'],
                          quantidade: qtd,
                        );
                        if (darBaixaReceita) {
                          final mapaF = calcBaixaFils(qtd);
                          if (mapaF.isNotEmpty) {
                            final res = await DbHelper.darBaixaEstoqueFilamentosComCascata(
                              demandaPorFilamentoId: mapaF,
                              permitirCascataMesmaCor: true,
                            );
                            totalGramasBaixadas = res.totalDescontado;
                          }
                          for (final entry in calcBaixaIns(qtd).entries) {
                            await DbHelper.darBaixaEstoqueInsumo(
                              insumoId: entry.key,
                              quantidade: entry.value,
                            );
                          }
                        }
                      }
                      CloudSyncService.dataVersion.value++;
                      alterado = true;
                      if (!ctx.mounted) return;
                      Navigator.pop(ctx);
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              totalGramasBaixadas > 0
                                  ? '+$qtd un adicionadas ao estoque de "$nome" (-${totalGramasBaixadas.toStringAsFixed(2)}g de filamento)!'
                                  : '+$qtd un adicionadas ao estoque de "$nome"!',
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

  return alterado;
}

Future<bool> _abrirModalBaixaItem(
  BuildContext context,
  String tipo,
  Map<String, dynamic> item,
  NumberFormat currency,
) async {
  bool alterado = false;
  final isInsumo = tipo == 'INSUMO';
  final nome = (item['nome'] ?? (isInsumo ? 'Insumo' : 'Produto')).toString();
  final saldoAtual = isInsumo
      ? ((item['quantidadeAtual'] as num?)?.toInt() ?? 0)
      : ((item['estoqueProntoUnidades'] as num?)?.toInt() ?? 0);

  if (saldoAtual <= 0) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('"$nome" está sem saldo em estoque para dar baixa.'),
        backgroundColor: const Color(0xFFD97706),
      ),
    );
    return false;
  }

  final isAcessorio = isInsumo && InsumoCatalogService.isCatalogAccessory(item);
  final double custoMinUnit = isInsumo ? InsumoCatalogService.minimumSellingPrice(item) : 0.0;
  final double valorUnitBase;
  if (isInsumo) {
    valorUnitBase = isAcessorio
        ? InsumoCatalogService.effectiveSellingPrice(item)
        : InsumoCatalogService.unitCost(item);
  } else {
    valorUnitBase = (item['precoVendaSugerido'] as num?)?.toDouble() ?? 0.0;
  }

  final qtdCtrl = TextEditingController(text: '1');
  final valorVendaCtrl = TextEditingController(text: valorUnitBase.toStringAsFixed(2));
  final obsCtrl = TextEditingController(text: 'Venda via leitor QR/Código');
  bool registrarNoCaixa = true;

  await showDialog(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (context, setDlgState) {
        final qtdInformada = NumberParser.parseInt(qtdCtrl.text, 0);
        final excedeSaldo = qtdInformada > saldoAtual;
        final valorDigitado = NumberParser.parseDouble(valorVendaCtrl.text, 0.0);
        final minimoTotal = double.parse((qtdInformada * custoMinUnit).toStringAsFixed(2));
        final abaixoDoCusto = isAcessorio && registrarNoCaixa && qtdInformada > 0 && valorDigitado + 0.0001 < minimoTotal;
        final invalido = qtdInformada <= 0 || excedeSaldo || abaixoDoCusto;
        final totalBase = qtdInformada > 0 ? (qtdInformada * valorUnitBase) : 0.0;

        return AlertDialog(
          title: Row(
            children: [
              const Icon(Icons.remove_shopping_cart_outlined, color: Color(0xFF4F46E5)),
              const SizedBox(width: 8),
              Expanded(child: Text('Dar Baixa • ${isInsumo ? 'Insumo' : 'Produto'}')),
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
                  'Saldo atual: $saldoAtual un • ${isInsumo ? 'Custo' : 'Preço'}: ${currency.format(valorUnitBase)}/un',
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
                        ? 'Máximo disponível: $saldoAtual un'
                        : (qtdInformada <= 0 ? 'Informe uma quantidade válida' : null),
                  ),
                  onChanged: (val) {
                    final q = NumberParser.parseInt(val, 0);
                    if (q > 0) {
                      valorVendaCtrl.text = (q * valorUnitBase).toStringAsFixed(2);
                    }
                    setDlgState(() {});
                  },
                ),
                const SizedBox(height: 8),
                Text(
                  '${isInsumo ? 'Custo dos itens' : 'Valor sugerido'}: ${currency.format(totalBase)}',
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
                  title: const Text('Lançar venda no Caixa'),
                  subtitle: const Text('Registra entrada financeira no módulo Caixa'),
                  onChanged: (val) {
                    setDlgState(() => registrarNoCaixa = val ?? false);
                  },
                ),
                if (registrarNoCaixa) ...[
                  const SizedBox(height: 8),
                  TextFormField(
                    controller: valorVendaCtrl,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(
                      labelText: 'Valor total da venda (R\$)',
                      border: const OutlineInputBorder(),
                      prefixText: 'R\$ ',
                      helperText: isAcessorio && qtdInformada > 0
                          ? 'Mínimo permitido (custo): ${currency.format(minimoTotal)}'
                          : null,
                      errorText: abaixoDoCusto
                          ? 'Não pode ficar abaixo do custo (${currency.format(minimoTotal)})'
                          : null,
                    ),
                    onChanged: (_) => setDlgState(() {}),
                  ),
                  if (isInsumo) ...[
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
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
            ElevatedButton.icon(
              onPressed: invalido
                  ? null
                  : () async {
                      final valorVenda = registrarNoCaixa
                          ? NumberParser.parseDouble(valorVendaCtrl.text, 0.0)
                          : 0.0;
                      if (isInsumo) {
                        await DbHelper.darBaixaManualInsumo(
                          insumoId: item['id'],
                          insumoNome: nome,
                          quantidade: qtdInformada,
                          registrarVendaNoCaixa: registrarNoCaixa,
                          valorVendaTotal: valorVenda,
                          observacoes: obsCtrl.text.trim(),
                        );
                      } else {
                        await DbHelper.darBaixaVendaProduto(
                          produtoId: item['id'],
                          produtoNome: nome,
                          quantidade: qtdInformada,
                          valorTotalVenda: valorVenda,
                          registrarVendaNoCaixa: registrarNoCaixa,
                        );
                      }
                      CloudSyncService.dataVersion.value++;
                      alterado = true;
                      if (!ctx.mounted) return;
                      Navigator.pop(ctx);
                      if (context.mounted) {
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

  return alterado;
}

class _BarcodeScannerDialog extends StatefulWidget {
  const _BarcodeScannerDialog();

  @override
  State<_BarcodeScannerDialog> createState() => _BarcodeScannerDialogState();
}

class _BarcodeScannerDialogState extends State<_BarcodeScannerDialog> {
  final _manualCtrl = TextEditingController();
  final _scannerController = MobileScannerController();
  bool _detected = false;

  @override
  void dispose() {
    _scannerController.dispose();
    _manualCtrl.dispose();
    super.dispose();
  }

  void _confirmCode(String raw) {
    final clean = raw.trim();
    if (clean.isEmpty || _detected) return;
    _detected = true;
    Navigator.pop(context, clean);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Leitor de Código de Barras / QR'),
      content: SizedBox(
        width: 340,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              height: 220,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: MobileScanner(
                  controller: _scannerController,
                  onDetect: (capture) {
                    if (_detected) return;
                    for (final barcode in capture.barcodes) {
                      final raw = barcode.rawValue?.trim();
                      if (raw != null && raw.isNotEmpty) {
                        _confirmCode(raw);
                        return;
                      }
                    }
                  },
                ),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _manualCtrl,
              decoration: const InputDecoration(
                labelText: 'Ou digite o código manualmente',
                border: OutlineInputBorder(),
              ),
              onSubmitted: _confirmCode,
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancelar'),
        ),
        ElevatedButton(
          onPressed: () => _confirmCode(_manualCtrl.text),
          child: const Text('Confirmar Código'),
        ),
      ],
    );
  }
}
