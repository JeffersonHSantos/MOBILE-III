# mobile_iii_3d — Documentação Técnica (`3D Calc & ERP`)

Aplicativo Flutter completo (ERP & Calculadora de Precificação para Impressão 3D) com arquitetura **híbrida offline-first + sincronização em tempo real no Cloud Firestore**, **Estúdio Compartilhado por convite**, autenticação Firebase (E-mail/Senha com confirmação oficial de e-mail, Google, GitHub e Apple) + login local, **Link Público Interativo de Orçamento** (com foto, botões Aprovar/Recusar sincronizados e encerramento automático após validade), **Conjuntos/Kits com trava de custo**, **Copiar/Colar fotos (`Ctrl+V`)**, **`.PDF` executivo**, gráficos financeiros nativos e tema claro/escuro futurista.

**URL em produção (Firebase Hosting):** https://mobile-iii-3d.web.app

---

## Sumário

- [Stack & Dependências](#stack--dependências)
- [Inicialização e Rotas Deep-Link](#inicialização-e-rotas-deep-link)
- [Banco de Dados Local (Schema v8) & Cloud Firestore](#banco-de-dados-local-schema-v8--cloud-firestore)
- [Segurança no Servidor (`firestore.rules`)](#segurança-no-servidor-firestorerules)
- [Serviços (`lib/services/`)](#serviços-libservices)
- [Módulos (`lib/features/`)](#módulos-libfeatures)
- [Navegação e Design System](#navegação-e-design-system)
- [Configuração do Firebase](#configuração-do-firebase)
- [Testes Automatizados (81 testes)](#testes-automatizados-81-testes)
- [Build & Deploy](#build--deploy)
- [Executar Localmente](#executar-localmente)

---

## Stack & Dependências

| Pacote | Versão | Finalidade |
|---|---|---|
| `flutter` / `dart` | Dart `^3.13.5` | Framework UI multiplataforma (Web, Android, Desktop) |
| `firebase_core` | ^5.2.0 | Inicialização Firebase (`mobile-iii-3d`) |
| `firebase_auth` | ^7.1.0 | Cadastro/login E-mail/Senha, verificação de e-mail, reset e OAuth social |
| `cloud_firestore` | ^7.2.0 | Sincronização em tempo real por Estúdio Compartilhado e propostas públicas |
| `google_sign_in` | ^7.2.0 | Login Google |
| `sign_in_with_apple` | ^8.2.0 | Login Apple |
| `sqflite` | ^2.4.6 | SQLite nativo isolado por conta/estúdio (Android/iOS/Desktop) |
| `sqflite_common_ffi` | ^2.3.4 | SQLite FFI para testes automatizados |
| `shared_preferences` | ^2.5.6 | Persistência Web isolada por escopo + preferências de tema/empresa |
| `archive` / `xml` | ^4.7.1 / ^7.1.0 | Leitura completa de `.3mf` (ZIP, XML, preview 3D, peças na mesa, ficha técnica) |
| `file_picker` | ^13.4.1 | Importação `.3mf`/`.gcode`, galeria de fotos e exportar/importar `.json` |
| `pdf` / `printing` | ^3.13.1 / ^5.15.1 | Geração de proposta `.PDF` executiva com logo, marca d'água, foto e redes SVG |
| `url_launcher` | ^6.3.3 | Abertura de WhatsApp (`wa.me`), redes sociais e links externos |
| `barcode_widget` / `mobile_scanner` | ^2.0.4 / ^7.5.0 | Etiquetas Code128 e scanner de código de barras/QR (EAN) |
| `intl` / `uuid` | ^0.20.3 / ^4.6.0 | Formatação `pt_BR` (`R$`, datas) e UUIDv4 |
| `flutter_riverpod` | ^3.5.0 | Gerenciamento de estado disponível |
| `dart:js_interop` | SDK Dart | Captura nativa de `Ctrl+V` (colar foto) e compressão via `<canvas>` na Web |

---

## Inicialização e Rotas Deep-Link

**`lib/main.dart`** inicializa na ordem:

1. `WidgetsFlutterBinding.ensureInitialized()`
2. `await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform)`
3. `await DbHelper.init()` — prepara SQLite (schema v8) ou armazenamento Web
4. `await ThemeService.init()` — restaura tema Claro/Escuro
5. `MyApp` com roteamento dinâmico (`onGenerateRoute`):
   - `/orcamento?id=<ID>` — abre a **Proposta Pública Interativa** (`PublicQuoteScreen`) sem exigir login, carregando foto, identidade da empresa, itens de conjunto e botões **Aprovar / Recusar** do Firestore.
   - `/orcamento?q=<base64url>` — fallback offline retrocompatível.
   - `/convite?c=3D-XXXXXX` — captura `CloudSyncService.pendingInviteCode` e exibe aviso na tela de Login para conectar automaticamente ao Estúdio Compartilhado após entrar ou cadastrar-se.

---

## Banco de Dados Local (Schema v8) & Cloud Firestore

### Estratégia Híbrida Offline-First + Nuvem

| Camada | Mecanismo | Escopo / Estrutura |
|---|---|---|
| Local Nativo | `sqflite` (v8) | `app_faculdade_v3.db` (autenticação local) + `app_faculdade_v3_<scope>.db` (dados isolados por conta/estúdio) |
| Local Web | `shared_preferences` | `mobile_iii_3d_erp_users_v4` + `mobile_iii_3d_erp_db_v4_<scope>` |
| Nuvem (Firebase) | Cloud Firestore `(default)` (`southamerica-east1`) | `users/{uid}`, `workspaces/{workspaceId}/{tabela}/{rowId}`, `workspaces/{workspaceId}/meta/empresa_config`, `invites/{code}`, `public_quotes/{quoteId}` |

### Tabelas Operacionais (15 no backup/sync + `usuarios` local)

| Tabela | Descrição |
|---|---|
| `usuarios` | Credenciais locais (excluída intencionalmente do backup `.json` e do Firestore) |
| `configuracoes_gerais` | kWh, mão de obra/h, taxa de falha, margem padrão, imposto, **Lucro Mínimo por Projeto** e **Validade Padrão dos Orçamentos (dias)** |
| `impressoras` | Impressoras 3D (potência W, valor aquisição, vida útil h, manutenção/h, fornecedor, link, obs) |
| `filamentos` | Carretéis (marca, material, cor + **cor HEX**, pesos inicial/atual, preço, alerta mínimo, código EAN) |
| `insumos` | Insumos/embalagens (nome, categoria, qtd comprada/atual, preço, código EAN) |
| `canais_venda` | Canais/marketplaces (comissão %, taxa fixa por venda, taxa antecipação) |
| `formas_pagamento` | Formas de pagamento (taxa maquininha %, dias para cair) |
| `clientes` | Clientes (nome, WhatsApp, email, observações) |
| `produtos` | Catálogo de peças prontas **e Conjuntos/Kits** (`quantidadePecasNaMesa`, `arquivoFatiadoNome`, `fichaTecnicaJson` com foto/preview, ficha técnica interna, custo unitário e composição de kit) |
| `produto_filamentos` / `produto_insumos` | Receita de materiais e insumos vinculados ao produto |
| `vendas` | Orçamentos (`PENDENTE`, `APROVADO`, `RECUSADO`, `CANCELADO`, `EXPIRADO`), sinal/pagamento, filamentos/insumos JSON, **`thumbnailBase64`**, **`publicQuoteId`** e **`clientFeedback`** |
| `venda_itens` | Itens de venda |
| `historico_producao` | Fila de produção (`AGUARDANDO_IMPRESSAO`, `IMPRIMINDO`, `SUCESSO`, `FALHA`, `CANCELADO`) |
| `movimentacoes_caixa` | Fluxo de caixa (entradas, saídas, payback de máquinas/materiais) |
| `avarias` | Registro de perdas/avarias com baixa de estoque e lançamento no caixa |

---

## Segurança no Servidor (`firestore.rules`)

- **`users/{uid}`:** leitura e escrita exclusivas do próprio usuário autenticado.
- **`workspaces/{workspaceId}` e subcoleções:** acesso restrito a `memberUids`; o dono gerencia membros e convites; `editor` pode ler e alterar dados operacionais; `viewer` é bloqueado para escrita diretamente nas regras do servidor.
- **`invites/{code}`:** `allow list: if false` (nunca listável), uso único, validade de 24h e validação do papel (`editor` / `viewer`) no aceite.
- **`public_quotes/{quoteId}`:** `allow list: if false`, `allow get: if true` (apenas dados comerciais, sem custos internos); cliente sem login pode alterar **somente** `status` de `PENDENTE` para `APROVADO` ou `RECUSADO` (junto com nome/observação), **apenas enquanto `expiresAt > request.time`** e sem poder alterar o valor final.

---

## Serviços (`lib/services/`)

- **`AuthService`:** login/cadastro E-mail/Senha (Firebase Auth + fallback local), `sendEmailVerification`, `checkEmailVerified`, `sendPasswordResetEmail`, login social Google/GitHub/Apple e tratamento amigável de erros em português.
- **`CloudSyncService`:** sincronização híbrida em tempo real para **Estúdio Compartilhado** (`workspaces/{workspaceId}`), geração/aceite de códigos de convite (`3D-XXXXXX`), gerenciamento de membros/papéis, listener em tempo real das propostas públicas pendentes (`refreshPublicQuoteListeners`) e disparo de `lastClientQuoteEvent` quando um cliente aprova ou recusa pelo link.
- **`PublicQuoteService`:** publicação de propostas comerciais curtas (`/orcamento?id=QXXXXXXX`) com foto e marca do estúdio, leitura pública, registro da decisão do cliente, bloqueio por validade e renovação de links vencidos (`renewPublicQuote`).
- **`PricingCalculatorService`:** cálculo completo (filamentos multicor/AMS, purga, trocas, insumos com margem própria, energia, depreciação, manutenção, mão de obra, risco de falha, lucro mínimo, **Peças na Mesa** com valor da mesa + unitário, **Preço Comercial `,90` / `,99`** e cálculo reverso de marketplace).
- **`BundleService`:** motor de **Conjuntos / Kits** juntando peças do catálogo/estoque, calculando soma original, kits montáveis em prateleira, **trava rígida de custo mínimo** (impede desconto abaixo do custo total das peças) e baixa automática dos componentes ao vender um conjunto.
- **`ImagePasteService`** (`image_paste_web.dart` / `image_paste_stub.dart`): captura de imagens via **`Ctrl+V`** (pilha LIFO para telas/modais), botão **Colar**, seleção da galeria e compressão automática via `<canvas>` (~40–90 KB em JPEG).
- **`QuoteExportService`:** envio via **WhatsApp**, geração de **`.PDF` executivo** (cabeçalho escuro, foto em destaque, tabela de itens de conjunto, grade 2×2, destaque de economia, marca d'água e ícones SVG das redes sociais) e **Link Interativo** (auto-salvando o orçamento em *Pendentes* quando disparado direto da Precificação ou Catálogo).
- **`SlicerParserService`:** parse de `.3mf` e `.gcode` (Bambu Studio, OrcaSlicer, PrusaSlicer e Cura), extraindo peso com 2 casas decimais, tempo, slots AMS com cores, `plateCopies`, preview 3D `.3mf` e ficha técnica interna (`altura`, `bico`, `camada`, `infill`, `paredes`, `suporte`, `brim` — sem expor temperaturas ao cliente).
- **`CompanySettingsService`:** nome da empresa, logo (base64) e redes sociais (Instagram, WhatsApp, Facebook, Discord, TikTok, Site/Loja), isolado por escopo e sincronizado no Firestore.
- **`ThemeService` & `NumberParser`:** alternância global Claro/Escuro persistida e parser numérico brasileiro resiliente (`89,90`, `3.850,00`, `R$ 120,00`).

---

## Módulos (`lib/features/`)

1. **Auth (`LoginScreen`, `RegisterScreen`, `EmailVerificationScreen`):** cadastro completo com barra de força de senha, confirmação oficial de e-mail, "Esqueci a senha", banner de convite pendente e botões sociais Google/Apple/GitHub com alto contraste nos modos Claro e Escuro.
2. **Home (`HomeScreen`):** menu lateral responsivo (Desktop) e barra inferior + menu "Mais" (Mobile), Hero com status de nuvem ao vivo, KPIs clicáveis, **Alertas Inteligentes**, card de **Payback das Impressoras**, últimos orçamentos e notificações ao vivo quando um cliente aprova/recusa um link.
3. **Precificação (`PricingCalculatorScreen`):** importação `.3mf`/`.gcode` com auto-seleção de filamentos do estoque + preço/kg + alerta de estoque insuficiente, **Peças na Mesa**, digitação direta de `%` de lucro/risco, **Preço Comercial (`,90`/`,99`)**, **Copiar/Colar Foto (`Ctrl+V`)**, **Simulador de Desconto** (alertando lucro mínimo/prejuízo), **Comparador Multi-Canal** (troca de canal em 1 toque) e botão **Link** que já salva em *Pendentes*.
4. **Orçamentos (`QuotesScreen` & `PublicQuoteScreen`):** abas `Pendentes`, `Aprovados`, `Recusados` (incluindo cancelados e encerrados) e `Todos`; busca ao vivo; foto no card e edição com sinal/pagamento; duplicação; **selos de validade/urgência**; **auto-encerramento de vencidos**; botão **Renovar (+Xd)** que reativa o mesmo link; e feedback do cliente exibido no card. Na página pública (`/orcamento?id=...`), layout white-label com foto ampliável, tabela de conjunto, `.PDF`, botões **Aprovar / Recusar** e estado **Orçamento Encerrado** ocultando o valor antigo e direcionando para WhatsApp e redes sociais.
5. **Produção (`ProductionQueueScreen`):** resumo de status no topo, filtros (`Ativas`, `Concluídas`, `Falhas`, `Todas`), troca de impressora na fila, reenvio após falha/cancelamento e baixa automática de estoque + lançamento no caixa ao concluir.
6. **Estoque (`FilamentsScreen` + `PrintersScreen`):** abas **Filamentos** (com **Paleta de Cores** RGB/HEX/presets e filtros por material), **Insumos** (EAN + scanner) e **Impressoras 3D** (com confirmação antes de excluir).
7. **Catálogo & Conjuntos (`ProductsScreen` + `BundleBuilderScreen`):** filtros **Todos / Peças / Conjuntos**, preview 3D / foto (`Ctrl+V`), ficha técnica interna, reabertura na Precificação, envio de orçamento direto, etiquetas Code128, e montador **Montar Conjunto (Kit)** com soma automática, desconto em `%`/`R$` **blindado pelo piso de custo** e baixa automática dos componentes ao vender o kit.
8. **Clientes (`ClientsScreen`):** cadastro completo e histórico de contatos.
9. **Financeiro (`FinanceScreen` + `finance_charts.dart`):** gráficos nativos em `CustomPainter` (fluxo mensal em barras e rosca por categoria), filtros de período (`7D`, `30D`, `MÊS`, `TUDO`), exportação `.CSV`, confirmação de exclusão e aba de **Payback Completo**.
10. **Avarias (`DamagesScreen`):** baixa de perdas de filamento, insumo ou peça com impacto automático no caixa.
11. **Configurações Hub (`SettingsScreen`, `TeamWorkspaceScreen`, `BackupScreen`, `ManualScreen`, `AboutScreen`):**
    - Central unificada com **Equipe & Estúdio Compartilhado** (convites `3D-XXXXXX`, WhatsApp, papéis Dono/Editor/Visualizador), **Backup & Restauração (`.JSON` sem login/senha + painel Firestore + migração de dados antigos Web)**, **Manual do Usuário** e **Sobre o App**.
    - Modo Escuro Futurista, identidade da empresa/logo/redes sociais, parâmetros globais (incluindo **Lucro Mínimo** e **Validade Padrão dos Orçamentos**), canais de venda, formas de pagamento e **Restaurar de Fábrica**.

---

## Navegação e Design System

Definido em **`lib/widgets/app_ui.dart`** (`AppColors`, `AppThemeX`, `tabularStyle`, `AppStatusBadge`, `AppSectionHeader`, `AppEmptyState`, `showConfirmDeleteDialog`):

| Token | Claro | Escuro |
|---|---|---|
| Background | `#F4F6FB` | `#090D16` |
| Surface / Card | `#FFFFFF` | `#111827` |
| Surface Alt | `#F8FAFC` | `#0F172A` |
| Primary | `#4F46E5` | `#6366F1` / `#818CF8` |
| Accent Cyan | `#06B6D4` | `#22D3EE` |

---

## Configuração do Firebase

Projeto: **`mobile-iii-3d`** (`southamerica-east1`)

1. **Authentication → Sign-in method:** habilitados **E-mail/senha**, **Google** e **GitHub** (Apple opcional).
2. **Cloud Firestore:** banco `(default)` ativo em `southamerica-east1`, regras publicadas a partir de `mobile_iii_3d/firestore.rules`.
3. **Firebase Hosting:** publicado em https://mobile-iii-3d.web.app (com rewrite SPA em `firebase.json` para suportar `/orcamento` e `/convite`).

---

## Testes Automatizados (81 testes)

```bash
cd mobile_iii_3d
flutter analyze --no-pub
flutter test --no-pub
```

| Arquivo de teste | O que cobre |
|---|---|
| `auth_service_test.dart` | Login local, credenciais inválidas, usuário social e logout |
| `bugs_fixes_test.dart` | `NumberParser` BR, vírgula, rascunho na Precificação, peças na mesa, preço comercial `,90`/`,99`, alerta de estoque, catálogo com ficha técnica/reuso, EAN, Restaurar de Fábrica, Lucro Mínimo, Redes Sociais e `ManualScreen` |
| `bundles_pdf_and_login_test.dart` | Contraste dos botões sociais no Modo Escuro, `BundleService` (soma, trava de custo mínimo, venda com baixa dos componentes), `.PDF` executivo (peça e conjunto), `BundleBuilderScreen` e auto-salvamento do botão Link na Precificação |
| `damages_and_erp_test.dart` | Fluxo de orçamentos/produção, avarias, scanner QR/EAN e backup/importação `.json` (excluindo login/senha) |
| `erp_modules_test.dart` | Clientes, Precificação, Configurações e Financeiro |
| `filament_color_picker_test.dart` | Paleta de cores (HEX/RGB/presets) no cadastro/edição de filamentos |
| `gcode_benchmark_test.dart` | Benchmark com arquivos `.gcode` reais validados contra ZoomCalc3D |
| `home_screen_test.dart` | Dashboard, navegação e logout |
| `login_screen_test.dart` | Formulário de login local |
| `onda2_features_test.dart` | Gráficos/filtros/CSV no Financeiro, busca/edição/sinal/duplicar em Orçamentos, filtros/troca de impressora/reenvio na Produção, Simulador de Desconto e Comparador Multi-Canal |
| `photos_and_interactive_quote_test.dart` | `PublicQuoteService`, `CloudSyncService.applyClientDecisionLocally` (Aprovado/Recusado), `ProjectPhotoPickerCard`, `PublicQuoteScreen` interativa (aprovar e recusar com motivo rápido) e `QuotesScreen` com foto/feedback |
| `pricing_calculator_test.dart` | Precificação monocolor, AMS multicor, paridade ZoomDigital, arredondamento `,90`/`,99` e Peças na Mesa |
| `printers_screen_test.dart` | Cadastro e listagem de impressoras |
| `quote_expiration_test.dart` | Validade configurável em Configurações, `DbHelper.encerrarOrcamentosVencidos`, tela de Link Público encerrado (ocultando preço antigo e destacando contato) e renovação em 1 clique |
| `redesign_onda1_test.dart` | Hub de Configurações, rota `/orcamento?q=...`, filtros por material, preview `.3mf`, confirmações de exclusão e Payback no Dashboard |
| `register_and_cloud_sync_test.dart` | Cadastro (`RegisterScreen`), validação de senhas, isolamento por conta, convites/papéis do Estúdio Compartilhado, `EmailVerificationScreen`, `BackupScreen`, `TeamWorkspaceScreen` e rota `/convite?c=...` |
| `slicer_parser_test.dart` | Parse de `.gcode` e `.3mf` (AMS multi-plate, slots com 0g e `plateCopies`) |
| `widget_test.dart` | Smoke test da aplicação |

**Resultado validado:** `81/81 All tests passed!` e `flutter analyze`: `No issues found!`

---

## Build & Deploy

```bash
cd mobile_iii_3d

# 1. Publicar regras do Cloud Firestore
firebase deploy --only firestore:rules --project mobile-iii-3d

# 2. Compilar Web de produção
flutter build web --release

# 3. Publicar no Firebase Hosting
firebase deploy --only hosting --project mobile-iii-3d
```

---

## Executar Localmente

```bash
cd mobile_iii_3d
flutter pub get
flutter run -d chrome --web-port 8080
```

**Conta demo local (offline):** `admin@teste.com` / `123456`  
**Conta na nuvem (recomendado):** clique em **Cadastre-se** ou entre com **Google / GitHub** para ativar sincronização no Firestore, Estúdio Compartilhado e Link Interativo de Orçamento.
