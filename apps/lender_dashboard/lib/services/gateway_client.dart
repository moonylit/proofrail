import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:http/http.dart' as http;
import 'package:web_socket_channel/web_socket_channel.dart';
import '../config/api_config.dart';
import '../models/case_models.dart';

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
      return res.statusCode == 200;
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

    final streamedRes =
        await _httpClient.send(request).timeout(const Duration(seconds: 30));
    final res = await http.Response.fromStream(streamedRes);

    if (res.statusCode != 200) {
      throw Exception(
          'Failed to upload bank PDF: HTTP ${res.statusCode} ${res.body}');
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
