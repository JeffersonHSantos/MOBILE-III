# MOBILE-III 3D — 3D Calc & Management ERP

Aplicativo multiplataforma em **Flutter** para gestão completa, precificação blindada contra prejuízos, controle de estoque, fila de produção e controle financeiro (fluxo de caixa e Payback/ROI) voltado a estúdios e operações de impressão 3D.

- **Autor:** Jefferson Henrique Alves Dos Santos
- **Projeto Flutter:** [`mobile_iii_3d/`](./mobile_iii_3d/README.md)
- **Firebase Project ID:** `mobile-iii-3d` (Project Number: `478700436412`)

---

## Sumário

- [Visão Geral e Funcionalidades](#visão-geral-e-funcionalidades)
- [Arquitetura e Decisões Técnicas](#arquitetura-e-decisões-técnicas)
- [Estrutura do Repositório](#estrutura-do-repositório)
- [Pré-requisitos e Ambiente](#pré-requisitos-e-ambiente)
- [Como Iniciar e Rodar](#como-iniciar-e-rodar)
- [Testes e Build](#testes-e-build)
- [Fluxo Principal do ERP](#fluxo-principal-do-erp)
- [Módulos do ERP](#módulos-do-erp)
- [Documentação Relacionada](#documentação-relacionada)

---

## Visão Geral e Funcionalidades

### 🔐 Autenticação
- Login local com SQLite/SharedPreferences (email + senha)
- Login social via **Firebase Auth**: Google, GitHub e Apple
- Fluxo *popup-first* no Web com *fallback redirect*

### 🧮 Calculadora de Precificação Multifilamento & AMS/Multicor
- Suporte a múltiplos filamentos/cores por peça, com preço/kg e peso individual
- Campos AMS/Multicor: trocas de filamento, tempo por troca (padrão 75s), torre de purga (g)
- Inclusão de insumos/embalagens do estoque com **margem de lucro configurável por insumo**
- Energia elétrica, depreciação + manutenção da impressora, mão de obra, taxa de falha, margem de lucro geral
- Taxas de canal de venda (marketplace), forma de pagamento e imposto
- **Importação automática** de arquivos `.3mf` e `.gcode`

### 📤 Exportação de Orçamento para Cliente
- Envio pelo **WhatsApp** (link `wa.me`)
- Exportação em **PDF** com nome/logo da empresa como marca d'água
- Geração de **link compartilhável** via clipboard

### 📦 Estoque
- **Filamentos:** cadastro de carretéis (marca, material, cor, peso, preço), edição completa, alerta de estoque mínimo
- **Insumos:** cadastro com categoria, quantidade, preço pago, **margem de lucro para revenda**; edição completa
- **Impressoras 3D:** cadastro com potência (W), valor de aquisição, vida útil (h), manutenção/h, fornecedor, link de compra, observações; **edição e exclusão completas**
- Dar **Entrada** em qualquer produto da prateleira (incremento de estoque)
- Dar **Baixa** como Venda ou Avaria — com lançamento automático no caixa
- Leitura de código de barras/QR com `mobile_scanner`
- Geração de etiquetas Code128 com `barcode_widget`

### 👥 Clientes & Orçamentos
- Cadastro de clientes com telefone (WhatsApp) e endereço
- Orçamentos com ciclo de vida: `PENDENTE → APROVADO → Produção`

### 🏭 Fila de Produção
- Ciclo completo: `AGUARDANDO_IMPRESSAO → IMPRIMINDO → SUCESSO / FALHA`
- Finalização com sucesso: baixa de estoque e entrada no caixa
- Finalização com falha: lançamento automático em Avarias

### 💰 Financeiro
- Fluxo de caixa: entradas, saídas (estoque, investimento, despesa) e saldo
- **Payback/ROI** por categoria: Impressoras, Filamentos e Insumos (com filtro por chip)
- Visão geral de payback com barra de progresso e percentual recuperado

### ⚙️ Configurações
- Valor kWh, mão de obra/hora, margens padrão, taxa de falha
- **Identidade da Empresa:** nome no PDF + upload de logo (marca d'água)
- **Modo Claro / Escuro** com tema futurista (indigo `#4F46E5`, ciano `#22D3EE`, fundo escuro `#090D16`)

### 🔄 Backup
- Exportação e importação completa do banco em **JSON**

---

## Arquitetura e Decisões Técnicas

| Decisão | Detalhe |
|---|---|
| **Feature-First** | `lib/features/` com pasta por domínio; serviços isolados em `lib/services/` |
| **Persistência Offline-First** | `sqflite` (Android/iOS/Desktop) + `SharedPreferences` como fallback Web |
| **Banco de dados** | `app_faculdade_v3.db` — 16 tabelas relacionais (veja schema no README do app) |
| **Gerenciamento de tema** | `ThemeService` com `ValueNotifier<ThemeMode>` + `SharedPreferences`; `ValueListenableBuilder` em toda a UI |
| **Layout Responsivo** | `NavigationRail` no desktop ≥ 800px; rodapé arrastável com chips no mobile |
| **Firebase Auth** | Firebase 5.x — popup no Web, redirect como fallback; provedores: Google, GitHub, Apple |
| **Sem ORM** | Restrição acadêmica: somente `sqflite` nativo, sem Drift ou Isar |

---

## Estrutura do Repositório

```text
MOBILE-III/
├── README.md                              ← Documentação geral (este arquivo)
├── Prompt Mestre do Projeto.md            ← Especificação e regras de negócio
├── Regras para Assistentes de IA.md       ← Diretrizes base do projeto
└── mobile_iii_3d/                         ← Projeto Flutter principal
    ├── README.md                          ← Documentação técnica do app
    ├── pubspec.yaml
    ├── lib/
    │   ├── main.dart                      ← Inicialização (Firebase + DbHelper + ThemeService)
    │   ├── firebase_options.dart
    │   ├── database/db_helper.dart        ← CRUD + backup JSON (16 tabelas)
    │   ├── services/
    │   │   ├── auth_service.dart
    │   │   ├── theme_service.dart         ← ThemeMode com ValueNotifier + persistência
    │   │   ├── company_settings_service.dart ← Nome/logo da empresa
    │   │   ├── pricing_calculator_service.dart
    │   │   ├── quote_export_service.dart  ← WhatsApp/PDF/Link
    │   │   └── slicer_parser_service.dart ← .3MF e .GCODE
    │   ├── widgets/
    │   │   ├── barcode_scanner_modal.dart
    │   │   └── social_brand_icons.dart    ← Ícones vetoriais Google/Apple/GitHub
    │   └── features/
    │       ├── auth/       → LoginScreen
    │       ├── home/       → HomeScreen + DashboardView
    │       ├── pricing/    → PricingCalculatorScreen
    │       ├── quotes/     → QuotesScreen
    │       ├── production/ → ProductionQueueScreen
    │       ├── filaments/  → FilamentsScreen (Filamentos + Insumos + Impressoras 3D)
    │       ├── clients/    → ClientsScreen
    │       ├── products/   → ProductsScreen (Prateleira + Dar Entrada/Baixa)
    │       ├── finance/    → FinanceScreen (Caixa + Payback)
    │       ├── damages/    → DamagesScreen
    │       ├── printers/   → PrintersScreen (desktop)
    │       ├── settings/   → SettingsScreen
    │       └── backup/     → BackupScreen
    └── test/
        ├── erp_modules_test.dart
        ├── home_screen_test.dart
        ├── login_screen_test.dart
        └── pricing_calculator_test.dart
```

---

## Pré-requisitos e Ambiente

| Requisito | Versão |
|---|---|
| Flutter | `3.50.1` |
| Dart | `3.14.0` |
| Navegador | Google Chrome (execução Web) |
| Android SDK | Opcional — apenas para build/run nativo Android |

---

## Como Iniciar e Rodar

```bash
cd mobile_iii_3d
flutter pub get
flutter run -d chrome --web-port 8080
```

### Credenciais de Demonstração (Login Local)

| Campo | Valor |
|---|---|
| E-mail | `admin@teste.com` |
| Senha | `123456` |

> Para login social (Google, GitHub, Apple), consulte a [configuração Firebase](./mobile_iii_3d/README.md#configuração-dos-provedores-sociais-firebase).

---

## Testes e Build

Execute dentro de `mobile_iii_3d/`:

```bash
# Análise estática
flutter analyze

# Testes (flag -j 1 evita lock no SQLite entre isolates)
flutter test -j 1

# Build de produção para Web
flutter build web --release
```

**Resultado esperado:** 19/19 testes passados · `No issues found`

---

## Fluxo Principal do ERP

```
Precificação → Orçamento (PENDENTE)
                    ↓ aprovado pelo cliente
              Orçamento (APROVADO)
                    ↓ enviar para produção
              Fila de Produção (AGUARDANDO_IMPRESSAO)
                    ↓ iniciar
              Fila de Produção (IMPRIMINDO)
                    ↓
           ┌────────┴────────┐
        SUCESSO            FALHA
    (baixa estoque    (registro em
     + caixa +)        Avarias)
```

---

## Módulos do ERP

| # | Módulo | Acesso Mobile | Acesso Desktop |
|---|---|---|---|
| 1 | 🏠 Início / Dashboard | ✅ Rodapé | ✅ Rail |
| 2 | 🧮 Precificação & AMS | ✅ Rodapé | ✅ Rail |
| 3 | 📋 Orçamentos | ✅ Rodapé | ✅ Rail |
| 4 | 🏭 Produção | ✅ Rodapé | ✅ Rail |
| 5 | 📦 Estoque (Filamentos/Insumos/Impressoras) | ✅ Rodapé | ✅ Rail |
| 6 | 👥 Clientes | ✅ Rodapé | ✅ Rail |
| 7 | 🛍️ Produtos / Prateleira | ✅ Rodapé | ✅ Rail |
| 8 | 💰 Financeiro & Payback | ✅ Rodapé | ✅ Rail |
| 9 | ⚠️ Avarias | ✅ Rodapé | ✅ Rail |
| 10 | ⚙️ Configurações | ✅ Rodapé | ✅ Rail |
| 11 | ☁️ Backup JSON | ✅ Rodapé | ✅ Rail |

---

## Documentação Relacionada

- [mobile_iii_3d/README.md](./mobile_iii_3d/README.md) — Documentação técnica detalhada: banco de dados, schema, telas, serviços e Firebase
- [Prompt Mestre do Projeto.md](./Prompt%20Mestre%20do%20Projeto.md) — Especificação original do produto e fórmulas de cálculo
- [Regras para Assistentes de IA.md](./Regras%20para%20Assistentes%20de%20IA.md) — Diretrizes base do projeto
