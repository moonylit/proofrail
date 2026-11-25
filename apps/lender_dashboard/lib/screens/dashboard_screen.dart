import 'dart:async';
import 'package:material_ui/material_ui.dart';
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
  final TextEditingController _searchController = TextEditingController();

  List<Case> _cases = [];
  bool _isLoading = true;
  String? _errorMessage;
  StreamSubscription<WebSocketMessage>? _wsSub;

  String _searchQuery = '';
  String _verdictFilter = 'ALL';
  String _sortOption = 'Newest First';

  @override
  void initState() {
    super.initState();
    _client = widget.gatewayClient ?? GatewayClient();
    _initDashboard();
  }

  @override
  void dispose() {
    _wsSub?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  void _initDashboard() {
    _loadCases();
    _subscribeWs();
  }

  void _subscribeWs() {
    _wsSub = _client.subscribeLenderFeed().listen((msg) {
      if (!mounted) return;
      _loadCases(showLoading: false);
    });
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

  List<Case> get _filteredCases {
    final list = _cases.where((c) {
      if (_searchQuery.isNotEmpty) {
        final q = _searchQuery.toLowerCase();
        final nameMatches = c.borrowerName.toLowerCase().contains(q);
        final idMatches = c.id.toLowerCase().contains(q);
        final borrowerIdMatches = c.borrowerId.toLowerCase().contains(q);
        if (!nameMatches && !idMatches && !borrowerIdMatches) return false;
      }

      if (_verdictFilter == 'ALLOW') {
        return c.verdict == RiskVerdict.allow;
      } else if (_verdictFilter == 'FLAG') {
        return c.verdict == RiskVerdict.flag;
      } else if (_verdictFilter == 'BLOCK') {
        return c.verdict == RiskVerdict.block;
      } else if (_verdictFilter == 'PENDING REVIEW') {
        return c.finalDecision == null;
      }
      return true;
    }).toList();

    if (_sortOption == 'Highest Risk') {
      list.sort((a, b) => (b.compositeScore ?? 0).compareTo(a.compositeScore ?? 0));
    } else if (_sortOption == 'Loan Amount (High-Low)') {
      list.sort((a, b) => b.requestedAmount.compareTo(a.requestedAmount));
    } else {
      list.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    }

    return list;
  }

  @override
  Widget build(BuildContext context) {
    final total = _cases.length;
    final totalVolume = _cases.fold<double>(0.0, (acc, c) => acc + c.requestedAmount);
    final allowCount = _cases.where((c) => c.verdict == RiskVerdict.allow).length;
    final allowPassRate = total > 0 ? (allowCount / total * 100).toStringAsFixed(1) : '0.0';
    final flagCount = _cases.where((c) => c.verdict == RiskVerdict.flag).length;
    final blockCases = _cases.where((c) => c.verdict == RiskVerdict.block).toList();
    final blockCount = blockCases.length;
    final blockedVolume = blockCases.fold<double>(0.0, (acc, c) => acc + c.requestedAmount);

    return Scaffold(
      backgroundColor: AppColors.canvas,
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Header
              _buildHeader(),
              const SizedBox(height: 20),

              // KPI Row
              _buildKpiRow(
                total: total,
                totalVolume: totalVolume,
                allow: allowCount,
                allowPassRate: allowPassRate,
                flag: flagCount,
                block: blockCount,
                blockedVolume: blockedVolume,
              ),
              const SizedBox(height: 20),

              // Search, Filter & Sort Toolbar
              _buildToolbar(),
              const SizedBox(height: 16),

              // Queue Content
              _buildQueueContent(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHeader() {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(
                  'UNDERWRITING QUEUE',
                  style: AppTypography.mono(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.5,
                    color: AppColors.textPrimary,
                  ),
                ),
                const SizedBox(width: 10),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                  decoration: BoxDecoration(
                    color: AppColors.card,
                    borderRadius: BorderRadius.circular(4),
                    border: Border.all(color: AppColors.border),
                  ),
                  child: Text(
                    '${_cases.length} TOTAL',
                    style: AppTypography.mono(
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 2),
            Text(
              'Real-time fraud triage and applicant verification pipeline',
              style: AppTypography.sans(
                fontSize: 12,
                color: AppColors.textSecondary,
              ),
            ),
          ],
        ),
        Row(
          children: [
            IconButton(
              icon: const Icon(Icons.refresh, size: 18),
              tooltip: 'Refresh Queue',
              onPressed: () => _loadCases(),
              splashRadius: 18,
            ),
            const SizedBox(width: 8),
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
                      color: Colors.white,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildKpiRow({
    required int total,
    required double totalVolume,
    required int allow,
    required String allowPassRate,
    required int flag,
    required int block,
    required double blockedVolume,
  }) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final isWide = constraints.maxWidth > 800;
        final cards = [
          _kpiCard(
            label: 'TOTAL CASES',
            value: total.toString(),
            subtitle: 'Volume: ${Formatters.inr(totalVolume)}',
            color: AppColors.textPrimary,
          ),
          _kpiCard(
            label: 'VERIFIED (ALLOW)',
            value: allow.toString(),
            subtitle: 'Pass Rate: $allowPassRate%',
            color: AppColors.emerald,
          ),
          _kpiCard(
            label: 'FLAGGED (REVIEW)',
            value: flag.toString(),
            subtitle: 'Manual Audit Req.',
            color: AppColors.amber,
          ),
          _kpiCard(
            label: 'BLOCKED (FRAUD)',
            value: block.toString(),
            subtitle: 'Blocked: ${Formatters.inr(blockedVolume)}',
            color: AppColors.crimson,
          ),
        ];

        if (isWide) {
          return Row(
            children: cards
                .map((card) => Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 5),
                        child: card,
                      ),
                    ))
                .toList(),
          );
        } else {
          return Wrap(
            spacing: 10,
            runSpacing: 10,
            children: cards
                .map((card) => SizedBox(
                      width: (constraints.maxWidth - 10) / 2,
                      child: card,
                    ))
                .toList(),
          );
        }
      },
    );
  }

  Widget _kpiCard({
    required String label,
    required String value,
    required String subtitle,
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
              fontSize: 10,
              fontWeight: FontWeight.w700,
              color: AppColors.textSecondary,
              letterSpacing: 0.4,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            value,
            style: AppTypography.mono(
              fontSize: 24,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            subtitle,
            style: AppTypography.mono(
              fontSize: 10,
              color: AppColors.textSecondary,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }

  Widget _buildToolbar() {
    const filterOptions = ['ALL', 'ALLOW', 'FLAG', 'BLOCK', 'PENDING REVIEW'];
    const sortOptions = ['Newest First', 'Highest Risk', 'Loan Amount (High-Low)'];

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: AppColors.border),
      ),
      child: Wrap(
        spacing: 12,
        runSpacing: 10,
        crossAxisAlignment: WrapCrossAlignment.center,
        alignment: WrapAlignment.spaceBetween,
        children: [
          // Search input
          SizedBox(
            width: 250,
            height: 32,
            child: TextField(
              controller: _searchController,
              onChanged: (val) {
                setState(() {
                  _searchQuery = val.trim();
                });
              },
              style: AppTypography.mono(fontSize: 11),
              decoration: InputDecoration(
                isDense: true,
                hintText: 'Filter name or case ID...',
                hintStyle: AppTypography.sans(fontSize: 11, color: AppColors.textTertiary),
                prefixIcon: const Icon(Icons.search, size: 15, color: AppColors.textTertiary),
                prefixIconConstraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                suffixIcon: _searchQuery.isNotEmpty
                    ? IconButton(
                        icon: const Icon(Icons.clear, size: 13),
                        onPressed: () {
                          _searchController.clear();
                          setState(() => _searchQuery = '');
                        },
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(),
                      )
                    : null,
                contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                filled: true,
                fillColor: AppColors.canvas,
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(4),
                  borderSide: const BorderSide(color: AppColors.border),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(4),
                  borderSide: const BorderSide(color: AppColors.textPrimary, width: 1.2),
                ),
              ),
            ),
          ),

          // Filter pills
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: filterOptions.map((pill) {
              final isSelected = _verdictFilter == pill;
              return InkWell(
                onTap: () {
                  setState(() {
                    _verdictFilter = pill;
                  });
                },
                borderRadius: BorderRadius.circular(4),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                  decoration: BoxDecoration(
                    color: isSelected ? AppColors.textPrimary : AppColors.canvas,
                    borderRadius: BorderRadius.circular(4),
                    border: Border.all(
                      color: isSelected ? AppColors.textPrimary : AppColors.border,
                    ),
                  ),
                  child: Text(
                    pill,
                    style: AppTypography.mono(
                      fontSize: 10,
                      fontWeight: FontWeight.w600,
                      color: isSelected ? Colors.white : AppColors.textSecondary,
                    ),
                  ),
                ),
              );
            }).toList(),
          ),

          // Sort selector
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'SORT:',
                style: AppTypography.mono(
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textTertiary,
                ),
              ),
              const SizedBox(width: 6),
              Container(
                height: 30,
                padding: const EdgeInsets.symmetric(horizontal: 8),
                decoration: BoxDecoration(
                  color: AppColors.canvas,
                  borderRadius: BorderRadius.circular(4),
                  border: Border.all(color: AppColors.border),
                ),
                child: DropdownButtonHideUnderline(
                  child: DropdownButton<String>(
                    value: _sortOption,
                    icon: const Icon(Icons.keyboard_arrow_down, size: 15),
                    style: AppTypography.mono(fontSize: 11, color: AppColors.textPrimary),
                    onChanged: (val) {
                      if (val != null) {
                        setState(() => _sortOption = val);
                      }
                    },
                    items: sortOptions.map((opt) {
                      return DropdownMenuItem<String>(
                        value: opt,
                        child: Text(opt, style: AppTypography.mono(fontSize: 11)),
                      );
                    }).toList(),
                  ),
                ),
              ),
            ],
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
                child: Text('Retry Connection', style: AppTypography.mono(fontSize: 11, color: Colors.white)),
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
                child: Text('Create First Case', style: AppTypography.mono(fontSize: 11, color: Colors.white)),
              ),
            ],
          ),
        ),
      );
    }

    final filtered = _filteredCases;

    if (filtered.isEmpty) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 40),
        decoration: BoxDecoration(
          color: AppColors.card,
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: AppColors.border),
        ),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.search_off, size: 32, color: AppColors.textSecondary),
              const SizedBox(height: 12),
              Text(
                'No matching cases found',
                style: AppTypography.sans(fontSize: 13, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 4),
              Text(
                'No applications match query "$_searchQuery" with filter "$_verdictFilter"',
                style: AppTypography.mono(fontSize: 11, color: AppColors.textSecondary),
              ),
              const SizedBox(height: 14),
              OutlinedButton(
                onPressed: () {
                  setState(() {
                    _searchQuery = '';
                    _searchController.clear();
                    _verdictFilter = 'ALL';
                  });
                },
                style: OutlinedButton.styleFrom(
                  side: const BorderSide(color: AppColors.border),
                ),
                child: Text('Reset Filters', style: AppTypography.mono(fontSize: 11)),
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
              rows: filtered.map((c) {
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
