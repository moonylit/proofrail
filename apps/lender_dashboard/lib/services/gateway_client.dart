import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:archive/archive.dart';
import 'package:http/http.dart' as http;
import 'package:web_socket_channel/web_socket_channel.dart';
import '../config/api_config.dart';
import '../models/case_models.dart';
import '../models/governance_models.dart';

class GatewayClient {
  GatewayClient({http.Client? httpClient, ApiConfig? config})
      : _httpClient = httpClient ?? http.Client(),
        _config = config ?? ApiConfig.instance;

  final http.Client _httpClient;
  final ApiConfig _config;

  String get _baseUrl => _config.gatewayBaseUrl;

  Future<bool> checkHealth() async {
    try {
      final url = Uri.parse('$_baseUrl/health');
      final res = await _httpClient.get(url).timeout(const Duration(seconds: 4));
      if (res.statusCode == 200) {
        try {
          final data = jsonDecode(res.body) as Map<String, dynamic>;
          if (data.containsKey('lan_url') && data['lan_url'] != null) {
            _config.setLanUrl(data['lan_url'].toString());
          }
        } catch (_) {}
        return true;
      }
      return false;
    } catch (_) {
      return false;
    }
  }

  Future<int?> measureLatency() async {
    final sw = Stopwatch()..start();
    try {
      final url = Uri.parse('$_baseUrl/health');
      final res = await _httpClient.get(url).timeout(const Duration(seconds: 4));
      sw.stop();
      if (res.statusCode == 200) {
        return sw.elapsedMilliseconds;
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  Future<Case> uploadBankPdf(
    String caseId,
    List<int> pdfBytes, {
    String filename = 'statement.pdf',
    String? password,
  }) async {
    final url = Uri.parse('$_baseUrl/cases/$caseId/bank-pdf');
    final request = http.MultipartRequest('POST', url);
    request.files.add(
      http.MultipartFile.fromBytes(
        'file',
        pdfBytes,
        filename: filename,
      ),
    );
    if (password != null && password.trim().isNotEmpty) {
      request.fields['password'] = password.trim();
    }

    final streamedRes =
        await _httpClient.send(request).timeout(const Duration(seconds: 30));
    final res = await http.Response.fromStream(streamedRes);

    if (res.statusCode != 200) {
      String errMsg = res.body;
      try {
        final errJson = jsonDecode(res.body) as Map<String, dynamic>;
        if (errJson.containsKey('error')) {
          errMsg = errJson['error'].toString();
        } else if (errJson.containsKey('detail')) {
          errMsg = errJson['detail'].toString();
        }
      } catch (_) {}
      throw Exception(errMsg);
    }

    return getCaseDetail(caseId);
  }

  Future<Case> uploadIdCard(
    String caseId,
    List<int> imageBytes, {
    String filename = 'id_card.png',
    List<String>? maskedAttributes,
  }) async {
    final url = Uri.parse('$_baseUrl/cases/$caseId/id-card');
    final request = http.MultipartRequest('POST', url);
    request.files.add(
      http.MultipartFile.fromBytes(
        'file',
        imageBytes,
        filename: filename,
      ),
    );
    if (maskedAttributes != null && maskedAttributes.isNotEmpty) {
      request.fields['masked_attributes'] = jsonEncode(maskedAttributes);
    }

    final streamedRes =
        await _httpClient.send(request).timeout(const Duration(seconds: 30));
    final res = await http.Response.fromStream(streamedRes);

    if (res.statusCode != 200) {
      String errMsg = res.body;
      try {
        final errJson = jsonDecode(res.body) as Map<String, dynamic>;
        if (errJson.containsKey('error')) {
          errMsg = errJson['error'].toString();
        }
      } catch (_) {}
      throw Exception('Failed to upload ID card: $errMsg');
    }

    return getCaseDetail(caseId);
  }

  Future<Case> uploadLivenessFrames(
    String caseId,
    List<List<int>> frameBytesList, {
    List<String>? flashColors,
  }) async {
    final archive = Archive();
    for (int i = 0; i < frameBytesList.length; i++) {
      final name = 'frame_${i.toString().padLeft(3, '0')}.png';
      final bytes = frameBytesList[i];
      archive.addFile(ArchiveFile(name, bytes.length, bytes));
    }
    final zipEncoder = ZipEncoder();
    final zipBytes = zipEncoder.encode(archive);

    final url = Uri.parse('$_baseUrl/cases/$caseId/liveness');
    final request = http.MultipartRequest('POST', url);
    if (flashColors != null && flashColors.isNotEmpty) {
      request.fields['challenge'] = jsonEncode(flashColors);
    }
    request.files.add(
      http.MultipartFile.fromBytes(
        'frames',
        zipBytes,
        filename: 'frames.zip',
      ),
    );

    final streamedRes =
        await _httpClient.send(request).timeout(const Duration(seconds: 30));
    final res = await http.Response.fromStream(streamedRes);

    if (res.statusCode != 200) {
      String errMsg = res.body;
      try {
        final errJson = jsonDecode(res.body) as Map<String, dynamic>;
        if (errJson.containsKey('error')) {
          errMsg = errJson['error'].toString();
        }
      } catch (_) {}
      throw Exception('Failed to upload liveness frames: $errMsg');
    }

    return getCaseDetail(caseId);
  }

  Future<List<Case>> listCases({String? status, int limit = 100}) async {
    var uri = Uri.parse('$_baseUrl/cases');
    final queryParams = <String, String>{
      'limit': limit.toString(),
      if (status != null && status.isNotEmpty) 'status': status,
    };
    uri = uri.replace(queryParameters: queryParams);

    final res = await _httpClient.get(uri).timeout(const Duration(seconds: 8));
    if (res.statusCode != 200) {
      throw Exception('Failed to list cases: HTTP ${res.statusCode} ${res.body}');
    }

    final data = jsonDecode(res.body) as Map<String, dynamic>;
    final rawList = data['cases'] as List<dynamic>? ?? [];
    return rawList
        .map((e) => Case.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<Case> createCase({
    required String borrowerName,
    required double loanAmount,
    String? borrowerId,
  }) async {
    final bId = borrowerId ?? 'BOR-${Random().nextInt(90000) + 10000}';
    final url = Uri.parse('$_baseUrl/cases');
    final body = jsonEncode({
      'borrower_id': bId,
      'borrower_name': borrowerName.trim(),
      'requested_amount': loanAmount,
    });

    final res = await _httpClient.post(
      url,
      headers: {'Content-Type': 'application/json'},
      body: body,
    ).timeout(const Duration(seconds: 8));

    if (res.statusCode != 201 && res.statusCode != 200) {
      throw Exception('Failed to create case: HTTP ${res.statusCode} ${res.body}');
    }

    final data = jsonDecode(res.body) as Map<String, dynamic>;
    return Case.fromJson(data);
  }

  Future<Case> getCaseDetail(String caseId) async {
    final url = Uri.parse('$_baseUrl/cases/$caseId');
    final res = await _httpClient.get(url).timeout(const Duration(seconds: 8));
    if (res.statusCode != 200) {
      throw Exception('Failed to get case $caseId: HTTP ${res.statusCode} ${res.body}');
    }

    final data = jsonDecode(res.body) as Map<String, dynamic>;
    return Case.fromJson(data);
  }

  Future<Case> loadSample(String caseId, String sampleType) async {
    final url = Uri.parse('$_baseUrl/cases/$caseId/load-sample');
    final body = jsonEncode({'sample_type': sampleType});

    final res = await _httpClient.post(
      url,
      headers: {'Content-Type': 'application/json'},
      body: body,
    ).timeout(const Duration(seconds: 25));

    if (res.statusCode != 200) {
      throw Exception('Failed to load sample: HTTP ${res.statusCode} ${res.body}');
    }

    final data = jsonDecode(res.body) as Map<String, dynamic>;
    if (data.containsKey('case')) {
      return Case.fromJson(data['case'] as Map<String, dynamic>);
    }
    return Case.fromJson(data);
  }

  Future<Case> submitDecision(
    String caseId,
    LenderDecision decision, {
    String? reason,
  }) async {
    final url = Uri.parse('$_baseUrl/cases/$caseId/decision');
    final body = jsonEncode({
      'decision': decision.toApiString(),
      if (reason != null && reason.isNotEmpty) 'reason': reason,
    });

    final res = await _httpClient.post(
      url,
      headers: {'Content-Type': 'application/json'},
      body: body,
    ).timeout(const Duration(seconds: 8));

    if (res.statusCode != 200) {
      throw Exception('Failed to record decision: HTTP ${res.statusCode} ${res.body}');
    }

    final data = jsonDecode(res.body) as Map<String, dynamic>;
    return Case.fromJson(data);
  }

  Future<VerifyTrustTokenResponse> verifyTrustToken(TrustToken token) async {
    return verifyRawTrustToken(token.toJson());
  }

  Future<VerifyTrustTokenResponse> verifyRawTrustToken(
      Map<String, dynamic> tokenJson) async {
    final url = Uri.parse('$_baseUrl/api/v1/trust/verify');
    final body = jsonEncode({'trust_token': tokenJson});

    final res = await _httpClient.post(
      url,
      headers: {'Content-Type': 'application/json'},
      body: body,
    ).timeout(const Duration(seconds: 8));

    if (res.statusCode != 200) {
      throw Exception('Failed to verify trust token: HTTP ${res.statusCode} ${res.body}');
    }

    final data = jsonDecode(res.body) as Map<String, dynamic>;
    return VerifyTrustTokenResponse.fromJson(data);
  }

  Future<RescoreCaseResponse> rescoreCase(String caseId,
      {String? policyId}) async {
    final url = Uri.parse('$_baseUrl/api/v1/cases/$caseId/rescore');
    final body = jsonEncode({
      if (policyId != null && policyId.isNotEmpty) 'policy_id': policyId,
    });

    final res = await _httpClient.post(
      url,
      headers: {'Content-Type': 'application/json'},
      body: body,
    ).timeout(const Duration(seconds: 15));

    if (res.statusCode != 200) {
      throw Exception(
          'Failed to rescore case: HTTP ${res.statusCode} ${res.body}');
    }

    final data = jsonDecode(res.body) as Map<String, dynamic>;
    return RescoreCaseResponse.fromJson(data);
  }

  Future<ChainVerificationResult> verifyAuditChain() async {
    final url = Uri.parse('$_baseUrl/api/v1/audit/verify-chain');
    final res = await _httpClient.get(url).timeout(const Duration(seconds: 10));

    if (res.statusCode != 200) {
      throw Exception(
          'Failed to verify audit chain: HTTP ${res.statusCode} ${res.body}');
    }

    final data = jsonDecode(res.body) as Map<String, dynamic>;
    return ChainVerificationResult.fromJson(data);
  }

  Future<CaseAuditResponse> getCaseAuditLedger(String caseId) async {
    final url = Uri.parse('$_baseUrl/api/v1/audit/cases/$caseId');
    final res = await _httpClient.get(url).timeout(const Duration(seconds: 10));

    if (res.statusCode != 200) {
      throw Exception(
          'Failed to fetch case audit ledger: HTTP ${res.statusCode} ${res.body}');
    }

    final data = jsonDecode(res.body) as Map<String, dynamic>;
    return CaseAuditResponse.fromJson(data);
  }

  Future<JwksResponse> getJwks() async {
    final url = Uri.parse('$_baseUrl/.well-known/jwks.json');
    final res = await _httpClient.get(url).timeout(const Duration(seconds: 8));

    if (res.statusCode != 200) {
      throw Exception(
          'Failed to fetch JWKS: HTTP ${res.statusCode} ${res.body}');
    }

    final data = jsonDecode(res.body) as Map<String, dynamic>;
    return JwksResponse.fromJson(data);
  }

  Future<RevokeTokenResponse> revokeToken(
    String tokenId, {
    required String caseId,
    required String reason,
    String revokedBy = 'compliance_officer',
  }) async {
    final url = Uri.parse('$_baseUrl/api/v1/trust/revoke');
    final body = jsonEncode({
      'token_id': tokenId,
      'case_id': caseId,
      'reason': reason,
      'revoked_by': revokedBy,
    });

    final res = await _httpClient.post(
      url,
      headers: {'Content-Type': 'application/json'},
      body: body,
    ).timeout(const Duration(seconds: 10));

    if (res.statusCode != 200) {
      throw Exception(
          'Failed to revoke token: HTTP ${res.statusCode} ${res.body}');
    }

    final data = jsonDecode(res.body) as Map<String, dynamic>;
    return RevokeTokenResponse.fromJson(data);
  }

  Future<List<RevocationRecord>> getRevocations() async {
    final url = Uri.parse('$_baseUrl/api/v1/trust/revocations');
    final res = await _httpClient.get(url).timeout(const Duration(seconds: 10));

    if (res.statusCode != 200) {
      throw Exception(
          'Failed to fetch revocations: HTTP ${res.statusCode} ${res.body}');
    }

    final data = jsonDecode(res.body) as Map<String, dynamic>;
    final list = data['revocations'] as List<dynamic>? ?? [];
    return list
        .map((e) => RevocationRecord.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<ListPoliciesResponse> getPolicies() async {
    final url = Uri.parse('$_baseUrl/api/v1/policies');
    final res = await _httpClient.get(url).timeout(const Duration(seconds: 10));

    if (res.statusCode != 200) {
      throw Exception(
          'Failed to fetch policies: HTTP ${res.statusCode} ${res.body}');
    }

    final data = jsonDecode(res.body) as Map<String, dynamic>;
    return ListPoliciesResponse.fromJson(data);
  }

  Future<UnderwritingPolicy> activatePolicy(String policyId) async {
    final url = Uri.parse('$_baseUrl/api/v1/policies/$policyId/activate');
    final res = await _httpClient.post(url).timeout(const Duration(seconds: 10));

    if (res.statusCode != 200) {
      throw Exception(
          'Failed to activate policy: HTTP ${res.statusCode} ${res.body}');
    }

    final data = jsonDecode(res.body) as Map<String, dynamic>;
    return UnderwritingPolicy.fromJson(data);
  }

  Future<UnderwritingPolicy> createPolicy(Map<String, dynamic> policyData) async {
    final url = Uri.parse('$_baseUrl/api/v1/policies');
    final res = await _httpClient.post(
      url,
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode(policyData),
    ).timeout(const Duration(seconds: 10));

    if (res.statusCode != 200 && res.statusCode != 201) {
      throw Exception(
          'Failed to create policy: HTTP ${res.statusCode} ${res.body}');
    }

    final data = jsonDecode(res.body) as Map<String, dynamic>;
    return UnderwritingPolicy.fromJson(data);
  }

  Future<List<WebhookEndpoint>> getWebhooks() async {
    final url = Uri.parse('$_baseUrl/api/v1/webhooks');
    final res = await _httpClient.get(url).timeout(const Duration(seconds: 10));

    if (res.statusCode != 200) {
      throw Exception(
          'Failed to fetch webhooks: HTTP ${res.statusCode} ${res.body}');
    }

    final data = jsonDecode(res.body) as Map<String, dynamic>;
    final list = (data['webhooks'] ?? data['endpoints']) as List<dynamic>? ?? [];
    return list
        .map((e) => WebhookEndpoint.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<WebhookEndpoint> createWebhook({
    required String url,
    List<String> events = const ['*'],
    String? secret,
  }) async {
    final endpointUrl = Uri.parse('$_baseUrl/api/v1/webhooks');
    final body = jsonEncode({
      'url': url,
      'events': events,
      if (secret != null && secret.isNotEmpty) 'secret': secret,
    });

    final res = await _httpClient.post(
      endpointUrl,
      headers: {'Content-Type': 'application/json'},
      body: body,
    ).timeout(const Duration(seconds: 10));

    if (res.statusCode != 201 && res.statusCode != 200) {
      throw Exception(
          'Failed to create webhook: HTTP ${res.statusCode} ${res.body}');
    }

    final data = jsonDecode(res.body) as Map<String, dynamic>;
    return WebhookEndpoint.fromJson(data);
  }

  Future<bool> deleteWebhook(String webhookId) async {
    final url = Uri.parse('$_baseUrl/api/v1/webhooks/$webhookId');
    final res = await _httpClient.delete(url).timeout(const Duration(seconds: 8));

    if (res.statusCode != 200 && res.statusCode != 204) {
      throw Exception(
          'Failed to delete webhook: HTTP ${res.statusCode} ${res.body}');
    }
    return true;
  }

  Future<WebhookDelivery> testWebhook(String webhookId) async {
    final url = Uri.parse('$_baseUrl/api/v1/webhooks/$webhookId/test');
    final res = await _httpClient.post(url).timeout(const Duration(seconds: 12));

    if (res.statusCode != 200) {
      throw Exception(
          'Failed to test webhook: HTTP ${res.statusCode} ${res.body}');
    }

    final data = jsonDecode(res.body) as Map<String, dynamic>;
    return WebhookDelivery.fromJson(data);
  }

  Future<List<WebhookDelivery>> getWebhookDeliveries({int limit = 50}) async {
    final url = Uri.parse('$_baseUrl/api/v1/webhooks/deliveries?limit=$limit');
    final res = await _httpClient.get(url).timeout(const Duration(seconds: 10));

    if (res.statusCode != 200) {
      throw Exception(
          'Failed to fetch webhook deliveries: HTTP ${res.statusCode} ${res.body}');
    }

    final data = jsonDecode(res.body) as Map<String, dynamic>;
    final list = data['deliveries'] as List<dynamic>? ?? [];
    return list
        .map((e) => WebhookDelivery.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Stream<WebSocketMessage> subscribeLenderFeed() {
    return _createWsStream(() => _config.wsLenderUrl);
  }

  Stream<WebSocketMessage> subscribeCase(String caseId) {
    return _createWsStream(() => _config.wsCaseUrl(caseId));
  }

  Stream<WebSocketMessage> _createWsStream(String Function() urlProvider) {
    late StreamController<WebSocketMessage> controller;
    WebSocketChannel? channel;
    Timer? reconnectTimer;
    bool isClosed = false;

    void connect() {
      if (isClosed) return;
      try {
        final uri = Uri.parse(urlProvider());
        channel = WebSocketChannel.connect(uri);

        channel!.stream.listen(
          (rawMsg) {
            try {
              final decoded = jsonDecode(rawMsg.toString()) as Map<String, dynamic>;
              final msg = WebSocketMessage.fromJson(decoded);
              controller.add(msg);
            } catch (_) {
              // Ignore malformed payloads
            }
          },
          onError: (_) {
            if (!isClosed) {
              reconnectTimer = Timer(const Duration(seconds: 3), connect);
            }
          },
          onDone: () {
            if (!isClosed) {
              reconnectTimer = Timer(const Duration(seconds: 3), connect);
            }
          },
          cancelOnError: true,
        );
      } catch (_) {
        if (!isClosed) {
          reconnectTimer = Timer(const Duration(seconds: 3), connect);
        }
      }
    }

    controller = StreamController<WebSocketMessage>.broadcast(
      onListen: () {
        connect();
      },
      onCancel: () {
        isClosed = true;
        reconnectTimer?.cancel();
        channel?.sink.close();
      },
    );

    return controller.stream;
  }
}
