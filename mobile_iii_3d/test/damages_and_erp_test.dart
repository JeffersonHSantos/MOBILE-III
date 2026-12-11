import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_iii_3d/database/db_helper.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  test('DbHelper handles quotes and production workflow', () async {
    // 1. Criar Orçamento
    await DbHelper.insert('vendas', {
      'id': 'orc_teste_1',
      'codigoOrcamento': 'ORC-999',
      'valorTotal': 75.0,
      'statusOrcamento': 'PENDENTE',
      'statusProducao': 'ORCAMENTO',
      'observacoes': 'Teste de orçamento articulado',
    });

    final orc = await DbHelper.getById('vendas', 'orc_teste_1');
    expect(orc, isNotNull);
    expect(orc!['statusOrcamento'], 'PENDENTE');

    // 2. Aprovar Orçamento
    final upOrc = Map<String, dynamic>.from(orc);
    upOrc['statusOrcamento'] = 'APROVADO';
    await DbHelper.update('vendas', upOrc, 'orc_teste_1');

    final orcAprovado = await DbHelper.getById('vendas', 'orc_teste_1');
    expect(orcAprovado!['statusOrcamento'], 'APROVADO');

    // 3. Enviar para produção
    await DbHelper.insert('historico_producao', {
      'id': 'prod_teste_1',
      'vendaId': 'orc_teste_1',
      'produtoId': 'orc_teste_1',
      'impressoraId': 'imp_1',
      'dataProducao': DateTime.now().toIso8601String(),
      'status': 'AGUARDANDO_IMPRESSAO',
      'custoTotalProducao': 75.0,
    });

    final prod = await DbHelper.getById('historico_producao', 'prod_teste_1');
    expect(prod, isNotNull);
    expect(prod!['status'], 'AGUARDANDO_IMPRESSAO');
  });

  test('DbHelper registrarAvaria decreases stock and logs cash flow loss', () async {
    // Criar um filamento com 1000g
    await DbHelper.insert('filamentos', {
      'id': 'fil_avaria_test',
      'marca': 'Bambu Lab',
      'material': 'PLA Basic',
      'corNome': 'Verde Neon',
      'pesoInicialGramas': 1000.0,
      'pesoAtualGramas': 1000.0,
      'precoPago': 120.0,
    });

    // Registrar avaria de 80g
    await DbHelper.registrarAvaria(
      tipoItem: 'FILAMENTO',
      itemId: 'fil_avaria_test',
      itemNome: 'PLA Basic Verde Neon',
      quantidadePerdida: 80.0,
      unidade: 'g',
      custoEstimadoPerda: 9.60,
      motivo: 'Carretel embolou e pausou de madrugada',
    );

    // Verificar se o estoque baixou para 920g
    final filAtualizado = await DbHelper.getById('filamentos', 'fil_avaria_test');
    expect(filAtualizado, isNotNull);
    expect((filAtualizado!['pesoAtualGramas'] as num).toDouble(), 920.0);

    // Verificar se gerou avaria
    final avarias = await DbHelper.getAll('avarias');
    final avariaCriada = avarias.firstWhere((a) => a['itemId'] == 'fil_avaria_test');
    expect(avariaCriada['quantidadePerdida'], 80.0);
    expect(avariaCriada['motivo'], contains('Carretel embolou'));

    // Verificar se gerou movimentação de perda no caixa
    final caixas = await DbHelper.getAll('movimentacoes_caixa');
    final perdaCaixa = caixas.firstWhere((c) => c['referenciaId'] == avariaCriada['id']);
    expect(perdaCaixa['tipo'], 'SAIDA_DESPESA');
    expect(perdaCaixa['valor'], 9.60);
  });

  test('DbHelper darBaixaManualInsumo reduces stock and optionally logs cash sale', () async {
    await DbHelper.insert('insumos', {
      'id': 'ins_baixa_test',
      'nome': 'Argola Chaveiro 25mm',
      'categoria': 'ACESSORIO',
      'quantidadeComprada': 100,
      'quantidadeAtual': 100,
      'precoPacotePago': 25.0,
    });

    await DbHelper.darBaixaManualInsumo(
      insumoId: 'ins_baixa_test',
      insumoNome: 'Argola Chaveiro 25mm',
      quantidade: 5,
      registrarVendaNoCaixa: true,
      valorVendaTotal: 15.0,
      observacoes: 'Venda balcão',
    );

    final ins = await DbHelper.getById('insumos', 'ins_baixa_test');
    expect(ins, isNotNull);
    expect((ins!['quantidadeAtual'] as num).toInt(), 95);

    final caixas = await DbHelper.getAll('movimentacoes_caixa');
    final vendaInsumo = caixas.firstWhere(
      (c) => c['referenciaId'] == 'ins_baixa_test' && c['categoria'] == 'VENDA_INSUMO',
    );
    expect(vendaInsumo['tipo'], 'ENTRADA');
    expect((vendaInsumo['valor'] as num).toDouble(), 15.0);
  });

  test('DbHelper buscarItemPorCodigo and darEntrada/darBaixa via QR work across stock types', () async {
    await DbHelper.insert('insumos', {
      'id': 'ins_qr_1',
      'nome': 'Ímã Neodímio 6x2',
      'categoria': 'ACESSORIO',
      'quantidadeComprada': 100,
      'quantidadeAtual': 50,
      'precoPacotePago': 40.0,
      'codigoBarrasEan': '7891234567890',
    });

    await DbHelper.insert('produtos', {
      'id': 'prod_qr_123456',
      'nome': 'Suporte Controle PS5',
      'estoqueProntoUnidades': 4,
      'precoVendaSugerido': 55.0,
      'codigoBarrasProduto': '7893D99999',
    });

    await DbHelper.insert('filamentos', {
      'id': 'fil_qr_1',
      'marca': 'Bambu Lab',
      'material': 'PLA',
      'corNome': 'Azul',
      'pesoInicialGramas': 1000.0,
      'pesoAtualGramas': 400.0,
      'precoPago': 120.0,
      'codigoBarrasEan': 'FIL-QR-001',
    });

    // Busca tolerante a espaços e maiúsculas/minúsculas
    final foundIns = await DbHelper.buscarItemPorCodigo('  7891234567890  ');
    expect(foundIns, isNotNull);
    expect(foundIns!['tipo'], 'INSUMO');

    final foundProd = await DbHelper.buscarItemPorCodigo('7893d99999');
    expect(foundProd, isNotNull);
    expect(foundProd!['tipo'], 'PRODUTO');

    final foundFil = await DbHelper.buscarItemPorCodigo('fil-qr-001');
    expect(foundFil, isNotNull);
    expect(foundFil!['tipo'], 'FILAMENTO');

    // Dar entrada no insumo (+20 un)
    await DbHelper.darEntradaEstoqueInsumo(insumoId: 'ins_qr_1', quantidade: 20);
    final insAtual = await DbHelper.getById('insumos', 'ins_qr_1');
    expect((insAtual!['quantidadeAtual'] as num).toInt(), 70);
    expect((insAtual['quantidadeComprada'] as num).toInt(), 120);

    // Dar entrada no filamento (+1000g)
    await DbHelper.darEntradaEstoqueFilamento(filamentoId: 'fil_qr_1', pesoGramas: 1000.0);
    final filAtual = await DbHelper.getById('filamentos', 'fil_qr_1');
    expect((filAtual!['pesoAtualGramas'] as num).toDouble(), 1400.0);

    // Dar baixa (venda) no produto (-2 un)
    await DbHelper.darBaixaVendaProduto(
      produtoId: 'prod_qr_123456',
      produtoNome: 'Suporte Controle PS5',
      quantidade: 2,
      valorTotalVenda: 110.0,
    );
    final prodAtual = await DbHelper.getById('produtos', 'prod_qr_123456');
    expect((prodAtual!['estoqueProntoUnidades'] as num).toInt(), 2);
  });

  test('DbHelper exportar e importar JSON exclui login/senha e preserva todos orçamentos e payback', () async {
    // Garante usuário local + usuário com senha única para confirmar que nunca vaza nem é sobrescrito
    await DbHelper.ensureDemoUser();
    try {
      await DbHelper.registerUser(
        email: 'sigilo_backup@teste.com',
        password: 'SENHA_SUPER_SECRETA_XYZ',
        name: 'Usuário Sigilo',
      );
    } catch (_) {}

    // Cria orçamentos em TODOS os status + produção + lançamento de caixa (payback) + impressora
    await DbHelper.insert('impressoras', {
      'id': 'imp_bkp_1',
      'nome': 'Bambu Lab A1 Backup',
      'potenciaWatts': 160,
      'valorAquisicao': 3570.0,
      'vidaUtilHoras': 4000,
      'custoManutencaoHora': 1.7,
    });
    for (final st in ['PENDENTE', 'APROVADO', 'RECUSADO', 'CANCELADO']) {
      await DbHelper.insert('vendas', {
        'id': 'orc_bkp_$st',
        'codigoOrcamento': 'ORC-$st',
        'valorTotal': 100.0,
        'statusOrcamento': st,
        'statusProducao': st == 'APROVADO' ? 'CONCLUIDO' : 'ORCAMENTO',
        'statusPagamento': st == 'APROVADO' ? 'PAGO' : 'PENDENTE',
        'observacoes': 'Orçamento teste $st',
      });
    }
    await DbHelper.insert('movimentacoes_caixa', {
      'id': 'cx_bkp_1',
      'tipo': 'ENTRADA',
      'categoria': 'VENDA',
      'referenciaId': 'orc_bkp_APROVADO',
      'descricao': 'Recebimento Payback Teste',
      'valor': 357.0,
      'dataMovimentacao': DateTime.now().toIso8601String(),
      'status': 'PAGO',
    });

    final jsonStr = await DbHelper.exportarBancoJson();
    expect(jsonStr, isNotEmpty);

    // 1. NUNCA pode conter tabela usuarios, campo senha, e-mail de login ou senha
    final decoded = jsonDecode(jsonStr) as Map<String, dynamic>;
    expect(decoded.containsKey('usuarios'), isFalse);
    expect(jsonStr, isNot(contains('"usuarios"')));
    expect(jsonStr, isNot(contains('"senha"')));
    expect(jsonStr, isNot(contains('admin@teste.com')));
    expect(jsonStr, isNot(contains('sigilo_backup@teste.com')));
    expect(jsonStr, isNot(contains('SENHA_SUPER_SECRETA_XYZ')));
    expect(decoded['backup_meta']?['incluiCredenciais'], isFalse);

    // 2. Limpa tudo e restaura do JSON: orçamentos (todos status) e payback devem voltar intactos
    await DbHelper.limparTodosDados();
    expect(await DbHelper.getAll('vendas'), isEmpty);
    expect(await DbHelper.getAll('movimentacoes_caixa'), isEmpty);

    final resumo = await DbHelper.importarBancoJson(jsonStr);
    expect(resumo['vendas'], greaterThanOrEqualTo(4));
    expect(resumo['movimentacoes_caixa'], greaterThanOrEqualTo(1));

    final vendasRestauradas = await DbHelper.getAll('vendas');
    for (final st in ['PENDENTE', 'APROVADO', 'RECUSADO', 'CANCELADO']) {
      expect(
        vendasRestauradas.any((v) => v['id'] == 'orc_bkp_$st' && v['statusOrcamento'] == st),
        isTrue,
        reason: 'Orçamento com status $st deve ser restaurado',
      );
    }

    final caixaRestaurado = await DbHelper.getAll('movimentacoes_caixa');
    expect(
      caixaRestaurado.any((m) => m['id'] == 'cx_bkp_1' && (m['valor'] as num).toDouble() == 357.0),
      isTrue,
    );

    // 3. Importar backup antigo que ainda continha 'usuarios' deve ignorar 'usuarios' sem quebrar
    final legacyFile = File(r'D:\code\MOBILE-III\testes precificação\backup_3d_erp_2026-12-10_1919.json');
    if (legacyFile.existsSync()) {
      final usuariosAntes = await DbHelper.getAll('usuarios');
      final legacyResumo = await DbHelper.importarBancoJson(legacyFile.readAsStringSync());
      expect(legacyResumo['vendas'], 3);
      expect(legacyResumo['movimentacoes_caixa'], 1);
      expect(legacyResumo['historico_producao'], 1);
      expect(legacyResumo['filamentos'], 18);

      final usuariosDepois = await DbHelper.getAll('usuarios');
      expect(usuariosDepois.length, usuariosAntes.length);
      expect(usuariosDepois.any((u) => u['email'] == 'jefff.jhs@gmail.com'), isFalse);
    }
  });
}
