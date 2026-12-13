import 'package:flutter/material.dart';
import '../../../widgets/app_ui.dart';

class ManualScreen extends StatelessWidget {
  final VoidCallback? onBackToCalculator;

  const ManualScreen({super.key, this.onBackToCalculator});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bgColor = isDark ? AppColors.darkBg : AppColors.lightBg;
    final cardBg = isDark ? AppColors.darkCard : AppColors.lightCard;
    final borderColor = isDark ? AppColors.darkBorder : AppColors.lightBorder;
    final mutedText = isDark ? AppColors.darkTextSecondary : AppColors.lightTextSecondary;
    final titleColor = isDark ? AppColors.darkTextPrimary : AppColors.lightTextPrimary;
    final isWide = MediaQuery.of(context).size.width >= 820;

    return Scaffold(
      backgroundColor: bgColor,
      appBar: AppBar(
        title: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Manual do Usuário', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 17)),
            Text('GUIA OFICIAL DE PRECIFICAÇÃO 3D', style: TextStyle(fontSize: 10, color: Color(0xFF22D3EE), letterSpacing: 1.1)),
          ],
        ),
        backgroundColor: const Color(0xFF0F172A),
        foregroundColor: Colors.white,
        actions: [
          if (onBackToCalculator != null)
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: OutlinedButton.icon(
                onPressed: onBackToCalculator,
                icon: const Icon(Icons.arrow_back_rounded, size: 16),
                label: const Text('Calculadora'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: Colors.white,
                  side: const BorderSide(color: Color(0xFF334155)),
                ),
              ),
            ),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1080),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // HERO
                Container(
                  padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 20),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: isDark
                          ? const [Color(0xFF0F172A), Color(0xFF111C33)]
                          : const [Color(0xFF0F172A), Color(0xFF1E1B4B)],
                    ),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: const Color(0xFF1E293B)),
                  ),
                  child: Column(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: const Color(0xFF06B6D4).withValues(alpha: 0.16),
                          shape: BoxShape.circle,
                          border: Border.all(color: const Color(0xFF22D3EE).withValues(alpha: 0.4)),
                        ),
                        child: const Icon(Icons.menu_book_rounded, color: Color(0xFF22D3EE), size: 30),
                      ),
                      const SizedBox(height: 14),
                      const Text(
                        'Como precificar impressão 3D com precisão',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 22,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        'Um guia completo para precificar impressões 3D, montar conjuntos, enviar propostas interativas com validade controlada e gerenciar seu estúdio na nuvem.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: Color(0xFFCBD5E1), fontSize: 13.5, height: 1.5),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 20),

                // SEÇÕES 1 e 2 lado a lado no desktop
                _ResponsiveTwoCols(
                  isWide: isWide,
                  left: _ManualCard(
                    cardBg: cardBg,
                    borderColor: borderColor,
                    icon: Icons.settings_rounded,
                    iconColor: const Color(0xFFA855F7),
                    title: '1. Configuração da Máquina',
                    intro: 'Antes de calcular, acesse Config. e Estoque para definir a realidade do seu setup.',
                    mutedText: mutedText,
                    titleColor: titleColor,
                    children: [
                      _BadgeItem(
                        badge: 'A',
                        color: const Color(0xFF22D3EE),
                        title: 'PERFIL DA MÁQUINA',
                        body: 'Cadastre suas impressoras com potência média (W), valor de aquisição e vida útil em horas.',
                        titleColor: titleColor,
                        mutedText: mutedText,
                      ),
                      _BadgeItem(
                        badge: 'B',
                        color: const Color(0xFF22D3EE),
                        title: 'CUSTO DE ENERGIA (KWH)',
                        body: 'Verifique sua conta de luz. O valor médio no Brasil fica entre R\$ 0,95 e R\$ 1,30/kWh.',
                        titleColor: titleColor,
                        mutedText: mutedText,
                      ),
                      _BadgeItem(
                        badge: 'C',
                        color: const Color(0xFF22D3EE),
                        title: 'DEPRECIAÇÃO / DESGASTE',
                        body: 'Define quanto sua máquina "gasta" por hora de uso: Preço da Máquina ÷ Vida Útil = Custo/Hora.',
                        titleColor: titleColor,
                        mutedText: mutedText,
                      ),
                      _BadgeItem(
                        badge: 'D',
                        color: const Color(0xFF22D3EE),
                        title: 'FILAMENTOS, CORES & INSUMOS',
                        body: 'Cadastre carretéis com seletor de cor (RGB/HEX), preço pago e código EAN no Estoque para custo exato por grama e vínculo automático ao importar arquivos.',
                        titleColor: titleColor,
                        mutedText: mutedText,
                      ),
                      _BadgeItem(
                        badge: 'E',
                        color: const Color(0xFF22D3EE),
                        title: 'LUCRO MÍNIMO POR PROJETO',
                        body: 'Valor mínimo em reais que todo orçamento precisa render. Ideal para peças pequenas; use 0 para desligar.',
                        titleColor: titleColor,
                        mutedText: mutedText,
                      ),
                      _BadgeItem(
                        badge: 'F',
                        color: const Color(0xFF22D3EE),
                        title: 'MANUTENÇÃO POR HORA',
                        body: 'Bicos, placa PEI, correias, graxa e reposição. Some o gasto anual e divida pelas horas impressas no ano.',
                        titleColor: titleColor,
                        mutedText: mutedText,
                      ),
                      _BadgeItem(
                        badge: 'G',
                        color: const Color(0xFFA855F7),
                        title: 'PRAZO DE VALIDADE DE ORÇAMENTOS',
                        body: 'Defina em Config. quantos dias (3, 7, 15 ou 30) cada orçamento fica válido. Ao vencer, o link público encerra o valor antigo e direciona o cliente aos seus canais.',
                        titleColor: titleColor,
                        mutedText: mutedText,
                      ),
                    ],
                  ),
                  right: _ManualCard(
                    cardBg: cardBg,
                    borderColor: borderColor,
                    icon: Icons.calculate_rounded,
                    iconColor: const Color(0xFF22D3EE),
                    title: '2. Calculando Projetos',
                    intro: 'Na aba Precificação, importe o arquivo fatiado ou preencha os dados manualmente.',
                    mutedText: mutedText,
                    titleColor: titleColor,
                    children: [
                      Container(
                        margin: const EdgeInsets.only(bottom: 14),
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: const Color(0xFF06B6D4).withValues(alpha: 0.08),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: const Color(0xFF22D3EE).withValues(alpha: 0.3)),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'INPUT ESSENCIAL',
                              style: TextStyle(
                                color: Color(0xFF22D3EE),
                                fontSize: 11,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 0.8,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'Peso (g) e Tempo de Impressão são obrigatórios. O tempo aceita "2:30" ou minutos inteiros ("150"). Prefira o tempo total do fatiador (com aquecimento e trocas).',
                              style: TextStyle(color: mutedText, fontSize: 12.5, height: 1.45),
                            ),
                          ],
                        ),
                      ),
                      _BadgeItem(
                        badge: '1',
                        color: const Color(0xFF22D3EE),
                        title: 'IMPORTAR G-CODE OU .3MF',
                        body: 'Compatível com Bambu Studio, OrcaSlicer, PrusaSlicer e Cura. Preenche peso, tempo, cores do AMS, dimensões (X×Y×Z) e já sugere máquina e carretel do Estoque.',
                        titleColor: titleColor,
                        mutedText: mutedText,
                      ),
                      _BadgeItem(
                        badge: '2',
                        color: const Color(0xFF22D3EE),
                        title: 'PEÇAS NA MESA & MATERIAL',
                        body: 'Imprimiu várias cópias na mesma mesa? Informe "Peças na Mesa" para obter o custo e preço unitário real, escolhendo filamentos do Estoque ou valor manual (R\$/kg).',
                        titleColor: titleColor,
                        mutedText: mutedText,
                      ),
                      _BadgeItem(
                        badge: '3',
                        color: const Color(0xFFEF4444),
                        title: 'RISCO, MARGEM & PREÇO COMERCIAL',
                        body: 'Ajuste Taxa de Risco e Margem de Lucro pelo slider ou digitando o percentual direto no campo. Ative o Arredondamento Comercial para valores terminados em ,90 ou ,99.',
                        titleColor: titleColor,
                        mutedText: mutedText,
                      ),
                      _BadgeItem(
                        badge: '4',
                        color: const Color(0xFF10B981),
                        title: 'FOTO DO PROJETO & SIMULADORES',
                        body: 'Cole prints do fatiador com Ctrl+V (ou escolha da galeria) para sair no Catálogo, .PDF e Link. Use o Simulador de Desconto e o Comparador Multi-Canal antes de enviar.',
                        titleColor: titleColor,
                        mutedText: mutedText,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 18),

                // RECURSOS AVANÇADOS
                _ManualCard(
                  cardBg: cardBg,
                  borderColor: borderColor,
                  icon: Icons.bolt_rounded,
                  iconColor: const Color(0xFF22D3EE),
                  title: 'Recursos Avançados',
                  intro: 'Domine AMS multicor, Conjuntos (Kits) com trava de custo, fotos Ctrl+V, propostas em .PDF e links interativos com validade.',
                  mutedText: mutedText,
                  titleColor: titleColor,
                  children: [
                    _ResponsiveTwoCols(
                      isWide: isWide,
                      left: Column(
                        children: [
                          _FeatureBlock(
                            icon: Icons.layers_rounded,
                            color: const Color(0xFFA855F7),
                            title: 'Multimaterial (AMS / MMU)',
                            points: const [
                              'Adicione quantos slots de filamento precisar com peso, cor (RGB/HEX) e custo próprios.',
                              'Informe a purga (g) quando desejar contabilizar desperdício extra de trocas.',
                              'Ao importar .GCODE ou .3MF do Bambu Studio / OrcaSlicer, os slots e carretéis em estoque são vinculados automaticamente.',
                            ],
                            titleColor: titleColor,
                            mutedText: mutedText,
                          ),
                          const SizedBox(height: 14),
                          _FeatureBlock(
                            icon: Icons.workspaces_rounded,
                            color: const Color(0xFF38BDF8),
                            title: 'Conjuntos (Kits) & Trava de Custo',
                            points: const [
                              'No Catálogo, toque em "Montar Conjunto" para unir peças prontas com soma automática de valores e cálculo de quantos kits há em estoque.',
                              'Trava contra prejuízo: o desconto do conjunto nunca permite vender abaixo do custo real somado das peças.',
                              'Ao vender ou concluir o conjunto, o estoque de cada peça componente é baixado automaticamente.',
                            ],
                            titleColor: titleColor,
                            mutedText: mutedText,
                          ),
                          const SizedBox(height: 14),
                          _FeatureBlock(
                            icon: Icons.storefront_rounded,
                            color: const Color(0xFFF59E0B),
                            title: 'Marketplaces, Simulador & Comparador',
                            points: const [
                              'Compare Venda Direta, Shopee, Mercado Livre e canais personalizados lado a lado no Comparador Multi-Canal.',
                              'O cálculo reverso protege seu líquido após comissão, taxa fixa e imposto; use o Simulador de Desconto para testar promoções com segurança.',
                            ],
                            titleColor: titleColor,
                            mutedText: mutedText,
                          ),
                        ],
                      ),
                      right: Column(
                        children: [
                          _FeatureBlock(
                            icon: Icons.handyman_rounded,
                            color: const Color(0xFF22D3EE),
                            title: 'Pós-Processamento, Insumos & Fotos',
                            points: const [
                              'Defina sua Mão de Obra/hora em Config., informe minutos de acabamento e adicione insumos (ímãs, argolas, caixas) com lucro opcional.',
                              'Cole fotos direto da área de transferência (Ctrl+V) ou galeria com compressão automática para ilustrar Catálogo, .PDF e Link.',
                            ],
                            titleColor: titleColor,
                            mutedText: mutedText,
                          ),
                          const SizedBox(height: 14),
                          _FeatureBlock(
                            icon: Icons.picture_as_pdf_rounded,
                            color: const Color(0xFF10B981),
                            title: 'Proposta Executiva (.PDF) & Link Interativo',
                            points: const [
                              'Orçamento .PDF: layout executivo com foto ampliada, tabela de peças do conjunto, especificações técnicas, logo e ícones clicáveis das redes sociais.',
                              'Link Interativo (/orcamento?id=...): clicar em Link na Precificação já salva o orçamento em Pendentes; quando o cliente aprova ou recusa, seu ERP atualiza ao vivo.',
                            ],
                            titleColor: titleColor,
                            mutedText: mutedText,
                          ),
                          const SizedBox(height: 14),
                          _FeatureBlock(
                            icon: Icons.event_available_rounded,
                            color: const Color(0xFFF97316),
                            title: 'Validade Automática & Renovação (1 Clique)',
                            points: const [
                              'Orçamentos vencidos mudam automaticamente para Expirado e o link público oculta o valor antigo, exibindo botões de WhatsApp e redes sociais para recotação.',
                              'Na aba Orçamentos, clique em "Renovar (+Xd)" para reativar o mesmo link com um novo prazo de validade sem precisar refazer o cálculo.',
                            ],
                            titleColor: titleColor,
                            mutedText: mutedText,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 18),

                // 3. DASHBOARDS E MÉTRICAS
                _ManualCard(
                  cardBg: cardBg,
                  borderColor: borderColor,
                  icon: Icons.bar_chart_rounded,
                  iconColor: const Color(0xFF10B981),
                  title: '3. Dashboards e Métricas',
                  intro: 'Entenda os indicadores principais exibidos no resumo da precificação.',
                  mutedText: mutedText,
                  titleColor: titleColor,
                  children: [
                    Wrap(
                      spacing: 12,
                      runSpacing: 12,
                      children: [
                        _MetricPreviewBox(
                          label: 'PREÇO FINAL',
                          value: 'R\$ 150,00',
                          valueColor: titleColor,
                          borderColor: borderColor,
                          caption: 'Valor sugerido para venda já incluindo custos fixos, variáveis e margem de lucro.',
                          mutedText: mutedText,
                        ),
                        _MetricPreviewBox(
                          label: 'ROI (PAYBACK)',
                          value: '45 unid.',
                          valueColor: const Color(0xFFF59E0B),
                          borderColor: const Color(0xFFF59E0B).withValues(alpha: 0.45),
                          caption: 'Indica quantas peças iguais a esta você precisa vender para pagar sua impressora.',
                          mutedText: mutedText,
                        ),
                        _MetricPreviewBox(
                          label: 'DETALHAMENTO VISUAL',
                          value: 'Custos vs Lucro',
                          valueColor: const Color(0xFF10B981),
                          borderColor: const Color(0xFF10B981).withValues(alpha: 0.45),
                          caption: 'Barras coloridas mostram para onde vai cada centavo: azul material, amarelo energia/manutenção e verde lucro.',
                          mutedText: mutedText,
                        ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 18),

                // 4. ESTOQUE & 5. SEGURANÇA
                _ResponsiveTwoCols(
                  isWide: isWide,
                  left: _ManualCard(
                    cardBg: cardBg,
                    borderColor: borderColor,
                    icon: Icons.inventory_2_rounded,
                    iconColor: const Color(0xFF10B981),
                    title: '4. Gestão de Estoque & Produção',
                    intro: 'Controle carretéis, insumos, orçamentos e fila de impressão em um só lugar.',
                    mutedText: mutedText,
                    titleColor: titleColor,
                    children: [
                      _BadgeItem(
                        badge: 'A',
                        color: const Color(0xFF10B981),
                        title: 'ESTOQUE, CORES & CÓDIGO DE BARRAS',
                        body: 'Registre filamentos com cor (RGB/HEX), preço pago e código EAN. Carretéis abaixo do limite mínimo recebem alerta visual vermelho.',
                        titleColor: titleColor,
                        mutedText: mutedText,
                      ),
                      _BadgeItem(
                        badge: 'B',
                        color: const Color(0xFF10B981),
                        title: 'ORÇAMENTOS, SINAL & VALIDADE',
                        body: 'Busque, edite com registro de sinal, duplique ou renove orçamentos vencidos. Links interativos atualizam Aprovados e Recusados automaticamente.',
                        titleColor: titleColor,
                        mutedText: mutedText,
                      ),
                      _BadgeItem(
                        badge: 'C',
                        color: const Color(0xFF10B981),
                        title: 'FILA DE PRODUÇÃO, PAGAMENTOS & CANCELAMENTO',
                        body: 'Concluir uma impressão baixa filamentos e insumos automaticamente sem marcar o pedido como pago sozinho. Confirme sinais ou quitações em Orçamentos (antes, durante ou depois da produção) e, se um cliente cancelar uma peça já fabricada, envie a unidade pronta direto para o Estoque do Catálogo.',
                        titleColor: titleColor,
                        mutedText: mutedText,
                      ),
                    ],
                  ),
                  right: _ManualCard(
                    cardBg: cardBg,
                    borderColor: borderColor,
                    icon: Icons.cloud_done_outlined,
                    iconColor: const Color(0xFF22D3EE),
                    title: '5. Segurança dos Dados',
                    intro: 'Sincronize tudo na nuvem com Firebase, compartilhe com sua equipe e faça backups em JSON.',
                    mutedText: mutedText,
                    titleColor: titleColor,
                    children: [
                      _BadgeItem(
                        badge: '1',
                        color: const Color(0xFF22D3EE),
                        title: 'NUVEM FIREBASE & CONTA VERIFICADA',
                        body: 'Cadastre-se com confirmação por e-mail (ou login Google/Apple/GitHub) para sincronizar estoque, catálogo, orçamentos e financeiro automaticamente no Cloud Firestore.',
                        titleColor: titleColor,
                        mutedText: mutedText,
                      ),
                      _BadgeItem(
                        badge: '2',
                        color: const Color(0xFFA855F7),
                        title: 'ESTÚDIO COMPARTILHADO (EQUIPE)',
                        body: 'Em Config. → Equipe & Estúdio Compartilhado, gere um código temporário (3D-XXXXXX) para sócios ou familiares acessarem a mesma base como Dono, Editor ou Visualizador.',
                        titleColor: titleColor,
                        mutedText: mutedText,
                      ),
                      _BadgeItem(
                        badge: '3',
                        color: const Color(0xFFEF4444),
                        title: 'BACKUP .JSON & RESTAURAÇÃO',
                        body: 'Exporte ou importe seu banco completo em Config. → Backup & Restauração (sem incluir senhas ou login), ou limpe os dados em Manutenção & Restauração.',
                        titleColor: titleColor,
                        mutedText: mutedText,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 18),

                // PERGUNTAS FREQUENTES (FAQ)
                _ManualCard(
                  cardBg: cardBg,
                  borderColor: borderColor,
                  icon: Icons.help_outline_rounded,
                  iconColor: const Color(0xFF22D3EE),
                  title: 'Perguntas Frequentes',
                  intro: 'Dúvidas rápidas sobre fórmulas, energia e margem de lucro.',
                  mutedText: mutedText,
                  titleColor: titleColor,
                  children: const [
                    _FaqTile(
                      question: 'Como calcular o preço de uma impressão 3D?',
                      answer: 'O preço justo soma: Filamento (gramas × preço/kg ÷ 1000) + Energia (kW × horas × tarifa kWh) + Depreciação (valor da máquina ÷ vida útil × horas) + Manutenção/h + Mão de Obra + Risco de Falha + sua Margem de Lucro (ou Lucro Mínimo).',
                    ),
                    _FaqTile(
                      question: 'Quanto cobrar por hora de impressão 3D?',
                      answer: 'Não existe um valor fixo único: depende da potência e valor da sua impressora, da tarifa de energia da sua cidade e da manutenção/h. Cadastre sua máquina no Estoque e veja o Custo/h exato calculado automaticamente.',
                    ),
                    _FaqTile(
                      question: 'Qual margem de lucro usar na impressão 3D?',
                      answer: 'Para peças personalizadas ou sob encomenda, costuma-se usar de 100% a 200%. Para produção em série/atacado, entre 50% e 80%. Use o Lucro Mínimo por Projeto em Config. para não trabalhar no prejuízo em peças muito pequenas.',
                    ),
                    _FaqTile(
                      question: 'Como calcular o gasto de energia de uma impressora 3D?',
                      answer: 'Multiplique a potência média em kW (ex: 160W = 0,16 kW) pelas horas de impressão e pelo valor do kWh da sua conta de luz (ex: R\$ 1,30). O app faz essa conta automaticamente.',
                    ),
                    _FaqTile(
                      question: 'Meus dados ficam salvos?',
                      answer: 'Sim! Ao entrar com sua conta Firebase, todos os cadastros, orçamentos, catálogo e financeiro sincronizam automaticamente na nuvem (Cloud Firestore), além de ficarem em cache local (SQLite/Web). Você também pode exportar backups .JSON (sem senhas) em Config. → Backup & Restauração.',
                    ),
                    _FaqTile(
                      question: 'Como compartilhar meu estúdio com outra pessoa (sócio ou família)?',
                      answer: 'Acesse Config. → Equipe & Estúdio Compartilhado e gere um código de convite (ex: 3D-XXXXXX). A outra pessoa faz login na própria conta, entra nessa mesma tela e digita o código para compartilhar a mesma base em tempo real com o papel escolhido (Editor ou Visualizador).',
                    ),
                    _FaqTile(
                      question: 'O que acontece quando o cliente aprova, recusa ou deixa um link vencer?',
                      answer: 'Ao abrir o Link Interativo (/orcamento?id=...), o cliente vê a proposta sem custos internos e pode clicar em Aprovar ou Recusar, atualizando automaticamente a aba Orçamentos do seu app. Se o prazo de validade expirar, o link encerra o valor antigo, bloqueia aprovações e mostra seus contatos para recotação — e você pode reabrir o mesmo link com 1 clique em "Renovar".',
                    ),
                    _FaqTile(
                      question: 'Como vender Conjuntos (Kits) com desconto sem ter prejuízo?',
                      answer: 'Na aba Catálogo, clique em "Montar Conjunto", selecione as peças e quantidades desejadas e informe o desconto. O aplicativo soma automaticamente o custo real de todas as peças e trava o desconto para que o preço final do kit nunca fique abaixo do custo de produção.',
                    ),
                  ],
                ),
                const SizedBox(height: 24),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ResponsiveTwoCols extends StatelessWidget {
  final bool isWide;
  final Widget left;
  final Widget right;

  const _ResponsiveTwoCols({
    required this.isWide,
    required this.left,
    required this.right,
  });

  @override
  Widget build(BuildContext context) {
    if (!isWide) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          left,
          const SizedBox(height: 16),
          right,
        ],
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: left),
        const SizedBox(width: 16),
        Expanded(child: right),
      ],
    );
  }
}

class _ManualCard extends StatelessWidget {
  final Color cardBg;
  final Color borderColor;
  final IconData icon;
  final Color iconColor;
  final String title;
  final String intro;
  final Color mutedText;
  final Color titleColor;
  final List<Widget> children;

  const _ManualCard({
    required this.cardBg,
    required this.borderColor,
    required this.icon,
    required this.iconColor,
    required this.title,
    required this.intro,
    required this.mutedText,
    required this.titleColor,
    required this.children,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: cardBg,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: borderColor),
      ),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, color: iconColor, size: 22),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    title,
                    style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: titleColor),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(intro, style: TextStyle(color: mutedText, fontSize: 13, height: 1.4)),
            const SizedBox(height: 16),
            ...children,
          ],
        ),
      ),
    );
  }
}

class _BadgeItem extends StatelessWidget {
  final String badge;
  final Color color;
  final String title;
  final String body;
  final Color titleColor;
  final Color mutedText;

  const _BadgeItem({
    required this.badge,
    required this.color,
    required this.title,
    required this.body,
    required this.titleColor,
    required this.mutedText,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 26,
            height: 26,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.14),
              shape: BoxShape.circle,
              border: Border.all(color: color.withValues(alpha: 0.45)),
            ),
            child: Text(
              badge,
              style: TextStyle(color: color, fontWeight: FontWeight.w800, fontSize: 12),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 12,
                    color: titleColor,
                    letterSpacing: 0.4,
                  ),
                ),
                const SizedBox(height: 3),
                Text(body, style: TextStyle(color: mutedText, fontSize: 12.5, height: 1.45)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _FeatureBlock extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String title;
  final List<String> points;
  final Color titleColor;
  final Color mutedText;

  const _FeatureBlock({
    required this.icon,
    required this.color,
    required this.title,
    required this.points,
    required this.titleColor,
    required this.mutedText,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(icon, color: color, size: 18),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                title,
                style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14, color: titleColor),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        ...points.asMap().entries.map(
              (e) => Padding(
                padding: const EdgeInsets.only(bottom: 5),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${e.key + 1}. ',
                      style: TextStyle(color: color, fontWeight: FontWeight.w700, fontSize: 12.5),
                    ),
                    Expanded(
                      child: Text(
                        e.value,
                        style: TextStyle(color: mutedText, fontSize: 12.5, height: 1.4),
                      ),
                    ),
                  ],
                ),
              ),
            ),
      ],
    );
  }
}

class _MetricPreviewBox extends StatelessWidget {
  final String label;
  final String value;
  final Color valueColor;
  final Color borderColor;
  final String caption;
  final Color mutedText;

  const _MetricPreviewBox({
    required this.label,
    required this.value,
    required this.valueColor,
    required this.borderColor,
    required this.caption,
    required this.mutedText,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 300,
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: borderColor),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w800,
                color: valueColor,
                letterSpacing: 0.7,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              value,
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900, color: valueColor),
            ),
            const SizedBox(height: 6),
            Text(caption, style: TextStyle(fontSize: 12, color: mutedText, height: 1.4)),
          ],
        ),
      ),
    );
  }
}

class _FaqTile extends StatelessWidget {
  final String question;
  final String answer;

  const _FaqTile({required this.question, required this.answer});

  @override
  Widget build(BuildContext context) {
    return ExpansionTile(
      tilePadding: const EdgeInsets.symmetric(horizontal: 4),
      childrenPadding: const EdgeInsets.fromLTRB(4, 0, 4, 12),
      iconColor: const Color(0xFF22D3EE),
      collapsedIconColor: const Color(0xFF22D3EE),
      title: Text(question, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5)),
      children: [
        Text(
          answer,
          style: TextStyle(
            fontSize: 12.5,
            height: 1.5,
            color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.75),
          ),
        ),
      ],
    );
  }
}
