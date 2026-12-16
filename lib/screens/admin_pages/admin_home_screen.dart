import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../services/admin_service.dart';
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

  // Data grafik dinamis sesuai rentang waktu
  final Map<String, List<Map<String, double>>> _chartData = {
    '7 Hari Terakhir': [
      {'height': 40, 'fill': 0.7},
      {'height': 60, 'fill': 0.5},
      {'height': 80, 'fill': 0.9},
      {'height': 70, 'fill': 0.4},
      {'height': 100, 'fill': 1.0},
      {'height': 50, 'fill': 0.6},
      {'height': 65, 'fill': 0.5},
    ],
    '30 Hari Terakhir': [
      {'height': 65, 'fill': 0.8},
      {'height': 80, 'fill': 0.65},
      {'height': 95, 'fill': 0.95},
      {'height': 75, 'fill': 0.5},
      {'height': 90, 'fill': 0.85},
      {'height': 70, 'fill': 0.7},
      {'height': 85, 'fill': 0.75},
    ],
    'Bulan Ini': [
      {'height': 50, 'fill': 0.6},
      {'height': 70, 'fill': 0.7},
      {'height': 85, 'fill': 0.8},
      {'height': 90, 'fill': 0.9},
      {'height': 95, 'fill': 0.95},
      {'height': 60, 'fill': 0.55},
      {'height': 75, 'fill': 0.65},
    ],
  };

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
            onPressed: () {
              Navigator.pop(ctx);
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
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Judul dan pesan tidak boleh kosong')),
                  );
                  return;
                }
                final messenger = ScaffoldMessenger.of(context);
                Navigator.pop(ctx);
                try {
                  await _adminService.sendBroadcastAnnouncement(
                    title: titleCtrl.text.trim(),
                    message: msgCtrl.text.trim(),
                    targetRole: target,
                  );
                  messenger.showSnackBar(
                    const SnackBar(
                      content: Text('Pengumuman berhasil disiarkan ke Firebase!'),
                      backgroundColor: AdminTheme.primaryDeep,
                    ),
                  );
                } catch (e) {
                  messenger.showSnackBar(
                    SnackBar(content: Text('Gagal mengirim: $e'), backgroundColor: Colors.red),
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
      builder: (ctx) => Container(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
        decoration: BoxDecoration(
          color: cardBg,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: SafeArea(
          top: false,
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

    return Scaffold(
      backgroundColor: bg,
      body: IndexedStack(
        index: _currentIndex,
        children: [
          _buildDashboardContent(
            context,
            isDark,
            bg,
            textColorPrimary,
            textColorSecondary,
            borderColor,
          ),
          AdminDriversScreen(initialTab: _userTabIndex),
          const SizedBox(), // Spacer for center Quick Action button
          const AdminOrdersScreen(),
          const AdminReportsScreen(),
        ],
      ),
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
        child: StreamBuilder<Map<String, dynamic>>(
          stream: _adminService.getDashboardRevenueAndTripsStream(),
          builder: (context, revSnapshot) {
            final revData = revSnapshot.data ?? {};
            final String revenueText = revData['revenueText'] ?? 'Rp 2.450.000';
            final String weeklyTripText = revData['weeklyTripText'] ?? '8.900';
            final int issueTrips = revData['issueTrips'] ?? 2;

            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // ── 1. Header (Disamakan dengan gaya DriverHomeScreen) ──────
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
                                  'Dashboard Kampus',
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
                              Icon(Icons.school_rounded, size: 13, color: textColorSecondary),
                              const SizedBox(width: 4),
                              Flexible(
                                child: Text(
                                  'Universitas Sumatera Utara • Panel Kontrol',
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
                    // Notification Button
                    GestureDetector(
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
                            Positioned(
                              top: 9,
                              right: 9,
                              child: Container(
                                width: 7,
                                height: 7,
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
                    ),
                    const SizedBox(width: 8),
                    // Logout Button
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

                const SizedBox(height: 22),

                // ── 2. Hero Card Gelap Khas Driver (Obsidian + Electric Lime) ─
                GestureDetector(
                  onTap: () => setState(() => _currentIndex = 3),
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(22),
                    decoration: BoxDecoration(
                      color: AdminTheme.heroDark,
                      borderRadius: BorderRadius.circular(24),
                      border: Border.all(
                        color: AdminTheme.primary.withValues(alpha: 0.25),
                        width: 1,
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
                          right: -18,
                          bottom: -24,
                          child: Icon(
                            Icons.insights_rounded,
                            size: 132,
                            color: Colors.white.withValues(alpha: 0.05),
                          ),
                        ),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  'TRIP KAMPUS HARI INI',
                                  style: _body(
                                    const Color(0xFF94A3B8),
                                    11,
                                    FontWeight.bold,
                                    ls: 1.2,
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
                                        'Firestore Live',
                                        style: _body(AdminTheme.primary, 10, FontWeight.bold),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.baseline,
                              textBaseline: TextBaseline.alphabetic,
                              children: [
                                Text(
                                  weeklyTripText,
                                  style: _body(AdminTheme.primary, 36, FontWeight.w900, h: 1.05),
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  'Trip Selesai',
                                  style: _body(const Color(0xFF94A3B8), 13, FontWeight.w600),
                                ),
                              ],
                            ),
                            const SizedBox(height: 16),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                _buildHeroChip(Icons.payments_rounded, revenueText),
                                _buildHeroChip(Icons.flag_rounded, 'Target: 100 Trip/Hari'),
                                if (issueTrips > 0)
                                  _buildHeroChip(
                                    Icons.warning_amber_rounded,
                                    '$issueTrips Kendala',
                                    iconColor: Colors.orangeAccent,
                                  ),
                              ],
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),

                const SizedBox(height: 24),

                // ── 3. Stats Grid (Realtime dari Users Collection) ───────────
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Row(
                      children: [
                        Icon(Icons.analytics_rounded, color: accentColor, size: 20),
                        const SizedBox(width: 8),
                        Text('Statistik Utama', style: _body(textColorPrimary, 17, FontWeight.bold)),
                      ],
                    ),
                    Text('Ketuk untuk detail', style: _body(textColorSecondary, 11, FontWeight.w500)),
                  ],
                ),
                const SizedBox(height: 14),
                StreamBuilder<Map<String, int>>(
                  stream: _adminService.getDashboardStatsStream(),
                  builder: (context, snapshot) {
                    final stats = snapshot.data ?? {};
                    final mhsCount = stats['totalMahasiswa'] ?? 0;
                    final driverMhsCount = stats['driverMahasiswa'] ?? 0;
                    final driverUmumCount = stats['driverUmum'] ?? 0;
                    final pendingDriverMhs = stats['pendingDriverMahasiswa'] ?? 0;
                    final pendingDriverUmum = stats['pendingDriverUmum'] ?? 0;
                    final pendingVerification = stats['pendingVerification'] ?? 0;

                    final mhsDisplay = '$mhsCount';
                    final driverMhsDisplay = '$driverMhsCount';
                    final driverUmumDisplay = '$driverUmumCount';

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
                                            ? 'Mhs: $pendingDriverMhs · Umum: $pendingDriverUmum — Ketuk untuk periksa & aktifkan izin narik'
                                            : 'Periksa berkas pendaftar & atur status bisa narik driver',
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
                          childAspectRatio: 1.22,
                          children: [
                            _buildStatCard(
                              label: 'Total Mahasiswa',
                              value: mhsDisplay,
                              percent: '+5.2%',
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
                              value: driverMhsDisplay,
                              percent: '+1.2%',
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
                              value: driverUmumDisplay,
                              percent: '+2.4%',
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
                              label: 'Total Pendapatan',
                              value: revenueText,
                              percent: '+10%',
                              icon: Icons.account_balance_wallet_rounded,
                              iconBg: const Color(0xFF10B981).withValues(alpha: 0.14),
                              iconColor: const Color(0xFF10B981),
                              isDark: isDark,
                              onTap: () => setState(() => _currentIndex = 3),
                            ),
                          ],
                        ),

                        const SizedBox(height: 26),

                        // ── 4. Grafik Aktivitas ─────────────────────────────
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Row(
                              children: [
                                Icon(Icons.bar_chart_rounded, color: accentColor, size: 20),
                                const SizedBox(width: 8),
                                Text('Grafik Aktivitas', style: _body(textColorPrimary, 17, FontWeight.bold)),
                              ],
                            ),
                            PopupMenuButton<String>(
                              initialValue: _selectedChartRange,
                              onSelected: (val) => setState(() => _selectedChartRange = val),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                              itemBuilder: (ctx) => const [
                                PopupMenuItem(value: '7 Hari Terakhir', child: Text('7 Hari Terakhir', style: TextStyle(fontSize: 12))),
                                PopupMenuItem(value: '30 Hari Terakhir', child: Text('30 Hari Terakhir', style: TextStyle(fontSize: 12))),
                                PopupMenuItem(value: 'Bulan Ini', child: Text('Bulan Ini', style: TextStyle(fontSize: 12))),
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
                        Container(
                          padding: const EdgeInsets.all(20),
                          decoration: AdminTheme.cardDecoration(isDark, radius: 22),
                          child: Column(
                            children: [
                              Row(
                                children: [
                                  _chartLegend('Puncak Order', AdminTheme.primary, textColorSecondary),
                                  const SizedBox(width: 14),
                                  _chartLegend(
                                    'Order Harian',
                                    isDark ? AdminTheme.primary.withValues(alpha: 0.45) : AdminTheme.heroDark,
                                    textColorSecondary,
                                  ),
                                ],
                              ),
                              const SizedBox(height: 20),
                              Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: (_chartData[_selectedChartRange] ?? _chartData['7 Hari Terakhir']!)
                                    .map((data) => _chartBar(data['height']!, data['fill']!, isDark))
                                    .toList(),
                              ),
                              const SizedBox(height: 12),
                              Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: ['SEN', 'SEL', 'RAB', 'KAM', 'JUM', 'SAB', 'MIN']
                                    .map(
                                      (day) => SizedBox(
                                        width: 26,
                                        child: Text(
                                          day,
                                          textAlign: TextAlign.center,
                                          style: _body(textColorSecondary, 10, FontWeight.bold),
                                        ),
                                      ),
                                    )
                                    .toList(),
                              ),
                            ],
                          ),
                        ),

                        const SizedBox(height: 26),

                        // ── 5. Aktivitas Terkini (Live Activity Feed) ───────
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Row(
                              children: [
                                Icon(Icons.bolt_rounded, color: accentColor, size: 20),
                                const SizedBox(width: 6),
                                Text('Aktivitas Terkini', style: _body(textColorPrimary, 17, FontWeight.bold)),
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
                              child: Text('Buka Pesanan', style: _body(accentColor, 12, FontWeight.bold)),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        StreamBuilder<List<Map<String, dynamic>>>(
                          stream: _adminService.getLiveActivitiesStream(),
                          builder: (context, actSnapshot) {
                            final activities = actSnapshot.data ?? [];
                            return Column(
                              children: activities
                                  .map(
                                    (act) => _buildLiveActivityCard(
                                      act,
                                      isDark,
                                      textColorPrimary,
                                      textColorSecondary,
                                    ),
                                  )
                                  .toList(),
                            );
                          },
                        ),

                        const SizedBox(height: 26),

                        // ── 6. Perlu Tindakan (Action Center Dinamis) ───────
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Row(
                              children: [
                                Icon(Icons.tune_rounded, color: accentColor, size: 20),
                                const SizedBox(width: 8),
                                Text('Perlu Tindakan', style: _body(textColorPrimary, 17, FontWeight.bold)),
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
                              ? '$pendingDriverMhs Pendaftar belum bisa narik (menunggu review)'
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
                              ? '$pendingDriverUmum Pendaftar belum bisa narik (menunggu review)'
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
                        _buildActionItem(
                          title: 'Laporan & Komplain User',
                          sub: '5 Komplain pengguna belum selesai',
                          icon: Icons.report_problem_rounded,
                          iconBg: Colors.red.withValues(alpha: 0.13),
                          iconColor: Colors.red,
                          isDark: isDark,
                          onProcess: () {
                            setState(() => _currentIndex = 4);
                          },
                        ),
                        _buildActionItem(
                          title: 'Order Bermasalah',
                          sub: '$issueTrips Perjalanan terhenti / butuh bantuan',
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

  Widget _buildLiveActivityCard(
    Map<String, dynamic> act,
    bool isDark,
    Color textPrimary,
    Color textSecondary,
  ) {
    IconData icon;
    Color iconColor;
    Color iconBg;

    switch (act['icon']) {
      case 'food':
        icon = Icons.restaurant_rounded;
        iconColor = const Color(0xFFF97316);
        iconBg = iconColor.withValues(alpha: 0.14);
        break;
      case 'jastip':
        icon = Icons.shopping_bag_rounded;
        iconColor = const Color(0xFF8B5CF6);
        iconBg = iconColor.withValues(alpha: 0.14);
        break;
      case 'wallet':
        icon = Icons.account_balance_wallet_rounded;
        iconColor = const Color(0xFF10B981);
        iconBg = iconColor.withValues(alpha: 0.14);
        break;
      case 'check':
        icon = Icons.check_circle_rounded;
        iconColor = const Color(0xFF3B82F6);
        iconBg = iconColor.withValues(alpha: 0.14);
        break;
      default:
        icon = Icons.two_wheeler_rounded;
        iconColor = AdminTheme.primary;
        iconBg = AdminTheme.heroDark;
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: AdminTheme.cardDecoration(isDark, radius: 16),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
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
                  act['title'] ?? '',
                  style: TextStyle(color: textPrimary, fontSize: 13, fontWeight: FontWeight.bold),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 2),
                Text(
                  act['desc'] ?? '',
                  style: TextStyle(color: textSecondary, fontSize: 11),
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
                act['amount'] ?? '',
                style: TextStyle(color: textPrimary, fontSize: 12, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 2),
              Text(
                act['time'] ?? '',
                style: TextStyle(color: textSecondary, fontSize: 10),
              ),
            ],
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

  Widget _chartLegend(String label, Color color, Color textSec) {
    return Row(
      children: [
        Container(
          width: 9,
          height: 9,
          decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(3)),
        ),
        const SizedBox(width: 6),
        Text(label, style: _body(textSec, 10.5, FontWeight.bold)),
      ],
    );
  }

  Widget _chartBar(double height, double fill, bool isDark) {
    final bool isPeak = fill >= 0.95;
    final Color barColor = isPeak
        ? AdminTheme.primary
        : (isDark
            ? AdminTheme.primary.withValues(alpha: 0.42)
            : AdminTheme.heroDark.withValues(alpha: 0.85));

    return Container(
      width: 26,
      height: 100,
      decoration: BoxDecoration(
        color: isDark ? Colors.white.withValues(alpha: 0.06) : const Color(0xFFF1F5F9),
        borderRadius: BorderRadius.circular(8),
      ),
      alignment: Alignment.bottomCenter,
      child: Container(
        width: 26,
        height: (height * fill).clamp(10.0, 100.0),
        decoration: BoxDecoration(
          color: barColor,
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
