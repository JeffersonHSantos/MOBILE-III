# Documentação do Projeto — Trabalho Final

**Instituição:** Universidade de Passo Fundo (UPF)  
**Curso:** Análise e Desenvolvimento de Sistemas (ADS)  
**Disciplina:** Desenvolvimento Mobile III (2026/2)  
**Aluno:** Jefferson H. Santos  
**Matrícula:** 210017  
**Aplicação em Produção:** https://mobile-iii-3d.web.app

---

## 5.1 Descrição da Solução

- **Nome do aplicativo:** MOBILE-III 3D (`3D Calc & Management ERP`)
- **Problema que será resolvido:** Estúdios, makers e pequenas empresas de impressão 3D frequentemente precificam peças "no olho", esquecendo custos reais como energia elétrica (kWh), depreciação da impressora, manutenção por hora, mão de obra, perdas/falhas, torre de purga em impressões multicor (AMS) e taxas de marketplaces/cartão. Além disso, falta controle integrado entre orçamento, aprovação do cliente, validade de propostas, montagem de conjuntos (kits) sem prejuízo, estoque de filamentos/insumos, fila de produção, retorno financeiro (Payback/ROI) e trabalho colaborativo em equipe.
- **Público-alvo:** Makers, prestadores de serviço de impressão 3D, estúdios de prototipagem e microempreendedores (individuais ou familiares/em equipe) do setor de manufatura aditiva.
- **Principais funcionalidades:**
  - **Autenticação completa e segura:** cadastro próprio (`Cadastre-se`) com barra de força de senha, **confirmação oficial de e-mail** (`sendEmailVerification`), recuperação de senha (`Esqueci a senha`), login social Firebase (Google, GitHub e Apple com alto contraste no modo claro/escuro) e fallback local offline.
  - **Nuvem em Tempo Real & Estúdio Compartilhado (Cloud Firestore):** arquitetura híbrida offline-first com sincronização automática em `workspaces/{workspaceId}`, permitindo que múltiplas pessoas (cada uma com o próprio login) compartilhem estoque, orçamentos, produção, catálogo e caixa via código de convite temporário (`3D-XXXXXX` / WhatsApp) com papéis (`Dono`, `Editor`, `Visualizador`) protegidos por `firestore.rules`.
  - **Calculadora de Precificação 3D avançada:** multifilamento e AMS/multicor com modos **Do Estoque** e **Manual R$/kg**, importação automática de `.3mf` e `.gcode` (Bambu Studio, OrcaSlicer, PrusaSlicer e Cura) com auto-seleção de filamentos do estoque, preço/kg automático, **alerta de estoque insuficiente**, **Peças na Mesa** (valor total da mesa + unitário), **digitação direta de `%` de lucro/risco**, **Preço Comercial (`,90` / `,99`)**, **Lucro Mínimo por Projeto**, **Simulador de Desconto** (alertando lucro mínimo e prejuízo), **Comparador Multi-Canal** com troca em 1 toque, **ROI/Payback** por peça e persistência automática de rascunho.
  - **Copiar/Colar (`Ctrl+V`) e Envio de Fotos:** captura de fotos da área de transferência ou galeria com compressão automática via `<canvas>`, exibidas na Precificação, no Catálogo, nos Orçamentos, no `.PDF` e no Link Público do cliente.
  - **Propostas Comerciais Profissionais (`.PDF`, WhatsApp e Link Público Interativo):**
    - **`.PDF` Executivo:** cabeçalho escuro com identidade do estúdio, foto ampliada da peça, tabela de itens para Conjuntos, grade 2×2 de especificações, destaque de valor final/economia, marca d'água sutil e rodapé com ícones SVG das redes sociais.
    - **Link Público Interativo (`/orcamento?id=...`):** página white-label (sem login) com foto ampliável da peça, download de `.PDF`, botões **Aprovar / Recusar** conectados ao Firestore (movendo o orçamento automaticamente para *Aprovados* ou *Recusados* no ERP em tempo real com notificação e comentário do cliente), **prazo de validade configurável** em *Configurações* e **encerramento automático após vencimento** (bloqueando aprovação no servidor, ocultando preço antigo e direcionando o cliente para WhatsApp e redes sociais, além de botão **Renovar** em 1 clique no ERP).
  - **Catálogo de Produtos & Conjuntos (Kits) com Trava de Custo:** ficha técnica interna (qualidade, bico, camada, infill, paredes, suporte, brim — sem expor dados técnicos internos nem temperaturas ao cliente), reabertura na Precificação, etiquetas Code128 e montador **Montar Conjunto (Kit)** que soma peças do estoque, aplica descontos em `%`/`R$` com **trava rígida impedindo vender abaixo do custo total** e dá baixa automática das peças componentes na venda.
  - **Gestão Completa de Operação e Finanças:** busca/edição de orçamentos com sinal/pagamento e duplicação; Fila de Produção com filtros, troca de impressora e reenvio após falha; Estoque de filamentos com **Paleta de Cores (RGB/HEX/presets)**, filtros por material e scanner EAN; Financeiro com gráficos nativos em `CustomPainter`, filtros por período, exportação `.CSV` e **Payback Completo**; Avarias; Backup `.JSON` (excluindo credenciais por segurança); **Manual do Usuário** interativo e **Sobre o App** centralizados em *Configurações*.

---

## 5.2 Requisitos Funcionais

- **RF01:** O usuário poderá criar conta por e-mail/senha com confirmação oficial de e-mail, recuperar senha e autenticar-se via provedores sociais (Google, GitHub e Apple) ou conta local.
- **RF02:** O usuário poderá sincronizar todos os dados do estúdio em tempo real no Cloud Firestore e compartilhar o acesso com outros membros por meio de código/link de convite temporário (`24h`) com controle de papéis (`Dono`, `Editor`, `Visualizador`).
- **RF03:** O usuário poderá cadastrar, editar e excluir impressoras 3D (potência, aquisição, vida útil, manutenção/h), filamentos (com paleta de cores HEX/RGB, filtro por material e EAN) e insumos, acompanhando saldo e alertas de estoque mínimo.
- **RF04:** O usuário poderá calcular o preço de venda de peças individuais ou lotes (**Peças na Mesa**), selecionando filamentos do estoque ou manuais (2 casas decimais nas gramas), tempo, insumos, energia, depreciação, manutenção, mão de obra, taxa de falha, margem de lucro (editável manualmente), lucro mínimo, **preço comercial (`,90`/`,99`)**, simulador de desconto e comparador multi-canal.
- **RF05:** O usuário poderá importar arquivos `.3mf` e `.gcode` (Bambu Studio, OrcaSlicer, PrusaSlicer e Cura) para extrair tempo, peso, slots AMS, quantidade de peças, miniatura 3D e ficha técnica interna, bem como **colar (`Ctrl+V`) ou enviar fotos** comprimidas automaticamente.
- **RF06:** O usuário poderá exportar e compartilhar orçamentos (da Precificação, Catálogo, Conjuntos ou Orçamentos) via WhatsApp, **`.PDF` executivo** personalizado e **Link Público Interativo** (`/orcamento?id=...`) com foto e botões **Aprovar / Recusar** que atualizam o ERP automaticamente.
- **RF07:** O usuário poderá configurar o **prazo padrão de validade dos orçamentos** em *Configurações*; após o vencimento, orçamentos pendentes são encerrados automaticamente (com bloqueio nas regras do servidor), ocultam o preço antigo no link público direcionando para os meios de contato, e podem ser renovados em 1 clique no ERP.
- **RF08:** O usuário poderá montar **Conjuntos (Kits)** combinando peças do catálogo/estoque, somando seus valores, aplicando descontos **sem nunca ultrapassar o custo total mínimo** e dando baixa automática nos componentes ao vender.
- **RF09:** O usuário poderá gerenciar clientes, buscar/editar/duplicar orçamentos (com controle de sinal/pagamento), conduzir a fila de produção (filtros, troca de impressora, reenvio após falha e cancelamento) e registrar avarias.
- **RF10:** O usuário poderá acompanhar gráficos financeiros mensais/por categoria, filtrar períodos, exportar extrato `.CSV`, visualizar **Payback/ROI**, exportar/importar backup `.JSON` (sem credenciais), restaurar de fábrica, consultar o Manual interativo e alternar entre modo claro e escuro.

---

## 5.3 Tecnologias Utilizadas

- **Framework / Linguagem:** Flutter (Dart `^3.13.5`) com suporte Web, Android e Desktop.
- **Banco de Dados Local & Nuvem:**
  - SQLite nativo (`sqflite ^2.4.6`, schema `v8`, 16 tabelas isoladas por escopo) e `shared_preferences ^2.5.6` no Web.
  - **Cloud Firestore (`cloud_firestore ^7.2.0`)** em modo híbrido offline-first + tempo real, protegido por regras declarativas em `firestore.rules`.
- **Bibliotecas Utilizadas:**
  - `firebase_core` (`^5.2.0`), `firebase_auth` (`^7.1.0`), `cloud_firestore` (`^7.2.0`), `google_sign_in` (`^7.2.0`), `sign_in_with_apple` (`^8.2.0`)
  - `sqflite` (`^2.4.6`), `sqflite_common_ffi` (`^2.3.4`), `shared_preferences` (`^2.5.6`), `path` (`^1.9.1`)
  - `archive` (`^4.7.1`), `xml` (`^7.1.0`), `file_picker` (`^13.4.1`)
  - `pdf` (`^3.13.1`), `printing` (`^5.15.1`), `url_launcher` (`^6.3.3`)
  - `mobile_scanner` (`^7.5.0`), `barcode_widget` (`^2.0.4`)
  - `intl` (`^0.20.3`), `uuid` (`^4.6.0`), `flutter_riverpod` (`^3.5.0`)
  - `dart:js_interop` nativo para captura de `Ctrl+V` e compressão de imagens via `<canvas>` na Web
- **Serviços Externos:** Firebase Authentication, Cloud Firestore (`southamerica-east1`), Firebase Hosting (`mobile-iii-3d.web.app`) e integração direta com WhatsApp (`wa.me`) e redes sociais via `url_launcher`.

---

## 5.4 Arquitetura da Aplicação

- **Organização dos Diretórios:**
  - `lib/main.dart`: inicialização do Firebase, `DbHelper.init()`, `ThemeService.init()` e roteamento de deep-links (`/orcamento?id=...`, `/orcamento?q=...` e `/convite?c=...`).
  - `lib/database/db_helper.dart`: persistência local SQLite/Web (schema `v8`, isolamento por conta/estúdio, encerramento automático de vencidos, backup `.JSON` sem credenciais e hooks de sincronização).
  - `lib/services/`: regras de negócio e nuvem (`auth_service.dart`, `cloud_sync_service.dart`, `public_quote_service.dart`, `bundle_service.dart`, `image_paste_service.dart`, `pricing_calculator_service.dart`, `slicer_parser_service.dart`, `quote_export_service.dart`, `company_settings_service.dart`, `theme_service.dart`).
  - `lib/utils/`: utilitários compartilhados (`number_parser.dart`).
  - `lib/widgets/`: Design System e componentes reutilizáveis (`app_ui.dart`, `project_photo_picker.dart`, `filament_color_picker.dart`, `finance_charts.dart`, `barcode_scanner_modal.dart`, `social_brand_icons.dart`).
  - `lib/features/`: módulos isolados por domínio (`auth`, `home`, `pricing`, `quotes`, `production`, `filaments`, `clients`, `products`, `finance`, `damages`, `printers`, `settings`, `team`, `backup`, `manual`, `about`).
  - `firestore.rules`: políticas de autorização no servidor para `users`, `workspaces`, `invites` e `public_quotes`.
- **Padrão Arquitetural Utilizado:** **Feature-First** modularizada com separação clara entre apresentação (`features/*/screens`), design system (`widgets/`), regras de negócio/nuvem (`services/`) e persistência offline-first (`database/`).
- **Estratégia de Gerenciamento de Estado e Qualidade:** `StatefulWidget` (`setState`) combinado com `ValueNotifier` / `ValueListenableBuilder` (`ThemeService.themeMode`, `CloudSyncService.status`, `CloudSyncService.activeWorkspace`, `CloudSyncService.dataVersion` e `CloudSyncService.lastClientQuoteEvent`) para reatividade em tempo real, validado por **81 testes automatizados** (`flutter test`) e análise estática com 0 avisos (`flutter analyze`).
