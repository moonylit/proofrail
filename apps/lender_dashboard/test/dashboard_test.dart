import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:lender_dashboard/models/case_models.dart';
import 'package:lender_dashboard/models/governance_models.dart';
import 'package:lender_dashboard/screens/borrower_portal_screen.dart';
import 'package:lender_dashboard/screens/case_detail_screen.dart';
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

  group('Backbone Models (Cashflow, Consistency, Policies, Ledger, Webhooks)', () {
    test('parses CashflowAnalysis and CircularTransfer', () {
      final json = {
        'circular_transfers': [
          {
            'counterparty': 'ABC Shell Corp',
            'credit_date': '2026-10-01',
            'debit_date': '2026-10-02',
            'credit_amount': 50000.0,
            'debit_amount': 49500.0,
            'gap_days': 1,
            'note': 'Circular round-trip detected',
          }
        ],
        'window_dressing_detected': true,
        'salary_reversal_detected': false,
        'total_inflow': 150000.0,
        'total_outflow': 140000.0,
        'round_trip_volume': 50000.0,
        'round_trip_ratio': 0.333,
        'cashflow_risk_score': 65.0,
        'verdict': 'BLOCK',
        'reasons': ['Circular transfers exceed threshold'],
      };

      final cf = CashflowAnalysis.fromJson(json);
      expect(cf.windowDressingDetected, isTrue);
      expect(cf.circularTransfers.length, 1);
      expect(cf.circularTransfers.first.counterparty, 'ABC Shell Corp');
      expect(cf.roundTripVolume, 50000.0);
      expect(cf.verdict, 'BLOCK');

      final enc = cf.toJson();
      expect(enc['verdict'], 'BLOCK');
      expect((enc['circular_transfers'] as List).length, 1);
    });

    test('parses CrossDocConsistency', () {
      final json = {
        'match_score': 42.5,
        'status': 'MISMATCH',
        'compared_sources': ['PAN: AARAV PATEL', 'BANK: VIKRAM SHARMA'],
        'reasons': ['Account holder name does not align with identity card'],
      };

      final cons = CrossDocConsistency.fromJson(json);
      expect(cons.matchScore, 42.5);
      expect(cons.status, 'MISMATCH');
      expect(cons.comparedSources.length, 2);
      expect(cons.reasons.first, contains('Account holder name'));
    });

    test('parses UnderwritingPolicy and PolicyRules', () {
      final json = {
        'policy_id': 'strict_nbfc',
        'name': 'Strict NBFC Profile',
        'description': 'Zero tolerance policy for NBFC lending',
        'is_active': true,
        'rules': {
          'min_pass_score': 80.0,
          'review_threshold': 60.0,
          'math_violation_penalty': 50.0,
          'whiteout_penalty': 40.0,
          'incremental_edit_penalty': 30.0,
          'repeat_submission_penalty': 50.0,
          'circular_cashflow_penalty': 40.0,
          'identity_mismatch_penalty': 45.0,
          'identity_partial_penalty': 20.0,
          'ela_anomaly_penalty': 30.0,
          'liveness_failed_penalty': 50.0,
          'moire_penalty': 25.0,
          'static_face_penalty': 30.0,
          'dpdp_noncompliant_penalty': 25.0,
        },
      };

      final policy = UnderwritingPolicy.fromJson(json);
      expect(policy.id, 'strict_nbfc');
      expect(policy.name, 'Strict NBFC Profile');
      expect(policy.isActive, isTrue);
      expect(policy.rules.minPassScore, 80.0);
      expect(policy.rules.mathViolationPenalty, 50.0);
    });

    test('parses Strict NBFC and Balanced Standard into DIFFERENT threshold values from real Rust policy JSON', () {
      final balancedJson = {
        'policy_id': 'balanced_standard',
        'name': 'Balanced Standard',
        'description': 'Balanced institutional risk scoring profile',
        'is_active': true,
        'rules': {
          'flag_threshold': 25.0,
          'block_threshold': 70.0,
          'weight_math_failure': 40.0,
          'weight_font_outlier': 25.0,
          'weight_metadata_tamper': 20.0,
          'weight_whiteout_or_incremental': 45.0,
          'weight_id_ela_tamper': 50.0,
          'weight_id_ela_suspicious': 25.0,
          'weight_liveness_spoof': 50.0,
          'weight_duplicate_hash': 60.0,
          'weight_circular_fraud': 45.0,
          'weight_circular_suspicious': 25.0,
          'weight_identity_mismatch': 55.0,
          'weight_identity_partial_mismatch': 20.0,
          'hard_block_on_math_failure': true,
          'hard_block_on_spoof': true,
          'hard_block_on_identity_mismatch': true,
        },
        'updated_at': '2026-11-25T00:00:00Z',
      };

      final strictJson = {
        'policy_id': 'strict_nbfc',
        'name': 'Strict NBFC Institutional',
        'description': 'Zero-tolerance institutional underwriting profile',
        'is_active': false,
        'rules': {
          'flag_threshold': 15.0,
          'block_threshold': 45.0,
          'weight_math_failure': 50.0,
          'weight_font_outlier': 35.0,
          'weight_metadata_tamper': 35.0,
          'weight_whiteout_or_incremental': 50.0,
          'weight_id_ela_tamper': 55.0,
          'weight_id_ela_suspicious': 35.0,
          'weight_liveness_spoof': 55.0,
          'weight_duplicate_hash': 65.0,
          'weight_circular_fraud': 50.0,
          'weight_circular_suspicious': 45.0,
          'weight_identity_mismatch': 60.0,
          'weight_identity_partial_mismatch': 40.0,
          'hard_block_on_math_failure': true,
          'hard_block_on_spoof': true,
          'hard_block_on_identity_mismatch': true,
        },
        'updated_at': '2026-11-25T00:00:00Z',
      };

      final balanced = UnderwritingPolicy.fromJson(balancedJson);
      final strict = UnderwritingPolicy.fromJson(strictJson);

      expect(balanced.rules.flagThreshold, 25.0);
      expect(balanced.rules.blockThreshold, 70.0);
      expect(balanced.rules.weightMathFailure, 40.0);
      expect(balanced.rules.weightCircularFraud, 45.0);

      expect(strict.rules.flagThreshold, 15.0);
      expect(strict.rules.blockThreshold, 45.0);
      expect(strict.rules.weightMathFailure, 50.0);
      expect(strict.rules.weightCircularFraud, 50.0);

      expect(strict.rules.flagThreshold, isNot(equals(balanced.rules.flagThreshold)));
      expect(strict.rules.blockThreshold, isNot(equals(balanced.rules.blockThreshold)));
      expect(strict.rules.weightMathFailure, isNot(equals(balanced.rules.weightMathFailure)));
      expect(strict.rules.weightIdElaTamper, isNot(equals(balanced.rules.weightIdElaTamper)));
    });

    test('parses real Rust verify-chain JSON with head_hash cleanly', () {
      final rustChainJson = {
        'valid': true,
        'total_entries': 27,
        'head_hash': 'f1e2d3c4b5a69788f1e2d3c4b5a69788f1e2d3c4b5a69788f1e2d3c4b5a69788',
        'broken_at_seq': null,
        'reason': null,
      };
      final parsed = ChainVerificationResult.fromJson(rustChainJson);
      expect(parsed.valid, isTrue);
      expect(parsed.totalEntries, 27);
      expect(parsed.headHash, 'f1e2d3c4b5a69788f1e2d3c4b5a69788f1e2d3c4b5a69788f1e2d3c4b5a69788');
      expect(parsed.verifiedAt, isNotEmpty);
    });

    test('parses ChainVerificationResult and CaseAuditResponse', () {
      final chainJson = {
        'valid': true,
        'total_entries': 14,
        'latest_hash': 'abcdef1234567890abcdef1234567890abcdef1234567890abcdef1234567890',
        'genesis_hash': 'GENESIS',
        'verified_at': '2026-11-24T18:00:00Z',
      };

      final chain = ChainVerificationResult.fromJson(chainJson);
      expect(chain.valid, isTrue);
      expect(chain.totalEntries, 14);

      final auditJson = {
        'case_id': 'case-001',
        'chain_valid': true,
        'total_entries': 2,
        'entries': [
          {
            'sequence': 1,
            'timestamp': '2026-11-24T10:00:00Z',
            'event_type': 'CASE_CREATED',
            'case_id': 'case-001',
            'payload_hash': 'hash1',
            'prev_hash': 'GENESIS',
            'entry_hash': 'hash2',
            'metadata': {'actor': 'lender'},
          }
        ],
      };

      final audit = CaseAuditResponse.fromJson(auditJson);
      expect(audit.chainValid, isTrue);
      expect(audit.entries.length, 1);
      expect(audit.entries.first.eventType, 'CASE_CREATED');
    });

    test('parses WebhookEndpoint and WebhookDelivery', () {
      final whJson = {
        'webhook_id': 'whk_123',
        'url': 'https://example.com/webhook',
        'events': ['*'],
        'active': true,
        'created_at': '2026-11-24T12:00:00Z',
        'secret': 'sec_abc123',
        'masked_secret': 'sec_****123',
      };

      final wh = WebhookEndpoint.fromJson(whJson);
      expect(wh.id, 'whk_123');
      expect(wh.url, 'https://example.com/webhook');
      expect(wh.secret, 'sec_abc123');
      expect(wh.maskedSecret, 'sec_****123');

      final delJson = {
        'delivery_id': 'del_456',
        'webhook_id': 'whk_123',
        'event': 'TRUST_TOKEN_ISSUED',
        'case_id': 'case-001',
        'response_code': 200,
        'success': true,
        'signature_header': 't=123,v1=abc',
        'delivered_at': '2026-11-24T12:01:00Z',
        'duration_ms': 18,
      };

      final del = WebhookDelivery.fromJson(delJson);
      expect(del.id, 'del_456');
      expect(del.endpointId, 'whk_123');
      expect(del.success, isTrue);
      expect(del.durationMs, 18);
    });

    test('parses RevocationRecord and VerifyTrustTokenResponse with revocation', () {
      final revJson = {
        'token_id': 'tok_789',
        'case_id': 'case-001',
        'reason': 'Secondary audit mismatch',
        'revoked_at': '2026-11-24T15:00:00Z',
        'revoked_by': 'compliance_officer',
      };

      final rev = RevocationRecord.fromJson(revJson);
      expect(rev.tokenId, 'tok_789');
      expect(rev.reason, 'Secondary audit mismatch');

      final verifyJson = {
        'valid': false,
        'issuer': 'ProofRail-Gateway-v1',
        'case_id': 'case-001',
        'verdict': 'BLOCK',
        'signed_at': '2026-11-24T10:00:00Z',
        'verification_notes': 'Token revoked by compliance',
        'token_id': 'tok_789',
        'key_id': 'proofrail-ed25519-v1',
        'policy_id': 'strict_nbfc',
        'revoked': true,
        'revocation_reason': 'Secondary audit mismatch',
        'revoked_at': '2026-11-24T15:00:00Z',
      };

      final verifyRes = VerifyTrustTokenResponse.fromJson(verifyJson);
      expect(verifyRes.isValid, isFalse);
      expect(verifyRes.revoked, isTrue);
      expect(verifyRes.revocationReason, 'Secondary audit mismatch');
      expect(verifyRes.policyId, 'strict_nbfc');
    });
  });

  group('WorkspaceShell Navigation Rail Rendering', () {
    testWidgets('renders focused 3-item Lender sidebar and switches cleanly',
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

      // Verify ONLY 3 Navigation Items
      expect(find.text('Cases'), findsOneWidget);
      expect(find.text('Verify Certificate'), findsOneWidget);
      expect(find.text('Settings'), findsOneWidget);
      expect(find.text('Analytics'), findsNothing);
      expect(find.text('Governance'), findsNothing);
      expect(find.text('Risk Rules'), findsNothing);

      // Verify initial view is Cases (Underwriting Queue)
      expect(find.text('UNDERWRITING QUEUE'), findsOneWidget);

      // Switch to Verify Certificate view
      await tester.tap(find.text('Verify Certificate'));
      await tester.pumpAndSettle();
      expect(find.text('Load Latest Case Certificate'), findsOneWidget);
      expect(find.text('Tamper 1 Char & Re-Verify'), findsOneWidget);

      // Switch to Settings view
      await tester.tap(find.text('Settings'));
      await tester.pumpAndSettle();
      expect(find.text('GATEWAY CONNECTIVITY & PAIRING'), findsOneWidget);

      // Switch back to Cases
      await tester.tap(find.text('Cases'));
      await tester.pumpAndSettle();
      expect(find.text('UNDERWRITING QUEUE'), findsOneWidget);
    });

    testWidgets('CaseDetailScreen removes borrower upload controls and exposes Borrower QR + Open Borrower Portal',
        (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final mockCase = Case(
        id: 'case-lender-1',
        borrowerId: 'BOR-300',
        borrowerName: 'Meera Nair',
        requestedAmount: 180000.0,
        createdAt: '2026-11-25T10:00:00Z',
        status: CaseStatus.pending,
        qrPayload: QrPayload(
          gatewayUrl: 'http://127.0.0.1:4000',
          caseId: 'case-lender-1',
          flashChallenge: ['#00FF00', '#0066FF', '#FF00AA'],
          expiresAt: '2026-11-26T10:00:00Z',
        ),
      );

      final client = MockClient((req) async {
        if (req.url.path.contains('/cases/case-lender-1')) {
          return http.Response(jsonEncode(mockCase.toJson()), 200);
        }
        return http.Response('{}', 404);
      });

      await tester.pumpWidget(
        MaterialApp(
          home: CaseDetailScreen(
            caseId: 'case-lender-1',
            initialCase: mockCase,
            gatewayClient: GatewayClient(httpClient: client),
          ),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.text('Borrower QR'), findsOneWidget);
      expect(find.text('Open Borrower Portal'), findsOneWidget);
      expect(find.text('Approve'), findsOneWidget);
      expect(find.text('Reject'), findsOneWidget);
      expect(find.text('Bank Statement & Math'), findsOneWidget);
      expect(find.text('ID Card & Privacy'), findsOneWidget);
      expect(find.text('Face Liveness'), findsOneWidget);
      expect(find.text('Trust Certificate'), findsOneWidget);

      // Verify lender cannot upload documents or run webcam on CaseDetailScreen
      expect(find.text('Upload Bank PDF'), findsNothing);
      expect(find.text('Upload ID Card'), findsNothing);
      expect(find.text('Live Webcam Liveness'), findsNothing);
      expect(find.text('Upload PDF'), findsNothing);
      expect(find.text('Upload ID'), findsNothing);
      expect(find.text('Start Webcam'), findsNothing);
    });
  });

  group('Dedicated Borrower Portal & QR URL Tests', () {
    test('parses qr_url and lan_url in QrPayload and Case', () {
      final json = {
        'gateway_url': 'http://10.176.203.34:4000',
        'case_id': 'test-case-123',
        'flash_challenge': ['#00FF00', '#0066FF', '#FF00AA'],
        'expires_at': '2026-11-25T12:00:00Z',
        'qr_url': 'http://10.176.203.34:4000/#/verify/test-case-123',
        'lan_url': 'http://10.176.203.34:4000',
      };
      final qr = QrPayload.fromJson(json);
      expect(qr.qrUrl, 'http://10.176.203.34:4000/#/verify/test-case-123');
      expect(qr.lanUrl, 'http://10.176.203.34:4000');
      expect(qr.toQrString(), 'http://10.176.203.34:4000/#/verify/test-case-123');

      final caseJson = {
        'id': 'test-case-123',
        'borrower_id': 'BOR-101',
        'borrower_name': 'Meera Joshi',
        'requested_amount': 75000.0,
        'created_at': '2026-11-25T01:00:00Z',
        'status': 'PENDING',
        'qr_payload': json,
        'lan_url': 'http://10.176.203.34:4000',
        'qr_url': 'http://10.176.203.34:4000/#/verify/test-case-123',
      };
      final c = Case.fromJson(caseJson);
      expect(c.qrUrl, 'http://10.176.203.34:4000/#/verify/test-case-123');
      expect(c.lanUrl, 'http://10.176.203.34:4000');
    });

    testWidgets('renders Case ID entry screen when opened without caseId (/#/borrower)',
        (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: BorrowerPortalScreen(
            gatewayClient: GatewayClient(
              httpClient: MockClient((_) async => http.Response('{}', 200)),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('PROOFRAIL'), findsOneWidget);
      expect(find.text('Secure Borrower Verification'), findsOneWidget);
      expect(find.text('Enter Verification Case ID'), findsOneWidget);
      expect(find.text('Start Verification'), findsOneWidget);
    });

    testWidgets('renders BorrowerPortalScreen with 3 steps and ZERO fraud scores or lender controls',
        (tester) async {
      final fraudCaseJson = {
        'id': 'test-case-borrower-1',
        'borrower_id': 'BOR-200',
        'borrower_name': 'Priya Verma',
        'requested_amount': 120000.0,
        'created_at': '2026-11-25T01:00:00Z',
        'status': 'VERDICT_READY',
        'verdict': 'BLOCK',
        'composite_score': 88.5,
        'qr_payload': {
          'gateway_url': 'http://127.0.0.1:4000',
          'case_id': 'test-case-borrower-1',
          'flash_challenge': ['#00FF00', '#0066FF', '#FF00AA'],
          'expires_at': '2026-11-25T12:00:00Z',
        },
        'pdf_report': {
          'case_id': 'test-case-borrower-1',
          'file_name': 'bank_statement.pdf',
          'sha256': 'abcd',
          'tampering_detected': true,
          'producer_check_passed': false,
          'pdf_producer': 'iLovePDF',
          'font_outliers': [],
          'math_audit_passed': false,
          'balance_rows': [],
          'annotated_pages': [],
          'risk_score': 88.5,
          'reasons': ['Font outlier detected'],
        },
      };

      final client = MockClient((req) async {
        if (req.url.path.contains('/health')) {
          return http.Response(
            jsonEncode({
              'status': 'ok',
              'lan_url': 'http://10.176.203.34:4000',
            }),
            200,
          );
        }
        if (req.url.path.contains('/cases/test-case-borrower-1')) {
          return http.Response(jsonEncode(fraudCaseJson), 200);
        }
        return http.Response('{"error":"not found"}', 404);
      });

      final gatewayClient = GatewayClient(httpClient: client);

      await tester.pumpWidget(
        MaterialApp(
          home: BorrowerPortalScreen(
            caseId: 'test-case-borrower-1',
            gatewayClient: gatewayClient,
          ),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.text('PROOFRAIL'), findsOneWidget);
      expect(find.text('Secure Borrower Verification'), findsOneWidget);
      expect(find.text('Application for Priya Verma'), findsOneWidget);
      expect(find.textContaining('test-case-borrower-1'), findsOneWidget);

      // Step 1 completed without leaking fraud flags
      expect(find.text('Bank Statement (PDF)'), findsOneWidget);
      expect(find.text('Bank Statement Uploaded'), findsOneWidget);

      // Step 2
      expect(find.text('Identity Document (Privacy-Protected)'), findsOneWidget);
      expect(find.text('Upload / Capture ID Photo'), findsOneWidget);

      // Step 3
      expect(find.text('3-Second Face Liveness Check'), findsOneWidget);
      expect(find.text('Start 3-Second Flash Check'), findsOneWidget);
      expect(find.text('Open in ProofRail Android App'), findsOneWidget);
      expect(find.text('Download Android App (.apk)'), findsOneWidget);
      expect(find.text('Upload 4 Selfie Frames Instead'), findsOneWidget);

      // Step 4 prompt
      expect(find.text('Complete all 3 steps above to submit your application.'),
          findsOneWidget);

      // Verify ZERO lender leaks or fraud indicators appear
      expect(find.textContaining('88.5'), findsNothing);
      expect(find.textContaining('iLovePDF'), findsNothing);
      expect(find.textContaining('Font outlier'), findsNothing);
      expect(find.text('Fraud Detected'), findsNothing);
      expect(find.text('Approve'), findsNothing);
      expect(find.text('Reject'), findsNothing);
    });
  });
}
