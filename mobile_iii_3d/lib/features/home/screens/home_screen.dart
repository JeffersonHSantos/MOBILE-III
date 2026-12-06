import 'package:flutter/material.dart';
import '../../../database/db_helper.dart';
import '../../../services/auth_service.dart';
import '../../../services/theme_service.dart';
import '../../about/screens/about_screen.dart';
import '../../auth/screens/login_screen.dart';
import '../../backup/screens/backup_screen.dart';
import '../../clients/screens/clients_screen.dart';
import '../../damages/screens/damages_screen.dart';
import '../../filaments/screens/filaments_screen.dart';
import '../../finance/screens/finance_screen.dart';
import '../../manual/screens/manual_screen.dart';
import '../../pricing/screens/pricing_calculator_screen.dart';
import '../../production/screens/production_queue_screen.dart';
import '../../products/screens/products_screen.dart';
import '../../quotes/screens/quotes_screen.dart';
import '../../settings/screens/settings_screen.dart';

class HomeScreen extends StatefulWidget {
  final Map<String, dynamic> user;

  const HomeScreen({super.key, required this.user});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _selectedIndex = 0;

  late final List<Widget> _pages;

  @override
  void initState() {
    super.initState();
    _pages = [
      _DashboardView(
        user: widget.user,
        onNavigateTab: (idx) => setState(() => _selectedIndex = idx),
      ),
      const PricingCalculatorScreen(),
      const QuotesScreen(),
      const ProductionQueueScreen(),
      const FilamentsScreen(),
      const ClientsScreen(),
      const ProductsScreen(),
      const FinanceScreen(),
      const DamagesScreen(),
      const SettingsScreen(),
      const BackupScreen(),
      ManualScreen(onBackToCalculator: () => setState(() => _selectedIndex = 1)),
      const AboutScreen(),
    ];
  }

  void _fazerLogout() async {
    await AuthService.signOut();
    if (!mounted) return;
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(builder: (_) => const LoginScreen()),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDesktop = MediaQuery.of(context).size.width >= 800;

    if (isDesktop) {
      return Scaffold(
        body: Row(
          children: [
            LayoutBuilder(
              builder: (context, constraints) {
                return SingleChildScrollView(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(minHeight: constraints.maxHeight),
                    child: IntrinsicHeight(
                      child: NavigationRail(
                        selectedIndex: _selectedIndex,
                        onDestinationSelected: (idx) => setState(() => _selectedIndex = idx),
                        labelType: NavigationRailLabelType.all,
                        leading: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          child: Container(
                            width: 40,
                            height: 40,
                            decoration: BoxDecoration(
                              color: const Color(0xFF4F46E5),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: const Icon(Icons.view_in_ar_rounded, color: Colors.white),
                          ),
                        ),
                        trailing: Padding(
                          padding: const EdgeInsets.only(top: 8, bottom: 12),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              ValueListenableBuilder<ThemeMode>(
                                valueListenable: ThemeService.themeMode,
                                builder: (_, mode, _) => IconButton(
                                  tooltip: mode == ThemeMode.dark ? 'Modo Claro' : 'Modo Escuro',
                                  icon: Icon(
                                    mode == ThemeMode.dark
                                        ? Icons.light_mode_rounded
                                        : Icons.dark_mode_rounded,
                                    color: mode == ThemeMode.dark
                                        ? const Color(0xFF22D3EE)
                                        : const Color(0xFF4F46E5),
                                  ),
                                  onPressed: () => ThemeService.toggle(),
                                ),
                              ),
                              IconButton(
                                tooltip: 'Sair da conta',
                                icon: const Icon(Icons.logout_rounded, color: Colors.red),
                                onPressed: _fazerLogout,
                              ),
                            ],
                          ),
                        ),
                        destinations: const [
                          NavigationRailDestination(
                            icon: Icon(Icons.dashboard_outlined),
                            selectedIcon: Icon(Icons.dashboard_rounded),
                            label: Text('Início'),
                          ),
                          NavigationRailDestination(
                            icon: Icon(Icons.calculate_outlined),
                            selectedIcon: Icon(Icons.calculate_rounded),
                            label: Text('Precificação'),
                          ),
                          NavigationRailDestination(
                            icon: Icon(Icons.request_quote_outlined),
                            selectedIcon: Icon(Icons.request_quote_rounded),
                            label: Text('Orçamentos'),
                          ),
                          NavigationRailDestination(
                            icon: Icon(Icons.precision_manufacturing_outlined),
                            selectedIcon: Icon(Icons.precision_manufacturing_rounded),
                            label: Text('Produção'),
                          ),
                          NavigationRailDestination(
                            icon: Icon(Icons.inventory_2_outlined),
                            selectedIcon: Icon(Icons.inventory_2_rounded),
                            label: Text('Estoque'),
                          ),
                          NavigationRailDestination(
                            icon: Icon(Icons.people_outline_rounded),
                            selectedIcon: Icon(Icons.people_rounded),
                            label: Text('Clientes'),
                          ),
                          NavigationRailDestination(
                            icon: Icon(Icons.view_in_ar_outlined),
                            selectedIcon: Icon(Icons.view_in_ar_rounded),
                            label: Text('Produtos'),
                          ),
                          NavigationRailDestination(
                            icon: Icon(Icons.attach_money_rounded),
                            selectedIcon: Icon(Icons.attach_money_rounded),
                            label: Text('Financeiro'),
                          ),
                          NavigationRailDestination(
                            icon: Icon(Icons.warning_amber_rounded),
                            selectedIcon: Icon(Icons.warning_rounded),
                            label: Text('Avarias'),
                          ),
                          NavigationRailDestination(
                            icon: Icon(Icons.settings_outlined),
                            selectedIcon: Icon(Icons.settings_rounded),
                            label: Text('Config.'),
                          ),
                          NavigationRailDestination(
                            icon: Icon(Icons.cloud_sync_outlined),
                            selectedIcon: Icon(Icons.cloud_sync_rounded),
                            label: Text('Backup'),
                          ),
                          NavigationRailDestination(
                            icon: Icon(Icons.menu_book_outlined),
                            selectedIcon: Icon(Icons.menu_book_rounded),
                            label: Text('Manual'),
                          ),
                          NavigationRailDestination(
                            icon: Icon(Icons.info_outline_rounded),
                            selectedIcon: Icon(Icons.info_rounded),
                            label: Text('Sobre o App'),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
            const VerticalDivider(thickness: 1, width: 1),
            Expanded(child: _pages[_selectedIndex]),
          ],
        ),
      );
    }

    // Layout Mobile / Tablet com cabeçalho catálogo arrastável horizontalmente (estilo ZoomCalc3D)
    const catalogItems = [
      (Icons.dashboard_rounded, 'Início'),
      (Icons.calculate_rounded, 'Precificação'),
      (Icons.request_quote_rounded, 'Orçamentos'),
      (Icons.precision_manufacturing_rounded, 'Produção'),
      (Icons.inventory_2_rounded, 'Estoque'),
      (Icons.people_rounded, 'Clientes'),
      (Icons.view_in_ar_rounded, 'Produtos'),
      (Icons.attach_money_rounded, 'Financeiro'),
      (Icons.warning_rounded, 'Avarias'),
      (Icons.settings_rounded, 'Config.'),
      (Icons.cloud_sync_rounded, 'Backup'),
      (Icons.menu_book_rounded, 'Manual'),
      (Icons.info_rounded, 'Sobre o App'),
    ];

    return Scaffold(
      // ── Header mínimo com logo + ações ──────────────────────────────────
      appBar: PreferredSize(
        preferredSize: const Size.fromHeight(52),
        child: Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xFF0F172A), Color(0xFF1E1B4B)],
            ),
          ),
          child: SafeArea(
            bottom: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 6, 8, 6),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(7),
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: [Color(0xFF4F46E5), Color(0xFF06B6D4)],
                      ),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(Icons.view_in_ar_rounded, color: Colors.white, size: 18),
                  ),
                  const SizedBox(width: 10),
                  const Expanded(
                    child: Text(
                      '3D Calc & ERP',
                      style: TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w800,
                        fontSize: 16,
                        letterSpacing: -0.2,
                      ),
                    ),
                  ),
                  ValueListenableBuilder<ThemeMode>(
                    valueListenable: ThemeService.themeMode,
                    builder: (_, mode, _) => IconButton(
                      tooltip: mode == ThemeMode.dark ? 'Modo Claro' : 'Modo Escuro',
                      icon: Icon(
                        mode == ThemeMode.dark ? Icons.light_mode_rounded : Icons.dark_mode_rounded,
                        color: const Color(0xFF22D3EE),
                        size: 20,
                      ),
                      onPressed: () => ThemeService.toggle(),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Sair da conta',
                    icon: const Icon(Icons.logout_rounded, color: Colors.white70, size: 20),
                    onPressed: _fazerLogout,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
      body: _pages[_selectedIndex],
      // ── Rodapé com catálogo arrastável (estilo ZoomCalc3D) ──────────────
      bottomNavigationBar: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF0F172A), Color(0xFF1E1B4B)],
          ),
          border: Border(
            top: BorderSide(color: Color(0xFF312E81), width: 1),
          ),
        ),
        child: SafeArea(
          top: false,
          child: SizedBox(
            height: 54,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              physics: const BouncingScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
              itemCount: catalogItems.length,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (context, idx) {
                final item = catalogItems[idx];
                final selected = _selectedIndex == idx;
                return InkWell(
                  onTap: () => setState(() => _selectedIndex = idx),
                  borderRadius: BorderRadius.circular(20),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                    decoration: BoxDecoration(
                      color: selected
                          ? Colors.white
                          : Colors.white.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          item.$1,
                          size: 16,
                          color: selected ? const Color(0xFF4F46E5) : Colors.white,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          item.$2,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: selected ? const Color(0xFF1E1B4B) : Colors.white,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

class _DashboardView extends StatefulWidget {
  final Map<String, dynamic> user;
  final void Function(int tabIndex) onNavigateTab;

  const _DashboardView({required this.user, required this.onNavigateTab});

  @override
  State<_DashboardView> createState() => _DashboardViewState();
}

class _DashboardViewState extends State<_DashboardView> {
  int _orcamentosPendentes = 0;
  int _filaProducao = 0;
  int _impressorasCount = 0;
  int _clientesCount = 0;

  @override
  void initState() {
    super.initState();
    _carregarContadores();
  }

  Future<void> _carregarContadores() async {
    final vendas = await DbHelper.getAll('vendas');
    final prod = await DbHelper.getAll('historico_producao');
    final imps = await DbHelper.getAll('impressoras');
    final clis = await DbHelper.getAll('clientes');

    if (mounted) {
      setState(() {
        _orcamentosPendentes = vendas.where((v) => v['statusOrcamento'] == 'PENDENTE').length;
        _filaProducao = prod.where((p) => p['status'] == 'AGUARDANDO_IMPRESSAO' || p['status'] == 'IMPRIMINDO').length;
        _impressorasCount = imps.length;
        _clientesCount = clis.length;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final name = widget.user['nome'] ?? 'Usuário';
    final email = widget.user['email'] ?? 'usuario@exemplo.com';
    final provider = widget.user['provider'] ?? 'local';

    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Dashboard'),
        backgroundColor: cs.primary,
        foregroundColor: Colors.white,
        actions: [
          IconButton(
            tooltip: 'Atualizar resumo',
            icon: const Icon(Icons.refresh_rounded),
            onPressed: _carregarContadores,
          ),
          IconButton(
            tooltip: 'Sair da conta',
            icon: const Icon(Icons.logout_rounded),
            onPressed: () async {
              await AuthService.signOut();
              if (!context.mounted) return;
              Navigator.of(context).pushReplacement(
                MaterialPageRoute(builder: (_) => const LoginScreen()),
              );
            },
          ),
        ],
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [Color(0xFF4F46E5), Color(0xFF6366F1)],
                  ),
                  borderRadius: BorderRadius.circular(20),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x264F46E5),
                      blurRadius: 18,
                      offset: Offset(0, 8),
                    ),
                  ],
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        CircleAvatar(
                          radius: 22,
                          backgroundColor: Colors.white.withValues(alpha: 0.2),
                          child: const Icon(Icons.view_in_ar_rounded, color: Colors.white),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Olá, $name',
                                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                                      fontWeight: FontWeight.w800,
                                      color: Colors.white,
                                    ),
                              ),
                              Text(
                                email,
                                style: const TextStyle(color: Color(0xFFE0E7FF), fontSize: 13),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.verified_user_rounded, color: Colors.white, size: 15),
                              const SizedBox(width: 6),
                              Text(
                                'Conectado via ${provider.toString().toUpperCase()}',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w600,
                                  fontSize: 12,
                                ),
                              ),
                            ],
                          ),
                        ),
                        ElevatedButton.icon(
                          onPressed: () => widget.onNavigateTab(1),
                          icon: const Icon(Icons.calculate_rounded, size: 18),
                          label: const Text('Nova Precificação 3D'),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: Colors.white,
                            foregroundColor: const Color(0xFF4F46E5),
                            elevation: 0,
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),

              GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: MediaQuery.of(context).size.width >= 700 ? 4 : 2,
                  mainAxisSpacing: 12,
                  crossAxisSpacing: 12,
                  mainAxisExtent: 108,
                ),
                itemCount: 4,
                itemBuilder: (context, idx) {
                  final cards = [
                    _MetricCard(
                      title: 'Orçamentos Pendentes',
                      value: '$_orcamentosPendentes',
                      badge: 'Aguardando',
                      icon: Icons.request_quote_rounded,
                      color: const Color(0xFFD97706),
                    ),
                    _MetricCard(
                      title: 'Em Produção',
                      value: '$_filaProducao',
                      badge: 'Fila',
                      icon: Icons.precision_manufacturing_rounded,
                      color: const Color(0xFF2563EB),
                    ),
                    _MetricCard(
                      title: 'Impressoras 3D',
                      value: '$_impressorasCount',
                      badge: 'Máquinas',
                      icon: Icons.print_rounded,
                      color: const Color(0xFF059669),
                    ),
                    _MetricCard(
                      title: 'Clientes',
                      value: '$_clientesCount',
                      badge: 'Cadastro',
                      icon: Icons.people_rounded,
                      color: const Color(0xFF7C3AED),
                    ),
                  ];
                  return cards[idx];
                },
              ),
              const SizedBox(height: 22),

              const Text('Módulos do ERP', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
              const SizedBox(height: 12),
              _QuickActionTile(
                icon: Icons.calculate_rounded,
                iconBg: const Color(0xFFEEF2FF),
                iconColor: const Color(0xFF4F46E5),
                title: 'Calculadora de Precificação & AMS Multicor',
                subtitle: 'Múltiplos filamentos, insumos, trocas AMS, purga e importação .3MF',
                onTap: () => widget.onNavigateTab(1),
              ),
              _QuickActionTile(
                icon: Icons.inventory_2_rounded,
                iconBg: const Color(0xFFECFDF5),
                iconColor: const Color(0xFF059669),
                title: 'Estoque (Filamentos, Insumos & Impressoras)',
                subtitle: 'Carretéis, insumos, impressoras 3D, alertas e código de barras',
                onTap: () => widget.onNavigateTab(4),
              ),
              _QuickActionTile(
                icon: Icons.people_rounded,
                iconBg: const Color(0xFFF5F3FF),
                iconColor: const Color(0xFF7C3AED),
                title: 'Cadastro de Clientes',
                subtitle: 'Gerencie clientes, WhatsApp e endereços para orçamentos',
                onTap: () => widget.onNavigateTab(5),
              ),
              _QuickActionTile(
                icon: Icons.view_in_ar_rounded,
                iconBg: const Color(0xFFFFFBEB),
                iconColor: const Color(0xFFD97706),
                title: 'Catálogo de Produtos & Etiquetas',
                subtitle: 'Produtos salvos, entrada/baixa de prateleira e código de barras Code128',
                onTap: () => widget.onNavigateTab(6),
              ),
              _QuickActionTile(
                icon: Icons.attach_money_rounded,
                iconBg: const Color(0xFFF0FDF4),
                iconColor: const Color(0xFF16A34A),
                title: 'Financeiro, Caixa & Payback',
                subtitle: 'Entradas, saídas, lucro líquido e payback de impressoras, filamentos e insumos',
                onTap: () => widget.onNavigateTab(7),
              ),
              _QuickActionTile(
                icon: Icons.warning_rounded,
                iconBg: const Color(0xFFFEF2F2),
                iconColor: const Color(0xFFDC2626),
                title: 'Gestão de Avarias & Perdas',
                subtitle: 'Baixa avulsa de filamentos (g), insumos ou peças avariadas',
                onTap: () => widget.onNavigateTab(8),
              ),
              _QuickActionTile(
                icon: Icons.settings_rounded,
                iconBg: const Color(0xFFF3F4F6),
                iconColor: const Color(0xFF374151),
                title: 'Configurações Gerais, Empresa & Tema',
                subtitle: 'Valor kWh, mão de obra/h, empresa/logo no PDF e modo claro/escuro',
                onTap: () => widget.onNavigateTab(9),
              ),
              _QuickActionTile(
                icon: Icons.cloud_sync_rounded,
                iconBg: const Color(0xFFEEF2FF),
                iconColor: const Color(0xFF4F46E5),
                title: 'Exportação & Backup JSON',
                subtitle: 'Exporte e compartilhe seu estoque ou restaure backups',
                onTap: () => widget.onNavigateTab(10),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _QuickActionTile extends StatelessWidget {
  final IconData icon;
  final Color iconBg;
  final Color iconColor;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  const _QuickActionTile({
    required this.icon,
    required this.iconBg,
    required this.iconColor,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final cardColor = Theme.of(context).cardColor;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: cardColor,
        borderRadius: BorderRadius.circular(14),
        child: ListTile(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: BorderSide(color: Theme.of(context).dividerColor),
          ),
          leading: CircleAvatar(backgroundColor: iconBg, child: Icon(icon, color: iconColor)),
          title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
          subtitle: Text(subtitle, style: const TextStyle(fontSize: 12)),
          trailing: const Icon(Icons.arrow_forward_ios_rounded, size: 16),
          onTap: onTap,
        ),
      ),
    );
  }
}

class _MetricCard extends StatelessWidget {
  final String title;
  final String value;
  final String badge;
  final IconData icon;
  final Color color;

  const _MetricCard({
    required this.title,
    required this.value,
    required this.badge,
    required this.icon,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    final cardColor = Theme.of(context).cardColor;
    final onSurface = Theme.of(context).colorScheme.onSurface;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: cardColor,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Theme.of(context).dividerColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Icon(icon, color: color, size: 20),
              const SizedBox(width: 4),
              Flexible(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                  decoration: BoxDecoration(color: color.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(6)),
                  child: Text(
                    badge,
                    style: TextStyle(color: color, fontSize: 9, fontWeight: FontWeight.bold),
                    overflow: TextOverflow.ellipsis,
                    maxLines: 1,
                  ),
                ),
              ),
            ],
          ),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(value, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: onSurface)),
          ),
          Text(title, style: TextStyle(fontSize: 11, color: onSurface.withValues(alpha: 0.6)), maxLines: 1, overflow: TextOverflow.ellipsis),
        ],
      ),
    );
  }
}
