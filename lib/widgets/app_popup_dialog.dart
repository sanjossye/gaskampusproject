import 'package:flutter/material.dart';
import '../services/wallet_service.dart';

/// Utilitas Pop-Up formal di tengah layar (pengganti SnackBar sederhana)
/// untuk informasi, konfirmasi (mis. Keluar Akun, Bahasa), dan Bukti Transaksi Keuangan.
class AppPopupDialog {
  static const Color _kPrimary = Color(0xFFC0F637);
  static const Color _kPrimaryDeep = Color(0xFF65A30D);
  static const Color _kSuccess = Color(0xFF16A34A);
  static const Color _kWarning = Color(0xFFD97706);
  static const Color _kError = Color(0xFFDC2626);
  static const Color _kDarkCard = Color(0xFF1C2414);

  /// Pop-up sukses formal di tengah layar.
  static Future<void> showSuccess(
    BuildContext context, {
    String title = 'Berhasil',
    required String message,
    IconData icon = Icons.check_circle_rounded,
    String buttonText = 'Oke',
  }) {
    return showInfo(
      context,
      title: title,
      message: message,
      icon: icon,
      accentColor: _kSuccess,
      buttonText: buttonText,
    );
  }

  /// Pop-up peringatan formal di tengah layar.
  static Future<void> showWarning(
    BuildContext context, {
    String title = 'Perhatian',
    required String message,
    IconData icon = Icons.warning_amber_rounded,
    String buttonText = 'Mengerti',
  }) {
    return showInfo(
      context,
      title: title,
      message: message,
      icon: icon,
      accentColor: _kWarning,
      buttonText: buttonText,
    );
  }

  /// Pop-up kendala / error formal di tengah layar.
  static Future<void> showError(
    BuildContext context, {
    String title = 'Terjadi Kendala',
    required String message,
    IconData icon = Icons.error_outline_rounded,
    String buttonText = 'Tutup',
  }) {
    return showInfo(
      context,
      title: title,
      message: message,
      icon: icon,
      accentColor: _kError,
      buttonText: buttonText,
    );
  }

  /// Pop-up pembaruan status pesanan / navigasi driver dengan badge resmi.
  static Future<void> showStatusUpdate(
    BuildContext context, {
    required String title,
    required String message,
    String badgeText = 'STATUS DIPERBARUI',
    IconData icon = Icons.verified_rounded,
    Color? accentColor,
    String? highlightLabel,
    String? highlightValue,
    String buttonText = 'Lanjutkan',
  }) async {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark ? _kDarkCard : Colors.white;
    final surfaceBg =
        isDark ? const Color(0xFF13190D) : const Color(0xFFF8FAFC);
    final border = isDark ? const Color(0xFF2A3518) : const Color(0xFFE2E8F0);
    final tp = isDark ? Colors.white : const Color(0xFF0F172A);
    final ts = isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B);
    final accent = accentColor ?? _kSuccess;

    await showDialog<void>(
      context: context,
      barrierDismissible: true,
      builder: (ctx) => Dialog(
        backgroundColor: cardBg,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(26),
          side: BorderSide(color: accent.withValues(alpha: 0.35), width: 1.2),
        ),
        insetPadding: const EdgeInsets.symmetric(horizontal: 26, vertical: 24),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 24, 24, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 62,
                height: 62,
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.14),
                  shape: BoxShape.circle,
                ),
                child: Icon(icon, color: accent, size: 32),
              ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.13),
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Text(
                  badgeText.toUpperCase(),
                  style: TextStyle(
                    color: accent,
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.8,
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Text(
                title,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: tp,
                  fontSize: 18,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                message,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: ts,
                  fontSize: 13.5,
                  height: 1.45,
                ),
              ),
              if (highlightValue != null &&
                  highlightValue.trim().isNotEmpty) ...[
                const SizedBox(height: 14),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                  decoration: BoxDecoration(
                    color: surfaceBg,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: border),
                  ),
                  child: Column(
                    children: [
                      if (highlightLabel != null &&
                          highlightLabel.trim().isNotEmpty) ...[
                        Text(
                          highlightLabel.toUpperCase(),
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: ts,
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.6,
                          ),
                        ),
                        const SizedBox(height: 4),
                      ],
                      Text(
                        highlightValue,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: accent,
                          fontSize: 18,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                height: 46,
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: _kPrimary,
                    foregroundColor: const Color(0xFF0A0F02),
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  onPressed: () => Navigator.of(ctx).pop(),
                  child: Text(
                    buttonText,
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 14,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Pop-up khusus "Pesanan Selesai" formal (GasRide, GasMakan, GasTitip).
  static Future<void> showOrderCompleted(
    BuildContext context, {
    required String title,
    required String message,
    String badgeText = 'PESANAN SELESAI',
    String? amountLabel,
    String? amountCaption,
    String buttonText = 'Selesai',
  }) {
    return showStatusUpdate(
      context,
      badgeText: badgeText,
      title: title,
      message: message,
      icon: Icons.task_alt_rounded,
      accentColor: _kSuccess,
      highlightLabel: amountCaption,
      highlightValue: amountLabel,
      buttonText: buttonText,
    );
  }

  /// Pop-up informasi formal di tengah layar dengan 1 tombol aksi.
  static Future<void> showInfo(
    BuildContext context, {
    required String title,
    required String message,
    IconData icon = Icons.info_outline_rounded,
    Color? accentColor,
    String buttonText = 'Mengerti',
  }) async {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark ? _kDarkCard : Colors.white;
    final tp = isDark ? Colors.white : const Color(0xFF0F172A);
    final ts = isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B);
    final accent = accentColor ?? _kPrimaryDeep;

    await showDialog<void>(
      context: context,
      barrierDismissible: true,
      builder: (ctx) => Dialog(
        backgroundColor: cardBg,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        insetPadding: const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 26, 24, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 58,
                height: 58,
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.14),
                  shape: BoxShape.circle,
                ),
                child: Icon(icon, color: accent, size: 30),
              ),
              const SizedBox(height: 16),
              Text(
                title,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: tp,
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                message,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: ts,
                  fontSize: 13.5,
                  height: 1.45,
                ),
              ),
              const SizedBox(height: 22),
              SizedBox(
                width: double.infinity,
                height: 46,
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: _kPrimary,
                    foregroundColor: const Color(0xFF0A0F02),
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  onPressed: () => Navigator.of(ctx).pop(),
                  child: Text(
                    buttonText,
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 14,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Pop-up konfirmasi formal di tengah layar dengan tombol Batal & Konfirmasi.
  static Future<bool> showConfirm(
    BuildContext context, {
    required String title,
    required String message,
    IconData icon = Icons.help_outline_rounded,
    Color? accentColor,
    String confirmText = 'Ya, Lanjutkan',
    String cancelText = 'Batal',
    bool isDanger = false,
  }) async {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark ? _kDarkCard : Colors.white;
    final tp = isDark ? Colors.white : const Color(0xFF0F172A);
    final ts = isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B);
    final accent = accentColor ?? (isDanger ? Colors.redAccent : _kPrimaryDeep);

    final result = await showDialog<bool>(
      context: context,
      barrierDismissible: true,
      builder: (ctx) => Dialog(
        backgroundColor: cardBg,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        insetPadding: const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 26, 24, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 58,
                height: 58,
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.14),
                  shape: BoxShape.circle,
                ),
                child: Icon(icon, color: accent, size: 30),
              ),
              const SizedBox(height: 16),
              Text(
                title,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: tp,
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                message,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: ts,
                  fontSize: 13.5,
                  height: 1.45,
                ),
              ),
              const SizedBox(height: 22),
              Row(
                children: [
                  Expanded(
                    child: SizedBox(
                      height: 46,
                      child: OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: ts,
                          side: BorderSide(
                            color: isDark
                                ? Colors.white24
                                : const Color(0xFFCBD5E1),
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        onPressed: () => Navigator.of(ctx).pop(false),
                        child: Text(
                          cancelText,
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: SizedBox(
                      height: 46,
                      child: ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor:
                              isDanger ? Colors.redAccent : _kPrimary,
                          foregroundColor: isDanger
                              ? Colors.white
                              : const Color(0xFF0A0F02),
                          elevation: 0,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        onPressed: () => Navigator.of(ctx).pop(true),
                        child: Text(
                          confirmText,
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    return result == true;
  }

  /// Tampilan Bukti Transaksi Keuangan resmi (Top Up / Penarikan Saldo GasPay).
  static Future<void> showFinancialReceipt(
    BuildContext context, {
    required String title,
    required String transactionType,
    required int amount,
    required int resultingBalance,
    required String method,
    String? providerOrBank,
    String? accountNumber,
    String? referenceCode,
    DateTime? timestamp,
    int adminFee = 0,
    bool isCredit = true,
  }) async {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark ? _kDarkCard : Colors.white;
    final surfaceBg =
        isDark ? const Color(0xFF13190D) : const Color(0xFFF8FAFC);
    final border = isDark ? const Color(0xFF2A3518) : const Color(0xFFE2E8F0);
    final tp = isDark ? Colors.white : const Color(0xFF0F172A);
    final ts = isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B);
    final dt = timestamp ?? DateTime.now();
    final ref = (referenceCode != null && referenceCode.trim().isNotEmpty)
        ? referenceCode.trim()
        : 'GK-${dt.year}${dt.month.toString().padLeft(2, '0')}${dt.day.toString().padLeft(2, '0')}-${dt.millisecondsSinceEpoch.toString().substring(7)}';

    const months = [
      '',
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'Mei',
      'Jun',
      'Jul',
      'Agu',
      'Sep',
      'Okt',
      'Nov',
      'Des',
    ];
    final dateStr =
        '${dt.day} ${months[dt.month]} ${dt.year}, ${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')} WIB';
    final sign = isCredit ? '+' : '-';

    await showDialog<void>(
      context: context,
      barrierDismissible: true,
      builder: (ctx) => Dialog(
        backgroundColor: cardBg,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(26)),
        insetPadding: const EdgeInsets.symmetric(horizontal: 22, vertical: 24),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(22, 24, 22, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Header status resmi
              Container(
                width: 64,
                height: 64,
                decoration: BoxDecoration(
                  color: const Color(0xFF16A34A).withValues(alpha: 0.14),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.verified_rounded,
                  color: Color(0xFF16A34A),
                  size: 36,
                ),
              ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: const Color(0xFF16A34A).withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(99),
                ),
                child: const Text(
                  'BUKTI TRANSAKSI RESMI · BERHASIL',
                  style: TextStyle(
                    color: Color(0xFF16A34A),
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.8,
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Text(
                title,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: tp,
                  fontSize: 18,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                dateStr,
                style: TextStyle(color: ts, fontSize: 12),
              ),
              const SizedBox(height: 18),

              // Nominal utama
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  vertical: 16,
                  horizontal: 16,
                ),
                decoration: BoxDecoration(
                  color: const Color(0xFF1A1A1A),
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(
                    color: _kPrimary.withValues(alpha: 0.45),
                  ),
                ),
                child: Column(
                  children: [
                    Text(
                      transactionType.toUpperCase(),
                      style: const TextStyle(
                        color: Colors.white60,
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 1.0,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '$sign Rp ${WalletService.formatRupiah(amount)}',
                      style: const TextStyle(
                        color: _kPrimary,
                        fontSize: 26,
                        fontWeight: FontWeight.w900,
                        letterSpacing: -0.5,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),

              // Rincian bukti transaksi
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: surfaceBg,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: border),
                ),
                child: Column(
                  children: [
                    _receiptRow('No. Referensi', ref, tp, ts, mono: true),
                    Divider(height: 18, color: border),
                    _receiptRow('Jenis Transaksi', transactionType, tp, ts),
                    const SizedBox(height: 8),
                    _receiptRow('Metode', method, tp, ts),
                    if (providerOrBank != null &&
                        providerOrBank.trim().isNotEmpty) ...[
                      const SizedBox(height: 8),
                      _receiptRow(
                        'Bank / E-Wallet',
                        providerOrBank.trim(),
                        tp,
                        ts,
                      ),
                    ],
                    if (accountNumber != null &&
                        accountNumber.trim().isNotEmpty) ...[
                      const SizedBox(height: 8),
                      _receiptRow(
                        'No. Rekening / HP',
                        accountNumber.trim(),
                        tp,
                        ts,
                      ),
                    ],
                    const SizedBox(height: 8),
                    _receiptRow(
                      'Biaya Admin',
                      adminFee == 0
                          ? 'Gratis (Rp 0)'
                          : 'Rp ${WalletService.formatRupiah(adminFee)}',
                      tp,
                      ts,
                    ),
                    Divider(height: 18, color: border),
                    _receiptRow(
                      'Saldo Akhir GasPay',
                      'Rp ${WalletService.formatRupiah(resultingBalance)}',
                      tp,
                      ts,
                      highlight: true,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),
              SizedBox(
                width: double.infinity,
                height: 48,
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: _kPrimary,
                    foregroundColor: const Color(0xFF0A0F02),
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  onPressed: () => Navigator.of(ctx).pop(),
                  icon: const Icon(Icons.check_circle_outline_rounded, size: 20),
                  label: const Text(
                    'Selesai & Simpan Bukti',
                    style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  static Widget _receiptRow(
    String label,
    String value,
    Color tp,
    Color ts, {
    bool highlight = false,
    bool mono = false,
  }) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          flex: 4,
          child: Text(
            label,
            style: TextStyle(color: ts, fontSize: 12),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          flex: 6,
          child: Text(
            value,
            textAlign: TextAlign.right,
            style: TextStyle(
              color: highlight ? _kPrimaryDeep : tp,
              fontSize: highlight ? 13.5 : 12.5,
              fontWeight: highlight ? FontWeight.w800 : FontWeight.w700,
              fontFamily: mono ? 'monospace' : null,
            ),
          ),
        ),
      ],
    );
  }
}

