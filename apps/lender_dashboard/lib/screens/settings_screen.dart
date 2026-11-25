import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import '../config/api_config.dart';
import '../services/gateway_client.dart';
import '../theme/app_theme.dart';

class SettingsScreen extends StatefulWidget {
  final GatewayClient gatewayClient;

  const SettingsScreen({super.key, required this.gatewayClient});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late final TextEditingController _urlController;
  bool _isTesting = false;
  int? _latencyMs;
  bool? _isOnline;
  String? _statusMessage;

  static const String firewallCmd =
      'netsh advfirewall firewall add rule name="ProofRail Gateway" dir=in action=allow protocol=TCP localport=4000';

  @override
  void initState() {
    super.initState();
    _urlController = TextEditingController(text: ApiConfig.instance.gatewayBaseUrl);
    _testConnection();
  }

  @override
  void dispose() {
    _urlController.dispose();
    super.dispose();
  }

  Future<void> _testConnection() async {
    setState(() {
      _isTesting = true;
      _statusMessage = null;
    });

    final newUrl = _urlController.text.trim();
    if (newUrl.isNotEmpty) {
      ApiConfig.instance.updateGatewayBaseUrl(newUrl);
    }

    final latency = await widget.gatewayClient.measureLatency();
    if (mounted) {
      setState(() {
        _isTesting = false;
        _latencyMs = latency;
        _isOnline = (latency != null);
        _statusMessage = (latency != null)
            ? 'Gateway online • Round-trip latency: ${latency}ms'
            : 'Gateway unreachable at ${_urlController.text.trim()}';
      });
    }
  }

  void _reconnectWebSocket() {
    // Reconnecting triggers on subscription
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Reconnecting WebSocket stream at ${ApiConfig.instance.wsLenderUrl}...',
          style: AppTypography.mono(fontSize: 12),
        ),
        duration: const Duration(seconds: 2),
      ),
    );
    _testConnection();
  }

  void _copyFirewallCommand() {
    Clipboard.setData(const ClipboardData(text: firewallCmd));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Firewall rule command copied to clipboard',
          style: AppTypography.mono(fontSize: 12),
        ),
        duration: const Duration(seconds: 2),
      ),
    );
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
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'GATEWAY CONNECTIVITY & PAIRING',
                  style: AppTypography.mono(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.5,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Manage network endpoints, latency diagnostic pings, and mobile Android borrower device pairing.',
                  style: AppTypography.sans(fontSize: 13, color: AppColors.textSecondary),
                ),
              ],
            ),
            const SizedBox(height: 24),

            // Gateway Configuration Card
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
                    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
                    child: Text(
                      'CORE GATEWAY ENDPOINT',
                      style: AppTypography.mono(fontSize: 11, fontWeight: FontWeight.w700),
                    ),
                  ),
                  const Divider(height: 1, color: AppColors.border),
                  Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'HTTP / REST Base URL',
                          style: AppTypography.mono(fontSize: 12, fontWeight: FontWeight.w600),
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: _urlController,
                                style: AppTypography.mono(fontSize: 13),
                                decoration: InputDecoration(
                                  hintText: 'e.g. http://localhost:4000 or http://192.168.1.15:4000',
                                  hintStyle: AppTypography.mono(fontSize: 12, color: AppColors.textTertiary),
                                  filled: true,
                                  fillColor: AppColors.canvas,
                                  border: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(4),
                                    borderSide: const BorderSide(color: AppColors.border),
                                  ),
                                  enabledBorder: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(4),
                                    borderSide: const BorderSide(color: AppColors.border),
                                  ),
                                  focusedBorder: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(4),
                                    borderSide: const BorderSide(color: AppColors.textPrimary),
                                  ),
                                  contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            ElevatedButton.icon(
                              onPressed: _isTesting ? null : _testConnection,
                              icon: _isTesting
                                  ? const SizedBox(
                                      width: 14,
                                      height: 14,
                                      child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                                    )
                                  : const Icon(Icons.speed, size: 16),
                              label: Text(
                                'Save & Test Connection',
                                style: AppTypography.mono(fontSize: 12, fontWeight: FontWeight.w700, color: Colors.white),
                              ),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: AppColors.textPrimary,
                                foregroundColor: Colors.white,
                                padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
                              ),
                            ),
                          ],
                        ),
                        if (_statusMessage != null) ...[
                          const SizedBox(height: 14),
                          Row(
                            children: [
                              Container(
                                width: 8,
                                height: 8,
                                decoration: BoxDecoration(
                                  color: (_isOnline == true) ? AppColors.emerald : AppColors.crimson,
                                  shape: BoxShape.circle,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                _statusMessage!,
                                style: AppTypography.mono(
                                  fontSize: 12,
                                  color: (_isOnline == true) ? AppColors.emerald : AppColors.crimson,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              if (_latencyMs != null) ...[
                                const SizedBox(width: 12),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: AppColors.emeraldLight,
                                    borderRadius: BorderRadius.circular(3),
                                    border: Border.all(color: AppColors.emerald.withValues(alpha: 0.3)),
                                  ),
                                  child: Text(
                                    '${_latencyMs}ms RTT',
                                    style: AppTypography.mono(fontSize: 10, fontWeight: FontWeight.w700, color: AppColors.emerald),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                  const Divider(height: 1, color: AppColors.border),
                  Padding(
                    padding: const EdgeInsets.all(20),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'WEBSOCKET EVENT STREAM',
                              style: AppTypography.mono(fontSize: 11, fontWeight: FontWeight.w700),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              ApiConfig.instance.wsLenderUrl,
                              style: AppTypography.mono(fontSize: 12, color: AppColors.textSecondary),
                            ),
                          ],
                        ),
                        OutlinedButton.icon(
                          onPressed: _reconnectWebSocket,
                          icon: const Icon(Icons.sync, size: 14),
                          label: Text('Reconnect Stream', style: AppTypography.mono(fontSize: 12)),
                          style: OutlinedButton.styleFrom(
                            side: const BorderSide(color: AppColors.border),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 28),

            // Android Phone Pairing Guide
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
                    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
                    child: Text(
                      'ANDROID PHONE PAIRING CHECKLIST',
                      style: AppTypography.mono(fontSize: 11, fontWeight: FontWeight.w700),
                    ),
                  ),
                  const Divider(height: 1, color: AppColors.border),
                  Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _checklistStep(
                          '1',
                          'Connect Both Devices to Same Network',
                          'Ensure your laptop and Android borrower phone are connected to the same Wi-Fi router or phone mobile hotspot.',
                        ),
                        const SizedBox(height: 16),
                        _checklistStep(
                          '2',
                          'Configure LAN Gateway Host',
                          'Set Gateway URL above to your laptop\'s LAN IPv4 address (e.g. http://192.168.1.50:4000). The generated QR payload will embed this address for automatic phone pairing.',
                        ),
                        const SizedBox(height: 16),
                        _checklistStep(
                          '3',
                          'Allow Windows Firewall Port 4000 Inbound',
                          'If the phone cannot connect to the gateway on port 4000, run this command in Windows PowerShell (Admin):',
                        ),
                        const SizedBox(height: 8),
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: const Color(0xFF18181B),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  firewallCmd,
                                  style: AppTypography.mono(fontSize: 11, color: const Color(0xFFE4E4E7)),
                                ),
                              ),
                              const SizedBox(width: 8),
                              InkWell(
                                onTap: _copyFirewallCommand,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                  decoration: BoxDecoration(
                                    color: Colors.white12,
                                    borderRadius: BorderRadius.circular(3),
                                  ),
                                  child: Text(
                                    'COPY',
                                    style: AppTypography.mono(fontSize: 10, fontWeight: FontWeight.w700, color: Colors.white),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _checklistStep(String number, String title, String description) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 24,
          height: 24,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: AppColors.canvas,
            shape: BoxShape.circle,
            border: Border.all(color: AppColors.border),
          ),
          child: Text(
            number,
            style: AppTypography.mono(fontSize: 11, fontWeight: FontWeight.w700, color: AppColors.textPrimary),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: AppTypography.mono(fontSize: 13, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 2),
              Text(
                description,
                style: AppTypography.sans(fontSize: 12, color: AppColors.textSecondary),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
