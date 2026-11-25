import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import '../models/governance_models.dart';
import '../services/gateway_client.dart';
import '../theme/app_theme.dart';

class GovernanceScreen extends StatefulWidget {
  final GatewayClient gatewayClient;

  const GovernanceScreen({super.key, required this.gatewayClient});

  @override
  State<GovernanceScreen> createState() => _GovernanceScreenState();
}

class _GovernanceScreenState extends State<GovernanceScreen> {
  int _activeTab = 0; // 0: Underwriting Policies, 1: Signed Webhooks

  // Policies State
  bool _isLoadingPolicies = false;
  List<UnderwritingPolicy> _policies = [];
  String _activePolicyId = '';
  String? _policyError;

  // Webhooks State
  bool _isLoadingWebhooks = false;
  List<WebhookEndpoint> _webhooks = [];
  String? _webhookError;
  bool _isRegistering = false;
  String? _lastCreatedSecret;
  final TextEditingController _urlController = TextEditingController();
  final TextEditingController _secretController = TextEditingController();

  // Deliveries State
  bool _isLoadingDeliveries = false;
  List<WebhookDelivery> _deliveries = [];

  @override
  void initState() {
    super.initState();
    _fetchPolicies();
    _fetchWebhooks();
    _fetchDeliveries();
  }

  @override
  void dispose() {
    _urlController.dispose();
    _secretController.dispose();
    super.dispose();
  }

  Future<void> _fetchPolicies() async {
    setState(() {
      _isLoadingPolicies = true;
      _policyError = null;
    });
    try {
      final res = await widget.gatewayClient.getPolicies();
      if (mounted) {
        setState(() {
          _policies = res.policies;
          _activePolicyId = res.activePolicyId;
          _isLoadingPolicies = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _policyError = e.toString().replaceFirst('Exception: ', '');
          _isLoadingPolicies = false;
        });
      }
    }
  }

  Future<void> _activatePolicy(String policyId) async {
    setState(() => _isLoadingPolicies = true);
    try {
      final updated = await widget.gatewayClient.activatePolicy(policyId);
      await _fetchPolicies();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Underwriting policy "${updated.name}" is now globally ACTIVE',
              style: AppTypography.mono(fontSize: 12, color: Colors.white),
            ),
            duration: const Duration(seconds: 2),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isLoadingPolicies = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to activate policy: $e', style: AppTypography.mono(fontSize: 12, color: Colors.white)),
            backgroundColor: AppColors.crimson,
          ),
        );
      }
    }
  }

  Future<void> _fetchWebhooks() async {
    setState(() {
      _isLoadingWebhooks = true;
      _webhookError = null;
    });
    try {
      final res = await widget.gatewayClient.getWebhooks();
      if (mounted) {
        setState(() {
          _webhooks = res;
          _isLoadingWebhooks = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _webhookError = e.toString().replaceFirst('Exception: ', '');
          _isLoadingWebhooks = false;
        });
      }
    }
  }

  Future<void> _fetchDeliveries() async {
    setState(() => _isLoadingDeliveries = true);
    try {
      final res = await widget.gatewayClient.getWebhookDeliveries(limit: 25);
      if (mounted) {
        setState(() {
          _deliveries = res;
          _isLoadingDeliveries = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() => _isLoadingDeliveries = false);
      }
    }
  }

  Future<void> _registerWebhook() async {
    final url = _urlController.text.trim();
    if (url.isEmpty || (!url.startsWith('http://') && !url.startsWith('https://'))) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Please enter a valid HTTP/HTTPS URL', style: AppTypography.mono(fontSize: 12, color: Colors.white)),
          backgroundColor: AppColors.crimson,
        ),
      );
      return;
    }

    setState(() => _isRegistering = true);
    try {
      final secret = _secretController.text.trim().isEmpty ? null : _secretController.text.trim();
      final res = await widget.gatewayClient.createWebhook(url: url, secret: secret);
      if (mounted) {
        setState(() {
          _isRegistering = false;
          _lastCreatedSecret = res.secret;
          _urlController.clear();
          _secretController.clear();
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Webhook registered: ${res.id}', style: AppTypography.mono(fontSize: 12, color: Colors.white)),
            duration: const Duration(seconds: 2),
          ),
        );
      }
      await _fetchWebhooks();
    } catch (e) {
      if (mounted) {
        setState(() => _isRegistering = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to register webhook: $e', style: AppTypography.mono(fontSize: 12, color: Colors.white)),
            backgroundColor: AppColors.crimson,
          ),
        );
      }
    }
  }

  Future<void> _deleteWebhook(String id) async {
    try {
      await widget.gatewayClient.deleteWebhook(id);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Webhook $id deleted', style: AppTypography.mono(fontSize: 12, color: Colors.white)),
            duration: const Duration(seconds: 2),
          ),
        );
      }
      await _fetchWebhooks();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to delete webhook: $e', style: AppTypography.mono(fontSize: 12, color: Colors.white)),
            backgroundColor: AppColors.crimson,
          ),
        );
      }
    }
  }

  Future<void> _testWebhook(String id) async {
    try {
      final delivery = await widget.gatewayClient.testWebhook(id);
      await _fetchDeliveries();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Test delivery: HTTP ${delivery.responseCode} (${delivery.durationMs}ms) - ${delivery.success ? "SUCCESS" : "FAILED"}',
              style: AppTypography.mono(fontSize: 12, color: Colors.white),
            ),
            backgroundColor: delivery.success ? AppColors.emerald : AppColors.crimson,
            duration: const Duration(seconds: 3),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Webhook test ping error: $e', style: AppTypography.mono(fontSize: 12, color: Colors.white)),
            backgroundColor: AppColors.crimson,
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.canvas,
      body: SingleChildScrollView(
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
                        'Risk Rules & Integrations',
                        style: AppTypography.mono(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.2,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Choose how strict automated fraud checks should be, or connect external bank systems.',
                        style: AppTypography.sans(fontSize: 13, color: AppColors.textSecondary),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 16),
                Row(
                  children: [
                    _navBtn(0, 'Risk Profiles', Icons.tune_outlined),
                    const SizedBox(width: 8),
                    _navBtn(1, 'Bank Webhooks', Icons.webhook_outlined),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 24),

            if (_activeTab == 0)
              _buildPoliciesSection()
            else
              _buildWebhooksSection(),
          ],
        ),
      ),
    );
  }

  Widget _navBtn(int index, String label, IconData icon) {
    final isSelected = _activeTab == index;
    return InkWell(
      onTap: () => setState(() => _activeTab = index),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: isSelected ? AppColors.textPrimary : AppColors.card,
          borderRadius: BorderRadius.circular(4),
          border: Border.all(color: isSelected ? AppColors.textPrimary : AppColors.border),
        ),
        child: Row(
          children: [
            Icon(icon, size: 14, color: isSelected ? Colors.white : AppColors.textSecondary),
            const SizedBox(width: 6),
            Text(
              label,
              style: AppTypography.mono(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: isSelected ? Colors.white : AppColors.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // POLICIES SECTION
  // ---------------------------------------------------------------------------
  Widget _buildPoliciesSection() {
    if (_isLoadingPolicies && _policies.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(48),
          child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.textPrimary),
        ),
      );
    }

    if (_policyError != null) {
      return Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: AppColors.crimsonLight,
          borderRadius: BorderRadius.circular(4),
          border: Border.all(color: AppColors.crimson.withValues(alpha: 0.3)),
        ),
        child: Row(
          children: [
            const Icon(Icons.error_outline, size: 16, color: AppColors.crimson),
            const SizedBox(width: 8),
            Text('Failed to load policies: $_policyError',
                style: AppTypography.mono(fontSize: 12, color: AppColors.crimson)),
            const Spacer(),
            OutlinedButton(
              onPressed: _fetchPolicies,
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColors.textPrimary,
                side: const BorderSide(color: AppColors.border),
              ),
              child: const Text('Retry'),
            ),
          ],
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              'RISK PROFILES (${_policies.length})',
              style: AppTypography.mono(fontSize: 12, fontWeight: FontWeight.w700),
            ),
            IconButton(
              icon: const Icon(Icons.refresh, size: 16),
              onPressed: _fetchPolicies,
              splashRadius: 16,
            ),
          ],
        ),
        const SizedBox(height: 12),
        ..._policies.map((p) => _buildPolicyCard(p)),
      ],
    );
  }

  Widget _buildPolicyCard(UnderwritingPolicy policy) {
    final isActive = policy.isActive || policy.id == _activePolicyId;
    final rules = policy.rules;

    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(
          color: isActive ? AppColors.emerald.withValues(alpha: 0.5) : AppColors.border,
          width: isActive ? 1.5 : 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  children: [
                    Text(
                      policy.name.toUpperCase(),
                      style: AppTypography.mono(fontSize: 13, fontWeight: FontWeight.w800),
                    ),
                    const SizedBox(width: 10),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: isActive ? AppColors.emeraldLight : AppColors.canvas,
                        borderRadius: BorderRadius.circular(3),
                        border: Border.all(
                          color: isActive
                              ? AppColors.emerald.withValues(alpha: 0.3)
                              : AppColors.border,
                        ),
                      ),
                      child: Text(
                        isActive ? 'ACTIVE PROFILE' : 'AVAILABLE',
                        style: AppTypography.mono(
                          fontSize: 9,
                          fontWeight: FontWeight.w700,
                          color: isActive ? AppColors.emerald : AppColors.textSecondary,
                        ),
                      ),
                    ),
                  ],
                ),
                if (!isActive)
                  ElevatedButton(
                    onPressed: () => _activatePolicy(policy.id),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.textPrimary,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
                    ),
                    child: Text(
                      'Use This Profile',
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
          const Divider(height: 1, color: AppColors.border),

          // Description
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
            child: Text(
              policy.description,
              style: AppTypography.sans(fontSize: 12, color: AppColors.textSecondary),
            ),
          ),

          // Key Metrics (5 clear metrics from real policy JSON)
          Padding(
            padding: const EdgeInsets.all(16),
            child: Wrap(
              spacing: 12,
              runSpacing: 10,
              children: [
                _ruleItem('Flag Threshold', 'Score >= ${rules.flagThreshold.toStringAsFixed(0)}'),
                _ruleItem('Auto-Block Threshold', 'Score >= ${rules.blockThreshold.toStringAsFixed(0)}'),
                _ruleItem('Math Failure', '+${rules.weightMathFailure.toStringAsFixed(0)} pts'),
                _ruleItem(
                  'ID / Liveness Fraud',
                  '+${rules.weightIdElaTamper.toStringAsFixed(0)} / +${rules.weightLivenessSpoof.toStringAsFixed(0)} pts',
                ),
                _ruleItem('Circular Cashflow', '+${rules.weightCircularFraud.toStringAsFixed(0)} pts'),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _ruleItem(String label, String value) {
    return Container(
      width: 175,
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: AppColors.canvas,
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: AppTypography.mono(fontSize: 9, color: AppColors.textTertiary, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            style: AppTypography.mono(fontSize: 11, fontWeight: FontWeight.w700, color: AppColors.textPrimary),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // WEBHOOKS SECTION
  // ---------------------------------------------------------------------------
  Widget _buildWebhooksSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Registration Form Card
        Container(
          decoration: BoxDecoration(
            color: AppColors.card,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: AppColors.border),
          ),
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'REGISTER SIGNED WEBHOOK ENDPOINT',
                style: AppTypography.mono(fontSize: 13, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 4),
              Text(
                'ProofRail gateway dispatches HMAC-SHA256 signed JSON payloads with X-ProofRail-Signature for institutional event consumption.',
                style: AppTypography.sans(fontSize: 12, color: AppColors.textSecondary),
              ),
              const SizedBox(height: 16),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    flex: 3,
                    child: TextField(
                      controller: _urlController,
                      style: AppTypography.mono(fontSize: 12),
                      decoration: const InputDecoration(
                        labelText: 'Endpoint URL (e.g., https://api.lender.internal/webhooks/proofrail)',
                        border: OutlineInputBorder(),
                        contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    flex: 2,
                    child: TextField(
                      controller: _secretController,
                      style: AppTypography.mono(fontSize: 12),
                      decoration: const InputDecoration(
                        labelText: 'Custom Secret (leave empty for auto-gen)',
                        border: OutlineInputBorder(),
                        contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  ElevatedButton(
                    onPressed: _isRegistering ? null : _registerWebhook,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.textPrimary,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
                    ),
                    child: _isRegistering
                        ? const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                          )
                        : Text('Register Endpoint',
                            style: AppTypography.mono(fontSize: 11, fontWeight: FontWeight.w700, color: Colors.white)),
                  ),
                ],
              ),
              if (_lastCreatedSecret != null) ...[
                const SizedBox(height: 16),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppColors.emeraldLight,
                    borderRadius: BorderRadius.circular(4),
                    border: Border.all(color: AppColors.emerald.withValues(alpha: 0.3)),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.key, size: 16, color: AppColors.emerald),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'NEW WEBHOOK SECRET (Store securely - never displayed again):',
                              style: AppTypography.mono(
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                                color: AppColors.emerald,
                              ),
                            ),
                            const SizedBox(height: 2),
                            SelectableText(
                              _lastCreatedSecret!,
                              style: AppTypography.mono(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: AppColors.textPrimary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.copy, size: 14),
                        onPressed: () {
                          Clipboard.setData(ClipboardData(text: _lastCreatedSecret!));
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(content: Text('Secret copied to clipboard')),
                          );
                        },
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 24),

        // Registered Endpoints List
        Container(
          decoration: BoxDecoration(
            color: AppColors.card,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: AppColors.border),
          ),
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'ACTIVE WEBHOOK ENDPOINTS (${_webhooks.length})',
                    style: AppTypography.mono(fontSize: 13, fontWeight: FontWeight.w700),
                  ),
                  IconButton(
                    icon: const Icon(Icons.refresh, size: 16),
                    onPressed: _fetchWebhooks,
                    splashRadius: 16,
                  ),
                ],
              ),
              const SizedBox(height: 12),
              const Divider(height: 1, color: AppColors.border),
              const SizedBox(height: 12),
              if (_webhookError != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Text('Error: $_webhookError',
                      style: AppTypography.mono(fontSize: 11, color: AppColors.crimson)),
                ),
              if (_isLoadingWebhooks && _webhooks.isEmpty)
                const Center(child: Padding(padding: EdgeInsets.all(20), child: CircularProgressIndicator()))
              else if (_webhooks.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  child: Center(
                    child: Text(
                      'No webhook endpoints registered yet. Register an endpoint above.',
                      style: AppTypography.sans(fontSize: 12, color: AppColors.textSecondary),
                    ),
                  ),
                )
              else ...[
                ..._webhooks.map((wh) => _buildWebhookRow(wh)),
              ],
            ],
          ),
        ),
        const SizedBox(height: 24),

        // Recent Deliveries Table
        Container(
          decoration: BoxDecoration(
            color: AppColors.card,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: AppColors.border),
          ),
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'RECENT WEBHOOK DELIVERIES (${_deliveries.length})',
                    style: AppTypography.mono(fontSize: 13, fontWeight: FontWeight.w700),
                  ),
                  IconButton(
                    icon: const Icon(Icons.refresh, size: 16),
                    onPressed: _fetchDeliveries,
                    splashRadius: 16,
                  ),
                ],
              ),
              const SizedBox(height: 12),
              const Divider(height: 1, color: AppColors.border),
              const SizedBox(height: 12),
              if (_isLoadingDeliveries && _deliveries.isEmpty)
                const Center(child: Padding(padding: EdgeInsets.all(20), child: CircularProgressIndicator()))
              else if (_deliveries.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  child: Center(
                    child: Text(
                      'No webhook delivery logs recorded yet.',
                      style: AppTypography.sans(fontSize: 12, color: AppColors.textSecondary),
                    ),
                  ),
                )
              else ...[
                Container(
                  decoration: BoxDecoration(
                    border: Border.all(color: AppColors.border),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Table(
                    columnWidths: const {
                      0: FlexColumnWidth(1.4),
                      1: FlexColumnWidth(1.5),
                      2: FlexColumnWidth(1.2),
                      3: FlexColumnWidth(1.0),
                      4: FlexColumnWidth(0.8),
                      5: FlexColumnWidth(1.2),
                    },
                    children: [
                      TableRow(
                        decoration: const BoxDecoration(color: AppColors.canvas),
                        children: [
                          _th('Delivery ID'),
                          _th('Event'),
                          _th('Case ID'),
                          _th('HTTP Code'),
                          _th('Latency'),
                          _th('Delivered At'),
                        ],
                      ),
                      ..._deliveries.map((d) {
                        final isOk = d.success && d.responseCode >= 200 && d.responseCode < 300;
                        return TableRow(
                          children: [
                            _td(d.id),
                            _td(d.event, bold: true),
                            _td(d.caseId.isEmpty ? 'SYSTEM' : d.caseId),
                            _td(
                              d.responseCode > 0 ? 'HTTP ${d.responseCode}' : 'FAILED',
                              color: isOk ? AppColors.emerald : AppColors.crimson,
                              bold: true,
                            ),
                            _td(d.durationMs > 0 ? '${d.durationMs}ms' : '—'),
                            _td(Formatters.compactDateTime(d.deliveredAt)),
                          ],
                        );
                      }),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildWebhookRow(WebhookEndpoint wh) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.canvas,
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(wh.id, style: AppTypography.mono(fontSize: 11, fontWeight: FontWeight.w700)),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                      decoration: BoxDecoration(
                        color: AppColors.card,
                        borderRadius: BorderRadius.circular(3),
                        border: Border.all(color: AppColors.border),
                      ),
                      child: Text(
                        wh.events.join(', '),
                        style: AppTypography.mono(fontSize: 9, color: AppColors.textSecondary),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  wh.url,
                  style: AppTypography.mono(fontSize: 11, color: AppColors.textPrimary),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                if (wh.maskedSecret != null) ...[
                  const SizedBox(height: 2),
                  Text(
                    'SECRET: ${wh.maskedSecret}',
                    style: AppTypography.mono(fontSize: 9, color: AppColors.textTertiary),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 12),
          OutlinedButton.icon(
            onPressed: () => _testWebhook(wh.id),
            icon: const Icon(Icons.send_outlined, size: 13),
            label: Text('Test Ping', style: AppTypography.mono(fontSize: 11)),
            style: OutlinedButton.styleFrom(
              foregroundColor: AppColors.textPrimary,
              side: const BorderSide(color: AppColors.border),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            ),
          ),
          const SizedBox(width: 8),
          IconButton(
            icon: const Icon(Icons.delete_outline, size: 16, color: AppColors.crimson),
            onPressed: () => _deleteWebhook(wh.id),
            splashRadius: 16,
          ),
        ],
      ),
    );
  }

  Widget _th(String label) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      child: Text(
        label,
        style: AppTypography.mono(fontSize: 10, fontWeight: FontWeight.w700, color: AppColors.textSecondary),
      ),
    );
  }

  Widget _td(String value, {bool bold = false, Color? color}) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      child: Text(
        value,
        style: AppTypography.mono(
          fontSize: 10,
          fontWeight: bold ? FontWeight.w700 : FontWeight.w500,
          color: color ?? AppColors.textPrimary,
        ),
      ),
    );
  }
}
