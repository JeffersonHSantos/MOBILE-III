# mobile_iii_3d — Documentação Técnica

Aplicativo Flutter (ERP para impressão 3D) com persistência SQLite/SharedPreferences, autenticação híbrida Firebase + local, tema futurista claro/escuro e 11 módulos de gestão.

---

## Sumário

- [Stack & Dependências](#stack--dependências)
- [Inicialização e Configuração](#inicialização-e-configuração)
- [Banco de Dados](#banco-de-dados)
- [Serviços](#serviços)
- [Módulos (Features)](#módulos-features)
- [Navegação e Layout](#navegação-e-layout)
- [Tema Claro / Escuro](#tema-claro--escuro)
- [Configuração dos Provedores Sociais Firebase](#configuração-dos-provedores-sociais-firebase)
- [Testes](#testes)
- [Build](#build)
- [Executar Localmente](#executar-localmente)

---

## Stack & Dependências

| Pacote | Versão | Finalidade |
|---|---|---|
| `flutter` | SDK 3.50.1 | Framework UI |
| `firebase_core` | ^5.2.0 | Firebase base |
| `firebase_auth` | ^7.1.0 | Autenticação Firebase |
| `google_sign_in` | ^7.2.0 | Login Google |
| `sign_in_with_apple` | ^8.2.0 | Login Apple |
| `sqflite` | ^2.4.6 | SQLite nativo (Android/iOS/Desktop) |
| `sqflite_common_ffi` | ^2.3.4 | SQLite FFI para testes |
| `shared_preferences` | ^2.5.6 | Fallback Web + persistência de tema/empresa |
| `path` | ^1.9.1 | Utilitários de caminho de arquivo |
| `archive` | ^4.7.1 | Leitura de `.3mf` (ZIP) |
| `file_picker` | ^13.4.1 | Seleção de arquivos `.3mf`, `.gcode`, imagens |
| `uuid` | ^4.6.0 | Geração de IDs únicos (tipo UUIDv4) |
| `intl` | ^0.20.3 | Formatação de moeda `pt_BR` |
| `flutter_riverpod` | ^3.5.0 | Gerenciamento de estado (disponível) |
| `xml` | ^7.1.0 | Parse XML do `.3mf` |
| `barcode_widget` | ^2.0.4 | Geração de etiquetas Code128 |
| `mobile_scanner` | ^7.5.0 | Leitor de código de barras/QR |
| `pdf` | ^3.13.1 | Geração de PDF de orçamento |
| `printing` | ^5.15.1 | Impressão/exportação de PDF |
| `url_launcher` | ^6.3.3 | Abertura de links WhatsApp e externos |

---

## Inicialização e Configuração

**`lib/main.dart`** realiza na ordem:

1. `WidgetsFlutterBinding.ensureInitialized()`
2. `await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform)`
3. `await DbHelper.init()` — cria/migra o banco SQLite ou inicializa o fallback Web
4. `await ThemeService.init()` — carrega o `ThemeMode` salvo em SharedPreferences
5. `runApp(MyApp())` com `ValueListenableBuilder<ThemeMode>` envolvendo o `MaterialApp`

---

## Banco de Dados

### Estratégia Offline-First

| Plataforma | Mecanismo | Arquivo / Chave |
|---|---|---|
| Android / iOS / Desktop | `sqflite` | `app_faculdade_v3.db` |
| Web (Flutter Web) | `shared_preferences` | `mobile_iii_3d_erp_db_v3` (JSON) |

### Tabelas (16)

| Tabela | Descrição |
|---|---|
| `usuarios` | Usuários locais (nome, email, senha hash, provider) |
| `impressoras` | Impressoras 3D (potência W, valor aquisição, vida útil h, manutenção/h, fornecedor, link, obs) |
| `filamentos` | Carretéis (marca, material, cor, pesos inicial/atual, preço, alerta mínimo, código de barras) |
| `insumos` | Insumos/embalagens (nome, categoria, qtd comprada/atual, preço, margem de lucro revenda) |
| `produtos` | Catálogo de produtos prontos (nome, categoria, preço, estoque atual/mínimo, código de barras) |
| `clientes` | Clientes (nome, telefone WhatsApp, email, endereço) |
| `vendas` | Orçamentos (nome item, filamentos JSON, insumos JSON, preço, status, cliente) |
| `historico_producao` | Fila de produção (orçamento ref, status, impressora, observações, data) |
| `movimentacoes_caixa` | Fluxo de caixa (tipo, categoria, descrição, valor, data, status PAGO) |
| `canais_venda` | Canais de venda (nome, taxa marketplace %, imposto %) |
| `formas_pagamento` | Formas de pagamento (nome, taxa adicional %) |
| `configuracoes_gerais` | Config global (kWh, mão de obra/h, margens padrão, taxa de falha) |
| `catalogo_produtos` | (alias/futuro) |
| `avarias` | Registros de avaria/perda (tipo, item ref, quantidade, motivo, data) |
| `movimentacoes_prateleira` | Entradas e baixas de estoque do catálogo de produtos |
| `configuracoes_empresa` | Nome e logo (base64) da empresa para PDFs |

### API CRUD — `DbHelper`

```dart
DbHelper.insert(tabela, dados)       // → String id (UUID)
DbHelper.getAll(tabela)              // → List<Map<String, dynamic>>
DbHelper.getById(tabela, id)         // → Map<String, dynamic>?
DbHelper.update(tabela, dados, id)   // → void
DbHelper.delete(tabela, id)          // → void
DbHelper.exportarBancoJson()         // → String (JSON completo)
DbHelper.importarBancoJson(json)     // → void (substitui tudo)
```

---

## Serviços

### `AuthService`
Login local (hash + SharedPreferences) e Firebase Auth social.  
Métodos: `signIn`, `signUp`, `signInWithGoogle`, `signInWithGitHub`, `signInWithApple`, `signOut`, `currentUser`.

### `ThemeService`
```dart
ThemeService.themeMode   // ValueNotifier<ThemeMode>
ThemeService.isDark      // bool
ThemeService.toggle()    // alterna e persiste
ThemeService.setDark(bool)
ThemeService.lightTheme  // ThemeData claro (primary #4F46E5)
ThemeService.darkTheme   // ThemeData escuro (bg #090D16, primary #6366F1)
```

### `PricingCalculatorService`
Motor de cálculo de precificação. Recebe:
- `FilamentCostItem[]` — slots de filamento (material, preço/kg, peso g)
- `InsumoCostItem[]` — insumos (custo unitário, quantidade, margem de lucro %)
- Parâmetros: impressora, tempo impressão, tempo M.O., trocas AMS, purga (g), segundos/troca, kWh, manutenção/h, margens, taxas de canal e pagamento

Retorna `PricingResult` com todos os campos de custo e preços sugeridos (venda direta, marketplace).

### `QuoteExportService`
- `exportarWhatsApp(calc, clienteWhatsApp)` — abre `wa.me` com texto pré-formatado
- `exportarPdf(calc, empresaNome, empresaLogoBytes)` — gera PDF com marca d'água do logo
- `exportarLink(calc)` — copia dados formatados para o clipboard

### `SlicerParserService`
Parse de `.3mf` (ZIP com XML `slice_info.config` e miniatura) e `.gcode` via regex para extrair tempo, filamento e pesos usados.

### `CompanySettingsService`
Salva/carrega nome e logo da empresa via SharedPreferences (logo em base64).

---

## Módulos (Features)

### 🔐 Auth — `LoginScreen`
- Formulário email + senha com validação
- Botões sociais com ícones vetoriais oficiais (Google, Apple, GitHub) via `CustomPainter`
- Gradiente de fundo + card com sombra
- Usuário demo: `admin@teste.com` / `123456`

### 🏠 Home — `HomeScreen` + `_DashboardView`
- **Desktop (≥ 800px):** `NavigationRail` lateral com `ValueListenableBuilder` para o botão de tema
- **Mobile:** AppBar mínimo + rodapé arrastável horizontalmente com chips de todos os 11 módulos (estilo catálogo ZoomDigital)
- Dashboard com métricas (Orçamentos Pendentes, Em Produção, Impressoras, Clientes) e tiles de acesso rápido

### 🧮 Pricing — `PricingCalculatorScreen`
- Formulário responsivo (2 colunas no desktop, coluna única no mobile)
- Seções colapsáveis em `_SectionCard`: Impressora, Filamentos, Insumos, Margens, Canal/Pagamento
- Suporte a múltiplos slots de filamento (AMS/Multicor)
- Margem de lucro global e **margem de lucro específica para insumos** (slider 0–300%)
- Importação `.3mf`/`.gcode` via `FilePicker`
- Painel de resumo: `_CostBreakdownBar` + `_ResumoRow` + preços de venda direta e marketplace
- Exportação: WhatsApp / PDF / Link (disponível no painel de resumo e na bottom bar mobile)
- Botão **Salvar como Orçamento**

### 📋 Quotes — `QuotesScreen`
- Listagem de orçamentos por status (`PENDENTE`, `APROVADO`)
- Ações: aprovar orçamento, enviar para produção

### 🏭 Production — `ProductionQueueScreen`
- Fila com status `AGUARDANDO_IMPRESSAO → IMPRIMINDO → SUCESSO / FALHA`
- Finalização com sucesso: baixa automática de filamentos/insumos + entrada no caixa
- Finalização com falha: lançamento automático em avarias

### 📦 Filaments — `FilamentsScreen` *(3 abas)*
| Aba | Conteúdo |
|---|---|
| **Filamentos** | Carretéis com barra de progresso de consumo, alerta de estoque baixo, edição completa, exclusão |
| **Insumos** | Lista com custo unitário, edição (incluindo margem de lucro), exclusão |
| **Impressoras 3D** | Cards com potência, amortização/h, custo total/h, **botões Editar e Excluir**, modal de edição completo com todos os campos |

Modal de edição de impressora possui campos: Nome, Potência (W), Preço Pago (R$), Vida Útil (h), Manutenção/h (R$), Fornecedor, Link de Compra, Observações.

### 👥 Clients — `ClientsScreen`
- CRUD de clientes com nome, telefone, email, endereço

### 🛍️ Products — `ProductsScreen`
- Catálogo de produtos prontos
- **Dar Entrada:** incremento de estoque com modal
- **Dar Baixa:** `SegmentedButton` Venda / Avaria com lançamento automático no caixa
- Geração de etiqueta Code128

### 💰 Finance — `FinanceScreen` *(2 abas)*
| Aba | Conteúdo |
|---|---|
| **Caixa & Extrato** | Cards resumo (entradas, saídas, saldo), mini-card de payback de máquinas, lista de movimentações |
| **Payback Completo** | Card geral de payback, filtros por chip (Todos / Impressoras / Filamentos / Insumos), cards individuais com `LinearProgressIndicator` |

Lançamento manual de movimentações (entrada ou saída) com tipo e categoria.

### ⚠️ Damages — `DamagesScreen`
- Registro de avarias: filamento (g), insumo (un), produto/peça
- Lançamento automático de saída no caixa

### ⚙️ Settings — `SettingsScreen`
- Configurações globais: kWh, mão de obra/h, margens padrão
- **Identidade da Empresa:** nome (usado no PDF) + upload de logo (marca d'água no PDF)
- Toggle de Modo Claro/Escuro

### ☁️ Backup — `BackupScreen`
- Exportar banco completo como JSON
- Importar banco a partir de JSON (substitui dados existentes)

---

## Navegação e Layout

### Mobile (< 800px)
```
AppBar fixo:  [Logo 3D Calc & ERP]  [🌙 Tema]  [→ Logout]
Conteúdo:     _pages[_selectedIndex]
Rodapé:       ← [Início] [Precificação] [Orçamentos] ... [Backup] →
              (ListView horizontal arrastável com chips animados)
```

### Desktop (≥ 800px)
```
NavigationRail lateral  |  _pages[_selectedIndex]
(ícone + label, 11 destinos, botão de tema + logout no trailing)
```

---

## Tema Claro / Escuro

| Token | Claro | Escuro |
|---|---|---|
| Scaffold BG | `#F1F5F9` | `#090D16` |
| Primary | `#4F46E5` (indigo) | `#6366F1` |
| Secondary | `#06B6D4` (ciano) | `#22D3EE` |
| Surface / Card | `#FFFFFF` | `#111827` |
| AppBar BG | `#0F172A` | `#0F172A` |

O `ThemeService` persiste a preferência via `SharedPreferences` e notifica toda a árvore de widgets via `ValueNotifier<ThemeMode>`.

---

## Configuração dos Provedores Sociais Firebase

No **Firebase Console**, habilite **Authentication > Sign-in method**:

1. **Google** — adicione o SHA-1/SHA-256 do certificado em Project Settings > Android
2. **GitHub** — configure OAuth App no GitHub e insira Client ID + Secret no Firebase
3. **Apple** — requer Apple Developer Account; configure Service ID no Firebase

Para Web, adicione o domínio em **Authentication > Settings > Authorized domains**.

Após qualquer mudança de configuração:

```bash
flutterfire configure
flutter pub get
flutter run -d chrome --web-port 8080
```

---

## Testes

```bash
# Dentro de mobile_iii_3d/
flutter test -j 1
```

| Arquivo de teste | O que cobre |
|---|---|
| `erp_modules_test.dart` | Widgets de Filamentos, Insumos, Produtos, Clientes, Avarias |
| `home_screen_test.dart` | Dashboard, navegação e logout |
| `login_screen_test.dart` | Formulário de login local |
| `pricing_calculator_test.dart` | Cálculos de precificação (monocolor e AMS multicor) |

**Resultado esperado:** `19/19 All tests passed!`

---

## Build

```bash
# Web (produção)
flutter build web --release
# Output: build/web/

# Android APK
flutter build apk --release

# Análise de código
flutter analyze
# Esperado: No issues found
```

---

## Executar Localmente

```bash
cd mobile_iii_3d
flutter pub get
flutter run -d chrome --web-port 8080
```

**Login demo:** `admin@teste.com` / `123456`
