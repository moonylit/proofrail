import 'package:flutter/foundation.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';
import 'screens/borrower_portal_screen.dart';
import 'screens/workspace_shell.dart';
import 'theme/app_theme.dart';

void main() {
  runApp(const ProofRailLenderApp());
}

class ProofRailLenderApp extends StatelessWidget {
  const ProofRailLenderApp({super.key});

  static ({bool isBorrowerPortal, String? caseId}) extractBorrowerRoute() {
    if (!kIsWeb) return (isBorrowerPortal: false, caseId: null);
    final candidates = [Uri.base.fragment, Uri.base.path];
    for (final raw in candidates) {
      if (raw.isEmpty) continue;
      final clean = raw.startsWith('/') ? raw : '/$raw';
      final verifyMatch = RegExp(r'^/verify/([^/?#]+)').firstMatch(clean);
      if (verifyMatch != null) {
        return (isBorrowerPortal: true, caseId: verifyMatch.group(1));
      }
      if (clean == '/borrower' || clean.startsWith('/borrower?')) {
        return (isBorrowerPortal: true, caseId: null);
      }
    }
    return (isBorrowerPortal: false, caseId: null);
  }

  @override
  Widget build(BuildContext context) {
    final initialRoute = extractBorrowerRoute();

    return MaterialApp(
      title: 'ProofRail — Lender Command Center',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        scaffoldBackgroundColor: AppColors.canvas,
        colorScheme: const ColorScheme.light(
          primary: AppColors.textPrimary,
          onPrimary: Colors.white,
          surface: AppColors.card,
          onSurface: AppColors.textPrimary,
        ),
        textTheme: GoogleFonts.jetBrainsMonoTextTheme(
          ThemeData.light().textTheme,
        ).apply(
          bodyColor: AppColors.textPrimary,
          displayColor: AppColors.textPrimary,
        ),
        dividerTheme: const DividerThemeData(
          color: AppColors.border,
          thickness: 1,
          space: 1,
        ),
        elevatedButtonTheme: ElevatedButtonThemeData(
          style: ElevatedButton.styleFrom(
            backgroundColor: AppColors.textPrimary,
            foregroundColor: Colors.white,
            elevation: 0,
            textStyle: GoogleFonts.jetBrainsMono(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: Colors.white,
            ),
          ),
        ),
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
            backgroundColor: AppColors.textPrimary,
            foregroundColor: Colors.white,
            textStyle: GoogleFonts.jetBrainsMono(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: Colors.white,
            ),
          ),
        ),
        snackBarTheme: SnackBarThemeData(
          backgroundColor: AppColors.textPrimary,
          contentTextStyle: GoogleFonts.jetBrainsMono(
            fontSize: 12,
            color: Colors.white,
          ),
        ),
      ),
      onGenerateRoute: (settings) {
        final name = settings.name;
        if (name != null) {
          final clean = name.startsWith('/#') ? name.substring(2) : name;
          final normalized = clean.startsWith('/') ? clean : '/$clean';
          final match = RegExp(r'^/verify/([^/?#]+)').firstMatch(normalized);
          if (match != null) {
            final caseId = match.group(1)!;
            return MaterialPageRoute(
              builder: (_) => BorrowerPortalScreen(caseId: caseId),
              settings: settings,
            );
          }
          if (normalized == '/borrower' || normalized.startsWith('/borrower?')) {
            return MaterialPageRoute(
              builder: (_) => const BorrowerPortalScreen(),
              settings: settings,
            );
          }
        }
        return null;
      },
      home: initialRoute.isBorrowerPortal
          ? BorrowerPortalScreen(caseId: initialRoute.caseId)
          : const WorkspaceShell(),
    );
  }
}
