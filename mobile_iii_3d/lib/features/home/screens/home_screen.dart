import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../../database/db_helper.dart';
import '../../../services/auth_service.dart';
import '../../../services/cloud_sync_service.dart';
import '../../../services/theme_service.dart';
import '../../../widgets/app_ui.dart';
import '../../auth/screens/login_screen.dart';
import '../../clients/screens/clients_screen.dart';
import '../../damages/screens/damages_screen.dart';
import '../../filaments/screens/filaments_screen.dart';
import '../../finance/screens/finance_screen.dart';
import '../../pricing/screens/pricing_calculator_screen.dart';
import '../../production/screens/production_queue_screen.dart';
import '../../products/screens/products_screen.dart';
import '../../quotes/screens/quotes_screen.dart';
import '../../settings/screens/settings_screen.dart';

class _NavDestination {
  final int index;
  final IconData icon;
  final IconData selectedIcon;
  final String label;
  final String group;

  const _NavDestination({
    required this.index,
    required this.icon,
    required this.selectedIcon,
    required this.label,
    required this.group,
  });
}

class HomeScreen extends StatefulWidget {
  final Map<String, dynamic> user;

  const HomeScreen({super.key, required this.user});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _selectedIndex = 0;

  @override
  void initState() {
    super.initState();
    CloudSyncService.lastClientQuoteEvent.addListener(_onClientQuoteDecision);
  }

  @override
  void dispose() {
    CloudSyncService.lastClientQuoteEvent.removeListener(_onClientQuoteDecision);
    super.dispose();
  }

  void _onClientQuoteDecision() {
    final ev = CloudSyncService.lastClientQuoteEvent.value;
    if (!mounted || ev == null) return;
    final isApproved = ev.status == 'APROVADO';
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('${ev.codigoOrcamento}: ${ev.feedback}'),
        backgroundColor: isApproved ? AppColors.successDark : AppColors.warningDark,
        duration: const Duration(seconds: 6),
        action: SnackBarAction(
          label: 'Ver Orçamentos',
          textColor: Colors.white,
          onPressed: () => _navigateTo(2),
        ),
      ),
    );
  }

  static const _destinations = <_NavDestination>[
    _NavDestination(
      index: 0,
      icon: Icons.dashboard_outlined,
      selectedIcon: Icons.dashboard_rounded,
      label: 'Início',
      group: 'OPERAÇÃO',
    ),
    _NavDestination(
      index: 1,
      icon: Icons.calculate_outlined,
      selectedIcon: Icons.calculate_rounded,
      label: 'Precificação',
      group: 'OPERAÇÃO',
    ),
    _NavDestination(
      index: 2,
      icon: Icons.request_quote_outlined,
      selectedIcon: Icons.request_quote_rounded,
      label: 'Orçamentos',
      group: 'OPERAÇÃO',
    ),
    _NavDestination(
      index: 3,
      icon: Icons.precision_manufacturing_outlined,
      selectedIcon: Icons.precision_manufacturing_rounded,
      label: 'Produção',
      group: 'OPERAÇÃO',
    ),
    _NavDestination(
      index: 4,
      icon: Icons.inventory_2_outlined,
      selectedIcon: Icons.inventory_2_rounded,
      label: 'Estoque',
      group: 'INVENTÁRIO',
    ),
    _NavDestination(
      index: 5,
      icon: Icons.people_outline_rounded,
      selectedIcon: Icons.people_rounded,
      label: 'Clientes',
      group: 'INVENTÁRIO',
    ),
    _NavDestination(
      index: 6,
      icon: Icons.view_in_ar_outlined,
      selectedIcon: Icons.view_in_ar_rounded,
      label: 'Catálogo',
      group: 'INVENTÁRIO',
    ),
    _NavDestination(
      index: 7,
      icon: Icons.attach_money_rounded,
      selectedIcon: Icons.attach_money_rounded,
      label: 'Financeiro',
      group: 'GESTÃO',
    ),
    _NavDestination(
      index: 8,
      icon: Icons.warning_amber_rounded,
      selectedIcon: Icons.warning_rounded,
      label: 'Avarias',
      group: 'INVENTÁRIO',
    ),
    _NavDestination(
      index: 9,
      icon: Icons.settings_outlined,
      selectedIcon: Icons.settings_rounded,
      label: 'Config.',
      group: 'GESTÃO',
    ),
  ];

  void _navigateTo(int idx) {
    if (idx < 0 || idx >= 10) return;
    setState(() => _selectedIndex = idx);
  }

  Widget _buildCurrentPage() {
    switch (_selectedIndex) {
      case 0:
        return _DashboardView(
          user: widget.user,
          onNavigateTab: _navigateTo,
        );
      case 1:
        return const PricingCalculatorScreen();
      case 2:
        return const QuotesScreen();
      case 3:
        return const ProductionQueueScreen();
      case 4:
        return const FilamentsScreen();
      case 5:
        return const ClientsScreen();
      case 6:
        return const ProductsScreen();
      case 7:
        return const FinanceScreen();
      case 8:
        return const DamagesScreen();
      case 9:
        return SettingsScreen(onOpenCalculator: () => _navigateTo(1));
      default:
        return _DashboardView(
          user: widget.user,
          onNavigateTab: _navigateTo,
        );
    }
  }

  void _fazerLogout() async {
    PricingDraftState.reset();
    await CloudSyncService.detachUser();
    await AuthService.signOut();
    if (!mounted) return;
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(builder: (_) => const LoginScreen()),
    );
  }

  void _abrirMenuMaisMobile() {
    final secondaryItems = <(int, IconData, String, String, Color)>[
      (3, Icons.precision_manufacturing_rounded, 'Produção', 'Fila de impressão ativa', AppColors.info),
      (6, Icons.view_in_ar_rounded, 'Catálogo', 'Produtos, fichas e etiquetas', AppColors.warningDark),
      (5, Icons.people_rounded, 'Clientes', 'Contatos e WhatsApp', AppColors.purple),
      (7, Icons.attach_money_rounded, 'Financeiro', 'Caixa, lucro e payback', AppColors.successDark),
      (8, Icons.warning_rounded, 'Avarias', 'Perdas e baixas de estoque', AppColors.dangerDark),
      (9, Icons.settings_rounded, 'Configurações', 'Taxas, Backup, Manual e Sobre', AppColors.primary),
    ];

    showModalBottomSheet(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Padding(
                padding: EdgeInsets.only(left: 4, bottom: 12),
                child: Text(
                  'Mais Módulos',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
                ),
              ),
              GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 2,
                  mainAxisSpacing: 10,
                  crossAxisSpacing: 10,
                  mainAxisExtent: 74,
                ),
                itemCount: secondaryItems.length,
                itemBuilder: (context, i) {
                  final item = secondaryItems[i];
                  final selected = _selectedIndex == item.$1;
                  return InkWell(
                    borderRadius: BorderRadius.circular(14),
                    onTap: () {
                      Navigator.pop(ctx);
                      _navigateTo(item.$1);
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      decoration: BoxDecoration(
                        color: selected
                            ? context.appTint(item.$5, lightAlpha: 0.14, darkAlpha: 0.24)
                            : context.appSurfaceAlt,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: selected ? item.$5 : context.appBorder,
                          width: selected ? 1.5 : 1,
                        ),
                      ),
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: context.appTint(item.$5),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Icon(item.$2, color: item.$5, size: 20),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  item.$3,
                                  style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                Text(
                                  item.$4,
                                  style: TextStyle(fontSize: 10.5, color: context.appTextSecondary),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildDesktopSidebar(bool isExpanded) {
    final groups = ['OPERAÇÃO', 'INVENTÁRIO', 'GESTÃO'];
    final sidebarWidth = isExpanded ? 230.0 : 80.0;

    return Container(
      width: sidebarWidth,
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF0B1120), Color(0xFF0F172A)],
        ),
        border: Border(right: BorderSide(color: Color(0xFF1E293B))),
      ),
      child: Column(
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(isExpanded ? 16 : 12, 18, isExpanded ? 16 : 12, 14),
            child: Row(
              mainAxisAlignment: isExpanded ? MainAxisAlignment.start : MainAxisAlignment.center,
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    gradient: AppColors.accentGradient,
                    borderRadius: BorderRadius.circular(12),
                    boxShadow: [
                      BoxShadow(
                        color: AppColors.primary.withValues(alpha: 0.4),
                        blurRadius: 12,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: const Icon(Icons.view_in_ar_rounded, color: Colors.white, size: 22),
                ),
                if (isExpanded) ...[
                  const SizedBox(width: 10),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '3D Calc & ERP',
                          style: TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w800,
                            fontSize: 15,
                            letterSpacing: -0.2,
                          ),
                        ),
                        Text(
                          'STUDIO PRO',
                          style: TextStyle(
                            color: AppColors.cyanBright,
                            fontSize: 9.5,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 1.2,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
          const Divider(color: Color(0xFF1E293B), height: 1),
          Expanded(
            child: ListView(
              padding: EdgeInsets.symmetric(horizontal: isExpanded ? 10 : 8, vertical: 10),
              children: [
                for (final grp in groups) ...[
                  if (isExpanded)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(10, 10, 10, 6),
                      child: Text(
                        grp,
                        style: const TextStyle(
                          color: Color(0xFF64748B),
                          fontSize: 10,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 1.1,
                        ),
                      ),
                    ),
                  ..._destinations.where((d) => d.group == grp).map((d) {
                    final selected = _selectedIndex == d.index;
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Tooltip(
                        message: isExpanded ? '' : d.label,
                        child: InkWell(
                          onTap: () => _navigateTo(d.index),
                          borderRadius: BorderRadius.circular(12),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 160),
                            padding: EdgeInsets.symmetric(
                              horizontal: isExpanded ? 12 : 0,
                              vertical: 10,
                            ),
                            decoration: BoxDecoration(
                              gradient: selected
                                  ? LinearGradient(
                                      colors: [
                                        AppColors.primary.withValues(alpha: 0.90),
                                        AppColors.primaryLight.withValues(alpha: 0.75),
                                      ],
                                    )
                                  : null,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Row(
                              mainAxisAlignment:
                                  isExpanded ? MainAxisAlignment.start : MainAxisAlignment.center,
                              children: [
                                Icon(
                                  selected ? d.selectedIcon : d.icon,
                                  size: 20,
                                  color: selected ? Colors.white : const Color(0xFF94A3B8),
                                ),
                                if (isExpanded) ...[
                                  const SizedBox(width: 11),
                                  Expanded(
                                    child: Text(
                                      d.label,
                                      style: TextStyle(
                                        color: selected ? Colors.white : const Color(0xFFCBD5E1),
                                        fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                                        fontSize: 13.5,
                                      ),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      ),
                    );
                  }),
                ],
              ],
            ),
          ),
          const Divider(color: Color(0xFF1E293B), height: 1),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
            child: ValueListenableBuilder<ThemeMode>(
              valueListenable: ThemeService.themeMode,
              builder: (_, mode, _) {
                final isDarkMode = mode == ThemeMode.dark;
                if (!isExpanded) {
                  return Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        tooltip: isDarkMode ? 'Modo Claro' : 'Modo Escuro',
                        icon: Icon(
                          isDarkMode ? Icons.light_mode_rounded : Icons.dark_mode_rounded,
                          color: AppColors.cyanBright,
                        ),
                        onPressed: () => ThemeService.toggle(),
                      ),
                      IconButton(
                        tooltip: 'Sair da conta',
                        icon: const Icon(Icons.logout_rounded, color: Color(0xFFF87171)),
                        onPressed: _fazerLogout,
                      ),
                    ],
                  );
                }
                return Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ListTile(
                      dense: true,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      leading: Icon(
                        isDarkMode ? Icons.light_mode_rounded : Icons.dark_mode_rounded,
                        color: AppColors.cyanBright,
                        size: 20,
                      ),
                      title: Text(
                        isDarkMode ? 'Modo Claro' : 'Modo Escuro',
                        style: const TextStyle(color: Color(0xFFE2E8F0), fontSize: 13, fontWeight: FontWeight.w600),
                      ),
                      onTap: () => ThemeService.toggle(),
                    ),
                    ListTile(
                      dense: true,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      leading: const Icon(Icons.logout_rounded, color: Color(0xFFF87171), size: 20),
                      title: const Text(
                        'Sair da conta',
                        style: TextStyle(color: Color(0xFFFCA5A5), fontSize: 13, fontWeight: FontWeight.w600),
                      ),
                      onTap: _fazerLogout,
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.of(context).size.width;
    final isDesktop = width >= 800;

    if (isDesktop) {
      return Scaffold(
        body: Row(
          children: [
            _buildDesktopSidebar(width >= 1080),
            Expanded(child: _buildCurrentPage()),
          ],
        ),
      );
    }

    // Mobile / Tablet: Bottom Navigation Bar com 5 botões principais + menu "Mais"
    final int navBarIndex = switch (_selectedIndex) {
      0 => 0,
      1 => 1,
      2 => 2,
      4 => 3,
      _ => 4,
    };

    return Scaffold(
      appBar: PreferredSize(
        preferredSize: const Size.fromHeight(54),
        child: Container(
          decoration: const BoxDecoration(gradient: AppColors.brandGradient),
          child: SafeArea(
            bottom: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 6, 8, 6),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(7),
                    decoration: BoxDecoration(
                      gradient: AppColors.accentGradient,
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
                        color: AppColors.cyanBright,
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
      body: _buildCurrentPage(),
      bottomNavigationBar: NavigationBar(
        selectedIndex: navBarIndex,
        backgroundColor: context.isDark ? const Color(0xFF0B1120) : Colors.white,
        indicatorColor: context.appTint(AppColors.primary, lightAlpha: 0.14, darkAlpha: 0.28),
        elevation: 0,
        height: 64,
        onDestinationSelected: (idx) {
          switch (idx) {
            case 0:
              _navigateTo(0);
              break;
            case 1:
              _navigateTo(1);
              break;
            case 2:
              _navigateTo(2);
              break;
            case 3:
              _navigateTo(4);
              break;
            case 4:
              _abrirMenuMaisMobile();
              break;
          }
        },
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.dashboard_outlined),
            selectedIcon: Icon(Icons.dashboard_rounded),
            label: 'Início',
          ),
          NavigationDestination(
            icon: Icon(Icons.calculate_outlined),
            selectedIcon: Icon(Icons.calculate_rounded),
            label: 'Precificar',
          ),
          NavigationDestination(
            icon: Icon(Icons.request_quote_outlined),
            selectedIcon: Icon(Icons.request_quote_rounded),
            label: 'Orçamentos',
          ),
          NavigationDestination(
            icon: Icon(Icons.inventory_2_outlined),
            selectedIcon: Icon(Icons.inventory_2_rounded),
            label: 'Estoque',
          ),
          NavigationDestination(
            icon: Icon(Icons.grid_view_outlined),
            selectedIcon: Icon(Icons.grid_view_rounded),
            label: 'Mais',
          ),
        ],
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
  final _currency = NumberFormat.currency(locale: 'pt_BR', symbol: 'R\$');

  int _orcamentosPendentes = 0;
  int _filaProducao = 0;
  int _impressorasCount = 0;
  int _clientesCount = 0;
  int _filamentosBaixoEstoque = 0;
  int _totalFilamentos = 0;
  double _investimentoImpressoras = 0.0;
  double _totalEntradasCaixa = 0.0;
  List<Map<String, dynamic>> _ultimosOrcamentos = [];

  @override
  void initState() {
    super.initState();
    CloudSyncService.dataVersion.addListener(_onCloudDataUpdated);
    _carregarContadores();
  }

  @override
  void dispose() {
    CloudSyncService.dataVersion.removeListener(_onCloudDataUpdated);
    super.dispose();
  }

  void _onCloudDataUpdated() {
    if (mounted) _carregarContadores();
  }

  Future<void> _carregarContadores() async {
    await DbHelper.encerrarOrcamentosVencidos();
    final vendas = await DbHelper.getAll('vendas');
    final prod = await DbHelper.getAll('historico_producao');
    final imps = await DbHelper.getAll('impressoras');
    final clis = await DbHelper.getAll('clientes');
    final fils = await DbHelper.getAll('filamentos');
    final movs = await DbHelper.getAll('movimentacoes_caixa');

    double invImps = 0.0;
    for (final imp in imps) {
      invImps += (imp['valorAquisicao'] as num?)?.toDouble() ?? 0.0;
    }

    double entradas = 0.0;
    for (final m in movs) {
      if ((m['tipo'] ?? '').toString() == 'ENTRADA') {
        entradas += (m['valor'] as num?)?.toDouble() ?? 0.0;
      }
    }

    int baixoEstoque = 0;
    for (final f in fils) {
      final atual = (f['pesoAtualGramas'] as num?)?.toDouble() ?? 0.0;
      final min = (f['alertaEstoqueMinimoGramas'] as num?)?.toDouble() ?? 150.0;
      if (atual <= min) baixoEstoque++;
    }

    final sortedVendas = List<Map<String, dynamic>>.from(vendas)
      ..sort((a, b) => (b['dataCriacao'] ?? '').toString().compareTo((a['dataCriacao'] ?? '').toString()));

    if (mounted) {
      setState(() {
        _orcamentosPendentes = vendas.where((v) => v['statusOrcamento'] == 'PENDENTE').length;
        _filaProducao = prod
            .where((p) => p['status'] == 'AGUARDANDO_IMPRESSAO' || p['status'] == 'IMPRIMINDO')
            .length;
        _impressorasCount = imps.length;
        _clientesCount = clis.length;
        _totalFilamentos = fils.length;
        _filamentosBaixoEstoque = baixoEstoque;
        _investimentoImpressoras = invImps;
        _totalEntradasCaixa = entradas;
        _ultimosOrcamentos = sortedVendas.take(4).toList();
      });
    }
  }

  String _extrairTituloOrcamento(Map<String, dynamic> venda) {
    final obs = (venda['observacoes'] ?? '').toString();
    final match = RegExp(r'Item:\s*([^|]+)').firstMatch(obs);
    if (match != null && match.group(1)!.trim().isNotEmpty) {
      return match.group(1)!.trim();
    }
    return (venda['codigoOrcamento'] ?? 'Orçamento 3D').toString();
  }

  (String, Color) _statusBadgeInfo(String status) {
    switch (status) {
      case 'APROVADO':
        return ('Aprovado', AppColors.success);
      case 'RECUSADO':
        return ('Recusado', AppColors.danger);
      case 'CANCELADO':
        return ('Cancelado', const Color(0xFF64748B));
      default:
        return ('Pendente', AppColors.warningDark);
    }
  }

  @override
  Widget build(BuildContext context) {
    final name = widget.user['nome'] ?? 'Usuário';
    final email = widget.user['email'] ?? 'usuario@exemplo.com';
    final provider = widget.user['provider'] ?? 'local';

    final paybackPct = _investimentoImpressoras > 0
        ? (_totalEntradasCaixa / _investimentoImpressoras).clamp(0.0, 1.0)
        : 0.0;
    final paybackPercentLabel = _investimentoImpressoras > 0
        ? '${((_totalEntradasCaixa / _investimentoImpressoras) * 100).clamp(0, 999).toStringAsFixed(0)}%'
        : '0%';

    return Scaffold(
      appBar: AppBar(
        title: const Text('Dashboard'),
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
              PricingDraftState.reset();
              await CloudSyncService.detachUser();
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
        child: LayoutBuilder(
          builder: (context, constraints) {
            final contentWidth = constraints.maxWidth;
            final isWide = contentWidth >= 820;
            final kpiCols = contentWidth >= 740 ? 4 : 2;
            return SingleChildScrollView(
              padding: const EdgeInsets.all(18),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1120),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                  // 1. HERO HEADER FUTURISTA
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [Color(0xFF0F172A), Color(0xFF312E81), Color(0xFF4F46E5)],
                      ),
                      borderRadius: BorderRadius.circular(22),
                      border: Border.all(color: const Color(0xFF4338CA).withValues(alpha: 0.5)),
                      boxShadow: [
                        BoxShadow(
                          color: AppColors.primary.withValues(alpha: 0.24),
                          blurRadius: 22,
                          offset: const Offset(0, 10),
                        ),
                      ],
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Container(
                              width: 48,
                              height: 48,
                              decoration: BoxDecoration(
                                gradient: AppColors.accentGradient,
                                borderRadius: BorderRadius.circular(14),
                              ),
                              child: const Icon(Icons.view_in_ar_rounded, color: Colors.white, size: 26),
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Olá, $name',
                                    style: Theme.of(context).textTheme.titleLarge?.copyWith(
                                          fontWeight: FontWeight.w800,
                                          color: Colors.white,
                                          letterSpacing: -0.3,
                                        ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    email,
                                    style: const TextStyle(color: Color(0xFFC7D2FE), fontSize: 13),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),
                        Wrap(
                          spacing: 10,
                          runSpacing: 10,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(999),
                                border: Border.all(color: Colors.white.withValues(alpha: 0.18)),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(Icons.verified_user_rounded, color: AppColors.cyanBright, size: 15),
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
                            ValueListenableBuilder<CloudSyncStatus>(
                              valueListenable: CloudSyncService.status,
                              builder: (_, syncStatus, _) {
                                final (icon, label, color) = switch (syncStatus) {
                                  CloudSyncStatus.synced => (
                                      Icons.cloud_done_rounded,
                                      'Nuvem ativa',
                                      const Color(0xFF34D399),
                                    ),
                                  CloudSyncStatus.syncing => (
                                      Icons.cloud_sync_rounded,
                                      'Sincronizando...',
                                      AppColors.cyanBright,
                                    ),
                                  CloudSyncStatus.firestoreNotEnabled => (
                                      Icons.cloud_off_rounded,
                                      'Ativar Firestore',
                                      const Color(0xFFFBBF24),
                                    ),
                                  CloudSyncStatus.error => (
                                      Icons.cloud_off_rounded,
                                      'Modo offline',
                                      const Color(0xFFFBBF24),
                                    ),
                                  CloudSyncStatus.localOnly => (
                                      Icons.devices_rounded,
                                      'Armazenamento local',
                                      const Color(0xFFC7D2FE),
                                    ),
                                };
                                return InkWell(
                                  onTap: () => widget.onNavigateTab(9),
                                  borderRadius: BorderRadius.circular(999),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                    decoration: BoxDecoration(
                                      color: Colors.white.withValues(alpha: 0.12),
                                      borderRadius: BorderRadius.circular(999),
                                      border: Border.all(color: color.withValues(alpha: 0.5)),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(icon, color: color, size: 14),
                                        const SizedBox(width: 5),
                                        Text(
                                          label,
                                          style: TextStyle(
                                            color: color,
                                            fontWeight: FontWeight.w700,
                                            fontSize: 11.5,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                );
                              },
                            ),
                            ElevatedButton.icon(
                              onPressed: () => widget.onNavigateTab(1),
                              icon: const Icon(Icons.calculate_rounded, size: 18),
                              label: const Text('Nova Precificação 3D'),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: Colors.white,
                                foregroundColor: AppColors.navyIndigo,
                                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),

                  // 2. CENTRAL DE ALERTAS INTELIGENTES
                  if (_filamentosBaixoEstoque > 0 || _orcamentosPendentes > 0 || _filaProducao > 0) ...[
                    Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      children: [
                        if (_filamentosBaixoEstoque > 0)
                          _AlertPill(
                            icon: Icons.warning_amber_rounded,
                            color: AppColors.danger,
                            text: '$_filamentosBaixoEstoque carretel(éis) com estoque baixo',
                            onTap: () => widget.onNavigateTab(4),
                          ),
                        if (_orcamentosPendentes > 0)
                          _AlertPill(
                            icon: Icons.schedule_rounded,
                            color: AppColors.warningDark,
                            text: '$_orcamentosPendentes orçamento(s) aguardando resposta',
                            onTap: () => widget.onNavigateTab(2),
                          ),
                        if (_filaProducao > 0)
                          _AlertPill(
                            icon: Icons.precision_manufacturing_rounded,
                            color: AppColors.info,
                            text: '$_filaProducao item(ns) na fila de impressão',
                            onTap: () => widget.onNavigateTab(3),
                          ),
                      ],
                    ),
                    const SizedBox(height: 16),
                  ],

                  // 3. KPIS PRINCIPAIS CLICÁVEIS
                  GridView.builder(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: kpiCols,
                      mainAxisSpacing: 12,
                      crossAxisSpacing: 12,
                      mainAxisExtent: 112,
                    ),
                    itemCount: 4,
                    itemBuilder: (context, idx) {
                      final cards = [
                        _MetricCard(
                          title: 'Orçamentos Pendentes',
                          value: '$_orcamentosPendentes',
                          badge: 'Aguardando',
                          icon: Icons.request_quote_rounded,
                          color: AppColors.warningDark,
                          onTap: () => widget.onNavigateTab(2),
                        ),
                        _MetricCard(
                          title: 'Em Produção',
                          value: '$_filaProducao',
                          badge: 'Fila',
                          icon: Icons.precision_manufacturing_rounded,
                          color: AppColors.info,
                          onTap: () => widget.onNavigateTab(3),
                        ),
                        _MetricCard(
                          title: 'Entradas no Caixa',
                          value: _currency.format(_totalEntradasCaixa),
                          badge: 'Receita',
                          icon: Icons.trending_up_rounded,
                          color: AppColors.successDark,
                          onTap: () => widget.onNavigateTab(7),
                        ),
                        _MetricCard(
                          title: 'Carretéis • Clientes',
                          value: '$_totalFilamentos • $_clientesCount',
                          badge: '$_impressorasCount imp.',
                          icon: Icons.inventory_2_rounded,
                          color: AppColors.purple,
                          onTap: () => widget.onNavigateTab(4),
                        ),
                      ];
                      return cards[idx];
                    },
                  ),
                  const SizedBox(height: 18),

                  // 4. PAYBACK GERAL DAS IMPRESSORAS + ÚLTIMOS ORÇAMENTOS (responsivo)
                  if (isWide)
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(flex: 5, child: _buildPaybackCard(context, paybackPct, paybackPercentLabel)),
                        const SizedBox(width: 16),
                        Expanded(flex: 7, child: _buildRecentQuotesCard(context)),
                      ],
                    )
                  else ...[
                    _buildPaybackCard(context, paybackPct, paybackPercentLabel),
                    const SizedBox(height: 16),
                    _buildRecentQuotesCard(context),
                  ],

                  const SizedBox(height: 20),

                  // 5. ATALHOS RÁPIDOS COMPACTOS
                  const AppSectionHeader(
                    icon: Icons.bolt_rounded,
                    iconColor: AppColors.cyan,
                    title: 'Acesso Rápido',
                    subtitle: 'Vá direto aos principais módulos do estúdio',
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: [
                      _QuickChipAction(
                        icon: Icons.view_in_ar_rounded,
                        color: AppColors.warningDark,
                        label: 'Catálogo',
                        onTap: () => widget.onNavigateTab(6),
                      ),
                      _QuickChipAction(
                        icon: Icons.inventory_2_rounded,
                        color: AppColors.successDark,
                        label: 'Estoque & Impressoras',
                        onTap: () => widget.onNavigateTab(4),
                      ),
                      _QuickChipAction(
                        icon: Icons.people_rounded,
                        color: AppColors.purple,
                        label: 'Clientes',
                        onTap: () => widget.onNavigateTab(5),
                      ),
                      _QuickChipAction(
                        icon: Icons.attach_money_rounded,
                        color: AppColors.success,
                        label: 'Financeiro & ROI',
                        onTap: () => widget.onNavigateTab(7),
                      ),
                      _QuickChipAction(
                        icon: Icons.warning_rounded,
                        color: AppColors.dangerDark,
                        label: 'Avarias',
                        onTap: () => widget.onNavigateTab(8),
                      ),
                      _QuickChipAction(
                        icon: Icons.settings_rounded,
                        color: AppColors.primary,
                        label: 'Config., Backup & Manual',
                        onTap: () => widget.onNavigateTab(9),
                      ),
                    ],
                  ),
                  const SizedBox(height: 24),
                ],
              ),
            ),
          ),
        );
          },
        ),
      ),
    );
  }

  Widget _buildPaybackCard(BuildContext context, double pct, String pctLabel) {
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(9),
                  decoration: BoxDecoration(
                    color: context.appTint(AppColors.success),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(Icons.savings_rounded, color: AppColors.successDark, size: 20),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Payback das Impressoras',
                        style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
                      ),
                      Text(
                        '$_impressorasCount impressora(s) cadastrada(s)',
                        style: TextStyle(fontSize: 12, color: context.appTextSecondary),
                      ),
                    ],
                  ),
                ),
                AppStatusBadge(
                  label: pctLabel,
                  color: pct >= 1.0 ? AppColors.success : AppColors.primary,
                ),
              ],
            ),
            const SizedBox(height: 16),
            ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: LinearProgressIndicator(
                value: pct,
                minHeight: 10,
                backgroundColor: context.appSurfaceAlt,
                valueColor: AlwaysStoppedAnimation<Color>(
                  pct >= 1.0 ? AppColors.success : AppColors.primaryLight,
                ),
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Recuperado',
                        style: TextStyle(fontSize: 11, color: context.appTextSecondary),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(
                          _currency.format(_totalEntradasCaixa),
                          style: tabularStyle(
                            const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
                            color: AppColors.success,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        'Investido em máquinas',
                        style: TextStyle(fontSize: 11, color: context.appTextSecondary),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerRight,
                        child: Text(
                          _currency.format(_investimentoImpressoras),
                          style: tabularStyle(
                            TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: context.appTextPrimary),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                onPressed: () => widget.onNavigateTab(7),
                icon: const Icon(Icons.arrow_forward_rounded, size: 16),
                label: const Text('Detalhes no Financeiro'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildRecentQuotesCard(BuildContext context) {
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Expanded(
                  child: Text(
                    'Últimos Orçamentos',
                    style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                TextButton(
                  onPressed: () => widget.onNavigateTab(2),
                  child: const Text('Ver todos'),
                ),
              ],
            ),
            const SizedBox(height: 6),
            if (_ultimosOrcamentos.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 20),
                child: Center(
                  child: Text(
                    'Nenhum orçamento salvo ainda. Comece pela Calculadora de Precificação!',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 13, color: context.appTextSecondary),
                  ),
                ),
              )
            else
              ..._ultimosOrcamentos.asMap().entries.map((entry) {
                final idx = entry.key;
                final v = entry.value;
                final status = (v['statusOrcamento'] ?? 'PENDENTE').toString();
                final info = _statusBadgeInfo(status);
                final valor = (v['valorTotal'] as num?)?.toDouble() ?? 0.0;
                return Column(
                  children: [
                    InkWell(
                      onTap: () => widget.onNavigateTab(2),
                      borderRadius: BorderRadius.circular(10),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    _extrairTituloOrcamento(v),
                                    style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    (v['codigoOrcamento'] ?? '').toString(),
                                    style: TextStyle(fontSize: 11.5, color: context.appTextSecondary),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            AppStatusBadge(label: info.$1, color: info.$2, compact: true),
                            const SizedBox(width: 10),
                            Text(
                              _currency.format(valor),
                              style: tabularStyle(
                                TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 14,
                                  color: context.appPrimary,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    if (idx < _ultimosOrcamentos.length - 1) Divider(height: 1, color: context.appBorder),
                  ],
                );
              }),
          ],
        ),
      ),
    );
  }
}

class _AlertPill extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String text;
  final VoidCallback onTap;

  const _AlertPill({
    required this.icon,
    required this.color,
    required this.text,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final fg = context.isDark ? Color.lerp(color, Colors.white, 0.35)! : color;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        decoration: BoxDecoration(
          color: context.appTint(color, lightAlpha: 0.10, darkAlpha: 0.18),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: context.appTintBorder(color)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 17, color: fg),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                text,
                style: TextStyle(color: fg, fontWeight: FontWeight.w700, fontSize: 12.5),
              ),
            ),
            const SizedBox(width: 4),
            Icon(Icons.chevron_right_rounded, size: 16, color: fg),
          ],
        ),
      ),
    );
  }
}

class _QuickChipAction extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String label;
  final VoidCallback onTap;

  const _QuickChipAction({
    required this.icon,
    required this.color,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        decoration: BoxDecoration(
          color: context.appCardBg,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: context.appBorder),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(
                color: context.appTint(color),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Icon(icon, size: 16, color: color),
            ),
            const SizedBox(width: 8),
            Text(
              label,
              style: TextStyle(
                fontWeight: FontWeight.w700,
                fontSize: 13,
                color: context.appTextPrimary,
              ),
            ),
          ],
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
  final VoidCallback? onTap;

  const _MetricCard({
    required this.title,
    required this.value,
    required this.badge,
    required this.icon,
    required this.color,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: context.appCardBg,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: context.appBorder),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Container(
                  padding: const EdgeInsets.all(7),
                  decoration: BoxDecoration(
                    color: context.appTint(color),
                    borderRadius: BorderRadius.circular(9),
                  ),
                  child: Icon(icon, color: color, size: 18),
                ),
                const SizedBox(width: 6),
                Flexible(
                  child: AppStatusBadge(label: badge, color: color, compact: true),
                ),
              ],
            ),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                value,
                style: tabularStyle(
                  TextStyle(
                    fontSize: 19,
                    fontWeight: FontWeight.w800,
                    color: context.appTextPrimary,
                  ),
                ),
              ),
            ),
            Text(
              title,
              style: TextStyle(fontSize: 11.5, color: context.appTextSecondary, fontWeight: FontWeight.w500),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
    );
  }
}
