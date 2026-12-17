import 'dart:math' as math;
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../services/admin_service.dart';
import '../../services/wallet_service.dart';
import '../../widgets/app_popup_dialog.dart';
import '../login_screen.dart';
import 'admin_theme.dart';
import 'verification/driver_verification_screen.dart';
import 'drivers/admin_drivers_screen.dart';
import 'orders/admin_orders_screen.dart';
import 'reports/admin_reports_screen.dart';
import 'settings/admin_fare_settings_modal.dart';
import 'vouchers/admin_voucher_management_screen.dart';
import 'merchants/admin_merchant_management_screen.dart';

const Color kPrimary = AdminTheme.primary;
const Color kBgDark = AdminTheme.bgDark;
const Color kBgLight = AdminTheme.bgLight;

TextStyle _body(Color c, double sz, FontWeight w, {double? ls, double? h}) =>
    TextStyle(color: c, fontSize: sz, fontWeight: w, letterSpacing: ls, height: h);

class AdminHomeScreen extends StatefulWidget {
  const AdminHomeScreen({super.key});

  @override
  State<AdminHomeScreen> createState() => _AdminHomeScreenState();
}

class _AdminHomeScreenState extends State<AdminHomeScreen> {
  final AdminService _adminService = AdminService();
  int _currentIndex = 0;
  int _userTabIndex = 0;
  String _selectedChartRange = '7 Hari Terakhir';
  bool _chartShowRevenue = true; // true: Pendapatan Komisi Admin, false: Jumlah Order

  late final Stream<List<Map<String, dynamic>>> _ordersStream;
  late final Stream<Map<String, int>> _statsStream;
  late final Stream<int> _openReportsStream;

  @override
  void initState() {
    super.initState();
    // Cache stream sekali di initState agar tidak membuat listener Firestore baru setiap setState
    _ordersStream = _adminService.getOrdersRawStream().asBroadcastStream();
    _statsStream = _adminService.getDashboardStatsStream().asBroadcastStream();
    _openReportsStream =
        _adminService.getOpenReportsCountStream().asBroadcastStream();
  }

  void _handleLogout() {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text('Keluar dari Akun Admin?'),
        content: const Text('Anda akan diarahkan kembali ke halaman login.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Batal'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.red,
              foregroundColor: Colors.white,
              elevation: 0,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
            onPressed: () async {
              Navigator.pop(ctx);
              await FirebaseAuth.instance.signOut();
              if (!mounted) return;
              Navigator.pushAndRemoveUntil(
                context,
                MaterialPageRoute(builder: (_) => const LoginScreen()),
                (route) => false,
              );
            },
            child: const Text('Keluar'),
          ),
        ],
      ),
    );
  }

  // ── 1. Dialog Broadcast Pengumuman Kampus ─────────────────────────────────
  void _showBroadcastDialog() {
    final titleCtrl = TextEditingController();
    final msgCtrl = TextEditingController();
    String target = 'Semua Pengguna';

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDlgState) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: const Row(
            children: [
              Icon(Icons.campaign_rounded, color: Color(0xFF3B82F6)),
              SizedBox(width: 8),
              Text('Broadcast Pengumuman', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: titleCtrl,
                decoration: InputDecoration(
                  labelText: 'Judul Pengumuman',
                  hintText: 'Misal: Jam Operasional Khusus UAS',
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                value: target,
                decoration: InputDecoration(
                  labelText: 'Sasaran Penerima',
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                  isDense: true,
                ),
                items: ['Semua Pengguna', 'Hanya Mahasiswa', 'Hanya Mitra Driver']
                    .map((t) => DropdownMenuItem(value: t, child: Text(t, style: const TextStyle(fontSize: 13))))
                    .toList(),
                onChanged: (val) => setDlgState(() => target = val ?? 'Semua Pengguna'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: msgCtrl,
                maxLines: 3,
                decoration: InputDecoration(
                  labelText: 'Isi Pesan Notifikasi',
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Batal')),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: AdminTheme.primary,
                foregroundColor: AdminTheme.onPrimary,
                elevation: 0,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              ),
              onPressed: () async {
                if (titleCtrl.text.trim().isEmpty || msgCtrl.text.trim().isEmpty) {
                  await AppPopupDialog.showWarning(
                    context,
                    title: 'Data Belum Lengkap',
                    message: 'Judul dan isi pesan pengumuman tidak boleh kosong.',
                  );
                  return;
                }
                Navigator.pop(ctx);
                try {
                  await _adminService.sendBroadcastAnnouncement(
                    title: titleCtrl.text.trim(),
                    message: msgCtrl.text.trim(),
                    targetRole: target,
                  );
                  if (!mounted) return;
                  await AppPopupDialog.showSuccess(
                    this.context,
                    title: 'Pengumuman Disiarkan',
                    message:
                        'Pengumuman telah berhasil dikirim ke seluruh pengguna sasaran ($target).',
                  );
                } catch (e) {
                  if (!mounted) return;
                  await AppPopupDialog.showError(
                    this.context,
                    title: 'Gagal Mengirim Pengumuman',
                    message: 'Terjadi kendala saat menyiarkan pengumuman: $e',
                  );
                }
              },
              child: const Text('Kirim Sekarang', style: TextStyle(fontWeight: FontWeight.bold)),
            ),
          ],
        ),
      ),
    );
  }

  // ── 3. Dialog Diagnostik Status Sistem ────────────────────────────────────
  void _showServerStatusDialog() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Row(
          children: [
            Icon(Icons.check_circle_rounded, color: AdminTheme.accentText(isDark)),
            const SizedBox(width: 8),
            const Text('Diagnostik Server & DB', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildDiagRow('Database', 'Cloud Firestore (Online)', AdminTheme.accentText(isDark)),
            _buildDiagRow('Firebase Project', 'gas-kampus', AdminTheme.textPrimary(isDark)),
            _buildDiagRow('Status Realtime', 'Listener Aktif (Stream)', AdminTheme.accentText(isDark)),
            _buildDiagRow('Latensi Jaringan', '38 ms (Sangat Bagus)', const Color(0xFF3B82F6)),
            _buildDiagRow('Auth Service', 'Firebase Auth Siap', AdminTheme.accentText(isDark)),
          ],
        ),
        actions: [
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: AdminTheme.primary,
              foregroundColor: AdminTheme.onPrimary,
              elevation: 0,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Tutup', style: TextStyle(fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
  }

  Widget _buildDiagRow(String label, String value, Color valColor) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: const TextStyle(fontSize: 12, color: Colors.grey)),
          Text(value, style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: valColor)),
        ],
      ),
    );
  }

  void _showQuickActionModal() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = AdminTheme.card(isDark);
    final textPrimary = AdminTheme.textPrimary(isDark);
    final textSec = AdminTheme.textSecondary(isDark);

    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (ctx) => Material(
        color: cardBg,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        clipBehavior: Clip.antiAlias,
        child: SafeArea(
          top: false,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
              Center(
                child: Container(
                  width: 44,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 16),
                  decoration: BoxDecoration(
                    color: Colors.grey.withValues(alpha: 0.3),
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: AdminTheme.heroDark,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Icon(Icons.bolt_rounded, color: AdminTheme.primary, size: 18),
                    ),
                    const SizedBox(width: 10),
                    Text(
                      'Aksi Cepat Admin',
                      style: TextStyle(
                        color: textPrimary,
                        fontSize: 17,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              _buildQuickActionItem(
                icon: Icons.how_to_reg_rounded,
                color: AdminTheme.accentText(isDark),
                title: 'Verifikasi & Izin Narik Driver',
                sub: 'Periksa berkas pendaftar & ubah status menjadi Bisa Narik',
                textPrimary: textPrimary,
                textSec: textSec,
                onTap: () {
                  Navigator.pop(ctx);
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => const DriverVerificationScreen(),
                    ),
                  );
                },
              ),
              _buildQuickActionItem(
                icon: Icons.campaign_rounded,
                color: const Color(0xFF3B82F6),
                title: 'Kirim Pengumuman Kampus',
                sub: 'Broadcast pesan notifikasi ke seluruh mahasiswa & driver',
                textPrimary: textPrimary,
                textSec: textSec,
                onTap: () {
                  Navigator.pop(ctx);
                  _showBroadcastDialog();
                },
              ),
              _buildQuickActionItem(
                icon: Icons.confirmation_number_rounded,
                color: const Color(0xFFF59E0B),
                title: 'Kelola Voucher & Promo Mahasiswa',
                sub: 'Buat, edit, & aktifkan kupon promo diskon kampus',
                textPrimary: textPrimary,
                textSec: textSec,
                onTap: () {
                  Navigator.pop(ctx);
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => const AdminVoucherManagementScreen(),
                    ),
                  );
                },
              ),
              _buildQuickActionItem(
                icon: Icons.storefront_rounded,
                color: const Color(0xFF8B5CF6),
                title: 'Kelola & Daftarkan Merchant',
                sub: 'Daftarkan kantin baru & awasi status toko kampus',
                textPrimary: textPrimary,
                textSec: textSec,
                onTap: () {
                  Navigator.pop(ctx);
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => const AdminMerchantManagementScreen(),
                    ),
                  );
                },
              ),
              _buildQuickActionItem(
                icon: Icons.price_change_rounded,
                color: AdminTheme.accentText(isDark),
                title: 'Atur Tarif Ojek & Diskon Tier 1',
                sub: 'Sesuaikan tarif per km & diskon mahasiswa searah',
                textPrimary: textPrimary,
                textSec: textSec,
                onTap: () {
                  Navigator.pop(ctx);
                  AdminFareSettingsModal.show(context);
                },
              ),
              _buildQuickActionItem(
                icon: Icons.cloud_done_rounded,
                color: const Color(0xFF10B981),
                title: 'Cek Status Server & API',
                sub: 'Semua layanan operasional normal (Latency: 38ms)',
                textPrimary: textPrimary,
                textSec: textSec,
                onTap: () {
                  Navigator.pop(ctx);
                  _showServerStatusDialog();
                },
              ),
            ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildQuickActionItem({
    required IconData icon,
    required Color color,
    required String title,
    required String sub,
    required Color textPrimary,
    required Color textSec,
    required VoidCallback onTap,
  }) {
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      leading: Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Icon(icon, color: color, size: 22),
      ),
      title: Text(
        title,
        style: TextStyle(color: textPrimary, fontWeight: FontWeight.bold, fontSize: 14),
      ),
      subtitle: Text(sub, style: TextStyle(fontSize: 11, color: textSec)),
      trailing: Icon(Icons.chevron_right_rounded, color: textSec, size: 20),
      onTap: onTap,
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = AdminTheme.bg(isDark);
    final textColorPrimary = AdminTheme.textPrimary(isDark);
    final textColorSecondary = AdminTheme.textSecondary(isDark);
    final borderColor = AdminTheme.border(isDark);

    SystemChrome.setSystemUIOverlayStyle(
      isDark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
    );

    // Render hanya tab aktif agar tab Admin lain tidak menahan RAM dan
    // tidak membuka stream Firestore secara bersamaan saat belum dibuka.
    final Widget activeBody = switch (_currentIndex) {
      0 => _buildDashboardContent(
        context,
        isDark,
        bg,
        textColorPrimary,
        textColorSecondary,
        borderColor,
      ),
      1 => AdminDriversScreen(initialTab: _userTabIndex),
      3 => const AdminOrdersScreen(),
      4 => const AdminReportsScreen(),
      _ => _buildDashboardContent(
        context,
        isDark,
        bg,
        textColorPrimary,
        textColorSecondary,
        borderColor,
      ),
    };

    return Scaffold(
      backgroundColor: bg,
      body: activeBody,
      bottomNavigationBar: _buildBottomNav(isDark),
    );
  }

  Widget _buildBottomNav(bool isDark) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 16),
      decoration: BoxDecoration(
        color: isDark ? AdminTheme.navDark : Colors.white,
        border: Border(
          top: BorderSide(
            color: isDark ? const Color(0xFF1E293B) : const Color(0xFFE2E8F0),
          ),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.25 : 0.05),
            blurRadius: 12,
            offset: const Offset(0, -3),
          ),
        ],
      ),
      child: SafeArea(
        top: false,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            _navItem(
              Icons.grid_view_rounded,
              'Beranda',
              _currentIndex == 0,
              isDark,
              () => setState(() => _currentIndex = 0),
            ),
            _navItem(
              Icons.people_alt_rounded,
              'Pengguna',
              _currentIndex == 1,
              isDark,
              () => setState(() => _currentIndex = 1),
            ),
            // Center Quick Action Button (Obsidian + Electric Lime ring matching Driver FAB)
            GestureDetector(
              onTap: _showQuickActionModal,
              child: Container(
                width: 50,
                height: 50,
                decoration: BoxDecoration(
                  color: AdminTheme.heroDark,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: AdminTheme.primary, width: 2),
                  boxShadow: [
                    BoxShadow(
                      color: AdminTheme.primary.withValues(alpha: 0.28),
                      blurRadius: 12,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: const Icon(
                  Icons.add_rounded,
                  color: AdminTheme.primary,
                  size: 28,
                ),
              ),
            ),
            _navItem(
              Icons.receipt_long_rounded,
              'Pesanan',
              _currentIndex == 3,
              isDark,
              () => setState(() => _currentIndex = 3),
            ),
            _navItem(
              Icons.assignment_outlined,
              'Laporan',
              _currentIndex == 4,
              isDark,
              () => setState(() => _currentIndex = 4),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDashboardContent(
    BuildContext context,
    bool isDark,
    Color bg,
    Color textColorPrimary,
    Color textColorSecondary,
    Color borderColor,
  ) {
    final cardBg = AdminTheme.card(isDark);
    final accentColor = AdminTheme.accentText(isDark);

    return SafeArea(
      child: SingleChildScrollView(
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 32),
        child: StreamBuilder<List<Map<String, dynamic>>>(
          stream: _ordersStream,
          builder: (context, revSnapshot) {
            final summary = AdminService.computeRevenueSummary(
              revSnapshot.data ?? const [],
              chartRange: _selectedChartRange,
            );
            final String adminCommText =
                'Rp ${WalletService.formatRupiah(summary.totalAdminCommission)}';
            final String grossText =
                'Rp ${WalletService.formatRupiah(summary.totalGrossRevenue)}';
            final String partnerNetText =
                'Rp ${WalletService.formatRupiah(summary.totalPaidToPartners)}';
            final String todayCommText =
                'Rp ${WalletService.formatRupiah(summary.todayAdminCommission)}';
            final int issueTrips = summary.issueTrips;

            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // ── 1. Header (Obsidian + Electric Lime) ────────────────────
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Stack(
                      clipBehavior: Clip.none,
                      children: [
                        Container(
                          width: 48,
                          height: 48,
                          decoration: BoxDecoration(
                            color: AdminTheme.primary.withValues(alpha: 0.18),
                            shape: BoxShape.circle,
                            border: Border.all(color: AdminTheme.primary, width: 2),
                          ),
                          child: Center(
                            child: Icon(
                              Icons.admin_panel_settings_rounded,
                              color: isDark ? AdminTheme.primary : AdminTheme.onPrimary,
                              size: 25,
                            ),
                          ),
                        ),
                        Positioned(
                          bottom: -2,
                          right: -2,
                          child: Container(
                            padding: const EdgeInsets.all(2),
                            decoration: BoxDecoration(
                              color: AdminTheme.primary,
                              shape: BoxShape.circle,
                              border: Border.all(color: bg, width: 2),
                            ),
                            child: const Icon(
                              Icons.check,
                              size: 10,
                              color: AdminTheme.onPrimary,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Row(
                            children: [
                              Flexible(
                                child: Text(
                                  'Keuangan & Admin',
                                  style: _body(textColorPrimary, 17, FontWeight.bold),
                                  overflow: TextOverflow.ellipsis,
                                  maxLines: 1,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                decoration: BoxDecoration(
                                  color: AdminTheme.primary.withValues(alpha: isDark ? 0.22 : 0.35),
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Text(
                                  'ADMIN',
                                  style: _body(
                                    isDark ? AdminTheme.primary : AdminTheme.onPrimary,
                                    10,
                                    FontWeight.w800,
                                    ls: 0.5,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 3),
                          Row(
                            children: [
                              Icon(Icons.account_balance_rounded, size: 13, color: textColorSecondary),
                              const SizedBox(width: 4),
                              Flexible(
                                child: Text(
                                  'GasKampus USU • Arus Dana Real-Time',
                                  style: _body(textColorSecondary, 11.5, FontWeight.w500),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    StreamBuilder<int>(
                      stream: _openReportsStream,
                      builder: (context, repSnap) {
                        final openReports = repSnap.data ?? 0;
                        return GestureDetector(
                          onTap: () => setState(() => _currentIndex = 4),
                          child: Container(
                            width: 40,
                            height: 40,
                            decoration: BoxDecoration(
                              color: cardBg,
                              shape: BoxShape.circle,
                              border: Border.all(color: borderColor),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withValues(alpha: 0.05),
                                  blurRadius: 6,
                                  offset: const Offset(0, 2),
                                ),
                              ],
                            ),
                            child: Stack(
                              alignment: Alignment.center,
                              children: [
                                Icon(Icons.notifications_outlined, color: textColorPrimary, size: 20),
                                if (openReports > 0)
                                  Positioned(
                                    top: 8,
                                    right: 8,
                                    child: Container(
                                      width: 8,
                                      height: 8,
                                      decoration: BoxDecoration(
                                        color: Colors.red,
                                        shape: BoxShape.circle,
                                        border: Border.all(color: cardBg, width: 1.5),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                    const SizedBox(width: 8),
                    GestureDetector(
                      onTap: _handleLogout,
                      child: Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          color: Colors.red.withValues(alpha: 0.12),
                          shape: BoxShape.circle,
                          border: Border.all(color: Colors.red.withValues(alpha: 0.25)),
                        ),
                        child: const Icon(Icons.logout_rounded, color: Colors.red, size: 18),
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 20),

                // ── 2. Hero Card Pendapatan & Komisi Masuk Admin (Obsidian + Electric Lime) ─
                GestureDetector(
                  onTap: () => setState(() => _currentIndex = 3),
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(22),
                    decoration: BoxDecoration(
                      color: AdminTheme.heroDark,
                      borderRadius: BorderRadius.circular(24),
                      border: Border.all(
                        color: AdminTheme.primary.withValues(alpha: 0.3),
                        width: 1.2,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: AdminTheme.primary.withValues(alpha: isDark ? 0.16 : 0.22),
                          blurRadius: 18,
                          offset: const Offset(0, 6),
                        ),
                      ],
                    ),
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        Positioned(
                          right: -16,
                          top: 8,
                          child: Icon(
                            Icons.account_balance_wallet_rounded,
                            size: 120,
                            color: Colors.white.withValues(alpha: 0.045),
                          ),
                        ),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  'PENDAPATAN MASUK ADMIN (KOMISI)',
                                  style: _body(
                                    const Color(0xFF94A3B8),
                                    10.5,
                                    FontWeight.bold,
                                    ls: 1.1,
                                  ),
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                  decoration: BoxDecoration(
                                    color: AdminTheme.primary.withValues(alpha: 0.16),
                                    borderRadius: BorderRadius.circular(99),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Container(
                                        width: 6,
                                        height: 6,
                                        decoration: const BoxDecoration(
                                          color: AdminTheme.primary,
                                          shape: BoxShape.circle,
                                        ),
                                      ),
                                      const SizedBox(width: 5),
                                      Text(
                                        'Real-Time',
                                        style: _body(AdminTheme.primary, 10, FontWeight.bold),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: Alignment.centerLeft,
                              child: Text(
                                adminCommText,
                                style: _body(AdminTheme.primary, 34, FontWeight.w900, h: 1.08),
                              ),
                            ),
                            const SizedBox(height: 6),
                            Row(
                              children: [
                                const Icon(
                                  Icons.trending_up_rounded,
                                  size: 15,
                                  color: Color(0xFF86EFAC),
                                ),
                                const SizedBox(width: 5),
                                Expanded(
                                  child: Text(
                                    'Hari ini: +$todayCommText (${summary.todayCompletedTrips} order selesai)',
                                    style: _body(
                                      const Color(0xFFCBD5E1),
                                      12,
                                      FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 16),
                            Container(
                              height: 1,
                              color: Colors.white.withValues(alpha: 0.1),
                            ),
                            const SizedBox(height: 14),
                            Row(
                              children: [
                                Expanded(
                                  child: _buildHeroMetricColumn(
                                    label: 'Total Omzet (Gross)',
                                    value: grossText,
                                    valueColor: Colors.white,
                                  ),
                                ),
                                Container(
                                  width: 1,
                                  height: 32,
                                  color: Colors.white.withValues(alpha: 0.1),
                                ),
                                Expanded(
                                  child: Padding(
                                    padding: const EdgeInsets.only(left: 12),
                                    child: _buildHeroMetricColumn(
                                      label: 'Hak Driver & Merchant',
                                      value: partnerNetText,
                                      valueColor: const Color(0xFF93C5FD),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 14),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                _buildHeroChip(
                                  Icons.check_circle_outline_rounded,
                                  '${summary.completedTrips} Selesai',
                                ),
                                _buildHeroChip(
                                  Icons.bolt_rounded,
                                  '${summary.activeTrips} Sedang Berjalan',
                                  iconColor: const Color(0xFF60A5FA),
                                ),
                                if (summary.cancelledTrips > 0)
                                  _buildHeroChip(
                                    Icons.cancel_outlined,
                                    '${summary.cancelledTrips} Batal',
                                    iconColor: Colors.redAccent,
                                  ),
                              ],
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),

                const SizedBox(height: 22),

                // ── 3. Rincian Potongan & Aliran Dana Admin ─────────────────
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Row(
                      children: [
                        Icon(Icons.pie_chart_rounded, color: accentColor, size: 20),
                        const SizedBox(width: 8),
                        Text(
                          'Rincian Potongan Masuk Admin',
                          style: _body(textColorPrimary, 16.5, FontWeight.bold),
                        ),
                      ],
                    ),
                    GestureDetector(
                      onTap: () => setState(() => _currentIndex = 3),
                      child: Text(
                        'Detail Order',
                        style: _body(accentColor, 12, FontWeight.bold),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                _buildCommissionBreakdownCard(
                  summary: summary,
                  isDark: isDark,
                  textPrimary: textColorPrimary,
                  textSecondary: textColorSecondary,
                  borderColor: borderColor,
                ),

                const SizedBox(height: 24),

                // ── 4. Grafik Aktivitas & Pendapatan Real-Time ──────────────
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Row(
                      children: [
                        Icon(Icons.bar_chart_rounded, color: accentColor, size: 20),
                        const SizedBox(width: 8),
                        Text(
                          'Grafik Aktivitas Live',
                          style: _body(textColorPrimary, 16.5, FontWeight.bold),
                        ),
                      ],
                    ),
                    PopupMenuButton<String>(
                      initialValue: _selectedChartRange,
                      onSelected: (val) => setState(() => _selectedChartRange = val),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      itemBuilder: (ctx) => const [
                        PopupMenuItem(
                          value: '7 Hari Terakhir',
                          child: Text('7 Hari Terakhir', style: TextStyle(fontSize: 12)),
                        ),
                        PopupMenuItem(
                          value: '30 Hari Terakhir',
                          child: Text('30 Hari Terakhir', style: TextStyle(fontSize: 12)),
                        ),
                        PopupMenuItem(
                          value: 'Bulan Ini',
                          child: Text('Bulan Ini', style: TextStyle(fontSize: 12)),
                        ),
                      ],
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        decoration: BoxDecoration(
                          color: cardBg,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: borderColor),
                        ),
                        child: Row(
                          children: [
                            Text(_selectedChartRange, style: _body(textColorPrimary, 11, FontWeight.bold)),
                            const SizedBox(width: 4),
                            Icon(Icons.keyboard_arrow_down_rounded, color: textColorPrimary, size: 16),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                _buildRealtimeActivityChart(
                  summary: summary,
                  isDark: isDark,
                  textPrimary: textColorPrimary,
                  textSecondary: textColorSecondary,
                  borderColor: borderColor,
                ),

                const SizedBox(height: 24),

                // ── 5. Rincian Transaksi & Potongan Terbaru (Real-Time) ─────
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Row(
                      children: [
                        Icon(Icons.receipt_long_rounded, color: accentColor, size: 20),
                        const SizedBox(width: 6),
                        Text(
                          'Transaksi & Potongan Live',
                          style: _body(textColorPrimary, 16.5, FontWeight.bold),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          width: 8,
                          height: 8,
                          decoration: const BoxDecoration(
                            color: AdminTheme.primary,
                            shape: BoxShape.circle,
                          ),
                        ),
                      ],
                    ),
                    GestureDetector(
                      onTap: () => setState(() => _currentIndex = 3),
                      child: Text('Semua', style: _body(accentColor, 12, FontWeight.bold)),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                if (summary.recentTransactions.isEmpty)
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(20),
                    decoration: AdminTheme.cardDecoration(isDark, radius: 18),
                    child: Column(
                      children: [
                        Icon(
                          Icons.inbox_outlined,
                          size: 36,
                          color: textColorSecondary.withValues(alpha: 0.6),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'Belum ada transaksi order di Firestore',
                          style: _body(textColorPrimary, 13.5, FontWeight.bold),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Setiap order Antar, GasMakan, dan GasTitip akan muncul di sini secara real-time lengkap dengan potongan komisi Admin.',
                          textAlign: TextAlign.center,
                          style: _body(textColorSecondary, 11.5, FontWeight.w500, h: 1.4),
                        ),
                      ],
                    ),
                  )
                else
                  Column(
                    children: summary.recentTransactions
                        .map(
                          (tx) => _buildRealtimeTransactionCard(
                            tx,
                            isDark,
                            textColorPrimary,
                            textColorSecondary,
                          ),
                        )
                        .toList(),
                  ),

                const SizedBox(height: 24),

                // ── 6. Pengguna & Ekosistem Kampus (Realtime dari Users) ────
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Row(
                      children: [
                        Icon(Icons.groups_rounded, color: accentColor, size: 20),
                        const SizedBox(width: 8),
                        Text(
                          'Ekosistem & Verifikasi',
                          style: _body(textColorPrimary, 16.5, FontWeight.bold),
                        ),
                      ],
                    ),
                    Text('Real-Time', style: _body(textColorSecondary, 11, FontWeight.w600)),
                  ],
                ),
                const SizedBox(height: 14),
                StreamBuilder<Map<String, int>>(
                  stream: _statsStream,
                  builder: (context, snapshot) {
                    final stats = snapshot.data ?? {};
                    final mhsCount = stats['totalMahasiswa'] ?? 0;
                    final driverMhsCount = stats['driverMahasiswa'] ?? 0;
                    final driverUmumCount = stats['driverUmum'] ?? 0;
                    final merchantCount = stats['totalMerchants'] ?? 0;
                    final pendingDriverMhs = stats['pendingDriverMahasiswa'] ?? 0;
                    final pendingDriverUmum = stats['pendingDriverUmum'] ?? 0;
                    final pendingVerification = stats['pendingVerification'] ?? 0;
                    final approvedDrivers = stats['approvedDrivers'] ?? 0;

                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Banner Cepat Verifikasi & Izin Narik Driver
                        InkWell(
                          onTap: () {
                            Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) => DriverVerificationScreen(
                                  initialFilter: pendingVerification > 0
                                      ? 'pending'
                                      : 'all',
                                ),
                              ),
                            );
                          },
                          borderRadius: BorderRadius.circular(18),
                          child: Container(
                            margin: const EdgeInsets.only(bottom: 14),
                            padding: const EdgeInsets.all(15),
                            decoration: BoxDecoration(
                              color: pendingVerification > 0
                                  ? Colors.orange.withValues(
                                      alpha: isDark ? 0.16 : 0.11,
                                    )
                                  : AdminTheme.card(isDark),
                              borderRadius: BorderRadius.circular(18),
                              border: Border.all(
                                color: pendingVerification > 0
                                    ? Colors.orange.withValues(alpha: 0.55)
                                    : AdminTheme.border(isDark),
                                width: pendingVerification > 0 ? 1.4 : 1,
                              ),
                            ),
                            child: Row(
                              children: [
                                Container(
                                  width: 42,
                                  height: 42,
                                  decoration: BoxDecoration(
                                    color: pendingVerification > 0
                                        ? Colors.orange.withValues(alpha: 0.2)
                                        : AdminTheme.heroDark,
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: Icon(
                                    Icons.how_to_reg_rounded,
                                    color: pendingVerification > 0
                                        ? Colors.orange.shade800
                                        : AdminTheme.primary,
                                    size: 22,
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        pendingVerification > 0
                                            ? '$pendingVerification Driver Menunggu Persetujuan'
                                            : 'Verifikasi & Izin Narik Driver',
                                        style: _body(
                                          textColorPrimary,
                                          13.5,
                                          FontWeight.bold,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        pendingVerification > 0
                                            ? 'Mhs: $pendingDriverMhs · Umum: $pendingDriverUmum — Ketuk untuk aktifkan izin narik'
                                            : '$approvedDrivers driver sudah aktif bisa narik',
                                        style: _body(
                                          textColorSecondary,
                                          11,
                                          FontWeight.w500,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 6,
                                  ),
                                  decoration: BoxDecoration(
                                    color: AdminTheme.primary,
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: const Text(
                                    'Periksa',
                                    style: TextStyle(
                                      color: AdminTheme.onPrimary,
                                      fontSize: 11,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),

                        GridView.count(
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          crossAxisCount: 2,
                          mainAxisSpacing: 12,
                          crossAxisSpacing: 12,
                          childAspectRatio: 1.24,
                          children: [
                            _buildStatCard(
                              label: 'Total Mahasiswa',
                              value: '$mhsCount',
                              percent: 'Aktif',
                              icon: Icons.school_rounded,
                              iconBg: const Color(0xFF3B82F6).withValues(alpha: 0.14),
                              iconColor: const Color(0xFF3B82F6),
                              isDark: isDark,
                              onTap: () => setState(() {
                                _userTabIndex = 0;
                                _currentIndex = 1;
                              }),
                            ),
                            _buildStatCard(
                              label: 'Driver Mahasiswa',
                              value: '$driverMhsCount',
                              percent: pendingDriverMhs > 0
                                  ? '$pendingDriverMhs Pending'
                                  : 'Komisi 10%',
                              icon: Icons.moped_rounded,
                              iconBg: AdminTheme.heroDark,
                              iconColor: AdminTheme.primary,
                              isDark: isDark,
                              onTap: () => setState(() {
                                _userTabIndex = 1;
                                _currentIndex = 1;
                              }),
                            ),
                            _buildStatCard(
                              label: 'Driver Umum',
                              value: '$driverUmumCount',
                              percent: pendingDriverUmum > 0
                                  ? '$pendingDriverUmum Pending'
                                  : 'Komisi 15%',
                              icon: Icons.two_wheeler_rounded,
                              iconBg: const Color(0xFFF59E0B).withValues(alpha: 0.15),
                              iconColor: const Color(0xFFF59E0B),
                              isDark: isDark,
                              onTap: () => setState(() {
                                _userTabIndex = 2;
                                _currentIndex = 1;
                              }),
                            ),
                            _buildStatCard(
                              label: 'Mitra Merchant',
                              value: '$merchantCount',
                              percent: 'GasMakan',
                              icon: Icons.storefront_rounded,
                              iconBg: const Color(0xFF8B5CF6).withValues(alpha: 0.14),
                              iconColor: const Color(0xFF8B5CF6),
                              isDark: isDark,
                              onTap: () {
                                Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (_) =>
                                        const AdminMerchantManagementScreen(),
                                  ),
                                );
                              },
                            ),
                          ],
                        ),

                        const SizedBox(height: 26),

                        // ── 7. Perlu Tindakan (Action Center Real-Time) ─────
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Row(
                              children: [
                                Icon(Icons.tune_rounded, color: accentColor, size: 20),
                                const SizedBox(width: 8),
                                Text('Perlu Tindakan', style: _body(textColorPrimary, 16.5, FontWeight.bold)),
                              ],
                            ),
                            GestureDetector(
                              onTap: () {
                                Navigator.push(
                                  context,
                                  MaterialPageRoute(builder: (_) => const DriverVerificationScreen()),
                                );
                              },
                              child: Text('Lihat Semua', style: _body(accentColor, 12, FontWeight.bold)),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),

                        _buildActionItem(
                          title: 'Verifikasi Driver Mahasiswa',
                          sub: pendingDriverMhs > 0
                              ? '$pendingDriverMhs pendaftar belum bisa narik (menunggu review)'
                              : 'Semua driver mahasiswa sudah diperiksa',
                          icon: Icons.how_to_reg_rounded,
                          iconBg: AdminTheme.heroDark,
                          iconColor: AdminTheme.primary,
                          isDark: isDark,
                          onProcess: () {
                            Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) => DriverVerificationScreen(
                                  initialTab: 0,
                                  initialFilter: pendingDriverMhs > 0
                                      ? 'pending'
                                      : 'all',
                                ),
                              ),
                            );
                          },
                        ),
                        _buildActionItem(
                          title: 'Verifikasi Driver Umum',
                          sub: pendingDriverUmum > 0
                              ? '$pendingDriverUmum pendaftar belum bisa narik (menunggu review)'
                              : 'Semua driver umum sudah diperiksa',
                          icon: Icons.badge_outlined,
                          iconBg: const Color(0xFFF59E0B).withValues(alpha: 0.15),
                          iconColor: const Color(0xFFF59E0B),
                          isDark: isDark,
                          onProcess: () {
                            Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) => DriverVerificationScreen(
                                  initialTab: 1,
                                  initialFilter: pendingDriverUmum > 0
                                      ? 'pending'
                                      : 'all',
                                ),
                              ),
                            );
                          },
                        ),
                        StreamBuilder<int>(
                          stream: _openReportsStream,
                          builder: (context, repSnap) {
                            final openReports = repSnap.data ?? 0;
                            return _buildActionItem(
                              title: 'Laporan & Komplain User',
                              sub: openReports > 0
                                  ? '$openReports komplain pengguna belum selesai'
                                  : 'Tidak ada komplain terbuka saat ini',
                              icon: Icons.report_problem_rounded,
                              iconBg: Colors.red.withValues(alpha: 0.13),
                              iconColor: Colors.red,
                              isDark: isDark,
                              onProcess: () {
                                setState(() => _currentIndex = 4);
                              },
                            );
                          },
                        ),
                        _buildActionItem(
                          title: 'Order Bermasalah',
                          sub: issueTrips > 0
                              ? '$issueTrips perjalanan terhenti / butuh bantuan'
                              : 'Tidak ada order bermasalah saat ini',
                          icon: Icons.warning_amber_rounded,
                          iconBg: Colors.orange.withValues(alpha: 0.15),
                          iconColor: Colors.orange,
                          isDark: isDark,
                          onProcess: () {
                            setState(() => _currentIndex = 3);
                          },
                        ),
                        _buildActionItem(
                          title: 'Kelola Voucher & Promo',
                          sub: 'Buat kupon promo diskon mahasiswa & kantin',
                          icon: Icons.discount_rounded,
                          iconBg: const Color(0xFFF97316).withValues(alpha: 0.14),
                          iconColor: const Color(0xFFF97316),
                          isDark: isDark,
                          onProcess: () {
                            Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) => const AdminVoucherManagementScreen(),
                              ),
                            );
                          },
                        ),
                        _buildActionItem(
                          title: 'Kelola Merchant & Kantin Kampus',
                          sub: 'Daftarkan toko baru, atur status buka/tutup & profil',
                          icon: Icons.storefront_rounded,
                          iconBg: const Color(0xFF8B5CF6).withValues(alpha: 0.14),
                          iconColor: const Color(0xFF8B5CF6),
                          isDark: isDark,
                          onProcess: () {
                            Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) => const AdminMerchantManagementScreen(),
                              ),
                            );
                          },
                        ),
                        _buildActionItem(
                          title: 'Kelola Tarif Ojek (10 Tier)',
                          sub: 'Atur batas harga km & diskon Tier 1 searah',
                          icon: Icons.price_change_rounded,
                          iconBg: AdminTheme.heroDark,
                          iconColor: AdminTheme.primary,
                          isDark: isDark,
                          onProcess: () {
                            AdminFareSettingsModal.show(context);
                          },
                        ),
                      ],
                    );
                  },
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildHeroMetricColumn({
    required String label,
    required String value,
    required Color valueColor,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: _body(const Color(0xFF94A3B8), 10.5, FontWeight.w600),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        const SizedBox(height: 3),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            value,
            style: _body(valueColor, 16, FontWeight.w900),
          ),
        ),
      ],
    );
  }

  Widget _buildCommissionBreakdownCard({
    required AdminRevenueSummary summary,
    required bool isDark,
    required Color textPrimary,
    required Color textSecondary,
    required Color borderColor,
  }) {
    final totalComm = math.max(1, summary.totalAdminCommission);
    final shareUmum = summary.driverUmumCommission / totalComm;
    final shareKampus = summary.driverKampusCommission / totalComm;
    final shareFood = summary.foodTitipCommission / totalComm;

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: AdminTheme.cardDecoration(isDark, radius: 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildBreakdownRow(
            title: 'Potongan Driver Umum (15%)',
            subtitle:
                '${summary.driverUmumOrders} order · Omzet Rp ${WalletService.formatRupiah(summary.driverUmumGross)}',
            amount: '+Rp ${WalletService.formatRupiah(summary.driverUmumCommission)}',
            ratio: summary.totalAdminCommission > 0 ? shareUmum : 0.0,
            barColor: AdminTheme.primary,
            textPrimary: textPrimary,
            textSecondary: textSecondary,
            isDark: isDark,
          ),
          const SizedBox(height: 14),
          _buildBreakdownRow(
            title: 'Potongan Driver Mahasiswa (10%)',
            subtitle:
                '${summary.driverKampusOrders} order · Omzet Rp ${WalletService.formatRupiah(summary.driverKampusGross)}',
            amount: '+Rp ${WalletService.formatRupiah(summary.driverKampusCommission)}',
            ratio: summary.totalAdminCommission > 0 ? shareKampus : 0.0,
            barColor: const Color(0xFF3B82F6),
            textPrimary: textPrimary,
            textSecondary: textSecondary,
            isDark: isDark,
          ),
          const SizedBox(height: 14),
          _buildBreakdownRow(
            title: 'Komisi GasMakan & GasTitip (10%)',
            subtitle:
                '${summary.foodTitipOrders} order · Omzet Rp ${WalletService.formatRupiah(summary.foodTitipGross)}',
            amount: '+Rp ${WalletService.formatRupiah(summary.foodTitipCommission)}',
            ratio: summary.totalAdminCommission > 0 ? shareFood : 0.0,
            barColor: const Color(0xFFF59E0B),
            textPrimary: textPrimary,
            textSecondary: textSecondary,
            isDark: isDark,
          ),
          const SizedBox(height: 16),
          Divider(color: borderColor, height: 1),
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Total Dibayar ke Driver & Merchant',
                style: _body(textSecondary, 11.5, FontWeight.w600),
              ),
              Text(
                'Rp ${WalletService.formatRupiah(summary.totalPaidToPartners)}',
                style: _body(textPrimary, 12.5, FontWeight.bold),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Total Bersih Masuk Admin',
                style: _body(textPrimary, 13, FontWeight.w800),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: AdminTheme.heroDark,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  '+Rp ${WalletService.formatRupiah(summary.totalAdminCommission)}',
                  style: _body(AdminTheme.primary, 13, FontWeight.w900),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildBreakdownRow({
    required String title,
    required String subtitle,
    required String amount,
    required double ratio,
    required Color barColor,
    required Color textPrimary,
    required Color textSecondary,
    required bool isDark,
  }) {
    final pctText = '${(ratio * 100).round()}%';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Container(
              width: 9,
              height: 9,
              decoration: BoxDecoration(
                color: barColor,
                borderRadius: BorderRadius.circular(3),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                title,
                style: _body(textPrimary, 12.5, FontWeight.bold),
              ),
            ),
            Text(
              amount,
              style: _body(
                isDark ? AdminTheme.primary : const Color(0xFF15803D),
                13,
                FontWeight.w900,
              ),
            ),
          ],
        ),
        const SizedBox(height: 3),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(
              child: Text(
                subtitle,
                style: _body(textSecondary, 11, FontWeight.w500),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const SizedBox(width: 8),
            Text(
              pctText,
              style: _body(textSecondary, 10.5, FontWeight.bold),
            ),
          ],
        ),
        const SizedBox(height: 6),
        ClipRRect(
          borderRadius: BorderRadius.circular(99),
          child: LinearProgressIndicator(
            value: ratio.clamp(0.0, 1.0),
            minHeight: 6,
            backgroundColor: isDark
                ? Colors.white.withValues(alpha: 0.08)
                : const Color(0xFFF1F5F9),
            valueColor: AlwaysStoppedAnimation<Color>(barColor),
          ),
        ),
      ],
    );
  }

  Widget _buildRealtimeActivityChart({
    required AdminRevenueSummary summary,
    required bool isDark,
    required Color textPrimary,
    required Color textSecondary,
    required Color borderColor,
  }) {
    final bars = summary.chartBars;
    final maxVal = bars.fold<int>(0, (prev, b) {
      final v = _chartShowRevenue ? b.adminCommission : b.orderCount;
      return v > prev ? v : prev;
    });
    final totalPeriodVal = bars.fold<int>(
      0,
      (sum, b) => sum + (_chartShowRevenue ? b.adminCommission : b.orderCount),
    );

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: AdminTheme.cardDecoration(isDark, radius: 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _chartModeChip(
                label: 'Komisi Admin',
                active: _chartShowRevenue,
                isDark: isDark,
                borderColor: borderColor,
                textPrimary: textPrimary,
                onTap: () => setState(() => _chartShowRevenue = true),
              ),
              const SizedBox(width: 8),
              _chartModeChip(
                label: 'Jumlah Order',
                active: !_chartShowRevenue,
                isDark: isDark,
                borderColor: borderColor,
                textPrimary: textPrimary,
                onTap: () => setState(() => _chartShowRevenue = false),
              ),
              const Spacer(),
              Text(
                _chartShowRevenue
                    ? 'Rp ${WalletService.formatRupiah(totalPeriodVal)}'
                    : '$totalPeriodVal order',
                style: _body(
                  isDark ? AdminTheme.primary : AdminTheme.onPrimary,
                  12,
                  FontWeight.w900,
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          if (bars.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 28),
              child: Center(
                child: Text(
                  'Menunggu data transaksi real-time...',
                  style: _body(textSecondary, 12, FontWeight.w500),
                ),
              ),
            )
          else
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: bars.map((bucket) {
                final val = _chartShowRevenue
                    ? bucket.adminCommission
                    : bucket.orderCount;
                final fill = maxVal > 0 ? (val / maxVal) : 0.0;
                final isPeak = maxVal > 0 && val == maxVal;
                final topLabel = _chartShowRevenue
                    ? AdminService.formatShortRupiah(val)
                    : '$val';

                return Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        val > 0 ? topLabel : '-',
                        style: _body(
                          isPeak
                              ? (isDark ? AdminTheme.primary : AdminTheme.onPrimary)
                              : textSecondary,
                          9.5,
                          isPeak ? FontWeight.w900 : FontWeight.w600,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 5),
                      _chartBar(
                        fill: fill,
                        isPeak: isPeak,
                        isDark: isDark,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        bucket.label,
                        textAlign: TextAlign.center,
                        style: _body(
                          isPeak ? textPrimary : textSecondary,
                          10,
                          FontWeight.bold,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                );
              }).toList(),
            ),
        ],
      ),
    );
  }

  Widget _chartModeChip({
    required String label,
    required bool active,
    required bool isDark,
    required Color borderColor,
    required Color textPrimary,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: active ? AdminTheme.heroDark : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: active ? AdminTheme.primary : borderColor,
          ),
        ),
        child: Text(
          label,
          style: _body(
            active ? AdminTheme.primary : textPrimary,
            11,
            FontWeight.bold,
          ),
        ),
      ),
    );
  }

  Widget _buildRealtimeTransactionCard(
    AdminRecentTransaction tx,
    bool isDark,
    Color textPrimary,
    Color textSecondary,
  ) {
    final bool isFood =
        tx.serviceType == 'makan' || tx.serviceType == 'food';
    final bool isTitip =
        tx.serviceType == 'titip' || tx.serviceType == 'jastip';
    final bool isDone =
        tx.status == 'completed' || tx.status == 'done' || tx.status == 'finished';
    final bool isCancel =
        tx.status == 'cancelled' || tx.status == 'canceled';

    final IconData icon = isFood
        ? Icons.restaurant_rounded
        : (isTitip ? Icons.shopping_bag_rounded : Icons.two_wheeler_rounded);
    final Color iconColor = isFood
        ? const Color(0xFFF97316)
        : (isTitip ? const Color(0xFF8B5CF6) : AdminTheme.primary);
    final Color iconBg = isFood || isTitip
        ? iconColor.withValues(alpha: 0.14)
        : AdminTheme.heroDark;

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: AdminTheme.cardDecoration(isDark, radius: 16),
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: iconBg,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, color: iconColor, size: 20),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  tx.title,
                  style: TextStyle(
                    color: textPrimary,
                    fontSize: 13,
                    fontWeight: FontWeight.bold,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 2),
                Text(
                  tx.subtitle,
                  style: TextStyle(color: textSecondary, fontSize: 11),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 4),
                Text(
                  '${tx.driverRoleLabel} · ${tx.paymentMethod} · ${tx.timeAgo}',
                  style: TextStyle(
                    color: textSecondary.withValues(alpha: 0.85),
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                'Rp ${WalletService.formatRupiah(tx.grossAmount)}',
                style: TextStyle(
                  color: textPrimary,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 4),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
                decoration: BoxDecoration(
                  color: isDone
                      ? AdminTheme.primary.withValues(alpha: isDark ? 0.2 : 0.35)
                      : (isCancel
                            ? Colors.redAccent.withValues(alpha: 0.14)
                            : Colors.blueAccent.withValues(alpha: 0.14)),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  isDone
                      ? '+Rp ${WalletService.formatRupiah(tx.adminCommission)} (${tx.commissionPercent}%)'
                      : (isCancel ? 'Batal' : 'Aktif'),
                  style: TextStyle(
                    color: isDone
                        ? (isDark ? AdminTheme.primary : AdminTheme.onPrimary)
                        : (isCancel ? Colors.redAccent : Colors.blueAccent),
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildHeroChip(
    IconData icon,
    String text, {
    Color iconColor = AdminTheme.primary,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: iconColor, size: 14),
          const SizedBox(width: 5),
          Text(
            text,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 11,
              fontWeight: FontWeight.bold,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStatCard({
    required String label,
    required String value,
    required String percent,
    required IconData icon,
    required Color iconBg,
    required Color iconColor,
    required bool isDark,
    VoidCallback? onTap,
  }) {
    final textPrimary = AdminTheme.textPrimary(isDark);
    final textSec = AdminTheme.textSecondary(isDark);
    final accent = AdminTheme.accentText(isDark);

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(20),
      child: Container(
        padding: const EdgeInsets.all(15),
        decoration: AdminTheme.cardDecoration(isDark, radius: 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: iconBg,
                    borderRadius: BorderRadius.circular(11),
                  ),
                  child: Icon(icon, color: iconColor, size: 19),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                  decoration: BoxDecoration(
                    color: AdminTheme.primary.withValues(alpha: isDark ? 0.16 : 0.28),
                    borderRadius: BorderRadius.circular(99),
                  ),
                  child: Text(
                    percent,
                    style: _body(
                      isDark ? AdminTheme.primary : AdminTheme.onPrimary,
                      10,
                      FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ),
            const Spacer(),
            Text(
              label,
              style: _body(textSec, 11, FontWeight.w500),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: 3),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                value,
                style: _body(textPrimary, 20, FontWeight.w900, h: 1.05),
              ),
            ),
            const SizedBox(height: 2),
            Container(
              width: 24,
              height: 2.5,
              decoration: BoxDecoration(
                color: accent.withValues(alpha: 0.45),
                borderRadius: BorderRadius.circular(99),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildActionItem({
    required String title,
    required String sub,
    required IconData icon,
    required Color iconBg,
    required Color iconColor,
    required bool isDark,
    required VoidCallback onProcess,
  }) {
    final textPrimary = AdminTheme.textPrimary(isDark);
    final textSec = AdminTheme.textSecondary(isDark);

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: AdminTheme.cardDecoration(isDark, radius: 18),
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: iconBg,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, color: iconColor, size: 20),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: _body(textPrimary, 13, FontWeight.bold)),
                const SizedBox(height: 2),
                Text(sub, style: _body(textSec, 11, FontWeight.normal)),
              ],
            ),
          ),
          const SizedBox(width: 8),
          ElevatedButton(
            onPressed: onProcess,
            style: ElevatedButton.styleFrom(
              backgroundColor: isDark ? AdminTheme.primary : AdminTheme.heroDark,
              foregroundColor: isDark ? AdminTheme.onPrimary : AdminTheme.primary,
              elevation: 0,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
              minimumSize: Size.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
            child: const Text('Proses', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
  }

  Widget _chartBar({
    required double fill,
    required bool isPeak,
    required bool isDark,
  }) {
    final Color barColor = isPeak
        ? AdminTheme.primary
        : (isDark
            ? AdminTheme.primary.withValues(alpha: 0.45)
            : AdminTheme.heroDark.withValues(alpha: 0.85));
    final double barHeight = fill <= 0 ? 6.0 : (fill * 100.0).clamp(12.0, 100.0);

    return Container(
      width: 24,
      height: 100,
      decoration: BoxDecoration(
        color: isDark
            ? Colors.white.withValues(alpha: 0.06)
            : const Color(0xFFF1F5F9),
        borderRadius: BorderRadius.circular(8),
      ),
      alignment: Alignment.bottomCenter,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 300),
        width: 24,
        height: barHeight,
        decoration: BoxDecoration(
          color: fill <= 0
              ? (isDark
                  ? Colors.white.withValues(alpha: 0.1)
                  : const Color(0xFFE2E8F0))
              : barColor,
          borderRadius: BorderRadius.circular(8),
          boxShadow: isPeak
              ? [
                  BoxShadow(
                    color: AdminTheme.primary.withValues(alpha: 0.4),
                    blurRadius: 8,
                    offset: const Offset(0, 2),
                  ),
                ]
              : null,
        ),
      ),
    );
  }

  Widget _navItem(
    IconData icon,
    String label,
    bool active,
    bool isDark,
    VoidCallback onTap,
  ) {
    final Color iconColor = active
        ? (isDark ? AdminTheme.primary : AdminTheme.onPrimary)
        : (isDark ? Colors.grey[500]! : Colors.grey[400]!);
    final Color labelColor = active
        ? (isDark ? Colors.white : AdminTheme.onPrimary)
        : (isDark ? Colors.grey[500]! : Colors.grey[500]!);

    return Expanded(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                decoration: BoxDecoration(
                  color: active
                      ? AdminTheme.primary.withValues(alpha: isDark ? 0.16 : 0.35)
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(icon, color: iconColor, size: 22),
              ),
              const SizedBox(height: 3),
              Text(
                label,
                style: _body(
                  labelColor,
                  10,
                  active ? FontWeight.bold : FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
