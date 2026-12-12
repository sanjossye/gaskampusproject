import 'package:flutter/material.dart';

/// Palet warna resmi Admin GasKampus yang diselaraskan penuh dengan tema halaman Driver.
class AdminTheme {
  /// Warna aksen utama GasKampus (identik dengan Driver & Mahasiswa: Electric Lime).
  static const Color primary = Color(0xFFC0F637);

  /// Versi lime lebih gelap agar teks & ikon di atas permukaan terang tetap tajam dan terbaca.
  static const Color primaryDeep = Color(0xFF65A30D);

  /// Permukaan hero card gelap khas Driver (obsidian charcoal).
  static const Color heroDark = Color(0xFF1A1A1A);

  /// Latar belakang utama light & dark (identik dengan DriverHomeScreen).
  static const Color bgLight = Color(0xFFF7F8F5);
  static const Color bgDark = Color(0xFF1D2210);

  /// Permukaan kartu & bottom navigation bar (identik dengan DriverHomeScreen).
  static const Color cardLight = Colors.white;
  static const Color cardDark = Color(0xFF1E293B);
  static const Color navDark = Color(0xFF0F172A);

  /// Warna border halus.
  static const Color borderLight = Color(0xFFE2E8F0);
  static const Color borderDark = Color(0xFF334110);

  /// Warna teks utama, sekunder, dan teks di atas permukaan primary.
  static const Color textLight = Color(0xFF0F172A);
  static const Color textDark = Colors.white;
  static const Color textMutedLight = Color(0xFF64748B);
  static const Color textMutedDark = Color(0xFF94A3B8);
  static const Color onPrimary = Color(0xFF0F172A);

  static Color bg(bool isDark) => isDark ? bgDark : bgLight;
  static Color card(bool isDark) => isDark ? cardDark : cardLight;
  static Color border(bool isDark) => isDark ? borderDark : borderLight;
  static Color textPrimary(bool isDark) => isDark ? textDark : textLight;
  static Color textSecondary(bool isDark) =>
      isDark ? textMutedDark : textMutedLight;

  /// Warna aksen untuk teks/ikon di atas permukaan kartu:
  /// neon lime di dark mode, olive lime tegas di light mode.
  static Color accentText(bool isDark) => isDark ? primary : primaryDeep;

  /// Dekorasi standar kartu yang seragam dengan halaman Driver.
  static BoxDecoration cardDecoration(
    bool isDark, {
    double radius = 18,
    Color? borderColor,
    double borderWidth = 1,
  }) {
    return BoxDecoration(
      color: card(isDark),
      borderRadius: BorderRadius.circular(radius),
      border: Border.all(
        color: borderColor ?? border(isDark),
        width: borderWidth,
      ),
      boxShadow: [
        BoxShadow(
          color: Colors.black.withValues(alpha: isDark ? 0.18 : 0.04),
          blurRadius: 10,
          offset: const Offset(0, 3),
        ),
      ],
    );
  }
}

