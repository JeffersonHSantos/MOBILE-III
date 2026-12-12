# Bru e Jeff 3D — ERP & Calculadora de Precificação 3D

Sistema multiplataforma (Web PWA, Android e Desktop) desenvolvido em **Flutter + Firebase** para gestão completa de estúdios e negócios de impressão 3D.

**App Web (Produção):** https://mobile-iii-3d.web.app

---

## Principais Módulos

- **Precificação 3D & Leitor `.3MF` / `.GCODE`:** leitura nativa de arquivos do Bambu Studio / OrcaSlicer / PrusaSlicer com consolidação de múltiplos slots AMS, número de peças na mesa, ficha técnica e preview 3D. Cálculo completo de material, purga/suporte, insumos, energia, depreciação/manutenção de impressora, mão de obra, taxa de falha, margem de lucro, lucro mínimo por projeto, arredondamento comercial (`,90`/`,99`) e comparador de canais (Direto, Shopee, Mercado Livre).
- **Orçamentos & Proposta Comercial White-Label:** geração de `.PDF` executivo, mensagem pronta para WhatsApp e **Link Interativo** sem necessidade de login para o cliente aprovar ou recusar ao vivo (com validade configurável, encerramento automático de vencidos e renovação em 1 clique).
- **Catálogo de Produtos & Conjuntos (Kits):** prateleira de itens prontos com baixa automática de filamentos/insumos ao produzir, renomeação sincronizada, duplicação rápida, criação de Conjuntos com trava de custo mínimo e biblioteca de links/arquivos `.3MF`.
- **Estoque, Impressoras & Leitor de Código de Barras/QR:** gestão de carretéis (com alertas de estoque baixo), insumos, parque de impressoras com contador de horas para manutenção preventiva e geração/leitura de etiquetas.
- **Fila de Produção & Avarias:** controle de ordens em fila, baixa segura de material, registro de perdas/avarias integradas ao caixa e estorno automático em cancelamentos.
- **Financeiro & Payback:** fluxo de caixa, lucro líquido, cálculo de payback por impressora e exportação de relatório mensal em `.PDF` e `.CSV`.
- **Clientes & Recompra Rápida:** cadastro completo com histórico de pedidos/orçamentos por cliente e contato direto no WhatsApp.
- **Nuvem Firebase & Estúdio Compartilhado:** arquitetura offline-first (SQLite nativo / IndexedDB no Web) com sincronização em tempo real via Firestore e convites seguros por código/link para equipes.

---

## Como Executar Localmente

```bash
cd mobile_iii_3d
flutter pub get
flutter test
flutter run -d chrome
```

## Deploy (Firebase Hosting + Firestore Rules)

```bash
cd mobile_iii_3d
flutter build web --release
firebase deploy --only hosting,firestore:rules
```
