import 'package:flutter/foundation.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';
import 'screens/mobile_borrower_screen.dart';
import 'screens/workspace_shell.dart';
import 'theme/app_theme.dart';

void main() {
  runApp(const ProofRailLenderApp());
}

class ProofRailLenderApp extends StatelessWidget {
  const ProofRailLenderApp({super.key});

  static String? extractVerifyCaseId() {
    if (!kIsWeb) return null;
    final fragment = Uri.base.fragment;
    if (fragment.isNotEmpty) {
      final clean = fragment.startsWith('/') ? fragment : '/$fragment';
      final match = RegExp(r'^/verify/([^/?#]+)').firstMatch(clean);
      if (match != null) {
        return match.group(1);
      }
    }
    final path = Uri.base.path;
    if (path.isNotEmpty) {
      final match = RegExp(r'^/verify/([^/?#]+)').firstMatch(path);
      if (match != null) {
        return match.group(1);
      }
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final directCaseId = extractVerifyCaseId();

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
          final match = RegExp(r'^/verify/([^/?#]+)').firstMatch(clean);
          if (match != null) {
            final caseId = match.group(1)!;
            return MaterialPageRoute(
              builder: (_) => MobileBorrowerScreen(caseId: caseId),
              settings: settings,
            );
          }
        }
        return null;
      },
      home: directCaseId != null
          ? MobileBorrowerScreen(caseId: directCaseId)
          : const WorkspaceShell(),
    );
  }
}
