import 'dart:async';
import 'package:material_ui/material_ui.dart';
import '../config/api_config.dart';
import '../services/gateway_client.dart';
import '../theme/app_theme.dart';
import 'analytics_screen.dart';
import 'dashboard_screen.dart';
import 'governance_screen.dart';
import 'settings_screen.dart';
import 'trust_verifier_screen.dart';

class WorkspaceShell extends StatefulWidget {
  final GatewayClient? gatewayClient;

  const WorkspaceShell({super.key, this.gatewayClient});

  @override
  State<WorkspaceShell> createState() => _WorkspaceShellState();
}

class _WorkspaceShellState extends State<WorkspaceShell> {
  late final GatewayClient _client;
  int _selectedNavIndex = 0;
  bool _isGatewayOnline = false;
  Timer? _healthTimer;

  @override
  void initState() {
    super.initState();
    _client = widget.gatewayClient ?? GatewayClient();
    _checkHealth();
    _healthTimer = Timer.periodic(const Duration(seconds: 10), (_) => _checkHealth());
  }

  @override
  void dispose() {
    _healthTimer?.cancel();
    super.dispose();
  }

  Future<void> _checkHealth() async {
    final online = await _client.checkHealth();
    if (mounted) {
      setState(() => _isGatewayOnline = online);
    }
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final isCompact = constraints.maxWidth < 900;
        final sidebarWidth = isCompact ? 68.0 : 220.0;

        return Scaffold(
          backgroundColor: AppColors.canvas,
          body: Row(
            children: [
              // Left Navigation Sidebar
              Container(
                width: sidebarWidth,
                decoration: const BoxDecoration(
                  color: AppColors.card,
                  border: Border(right: BorderSide(color: AppColors.border, width: 1)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Brand Header
                    Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: isCompact ? 12 : 20,
                        vertical: 20,
                      ),
                      child: isCompact
                          ? Center(
                              child: Container(
                                width: 34,
                                height: 34,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  color: AppColors.textPrimary,
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  'P',
                                  style: AppTypography.mono(
                                    fontSize: 18,
                                    fontWeight: FontWeight.w900,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                            )
                          : Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Container(
                                      width: 20,
                                      height: 20,
                                      alignment: Alignment.center,
                                      decoration: BoxDecoration(
                                        color: AppColors.textPrimary,
                                        borderRadius: BorderRadius.circular(4),
                                      ),
                                      child: const Text(
                                        'P',
                                        style: TextStyle(
                                          color: Colors.white,
                                          fontSize: 12,
                                          fontWeight: FontWeight.w900,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Text(
                                      'PROOFRAIL',
                                      style: AppTypography.mono(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w900,
                                        letterSpacing: 1.2,
                                        color: AppColors.textPrimary,
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  'UNDERWRITING CONSOLE',
                                  style: AppTypography.mono(
                                    fontSize: 9,
                                    fontWeight: FontWeight.w600,
                                    color: AppColors.textTertiary,
                                    letterSpacing: 0.5,
                                  ),
                                ),
                              ],
                            ),
                    ),
                    const Divider(height: 1, color: AppColors.border),
                    const SizedBox(height: 12),

                    // Navigation Items
                    _buildNavItem(
                      index: 0,
                      label: 'Cases',
                      icon: Icons.layers_outlined,
                      selectedIcon: Icons.layers,
                      isCompact: isCompact,
                    ),
                    _buildNavItem(
                      index: 1,
                      label: 'Analytics',
                      icon: Icons.analytics_outlined,
                      selectedIcon: Icons.analytics,
                      isCompact: isCompact,
                    ),
                    _buildNavItem(
                      index: 2,
                      label: 'Trust Verifier',
                      icon: Icons.verified_user_outlined,
                      selectedIcon: Icons.verified_user,
                      isCompact: isCompact,
                    ),
                    _buildNavItem(
                      index: 3,
                      label: 'Governance',
                      icon: Icons.gavel_outlined,
                      selectedIcon: Icons.gavel,
                      isCompact: isCompact,
                    ),
                    _buildNavItem(
                      index: 4,
                      label: 'Settings',
                      icon: Icons.tune_outlined,
                      selectedIcon: Icons.tune,
                      isCompact: isCompact,
                    ),

                    const Spacer(),

                    // Live Status Footer
                    const Divider(height: 1, color: AppColors.border),
                    Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: isCompact ? 10 : 16,
                        vertical: 14,
                      ),
                      child: isCompact
                          ? Center(
                              child: Container(
                                width: 10,
                                height: 10,
                                decoration: BoxDecoration(
                                  color: _isGatewayOnline ? AppColors.emerald : AppColors.crimson,
                                  shape: BoxShape.circle,
                                ),
                              ),
                            )
                          : Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Container(
                                      width: 8,
                                      height: 8,
                                      decoration: BoxDecoration(
                                        color: _isGatewayOnline ? AppColors.emerald : AppColors.crimson,
                                        shape: BoxShape.circle,
                                        boxShadow: [
                                          BoxShadow(
                                            color: (_isGatewayOnline ? AppColors.emerald : AppColors.crimson)
                                                .withValues(alpha: 0.3),
                                            blurRadius: 4,
                                            spreadRadius: 1,
                                          ),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Text(
                                      _isGatewayOnline ? 'GATEWAY: ONLINE' : 'GATEWAY: OFFLINE',
                                      style: AppTypography.mono(
                                        fontSize: 10,
                                        fontWeight: FontWeight.w700,
                                        color: _isGatewayOnline ? AppColors.emerald : AppColors.crimson,
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 6),
                                Row(
                                  children: [
                                    Container(
                                      width: 6,
                                      height: 6,
                                      decoration: BoxDecoration(
                                        color: AppColors.emerald,
                                        borderRadius: BorderRadius.circular(1),
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    Text(
                                      'WS: LIVE STREAM',
                                      style: AppTypography.mono(
                                        fontSize: 9,
                                        fontWeight: FontWeight.w600,
                                        color: AppColors.textSecondary,
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 4),
                                AnimatedBuilder(
                                  animation: ApiConfig.instance,
                                  builder: (context, _) {
                                    return Text(
                                      ApiConfig.instance.gatewayBaseUrl,
                                      style: AppTypography.mono(
                                        fontSize: 9,
                                        color: AppColors.textTertiary,
                                      ),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    );
                                  },
                                ),
                              ],
                            ),
                    ),
                  ],
                ),
              ),

              // View Body
              Expanded(
                child: IndexedStack(
                  index: _selectedNavIndex,
                  children: [
                    DashboardScreen(gatewayClient: _client),
                    AnalyticsScreen(gatewayClient: _client),
                    TrustVerifierScreen(gatewayClient: _client),
                    GovernanceScreen(gatewayClient: _client),
                    SettingsScreen(gatewayClient: _client),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildNavItem({
    required int index,
    required String label,
    required IconData icon,
    required IconData selectedIcon,
    required bool isCompact,
  }) {
    final isSelected = (_selectedNavIndex == index);

    return Padding(
      padding: EdgeInsets.symmetric(
        horizontal: isCompact ? 8 : 12,
        vertical: 3,
      ),
      child: InkWell(
        onTap: () => setState(() => _selectedNavIndex = index),
        borderRadius: BorderRadius.circular(5),
        child: Container(
          padding: EdgeInsets.symmetric(
            horizontal: isCompact ? 0 : 12,
            vertical: 10,
          ),
          decoration: BoxDecoration(
            color: isSelected ? AppColors.textPrimary : Colors.transparent,
            borderRadius: BorderRadius.circular(5),
          ),
          child: isCompact
              ? Center(
                  child: Icon(
                    isSelected ? selectedIcon : icon,
                    size: 18,
                    color: isSelected ? Colors.white : AppColors.textSecondary,
                  ),
                )
              : Row(
                  children: [
                    Icon(
                      isSelected ? selectedIcon : icon,
                      size: 16,
                      color: isSelected ? Colors.white : AppColors.textSecondary,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.mono(
                          fontSize: 12,
                          fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                          color: isSelected ? Colors.white : AppColors.textSecondary,
                        ),
                      ),
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}
