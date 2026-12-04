import 'package:material_ui/material_ui.dart';

class RA {
  static const navy = Color(0xFF0E2A47);
  static const navyDeep = Color(0xFF071526);
  static const teal = Color(0xFF12A8B8);
  static const tealBright = Color(0xFF2EE6C9);
  static const tealSoft = Color(0xFFE3F6F7);
  static const amber = Color(0xFFC77D0A);
  static const amberSoft = Color(0xFFFDF3E1);
  static const red = Color(0xFFD14343);
  static const redSoft = Color(0xFFFCECEC);
  static const green = Color(0xFF0F9D6B);
  static const ink = Color(0xFF0F1B2A);
  static const muted = Color(0xFF66768A);
  static const line = Color(0xFFE4EAF0);
  static const bg = Color(0xFFF6F8FA);
  static const card = Colors.white;

  static const tealGradient = LinearGradient(colors: [tealBright, teal], begin: Alignment.topLeft, end: Alignment.bottomRight);
  static const navyGradient = LinearGradient(colors: [Color(0xFF14406A), navy, navyDeep], begin: Alignment.topRight, end: Alignment.bottomLeft);

  static ThemeData theme() {
    final base = ThemeData(
      useMaterial3: true,
      colorScheme: ColorScheme.fromSeed(seedColor: navy, primary: navy, secondary: teal, surface: bg),
      scaffoldBackgroundColor: bg,
      fontFamily: 'Inter',
    );
    return base.copyWith(
      textTheme: base.textTheme.apply(bodyColor: ink, displayColor: ink),
      appBarTheme: const AppBarTheme(
        backgroundColor: bg,
        foregroundColor: navy,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: TextStyle(fontFamily: 'Poppins', fontSize: 20, fontWeight: FontWeight.w600, color: navy),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: navy,
          foregroundColor: Colors.white,
          minimumSize: const Size.fromHeight(52),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
          textStyle: const TextStyle(fontFamily: 'Inter', fontWeight: FontWeight.w600, fontSize: 16),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: navy,
          minimumSize: const Size.fromHeight(48),
          side: const BorderSide(color: line, width: 1.5),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
          textStyle: const TextStyle(fontFamily: 'Inter', fontWeight: FontWeight.w600, fontSize: 15),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: Colors.white,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: line)),
        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: line, width: 1.5)),
        focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: teal, width: 1.5)),
      ),
      chipTheme: base.chipTheme.copyWith(
        selectedColor: tealSoft,
        side: const BorderSide(color: line),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: Colors.white,
        indicatorColor: tealSoft,
        elevation: 0,
        labelTextStyle: WidgetStateProperty.resolveWith((s) => TextStyle(
              fontSize: 12,
              fontWeight: s.contains(WidgetState.selected) ? FontWeight.w600 : FontWeight.w500,
              color: s.contains(WidgetState.selected) ? navy : muted,
            )),
        iconTheme: WidgetStateProperty.resolveWith((s) => IconThemeData(color: s.contains(WidgetState.selected) ? navy : muted)),
      ),
      snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating, backgroundColor: navy),
    );
  }
}

const heading = TextStyle(fontFamily: 'Poppins', fontWeight: FontWeight.w700, color: RA.navy);
