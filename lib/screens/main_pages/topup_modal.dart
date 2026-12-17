import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../services/wallet_service.dart';
import '../../widgets/app_popup_dialog.dart';
import 'service_order_screen.dart';

// Palet sinkronisasi minimum
const Color kPrimary = Color(0xFFC0F637);
const Color kBgDark = Color(0xFF1D2210);
const Color kCardDark = Color(0xFF1C2414);

const List<String> kTopUpBankList = [
  'BCA',
  'BRI',
  'BNI',
  'Mandiri',
  'BSI',
  'Bank Sumut',
];

const List<String> kTopUpEWalletList = [
  'DANA',
  'GoPay',
];

const List<String> kTopUpMinimarketList = [
  'Indomaret',
  'Alfamart',
];

Future<int?> showTopUpModal(BuildContext context) async {
  final isDark = Theme.of(context).brightness == Brightness.dark;
  final bg = isDark ? kCardDark : Colors.white;
  final tp = isDark ? Colors.white : const Color(0xFF0F172A);
  final ts = isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B);
  final border = isDark ? const Color(0xFF2A3518) : const Color(0xFFE2E8F0);

  final amountCtrl = TextEditingController(text: '50000');
  final phoneOrAccCtrl = TextEditingController();
  String selectedMethod = 'M-Banking';
  String selectedBank = 'BCA';
  String selectedEWallet = 'DANA';
  String selectedMinimarket = 'Indomaret';
  bool isLoading = false;
  String? errorMessage;
  const quickAmounts = [25000, 50000, 100000, 200000];

  final resultBalance = await showModalBottomSheet<int>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    builder: (modalCtx) {
      return StatefulBuilder(
        builder: (sheetCtx, setModalState) {
          String activeProvider() {
            if (selectedMethod == 'M-Banking') return 'Bank $selectedBank';
            if (selectedMethod == 'E-Wallet') return selectedEWallet;
            return selectedMinimarket;
          }

          return Container(
            padding: EdgeInsets.only(
              top: 12,
              bottom:
                  MediaQuery.of(sheetCtx).viewInsets.bottom +
                  MediaQuery.of(sheetCtx).padding.bottom +
                  24,
            ),
            decoration: BoxDecoration(
              color: bg,
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(24),
              ),
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Handle bar
                  Center(
                    child: Container(
                      width: 48,
                      height: 6,
                      decoration: BoxDecoration(
                        color: isDark ? Colors.white30 : Colors.black12,
                        borderRadius: BorderRadius.circular(99),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),

                  // Title
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Text(
                            'Isi Saldo GasPay',
                            style: TextStyle(
                              color: tp,
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                        InkWell(
                          onTap: () => Navigator.pop(modalCtx),
                          child: Container(
                            padding: const EdgeInsets.all(6),
                            decoration: BoxDecoration(
                              color: isDark
                                  ? Colors.white10
                                  : Colors.black.withValues(alpha: 0.05),
                              shape: BoxShape.circle,
                            ),
                            child: Icon(Icons.close_rounded, color: tp, size: 20),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),

                  // Quick nominal chips + Input
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: quickAmounts.map((val) {
                            final isSel = amountCtrl.text == '$val';
                            return InkWell(
                              onTap: () =>
                                  setModalState(() => amountCtrl.text = '$val'),
                              borderRadius: BorderRadius.circular(10),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 6,
                                ),
                                decoration: BoxDecoration(
                                  color: isSel
                                      ? kPrimary
                                      : (isDark
                                            ? Colors.white10
                                            : Colors.grey[100]),
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Text(
                                  'Rp ${WalletService.formatRupiah(val)}',
                                  style: TextStyle(
                                    color: isSel ? Colors.black : tp,
                                    fontSize: 12,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                            );
                          }).toList(),
                        ),
                        const SizedBox(height: 12),
                        TextField(
                          controller: amountCtrl,
                          keyboardType: TextInputType.number,
                          inputFormatters: [
                            FilteringTextInputFormatter.digitsOnly,
                          ],
                          style: TextStyle(
                            color: tp,
                            fontWeight: FontWeight.bold,
                            fontSize: 16,
                          ),
                          decoration: InputDecoration(
                            prefixText: 'Rp ',
                            hintText: 'Nominal Top Up',
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                          onChanged: (_) => setModalState(() {}),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),

                  // Opsi 1: M-Banking + Pilihan Bank
                  _buildTopUpOption(
                    icon: Icons.account_balance_rounded,
                    title: 'M-Banking / Transfer Bank',
                    subtitle: 'Dipilih: Bank $selectedBank',
                    tp: tp,
                    ts: ts,
                    border: border,
                    isSelected: selectedMethod == 'M-Banking',
                    onTap: () =>
                        setModalState(() => selectedMethod = 'M-Banking'),
                  ),
                  if (selectedMethod == 'M-Banking')
                    Padding(
                      padding: const EdgeInsets.fromLTRB(24, 2, 24, 10),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Pilih Bank Tujuan:',
                            style: TextStyle(
                              color: ts,
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: kTopUpBankList.map((bank) {
                              final sel = selectedBank == bank;
                              return InkWell(
                                onTap: () =>
                                    setModalState(() => selectedBank = bank),
                                borderRadius: BorderRadius.circular(10),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 7,
                                  ),
                                  decoration: BoxDecoration(
                                    color: sel
                                        ? kPrimary
                                        : (isDark
                                              ? Colors.white10
                                              : const Color(0xFFF1F5F9)),
                                    borderRadius: BorderRadius.circular(10),
                                    border: Border.all(
                                      color: sel ? kPrimary : border,
                                    ),
                                  ),
                                  child: Text(
                                    bank,
                                    style: TextStyle(
                                      color: sel ? Colors.black : tp,
                                      fontSize: 12,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
                              );
                            }).toList(),
                          ),
                        ],
                      ),
                    ),

                  // Opsi 2: E-Wallet (DANA / GoPay)
                  _buildTopUpOption(
                    icon: Icons.account_balance_wallet_rounded,
                    title: 'E-Wallet (DANA / GoPay)',
                    subtitle: 'Dipilih: $selectedEWallet · Instan tanpa antre',
                    tp: tp,
                    ts: ts,
                    border: border,
                    isSelected: selectedMethod == 'E-Wallet',
                    onTap: () =>
                        setModalState(() => selectedMethod = 'E-Wallet'),
                  ),
                  if (selectedMethod == 'E-Wallet')
                    Padding(
                      padding: const EdgeInsets.fromLTRB(24, 2, 24, 10),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Pilih Aplikasi E-Wallet:',
                            style: TextStyle(
                              color: ts,
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Row(
                            children: kTopUpEWalletList.map((ew) {
                              final sel = selectedEWallet == ew;
                              return Expanded(
                                child: Padding(
                                  padding: EdgeInsets.only(
                                    right: ew == kTopUpEWalletList.first
                                        ? 8
                                        : 0,
                                  ),
                                  child: InkWell(
                                    onTap: () => setModalState(
                                      () => selectedEWallet = ew,
                                    ),
                                    borderRadius: BorderRadius.circular(12),
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        vertical: 10,
                                      ),
                                      alignment: Alignment.center,
                                      decoration: BoxDecoration(
                                        color: sel
                                            ? kPrimary
                                            : (isDark
                                                  ? Colors.white10
                                                  : const Color(0xFFF1F5F9)),
                                        borderRadius: BorderRadius.circular(12),
                                        border: Border.all(
                                          color: sel ? kPrimary : border,
                                        ),
                                      ),
                                      child: Text(
                                        ew,
                                        style: TextStyle(
                                          color: sel ? Colors.black : tp,
                                          fontSize: 13,
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              );
                            }).toList(),
                          ),
                          const SizedBox(height: 10),
                          TextField(
                            controller: phoneOrAccCtrl,
                            keyboardType: TextInputType.phone,
                            inputFormatters: [
                              FilteringTextInputFormatter.digitsOnly,
                            ],
                            style: TextStyle(color: tp, fontSize: 13.5),
                            decoration: InputDecoration(
                              isDense: true,
                              prefixIcon: Icon(
                                Icons.phone_android_rounded,
                                size: 18,
                                color: ts,
                              ),
                              hintText: 'No. HP akun $selectedEWallet (opsional)',
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),

                  // Opsi 3: Minimarket
                  _buildTopUpOption(
                    icon: Icons.storefront_rounded,
                    title: 'Minimarket / Gerai',
                    subtitle: 'Dipilih: $selectedMinimarket',
                    tp: tp,
                    ts: ts,
                    border: border,
                    isSelected: selectedMethod == 'Minimarket',
                    onTap: () =>
                        setModalState(() => selectedMethod = 'Minimarket'),
                  ),
                  if (selectedMethod == 'Minimarket')
                    Padding(
                      padding: const EdgeInsets.fromLTRB(24, 2, 24, 10),
                      child: Row(
                        children: kTopUpMinimarketList.map((mm) {
                          final sel = selectedMinimarket == mm;
                          return Expanded(
                            child: Padding(
                              padding: EdgeInsets.only(
                                right: mm == kTopUpMinimarketList.first ? 8 : 0,
                              ),
                              child: InkWell(
                                onTap: () => setModalState(
                                  () => selectedMinimarket = mm,
                                ),
                                borderRadius: BorderRadius.circular(12),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 9,
                                  ),
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    color: sel
                                        ? kPrimary
                                        : (isDark
                                              ? Colors.white10
                                              : const Color(0xFFF1F5F9)),
                                    borderRadius: BorderRadius.circular(12),
                                    border: Border.all(
                                      color: sel ? kPrimary : border,
                                    ),
                                  ),
                                  child: Text(
                                    mm,
                                    style: TextStyle(
                                      color: sel ? Colors.black : tp,
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          );
                        }).toList(),
                      ),
                    ),

                  const SizedBox(height: 16),

                  if (errorMessage != null)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(24, 0, 24, 12),
                      child: Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.redAccent.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: Colors.redAccent.withValues(alpha: 0.4),
                          ),
                        ),
                        child: Text(
                          errorMessage!,
                          style: const TextStyle(
                            color: Colors.redAccent,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),

                  // Submit button
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                    child: SizedBox(
                      width: double.infinity,
                      height: 50,
                      child: ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: kPrimary,
                          foregroundColor: Colors.black,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        onPressed: isLoading
                            ? null
                            : () async {
                                final user = FirebaseAuth.instance.currentUser;
                                final cleanedDigits = amountCtrl.text
                                    .replaceAll(RegExp(r'[^0-9]'), '');
                                final amount = int.tryParse(cleanedDigits) ?? 0;
                                if (user == null) {
                                  setModalState(
                                    () => errorMessage =
                                        'Sesi login tidak ditemukan. Silakan login ulang.',
                                  );
                                  return;
                                }
                                if (amount <= 0) {
                                  setModalState(
                                    () => errorMessage =
                                        'Masukkan nominal Top Up lebih dari Rp 0.',
                                  );
                                  return;
                                }

                                final provider = activeProvider();
                                final fullMethodLabel =
                                    '$selectedMethod · $provider';
                                final accText = phoneOrAccCtrl.text.trim();

                                setModalState(() {
                                  isLoading = true;
                                  errorMessage = null;
                                });
                                try {
                                  final newBalance = await WalletService()
                                      .topUp(
                                        uid: user.uid,
                                        amount: amount,
                                        method: fullMethodLabel,
                                      );
                                  AppNotificationStore.items.insert(
                                    0,
                                    AppNotificationItem(
                                      id: 'notif_${DateTime.now().millisecondsSinceEpoch}',
                                      title: 'Top Up GasPay Berhasil',
                                      message:
                                          'Top Up +Rp ${WalletService.formatRupiah(amount)} via $fullMethodLabel berhasil. Saldo saat ini: Rp ${WalletService.formatRupiah(newBalance)}.',
                                      createdAt: DateTime.now(),
                                      icon:
                                          Icons.account_balance_wallet_rounded,
                                      color: const Color(0xFF16A34A),
                                    ),
                                  );
                                  AppNotificationStore.version.value++;
                                  if (!modalCtx.mounted) return;
                                  Navigator.pop(modalCtx, newBalance);
                                  if (!context.mounted) return;
                                  await AppPopupDialog.showFinancialReceipt(
                                    context,
                                    title: 'Top Up Saldo Berhasil',
                                    transactionType: 'Isi Saldo GasPay',
                                    amount: amount,
                                    resultingBalance: newBalance,
                                    method: selectedMethod,
                                    providerOrBank: provider,
                                    accountNumber: accText.isEmpty
                                        ? null
                                        : accText,
                                    isCredit: true,
                                  );
                                } catch (e) {
                                  if (!modalCtx.mounted) return;
                                  setModalState(() {
                                    isLoading = false;
                                    errorMessage =
                                        'Top Up gagal: ${e.toString().replaceFirst('Exception: ', '')}';
                                  });
                                }
                              },
                        child: isLoading
                            ? const SizedBox(
                                width: 20,
                                height: 20,
                                child: CircularProgressIndicator(
                                  color: Colors.black,
                                  strokeWidth: 2.5,
                                ),
                              )
                            : const Text(
                                'Konfirmasi Top Up Sekarang',
                                style: TextStyle(fontWeight: FontWeight.bold),
                              ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      );
    },
  );
  amountCtrl.dispose();
  phoneOrAccCtrl.dispose();
  return resultBalance;
}

Widget _buildTopUpOption({
  required IconData icon,
  required String title,
  required String subtitle,
  required Color tp,
  required Color ts,
  required Color border,
  required bool isSelected,
  required VoidCallback onTap,
}) {
  return Padding(
    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: isSelected ? kPrimary : border,
            width: isSelected ? 2 : 1,
          ),
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: kPrimary.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(icon, color: kPrimary, size: 22),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      color: tp,
                      fontWeight: FontWeight.bold,
                      fontSize: 14,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: TextStyle(color: ts, fontSize: 12),
                  ),
                ],
              ),
            ),
            Icon(
              isSelected
                  ? Icons.check_circle_rounded
                  : Icons.chevron_right_rounded,
              color: isSelected ? kPrimary : ts,
            ),
          ],
        ),
      ),
    ),
  );
}
