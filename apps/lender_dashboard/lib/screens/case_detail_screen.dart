import 'dart:async';
import 'dart:convert';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';
import '../models/case_models.dart';
import '../services/gateway_client.dart';
import '../theme/app_theme.dart';
import '../widgets/audit_timeline.dart';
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

  Future<void> _pickAndUploadPdf() async {
    try {
      final file = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: ['pdf'],
      );

      if (file != null) {
        final bytes = await file.readAsBytes();
        if (bytes.isEmpty) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  'Selected file contains no data.',
                  style: AppTypography.mono(fontSize: 12),
                ),
                backgroundColor: AppColors.crimson,
              ),
            );
          }
          return;
        }

        setState(() => _isActionRunning = true);
        final updated = await widget.gatewayClient.uploadBankPdf(
          widget.caseId,
          bytes,
          filename: file.name,
        );

        if (mounted) {
          setState(() {
            _case = updated;
            _isActionRunning = false;
          });
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                'PDF uploaded & analyzed: ${file.name}',
                style: AppTypography.mono(fontSize: 12),
              ),
              duration: const Duration(seconds: 2),
            ),
          );
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isActionRunning = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'PDF upload failed: $e',
              style: AppTypography.mono(fontSize: 12),
            ),
            backgroundColor: AppColors.crimson,
          ),
        );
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
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Decision recorded: ${decision.name.toUpperCase()}',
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
              'Failed to submit decision: $e',
              style: AppTypography.mono(fontSize: 12),
            ),
            backgroundColor: AppColors.crimson,
          ),
        );
      }
    }
  }

  void _copyAuditJson() {
    if (_case == null) return;
    final jsonStr = const JsonEncoder.withIndent('  ').convert(_case!.toJson());
    Clipboard.setData(ClipboardData(text: jsonStr));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Compliance audit JSON copied to clipboard',
          style: AppTypography.mono(fontSize: 11),
        ),
        duration: const Duration(seconds: 2),
      ),
    );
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
            _buildTopCommandBar(),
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
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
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
                              content: Text('Case ID copied', style: AppTypography.mono(fontSize: 11)),
                              duration: const Duration(seconds: 1),
                            ),
                          );
                        },
                        child: const Icon(Icons.copy, size: 13, color: AppColors.textSecondary),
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
                          'RISK: ${c.compositeScore!.toStringAsFixed(1)}/100',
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
                  // Upload PDF Button
                  ElevatedButton.icon(
                    onPressed: _isActionRunning ? null : _pickAndUploadPdf,
                    icon: const Icon(Icons.upload_file, size: 14),
                    label: Text('Upload PDF',
                        style: AppTypography.mono(fontSize: 11, fontWeight: FontWeight.w600)),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.textPrimary,
                      foregroundColor: Colors.white,
                      elevation: 0,
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
                    ),
                  ),
                  const SizedBox(width: 8),

                  // Run Clean Sample
                  OutlinedButton(
                    onPressed: _isActionRunning ? null : () => _runSample('clean'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.textPrimary,
                      side: const BorderSide(color: AppColors.border),
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
                    ),
                    child: Text('Run Clean Sample',
                        style: AppTypography.mono(fontSize: 11, fontWeight: FontWeight.w600)),
                  ),
                  const SizedBox(width: 8),

                  // Run Tampered Sample
                  OutlinedButton(
                    onPressed: _isActionRunning ? null : () => _runSample('tampered'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.crimson,
                      side: BorderSide(color: AppColors.crimson.withValues(alpha: 0.4)),
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
                    ),
                    child: Text('Run Tampered Sample',
                        style: AppTypography.mono(fontSize: 11, fontWeight: FontWeight.w600)),
                  ),
                  const SizedBox(width: 8),

                  // Approve Loan
                  ElevatedButton(
                    onPressed: _isActionRunning
                        ? null
                        : () => _makeDecision(LenderDecision.approve),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.emerald,
                      foregroundColor: Colors.white,
                      elevation: 0,
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
                    ),
                    child: Text('Approve Loan',
                        style: AppTypography.mono(fontSize: 11, fontWeight: FontWeight.w700)),
                  ),
                  const SizedBox(width: 8),

                  // Reject Loan
                  ElevatedButton(
                    onPressed: _isActionRunning
                        ? null
                        : () => _makeDecision(LenderDecision.reject),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.crimson,
                      foregroundColor: Colors.white,
                      elevation: 0,
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
                    ),
                    child: Text('Reject (Fraud)',
                        style: AppTypography.mono(fontSize: 11, fontWeight: FontWeight.w700)),
                  ),
                  const SizedBox(width: 8),

                  // Copy Audit JSON
                  OutlinedButton.icon(
                    onPressed: _copyAuditJson,
                    icon: const Icon(Icons.code, size: 14),
                    label: Text('Copy Audit JSON',
                        style: AppTypography.mono(fontSize: 11, fontWeight: FontWeight.w600)),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.textPrimary,
                      side: const BorderSide(color: AppColors.border),
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
                    ),
                  ),
                  const SizedBox(width: 8),

                  // Show QR
                  OutlinedButton.icon(
                    onPressed: _showQrModal,
                    icon: const Icon(Icons.qr_code, size: 14),
                    label: Text('Borrower QR',
                        style: AppTypography.mono(fontSize: 11, fontWeight: FontWeight.w600)),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.textPrimary,
                      side: const BorderSide(color: AppColors.border),
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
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

  Widget _buildWorkspace() {
    final c = _case!;

    return DefaultTabController(
      length: 4,
      child: Column(
        children: [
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
              labelStyle: AppTypography.mono(fontSize: 11, fontWeight: FontWeight.w700),
              unselectedLabelStyle: AppTypography.mono(fontSize: 11, fontWeight: FontWeight.w500),
              tabs: const [
                Tab(text: 'PDF X-RAY & SUMMARY'),
                Tab(text: 'BALANCE MATH LEDGER'),
                Tab(text: 'BIOMETRICS & DPDP ID'),
                Tab(text: 'TRUST TOKEN & TIMELINE'),
              ],
            ),
          ),
          const Divider(height: 1, color: AppColors.border),
          Expanded(
            child: TabBarView(
              children: [
                _buildTabPdfXray(c),
                _buildTabBalanceLedger(c),
                _buildTabBiometrics(c),
                _buildTabTrustAndTimeline(c),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTabPdfXray(Case c) {
    final rep = c.pdfReport;
    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildPdfSummaryCard(rep),
          const SizedBox(height: 16),
          PdfXrayViewer(report: rep),
        ],
      ),
    );
  }

  Widget _buildPdfSummaryCard(ForensicPdfReport? rep) {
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
            const Icon(Icons.picture_as_pdf_outlined, size: 28, color: AppColors.textSecondary),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'No Bank Statement Uploaded',
                    style: AppTypography.sans(fontSize: 13, fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Upload a borrower PDF above or run a clean/tampered sample to inspect font anomalies, metadata, and arithmetic.',
                    style: AppTypography.sans(fontSize: 11, color: AppColors.textSecondary),
                  ),
                ],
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
                'EXECUTIVE PDF FORENSIC SUMMARY',
                style: AppTypography.mono(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textSecondary,
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: rep.tamperingDetected ? AppColors.crimsonLight : AppColors.emeraldLight,
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text(
                  rep.tamperingDetected ? 'TAMPERING DETECTED' : 'PRISTINE DOCUMENT',
                  style: AppTypography.mono(
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    color: rep.tamperingDetected ? AppColors.crimson : AppColors.emerald,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 20,
            runSpacing: 8,
            children: [
              _summaryItem('FILE NAME', rep.fileName),
              _summaryItem('PDF PRODUCER', rep.pdfProducer.isEmpty ? 'Standard Core Banking' : rep.pdfProducer),
              _summaryItem('MATH AUDIT', rep.mathAuditPassed ? 'PASSED (0 Discrepancies)' : 'FAILED (Breach Found)'),
              _summaryItem('FONT OUTLIERS', '${rep.fontOutliers.length} detected'),
              _summaryItem('PRODUCER MATCH', rep.producerCheckPassed ? 'PASSED' : 'FLAGGED'),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Text(
                'SHA-256: ',
                style: AppTypography.mono(fontSize: 10, color: AppColors.textTertiary, fontWeight: FontWeight.w700),
              ),
              Expanded(
                child: Text(
                  rep.sha256,
                  style: AppTypography.mono(fontSize: 10, color: AppColors.textSecondary),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              InkWell(
                onTap: () {
                  Clipboard.setData(ClipboardData(text: rep.sha256));
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text('SHA-256 copied', style: AppTypography.mono(fontSize: 10))),
                  );
                },
                child: const Icon(Icons.copy, size: 12, color: AppColors.textSecondary),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _summaryItem(String label, String value) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: AppTypography.mono(fontSize: 10, color: AppColors.textTertiary, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          style: AppTypography.mono(fontSize: 11, fontWeight: FontWeight.w700, color: AppColors.textPrimary),
        ),
      ],
    );
  }

  Widget _buildTabBalanceLedger(Case c) {
    final rep = c.pdfReport;
    final rows = rep?.balanceRows ?? [];
    final failedCount = rows.where((r) => !r.isMathValid).length;
    final maxDiscrepancy = rows.fold<double>(
      0.0,
      (m, r) => (r.discrepancy.abs() > m) ? r.discrepancy.abs() : m,
    );

    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              color: AppColors.card,
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: AppColors.border),
            ),
            child: Row(
              children: [
                _ledgerMetricPill('TOTAL ROWS', rows.length.toString(), AppColors.textPrimary),
                const SizedBox(width: 24),
                _ledgerMetricPill(
                  'FAILED ROWS',
                  failedCount.toString(),
                  failedCount > 0 ? AppColors.crimson : AppColors.emerald,
                ),
                const SizedBox(width: 24),
                _ledgerMetricPill(
                  'MAX DISCREPANCY',
                  Formatters.inr(maxDiscrepancy),
                  maxDiscrepancy > 0 ? AppColors.crimson : AppColors.emerald,
                ),
                const Spacer(),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: (rep?.mathAuditPassed ?? true)
                        ? AppColors.emeraldLight
                        : AppColors.crimsonLight,
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(
                    (rep?.mathAuditPassed ?? true)
                        ? 'MATHEMATICALLY SOUND'
                        : 'ARITHMETIC BREACH DETECTED',
                    style: AppTypography.mono(
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                      color: (rep?.mathAuditPassed ?? true)
                          ? AppColors.emerald
                          : AppColors.crimson,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          BalanceAuditTable(
            rows: rows,
            mathAuditPassed: rep?.mathAuditPassed ?? true,
          ),
        ],
      ),
    );
  }

  Widget _ledgerMetricPill(String label, String value, Color color) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: AppTypography.mono(
            fontSize: 10,
            fontWeight: FontWeight.w700,
            color: AppColors.textTertiary,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          style: AppTypography.mono(
            fontSize: 14,
            fontWeight: FontWeight.w700,
            color: color,
          ),
        ),
      ],
    );
  }

  Widget _buildTabBiometrics(Case c) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final isWide = constraints.maxWidth > 900;
        final liveness = LivenessCard(
          report: c.livenessReport,
          fallbackChallenge: c.qrPayload.flashChallenge,
        );
        final idCard = IdCardSection(
          report: c.idReport,
          caseId: c.id,
        );

        return SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: isWide
              ? Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: liveness),
                    const SizedBox(width: 16),
                    Expanded(child: idCard),
                  ],
                )
              : Column(
                  children: [
                    liveness,
                    const SizedBox(height: 16),
                    idCard,
                  ],
                ),
        );
      },
    );
  }

  Widget _buildTabTrustAndTimeline(Case c) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final isWide = constraints.maxWidth > 900;
        final trustCard = TrustTokenCard(
          trustToken: c.trustToken,
          gatewayClient: widget.gatewayClient,
        );
        final timeline = AuditTimeline(caseData: c);

        return SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: isWide
              ? Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(flex: 5, child: trustCard),
                    const SizedBox(width: 16),
                    Expanded(flex: 6, child: timeline),
                  ],
                )
              : Column(
                  children: [
                    trustCard,
                    const SizedBox(height: 16),
                    timeline,
                  ],
                ),
        );
      },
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
