import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Semantic color palette supporting both Plaud-inspired obsidian dark mode
/// and crisp porcelain-paper light mode.
@immutable
class AppPalette extends ThemeExtension<AppPalette> {
  const AppPalette({
    required this.bg,
    required this.surface,
    required this.surfaceHigh,
    required this.surfaceElevated,
    required this.border,
    required this.borderSubtle,
    required this.textPrimary,
    required this.textSecondary,
    required this.textTertiary,
    required this.recordRed,
    required this.recordRedDeep,
    required this.emerald,
    required this.amber,
    required this.sky,
    required this.accent,
    required this.accentInk,
    required this.errorBg,
    required this.errorBorder,
    required this.errorText,
  });

  final Color bg;
  final Color surface;
  final Color surfaceHigh;
  final Color surfaceElevated;
  final Color border;
  final Color borderSubtle;

  final Color textPrimary;
  final Color textSecondary;
  final Color textTertiary;

  final Color recordRed;
  final Color recordRedDeep;
  final Color emerald;
  final Color amber;
  final Color sky;
  final Color accent;
  final Color accentInk;

  final Color errorBg;
  final Color errorBorder;
  final Color errorText;

  static const AppPalette dark = AppPalette(
    bg: Color(0xFF090A0D),
    surface: Color(0xFF12141A),
    surfaceHigh: Color(0xFF1A1D26),
    surfaceElevated: Color(0xFF222633),
    border: Color(0xFF252A36),
    borderSubtle: Color(0xFF191D27),
    textPrimary: Color(0xFFF4F5F8),
    textSecondary: Color(0xFF939AA9),
    textTertiary: Color(0xFF5D6475),
    recordRed: Color(0xFFEF3B39),
    recordRedDeep: Color(0xFFC81E24),
    emerald: Color(0xFF22C55E),
    amber: Color(0xFFF59E0B),
    sky: Color(0xFF38BDF8),
    accent: Color(0xFFECEFF6),
    accentInk: Color(0xFF0C0E13),
    errorBg: Color(0x1FEF3B39),
    errorBorder: Color(0x59EF3B39),
    errorText: Color(0xFFFFB4B4),
  );

  static const AppPalette light = AppPalette(
    bg: Color(0xFFF5F6F8),
    surface: Color(0xFFFFFFFF),
    surfaceHigh: Color(0xFFECEEF3),
    surfaceElevated: Color(0xFFE2E5EE),
    border: Color(0xFFD5DAE4),
    borderSubtle: Color(0xFFE6E9F0),
    textPrimary: Color(0xFF111318),
    textSecondary: Color(0xFF525A6B),
    textTertiary: Color(0xFF848C9C),
    recordRed: Color(0xFFDC2626),
    recordRedDeep: Color(0xFFB91C1C),
    emerald: Color(0xFF15803D),
    amber: Color(0xFFB45309),
    sky: Color(0xFF0369A1),
    accent: Color(0xFF14171F),
    accentInk: Color(0xFFFFFFFF),
    errorBg: Color(0xFFFEF2F2),
    errorBorder: Color(0xFFFECACA),
    errorText: Color(0xFF991B1B),
  );

  @override
  AppPalette copyWith({
    Color? bg,
    Color? surface,
    Color? surfaceHigh,
    Color? surfaceElevated,
    Color? border,
    Color? borderSubtle,
    Color? textPrimary,
    Color? textSecondary,
    Color? textTertiary,
    Color? recordRed,
    Color? recordRedDeep,
    Color? emerald,
    Color? amber,
    Color? sky,
    Color? accent,
    Color? accentInk,
    Color? errorBg,
    Color? errorBorder,
    Color? errorText,
  }) {
    return AppPalette(
      bg: bg ?? this.bg,
      surface: surface ?? this.surface,
      surfaceHigh: surfaceHigh ?? this.surfaceHigh,
      surfaceElevated: surfaceElevated ?? this.surfaceElevated,
      border: border ?? this.border,
      borderSubtle: borderSubtle ?? this.borderSubtle,
      textPrimary: textPrimary ?? this.textPrimary,
      textSecondary: textSecondary ?? this.textSecondary,
      textTertiary: textTertiary ?? this.textTertiary,
      recordRed: recordRed ?? this.recordRed,
      recordRedDeep: recordRedDeep ?? this.recordRedDeep,
      emerald: emerald ?? this.emerald,
      amber: amber ?? this.amber,
      sky: sky ?? this.sky,
      accent: accent ?? this.accent,
      accentInk: accentInk ?? this.accentInk,
      errorBg: errorBg ?? this.errorBg,
      errorBorder: errorBorder ?? this.errorBorder,
      errorText: errorText ?? this.errorText,
    );
  }

  @override
  AppPalette lerp(ThemeExtension<AppPalette>? other, double t) {
    if (other is! AppPalette) return this;
    return AppPalette(
      bg: Color.lerp(bg, other.bg, t)!,
      surface: Color.lerp(surface, other.surface, t)!,
      surfaceHigh: Color.lerp(surfaceHigh, other.surfaceHigh, t)!,
      surfaceElevated: Color.lerp(surfaceElevated, other.surfaceElevated, t)!,
      border: Color.lerp(border, other.border, t)!,
      borderSubtle: Color.lerp(borderSubtle, other.borderSubtle, t)!,
      textPrimary: Color.lerp(textPrimary, other.textPrimary, t)!,
      textSecondary: Color.lerp(textSecondary, other.textSecondary, t)!,
      textTertiary: Color.lerp(textTertiary, other.textTertiary, t)!,
      recordRed: Color.lerp(recordRed, other.recordRed, t)!,
      recordRedDeep: Color.lerp(recordRedDeep, other.recordRedDeep, t)!,
      emerald: Color.lerp(emerald, other.emerald, t)!,
      amber: Color.lerp(amber, other.amber, t)!,
      sky: Color.lerp(sky, other.sky, t)!,
      accent: Color.lerp(accent, other.accent, t)!,
      accentInk: Color.lerp(accentInk, other.accentInk, t)!,
      errorBg: Color.lerp(errorBg, other.errorBg, t)!,
      errorBorder: Color.lerp(errorBorder, other.errorBorder, t)!,
      errorText: Color.lerp(errorText, other.errorText, t)!,
    );
  }
}

extension AppPaletteContext on BuildContext {
  AppPalette get palette =>
      Theme.of(this).extension<AppPalette>() ?? AppPalette.dark;
}

ThemeData buildDarkTheme() => _buildTheme(Brightness.dark, AppPalette.dark);

ThemeData buildLightTheme() => _buildTheme(Brightness.light, AppPalette.light);

ThemeData _buildTheme(Brightness brightness, AppPalette p) {
  final isDark = brightness == Brightness.dark;
  final colorScheme = ColorScheme(
    brightness: brightness,
    primary: p.accent,
    onPrimary: p.accentInk,
    secondary: p.recordRed,
    onSecondary: Colors.white,
    surface: p.surface,
    onSurface: p.textPrimary,
    surfaceContainerHighest: p.surfaceHigh,
    outline: p.border,
    outlineVariant: p.borderSubtle,
    error: p.recordRed,
    onError: Colors.white,
  );

  final base = ThemeData(
    useMaterial3: true,
    brightness: brightness,
    colorScheme: colorScheme,
    scaffoldBackgroundColor: p.bg,
    canvasColor: p.bg,
    dividerColor: p.borderSubtle,
    extensions: [p],
  );

  return base.copyWith(
    appBarTheme: AppBarTheme(
      backgroundColor: p.bg,
      foregroundColor: p.textPrimary,
      elevation: 0,
      scrolledUnderElevation: 0,
      surfaceTintColor: Colors.transparent,
      centerTitle: false,
      systemOverlayStyle: isDark
          ? SystemUiOverlayStyle.light
          : SystemUiOverlayStyle.dark,
      titleTextStyle: TextStyle(
        color: p.textPrimary,
        fontSize: 20,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.4,
      ),
    ),
    cardTheme: CardThemeData(
      color: p.surface,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: p.borderSubtle),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: p.accent,
        foregroundColor: p.accentInk,
        disabledBackgroundColor: p.surfaceHigh,
        disabledForegroundColor: p.textTertiary,
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        textStyle: const TextStyle(
          fontSize: 15,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.1,
        ),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: p.textPrimary,
        side: BorderSide(color: p.border),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 13),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        textStyle: const TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w600,
        ),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: p.surfaceHigh,
      hintStyle: TextStyle(color: p.textTertiary, fontSize: 14),
      labelStyle: TextStyle(color: p.textSecondary, fontSize: 14),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: p.borderSubtle),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: p.borderSubtle),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: p.textSecondary, width: 1.2),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: p.surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: p.border),
      ),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: p.surface,
      surfaceTintColor: Colors.transparent,
      showDragHandle: true,
      dragHandleColor: p.border,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: isDark ? p.surfaceElevated : p.accent,
      contentTextStyle: TextStyle(
        color: isDark ? p.textPrimary : p.accentInk,
        fontSize: 14,
      ),
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: isDark ? p.border : Colors.transparent),
      ),
    ),
    textTheme: base.textTheme.copyWith(
      headlineMedium: TextStyle(
        color: p.textPrimary,
        fontSize: 26,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.7,
      ),
      titleLarge: TextStyle(
        color: p.textPrimary,
        fontSize: 20,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.4,
      ),
      titleMedium: TextStyle(
        color: p.textPrimary,
        fontSize: 16,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.2,
      ),
      bodyMedium: TextStyle(
        color: p.textPrimary,
        fontSize: 14.5,
        height: 1.5,
      ),
      bodySmall: TextStyle(
        color: p.textSecondary,
        fontSize: 13,
        height: 1.4,
      ),
      labelSmall: TextStyle(
        color: p.textTertiary,
        fontSize: 11,
        fontWeight: FontWeight.w600,
        letterSpacing: 1.1,
      ),
    ),
  );
}

String formatClock(Duration duration) {
  final totalSeconds = duration.inSeconds.clamp(0, 99 * 3600);
  final hours = totalSeconds ~/ 3600;
  final minutes = ((totalSeconds % 3600) ~/ 60).toString().padLeft(2, '0');
  final seconds = (totalSeconds % 60).toString().padLeft(2, '0');
  if (hours > 0) return '$hours:$minutes:$seconds';
  return '$minutes:$seconds';
}

String formatShortDateTime(DateTime dt, {DateTime? now}) {
  final current = now ?? DateTime.now();
  final today = DateTime(current.year, current.month, current.day);
  final target = DateTime(dt.year, dt.month, dt.day);
  final diffDays = today.difference(target).inDays;
  final time = _format12Hour(dt);
  if (diffDays == 0) return 'Today · $time';
  if (diffDays == 1) return 'Yesterday · $time';
  const months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  return '${months[dt.month - 1]} ${dt.day} · $time';
}

String formatDateGroup(DateTime dt, {DateTime? now}) {
  final current = now ?? DateTime.now();
  final today = DateTime(current.year, current.month, current.day);
  final target = DateTime(dt.year, dt.month, dt.day);
  final diffDays = today.difference(target).inDays;
  if (diffDays == 0) return 'TODAY';
  if (diffDays == 1) return 'YESTERDAY';
  const months = [
    'JAN',
    'FEB',
    'MAR',
    'APR',
    'MAY',
    'JUN',
    'JUL',
    'AUG',
    'SEP',
    'OCT',
    'NOV',
    'DEC',
  ];
  if (dt.year == current.year) {
    return '${months[dt.month - 1]} ${dt.day}';
  }
  return '${months[dt.month - 1]} ${dt.day}, ${dt.year}';
}

String formatFileSize(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(0)} KB';
  return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
}

String _format12Hour(DateTime dt) {
  final hour12 = dt.hour % 12 == 0 ? 12 : dt.hour % 12;
  final minute = dt.minute.toString().padLeft(2, '0');
  final period = dt.hour >= 12 ? 'PM' : 'AM';
  return '$hour12:$minute $period';
}
