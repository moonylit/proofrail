import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';
import 'screens/dashboard_screen.dart';
import 'theme/app_theme.dart';

void main() {
  runApp(const ProofRailLenderApp());
}

class ProofRailLenderApp extends StatelessWidget {
  const ProofRailLenderApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'ProofRail — Lender Command Center',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        scaffoldBackgroundColor: AppColors.canvas,
        colorScheme: const ColorScheme.light(
          primary: AppColors.textPrimary,
          surface: AppColors.card,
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
      ),
      home: const DashboardScreen(),
    );
  }
}
