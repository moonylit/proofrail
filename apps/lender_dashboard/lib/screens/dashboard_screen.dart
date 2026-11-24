import 'dart:async';
import 'package:material_ui/material_ui.dart';
import '../config/api_config.dart';
import '../models/case_models.dart';
import '../services/gateway_client.dart';
import '../theme/app_theme.dart';
import '../widgets/badges.dart';
import '../widgets/create_case_dialog.dart';
import 'case_detail_screen.dart';

class DashboardScreen extends StatefulWidget {
  final GatewayClient? gatewayClient;

  const DashboardScreen({super.key, this.gatewayClient});

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  late final GatewayClient _client;
  late final TextEditingController _urlController;

  List<Case> _cases = [];
  bool _isLoading = true;
  bool _isGatewayOnline = false;
  String? _errorMessage;
  StreamSubscription<WebSocketMessage>? _wsSub;
  Timer? _healthTimer;

  @override
  void initState() {
    super.initState();
    _client = widget.gatewayClient ?? GatewayClient();
    _urlController = TextEditingController(text: ApiConfig.instance.gatewayBaseUrl);

    _initDashboard();
  }

  @override
  void dispose() {
    _wsSub?.cancel();
    _healthTimer?.cancel();
    _urlController.dispose();
    super.dispose();
  }

  void _initDashboard() {
    _checkHealth();
    _loadCases();
    _subscribeWs();

    // Periodic health ping
    _healthTimer = Timer.periodic(const Duration(seconds: 10), (_) {
      _checkHealth();
    });
  }

  void _subscribeWs() {
    _wsSub = _client.subscribeLenderFeed().listen((msg) {
      if (!mounted) return;
      // When a WebSocket event is received, refresh the list
      _loadCases(showLoading: false);
    });
  }

  Future<void> _checkHealth() async {
    final online = await _client.checkHealth();
    if (mounted) {
      setState(() => _isGatewayOnline = online);
    }
  }

  Future<void> _loadCases({bool showLoading = true}) async {
    if (showLoading) {
      setState(() {
        _isLoading = true;
        _errorMessage = null;
      });
    }

    try {
      final list = await _client.listCases();
      if (mounted) {
        setState(() {
          _cases = list;
          _isLoading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _errorMessage = e.toString().replaceFirst('Exception: ', '');
          _isLoading = false;
        });
      }
    }
  }

  void _openCreateCaseDialog() {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => CreateCaseDialog(
        gatewayClient: _client,
        onCaseCreated: () {
          _loadCases(showLoading: false);
        },
        onOpenInvestigation: (newCase) {
          _openCaseDetail(newCase);
        },
      ),
    );
  }

  void _openCaseDetail(Case c) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => CaseDetailScreen(
          caseId: c.id,
          initialCase: c,
          gatewayClient: _client,
        ),
      ),
    ).then((_) => _loadCases(showLoading: false));
  }

  void _updateGatewayUrl() {
    final text = _urlController.text.trim();
    if (text.isNotEmpty) {
      ApiConfig.instance.updateGatewayBaseUrl(text);
      _checkHealth();
      _loadCases();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Gateway URL set to: ${ApiConfig.instance.gatewayBaseUrl}',
            style: AppTypography.mono(fontSize: 12),
          ),
          duration: const Duration(seconds: 2),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final total = _cases.length;
    final allowCount = _cases.where((c) => c.verdict == RiskVerdict.allow).length;
    final flagCount = _cases.where((c) => c.verdict == RiskVerdict.flag).length;
    final blockCount = _cases.where((c) => c.verdict == RiskVerdict.block).length;

    return Scaffold(
      backgroundColor: AppColors.canvas,
      body: SafeArea(
        child: Column(
          children: [
            _buildTopBar(),
            const Divider(height: 1, color: AppColors.border),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // KPI Row
                    _buildKpiRow(
                      total: total,
                      allow: allowCount,
                      flag: flagCount,
                      block: blockCount,
                    ),
                    const SizedBox(height: 24),

                    // Queue Header
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Row(
                          children: [
                            Text(
                              'APPLICANT VERIFICATION QUEUE',
                              style: AppTypography.mono(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 0.5,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 6, vertical: 2),
                              decoration: BoxDecoration(
                                color: AppColors.card,
                                borderRadius: BorderRadius.circular(4),
                                border: Border.all(color: AppColors.border),
                              ),
                              child: Text(
                                '$total active',
                                style: AppTypography.mono(
                                  fontSize: 11,
                                  color: AppColors.textSecondary,
                                ),
                              ),
                            ),
                          ],
                        ),
                        Text(
                          'Click any row to enter Investigation Room',
                          style: AppTypography.sans(
                            fontSize: 11,
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),

                    // Queue Table / Content
                    _buildQueueContent(),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTopBar() {
    return Container(
      color: AppColors.card,
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
      child: Row(
        children: [
          // ProofRail Wordmark
          Text(
            'PROOFRAIL',
            style: AppTypography.mono(
              fontSize: 15,
              fontWeight: FontWeight.w800,
              letterSpacing: 1.2,
              color: AppColors.textPrimary,
            ),
          ),
          const SizedBox(width: 16),
          Container(
            height: 16,
            width: 1,
            color: AppColors.border,
          ),
          const SizedBox(width: 16),

          // Live Gateway Status Indicator
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: _isGatewayOnline
                  ? AppColors.emeraldLight
                  : AppColors.crimsonLight,
              borderRadius: BorderRadius.circular(4),
              border: Border.all(
                color: _isGatewayOnline
                    ? AppColors.emerald.withValues(alpha: 0.3)
                    : AppColors.crimson.withValues(alpha: 0.3),
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 6,
                  height: 6,
                  decoration: BoxDecoration(
                    color: _isGatewayOnline
                        ? AppColors.emerald
                        : AppColors.crimson,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 6),
                Text(
                  _isGatewayOnline ? 'CONNECTED' : 'OFFLINE',
                  style: AppTypography.mono(
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    color: _isGatewayOnline
                        ? AppColors.emerald
                        : AppColors.crimson,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 16),

          // Editable Gateway LAN URL
          Expanded(
            child: Row(
              children: [
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 260),
                  child: SizedBox(
                    height: 32,
                    child: TextField(
                      controller: _urlController,
                      style: AppTypography.mono(fontSize: 11),
                      decoration: InputDecoration(
                        isDense: true,
                        hintText: 'http://localhost:4000',
                        hintStyle: AppTypography.mono(
                          fontSize: 11,
                          color: AppColors.textTertiary,
                        ),
                        contentPadding:
                            const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                        filled: true,
                        fillColor: AppColors.canvas,
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(4),
                          borderSide: const BorderSide(color: AppColors.border),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(4),
                          borderSide: const BorderSide(
                              color: AppColors.textPrimary, width: 1.2),
                        ),
                      ),
                      onSubmitted: (_) => _updateGatewayUrl(),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                IconButton(
                  icon: const Icon(Icons.check, size: 16),
                  tooltip: 'Update Gateway LAN URL',
                  onPressed: _updateGatewayUrl,
                  splashRadius: 16,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                ),
              ],
            ),
          ),

          // Refresh Button
          IconButton(
            icon: const Icon(Icons.refresh, size: 18),
            tooltip: 'Refresh Queue',
            onPressed: () {
              _checkHealth();
              _loadCases();
            },
            splashRadius: 18,
          ),
          const SizedBox(width: 10),

          // Primary Obsidian "New Loan Case" Button
          ElevatedButton(
            key: const Key('new_loan_case_button'),
            onPressed: _openCreateCaseDialog,
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.textPrimary,
              foregroundColor: Colors.white,
              elevation: 0,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.add, size: 16),
                const SizedBox(width: 6),
                Text(
                  'New Loan Case',
                  style: AppTypography.mono(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildKpiRow({
    required int total,
    required int allow,
    required int flag,
    required int block,
  }) {
    return Row(
      children: [
        Expanded(
          child: _kpiCard(
            label: 'TOTAL CASES',
            value: total.toString(),
            color: AppColors.textPrimary,
          ),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: _kpiCard(
            label: 'VERIFIED (ALLOW)',
            value: allow.toString(),
            color: AppColors.emerald,
          ),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: _kpiCard(
            label: 'FLAGGED',
            value: flag.toString(),
            color: AppColors.amber,
          ),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: _kpiCard(
            label: 'BLOCKED (FRAUD)',
            value: block.toString(),
            color: AppColors.crimson,
          ),
        ),
      ],
    );
  }

  Widget _kpiCard({
    required String label,
    required String value,
    required Color color,
  }) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: AppTypography.mono(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: AppColors.textSecondary,
              letterSpacing: 0.3,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            value,
            style: AppTypography.mono(
              fontSize: 26,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildQueueContent() {
    if (_isLoading) {
      return Container(
        height: 280,
        decoration: BoxDecoration(
          color: AppColors.card,
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: AppColors.border),
        ),
        child: const Center(
          child: CircularProgressIndicator(
            strokeWidth: 2,
            color: AppColors.textPrimary,
          ),
        ),
      );
    }

    if (_errorMessage != null) {
      return Container(
        padding: const EdgeInsets.all(32),
        decoration: BoxDecoration(
          color: AppColors.card,
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: AppColors.border),
        ),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.cloud_off, size: 36, color: AppColors.textSecondary),
              const SizedBox(height: 12),
              Text(
                'Failed to load applicant cases.',
                style: AppTypography.sans(fontSize: 13, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 4),
              Text(
                _errorMessage!,
                style: AppTypography.mono(fontSize: 11, color: AppColors.crimson),
              ),
              const SizedBox(height: 16),
              ElevatedButton(
                onPressed: () => _loadCases(),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.textPrimary,
                  foregroundColor: Colors.white,
                ),
                child: Text('Retry Connection', style: AppTypography.mono(fontSize: 11)),
              ),
            ],
          ),
        ),
      );
    }

    if (_cases.isEmpty) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 48),
        decoration: BoxDecoration(
          color: AppColors.card,
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: AppColors.border),
        ),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: AppColors.canvas,
                  borderRadius: BorderRadius.circular(22),
                  border: Border.all(color: AppColors.border),
                ),
                child: const Icon(
                  Icons.folder_open_outlined,
                  size: 22,
                  color: AppColors.textSecondary,
                ),
              ),
              const SizedBox(height: 14),
              Text(
                'No loan cases created yet',
                style: AppTypography.sans(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Click "New Loan Case" above to initiate a borrower KYC and forensic income session.',
                style: AppTypography.sans(
                  fontSize: 12,
                  color: AppColors.textSecondary,
                ),
              ),
              const SizedBox(height: 18),
              ElevatedButton(
                onPressed: _openCreateCaseDialog,
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.textPrimary,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
                ),
                child: Text('Create First Case', style: AppTypography.mono(fontSize: 11)),
              ),
            ],
          ),
        ),
      );
    }

    return Container(
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: AppColors.border),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(6),
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 980),
            child: DataTable(
              showCheckboxColumn: false,
              headingRowColor: WidgetStateProperty.all(AppColors.canvas),
              headingRowHeight: 38,
              dataRowMinHeight: 48,
              dataRowMaxHeight: 52,
              horizontalMargin: 16,
              columnSpacing: 22,
              columns: [
                DataColumn(
                  label: Text(
                    'CASE ID',
                    style: AppTypography.mono(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ),
                DataColumn(
                  label: Text(
                    'BORROWER',
                    style: AppTypography.mono(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ),
                DataColumn(
                  numeric: true,
                  label: Text(
                    'LOAN (₹)',
                    style: AppTypography.mono(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ),
                DataColumn(
                  label: Text(
                    'STAGES (PDF • ID • LIVE)',
                    style: AppTypography.mono(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ),
                DataColumn(
                  numeric: true,
                  label: Text(
                    'RISK',
                    style: AppTypography.mono(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ),
                DataColumn(
                  label: Text(
                    'VERDICT',
                    style: AppTypography.mono(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ),
                DataColumn(
                  label: Text(
                    'DECISION',
                    style: AppTypography.mono(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ),
                DataColumn(
                  label: Text(
                    'ACTION',
                    style: AppTypography.mono(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ),
              ],
              rows: _cases.map((c) {
                final pdfDone = c.pdfReport != null;
                final pdfFailed = c.pdfReport?.tamperingDetected == true ||
                    c.pdfReport?.mathAuditPassed == false;
                final idDone = c.idReport != null;
                final liveDone = c.livenessReport != null;
                final liveFailed = c.livenessReport?.passed == false;

                return DataRow(
                  onSelectChanged: (_) => _openCaseDetail(c),
                  cells: [
                    DataCell(
                      Text(
                        Formatters.truncateHash(c.id, head: 6, tail: 4),
                        style: AppTypography.mono(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: AppColors.textPrimary,
                        ),
                      ),
                    ),
                    DataCell(
                      Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            c.borrowerName,
                            style: AppTypography.sans(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          Text(
                            c.borrowerId,
                            style: AppTypography.mono(
                              fontSize: 10,
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    DataCell(
                      Text(
                        Formatters.inr(c.requestedAmount),
                        style: AppTypography.mono(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    DataCell(
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          CheckBadge(
                            label: 'PDF',
                            isCompleted: pdfDone,
                            isFailed: pdfFailed,
                          ),
                          const SizedBox(width: 4),
                          CheckBadge(
                            label: 'ID',
                            isCompleted: idDone,
                            isFailed: false,
                          ),
                          const SizedBox(width: 4),
                          CheckBadge(
                            label: 'LIVE',
                            isCompleted: liveDone,
                            isFailed: liveFailed,
                          ),
                        ],
                      ),
                    ),
                    DataCell(
                      Text(
                        c.compositeScore != null
                            ? c.compositeScore!.toStringAsFixed(1)
                            : '—',
                        style: AppTypography.mono(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: (c.compositeScore ?? 0) > 50
                              ? AppColors.crimson
                              : AppColors.emerald,
                        ),
                      ),
                    ),
                    DataCell(
                      VerdictBadge(verdict: c.verdict, compact: true),
                    ),
                    DataCell(
                      DecisionBadge(decision: c.finalDecision),
                    ),
                    DataCell(
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            'Inspect',
                            style: AppTypography.mono(
                              fontSize: 11,
                              color: AppColors.textSecondary,
                            ),
                          ),
                          const SizedBox(width: 2),
                          const Icon(
                            Icons.chevron_right,
                            size: 14,
                            color: AppColors.textSecondary,
                          ),
                        ],
                      ),
                    ),
                  ],
                );
              }).toList(),
            ),
          ),
        ),
      ),
    );
  }
}
