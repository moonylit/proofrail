import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:lender_dashboard/models/case_models.dart';
import 'package:lender_dashboard/screens/dashboard_screen.dart';
import 'package:lender_dashboard/screens/workspace_shell.dart';
import 'package:lender_dashboard/services/gateway_client.dart';

void main() {
  group('Case Models JSON Deserialization & Serialization', () {
    test('parses clean case payload accurately', () {
      final cleanJson = {
        'id': 'd3b07384-d113-46fb-a0ef-2fcb0fa8ffb0',
        'borrower_id': 'BOR-1001',
        'borrower_name': 'Aarav Patel',
        'requested_amount': 250000.0,
        'created_at': '2026-11-24T10:00:00Z',
        'status': 'VERDICT_READY',
        'verdict': 'ALLOW',
        'composite_score': 5.2,
        'qr_payload': {
          'gateway_url': 'http://localhost:4000',
          'case_id': 'd3b07384-d113-46fb-a0ef-2fcb0fa8ffb0',
          'flash_challenge': ['#00FF00', '#0066FF', '#FF00AA'],
          'expires_at': '2026-11-25T10:00:00Z',
        },
        'pdf_report': {
          'case_id': 'd3b07384-d113-46fb-a0ef-2fcb0fa8ffb0',
          'file_name': 'clean_statement.pdf',
          'sha256': 'e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855',
          'tampering_detected': false,
          'producer_check_passed': true,
          'pdf_producer': 'ReportLab 3.5.21',
          'font_outliers': [],
          'math_audit_passed': true,
          'balance_rows': [
            {
              'row_index': 1,
              'date': '2026-10-01',
              'description': 'SALARY CREDIT',
              'amount': 85000.0,
              'transaction_type': 'CREDIT',
              'previous_balance': 15000.0,
              'calculated_balance': 100000.0,
              'reported_balance': 100000.0,
              'discrepancy': 0.0,
              'is_math_valid': true,
            }
          ],
          'annotated_pages': ['/static/clean_p1.png'],
          'risk_score': 2.0,
        },
        'liveness_report': {
          'case_id': 'd3b07384-d113-46fb-a0ef-2fcb0fa8ffb0',
          'passed': true,
          'face_detected': true,
          'reflection_confidence': 0.96,
          'expected_sequence': ['#00FF00', '#0066FF', '#FF00AA'],
          'detected_sequence': ['#00FF00', '#0066FF', '#FF00AA'],
          'risk_score': 4.0,
        },
        'id_report': {
          'case_id': 'd3b07384-d113-46fb-a0ef-2fcb0fa8ffb0',
          'sha256': 'abcd1234abcd1234abcd1234abcd1234abcd1234abcd1234abcd1234abcd1234',
          'dpdp_compliant': true,
          'masked_attributes': ['AADHAAR_FIRST_8_DIGITS'],
          'face_preserved': true,
        },
        'trust_token': {
          'header': {'alg': 'Ed25519', 'typ': 'PROOFRAIL-ATT'},
          'payload': {
            'issuer': 'ProofRail-Gateway-v1',
            'case_id': 'd3b07384-d113-46fb-a0ef-2fcb0fa8ffb0',
            'borrower_id': 'BOR-1001',
            'issued_at': '2026-11-24T10:05:00Z',
            'verdict': 'ALLOW',
            'composite_score': 5.2,
            'checks': {
              'pdf_forensics': {
                'status': 'PASSED',
                'producer_match': true,
                'outliers_count': 0,
              },
              'balance_audit': {
                'status': 'PASSED',
                'rows_evaluated': 1,
                'math_violations': 0,
              },
              'id_redaction': {
                'status': 'PASSED',
                'dpdp_redacted': true,
              },
              'liveness': {
                'status': 'PASSED',
                'sequence_verified': true,
                'confidence': 0.96,
              },
            },
            'data_hashes': {
              'pdf_sha256': 'e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855',
              'id_card_sha256': 'abcd1234abcd1234abcd1234abcd1234abcd1234abcd1234abcd1234abcd1234',
              'liveness_sha256': '111122223333444455556666777788889999aaaabbbbccccddddeeeeffff0000',
            },
          },
          'signature': 'deadbeef0123456789abcdef',
          'public_key': 'feedface0123456789abcdef',
        },
      };

      final parsed = Case.fromJson(cleanJson);
      expect(parsed.id, 'd3b07384-d113-46fb-a0ef-2fcb0fa8ffb0');
      expect(parsed.borrowerName, 'Aarav Patel');
      expect(parsed.requestedAmount, 250000.0);
      expect(parsed.verdict, RiskVerdict.allow);
      expect(parsed.status, CaseStatus.verdictReady);
      expect(parsed.pdfReport!.tamperingDetected, isFalse);
      expect(parsed.pdfReport!.mathAuditPassed, isTrue);
      expect(parsed.pdfReport!.balanceRows.first.isMathValid, isTrue);
      expect(parsed.livenessReport!.passed, isTrue);
      expect(parsed.idReport!.dpdpCompliant, isTrue);
      expect(parsed.trustToken!.header.alg, 'Ed25519');

      final encoded = parsed.toJson();
      expect(encoded['status'], 'VERDICT_READY');
      expect(encoded['verdict'], 'ALLOW');
    });

    test('parses tampered case payload with font outliers and balance discrepancies', () {
      final tamperedJson = {
        'id': 'f7a8b9c0-1122-3344-5566-778899aabbcc',
        'borrower_id': 'BOR-9999',
        'borrower_name': 'Vikram Fraudster',
        'requested_amount': 500000.0,
        'created_at': '2026-11-24T11:00:00Z',
        'status': 'VERDICT_READY',
        'verdict': 'BLOCK',
        'composite_score': 94.5,
        'qr_payload': {
          'gateway_url': 'http://localhost:4000',
          'case_id': 'f7a8b9c0-1122-3344-5566-778899aabbcc',
          'flash_challenge': ['#00FF00', '#0066FF', '#FF00AA'],
          'expires_at': '2026-11-25T11:00:00Z',
        },
        'pdf_report': {
          'case_id': 'f7a8b9c0-1122-3344-5566-778899aabbcc',
          'file_name': 'tampered_statement.pdf',
          'sha256': '9999c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855',
          'tampering_detected': true,
          'producer_check_passed': false,
          'pdf_producer': 'iText 7.1.15',
          'font_outliers': [
            {
              'page': 1,
              'font_name': 'Helvetica-Bold',
              'font_size': 11.2,
              'bbox': [120.0, 450.0, 230.0, 465.0],
              'text': '95,000.00',
            }
          ],
          'math_audit_passed': false,
          'balance_rows': [
            {
              'row_index': 1,
              'date': '2026-10-15',
              'description': 'SALARY CREDIT - FORGED',
              'amount': 95000.0,
              'transaction_type': 'CREDIT',
              'previous_balance': 15000.0,
              'calculated_balance': 110000.0,
              'reported_balance': 190000.0,
              'discrepancy': 80000.0,
              'is_math_valid': false,
            }
          ],
          'annotated_pages': ['/static/tampered_p1.png'],
          'risk_score': 95.0,
          'verdict': 'BLOCK',
        },
      };

      final parsed = Case.fromJson(tamperedJson);
      expect(parsed.verdict, RiskVerdict.block);
      expect(parsed.compositeScore, 94.5);
      expect(parsed.pdfReport!.tamperingDetected, isTrue);
      expect(parsed.pdfReport!.mathAuditPassed, isFalse);
      expect(parsed.pdfReport!.fontOutliers.length, 1);
      expect(parsed.pdfReport!.fontOutliers.first.fontName, 'Helvetica-Bold');
      expect(parsed.pdfReport!.fontOutliers.first.text, '95,000.00');
      expect(parsed.pdfReport!.balanceRows.first.discrepancy, 80000.0);
      expect(parsed.pdfReport!.balanceRows.first.isMathValid, isFalse);
    });
  });

  group('DashboardScreen Widget Rendering', () {
    testWidgets('renders KPI cards, toolbar filters, and queue table cleanly',
        (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final mockCase = Case(
        id: '12345678-1234-1234-1234-123456789abc',
        borrowerId: 'BOR-7721',
        borrowerName: 'Aditya Verma',
        requestedAmount: 250000.0,
        createdAt: '2026-11-24T12:00:00Z',
        status: CaseStatus.verdictReady,
        verdict: RiskVerdict.allow,
        compositeScore: 12.0,
        qrPayload: QrPayload(
          gatewayUrl: 'http://localhost:4000',
          caseId: '12345678-1234-1234-1234-123456789abc',
          flashChallenge: ['#00FF00', '#0066FF', '#FF00AA'],
          expiresAt: '2026-11-25T12:00:00Z',
        ),
      );

      final mockHttpClient = MockClient((request) async {
        if (request.url.path == '/health') {
          return http.Response(jsonEncode({'status': 'ok'}), 200);
        }
        if (request.url.path == '/cases') {
          return http.Response(
            jsonEncode({
              'cases': [mockCase.toJson()],
              'total': 1,
            }),
            200,
          );
        }
        return http.Response('Not Found', 404);
      });

      final client = GatewayClient(httpClient: mockHttpClient);

      await tester.pumpWidget(
        MaterialApp(
          home: DashboardScreen(gatewayClient: client),
        ),
      );

      await tester.pumpAndSettle();

      // Verify Screen Header
      expect(find.text('UNDERWRITING QUEUE'), findsOneWidget);
      expect(find.byKey(const Key('new_loan_case_button')), findsOneWidget);

      // Verify KPI Cards
      expect(find.text('TOTAL CASES'), findsOneWidget);
      expect(find.text('VERIFIED (ALLOW)'), findsOneWidget);
      expect(find.text('FLAGGED (REVIEW)'), findsOneWidget);
      expect(find.text('BLOCKED (FRAUD)'), findsOneWidget);

      // Verify Filter Pills in Toolbar
      expect(find.text('ALL'), findsOneWidget);
      expect(find.text('ALLOW'), findsNWidgets(2)); // Filter pill + row verdict badge
      expect(find.text('FLAG'), findsOneWidget);
      expect(find.text('BLOCK'), findsOneWidget);
      expect(find.text('PENDING REVIEW'), findsOneWidget);

      // Verify Queue Table Row Data
      expect(find.text('Aditya Verma'), findsOneWidget);
      expect(find.text('BOR-7721'), findsOneWidget);
      expect(find.text('Inspect'), findsOneWidget);

      // Test Search query filtering
      await tester.enterText(find.byType(TextField), 'Aditya');
      await tester.pumpAndSettle();
      expect(find.text('Aditya Verma'), findsOneWidget);

      // Test Search query yielding empty state
      await tester.enterText(find.byType(TextField), 'Nonexistent');
      await tester.pumpAndSettle();
      expect(find.text('No matching cases found'), findsOneWidget);
    });
  });

  group('WorkspaceShell Navigation Rail Rendering', () {
    testWidgets('renders ProofRail sidebar and switches between 4 views',
        (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final mockCase = Case(
        id: '12345678-1234-1234-1234-123456789abc',
        borrowerId: 'BOR-7721',
        borrowerName: 'Aditya Verma',
        requestedAmount: 250000.0,
        createdAt: '2026-11-24T12:00:00Z',
        status: CaseStatus.verdictReady,
        verdict: RiskVerdict.allow,
        compositeScore: 12.0,
        qrPayload: QrPayload(
          gatewayUrl: 'http://localhost:4000',
          caseId: '12345678-1234-1234-1234-123456789abc',
          flashChallenge: ['#00FF00', '#0066FF', '#FF00AA'],
          expiresAt: '2026-11-25T12:00:00Z',
        ),
      );

      final mockHttpClient = MockClient((request) async {
        if (request.url.path == '/health') {
          return http.Response(jsonEncode({'status': 'ok'}), 200);
        }
        if (request.url.path == '/cases') {
          return http.Response(
            jsonEncode({'cases': [mockCase.toJson()], 'total': 1}),
            200,
          );
        }
        return http.Response('Not Found', 404);
      });

      final client = GatewayClient(httpClient: mockHttpClient);

      await tester.pumpWidget(
        MaterialApp(
          home: WorkspaceShell(gatewayClient: client),
        ),
      );

      await tester.pumpAndSettle();

      // Verify ProofRail Brand Header in Sidebar
      expect(find.text('PROOFRAIL'), findsOneWidget);
      expect(find.text('UNDERWRITING CONSOLE'), findsOneWidget);

      // Verify 4 Navigation Items
      expect(find.text('Cases'), findsOneWidget);
      expect(find.text('Analytics'), findsOneWidget);
      expect(find.text('Trust Verifier'), findsOneWidget);
      expect(find.text('Settings'), findsOneWidget);

      // Verify initial view is Cases (Underwriting Queue)
      expect(find.text('UNDERWRITING QUEUE'), findsOneWidget);

      // Switch to Analytics view
      await tester.tap(find.text('Analytics'));
      await tester.pumpAndSettle();
      expect(find.text('PORTFOLIO FRAUD INTELLIGENCE'), findsOneWidget);

      // Switch to Trust Verifier view
      await tester.tap(find.text('Trust Verifier'));
      await tester.pumpAndSettle();
      expect(find.text('STANDALONE TRUST TOKEN AUDITOR'), findsOneWidget);
      expect(find.text('Verify Ed25519 Signature'), findsOneWidget);

      // Switch to Settings view
      await tester.tap(find.text('Settings'));
      await tester.pumpAndSettle();
      expect(find.text('GATEWAY CONNECTIVITY & PAIRING'), findsOneWidget);

      // Switch back to Cases
      await tester.tap(find.text('Cases'));
      await tester.pumpAndSettle();
      expect(find.text('UNDERWRITING QUEUE'), findsOneWidget);
    });
  });
}
