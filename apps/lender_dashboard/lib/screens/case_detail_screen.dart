import 'dart:async';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';
import '../models/case_models.dart';
import '../services/gateway_client.dart';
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
      _handleWsMessage(msg);
    });
  }

  void _handleWsMessage(WebSocketMessage msg) {
    if (msg.caseId != widget.caseId) return;

    // Refresh full case state from server to get consistent synchronized aggregate
    _fetchCase(showLoading: false);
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

  Future<void> _runSample(String mode) async {
    setState(() => _isActionRunning = true);
    try {
      final updated = await widget.gatewayClient.loadSample(widget.caseId, mode);
      if (mounted) {
        setState(() {
          _case = updated;
          _isActionRunning = false;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              '${mode.toUpperCase()} sample document evaluated',
              style: AppTypography.mono(fontSize: 12),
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
              'Sample execution failed: $e',
              style: AppTypography.mono(fontSize: 12),
            ),
            backgroundColor: AppColors.crimson,
          ),
        );
      }
    }
  }

  Future<void> _makeDecision(LenderDecision decision) async {
    final isApprove = decision == LenderDecision.approve;
    final notes = isApprove
        ? 'Underwriter verified pristine financial and biometric proof.'
        : 'Underwriter rejected due to forensic discrepancy.';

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
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isActionRunning = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Failed to submit decision: $e',
              style: AppTypography.mono(fontSize: 12),
            ),
            backgroundColor: AppColors.crimson,
          ),
        );
      }
    }
  }

  void _showQrModal() {
    if (_case == null) return;
    showDialog(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: AppColors.card,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(8),
          side: const BorderSide(color: AppColors.border),
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 380),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'BORROWER QR HANDSHAKE',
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
                    data: _case!.qrPayload.toQrString(),
                    size: 200,
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  'Scan with borrower Android app to link session',
                  style: AppTypography.sans(
                    fontSize: 12,
                    color: AppColors.textSecondary,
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
            _buildTopBar(),
            const Divider(height: 1, color: AppColors.border),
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
                      : _buildDossier(),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTopBar() {
    final c = _case;
    return Container(
      color: AppColors.card,
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
      child: Row(
        children: [
          OutlinedButton(
            onPressed: () => Navigator.of(context).pop(),
            style: OutlinedButton.styleFrom(
              foregroundColor: AppColors.textPrimary,
              side: const BorderSide(color: AppColors.border),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.arrow_back, size: 14),
                const SizedBox(width: 6),
                Text('Queue', style: AppTypography.mono(fontSize: 11)),
              ],
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: c == null
                ? Text('Loading...', style: AppTypography.mono(fontSize: 13))
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        children: [
                          Text(
                            c.borrowerName,
                            style: AppTypography.sans(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(width: 8),
                          VerdictBadge(verdict: c.verdict),
                          const SizedBox(width: 8),
                          if (c.finalDecision != null)
                            DecisionBadge(decision: c.finalDecision),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Row(
                        children: [
                          Text(
                            'CASE: ${c.id}',
                            style: AppTypography.mono(
                              fontSize: 11,
                              color: AppColors.textSecondary,
                            ),
                          ),
                          const SizedBox(width: 8),
                          InkWell(
                            onTap: () {
                              Clipboard.setData(ClipboardData(text: c.id));
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(
                                    'Case ID copied to clipboard',
                                    style: AppTypography.mono(fontSize: 11),
                                  ),
                                  duration: const Duration(seconds: 1),
                                ),
                              );
                            },
                            child: const Icon(Icons.copy, size: 12, color: AppColors.textSecondary),
                          ),
                          const SizedBox(width: 14),
                          Text(
                            'LOAN: ${Formatters.inr(c.requestedAmount)}',
                            style: AppTypography.mono(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: AppColors.textPrimary,
                            ),
                          ),
                          if (c.compositeScore != null) ...[
                            const SizedBox(width: 14),
                            Text(
                              'RISK: ${c.compositeScore!.toStringAsFixed(1)}/100',
                              style: AppTypography.mono(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: (c.compositeScore ?? 0) > 50
                                    ? AppColors.crimson
                                    : AppColors.emerald,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ],
                  ),
          ),
          // Action Buttons
          if (c != null) ...[
            OutlinedButton(
              onPressed: _showQrModal,
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColors.textPrimary,
                side: const BorderSide(color: AppColors.border),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.qr_code, size: 14),
                  const SizedBox(width: 6),
                  Text('Show QR', style: AppTypography.mono(fontSize: 11)),
                ],
              ),
            ),
            const SizedBox(width: 8),
            IconButton(
              icon: const Icon(Icons.refresh, size: 16),
              tooltip: 'Refresh case details',
              onPressed: () => _fetchCase(),
              splashRadius: 18,
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildDossier() {
    final c = _case!;

    return LayoutBuilder(
      builder: (context, constraints) {
        final isWide = constraints.maxWidth > 950;

        return SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Underwriter Command Header Bar
              _buildCommandBar(c),
              const SizedBox(height: 16),

              if (isWide)
                // Two-column forensic layout
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Left column: PDF X-Ray + Balance Audit
                    Expanded(
                      flex: 6,
                      child: Column(
                        children: [
                          PdfXrayViewer(report: c.pdfReport),
                          const SizedBox(height: 16),
                          BalanceAuditTable(
                            rows: c.pdfReport?.balanceRows ?? [],
                            mathAuditPassed: c.pdfReport?.mathAuditPassed ?? true,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 16),
                    // Right column: Liveness + ID Redaction + Trust Token
                    Expanded(
                      flex: 5,
                      child: Column(
                        children: [
                          LivenessCard(
                            report: c.livenessReport,
                            fallbackChallenge: c.qrPayload.flashChallenge,
                          ),
                          const SizedBox(height: 16),
                          IdCardSection(
                            report: c.idReport,
                            caseId: c.id,
                          ),
                          const SizedBox(height: 16),
                          TrustTokenCard(
                            trustToken: c.trustToken,
                            gatewayClient: widget.gatewayClient,
                          ),
                        ],
                      ),
                    ),
                  ],
                )
              else
                // Single-column stacked layout
                Column(
                  children: [
                    PdfXrayViewer(report: c.pdfReport),
                    const SizedBox(height: 16),
                    BalanceAuditTable(
                      rows: c.pdfReport?.balanceRows ?? [],
                      mathAuditPassed: c.pdfReport?.mathAuditPassed ?? true,
                    ),
                    const SizedBox(height: 16),
                    LivenessCard(
                      report: c.livenessReport,
                      fallbackChallenge: c.qrPayload.flashChallenge,
                    ),
                    const SizedBox(height: 16),
                    IdCardSection(
                      report: c.idReport,
                      caseId: c.id,
                    ),
                    const SizedBox(height: 16),
                    TrustTokenCard(
                      trustToken: c.trustToken,
                      gatewayClient: widget.gatewayClient,
                    ),
                  ],
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildCommandBar(Case c) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            children: [
              Text(
                'LIVE FORENSIC TESTING',
                style: AppTypography.mono(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textSecondary,
                ),
              ),
              const SizedBox(width: 12),
              OutlinedButton(
                onPressed: _isActionRunning ? null : () => _runSample('clean'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.textPrimary,
                  side: const BorderSide(color: AppColors.border),
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
                ),
                child: Text('Run Clean Sample PDF',
                    style: AppTypography.mono(fontSize: 11, fontWeight: FontWeight.w600)),
              ),
              const SizedBox(width: 8),
              OutlinedButton(
                onPressed: _isActionRunning ? null : () => _runSample('tampered'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.crimson,
                  side: BorderSide(color: AppColors.crimson.withValues(alpha: 0.4)),
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
                ),
                child: Text('Run Tampered Sample PDF',
                    style: AppTypography.mono(fontSize: 11, fontWeight: FontWeight.w600)),
              ),
            ],
          ),
          Row(
            children: [
              ElevatedButton(
                onPressed: _isActionRunning
                    ? null
                    : () => _makeDecision(LenderDecision.approve),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.emerald,
                  foregroundColor: Colors.white,
                  elevation: 0,
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
                ),
                child: Text('Approve Loan',
                    style: AppTypography.mono(fontSize: 11, fontWeight: FontWeight.w700)),
              ),
              const SizedBox(width: 8),
              ElevatedButton(
                onPressed: _isActionRunning
                    ? null
                    : () => _makeDecision(LenderDecision.reject),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.crimson,
                  foregroundColor: Colors.white,
                  elevation: 0,
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
                ),
                child: Text('Reject (Fraud)',
                    style: AppTypography.mono(fontSize: 11, fontWeight: FontWeight.w700)),
              ),
            ],
          ),
        ],
      ),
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
            child: Text('Retry', style: AppTypography.mono(fontSize: 12)),
          ),
        ],
      ),
    );
  }
}
