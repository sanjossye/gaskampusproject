import 'package:flutter/material.dart';

const Color _kBgDark = Color(0xFF14180E);

/// Daftar alasan pembatalan pesanan yang umum dipilih mahasiswa.
const List<String> kDefaultCancelReasons = [
  'Driver terlalu jauh / menunggu terlalu lama',
  'Salah pilih alamat jemput atau tujuan',
  'Ingin mengganti metode pembayaran',
  'Berubah pikiran / tidak jadi memesan',
  'Driver meminta saya membatalkan pesanan',
  'Lainnya',
];

/// Menampilkan bottom sheet pemilihan alasan pembatalan pesanan.
/// Mengembalikan alasan pembatalan (non-empty `String`) jika pengguna
/// mengonfirmasi pembatalan, atau `null` jika pengguna membatalkan aksi.
Future<String?> showCancelReasonSheet(
  BuildContext context, {
  String title = 'Alasan Pembatalan Pesanan',
  String subtitle = 'Beri tahu kami kenapa pesanan ini dibatalkan:',
  List<String> reasons = kDefaultCancelReasons,
}) async {
  final isDark = Theme.of(context).brightness == Brightness.dark;
  final bg = isDark ? _kBgDark : Colors.white;
  final tp = isDark ? Colors.white : const Color(0xFF0F172A);
  final ts = isDark ? Colors.white70 : const Color(0xFF64748B);
  final border = isDark ? const Color(0xFF2B371C) : const Color(0xFFE2E8F0);

  String? selectedReason;
  String? errorText;
  final customCtrl = TextEditingController();

  final result = await showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (sheetCtx) {
      return StatefulBuilder(
        builder: (ctx, setSheet) {
          final isOther = selectedReason == 'Lainnya';
          return Padding(
            padding: EdgeInsets.only(
              bottom: MediaQuery.of(sheetCtx).viewInsets.bottom,
            ),
            child: Container(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.of(sheetCtx).size.height * 0.85,
              ),
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
              decoration: BoxDecoration(
                color: bg,
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(28),
                ),
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Center(
                      child: Container(
                        width: 42,
                        height: 4,
                        decoration: BoxDecoration(
                          color: ts.withValues(alpha: 0.35),
                          borderRadius: BorderRadius.circular(99),
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                            color: Colors.redAccent.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: const Icon(
                            Icons.cancel_outlined,
                            color: Colors.redAccent,
                            size: 22,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                title,
                                style: TextStyle(
                                  color: tp,
                                  fontSize: 17,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                subtitle,
                                style: TextStyle(
                                  color: ts,
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    ...reasons.map((reason) {
                      final active = selectedReason == reason;
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: InkWell(
                          onTap: () => setSheet(() {
                            selectedReason = reason;
                            errorText = null;
                          }),
                          borderRadius: BorderRadius.circular(14),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 12,
                            ),
                            decoration: BoxDecoration(
                              color: active
                                  ? Colors.redAccent.withValues(alpha: 0.1)
                                  : (isDark
                                        ? const Color(0xFF1D2414)
                                        : const Color(0xFFF8FAFC)),
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                color: active ? Colors.redAccent : border,
                                width: active ? 1.6 : 1,
                              ),
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  active
                                      ? Icons.radio_button_checked_rounded
                                      : Icons.radio_button_off_rounded,
                                  color: active ? Colors.redAccent : ts,
                                  size: 20,
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Text(
                                    reason,
                                    style: TextStyle(
                                      color: tp,
                                      fontSize: 13.5,
                                      fontWeight: active
                                          ? FontWeight.w700
                                          : FontWeight.w500,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    }),
                    if (isOther) ...[
                      const SizedBox(height: 4),
                      TextField(
                        controller: customCtrl,
                        autofocus: true,
                        maxLines: 2,
                        style: TextStyle(
                          color: tp,
                          fontSize: 13.5,
                          fontWeight: FontWeight.w500,
                        ),
                        onChanged: (_) {
                          if (errorText != null) {
                            setSheet(() => errorText = null);
                          }
                        },
                        decoration: InputDecoration(
                          hintText: 'Tulis alasan pembatalanmu di sini...',
                          hintStyle: TextStyle(color: ts, fontSize: 13),
                          filled: true,
                          fillColor: isDark
                              ? const Color(0xFF1D2414)
                              : const Color(0xFFF8FAFC),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(14),
                            borderSide: BorderSide(color: border),
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(14),
                            borderSide: BorderSide(color: border),
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(14),
                            borderSide: const BorderSide(
                              color: Colors.redAccent,
                              width: 1.5,
                            ),
                          ),
                        ),
                      ),
                    ],
                    if (errorText != null) ...[
                      const SizedBox(height: 10),
                      Text(
                        errorText!,
                        style: const TextStyle(
                          color: Colors.redAccent,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                    const SizedBox(height: 18),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton(
                            onPressed: () => Navigator.pop(sheetCtx),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: tp,
                              side: BorderSide(color: border),
                              padding: const EdgeInsets.symmetric(vertical: 14),
                              shape: const StadiumBorder(),
                            ),
                            child: const Text(
                              'Kembali',
                              style: TextStyle(fontWeight: FontWeight.bold),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          flex: 2,
                          child: ElevatedButton(
                            onPressed: () {
                              if (selectedReason == null) {
                                setSheet(
                                  () => errorText =
                                      'Pilih salah satu alasan pembatalan terlebih dahulu.',
                                );
                                return;
                              }
                              String finalReason = selectedReason!;
                              if (isOther) {
                                final custom = customCtrl.text.trim();
                                if (custom.isEmpty) {
                                  setSheet(
                                    () => errorText =
                                        'Tulis alasan pembatalan pada kolom di atas.',
                                  );
                                  return;
                                }
                                finalReason = custom;
                              }
                              Navigator.pop(sheetCtx, finalReason);
                            },
                            style: ElevatedButton.styleFrom(
                              backgroundColor: Colors.redAccent,
                              foregroundColor: Colors.white,
                              elevation: 0,
                              padding: const EdgeInsets.symmetric(vertical: 14),
                              shape: const StadiumBorder(),
                            ),
                            child: const Text(
                              'Batalkan Pesanan',
                              style: TextStyle(fontWeight: FontWeight.w800),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Center(
                      child: Text(
                        'Jika sudah terpotong dari GasPay, saldo otomatis dikembalikan.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: ts, fontSize: 11),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      );
    },
  );

  customCtrl.dispose();
  return result;
}
