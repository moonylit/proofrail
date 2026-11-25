import 'dart:async';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';
import '../config/api_config.dart';
import '../models/case_models.dart';
import '../services/gateway_client.dart';
import '../services/url_opener.dart';
import '../theme/app_theme.dart';
import '../widgets/badges.dart';
import '../widgets/balance_audit_table.dart';
import '../widgets/id_card_section.dart';
import '../widgets/liveness_card.dart';
import '../widgets/pdf_xray_viewer.dart';
import '../widgets/trust_token_card.dart';

class CaseDetailScreen extends StatefulWidget {
  final String caseId;
  final Case? initialCase;
  final GatewayClient gatewayClient;

  const CaseDetailScreen({
    super.key,
    required this.caseId,
    this.initialCase,
    required this.gatewayClient,
  });

  @override
  State<CaseDetailScreen> createState() => _CaseDetailScreenState();
}

class _CaseDetailScreenState extends State<CaseDetailScreen> {
  Case? _case;
  bool _isLoading = true;
  String? _errorMessage;
  bool _isActionRunning = false;
  StreamSubscription<WebSocketMessage>? _wsSub;

  @override
  void initState() {
    super.initState();
    _case = widget.initialCase;
    _fetchCase();
    _subscribeWs();
  }

  @override
  void dispose() {
    _wsSub?.cancel();
    super.dispose();
  }

  void _subscribeWs() {
    _wsSub = widget.gatewayClient.subscribeCase(widget.caseId).listen((msg) {
      if (!mounted) return;
      if (msg.caseId == widget.caseId) {
        _fetchCase(showLoading: false);
      }
    });
  }

  Future<void> _fetchCase({bool showLoading = true}) async {
    if (showLoading && _case == null) {
      setState(() => _isLoading = true);
    }
    try {
      final c = await widget.gatewayClient.getCaseDetail(widget.caseId);
      if (mounted) {
        setState(() {
          _case = c;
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

  Future<void> _makeDecision(LenderDecision decision) async {
    final isApprove = decision == LenderDecision.approve;
    final notes = isApprove
        ? 'Underwriter verified financial statement, identity privacy, and live biometrics.'
        : 'Underwriter rejected due to detected fraud or document discrepancy.';

    setState(() => _isActionRunning = true);
    try {
      final updated = await widget.gatewayClient.submitDecision(
        widget.caseId,
        decision,
        reason: notes,
      );
      if (mounted) {
        setState(() {
          _case = updated;
          _isActionRunning = false;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Decision recorded: ${isApprove ? "APPROVED" : "REJECTED"}',
              style: AppTypography.mono(fontSize: 12, color: Colors.white),
            ),
            duration: const Duration(seconds: 2),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isActionRunning = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Failed to submit decision: $e',
              style: AppTypography.mono(fontSize: 12, color: Colors.white),
            ),
            backgroundColor: AppColors.crimson,
          ),
        );
      }
    }
  }

  void _openBorrowerPortal() {
    if (_case == null) return;
    final gwUrl = ApiConfig.instance.gatewayBaseUrl;
    final portalUrl = '$gwUrl/#/verify/${_case!.id}';
    openNewTab(portalUrl);
  }

  void _showQrModal() {
    if (_case == null) return;
    final lanUrl = ApiConfig.instance.lanUrl ?? _case!.qrPayload.lanUrl;
    final gwUrl = lanUrl ?? ApiConfig.instance.gatewayBaseUrl;
    final verifyUrl = _case!.qrPayload.qrUrl ?? '$gwUrl/#/verify/${_case!.id}';

    showDialog(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: AppColors.card,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(8),
          side: const BorderSide(color: AppColors.border),
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'BORROWER VERIFICATION QR',
                      style: AppTypography.mono(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close, size: 16),
                      onPressed: () => Navigator.of(ctx).pop(),
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(4),
                    border: Border.all(color: AppColors.border),
                  ),
                  child: QrImageView(
                    data: verifyUrl,
                    size: 210,
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  'Scan with a phone camera on the same Wi-Fi or open the link below to submit borrower documents.',
                  textAlign: TextAlign.center,
                  style: AppTypography.sans(
                    fontSize: 12,
                    color: AppColors.textSecondary,
                  ),
                ),
                const SizedBox(height: 8),
                SelectableText(
                  verifyUrl,
                  textAlign: TextAlign.center,
                  style: AppTypography.mono(
                    fontSize: 11,
                    color: AppColors.textTertiary,
                  ),
                ),
                const SizedBox(height: 14),
                OutlinedButton.icon(
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: verifyUrl));
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          'Borrower link copied to clipboard',
                          style: AppTypography.mono(
                              fontSize: 11, color: Colors.white),
                        ),
                        duration: const Duration(seconds: 2),
                      ),
                    );
                  },
                  icon: const Icon(Icons.copy, size: 13),
                  label: Text('Copy Link',
                      style: AppTypography.mono(fontSize: 11)),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.textPrimary,
                    side: const BorderSide(color: AppColors.border),
                    padding: const EdgeInsets.symmetric(
                        horizontal: 12, vertical: 8),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.canvas,
      body: SafeArea(
        child: Column(
          children: [
            _buildTopCommandBar(),
            const Divider(height: 1, color: AppColors.border),
            if (_case != null) _buildAlertBanners(_case!),
            Expanded(
              child: _isLoading && _case == null
                  ? const Center(
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: AppColors.textPrimary,
                      ),
                    )
                  : _errorMessage != null && _case == null
                      ? _buildErrorView()
                      : _buildWorkspace(),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTopCommandBar() {
    final c = _case;
    return Container(
      color: AppColors.card,
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              OutlinedButton(
                onPressed: () => Navigator.of(context).pop(),
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.textPrimary,
                  side: const BorderSide(color: AppColors.border),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(4)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.arrow_back, size: 14),
                    const SizedBox(width: 6),
                    Text('Cases', style: AppTypography.mono(fontSize: 11)),
                  ],
                ),
              ),
              const SizedBox(width: 14),
              if (c == null)
                Text('Loading case...', style: AppTypography.mono(fontSize: 12))
              else
                Expanded(
                  child: Wrap(
                    spacing: 12,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        c.borrowerName,
                        style: AppTypography.sans(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      VerdictBadge(verdict: c.verdict),
                      if (c.finalDecision != null)
                        DecisionBadge(decision: c.finalDecision),
                      Text(
                        'CASE: ${Formatters.truncateHash(c.id, head: 8, tail: 6)}',
                        style: AppTypography.mono(
                          fontSize: 11,
                          color: AppColors.textSecondary,
                        ),
                      ),
                      InkWell(
                        onTap: () {
                          Clipboard.setData(ClipboardData(text: c.id));
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(
                                'Case ID copied',
                                style: AppTypography.mono(
                                    fontSize: 11, color: Colors.white),
                              ),
                              duration: const Duration(seconds: 1),
                            ),
                          );
                        },
                        child: const Icon(Icons.copy,
                            size: 13, color: AppColors.textSecondary),
                      ),
                      Text(
                        'LOAN: ${Formatters.inr(c.requestedAmount)}',
                        style: AppTypography.mono(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      if (c.compositeScore != null)
                        Text(
                          'RISK: ${c.compositeScore!.toStringAsFixed(0)}/100',
                          style: AppTypography.mono(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: (c.compositeScore ?? 0) > 50
                                ? AppColors.crimson
                                : AppColors.emerald,
                          ),
                        ),
                    ],
                  ),
                ),
              IconButton(
                icon: const Icon(Icons.refresh, size: 16),
                tooltip: 'Refresh Case',
                onPressed: () => _fetchCase(),
                splashRadius: 16,
              ),
            ],
          ),
          if (c != null) ...[
            const SizedBox(height: 10),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  OutlinedButton.icon(
                    onPressed: _showQrModal,
                    icon: const Icon(Icons.qr_code, size: 14),
                    label: Text(
                      'Borrower QR',
                      style: AppTypography.mono(
                          fontSize: 11, fontWeight: FontWeight.w600),
                    ),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.textPrimary,
                      side: const BorderSide(color: AppColors.border),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 8),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(4)),
                    ),
                  ),
                  const SizedBox(width: 8),
                  ElevatedButton.icon(
                    onPressed: _openBorrowerPortal,
                    icon: const Icon(Icons.open_in_new,
                        size: 14, color: Colors.white),
                    label: Text(
                      'Open Borrower Portal',
                      style: AppTypography.mono(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: Colors.white,
                      ),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.textPrimary,
                      foregroundColor: Colors.white,
                      elevation: 0,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 8),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(4)),
                    ),
                  ),
                  const SizedBox(width: 12),
                  ElevatedButton(
                    onPressed: (_isActionRunning || c.finalDecision != null)
                        ? null
                        : () => _makeDecision(LenderDecision.approve),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.emerald,
                      foregroundColor: Colors.white,
                      disabledBackgroundColor: AppColors.border,
                      elevation: 0,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 8),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(4)),
                    ),
                    child: Text(
                      'Approve',
                      style: AppTypography.mono(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  ElevatedButton(
                    onPressed: (_isActionRunning || c.finalDecision != null)
                        ? null
                        : () => _makeDecision(LenderDecision.reject),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.crimson,
                      foregroundColor: Colors.white,
                      disabledBackgroundColor: AppColors.border,
                      elevation: 0,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 8),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(4)),
                    ),
                    child: Text(
                      'Reject',
                      style: AppTypography.mono(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildAlertBanners(Case c) {
    final rep = c.pdfReport;
    final idRep = c.idReport;
    final cons = c.crossDocConsistency ?? rep?.crossDocConsistency;

    final isRepeatFraud =
        (rep?.repeatSubmission == true) || (idRep?.repeatSubmission == true);
    final matchedCases =
        (rep?.matchedCaseIds ?? idRep?.matchedCaseIds ?? []).join(', ');

    final hasIdentityIssue = cons != null &&
        (cons.status == 'MISMATCH' || cons.status == 'PARTIAL_MISMATCH');

    if (!isRepeatFraud && !hasIdentityIssue) {
      return const SizedBox.shrink();
    }

    return Container(
      width: double.infinity,
      color: AppColors.canvas,
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
      child: Column(
        children: [
          if (isRepeatFraud)
            Container(
              margin: const EdgeInsets.only(bottom: 6),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              decoration: BoxDecoration(
                color: AppColors.crimsonLight,
                borderRadius: BorderRadius.circular(4),
                border:
                    Border.all(color: AppColors.crimson.withValues(alpha: 0.4)),
              ),
              child: Row(
                children: [
                  const Icon(Icons.warning_amber_rounded,
                      size: 16, color: AppColors.crimson),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'DUPLICATE DOCUMENT ALERT: This file was already submitted in another case (${matchedCases.isEmpty ? "prior case" : matchedCases}).',
                      style: AppTypography.mono(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: AppColors.crimson,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          if (hasIdentityIssue)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              decoration: BoxDecoration(
                color: cons.status == 'MISMATCH'
                    ? AppColors.crimsonLight
                    : AppColors.amberLight,
                borderRadius: BorderRadius.circular(4),
                border: Border.all(
                  color: cons.status == 'MISMATCH'
                      ? AppColors.crimson.withValues(alpha: 0.4)
                      : AppColors.amber.withValues(alpha: 0.4),
                ),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.person_search_outlined,
                    size: 16,
                    color: cons.status == 'MISMATCH'
                        ? AppColors.crimson
                        : AppColors.amber,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'NAME MISMATCH: ${cons.reasons.join('; ')} (${cons.comparedSources.join(' vs ')})',
                      style: AppTypography.mono(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: cons.status == 'MISMATCH'
                            ? AppColors.crimson
                            : AppColors.textPrimary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildWorkspace() {
    final c = _case!;

    return DefaultTabController(
      length: 4,
      child: Column(
        children: [
          _buildVerdictAndChecklistCard(c),
          const SizedBox(height: 4),
          Container(
            color: AppColors.card,
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: TabBar(
              isScrollable: true,
              tabAlignment: TabAlignment.start,
              indicatorColor: AppColors.textPrimary,
              indicatorWeight: 2,
              labelColor: AppColors.textPrimary,
              unselectedLabelColor: AppColors.textSecondary,
              labelStyle:
                  AppTypography.mono(fontSize: 11, fontWeight: FontWeight.w700),
              unselectedLabelStyle:
                  AppTypography.mono(fontSize: 11, fontWeight: FontWeight.w500),
              tabs: const [
                Tab(text: 'Bank Statement & Math'),
                Tab(text: 'ID Card & Privacy'),
                Tab(text: 'Face Liveness'),
                Tab(text: 'Trust Certificate'),
              ],
            ),
          ),
          const Divider(height: 1, color: AppColors.border),
          Expanded(
            child: TabBarView(
              children: [
                _buildTabStatementAndMath(c),
                _buildTabIdAndPrivacy(c),
                _buildTabFaceLiveness(c),
                _buildTabTrustCertificate(c),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildVerdictAndChecklistCard(Case c) {
    Color bg = AppColors.card;
    Color border = AppColors.border;
    Color textCol = AppColors.textPrimary;
    String title = 'Waiting for Borrower';
    String subtitle =
        'Share the Borrower QR or open the Borrower Portal to collect bank statement, ID card, and face liveness.';

    if (c.verdict != null) {
      switch (c.verdict!) {
        case RiskVerdict.allow:
          bg = AppColors.emerald.withValues(alpha: 0.08);
          border = AppColors.emerald;
          textCol = AppColors.emerald;
          title = 'Ready to Approve';
          subtitle =
              'All automated bank statement, ID privacy, and face liveness checks passed.';
          break;
        case RiskVerdict.flag:
          bg = AppColors.amber.withValues(alpha: 0.08);
          border = AppColors.amber;
          textCol = AppColors.amber;
          title = 'Needs Review';
          subtitle =
              'Minor anomalies detected. Inspect the highlighted tabs below before deciding.';
          break;
        case RiskVerdict.block:
          bg = AppColors.crimson.withValues(alpha: 0.08);
          border = AppColors.crimson;
          textCol = AppColors.crimson;
          title = 'Fraud Detected';
          subtitle =
              'Document tampering, math mismatch, identity mismatch, or spoofing detected.';
          break;
      }
    }

    final reasons = <String>[];
    if (c.crossDocConsistency != null &&
        c.crossDocConsistency!.reasons.isNotEmpty) {
      reasons.addAll(c.crossDocConsistency!.reasons);
    }
    if (c.pdfReport != null &&
        c.pdfReport!.reasons != null &&
        c.pdfReport!.reasons!.isNotEmpty) {
      reasons.addAll(c.pdfReport!.reasons!);
    }
    if (c.idReport != null &&
        c.idReport!.reasons != null &&
        c.idReport!.reasons!.isNotEmpty) {
      reasons.addAll(c.idReport!.reasons!);
    }
    if (c.scoreBreakdown.isNotEmpty) {
      for (final s in c.scoreBreakdown) {
        if (s.points > 0) {
          reasons.add('${s.detail} (+${s.points.toStringAsFixed(0)} risk)');
        }
      }
    }
    if (reasons.isEmpty && c.verdict == RiskVerdict.allow) {
      reasons.add('Bank statement balance math verified with 0 errors');
      reasons.add('Sensitive ID numbers masked under DPDP rules');
      reasons.add('3-color flash selfie confirmed live human presence');
    }

    final topReasons = reasons.take(3).toList();

    // 3-step live status labels
    final pdfStatus = _getPdfStatus(c.pdfReport);
    final idStatus = _getIdStatus(c.idReport);
    final livenessStatus = _getLivenessStatus(c.livenessReport);

    return Container(
      margin: const EdgeInsets.fromLTRB(20, 10, 20, 6),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: bg,
        border: Border.all(color: border),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 10,
                height: 10,
                decoration:
                    BoxDecoration(shape: BoxShape.circle, color: textCol),
              ),
              const SizedBox(width: 8),
              Text(
                title.toUpperCase(),
                style: AppTypography.mono(
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                  color: textCol,
                ),
              ),
              const SizedBox(width: 12),
              if (c.compositeScore != null)
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(
                    color: AppColors.card,
                    borderRadius: BorderRadius.circular(4),
                    border: Border.all(color: AppColors.border),
                  ),
                  child: Text(
                    'Risk Score: ${c.compositeScore!.toStringAsFixed(0)}/100',
                    style: AppTypography.mono(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: (c.compositeScore ?? 0) > 50
                          ? AppColors.crimson
                          : AppColors.emerald,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            subtitle,
            style:
                AppTypography.sans(fontSize: 12, color: AppColors.textSecondary),
          ),
          if (topReasons.isNotEmpty) ...[
            const SizedBox(height: 8),
            ...topReasons.map(
              (r) => Padding(
                padding: const EdgeInsets.only(bottom: 2),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('- ',
                        style: AppTypography.mono(fontSize: 11, color: textCol)),
                    Expanded(
                      child: Text(
                        r,
                        style: AppTypography.mono(
                            fontSize: 11, color: AppColors.textPrimary),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
          const SizedBox(height: 12),
          // 3-item status strip (no upload controls!)
          LayoutBuilder(
            builder: (ctx, constraints) {
              final isWide = constraints.maxWidth > 640;
              final items = [
                _statusStripItem('1. Bank Statement', pdfStatus.$1, pdfStatus.$2),
                _statusStripItem('2. ID Document', idStatus.$1, idStatus.$2),
                _statusStripItem(
                    '3. Face Liveness', livenessStatus.$1, livenessStatus.$2),
              ];
              if (isWide) {
                return Row(
                  children: [
                    Expanded(child: items[0]),
                    const SizedBox(width: 8),
                    Expanded(child: items[1]),
                    const SizedBox(width: 8),
                    Expanded(child: items[2]),
                  ],
                );
              }
              return Column(
                children: [
                  items[0],
                  const SizedBox(height: 6),
                  items[1],
                  const SizedBox(height: 6),
                  items[2],
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  (String, Color) _getPdfStatus(ForensicPdfReport? rep) {
    if (rep == null) return ('Waiting', AppColors.textSecondary);
    if (rep.tamperingDetected ||
        !rep.mathAuditPassed ||
        rep.cashflowAnalysis?.verdict == 'CIRCULAR_FRAUD') {
      return ('Failed', AppColors.crimson);
    }
    if (!rep.producerCheckPassed ||
        rep.whiteoutDetected == true ||
        rep.incrementalEditsDetected == true ||
        rep.cashflowAnalysis?.verdict == 'SUSPICIOUS') {
      return ('Flagged', AppColors.amber);
    }
    return ('Passed', AppColors.emerald);
  }

  (String, Color) _getIdStatus(IdMaskingReport? rep) {
    if (rep == null) return ('Waiting', AppColors.textSecondary);
    final v = (rep.verdict ?? 'AUTHENTIC').toUpperCase();
    if (v == 'TAMPERED') return ('Failed', AppColors.crimson);
    if (v == 'SUSPICIOUS' || !rep.dpdpCompliant) {
      return ('Flagged', AppColors.amber);
    }
    return ('Passed', AppColors.emerald);
  }

  (String, Color) _getLivenessStatus(LivenessReport? rep) {
    if (rep == null) return ('Waiting', AppColors.textSecondary);
    if (!rep.passed) return ('Failed', AppColors.crimson);
    if ((rep.moireScore ?? 0) > 0.35) return ('Flagged', AppColors.amber);
    return ('Passed', AppColors.emerald);
  }

  Widget _statusStripItem(String label, String status, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(4),
        border: Border.all(
          color: status == 'Waiting'
              ? AppColors.border
              : color.withValues(alpha: 0.45),
        ),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: AppTypography.sans(
                fontSize: 12, fontWeight: FontWeight.w600),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(
              color: status == 'Waiting'
                  ? AppColors.canvas
                  : color.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(3),
            ),
            child: Text(
              status.toUpperCase(),
              style: AppTypography.mono(
                fontSize: 10,
                fontWeight: FontWeight.w700,
                color: color,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTabStatementAndMath(Case c) {
    final rep = c.pdfReport;
    final rows = rep?.balanceRows ?? [];
    final cashflow = rep?.cashflowAnalysis;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildPdfFindingsCard(rep),
          const SizedBox(height: 16),
          PdfXrayViewer(report: rep),
          if (cashflow != null) ...[
            const SizedBox(height: 16),
            _buildCashflowCard(cashflow),
          ],
          const SizedBox(height: 16),
          BalanceAuditTable(
            rows: rows,
            mathAuditPassed: rep?.mathAuditPassed ?? true,
          ),
          if (rep != null) ...[
            const SizedBox(height: 16),
            _buildTechnicalDetailsTile(rep),
          ],
        ],
      ),
    );
  }

  Widget _buildPdfFindingsCard(ForensicPdfReport? rep) {
    if (rep == null) {
      return Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: AppColors.card,
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: AppColors.border),
        ),
        child: Row(
          children: [
            const Icon(Icons.picture_as_pdf_outlined,
                size: 28, color: AppColors.textSecondary),
            const SizedBox(width: 14),
            Expanded(
              child: Text(
                'Waiting for borrower to upload their bank statement PDF.',
                style: AppTypography.sans(
                    fontSize: 13, color: AppColors.textSecondary),
              ),
            ),
          ],
        ),
      );
    }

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
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'STATEMENT FORENSIC SUMMARY',
                style: AppTypography.mono(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textSecondary,
                ),
              ),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: rep.tamperingDetected
                      ? AppColors.crimsonLight
                      : AppColors.emeraldLight,
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text(
                  rep.tamperingDetected
                      ? 'TAMPERING DETECTED'
                      : 'AUTHENTIC DOCUMENT',
                  style: AppTypography.mono(
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    color: rep.tamperingDetected
                        ? AppColors.crimson
                        : AppColors.emerald,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 24,
            runSpacing: 10,
            children: [
              _summaryItem('FILE NAME', rep.fileName),
              _summaryItem('ACCOUNT HOLDER',
                  rep.accountHolderName ?? 'Not extracted'),
              _summaryItem(
                  'EDITING SOFTWARE',
                  rep.pdfProducer.isEmpty
                      ? 'Standard Bank System'
                      : rep.pdfProducer),
              _summaryItem(
                  'BALANCE MATH',
                  rep.mathAuditPassed
                      ? 'Passed (0 errors)'
                      : 'Failed (discrepancy found)'),
              _summaryItem(
                  'EDITED FONTS', '${rep.fontOutliers.length} outliers'),
              if (rep.whiteoutDetected != null)
                _summaryItem(
                    'HIDDEN WHITEOUT',
                    rep.whiteoutDetected == true
                        ? 'Flagged (whiteout layer)'
                        : 'Clear'),
              if (rep.incrementalEditsDetected != null)
                _summaryItem(
                    'DOCUMENT REVISIONS',
                    rep.incrementalEditsDetected == true
                        ? '${rep.eofCount ?? 2} edits detected'
                        : 'Single original export'),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildTechnicalDetailsTile(ForensicPdfReport rep) {
    final meta = rep.rawMetadata ?? {};
    return Material(
      color: AppColors.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(6),
        side: const BorderSide(color: AppColors.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          tilePadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          title: Text(
            'Technical Details',
            style: AppTypography.mono(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: AppColors.textPrimary,
            ),
          ),
          subtitle: Text(
            '${rep.pageCount ?? 1} page(s) • ${rep.parsedRowCount ?? rep.balanceRows.length} rows • ${rep.fontsDetected.length} embedded font(s)',
            style:
                AppTypography.sans(fontSize: 11, color: AppColors.textSecondary),
          ),
          children: [
            const Divider(height: 1, color: AppColors.border),
            const SizedBox(height: 12),
            Wrap(
              spacing: 24,
              runSpacing: 8,
              children: [
                _summaryItem(
                    'CREATOR TOOL',
                    (meta['creator'] as String?)?.isNotEmpty == true
                        ? meta['creator'] as String
                        : 'Not specified'),
                _summaryItem(
                    'PDF PRODUCER',
                    (meta['producer'] as String?)?.isNotEmpty == true
                        ? meta['producer'] as String
                        : (rep.pdfProducer.isNotEmpty
                            ? rep.pdfProducer
                            : 'Not specified')),
                _summaryItem(
                    'CREATION DATE',
                    (meta['creationDate'] as String?)?.isNotEmpty == true
                        ? meta['creationDate'] as String
                        : 'Unknown'),
                _summaryItem('EOF MARKERS', '${rep.eofCount ?? 1} found'),
                _summaryItem('SHA-256', Formatters.truncateHash(rep.sha256)),
              ],
            ),
            if (rep.fontsDetected.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text(
                'EMBEDDED FONTS',
                style: AppTypography.mono(
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textSecondary,
                ),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: rep.fontsDetected.map((f) {
                  return Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: AppColors.canvas,
                      borderRadius: BorderRadius.circular(4),
                      border: Border.all(color: AppColors.border),
                    ),
                    child: Text(
                      '${f.font} (${f.count} glyphs)',
                      style: AppTypography.mono(
                          fontSize: 10, color: AppColors.textPrimary),
                    ),
                  );
                }).toList(),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildCashflowCard(CashflowAnalysis cf) {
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
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'CIRCULAR CASHFLOW CHECK',
                style: AppTypography.mono(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textSecondary,
                ),
              ),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: cf.verdict == 'ALLOW' || cf.verdict == 'LOW_RISK'
                      ? AppColors.emeraldLight
                      : AppColors.crimsonLight,
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text(
                  cf.verdict,
                  style: AppTypography.mono(
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    color: cf.verdict == 'ALLOW' || cf.verdict == 'LOW_RISK'
                        ? AppColors.emerald
                        : AppColors.crimson,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 24,
            runSpacing: 10,
            children: [
              _summaryItem('TOTAL INFLOW', Formatters.inr(cf.totalInflow)),
              _summaryItem('TOTAL OUTFLOW', Formatters.inr(cf.totalOutflow)),
              _summaryItem(
                  'ROUND-TRIP VOLUME', Formatters.inr(cf.roundTripVolume)),
              _summaryItem('WINDOW DRESSING',
                  cf.windowDressingDetected ? 'Flagged' : 'Clear'),
            ],
          ),
          if (cf.circularTransfers.isNotEmpty) ...[
            const SizedBox(height: 12),
            ...cf.circularTransfers.map((tx) {
              return Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text(
                  '${tx.counterparty}: +${Formatters.inr(tx.creditAmount)} (${tx.creditDate}) -> -${Formatters.inr(tx.debitAmount)} (${tx.debitDate}) — ${tx.note}',
                  style: AppTypography.mono(
                      fontSize: 11, color: AppColors.crimson),
                ),
              );
            }),
          ],
        ],
      ),
    );
  }

  Widget _buildTabIdAndPrivacy(Case c) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: IdCardSection(
        report: c.idReport,
        caseId: c.id,
      ),
    );
  }

  Widget _buildTabFaceLiveness(Case c) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: LivenessCard(
        report: c.livenessReport,
        fallbackChallenge: c.qrPayload.flashChallenge,
      ),
    );
  }

  Widget _buildTabTrustCertificate(Case c) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: TrustTokenCard(
        trustToken: c.trustToken,
        gatewayClient: widget.gatewayClient,
      ),
    );
  }

  Widget _summaryItem(String label, String value) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: AppTypography.mono(
            fontSize: 10,
            color: AppColors.textTertiary,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          style: AppTypography.mono(
            fontSize: 11,
            fontWeight: FontWeight.w700,
            color: AppColors.textPrimary,
          ),
        ),
      ],
    );
  }

  Widget _buildErrorView() {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.error_outline, size: 36, color: AppColors.crimson),
          const SizedBox(height: 12),
          Text(
            _errorMessage ?? 'Failed to load case.',
            style: AppTypography.mono(fontSize: 12, color: AppColors.crimson),
          ),
          const SizedBox(height: 16),
          ElevatedButton(
            onPressed: () => _fetchCase(),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.textPrimary,
              foregroundColor: Colors.white,
            ),
            child: Text(
              'Retry',
              style: AppTypography.mono(fontSize: 12, color: Colors.white),
            ),
          ),
        ],
      ),
    );
  }
}
