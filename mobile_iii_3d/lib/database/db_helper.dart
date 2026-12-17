import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';
import '../services/company_settings_service.dart';
import '../utils/password_hasher.dart';
import 'web_storage.dart';

class DbHelper {
  static Database? _authDb;
  static Database? _db;
  static String? _activeUserScope;
  static const _uuid = Uuid();
  static const String _webStorageKey = 'mobile_iii_3d_erp_db_v4';
  static const String _webUsersStorageKey = 'mobile_iii_3d_erp_users_v1';
  static bool _webInitialized = false;

  /// Hooks opcionais de sincronização na nuvem (Cloud Firestore).
  static bool suppressSyncHooks = false;
  static void Function(String table, String id, Map<String, dynamic> row)? onRowUpserted;
  static void Function(String table, String id)? onRowDeleted;
  static void Function()? onFullSnapshotChanged;

  static String? get activeUserScope => _activeUserScope;

  static String get _scopedWebStorageKey =>
      _activeUserScope == null ? _webStorageKey : '${_webStorageKey}_$_activeUserScope';

  static String? _sanitizeScope(String? raw) {
    if (raw == null || raw.trim().isEmpty) return null;
    final cleaned = raw.trim().replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
    if (cleaned.isEmpty) return null;
    return cleaned.length > 64 ? cleaned.substring(0, 64) : cleaned;
  }

  static Map<String, List<Map<String, dynamic>>> _createDefaultOperationalStore() {
    return {
      'configuracoes_gerais': [
        {
          'id': 'config_default',
          'valorKwh': 0.95,
          'valorHoraMaoDeObra': 25.0,
          'taxaFalhaPadraoPercentual': 10.0,
          'margemLucroPadraoPercentual': 100.0,
          'taxaImpostoPercentual': 6.0,
          'lucroMinimoProjeto': 0.0,
          'validadeOrcamentoDias': 15,
        }
      ],
      'impressoras': [],
      'filamentos': [],
      'insumos': [],
      'canais_venda': [
        {
          'id': 'canal_1',
          'nome': 'Venda Direta / Pix',
          'comissaoPercentual': 0.0,
          'taxaFixaPorVenda': 0.0,
          'taxaAntecipacaoPercentual': 0.0,
        },
        {
          'id': 'canal_2',
          'nome': 'Shopee',
          'comissaoPercentual': 14.0,
          'taxaFixaPorVenda': 4.0,
          'taxaAntecipacaoPercentual': 0.0,
        },
        {
          'id': 'canal_3',
          'nome': 'Mercado Livre',
          'comissaoPercentual': 16.0,
          'taxaFixaPorVenda': 6.0,
          'taxaAntecipacaoPercentual': 0.0,
        }
      ],
      'formas_pagamento': [
        {'id': 'fp_1', 'nome': 'Pix', 'taxaPercentual': 0.0, 'diasParaCair': 0},
        {'id': 'fp_2', 'nome': 'Cartão Crédito 1x', 'taxaPercentual': 3.5, 'diasParaCair': 30},
        {'id': 'fp_3', 'nome': 'Dinheiro em Espécie', 'taxaPercentual': 0.0, 'diasParaCair': 0},
      ],
      'clientes': [],
      'produtos': [],
      'produto_filamentos': [],
      'produto_insumos': [],
      'vendas': [],
      'venda_itens': [],
      'historico_producao': [],
      'movimentacoes_caixa': [],
      'avarias': [],
      'bug_reports': [],
    };
  }

  /// Isola os dados operacionais por usuário logado (UID do Firebase ou conta local).
  /// Passar `null` volta para o banco padrão sem escopo (compatível com testes e uso legado).
  static Future<void> setActiveUserScope(String? rawScope) async {
    final sanitized = _sanitizeScope(rawScope);
    if (sanitized == _activeUserScope) return;

    if (kIsWeb) {
      await _ensureWebInit();
      final preservedUsers = List<Map<String, dynamic>>.from(
        (_webStore['usuarios'] ?? []).map((u) => Map<String, dynamic>.from(u)),
      );
      _activeUserScope = sanitized;
      final fresh = _createDefaultOperationalStore();
      _webStore
        ..clear()
        ..['usuarios'] = preservedUsers
        ..addAll(fresh);
      _webInitialized = false;
      await _ensureWebInit();
      return;
    }

    if (_db != null && _db != _authDb) {
      try {
        await _db!.close();
      } catch (_) {}
    }
    _db = null;
    _activeUserScope = sanitized;
  }

  /// Verifica se existem dados antigos salvos sem escopo de usuário neste navegador (Web).
  static Future<bool> hasLegacyUnscopedWebData() async {
    if (!kIsWeb || _activeUserScope == null) return false;
    try {
      final prefs = await SharedPreferences.getInstance();
      final legacyJson = prefs.getString(_webStorageKey);
      if (legacyJson == null || legacyJson.isEmpty) return false;
      final decoded = jsonDecode(legacyJson);
      if (decoded is! Map) return false;
      for (final table in const [
        'filamentos',
        'impressoras',
        'insumos',
        'clientes',
        'produtos',
        'vendas',
        'movimentacoes_caixa',
      ]) {
        final list = decoded[table];
        if (list is List && list.isNotEmpty) return true;
      }
    } catch (_) {}
    return false;
  }

  /// Importa os dados locais antigos (pré-isolamento por conta) para a conta atual no navegador.
  static Future<Map<String, int>> importLegacyUnscopedWebData() async {
    if (!kIsWeb) return {};
    final prefs = await SharedPreferences.getInstance();
    final legacyJson = prefs.getString(_webStorageKey);
    if (legacyJson == null || legacyJson.isEmpty) return {};
    return importarBancoJson(legacyJson);
  }

  // ==========================================
  // ARMAZENAMENTO EM MEMÓRIA PARA WEB (OFFLINE / DEV)
  // ==========================================
  static final Map<String, List<Map<String, dynamic>>> _webStore = {
    'usuarios': [],
    'configuracoes_gerais': [
      {
        'id': 'config_default',
        'valorKwh': 0.95,
        'valorHoraMaoDeObra': 25.0,
        'taxaFalhaPadraoPercentual': 10.0,
        'margemLucroPadraoPercentual': 100.0,
        'taxaImpostoPercentual': 6.0,
        'lucroMinimoProjeto': 0.0,
        'validadeOrcamentoDias': 15,
      }
    ],
    'impressoras': [],
    'filamentos': [],
    'insumos': [],
    'canais_venda': [
      {
        'id': 'canal_1',
        'nome': 'Venda Direta / Pix',
        'comissaoPercentual': 0.0,
        'taxaFixaPorVenda': 0.0,
        'taxaAntecipacaoPercentual': 0.0,
      },
      {
        'id': 'canal_2',
        'nome': 'Shopee',
        'comissaoPercentual': 14.0,
        'taxaFixaPorVenda': 4.0,
        'taxaAntecipacaoPercentual': 0.0,
      },
      {
        'id': 'canal_3',
        'nome': 'Mercado Livre',
        'comissaoPercentual': 16.0,
        'taxaFixaPorVenda': 6.0,
        'taxaAntecipacaoPercentual': 0.0,
      }
    ],
    'formas_pagamento': [
      {'id': 'fp_1', 'nome': 'Pix', 'taxaPercentual': 0.0, 'diasParaCair': 0},
      {'id': 'fp_2', 'nome': 'Cartão Crédito 1x', 'taxaPercentual': 3.5, 'diasParaCair': 30},
      {'id': 'fp_3', 'nome': 'Dinheiro em Espécie', 'taxaPercentual': 0.0, 'diasParaCair': 0},
    ],
    'clientes': [],
    'produtos': [],
    'produto_filamentos': [],
    'produto_insumos': [],
    'vendas': [],
    'venda_itens': [],
    'historico_producao': [],
    'movimentacoes_caixa': [],
    'avarias': [],
    'bug_reports': [],
  };

  // ==========================================
  // INICIALIZAÇÃO NATIVA (SQLITE)
  // ==========================================
  static Future<Database> get _authDatabase async {
    if (kIsWeb) {
      throw UnsupportedError(
        'SQLite nativo não está disponível no navegador. Use os métodos do DbHelper.',
      );
    }
    if (_authDb != null) return _authDb!;
    final path = join(await getDatabasesPath(), 'app_faculdade_v3.db');
    _authDb = await openDatabase(
      path,
      version: 14,
      onCreate: _onCreate,
      onUpgrade: _onUpgrade,
    );
    return _authDb!;
  }

  static Future<Database> get database async {
    if (kIsWeb) {
      throw UnsupportedError(
        'SQLite nativo não está disponível no navegador. Use os métodos do DbHelper.',
      );
    }

    if (_db != null) return _db!;

    if (_activeUserScope == null) {
      _db = await _authDatabase;
      return _db!;
    }

    final fileName = 'app_faculdade_v3_$_activeUserScope.db';
    final path = join(await getDatabasesPath(), fileName);

    _db = await openDatabase(
      path,
      version: 14,
      onCreate: _onCreate,
      onUpgrade: _onUpgrade,
    );

    return _db!;
  }

  static Future<void> _onCreate(Database db, int version) async {
    // 1. Usuários
    await db.execute('''
      CREATE TABLE IF NOT EXISTS usuarios (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        email TEXT UNIQUE NOT NULL,
        senha TEXT NOT NULL,
        nome TEXT,
        provider TEXT DEFAULT 'local'
      )
    ''');

    // 2. Configurações Gerais
    await db.execute('''
      CREATE TABLE IF NOT EXISTS configuracoes_gerais (
        id TEXT PRIMARY KEY,
        valorKwh REAL,
        valorHoraMaoDeObra REAL,
        taxaFalhaPadraoPercentual REAL,
        margemLucroPadraoPercentual REAL,
        taxaImpostoPercentual REAL,
        lucroMinimoProjeto REAL DEFAULT 0.0,
        validadeOrcamentoDias INTEGER DEFAULT 15
      )
    ''');

    // 3. Impressoras
    await db.execute('''
      CREATE TABLE IF NOT EXISTS impressoras (
        id TEXT PRIMARY KEY,
        nome TEXT NOT NULL,
        potenciaWatts INTEGER,
        valorAquisicao REAL,
        vidaUtilHoras INTEGER,
        custoManutencaoHora REAL,
        fornecedorOndeComprou TEXT,
        linkCompra TEXT,
        observacoes TEXT,
        calibracaoJson TEXT,
        fotoBase64 TEXT,
        dataCompra TEXT,
        parcelas INTEGER DEFAULT 1
      )
    ''');

    // 4. Filamentos
    await db.execute('''
      CREATE TABLE IF NOT EXISTS filamentos (
        id TEXT PRIMARY KEY,
        marca TEXT NOT NULL,
        material TEXT NOT NULL,
        corNome TEXT NOT NULL,
        corHex TEXT,
        pesoInicialGramas REAL,
        pesoAtualGramas REAL,
        precoPago REAL,
        codigoBarrasEan TEXT,
        alertaEstoqueMinimoGramas REAL,
        fornecedorOndeComprou TEXT,
        linkCompra TEXT,
        observacoes TEXT,
        calibracaoJson TEXT,
        fotoBase64 TEXT,
        dataCompra TEXT,
        parcelas INTEGER DEFAULT 1
      )
    ''');

    // 5. Insumos
    await db.execute('''
      CREATE TABLE IF NOT EXISTS insumos (
        id TEXT PRIMARY KEY,
        nome TEXT NOT NULL,
        categoria TEXT NOT NULL,
        quantidadeComprada INTEGER,
        quantidadeAtual INTEGER,
        precoPacotePago REAL,
        precoVendaAvulso REAL,
        thumbnailBase64 TEXT,
        codigoBarrasEan TEXT,
        fornecedorOndeComprou TEXT,
        linkCompra TEXT,
        observacoes TEXT,
        calibracaoJson TEXT,
        fotoBase64 TEXT,
        dataCompra TEXT,
        parcelas INTEGER DEFAULT 1
      )
    ''');

    // 6. Canais de Venda
    await db.execute('''
      CREATE TABLE IF NOT EXISTS canais_venda (
        id TEXT PRIMARY KEY,
        nome TEXT NOT NULL,
        comissaoPercentual REAL,
        taxaFixaPorVenda REAL,
        taxaAntecipacaoPercentual REAL
      )
    ''');

    // 7. Formas de Pagamento
    await db.execute('''
      CREATE TABLE IF NOT EXISTS formas_pagamento (
        id TEXT PRIMARY KEY,
        nome TEXT NOT NULL,
        taxaPercentual REAL,
        diasParaCair INTEGER
      )
    ''');

    // 8. Clientes
    await db.execute('''
      CREATE TABLE IF NOT EXISTS clientes (
        id TEXT PRIMARY KEY,
        nome TEXT NOT NULL,
        telefoneWhatsapp TEXT,
        email TEXT,
        cpfCnpj TEXT,
        cep TEXT,
        endereco TEXT,
        numero TEXT,
        complemento TEXT,
        bairro TEXT,
        cidade TEXT,
        estado TEXT,
        observacoes TEXT
      )
    ''');

    // 9. Produtos
    await db.execute('''
      CREATE TABLE IF NOT EXISTS produtos (
        id TEXT PRIMARY KEY,
        nome TEXT NOT NULL,
        impressoraPadraoId TEXT,
        tempoImpressaoMinutos INTEGER,
        tempoMaoDeObraMinutos INTEGER,
        pesoPurgaSuporteGramas REAL,
        quantidadeTrocasFilamento INTEGER DEFAULT 0,
        estoqueProntoUnidades INTEGER DEFAULT 0,
        precoVendaSugerido REAL,
        codigoBarrasProduto TEXT,
        linkModeloOriginal TEXT,
        licencaComercial TEXT,
        arquivoFatiadoNome TEXT,
        arquivoFatiadoPathLocal TEXT,
        thumbnailPath TEXT,
        quantidadePecasNaMesa INTEGER DEFAULT 1,
        fichaTecnicaJson TEXT
      )
    ''');

    // 10. Produto Filamentos (N:N)
    await db.execute('''
      CREATE TABLE IF NOT EXISTS produto_filamentos (
        id TEXT PRIMARY KEY,
        produtoId TEXT NOT NULL,
        filamentoId TEXT NOT NULL,
        pesoUtilizadoGramas REAL,
        slotAms INTEGER DEFAULT 1
      )
    ''');

    // 11. Produto Insumos (N:N)
    await db.execute('''
      CREATE TABLE IF NOT EXISTS produto_insumos (
        id TEXT PRIMARY KEY,
        produtoId TEXT NOT NULL,
        insumoId TEXT NOT NULL,
        quantidadeUtilizada INTEGER
      )
    ''');

    // 12. Vendas e Orçamentos
    await db.execute('''
      CREATE TABLE IF NOT EXISTS vendas (
        id TEXT PRIMARY KEY,
        codigoOrcamento TEXT,
        clienteId TEXT,
        canalVendaId TEXT,
        formaPagamentoId TEXT,
        dataCriacao TEXT,
        dataValidade TEXT,
        valorTotal REAL,
        valorFreteCobrado REAL DEFAULT 0,
        custoFretePago REAL DEFAULT 0,
        descontoAplicado REAL DEFAULT 0,
        valorJaPago REAL DEFAULT 0,
        statusOrcamento TEXT DEFAULT 'PENDENTE',
        statusPagamento TEXT DEFAULT 'PENDENTE',
        statusProducao TEXT DEFAULT 'ORCAMENTO',
        observacoes TEXT,
        filamentosJson TEXT,
        insumosJson TEXT,
        thumbnailBase64 TEXT,
        publicQuoteId TEXT,
        clientFeedback TEXT,
        produtoId TEXT,
        quantidadePecas INTEGER DEFAULT 1,
        dataPagamento TEXT,
        composicaoCustosJson TEXT
      )
    ''');

    // 13. Venda Itens (N:N)
    await db.execute('''
      CREATE TABLE IF NOT EXISTS venda_itens (
        id TEXT PRIMARY KEY,
        vendaId TEXT NOT NULL,
        produtoId TEXT NOT NULL,
        quantidade INTEGER,
        precoUnitarioPraticado REAL,
        custoUnitarioNaEpoca REAL
      )
    ''');

    // 14. Histórico Produção
    await db.execute('''
      CREATE TABLE IF NOT EXISTS historico_producao (
        id TEXT PRIMARY KEY,
        vendaId TEXT,
        produtoId TEXT NOT NULL,
        impressoraId TEXT NOT NULL,
        dataProducao TEXT,
        quantidadeProduzida INTEGER,
        status TEXT,
        custoTotalProducao REAL,
        observacoes TEXT,
        tempoImpressaoMinutos INTEGER DEFAULT 0,
        tipoOrdem TEXT DEFAULT 'VENDA',
        filamentosJson TEXT,
        insumosJson TEXT
      )
    ''');

    // 15. Movimentações de Caixa
    await db.execute('''
      CREATE TABLE IF NOT EXISTS movimentacoes_caixa (
        id TEXT PRIMARY KEY,
        tipo TEXT NOT NULL,
        categoria TEXT NOT NULL,
        referenciaId TEXT,
        descricao TEXT,
        valor REAL,
        dataMovimentacao TEXT,
        status TEXT
      )
    ''');

    // 16. Avarias e Perdas (Requisito Especial)
    await db.execute('''
      CREATE TABLE IF NOT EXISTS avarias (
        id TEXT PRIMARY KEY,
        tipoItem TEXT NOT NULL,
        itemId TEXT NOT NULL,
        itemNome TEXT NOT NULL,
        quantidadePerdida REAL,
        unidade TEXT,
        custoEstimadoPerda REAL,
        motivo TEXT NOT NULL,
        dataAvaria TEXT,
        observacoes TEXT
      )
    ''');

    // 17. Relatos de Bugs / Feedback de Testes
    await db.execute('''
      CREATE TABLE IF NOT EXISTS bug_reports (
        id TEXT PRIMARY KEY,
        titulo TEXT NOT NULL,
        modulo TEXT NOT NULL,
        gravidade TEXT NOT NULL,
        descricao TEXT,
        passos TEXT,
        status TEXT DEFAULT 'ABERTO',
        fotoBase64 TEXT,
        plataforma TEXT,
        dataCriacao TEXT
      )
    ''');

    // Inserir dados padrão no SQLite
    await _seedDefaults(db);
  }

  static Future<void> _onUpgrade(Database db, int oldVersion, int newVersion) async {
    if (oldVersion < 3) {
      await _onCreate(db, newVersion);
    }
    if (oldVersion < 4) {
      try {
        await db.execute(
          'ALTER TABLE configuracoes_gerais ADD COLUMN lucroMinimoProjeto REAL DEFAULT 0.0',
        );
      } catch (_) {}
    }
    if (oldVersion < 5) {
      try {
        await db.execute('ALTER TABLE vendas ADD COLUMN filamentosJson TEXT');
      } catch (_) {}
      try {
        await db.execute('ALTER TABLE vendas ADD COLUMN insumosJson TEXT');
      } catch (_) {}
    }
    if (oldVersion < 6) {
      try {
        await db.execute(
          'ALTER TABLE produtos ADD COLUMN quantidadePecasNaMesa INTEGER DEFAULT 1',
        );
      } catch (_) {}
      try {
        await db.execute('ALTER TABLE produtos ADD COLUMN fichaTecnicaJson TEXT');
      } catch (_) {}
    }
    if (oldVersion < 7) {
      try {
        await db.execute('ALTER TABLE vendas ADD COLUMN thumbnailBase64 TEXT');
      } catch (_) {}
      try {
        await db.execute('ALTER TABLE vendas ADD COLUMN publicQuoteId TEXT');
      } catch (_) {}
      try {
        await db.execute('ALTER TABLE vendas ADD COLUMN clientFeedback TEXT');
      } catch (_) {}
    }
    if (oldVersion < 8) {
      try {
        await db.execute(
          'ALTER TABLE configuracoes_gerais ADD COLUMN validadeOrcamentoDias INTEGER DEFAULT 15',
        );
      } catch (_) {}
    }
    if (oldVersion < 9) {
      try {
        await db.execute('ALTER TABLE vendas ADD COLUMN produtoId TEXT');
      } catch (_) {}
      try {
        await db.execute(
          'ALTER TABLE vendas ADD COLUMN quantidadePecas INTEGER DEFAULT 1',
        );
      } catch (_) {}
      try {
        await db.execute('ALTER TABLE vendas ADD COLUMN dataPagamento TEXT');
      } catch (_) {}
    }
    if (oldVersion < 10) {
      try {
        await db.execute('ALTER TABLE vendas ADD COLUMN composicaoCustosJson TEXT');
      } catch (_) {}
    }
    if (oldVersion < 11) {
      try {
        await db.execute('ALTER TABLE filamentos ADD COLUMN calibracaoJson TEXT');
      } catch (_) {}
      try {
        await db.execute(
          'ALTER TABLE historico_producao ADD COLUMN tempoImpressaoMinutos INTEGER DEFAULT 0',
        );
      } catch (_) {}
      try {
        await db.execute(
          "ALTER TABLE historico_producao ADD COLUMN tipoOrdem TEXT DEFAULT 'VENDA'",
        );
      } catch (_) {}
      try {
        await db.execute('ALTER TABLE historico_producao ADD COLUMN filamentosJson TEXT');
      } catch (_) {}
      try {
        await db.execute('ALTER TABLE historico_producao ADD COLUMN insumosJson TEXT');
      } catch (_) {}
    }
    if (oldVersion < 12) {
      try {
        await db.execute('ALTER TABLE insumos ADD COLUMN precoVendaAvulso REAL');
      } catch (_) {}
      try {
        await db.execute('ALTER TABLE insumos ADD COLUMN thumbnailBase64 TEXT');
      } catch (_) {}
    }
    if (oldVersion < 13) {
      try {
        await db.execute('ALTER TABLE filamentos ADD COLUMN fotoBase64 TEXT');
      } catch (_) {}
      try {
        await db.execute('ALTER TABLE impressoras ADD COLUMN calibracaoJson TEXT');
      } catch (_) {}
      try {
        await db.execute('ALTER TABLE insumos ADD COLUMN calibracaoJson TEXT');
      } catch (_) {}
      try {
        await db.execute('''
          CREATE TABLE IF NOT EXISTS bug_reports (
            id TEXT PRIMARY KEY,
            titulo TEXT NOT NULL,
            modulo TEXT NOT NULL,
            gravidade TEXT NOT NULL,
            descricao TEXT,
            passos TEXT,
            status TEXT DEFAULT 'ABERTO',
            fotoBase64 TEXT,
            plataforma TEXT,
            dataCriacao TEXT
          )
        ''');
      } catch (_) {}
    }
    if (oldVersion < 14) {
      for (final tbl in const ['impressoras', 'filamentos', 'insumos']) {
        try {
          await db.execute('ALTER TABLE $tbl ADD COLUMN dataCompra TEXT');
        } catch (_) {}
        try {
          await db.execute('ALTER TABLE $tbl ADD COLUMN parcelas INTEGER DEFAULT 1');
        } catch (_) {}
      }
    }
  }

  static Future<void> _seedDefaults(Database db) async {
    for (final table in _webStore.keys) {
      final items = _webStore[table]!;
      for (final item in items) {
        await db.insert(table, item, conflictAlgorithm: ConflictAlgorithm.ignore);
      }
    }
  }

  // ==========================================
  // PERSISTÊNCIA WEB (SHARED PREFERENCES / LOCALSTORAGE)
  // ==========================================
  static Future<void> init() async {
    if (!kIsWeb) {
      await database;
      return;
    }
    await _ensureWebInit();
  }

  static Future<void> _ensureWebInit() async {
    if (!kIsWeb || _webInitialized) return;
    _webInitialized = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      bool migratedFromPrefs = false;

      // Carrega tabela global de usuários locais (IndexedDB primeiro, com migração automática do localStorage)
      String? savedUsersJson = await WebStorage.read(_webUsersStorageKey);
      if (savedUsersJson == null || savedUsersJson.isEmpty) {
        savedUsersJson = prefs.getString(_webUsersStorageKey);
        if (savedUsersJson != null && savedUsersJson.isNotEmpty) {
          migratedFromPrefs = true;
        }
      }
      if (savedUsersJson != null && savedUsersJson.isNotEmpty) {
        final decodedUsers = jsonDecode(savedUsersJson);
        if (decodedUsers is List) {
          _webStore['usuarios'] = decodedUsers
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList();
        }
      }

      // Carrega tabelas operacionais do escopo ativo (IndexedDB primeiro, com migração do localStorage)
      String? savedJson = await WebStorage.read(_scopedWebStorageKey);
      if (savedJson == null || savedJson.isEmpty) {
        savedJson = prefs.getString(_scopedWebStorageKey);
        if (savedJson != null && savedJson.isNotEmpty) {
          migratedFromPrefs = true;
        }
      }
      if (savedJson != null && savedJson.isNotEmpty) {
        final decoded = jsonDecode(savedJson) as Map<String, dynamic>;
        for (final key in decoded.keys) {
          if (key == 'usuarios' && _activeUserScope != null) continue;
          final list = (decoded[key] as List?)
                  ?.map((e) => Map<String, dynamic>.from(e as Map))
                  .toList() ??
              [];
          _webStore[key] = list;
        }
        if (migratedFromPrefs) {
          await _persistWebStore();
        }
      } else {
        await _persistWebStore();
      }
    } catch (e) {
      debugPrint('Aviso ao carregar persistência Web: $e');
    }
  }

  static Future<void> _persistWebStore() async {
    if (!kIsWeb) return;
    try {
      final usersJson = jsonEncode(_webStore['usuarios'] ?? []);
      final operationalOnly = Map<String, dynamic>.from(_webStore);
      if (_activeUserScope != null) {
        operationalOnly.remove('usuarios');
      }
      final opJson = jsonEncode(operationalOnly);

      // Persiste no IndexedDB (sem limite de 5 MB do localStorage)
      final idbUsersOk = await WebStorage.write(_webUsersStorageKey, usersJson);
      final idbOpOk = await WebStorage.write(_scopedWebStorageKey, opJson);

      if (!idbUsersOk || !idbOpOk) {
        // Fallback seguro caso o navegador bloqueie IndexedDB (ex.: janela anônima restrita)
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString(_webUsersStorageKey, usersJson);
        await prefs.setString(_scopedWebStorageKey, opJson);
      }
    } catch (e) {
      debugPrint('Aviso ao salvar persistência Web: $e');
    }
  }

  static String generateId() => _uuid.v4();

  // ==========================================
  // OPERAÇÕES GENÉRICAS CRUD
  // ==========================================
  static Future<List<Map<String, dynamic>>> getAll(String table) async {
    if (kIsWeb) {
      await _ensureWebInit();
      final list = _webStore[table] ?? [];
      return list.map((e) => Map<String, dynamic>.from(e)).toList();
    }
    final db = await database;
    final rows = await db.query(table);
    return rows.map((e) => Map<String, dynamic>.from(e)).toList();
  }

  static Future<Map<String, dynamic>?> getById(String table, String id) async {
    if (kIsWeb) {
      await _ensureWebInit();
      final list = _webStore[table] ?? [];
      final match = list.where((e) => e['id'] == id);
      if (match.isEmpty) return null;
      return Map<String, dynamic>.from(match.first);
    }
    final db = await database;
    final results = await db.query(table, where: 'id = ?', whereArgs: [id]);
    return results.isNotEmpty ? Map<String, dynamic>.from(results.first) : null;
  }

  static Future<void> insert(String table, Map<String, dynamic> data) async {
    final values = Map<String, dynamic>.from(data);
    if (!values.containsKey('id') || values['id'] == null || values['id'].toString().isEmpty) {
      values['id'] = _uuid.v4();
    }

    if (kIsWeb) {
      await _ensureWebInit();
      final list = _webStore.putIfAbsent(table, () => []);
      final existingIdx = list.indexWhere((e) => e['id'] == values['id']);
      if (existingIdx >= 0) {
        list[existingIdx] = values;
      } else {
        list.add(values);
      }
      await _persistWebStore();
      if (!suppressSyncHooks && table != 'usuarios' && onRowUpserted != null) {
        onRowUpserted!(table, values['id'].toString(), Map<String, dynamic>.from(values));
      }
      return;
    }

    final db = await database;
    await db.insert(table, values, conflictAlgorithm: ConflictAlgorithm.replace);
    if (!suppressSyncHooks && table != 'usuarios' && onRowUpserted != null) {
      onRowUpserted!(table, values['id'].toString(), Map<String, dynamic>.from(values));
    }
  }

  static Future<void> update(String table, Map<String, dynamic> data, String id) async {
    final values = Map<String, dynamic>.from(data);
    values['id'] = id;

    if (kIsWeb) {
      await _ensureWebInit();
      final list = _webStore[table] ?? [];
      final index = list.indexWhere((e) => e['id'] == id);
      if (index >= 0) {
        list[index] = values;
      } else {
        list.add(values);
      }
      await _persistWebStore();
      if (!suppressSyncHooks && table != 'usuarios' && onRowUpserted != null) {
        onRowUpserted!(table, id, Map<String, dynamic>.from(values));
      }
      return;
    }

    final db = await database;
    await db.update(table, values, where: 'id = ?', whereArgs: [id]);
    if (!suppressSyncHooks && table != 'usuarios' && onRowUpserted != null) {
      onRowUpserted!(table, id, Map<String, dynamic>.from(values));
    }
  }

  static Future<void> delete(String table, String id) async {
    if (kIsWeb) {
      await _ensureWebInit();
      final list = _webStore[table] ?? [];
      list.removeWhere((e) => e['id'] == id);
      await _persistWebStore();
      if (!suppressSyncHooks && table != 'usuarios' && onRowDeleted != null) {
        onRowDeleted!(table, id);
      }
      return;
    }

    final db = await database;
    await db.delete(table, where: 'id = ?', whereArgs: [id]);
    if (!suppressSyncHooks && table != 'usuarios' && onRowDeleted != null) {
      onRowDeleted!(table, id);
    }
  }

  // ==========================================
  // AUTENTICAÇÃO E USUÁRIOS
  // ==========================================
  static Map<String, dynamic> _sanitizePublicUser(Map<String, dynamic> raw) {
    final copy = Map<String, dynamic>.from(raw);
    copy.remove('senha');
    return copy;
  }

  static Future<Map<String, dynamic>?> getUserByEmail(String email) async {
    final normalizedEmail = email.trim().toLowerCase();
    if (normalizedEmail.isEmpty) return null;

    if (kIsWeb) {
      await _ensureWebInit();
      final match = (_webStore['usuarios'] ?? []).where(
        (u) => (u['email'] ?? '').toString().toLowerCase() == normalizedEmail,
      );
      if (match.isEmpty) return null;
      return _sanitizePublicUser(match.first);
    }

    final db = await _authDatabase;
    final result = await db.query(
      'usuarios',
      where: 'email = ?',
      whereArgs: [normalizedEmail],
    );
    return result.isNotEmpty ? _sanitizePublicUser(result.first) : null;
  }

  static Future<Map<String, dynamic>?> login(String email, String password) async {
    final normalizedEmail = email.trim().toLowerCase();
    if (normalizedEmail.isEmpty || password.isEmpty) return null;

    if (kIsWeb) {
      await _ensureWebInit();
      final match = (_webStore['usuarios'] ?? []).where(
        (u) =>
            (u['email'] ?? '').toString().toLowerCase() == normalizedEmail &&
            (u['provider'] ?? 'local').toString().toLowerCase() == 'local',
      );
      if (match.isEmpty) return null;
      final user = match.first;
      final stored = (user['senha'] ?? '').toString();
      if (!PasswordHasher.verify(password, stored)) return null;
      return _sanitizePublicUser(user);
    }

    final db = await _authDatabase;
    final result = await db.query(
      'usuarios',
      where: 'email = ? AND provider = ?',
      whereArgs: [normalizedEmail, 'local'],
    );
    if (result.isEmpty) return null;

    final user = result.first;
    final stored = (user['senha'] ?? '').toString();
    if (!PasswordHasher.verify(password, stored)) return null;
    return _sanitizePublicUser(user);
  }

  static Future<void> upsertSocialUser({
    required String email,
    required String name,
    required String provider,
    required String firebaseUid,
  }) async {
    final normalizedEmail = email.trim().toLowerCase();
    final safeProvider = provider.trim().isEmpty ? 'social' : provider.trim().toLowerCase();

    if (kIsWeb) {
      await _ensureWebInit();
      final users = _webStore.putIfAbsent('usuarios', () => []);
      final index = users.indexWhere((u) => u['email'] == normalizedEmail);
      final userRecord = {
        'id': index >= 0 ? users[index]['id'] : users.length + 1,
        'email': normalizedEmail,
        // Nunca armazena UID nem senha em texto puro na coluna de credenciais locais
        'senha': '',
        'nome': name,
        'provider': safeProvider,
      };

      if (index >= 0) {
        users[index] = userRecord;
      } else {
        users.add(userRecord);
      }
      await _persistWebStore();
      return;
    }

    final db = await _authDatabase;
    final existing = await db.query(
      'usuarios',
      where: 'email = ?',
      whereArgs: [normalizedEmail],
    );

    final values = {
      'email': normalizedEmail,
      'senha': '',
      'nome': name,
      'provider': safeProvider,
    };

    if (existing.isEmpty) {
      await db.insert('usuarios', values);
    } else {
      await db.update('usuarios', values, where: 'email = ?', whereArgs: [normalizedEmail]);
    }
  }

  static Future<int> registerUser({
    required String email,
    required String password,
    required String name,
    String provider = 'local',
  }) async {
    final normalizedEmail = email.trim().toLowerCase();
    final hashedPassword = password.isEmpty ? '' : PasswordHasher.hash(password);

    if (kIsWeb) {
      await _ensureWebInit();
      final users = _webStore.putIfAbsent('usuarios', () => []);
      if (users.any((u) => u['email'] == normalizedEmail)) {
        throw Exception('Usuário já cadastrado.');
      }
      final newId = users.length + 1;
      users.add({
        'id': newId,
        'email': normalizedEmail,
        'senha': hashedPassword,
        'nome': name,
        'provider': provider,
      });
      await _persistWebStore();
      return newId;
    }

    final db = await _authDatabase;
    final exists = await db.query(
      'usuarios',
      where: 'email = ?',
      whereArgs: [normalizedEmail],
    );

    if (exists.isNotEmpty) {
      throw Exception('Usuário já cadastrado.');
    }

    return db.insert('usuarios', {
      'email': normalizedEmail,
      'senha': hashedPassword,
      'nome': name,
      'provider': provider,
    });
  }

  // ==========================================
  // GESTÃO DE ESTOQUE E BAIXA DE FILAMENTO / INSUMO
  // ==========================================

  /// Distribui o peso de purga/suporte proporcionalmente entre todos os slots vinculados
  /// (ponderado pelo peso de cada slot; ou igualmente se todos estiverem com 0g).
  static Map<String, double> distribuirBaixaFilamentosComPurga({
    required List<({String filamentoId, double pesoMesa})> slotsVinculados,
    required double pesoPurgaMesa,
    required double fatorMultiplicador,
  }) {
    if (fatorMultiplicador <= 0 || slotsVinculados.isEmpty) return {};
    final validSlots = slotsVinculados
        .where((s) => s.filamentoId.isNotEmpty && !s.filamentoId.startsWith('manual_'))
        .toList();
    if (validSlots.isEmpty) return {};

    final totalPesoBase = validSlots.fold<double>(
      0.0,
      (sum, s) => sum + (s.pesoMesa > 0 ? s.pesoMesa : 0.0),
    );
    final purgaEfetiva = pesoPurgaMesa > 0 ? pesoPurgaMesa : 0.0;

    final Map<String, double> mapa = {};
    for (final s in validSlots) {
      final pesoBase = s.pesoMesa > 0 ? s.pesoMesa : 0.0;
      double parcelaPurga = 0.0;
      if (purgaEfetiva > 0) {
        if (totalPesoBase > 0) {
          parcelaPurga = purgaEfetiva * (pesoBase / totalPesoBase);
        } else {
          parcelaPurga = purgaEfetiva / validSlots.length;
        }
      }
      final desconto = (pesoBase + parcelaPurga) * fatorMultiplicador;
      if (desconto > 0) {
        mapa[s.filamentoId] = (mapa[s.filamentoId] ?? 0.0) + desconto;
      }
    }
    return mapa;
  }

  /// Planeja a baixa de filamentos, suportando cascata automática para outros carretéis
  /// idênticos (mesmo material e cor) quando a demanda excede o saldo do carretel principal,
  /// além de apontar exatamente quanto faltou se o estoque total ainda for insuficiente.
  static ({
    List<({
      String filamentoId,
      String label,
      double descontar,
      double saldoAntes,
      double saldoDepois,
      bool isCascata,
    })> lancamentos,
    List<({
      String filamentoId,
      String label,
      double solicitado,
      double disponivel,
      double faltante,
    })> insuficientes,
    double totalDescontado,
    double totalFaltante,
  }) planFilamentDeduction({
    required Map<String, double> demandaPorFilamentoId,
    required List<Map<String, dynamic>> filamentosEstoque,
    bool permitirCascataMesmaCor = true,
  }) {
    final filById = <String, Map<String, dynamic>>{
      for (final f in filamentosEstoque)
        if (f['id'] != null) f['id'].toString(): f,
    };
    final saldoRestante = <String, double>{
      for (final f in filamentosEstoque)
        if (f['id'] != null)
          f['id'].toString():
              ((f['pesoAtualGramas'] as num?)?.toDouble() ?? 0.0).clamp(0.0, 999999.0),
    };

    String normText(dynamic v) => (v ?? '').toString().trim().toLowerCase();
    String normHex(dynamic v) =>
        (v ?? '').toString().replaceAll('#', '').trim().toUpperCase();
    String labelFor(Map<String, dynamic>? f, String fallbackId) {
      if (f == null) return 'Filamento ($fallbackId)';
      final marca = (f['marca'] ?? '').toString().trim();
      final cor = (f['corNome'] ?? '').toString().trim();
      final mat = (f['material'] ?? '').toString().trim();
      final base = [marca, cor].where((s) => s.isNotEmpty).join(' - ');
      return mat.isNotEmpty ? '$base ($mat)' : (base.isEmpty ? 'Filamento' : base);
    }

    final lancamentos = <({
      String filamentoId,
      String label,
      double descontar,
      double saldoAntes,
      double saldoDepois,
      bool isCascata,
    })>[];
    final insuficientes = <({
      String filamentoId,
      String label,
      double solicitado,
      double disponivel,
      double faltante,
    })>[];

    double totalDescontado = 0.0;
    double totalFaltante = 0.0;

    for (final entry in demandaPorFilamentoId.entries) {
      final filId = entry.key;
      final solicitado = entry.value;
      if (solicitado <= 0 || !solicitado.isFinite) continue;

      final principal = filById[filId];
      final principalLabel = labelFor(principal, filId);
      double restante = solicitado;
      double disponivelUsado = 0.0;

      // 1. Abate primeiro do carretel principal vinculado
      if (principal != null) {
        final saldoAntes = saldoRestante[filId] ?? 0.0;
        if (saldoAntes > 0.0001) {
          final usar = restante <= saldoAntes ? restante : saldoAntes;
          final saldoDepois = (saldoAntes - usar).clamp(0.0, 999999.0);
          saldoRestante[filId] = saldoDepois;
          restante -= usar;
          disponivelUsado += usar;
          totalDescontado += usar;
          lancamentos.add((
            filamentoId: filId,
            label: principalLabel,
            descontar: usar,
            saldoAntes: saldoAntes,
            saldoDepois: saldoDepois,
            isCascata: false,
          ));
        }
      }

      // 2. Se ainda faltar peso e cascata estiver ativa, busca outros carretéis iguais (mesma cor + material)
      if (restante > 0.009 && permitirCascataMesmaCor && principal != null) {
        final matAlvo = normText(principal['material']);
        final corNomeAlvo = normText(principal['corNome']);
        final corHexAlvo = normHex(principal['corHex']);
        final marcaAlvo = normText(principal['marca']);

        final candidatos = filamentosEstoque.where((f) {
          final id = f['id']?.toString() ?? '';
          if (id.isEmpty || id == filId) return false;
          if ((saldoRestante[id] ?? 0.0) <= 0.009) return false;
          final mesmaMat = normText(f['material']) == matAlvo;
          if (!mesmaMat) return false;
          final mesmaCorHex =
              corHexAlvo.length >= 6 && normHex(f['corHex']) == corHexAlvo;
          final mesmaCorNome =
              corNomeAlvo.isNotEmpty && normText(f['corNome']) == corNomeAlvo;
          return mesmaCorHex || mesmaCorNome;
        }).toList();

        // Prioriza mesma marca + maior saldo disponível
        candidatos.sort((a, b) {
          final aMarca = normText(a['marca']) == marcaAlvo ? 0 : 1;
          final bMarca = normText(b['marca']) == marcaAlvo ? 0 : 1;
          if (aMarca != bMarca) return aMarca.compareTo(bMarca);
          final sa = saldoRestante[a['id'].toString()] ?? 0.0;
          final sb = saldoRestante[b['id'].toString()] ?? 0.0;
          return sb.compareTo(sa);
        });

        for (final cand in candidatos) {
          if (restante <= 0.009) break;
          final candId = cand['id'].toString();
          final saldoAntes = saldoRestante[candId] ?? 0.0;
          if (saldoAntes <= 0.009) continue;
          final usar = restante <= saldoAntes ? restante : saldoAntes;
          final saldoDepois = (saldoAntes - usar).clamp(0.0, 999999.0);
          saldoRestante[candId] = saldoDepois;
          restante -= usar;
          disponivelUsado += usar;
          totalDescontado += usar;
          lancamentos.add((
            filamentoId: candId,
            label: labelFor(cand, candId),
            descontar: usar,
            saldoAntes: saldoAntes,
            saldoDepois: saldoDepois,
            isCascata: true,
          ));
        }
      }

      // 3. Se ainda faltar após verificar o(s) carretel(éis), registra déficit explícito
      if (restante > 0.009) {
        totalFaltante += restante;
        insuficientes.add((
          filamentoId: filId,
          label: principalLabel,
          solicitado: solicitado,
          disponivel: disponivelUsado,
          faltante: restante,
        ));
      }
    }

    return (
      lancamentos: lancamentos,
      insuficientes: insuficientes,
      totalDescontado: totalDescontado,
      totalFaltante: totalFaltante,
    );
  }

  /// Executa a baixa de filamentos usando o plano de cascata opcional e retorna o resumo real abatido/faltante.
  static Future<({
    double totalDescontado,
    double totalFaltante,
    int carreteisCascataUsados,
  })> darBaixaEstoqueFilamentosComCascata({
    required Map<String, double> demandaPorFilamentoId,
    bool permitirCascataMesmaCor = true,
  }) async {
    if (demandaPorFilamentoId.isEmpty) {
      return (totalDescontado: 0.0, totalFaltante: 0.0, carreteisCascataUsados: 0);
    }
    final allFils = await getAll('filamentos');
    final plan = planFilamentDeduction(
      demandaPorFilamentoId: demandaPorFilamentoId,
      filamentosEstoque: allFils,
      permitirCascataMesmaCor: permitirCascataMesmaCor,
    );

    int cascataCount = 0;
    for (final item in plan.lancamentos) {
      await darBaixaEstoqueFilamento(
        filamentoId: item.filamentoId,
        pesoGramas: item.descontar,
      );
      if (item.isCascata) cascataCount++;
    }
    return (
      totalDescontado: plan.totalDescontado,
      totalFaltante: plan.totalFaltante,
      carreteisCascataUsados: cascataCount,
    );
  }

  static Future<void> darBaixaEstoqueFilamento({
    required String filamentoId,
    required double pesoGramas,
  }) async {
    if (pesoGramas <= 0 || !pesoGramas.isFinite) return;
    final fil = await getById('filamentos', filamentoId);
    if (fil == null) return;

    final atual = (fil['pesoAtualGramas'] as num?)?.toDouble() ?? 0.0;
    final novoPeso = (atual - pesoGramas).clamp(0.0, 999999.0);

    final updated = Map<String, dynamic>.from(fil);
    updated['pesoAtualGramas'] = novoPeso;
    await update('filamentos', updated, filamentoId);
  }

  static Future<void> darBaixaEstoqueInsumo({
    required String insumoId,
    required int quantidade,
  }) async {
    if (quantidade <= 0) return;
    final ins = await getById('insumos', insumoId);
    if (ins == null) return;

    final atual = (ins['quantidadeAtual'] as num?)?.toInt() ?? 0;
    final novaQtd = (atual - quantidade).clamp(0, 999999);

    final updated = Map<String, dynamic>.from(ins);
    updated['quantidadeAtual'] = novaQtd;
    await update('insumos', updated, insumoId);
  }

  static Future<void> darBaixaManualInsumo({
    required String insumoId,
    required String insumoNome,
    required int quantidade,
    bool registrarVendaNoCaixa = false,
    double valorVendaTotal = 0.0,
    String? observacoes,
    String? clienteNome,
    String statusPagamento = 'PAGO',
  }) async {
    await darBaixaEstoqueInsumo(
      insumoId: insumoId,
      quantidade: quantidade,
    );

    if (registrarVendaNoCaixa && valorVendaTotal > 0) {
      final obsExtra =
          (observacoes != null && observacoes.trim().isNotEmpty) ? ' (${observacoes.trim()})' : '';
      final cliLimpo = (clienteNome ?? '').trim();
      final cliSufixo = cliLimpo.isNotEmpty ? ' • Cliente: $cliLimpo' : '';
      final statusNorm = statusPagamento.trim().toUpperCase() == 'PENDENTE' ? 'PENDENTE' : 'PAGO';
      await insert('movimentacoes_caixa', {
        'id': _uuid.v4(),
        'tipo': 'ENTRADA',
        'categoria': 'VENDA_INSUMO',
        'referenciaId': insumoId,
        'descricao': 'Venda avulsa de insumo: ${quantidade}x $insumoNome$obsExtra$cliSufixo',
        'valor': valorVendaTotal,
        'dataMovimentacao': DateTime.now().toIso8601String(),
        'status': statusNorm,
      });
    }
  }

  static Future<void> darEntradaEstoqueInsumo({
    required String insumoId,
    required int quantidade,
    double? valorPagoAdicional,
  }) async {
    if (quantidade <= 0) return;
    final ins = await getById('insumos', insumoId);
    if (ins == null) return;

    final atual = (ins['quantidadeAtual'] as num?)?.toInt() ?? 0;
    final comprada = (ins['quantidadeComprada'] as num?)?.toInt() ?? 0;
    final precoAtual = (ins['precoPacotePago'] as num?)?.toDouble() ?? 0.0;
    final custoUnit = comprada > 0 ? (precoAtual / comprada) : 0.0;

    final novaQtdAtual = (atual + quantidade).clamp(0, 999999);
    final novaQtdComprada = (comprada + quantidade).clamp(1, 999999);
    final incrementoPreco = valorPagoAdicional ?? (custoUnit * quantidade);

    final updated = Map<String, dynamic>.from(ins);
    updated['quantidadeAtual'] = novaQtdAtual;
    updated['quantidadeComprada'] = novaQtdComprada;
    updated['precoPacotePago'] = (precoAtual + incrementoPreco).clamp(0.0, 9999999.0);
    await update('insumos', updated, insumoId);
  }

  /// Devolve unidades ao saldo atual de um insumo sem alterar `quantidadeComprada` nem `precoPacotePago`
  /// (usado em desmontagem de conjuntos, cancelamentos ou estornos de exclusão).
  static Future<void> devolverEstoqueInsumo({
    required String insumoId,
    required int quantidade,
  }) async {
    if (quantidade <= 0) return;
    final ins = await getById('insumos', insumoId);
    if (ins == null) return;

    final atual = (ins['quantidadeAtual'] as num?)?.toInt() ?? 0;
    final updated = Map<String, dynamic>.from(ins);
    updated['quantidadeAtual'] = (atual + quantidade).clamp(0, 999999);
    await update('insumos', updated, insumoId);
  }

  /// Devolve gramas ao saldo atual de um filamento (estorno de exclusão/cancelamento), sem simular compra nova.
  static Future<void> devolverEstoqueFilamento({
    required String filamentoId,
    required double pesoGramas,
  }) async {
    if (pesoGramas <= 0) return;
    final fil = await getById('filamentos', filamentoId);
    if (fil == null) return;

    final atual = (fil['pesoAtualGramas'] as num?)?.toDouble() ?? 0.0;
    final inicial = (fil['pesoInicialGramas'] as num?)?.toDouble() ?? 1000.0;
    final novoPesoAtual = double.parse((atual + pesoGramas).clamp(0.0, 999999.0).toStringAsFixed(2));

    final updated = Map<String, dynamic>.from(fil);
    updated['pesoAtualGramas'] = novoPesoAtual;
    if (novoPesoAtual > inicial) {
      updated['pesoInicialGramas'] = novoPesoAtual;
    }
    await update('filamentos', updated, filamentoId);
  }

  /// Exclui um produto do catálogo e remove vínculos órfãos em `produto_filamentos` e `produto_insumos`.
  static Future<void> deleteProdutoComReceita(String produtoId) async {
    if (kIsWeb) {
      final prodFils = await getAll('produto_filamentos');
      for (final pf in prodFils) {
        if (pf['produtoId']?.toString() == produtoId && pf['id'] != null) {
          await delete('produto_filamentos', pf['id'].toString());
        }
      }
      final prodIns = await getAll('produto_insumos');
      for (final pi in prodIns) {
        if (pi['produtoId']?.toString() == produtoId && pi['id'] != null) {
          await delete('produto_insumos', pi['id'].toString());
        }
      }
      await delete('produtos', produtoId);
      return;
    }

    final db = await database;
    final filRows = await db.query(
      'produto_filamentos',
      columns: ['id'],
      where: 'produtoId = ?',
      whereArgs: [produtoId],
    );
    final insRows = await db.query(
      'produto_insumos',
      columns: ['id'],
      where: 'produtoId = ?',
      whereArgs: [produtoId],
    );
    await db.delete('produto_filamentos', where: 'produtoId = ?', whereArgs: [produtoId]);
    await db.delete('produto_insumos', where: 'produtoId = ?', whereArgs: [produtoId]);
    await db.delete('produtos', where: 'id = ?', whereArgs: [produtoId]);

    if (!suppressSyncHooks && onRowDeleted != null) {
      for (final r in filRows) {
        if (r['id'] != null) onRowDeleted!('produto_filamentos', r['id'].toString());
      }
      for (final r in insRows) {
        if (r['id'] != null) onRowDeleted!('produto_insumos', r['id'].toString());
      }
      onRowDeleted!('produtos', produtoId);
    }
  }

  static Future<void> darEntradaEstoqueFilamento({
    required String filamentoId,
    required double pesoGramas,
  }) async {
    if (pesoGramas <= 0) return;
    final fil = await getById('filamentos', filamentoId);
    if (fil == null) return;

    final atual = (fil['pesoAtualGramas'] as num?)?.toDouble() ?? 0.0;
    final inicial = (fil['pesoInicialGramas'] as num?)?.toDouble() ?? 1000.0;
    final novoPesoAtual = (atual + pesoGramas).clamp(0.0, 999999.0);
    final novoPesoInicial = novoPesoAtual > inicial ? novoPesoAtual : inicial;

    final updated = Map<String, dynamic>.from(fil);
    updated['pesoAtualGramas'] = novoPesoAtual;
    updated['pesoInicialGramas'] = novoPesoInicial;
    await update('filamentos', updated, filamentoId);
  }

  static Future<void> darEntradaEstoqueProduto({
    required String produtoId,
    required int quantidade,
  }) async {
    if (quantidade <= 0) return;
    final prod = await getById('produtos', produtoId);
    if (prod == null) return;

    final atual = (prod['estoqueProntoUnidades'] as num?)?.toInt() ?? 0;
    final updated = Map<String, dynamic>.from(prod);
    updated['estoqueProntoUnidades'] = (atual + quantidade).clamp(0, 999999);
    await update('produtos', updated, produtoId);
  }

  static Future<void> darBaixaVendaProduto({
    required String produtoId,
    required String produtoNome,
    required int quantidade,
    required double valorTotalVenda,
    bool registrarVendaNoCaixa = true,
  }) async {
    if (quantidade <= 0) return;
    final prod = await getById('produtos', produtoId);
    if (prod == null) return;

    final atual = (prod['estoqueProntoUnidades'] as num?)?.toInt() ?? 0;
    final updated = Map<String, dynamic>.from(prod);
    updated['estoqueProntoUnidades'] = (atual - quantidade).clamp(0, 999999);
    await update('produtos', updated, produtoId);

    if (registrarVendaNoCaixa && valorTotalVenda > 0) {
      await insert('movimentacoes_caixa', {
        'id': _uuid.v4(),
        'tipo': 'ENTRADA',
        'categoria': 'VENDA',
        'referenciaId': produtoId,
        'descricao': 'Venda Prateleira: ${quantidade}x $produtoNome',
        'valor': valorTotalVenda,
        'dataMovimentacao': DateTime.now().toIso8601String(),
        'status': 'PAGO',
      });
    }
  }

  static bool _codigoCorresponde(dynamic storedCode, String scannedCode) {
    final stored = (storedCode ?? '').toString().trim().toLowerCase();
    final scanned = scannedCode.trim().toLowerCase();
    if (stored.isEmpty || scanned.isEmpty) return false;
    if (stored == scanned) return true;

    // Comparação tolerante a zeros à esquerda em códigos numéricos (EAN/UPC)
    final storedNoZeros = stored.replaceFirst(RegExp(r'^0+'), '');
    final scannedNoZeros = scanned.replaceFirst(RegExp(r'^0+'), '');
    if (storedNoZeros.isNotEmpty && storedNoZeros == scannedNoZeros) {
      return true;
    }
    return false;
  }

  /// Busca um item pelo código de barras ou QR Code em Insumos, Produtos e Filamentos.
  static Future<Map<String, dynamic>?> buscarItemPorCodigo(String codigo) async {
    final cleanCode = codigo.trim();
    if (cleanCode.isEmpty) return null;

    final insumos = await getAll('insumos');
    for (final ins in insumos) {
      if (_codigoCorresponde(ins['codigoBarrasEan'], cleanCode) ||
          _codigoCorresponde(ins['id'], cleanCode)) {
        return {'tipo': 'INSUMO', 'item': ins};
      }
    }

    final produtos = await getAll('produtos');
    for (final prod in produtos) {
      final prodId = (prod['id'] ?? '').toString();
      final shortId = prodId.length >= 8 ? prodId.substring(0, 8) : prodId;
      if (_codigoCorresponde(prod['codigoBarrasProduto'], cleanCode) ||
          _codigoCorresponde(prodId, cleanCode) ||
          _codigoCorresponde(shortId, cleanCode)) {
        return {'tipo': 'PRODUTO', 'item': prod};
      }
    }

    final filamentos = await getAll('filamentos');
    for (final fil in filamentos) {
      if (_codigoCorresponde(fil['codigoBarrasEan'], cleanCode) ||
          _codigoCorresponde(fil['id'], cleanCode)) {
        return {'tipo': 'FILAMENTO', 'item': fil};
      }
    }

    return null;
  }

  /// Retorna o prazo padrão de validade dos orçamentos configurado em Configurações (padrão: 15 dias).
  static Future<int> getValidadeOrcamentoPadraoDias() async {
    final configs = await getAll('configuracoes_gerais');
    if (configs.isEmpty) return 15;
    final raw = (configs.first['validadeOrcamentoDias'] as num?)?.toInt();
    return (raw ?? 15).clamp(1, 365);
  }

  /// Encerra automaticamente orçamentos PENDENTES cuja dataValidade já passou.
  /// Retorna a lista de orçamentos recém-marcados como EXPIRADO.
  static Future<List<Map<String, dynamic>>> encerrarOrcamentosVencidos({DateTime? agora}) async {
    final now = agora ?? DateTime.now();
    final vendas = await getAll('vendas');
    final encerrados = <Map<String, dynamic>>[];
    for (final v in vendas) {
      final status = (v['statusOrcamento'] ?? 'PENDENTE').toString().toUpperCase();
      if (status != 'PENDENTE') continue;
      final rawVal = (v['dataValidade'] ?? '').toString().trim();
      if (rawVal.isEmpty) continue;
      final validade = DateTime.tryParse(rawVal);
      if (validade == null || !validade.isBefore(now)) continue;

      final updated = Map<String, dynamic>.from(v);
      updated['statusOrcamento'] = 'EXPIRADO';
      await update('vendas', updated, v['id'].toString());
      encerrados.add(updated);
    }
    return encerrados;
  }

  // ==========================================
  // REGISTRO DE AVARIAS E PERDAS
  // ==========================================
  static Future<void> registrarAvaria({
    required String tipoItem, // 'FILAMENTO', 'INSUMO', 'PRODUTO'
    required String itemId,
    required String itemNome,
    required double quantidadePerdida,
    required String unidade,
    required double custoEstimadoPerda,
    required String motivo,
    String? observacoes,
  }) async {
    final avariaId = _uuid.v4();
    final agora = DateTime.now().toIso8601String();

    // 1. Salvar na tabela de avarias
    await insert('avarias', {
      'id': avariaId,
      'tipoItem': tipoItem,
      'itemId': itemId,
      'itemNome': itemNome,
      'quantidadePerdida': quantidadePerdida,
      'unidade': unidade,
      'custoEstimadoPerda': custoEstimadoPerda,
      'motivo': motivo,
      'dataAvaria': agora,
      'observacoes': observacoes ?? '',
    });

    // 2. Dar baixa automática no estoque correspondente
    if (tipoItem == 'FILAMENTO') {
      await darBaixaEstoqueFilamento(
        filamentoId: itemId,
        pesoGramas: quantidadePerdida,
      );
    } else if (tipoItem == 'INSUMO') {
      await darBaixaEstoqueInsumo(
        insumoId: itemId,
        quantidade: quantidadePerdida.toInt(),
      );
    } else if (tipoItem == 'PRODUTO') {
      final prod = await getById('produtos', itemId);
      if (prod != null) {
        final atual = (prod['estoqueProntoUnidades'] as num?)?.toInt() ?? 0;
        final updated = Map<String, dynamic>.from(prod);
        updated['estoqueProntoUnidades'] = (atual - quantidadePerdida.toInt()).clamp(0, 999999);
        await update('produtos', updated, itemId);
      }
    }

    // 3. Registrar saída/perda no Caixa
    await insert('movimentacoes_caixa', {
      'id': _uuid.v4(),
      'tipo': 'SAIDA_DESPESA',
      'categoria': 'AVARIA',
      'referenciaId': avariaId,
      'descricao': 'Perda/Avaria: $itemNome ($motivo)',
      'valor': custoEstimadoPerda,
      'dataMovimentacao': agora,
      'status': 'PAGO',
    });
  }

  // ==========================================
  // EXPORTAÇÃO E BACKUP DE DADOS (JSON)
  // ==========================================
  /// Tabelas incluídas no backup JSON.
  /// A tabela 'usuarios' é EXCLUÍDA intencionalmente por segurança (nunca exporta login/senha).
  static const List<String> backupTables = [
    'configuracoes_gerais',
    'impressoras',
    'filamentos',
    'insumos',
    'canais_venda',
    'formas_pagamento',
    'clientes',
    'produtos',
    'produto_filamentos',
    'produto_insumos',
    'vendas',
    'venda_itens',
    'historico_producao',
    'movimentacoes_caixa',
    'avarias',
    'bug_reports',
  ];

  static Future<String> exportarBancoJson() async {
    final Map<String, dynamic> exportMap = {
      'backup_meta': {
        'versao': 2,
        'dataExportacao': DateTime.now().toIso8601String(),
        'incluiCredenciais': false,
      },
    };

    for (final table in backupTables) {
      exportMap[table] = await getAll(table);
    }

    try {
      exportMap['empresa_config'] = await CompanySettingsService.exportMap();
    } catch (_) {}

    return const JsonEncoder.withIndent('  ').convert(exportMap);
  }

  /// Restaura todos os dados operacionais do JSON (orçamentos de todos os status, produção,
  /// movimentações de caixa/payback, estoque, impressoras, clientes, produtos, configurações e empresa).
  /// Ignora sempre a tabela 'usuarios' para nunca sobrescrever nem falhar por credenciais/login.
  static Future<Map<String, int>> importarBancoJson(String jsonString) async {
    final decoded = jsonDecode(jsonString);
    if (decoded is! Map) {
      throw const FormatException('Formato de backup JSON inválido.');
    }
    final data = Map<String, dynamic>.from(decoded);
    final Map<String, int> resumoContagens = {};

    if (kIsWeb) {
      await _ensureWebInit();
      for (final table in backupTables) {
        if (!data.containsKey(table) || data[table] is! List) continue;
        final rawList = data[table] as List;
        final restored = <Map<String, dynamic>>[];
        for (final entry in rawList) {
          if (entry is! Map) continue;
          final row = Map<String, dynamic>.from(entry);
          if (!row.containsKey('id') || row['id'] == null || row['id'].toString().isEmpty) {
            row['id'] = _uuid.v4();
          }
          restored.add(row);
        }
        _webStore[table] = restored;
        resumoContagens[table] = restored.length;
      }
      await _persistWebStore();
    } else {
      final db = await database;
      await db.transaction((txn) async {
        for (final table in backupTables) {
          if (!data.containsKey(table) || data[table] is! List) continue;
          final rawList = data[table] as List;

          // Descobre as colunas reais da tabela no SQLite atual para nunca falhar por coluna extra/legada
          final tableInfo = await txn.rawQuery('PRAGMA table_info($table)');
          final validCols = tableInfo
              .map((col) => (col['name'] ?? '').toString())
              .where((name) => name.isNotEmpty)
              .toSet();
          if (validCols.isEmpty) continue;

          // Limpa a tabela operacional antes de restaurar o snapshot do backup (sem tocar em 'usuarios')
          await txn.delete(table);

          int count = 0;
          for (final entry in rawList) {
            if (entry is! Map) continue;
            final rawRow = Map<String, dynamic>.from(entry);
            if (!rawRow.containsKey('id') ||
                rawRow['id'] == null ||
                rawRow['id'].toString().isEmpty) {
              rawRow['id'] = _uuid.v4();
            }

            final filteredRow = <String, dynamic>{};
            for (final kv in rawRow.entries) {
              if (validCols.contains(kv.key)) {
                filteredRow[kv.key] = kv.value;
              }
            }
            if (filteredRow.isEmpty) continue;

            await txn.insert(
              table,
              filteredRow,
              conflictAlgorithm: ConflictAlgorithm.replace,
            );
            count++;
          }
          resumoContagens[table] = count;
        }
      });
    }

    // Restaura identidade da empresa (nome, logo e redes sociais para PDF) se presente no backup
    if (data['empresa_config'] is Map) {
      try {
        await CompanySettingsService.importMap(
          Map<String, dynamic>.from(data['empresa_config'] as Map),
        );
      } catch (_) {}
    }

    if (!suppressSyncHooks && onFullSnapshotChanged != null) {
      onFullSnapshotChanged!();
    }

    return resumoContagens;
  }

  // ==========================================
  // RESTAURAR DE FÁBRICA (LIMPAR TODAS AS TABELAS)
  // ==========================================
  static Future<void> limparTodosDados() async {
    const tabelasOperacionais = [
      'impressoras',
      'filamentos',
      'insumos',
      'clientes',
      'produtos',
      'produto_filamentos',
      'produto_insumos',
      'vendas',
      'venda_itens',
      'historico_producao',
      'movimentacoes_caixa',
      'avarias',
      'bug_reports',
    ];

    final defaultConfig = {
      'id': 'config_default',
      'valorKwh': 0.95,
      'valorHoraMaoDeObra': 25.0,
      'taxaFalhaPadraoPercentual': 10.0,
      'margemLucroPadraoPercentual': 100.0,
      'taxaImpostoPercentual': 6.0,
      'lucroMinimoProjeto': 0.0,
      'validadeOrcamentoDias': 15,
    };

    final defaultCanais = [
      {
        'id': 'canal_1',
        'nome': 'Venda Direta / Pix',
        'comissaoPercentual': 0.0,
        'taxaFixaPorVenda': 0.0,
        'taxaAntecipacaoPercentual': 0.0,
      },
      {
        'id': 'canal_2',
        'nome': 'Shopee',
        'comissaoPercentual': 14.0,
        'taxaFixaPorVenda': 4.0,
        'taxaAntecipacaoPercentual': 0.0,
      },
      {
        'id': 'canal_3',
        'nome': 'Mercado Livre',
        'comissaoPercentual': 16.0,
        'taxaFixaPorVenda': 6.0,
        'taxaAntecipacaoPercentual': 0.0,
      },
    ];

    final defaultFormas = [
      {'id': 'fp_1', 'nome': 'Pix', 'taxaPercentual': 0.0, 'diasParaCair': 0},
      {'id': 'fp_2', 'nome': 'Cartão Crédito 1x', 'taxaPercentual': 3.5, 'diasParaCair': 30},
      {'id': 'fp_3', 'nome': 'Dinheiro em Espécie', 'taxaPercentual': 0.0, 'diasParaCair': 0},
    ];

    if (kIsWeb) {
      await _ensureWebInit();
      for (final table in tabelasOperacionais) {
        _webStore[table] = [];
      }
      _webStore['configuracoes_gerais'] = [Map<String, dynamic>.from(defaultConfig)];
      _webStore['canais_venda'] = defaultCanais.map((e) => Map<String, dynamic>.from(e)).toList();
      _webStore['formas_pagamento'] = defaultFormas.map((e) => Map<String, dynamic>.from(e)).toList();
      await _persistWebStore();
      if (!suppressSyncHooks && onFullSnapshotChanged != null) {
        onFullSnapshotChanged!();
      }
      return;
    }

    final db = await database;
    final batch = db.batch();
    for (final table in tabelasOperacionais) {
      batch.delete(table);
    }
    batch.delete('configuracoes_gerais');
    batch.insert('configuracoes_gerais', defaultConfig);

    batch.delete('canais_venda');
    for (final c in defaultCanais) {
      batch.insert('canais_venda', c);
    }

    batch.delete('formas_pagamento');
    for (final f in defaultFormas) {
      batch.insert('formas_pagamento', f);
    }
    await batch.commit(noResult: true);

    if (!suppressSyncHooks && onFullSnapshotChanged != null) {
      onFullSnapshotChanged!();
    }
  }
}
