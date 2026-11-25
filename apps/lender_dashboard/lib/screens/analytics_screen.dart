import 'package:material_ui/material_ui.dart';
import '../models/case_models.dart';
import '../services/gateway_client.dart';
import '../theme/app_theme.dart';

class AnalyticsScreen extends StatefulWidget {
  final GatewayClient gatewayClient;
  final List<Case>? initialCases;

  const AnalyticsScreen({
    super.key,
    required this.gatewayClient,
    this.initialCases,
  });

  @override
  State<AnalyticsScreen> createState() => _AnalyticsScreenState();
}

class _AnalyticsScreenState extends State<AnalyticsScreen> {
  List<Case> _cases = [];
  bool _isLoading = true;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    if (widget.initialCases != null) {
      _cases = widget.initialCases!;
      _isLoading = false;
    }
    _loadAnalytics();
  }

  Future<void> _loadAnalytics() async {
    setState(() => _isLoading = true);
    try {
      final list = await widget.gatewayClient.listCases(limit: 200);
      if (mounted) {
        setState(() {
          _cases = list;
          _isLoading = false;
          _errorMessage = null;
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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.canvas,
      body: _isLoading
          ? const Center(child: CircularProgressIndicator(color: AppColors.textPrimary))
          : _errorMessage != null
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'Failed to load analytics: $_errorMessage',
                        style: AppTypography.mono(color: AppColors.crimson),
                      ),
                      const SizedBox(height: 12),
                      OutlinedButton(
                        onPressed: _loadAnalytics,
                        style: OutlinedButton.styleFrom(
                          side: const BorderSide(color: AppColors.border),
                        ),
                        child: Text('Retry', style: AppTypography.mono(fontSize: 12)),
                      ),
                    ],
                  ),
                )
              : _buildContent(),
    );
  }

  Widget _buildContent() {
    final totalCases = _cases.length;

    if (totalCases == 0) {
      return Padding(
        padding: const EdgeInsets.all(32),
        child: Center(
          child: Container(
            padding: const EdgeInsets.all(40),
            constraints: const Duration(milliseconds: 500) == Duration.zero ? null : const BoxConstraints(maxWidth: 520),
            decoration: BoxDecoration(
              color: AppColors.card,
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: AppColors.border),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.analytics_outlined, size: 40, color: AppColors.textTertiary),
                const SizedBox(height: 16),
                Text(
                  'NO UNDERWRITING DOSSIERS YET',
                  style: AppTypography.mono(fontSize: 14, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 8),
                Text(
                  'Create loan application cases and upload borrower evidence in the Cases Queue to view portfolio risk and fraud intelligence.',
                  textAlign: TextAlign.center,
                  style: AppTypography.sans(fontSize: 13, color: AppColors.textSecondary),
                ),
                const SizedBox(height: 20),
                ElevatedButton.icon(
                  onPressed: _loadAnalytics,
                  icon: const Icon(Icons.refresh, size: 16),
                  label: Text('Check for Cases', style: AppTypography.mono(fontSize: 12, color: Colors.white)),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.textPrimary,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    // Calculations from live cases
    double totalRequestedVolume = 0.0;
    double approvedExposure = 0.0;
    double fraudBlockedValue = 0.0;
    double totalRiskScores = 0.0;
    int scoredCasesCount = 0;

    int allowCount = 0;
    int flagCount = 0;
    int blockCount = 0;
    int pendingCount = 0;

    int mathBreakCount = 0;
    int fontOutlierCount = 0;
    int producerFlagCount = 0;
    int livenessSpoofCount = 0;

    for (final c in _cases) {
      totalRequestedVolume += c.requestedAmount;

      if (c.finalDecision == LenderDecision.approve) {
        approvedExposure += c.requestedAmount;
      }
      if (c.verdict == RiskVerdict.block || c.finalDecision == LenderDecision.reject) {
        fraudBlockedValue += c.requestedAmount;
      }

      if (c.compositeScore != null) {
        totalRiskScores += c.compositeScore!;
        scoredCasesCount++;
      } else if (c.pdfReport != null) {
        totalRiskScores += c.pdfReport!.riskScore;
        scoredCasesCount++;
      }

      switch (c.verdict) {
        case RiskVerdict.allow:
          allowCount++;
          break;
        case RiskVerdict.flag:
          flagCount++;
          break;
        case RiskVerdict.block:
          blockCount++;
          break;
        case null:
          pendingCount++;
          break;
      }

      if (c.pdfReport != null) {
        if (!c.pdfReport!.mathAuditPassed) mathBreakCount++;
        if (c.pdfReport!.fontOutliers.isNotEmpty) fontOutlierCount++;
        if (!c.pdfReport!.producerCheckPassed) producerFlagCount++;
      }

      if (c.livenessReport != null && !c.livenessReport!.passed) {
        livenessSpoofCount++;
      }
    }

    final avgRiskScore = scoredCasesCount > 0 ? (totalRiskScores / scoredCasesCount) : 0.0;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'PORTFOLIO FRAUD INTELLIGENCE',
                      style: AppTypography.mono(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.5,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Live forensic metrics, portfolio exposure, and automated firewall verdicts.',
                      style: AppTypography.sans(fontSize: 13, color: AppColors.textSecondary),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 16),
              OutlinedButton.icon(
                onPressed: _loadAnalytics,
                icon: const Icon(Icons.refresh, size: 15, color: AppColors.textPrimary),
                label: Text('Refresh', style: AppTypography.mono(fontSize: 12, fontWeight: FontWeight.w600)),
                style: OutlinedButton.styleFrom(
                  side: const BorderSide(color: AppColors.border),
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
                ),
              ),
            ],
          ),
          const SizedBox(height: 24),

          // 4 Portfolio Risk Cards
          LayoutBuilder(
            builder: (context, constraints) {
              final isWide = constraints.maxWidth > 900;
              final cardWidth = isWide ? (constraints.maxWidth - 36) / 4 : (constraints.maxWidth - 12) / 2;

              final cards = [
                _buildMetricCard(
                  'TOTAL REQUESTED VOLUME',
                  Formatters.inr(totalRequestedVolume),
                  'Across $totalCases active loan dossiers',
                  AppColors.textPrimary,
                ),
                _buildMetricCard(
                  'APPROVED EXPOSURE',
                  Formatters.inr(approvedExposure),
                  'Verified income & authentic biometrics',
                  AppColors.emerald,
                ),
                _buildMetricCard(
                  'FRAUD PREVENTED (BLOCKED)',
                  Formatters.inr(fraudBlockedValue),
                  'Hard math breaks & forgery blocks',
                  AppColors.crimson,
                ),
                _buildMetricCard(
                  'AVERAGE RISK SCORE',
                  '${avgRiskScore.toStringAsFixed(1)} / 100',
                  scoredCasesCount > 0 ? 'Evaluated across $scoredCasesCount cases' : 'No scored cases yet',
                  avgRiskScore >= 50 ? AppColors.crimson : AppColors.textPrimary,
                ),
              ];

              return Wrap(
                spacing: 12,
                runSpacing: 12,
                children: cards.map((c) => SizedBox(width: cardWidth, child: c)).toList(),
              );
            },
          ),
          const SizedBox(height: 28),

          // Verdict Distribution Bar Card
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: AppColors.card,
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: AppColors.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'VERDICT COMPOSITION',
                      style: AppTypography.mono(fontSize: 12, fontWeight: FontWeight.w700, letterSpacing: 0.5),
                    ),
                    Text(
                      '$totalCases TOTAL CASES',
                      style: AppTypography.mono(fontSize: 11, color: AppColors.textSecondary),
                    ),
                  ],
                ),
                const SizedBox(height: 16),

                // Horizontal proportional bar
                ClipRRect(
                  borderRadius: BorderRadius.circular(3),
                  child: SizedBox(
                    height: 14,
                    child: Row(
                      children: [
                        if (allowCount > 0)
                          Expanded(
                            flex: allowCount,
                            child: Container(color: AppColors.emerald),
                          ),
                        if (flagCount > 0)
                          Expanded(
                            flex: flagCount,
                            child: Container(color: AppColors.amber),
                          ),
                        if (blockCount > 0)
                          Expanded(
                            flex: blockCount,
                            child: Container(color: AppColors.crimson),
                          ),
                        if (pendingCount > 0)
                          Expanded(
                            flex: pendingCount,
                            child: Container(color: const Color(0xFFD4D4D8)),
                          ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 16),

                // Legend
                Wrap(
                  spacing: 24,
                  runSpacing: 8,
                  children: [
                    _buildLegendItem('ALLOW (Verified)', allowCount, totalCases, AppColors.emerald),
                    _buildLegendItem('FLAG (Review)', flagCount, totalCases, AppColors.amber),
                    _buildLegendItem('BLOCK (Fraud)', blockCount, totalCases, AppColors.crimson),
                    _buildLegendItem('PENDING', pendingCount, totalCases, const Color(0xFF71717A)),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 28),

          // Fraud Signal Breakdown Table
          Container(
            decoration: BoxDecoration(
              color: AppColors.card,
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: AppColors.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.all(20),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'FRAUD SIGNAL BREAKDOWN',
                        style: AppTypography.mono(fontSize: 12, fontWeight: FontWeight.w700, letterSpacing: 0.5),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                        decoration: BoxDecoration(
                          color: AppColors.canvas,
                          borderRadius: BorderRadius.circular(3),
                          border: Border.all(color: AppColors.border),
                        ),
                        child: Text(
                          'AUTOMATED FIREWALL RULES',
                          style: AppTypography.mono(fontSize: 10, color: AppColors.textSecondary),
                        ),
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1, color: AppColors.border),
                _buildSignalRow(
                  'Running-Balance Arithmetic Mismatch',
                  'Row-by-row state machine detected debit/credit sum discrepancy',
                  mathBreakCount,
                  totalCases,
                  'CRITICAL / HARD BLOCK',
                  AppColors.crimson,
                ),
                const Divider(height: 1, color: AppColors.borderLight),
                _buildSignalRow(
                  'Font Outlier / Overlay Forgery',
                  'Mismatched font family or size detected on numerical transaction amounts',
                  fontOutlierCount,
                  totalCases,
                  'HIGH RISK',
                  AppColors.crimson,
                ),
                const Divider(height: 1, color: AppColors.borderLight),
                _buildSignalRow(
                  'Disallowed PDF Producer / Editor',
                  'Document metadata points to desktop/online PDF manipulation tool',
                  producerFlagCount,
                  totalCases,
                  'EVIDENCE OF EDIT',
                  AppColors.amber,
                ),
                const Divider(height: 1, color: AppColors.borderLight),
                _buildSignalRow(
                  'Active Liveness Spoof / Static Replay',
                  'Reflection confidence fell below threshold or identical frames detected',
                  livenessSpoofCount,
                  totalCases,
                  'BIOMETRIC SPOOF',
                  AppColors.crimson,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMetricCard(String title, String value, String subtitle, Color valueColor) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: AppTypography.mono(fontSize: 11, fontWeight: FontWeight.w600, color: AppColors.textSecondary),
          ),
          const SizedBox(height: 10),
          Text(
            value,
            style: AppTypography.mono(
              fontSize: 22,
              fontWeight: FontWeight.w800,
              color: valueColor,
              letterSpacing: -0.5,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            subtitle,
            style: AppTypography.sans(fontSize: 12, color: AppColors.textTertiary),
          ),
        ],
      ),
    );
  }

  Widget _buildLegendItem(String label, int count, int total, Color color) {
    final pct = total > 0 ? (count / total * 100).toStringAsFixed(1) : '0.0';
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(2)),
        ),
        const SizedBox(width: 8),
        Text(
          '$label: $count ($pct%)',
          style: AppTypography.mono(fontSize: 12, color: AppColors.textSecondary),
        ),
      ],
    );
  }

  Widget _buildSignalRow(
    String name,
    String desc,
    int count,
    int total,
    String severity,
    Color severityColor,
  ) {
    final pct = total > 0 ? (count / total * 100).toStringAsFixed(1) : '0.0';

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
      child: Row(
        children: [
          Expanded(
            flex: 4,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  style: AppTypography.mono(fontSize: 13, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 3),
                Text(
                  desc,
                  style: AppTypography.sans(fontSize: 12, color: AppColors.textSecondary),
                ),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              color: severityColor.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(4),
              border: Border.all(color: severityColor.withValues(alpha: 0.3)),
            ),
            child: Text(
              severity,
              style: AppTypography.mono(fontSize: 10, fontWeight: FontWeight.w700, color: severityColor),
            ),
          ),
          const SizedBox(width: 24),
          SizedBox(
            width: 100,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  '$count Cases',
                  style: AppTypography.mono(fontSize: 13, fontWeight: FontWeight.w700),
                ),
                Text(
                  '$pct% of total',
                  style: AppTypography.mono(fontSize: 11, color: AppColors.textSecondary),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
