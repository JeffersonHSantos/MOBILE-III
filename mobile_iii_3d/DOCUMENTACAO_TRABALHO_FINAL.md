# Documentação do Projeto — Trabalho Final

**Instituição:** Universidade de Passo Fundo (UPF)  
**Curso:** Análise e Desenvolvimento de Sistemas (ADS)  
**Disciplina:** Desenvolvimento Mobile III (2026/2)  
**Aluno:** Jefferson H. Santos  
**Matrícula:** 210017  

---

## 5.1 Descrição da Solução

- **Nome do aplicativo:** MOBILE-III 3D (`3D Calc & Management ERP`)
- **Problema que será resolvido:** Estúdios, makers e pequenas empresas de impressão 3D frequentemente precificam peças "no olho", esquecendo custos reais como energia elétrica (kWh), depreciação da impressora, manutenção por hora, mão de obra, perdas/falhas, torre de purga em impressões multicor (AMS) e taxas de marketplaces/cartão. Além disso, falta controle integrado entre orçamento, estoque de filamentos/insumos, fila de produção e retorno financeiro (Payback/ROI).
- **Público-alvo:** Makers, prestadores de serviço de impressão 3D, estúdios de prototipagem e microempreendedores do setor de manufatura aditiva.
- **Principais funcionalidades:**
  - Autenticação híbrida (login local e login social via Firebase Auth: Google, GitHub e Apple).
  - Calculadora de precificação multifilamento e AMS/multicor no estilo visual **ZoomCalc3D** (com modo **Do Estoque** e **Manual R$/kg**, importação automática de `.3mf` e `.gcode` compatível com Bambu Studio / OrcaSlicer / PrusaSlicer / Cura, persistência automática de rascunho ao trocar de aba, **Lucro Mínimo por Projeto**, botão **Arredondar Preço**, **ROI/Payback** por peça, **Detalhamento Visual** em barras percentuais, insumos com margem de lucro própria e taxas de canal/pagamento).
  - Exportação de orçamento para o cliente via **WhatsApp**, **PDF** (compartilhamento nativo com logo centralizado, marca d'água reta e ícones vetoriais das **redes sociais** configuradas no rodapé) e **Link** (com suporte completo ao modo claro/escuro).
  - Gestão de orçamentos (`PENDENTE → APROVADO / RECUSADO / CANCELADO`), com compartilhamento direto nos orçamentos pendentes, badge limpo `Em Produção` e opção de **Cancelar** tanto nos aprovados quanto na fila de produção (`AGUARDANDO_IMPRESSAO → IMPRIMINDO → SUCESSO / FALHA / CANCELADO`).
  - Controle de estoque de filamentos, insumos e impressoras 3D (com parser brasileiro de valores, cadastro de código de barras **EAN** com scanner embutido, alertas de estoque mínimo e etiquetas Code128).
  - Catálogo de produtos prontos com **Dar Entrada** e **Dar Baixa** (venda ou avaria) integrados ao caixa.
  - Módulo Financeiro com fluxo de caixa e **Payback/ROI** por impressora, filamento e insumo.
  - Aba **Manual do Usuário** interativa (guia completo de precificação, métricas, gestão de estoque, backup e FAQ em sanfona).
  - Gestão de avarias/perdas, configurações gerais/empresa/redes sociais, tema claro/escuro, **Restaurar de Fábrica** e backup/restauração por arquivo `.json`.

---

## 5.2 Requisitos Funcionais

- **RF01:** O usuário poderá criar conta e autenticar-se localmente (e-mail/senha) ou via provedores sociais (Google, GitHub e Apple).
- **RF02:** O usuário poderá cadastrar, editar e excluir impressoras 3D informando potência (W), valor de aquisição, vida útil (h) e custo de manutenção/hora.
- **RF03:** O usuário poderá cadastrar, editar e excluir carretéis de filamento e insumos, além de acompanhar o saldo restante e alertas de estoque mínimo.
- **RF04:** O usuário poderá calcular o preço de venda de peças 3D selecionando filamentos do estoque ou informando valores manualmente (R$/kg e gramas), tempo (`h:min`), insumos, energia, depreciação, manutenção, mão de obra, taxa de falha, lucro mínimo por projeto, arredondamento de preço e taxas de marketplace, com persistência de rascunho ao trocar de aba.
- **RF05:** O usuário poderá importar arquivos `.3mf` e `.gcode` (Bambu Studio, OrcaSlicer, PrusaSlicer e Cura) para preencher automaticamente tempo, peso e slots de filamento.
- **RF06:** O usuário poderá exportar e compartilhar orçamentos (tanto na Precificação quanto nos Orçamentos Pendentes) via WhatsApp, PDF personalizado com logo, marca d'água e redes sociais no rodapé, ou Link.
- **RF07:** O usuário poderá gerenciar clientes, aprovar ou cancelar orçamentos, enviar pedidos para a fila de produção e cancelar ordens em produção caso o cliente desista.
- **RF08:** O usuário poderá registrar entradas, baixas (venda/avaria) e lançamentos financeiros, acompanhando o Payback/ROI de impressoras, filamentos e insumos.
- **RF09:** O usuário poderá cadastrar e ler códigos de barras/QR (EAN) em filamentos, insumos e produtos, além de gerar etiquetas Code128.
- **RF10:** O usuário poderá exportar e importar backup completo em arquivo `.json`, restaurar o aplicativo de fábrica nas configurações, consultar o Manual interativo e alternar entre modo claro e escuro.

---

## 5.3 Tecnologias Utilizadas

- **Versão do Flutter:** `3.50.2` (Dart `3.14+`)
- **Banco de Dados:** SQLite nativo via `sqflite` (`^2.4.6`) no Android/Desktop (16 tabelas relacionais) e `shared_preferences` (`^2.5.6`) como fallback no Web e persistência de preferências.
- **Bibliotecas Utilizadas:**
  - `firebase_core` (`^5.2.0`), `firebase_auth` (`^7.1.0`), `google_sign_in` (`^7.2.0`), `sign_in_with_apple` (`^8.2.0`)
  - `sqflite` (`^2.4.6`), `sqflite_common_ffi` (`^2.3.4`), `shared_preferences` (`^2.5.6`), `path` (`^1.9.1`)
  - `archive` (`^4.7.1`), `xml` (`^7.1.0`), `file_picker` (`^13.4.1`)
  - `pdf` (`^3.13.1`), `printing` (`^5.15.1`), `url_launcher` (`^6.3.3`)
  - `mobile_scanner` (`^7.5.0`), `barcode_widget` (`^2.0.4`)
  - `intl` (`^0.20.3`), `uuid` (`^4.6.0`), `flutter_riverpod` (`^3.5.0`)
- **APIs Externas e Serviços:** Firebase Authentication, Firebase Hosting (`mobile-iii-3d.web.app`), integração com WhatsApp (`wa.me`) via `url_launcher`.

---

## 5.4 Arquitetura da Aplicação

- **Organização dos Diretórios:**
  - `lib/main.dart`: inicialização do Firebase, `DbHelper.init()` e `ThemeService.init()`.
  - `lib/database/db_helper.dart`: camada de persistência SQLite/Web (16 tabelas, CRUD e backup JSON).
  - `lib/services/`: regras de negócio e integrações (`auth_service.dart`, `theme_service.dart`, `pricing_calculator_service.dart`, `slicer_parser_service.dart`, `quote_export_service.dart`, `company_settings_service.dart`).
  - `lib/utils/`: utilitários compartilhados (`number_parser.dart` para parsing brasileiro de valores decimais/inteiros).
  - `lib/widgets/`: componentes reutilizáveis (`barcode_scanner_modal.dart`, `social_brand_icons.dart`).
  - `lib/features/`: módulos isolados por domínio (`auth`, `home`, `pricing`, `quotes`, `production`, `filaments`, `clients`, `products`, `finance`, `damages`, `printers`, `settings`, `backup`, `manual`, `about`).
- **Padrão Arquitetural Utilizado:** **Feature-First** modularizada com separação entre camada de apresentação (`features/*/screens`), camada de serviços/regras de negócio (`services/`) e camada de dados (`database/`).
- **Estratégia de Gerenciamento de Estado:** `StatefulWidget` (`setState`) para estado local de telas e `ValueNotifier<ThemeMode>` com `ValueListenableBuilder` no `ThemeService` para reatividade global do tema claro/escuro.
