import 'dart:convert';
import 'package:intl/intl.dart';

import 'company_settings_service.dart';
import 'order_workflow_service.dart';
import 'pix_service.dart';
import 'public_quote_service.dart';

enum WhatsAppChargeType {
  sinal,
  saldoRestante,
  valorTotal,
  lembreteVencimento,
}

enum ShoppingItemUrgency {
  critico,
  baixo,
}

class StockShoppingItem {
  final String id;
  final bool isFilament;
  final String titulo;
  final String subtitulo;
  final String? corHex;
  final double estoqueAtual;
  final double estoqueMinimo;
  final double demandaFila;
  final double saldoProjetado;
  final int quantidadeComprarPacotes;
  final double tamanhoPacote;
  final double precoUnitarioPacote;
  final double custoEstimado;
  final ShoppingItemUrgency urgencia;
  final String? fornecedor;
  final String? linkCompra;
  final String motivoResumo;

  const StockShoppingItem({
    required this.id,
    required this.isFilament,
    required this.titulo,
    required this.subtitulo,
    this.corHex,
    required this.estoqueAtual,
    required this.estoqueMinimo,
    required this.demandaFila,
    required this.saldoProjetado,
    required this.quantidadeComprarPacotes,
    required this.tamanhoPacote,
    required this.precoUnitarioPacote,
    required this.custoEstimado,
    required this.urgencia,
    this.fornecedor,
    this.linkCompra,
    required this.motivoResumo,
  });
}

class StockShoppingListReport {
  final List<StockShoppingItem> itens;

  const StockShoppingListReport(this.itens);

  int get totalItens => itens.length;
  int get totalCriticos =>
      itens.where((i) => i.urgencia == ShoppingItemUrgency.critico).length;
  int get totalFilamentos => itens.where((i) => i.isFilament).length;
  int get totalInsumos => itens.where((i) => !i.isFilament).length;
  double get custoTotalEstimado =>
      itens.fold<double>(0.0, (acc, item) => acc + item.custoEstimado);
  bool get isEmpty => itens.isEmpty;
}

/// Serviço com utilitários comerciais de alto impacto:
/// - Cobrança rápida e lembrete de vencimento no WhatsApp (com Pix Copia e Cola + InfinitePay)
/// - Detecção de orçamentos próximos do vencimento
/// - Lista de Compras automática de Filamentos e Insumos (estoque mínimo + demanda da fila ativa)
class CommercialToolsService {
  static final _currency = NumberFormat.currency(locale: 'pt_BR', symbol: 'R\$');
  static final _dateFmt = DateFormat('dd/MM/yyyy');

  /// Retorna quantos dias faltam para o orçamento vencer (0 = hoje, negativo = já venceu).
  static int? daysUntilExpiration(Map<String, dynamic> venda, {DateTime? now}) {
    final raw = (venda['dataValidade'] ?? '').toString().trim();
    if (raw.isEmpty) return null;
    final val = DateTime.tryParse(raw);
    if (val == null) return null;
    final ref = now ?? DateTime.now();
    final today = DateTime(ref.year, ref.month, ref.day);
    final valDay = DateTime(val.year, val.month, val.day);
    return valDay.difference(today).inDays;
  }

  /// Lista orçamentos `PENDENTE` que vencem hoje ou em até [withinDays] dias (padrão: 2 dias = 48h).
  static List<Map<String, dynamic>> expiringSoonQuotes(
    List<Map<String, dynamic>> vendas, {
    int withinDays = 2,
    DateTime? now,
  }) {
    final list = <Map<String, dynamic>>[];
    for (final v in vendas) {
      if (OrderWorkflowService.statusOrcamento(v) != 'PENDENTE') continue;
      final days = daysUntilExpiration(v, now: now);
      if (days != null && days >= 0 && days <= withinDays) {
        list.add(v);
      }
    }
    list.sort((a, b) {
      final da = daysUntilExpiration(a, now: now) ?? 999;
      final db = daysUntilExpiration(b, now: now) ?? 999;
      return da.compareTo(db);
    });
    return list;
  }

  /// Normaliza telefone brasileiro/internacional para link `https://wa.me/<digits>`.
  static String? normalizeWhatsAppPhone(String? raw) {
    final digits = (raw ?? '').replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.length == 10 || digits.length == 11) {
      return '55$digits';
    }
    if (digits.length >= 12 && digits.length <= 15) {
      return digits;
    }
    return null;
  }

  /// Monta o `Uri` do WhatsApp direcionado ao cliente (quando houver telefone) ou seletor de contato.
  static Uri buildWhatsAppUri({
    required String message,
    String? phone,
  }) {
    final normalized = normalizeWhatsAppPhone(phone);
    final encoded = Uri.encodeComponent(message);
    if (normalized != null) {
      return Uri.parse('https://wa.me/$normalized?text=$encoded');
    }
    return Uri.parse('https://wa.me/?text=$encoded');
  }

  /// Monta a mensagem de cobrança / lembrete pronta para WhatsApp com valor exato,
  /// Pix Copia e Cola (BR Code oficial) e link de pagamento no cartão (InfinitePay).
  static String buildWhatsAppBillingMessage({
    required Map<String, dynamic> venda,
    required WhatsAppChargeType type,
    required CompanySettings company,
    String? clienteNome,
    double? customAmount,
    double depositPercent = 0.50,
    DateTime? now,
  }) {
    final codigo = (venda['codigoOrcamento'] ?? venda['id'] ?? 'ORC').toString().trim();
    final projeto = OrderWorkflowService.extractTituloItem(venda);
    final total = OrderWorkflowService.valorTotal(venda);
    final jaPago = OrderWorkflowService.valorJaPago(venda);
    final restante = OrderWorkflowService.valorRestante(venda);
    final publicQuoteId = (venda['publicQuoteId'] ?? '').toString().trim();
    final publicUrl = publicQuoteId.isNotEmpty
        ? PublicQuoteService.buildInteractiveUrl(publicQuoteId)
        : null;

    final nomeLimpo = (clienteNome ?? '').trim();
    final saudacao = (nomeLimpo.isEmpty ||
            nomeLimpo.toLowerCase().contains('cliente avulso') ||
            nomeLimpo.toLowerCase().contains('não vinculado'))
        ? 'Olá!'
        : 'Olá, $nomeLimpo!';

    final double valorCobrar;
    if (customAmount != null && customAmount > 0) {
      valorCobrar = customAmount;
    } else {
      switch (type) {
        case WhatsAppChargeType.sinal:
          final sugestao = total * depositPercent.clamp(0.1, 1.0);
          valorCobrar = (restante > 0 && sugestao > restante) ? restante : sugestao;
          break;
        case WhatsAppChargeType.saldoRestante:
          valorCobrar = restante > 0 ? restante : total;
          break;
        case WhatsAppChargeType.valorTotal:
        case WhatsAppChargeType.lembreteVencimento:
          valorCobrar = total;
          break;
      }
    }

    final brCode = (valorCobrar > 0 && company.pixChave.trim().isNotEmpty)
        ? PixService.buildBrCode(
            pixKey: company.pixChave,
            merchantName: company.empresaNome,
            merchantCity: company.pixCidade,
            amount: valorCobrar,
            txId: codigo,
            description: projeto,
          )
        : null;
    final infinitePayUrl = PixService.buildInfinitePayUrl(company.infinitePayHandle);

    final buf = StringBuffer();
    buf.writeln('$saudacao Tudo bem? Aqui é da *${company.empresaNome}*.');
    buf.writeln('');

    switch (type) {
      case WhatsAppChargeType.lembreteVencimento:
        final dias = daysUntilExpiration(venda, now: now);
        final dataVal = DateTime.tryParse((venda['dataValidade'] ?? '').toString());
        final prazoTexto = dias == null
            ? 'está próximo do vencimento'
            : dias <= 0
                ? '*vence hoje*'
                : dias == 1
                    ? '*vence amanhã*'
                    : '*vence em $dias dias*${dataVal != null ? ' (${_dateFmt.format(dataVal)})' : ''}';
        buf.writeln('Passando para lembrar que o seu orçamento *$codigo* ($projeto) $prazoTexto.');
        buf.writeln('💰 Valor do orçamento: *${_currency.format(total)}*');
        if (publicUrl != null) {
          buf.writeln('');
          buf.writeln('🔗 Você pode aprovar em 1 clique por aqui:');
          buf.writeln(publicUrl);
        }
        buf.writeln('');
        buf.writeln('Se quiser dar sequência na produção ou ajustar algum detalhe, é só me responder por aqui!');
        break;

      case WhatsAppChargeType.sinal:
        final pctLabel = '${(depositPercent.clamp(0.1, 1.0) * 100).round()}%';
        buf.writeln('Segue o resumo para confirmação do *Sinal ($pctLabel)* e início da produção do seu pedido:');
        buf.writeln('📦 Pedido: *$codigo* — $projeto');
        buf.writeln('💵 Valor total: ${_currency.format(total)}');
        buf.writeln('⚡ *Valor do sinal agora: ${_currency.format(valorCobrar)}*');
        if (total - valorCobrar > 0.01) {
          buf.writeln('📌 Saldo na entrega: ${_currency.format((total - valorCobrar).clamp(0.0, double.infinity))}');
        }
        break;

      case WhatsAppChargeType.saldoRestante:
        buf.writeln('Passando com o resumo de pagamento do seu pedido *$codigo* ($projeto):');
        buf.writeln('💵 Valor total: ${_currency.format(total)}');
        if (jaPago > 0.009) {
          buf.writeln('✅ Sinal já pago: ${_currency.format(jaPago)}');
        }
        buf.writeln('⚡ *Saldo restante a pagar: ${_currency.format(valorCobrar)}*');
        break;

      case WhatsAppChargeType.valorTotal:
        buf.writeln('Segue os dados de pagamento do seu pedido *$codigo* ($projeto):');
        buf.writeln('⚡ *Valor total a pagar: ${_currency.format(valorCobrar)}*');
        break;
    }

    if (type != WhatsAppChargeType.lembreteVencimento) {
      if (brCode != null) {
        buf.writeln('');
        buf.writeln('💠 *Pix Copia e Cola (${_currency.format(valorCobrar)}):*');
        buf.writeln(brCode);
      } else if (company.pixChave.trim().isNotEmpty) {
        buf.writeln('');
        buf.writeln('💠 *Chave Pix:* ${company.pixChave.trim()}');
      }

      if (infinitePayUrl != null) {
        buf.writeln('');
        buf.writeln('💳 *Pagar no Cartão (InfinitePay):*');
        buf.writeln(infinitePayUrl);
      }

      if (publicUrl != null) {
        buf.writeln('');
        buf.writeln('📄 Detalhes do pedido: $publicUrl');
      }

      buf.writeln('');
      buf.writeln('Assim que fizer o pagamento, pode me enviar o comprovante por aqui. Obrigado!');
    }

    return buf.toString().trim();
  }

  /// Gera a Lista de Compras automática combinando:
  /// 1. Filamentos/insumos com saldo abaixo do mínimo configurado;
  /// 2. Demanda comprometida pela Fila de Produção ativa (`AGUARDANDO_IMPRESSAO` / `IMPRIMINDO`).
  static StockShoppingListReport buildStockShoppingList({
    required List<Map<String, dynamic>> filamentos,
    required List<Map<String, dynamic>> insumos,
    required List<Map<String, dynamic>> producoes,
    required List<Map<String, dynamic>> vendas,
  }) {
    final vendasPorId = <String, Map<String, dynamic>>{
      for (final v in vendas)
        if (v['id'] != null) v['id'].toString(): v,
    };

    final demandaFilamentoGramas = <String, double>{};
    final demandaInsumoUnidades = <String, double>{};

    for (final p in producoes) {
      final st = (p['status'] ?? '').toString().trim().toUpperCase();
      if (st != 'AGUARDANDO_IMPRESSAO' && st != 'IMPRIMINDO') continue;

      final vendaId = p['vendaId']?.toString();
      final venda = vendaId != null ? vendasPorId[vendaId] : null;

      final filJsonVenda = (venda?['filamentosJson'] ?? '').toString().trim();
      final filJson = (filJsonVenda.isNotEmpty && filJsonVenda != '[]')
          ? filJsonVenda
          : (p['filamentosJson'] ?? '').toString().trim();
      if (filJson.isNotEmpty) {
        try {
          final decoded = jsonDecode(filJson);
          if (decoded is List) {
            for (final entry in decoded) {
              if (entry is Map) {
                final id = entry['filamentoId']?.toString() ?? '';
                final peso = (entry['pesoGramas'] as num?)?.toDouble() ?? 0.0;
                if (id.isNotEmpty && peso > 0) {
                  demandaFilamentoGramas[id] = (demandaFilamentoGramas[id] ?? 0.0) + peso;
                }
              }
            }
          }
        } catch (_) {}
      }

      final insJsonVenda = (venda?['insumosJson'] ?? '').toString().trim();
      final insJson = (insJsonVenda.isNotEmpty && insJsonVenda != '[]')
          ? insJsonVenda
          : (p['insumosJson'] ?? '').toString().trim();
      if (insJson.isNotEmpty) {
        try {
          final decoded = jsonDecode(insJson);
          if (decoded is List) {
            for (final entry in decoded) {
              if (entry is Map) {
                final id = entry['insumoId']?.toString() ?? '';
                final qtd = (entry['quantidade'] as num?)?.toDouble() ?? 0.0;
                if (id.isNotEmpty && qtd > 0) {
                  demandaInsumoUnidades[id] = (demandaInsumoUnidades[id] ?? 0.0) + qtd;
                }
              }
            }
          }
        } catch (_) {}
      }
    }

    final itens = <StockShoppingItem>[];

    for (final f in filamentos) {
      final id = (f['id'] ?? '').toString();
      final atual = ((f['pesoAtualGramas'] as num?)?.toDouble() ?? 0.0).clamp(0.0, double.infinity);
      final inicial = ((f['pesoInicialGramas'] as num?)?.toDouble() ?? 1000.0).clamp(100.0, 100000.0);
      final minimo = ((f['alertaEstoqueMinimoGramas'] as num?)?.toDouble() ?? 150.0).clamp(0.0, double.infinity);
      final precoPago = ((f['precoPago'] as num?)?.toDouble() ?? 0.0).clamp(0.0, double.infinity);
      final demanda = demandaFilamentoGramas[id] ?? 0.0;
      final projetado = atual - demanda;

      if (atual > minimo && projetado >= minimo) continue;

      final deficitParaMeta = (demanda + minimo) - atual;
      final carreteis = deficitParaMeta <= 0
          ? 1
          : (deficitParaMeta / inicial).ceil().clamp(1, 99);
      final critico = atual <= 0 || projetado < 0;

      final marca = (f['marca'] ?? '').toString().trim();
      final material = (f['material'] ?? 'Filamento').toString().trim();
      final cor = (f['corNome'] ?? '').toString().trim();
      final titulo = [marca, material, if (cor.isNotEmpty) cor].where((s) => s.isNotEmpty).join(' • ');

      final String motivo;
      if (projetado < 0) {
        motivo = 'Faltam ${(-projetado).toStringAsFixed(0)}g para a fila ativa';
      } else if (atual <= 0) {
        motivo = 'Carretel zerado';
      } else if (demanda > 0) {
        motivo = 'Ficará com ${projetado.toStringAsFixed(0)}g após fila ativa';
      } else {
        motivo = 'Abaixo do mínimo (${minimo.toStringAsFixed(0)}g)';
      }

      itens.add(
        StockShoppingItem(
          id: id,
          isFilament: true,
          titulo: titulo.isEmpty ? 'Filamento 3D' : titulo,
          subtitulo: '$material • ${inicial.toStringAsFixed(0)}g/carretel',
          corHex: f['corHex']?.toString(),
          estoqueAtual: atual,
          estoqueMinimo: minimo,
          demandaFila: demanda,
          saldoProjetado: projetado,
          quantidadeComprarPacotes: carreteis,
          tamanhoPacote: inicial,
          precoUnitarioPacote: precoPago,
          custoEstimado: carreteis * precoPago,
          urgencia: critico ? ShoppingItemUrgency.critico : ShoppingItemUrgency.baixo,
          fornecedor: _nonEmptyOrNull(f['fornecedorOndeComprou']?.toString()),
          linkCompra: _nonEmptyOrNull(f['linkCompra']?.toString()),
          motivoResumo: motivo,
        ),
      );
    }

    for (final ins in insumos) {
      final id = (ins['id'] ?? '').toString();
      final atual = ((ins['quantidadeAtual'] as num?)?.toDouble() ?? 0.0).clamp(0.0, double.infinity);
      final comprada = ((ins['quantidadeComprada'] as num?)?.toDouble() ?? 10.0).clamp(1.0, 100000.0);
      final precoPacote = ((ins['precoPacotePago'] as num?)?.toDouble() ?? 0.0).clamp(0.0, double.infinity);
      final minimo = (comprada * 0.20).ceil().clamp(1, 5).toDouble();
      final demanda = demandaInsumoUnidades[id] ?? 0.0;
      final projetado = atual - demanda;

      if (atual > minimo && projetado >= minimo) continue;

      final deficitParaMeta = (demanda + minimo) - atual;
      final pacotes = deficitParaMeta <= 0
          ? 1
          : (deficitParaMeta / comprada).ceil().clamp(1, 99);
      final critico = atual <= 0 || projetado < 0;

      final nome = (ins['nome'] ?? 'Insumo').toString().trim();
      final categoria = (ins['categoria'] ?? 'Insumo').toString().trim();

      final String motivo;
      if (projetado < 0) {
        motivo = 'Faltam ${(-projetado).toStringAsFixed(0)} un para a fila ativa';
      } else if (atual <= 0) {
        motivo = 'Estoque zerado';
      } else if (demanda > 0) {
        motivo = 'Ficará com ${projetado.toStringAsFixed(0)} un após fila ativa';
      } else {
        motivo = 'Estoque baixo (mín. ${minimo.toStringAsFixed(0)} un)';
      }

      itens.add(
        StockShoppingItem(
          id: id,
          isFilament: false,
          titulo: nome,
          subtitulo: '$categoria • ${comprada.toStringAsFixed(0)} un/pct',
          estoqueAtual: atual,
          estoqueMinimo: minimo,
          demandaFila: demanda,
          saldoProjetado: projetado,
          quantidadeComprarPacotes: pacotes,
          tamanhoPacote: comprada,
          precoUnitarioPacote: precoPacote,
          custoEstimado: pacotes * precoPacote,
          urgencia: critico ? ShoppingItemUrgency.critico : ShoppingItemUrgency.baixo,
          fornecedor: _nonEmptyOrNull(ins['fornecedorOndeComprou']?.toString()),
          linkCompra: _nonEmptyOrNull(ins['linkCompra']?.toString()),
          motivoResumo: motivo,
        ),
      );
    }

    itens.sort((a, b) {
      if (a.urgencia != b.urgencia) {
        return a.urgencia == ShoppingItemUrgency.critico ? -1 : 1;
      }
      if (a.isFilament != b.isFilament) {
        return a.isFilament ? -1 : 1;
      }
      return a.saldoProjetado.compareTo(b.saldoProjetado);
    });

    return StockShoppingListReport(itens);
  }

  /// Gera texto pronto da Lista de Compras para copiar ou enviar no WhatsApp/fornecedor.
  static String buildShoppingListWhatsAppText(
    StockShoppingListReport report, {
    String empresaNome = '',
  }) {
    if (report.isEmpty) {
      return 'Estoque em dia! Nenhum filamento ou insumo precisa de reposição no momento.';
    }

    final header = empresaNome.trim().isNotEmpty
        ? '🛒 *LISTA DE COMPRAS — ${empresaNome.trim()}*'
        : '🛒 *LISTA DE COMPRAS — ESTOQUE 3D*';

    final buf = StringBuffer();
    buf.writeln(header);
    buf.writeln('📅 Gerada em ${_dateFmt.format(DateTime.now())}');
    buf.writeln('');

    final fils = report.itens.where((i) => i.isFilament).toList();
    if (fils.isNotEmpty) {
      buf.writeln('🧵 *FILAMENTOS (${fils.length}):*');
      for (final item in fils) {
        final flag = item.urgencia == ShoppingItemUrgency.critico ? '🔴' : '🟡';
        final un = item.quantidadeComprarPacotes == 1 ? 'carretel' : 'carretéis';
        final est = item.custoEstimado > 0 ? ' (~${_currency.format(item.custoEstimado)})' : '';
        buf.writeln('$flag *${item.quantidadeComprarPacotes}x $un* — ${item.titulo}$est');
        buf.writeln('   Saldo: ${item.estoqueAtual.toStringAsFixed(0)}g | ${item.motivoResumo}');
        if (item.fornecedor != null) {
          buf.writeln('   Fornecedor: ${item.fornecedor}');
        }
        if (item.linkCompra != null) {
          buf.writeln('   Link: ${item.linkCompra}');
        }
      }
      buf.writeln('');
    }

    final insList = report.itens.where((i) => !i.isFilament).toList();
    if (insList.isNotEmpty) {
      buf.writeln('🔩 *INSUMOS (${insList.length}):*');
      for (final item in insList) {
        final flag = item.urgencia == ShoppingItemUrgency.critico ? '🔴' : '🟡';
        final un = item.quantidadeComprarPacotes == 1 ? 'pacote' : 'pacotes';
        final est = item.custoEstimado > 0 ? ' (~${_currency.format(item.custoEstimado)})' : '';
        buf.writeln('$flag *${item.quantidadeComprarPacotes}x $un* — ${item.titulo}$est');
        buf.writeln('   Saldo: ${item.estoqueAtual.toStringAsFixed(0)} un | ${item.motivoResumo}');
        if (item.fornecedor != null) {
          buf.writeln('   Fornecedor: ${item.fornecedor}');
        }
        if (item.linkCompra != null) {
          buf.writeln('   Link: ${item.linkCompra}');
        }
      }
      buf.writeln('');
    }

    if (report.custoTotalEstimado > 0) {
      buf.writeln('💰 *Custo estimado de reposição:* ${_currency.format(report.custoTotalEstimado)}');
    }

    return buf.toString().trim();
  }

  static String? _nonEmptyOrNull(String? value) {
    final trimmed = (value ?? '').trim();
    return trimmed.isEmpty ? null : trimmed;
  }
}
