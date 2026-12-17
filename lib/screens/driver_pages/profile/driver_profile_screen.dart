import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import '../../../main.dart';
import '../../../models/user_model.dart';
import '../../../services/auth_services.dart';
import '../../../services/zone_service.dart';
import '../../login_screen.dart';
import '../../main_pages/home_screen.dart';
import '../../main_pages/jadwal_kuliah_screen.dart';
import '../../notifications_screen.dart';
import '../../wallet_screen.dart';

const Color kPrimary = Color(0xFFC0F637);

class DriverProfileScreen extends StatefulWidget {
  final VoidCallback onBack;

  const DriverProfileScreen({super.key, required this.onBack});

  @override
  State<DriverProfileScreen> createState() => _DriverProfileScreenState();
}

class _DriverProfileScreenState extends State<DriverProfileScreen> {
  Stream<DocumentSnapshot<Map<String, dynamic>>>? _userStream;

  @override
  void initState() {
    super.initState();
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid != null) {
      _userStream = FirebaseFirestore.instance
          .collection('users')
          .doc(uid)
          .snapshots()
          .asBroadcastStream();
    }
  }

  Future<void> _switchToPassengerMode() async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid != null) {
      // Matikan status online driver saat beralih ke Mode Pelanggan
      // (role di Firestore tetap 'driver_kampus' agar bisa kembali kapan saja)
      try {
        await FirebaseFirestore.instance.collection('users').doc(uid).set({
          'isOnline': false,
          'updatedAt': DateTime.now().toIso8601String(),
        }, SetOptions(merge: true));
      } catch (_) {}
    }
    if (!mounted) return;
    Navigator.pushAndRemoveUntil(
      context,
      MaterialPageRoute(builder: (_) => const HomeScreen()),
      (route) => false,
    );
  }

  void _showEditVehicleModal(
    BuildContext context, {
    required String currentName,
    required String currentPhone,
    required String currentPlate,
    required String currentBrand,
    required String currentYear,
    required Color cardBg,
  }) {
    final nameCtrl = TextEditingController(text: currentName);
    final phoneCtrl = TextEditingController(text: currentPhone);
    final plateCtrl = TextEditingController(text: currentPlate == '-' ? '' : currentPlate);
    final brandCtrl = TextEditingController(text: currentBrand == '-' ? '' : currentBrand);
    final yearCtrl = TextEditingController(text: currentYear == '-' ? '' : currentYear);

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: cardBg,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        return Padding(
          padding: EdgeInsets.only(
            left: 24,
            right: 24,
            top: 24,
            bottom: MediaQuery.of(ctx).viewInsets.bottom + 24,
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Edit Profil & Kendaraan Driver',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Nama Lengkap',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: phoneCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Nomor WhatsApp / HP',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: plateCtrl,
                        textCapitalization: TextCapitalization.characters,
                        decoration: const InputDecoration(
                          labelText: 'Nomor BK / Plat Motor',
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: brandCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Nama / Merk Motor',
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: yearCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Tahun Pembuatan Motor',
                    hintText: 'Contoh: 2022',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 20),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: kPrimary,
                      foregroundColor: Colors.black,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    onPressed: () async {
                      final uid = FirebaseAuth.instance.currentUser?.uid;
                      if (uid != null) {
                        final parsedYear = int.tryParse(yearCtrl.text.trim());
                        await FirebaseFirestore.instance
                            .collection('users')
                            .doc(uid)
                            .set({
                              'name': nameCtrl.text.trim(),
                              'phone': phoneCtrl.text.trim(),
                              'vehiclePlate': plateCtrl.text.trim().toUpperCase(),
                              'vehicleBrand': brandCtrl.text.trim(),
                              'vehicleYear': ?parsedYear,
                              'updatedAt': DateTime.now().toIso8601String(),
                            }, SetOptions(merge: true));
                      }
                      if (!ctx.mounted) return;
                      Navigator.pop(ctx);
                    },
                    child: const Text(
                      'Simpan Perubahan',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bgColor = isDark ? const Color(0xFF1D2210) : Colors.white;
    final textColor = isDark ? const Color(0xFFF1F5F9) : const Color(0xFF0F172A);
    final textMutedColor = isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B);
    final cardBg = isDark ? const Color(0xFF1E293B) : const Color(0xFFF8FAFC);
    final borderColor = isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0);

    return Container(
      color: bgColor,
      child: SafeArea(
        child: StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
          stream: _userStream ?? const Stream.empty(),
          builder: (context, snapshot) {
            final data = snapshot.data?.data() ?? {};
            final profile = (data['driverProfile'] as Map<String, dynamic>?) ?? {};
            final name = (data['name'] ?? 'Driver Mahasiswa').toString();
            final nim = (data['nim'] ?? '-').toString();
            final phone = (data['phone'] ?? '-').toString();
            final faculty = facultyDisplayName(data['facultas']?.toString());
            final vehiclePlate =
                (data['vehiclePlate'] ?? profile['vehiclePlate'] ?? '-').toString();
            final vehicleBrand =
                (data['vehicleBrand'] ?? profile['vehicleBrand'] ?? '-').toString();
            final rawYear = data['vehicleYear'] ?? profile['vehicleYear'];
            final vehicleYear = (rawYear != null && rawYear.toString().trim().isNotEmpty)
                ? rawYear.toString()
                : '-';
            final totalTrips = (data['totalTrips'] as num?)?.toInt() ?? 0;
            final rating = (data['rating'] as num?)?.toDouble() ?? 0.0;
            final isVerified = data['isVerified'] == true;
            final approvalStatus = UserModel.resolveVerificationStatus(data);
            final canTakeOrders = UserModel.canDriverTakeOrders(data);
            final badgeColor = canTakeOrders
                ? kPrimary
                : (approvalStatus == 'rejected' ? Colors.red : Colors.orange);
            final badgeTextColor = canTakeOrders ? Colors.black : Colors.white;
            final badgeLabel = canTakeOrders
                ? 'BISA NARIK'
                : (approvalStatus == 'rejected' ? 'DITOLAK' : 'MENUNGGU');
            final createdAt = DateTime.tryParse(data['createdAt']?.toString() ?? '');
            final memberLabel = createdAt != null
                ? '${_shortMonth(createdAt.month)} ${createdAt.year}'
                : '-';

            return Column(
              children: [
                // Header
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
                  child: Row(
                    children: [
                      InkWell(
                        onTap: widget.onBack,
                        borderRadius: BorderRadius.circular(20),
                        child: Container(
                          width: 40,
                          height: 40,
                          alignment: Alignment.center,
                          child: Icon(Icons.arrow_back, color: textColor),
                        ),
                      ),
                      Expanded(
                        child: Text(
                          'Profil Driver',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: textColor,
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      const SizedBox(width: 40),
                    ],
                  ),
                ),

                // Body
                Expanded(
                  child: SingleChildScrollView(
                    physics: const BouncingScrollPhysics(),
                    padding: const EdgeInsets.only(bottom: 120),
                    child: Column(
                      children: [
                        // Profile Hero
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
                          child: Column(
                            children: [
                              Stack(
                                children: [
                                  Container(
                                    padding: const EdgeInsets.all(4),
                                    decoration: BoxDecoration(
                                      color: kPrimary.withValues(alpha: 0.2),
                                      shape: BoxShape.circle,
                                    ),
                                    child: Container(
                                      width: 112,
                                      height: 112,
                                      decoration: BoxDecoration(
                                        shape: BoxShape.circle,
                                        color: kPrimary.withValues(alpha: 0.15),
                                        border: Border.all(
                                          color: isDark
                                              ? const Color(0xFF1D2210)
                                              : Colors.white,
                                          width: 4,
                                        ),
                                      ),
                                      child: const Center(
                                        child: Icon(
                                          Icons.person_rounded,
                                          size: 58,
                                          color: kPrimary,
                                        ),
                                      ),
                                    ),
                                  ),
                                  Positioned(
                                    bottom: 4,
                                    right: 4,
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 8, vertical: 2),
                                      decoration: BoxDecoration(
                                        color: badgeColor,
                                        borderRadius: BorderRadius.circular(12),
                                        border: Border.all(
                                          color: isDark
                                              ? const Color(0xFF1D2210)
                                              : Colors.white,
                                          width: 2,
                                        ),
                                      ),
                                      child: Text(
                                        badgeLabel,
                                        style: TextStyle(
                                          color: badgeTextColor,
                                          fontSize: 9.5,
                                          fontWeight: FontWeight.bold,
                                          letterSpacing: 0.7,
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 16),
                              Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Flexible(
                                    child: Text(
                                      name,
                                      style: TextStyle(
                                        color: textColor,
                                        fontSize: 22,
                                        fontWeight: FontWeight.bold,
                                        letterSpacing: -0.5,
                                      ),
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  if (isVerified) ...[
                                    const SizedBox(width: 8),
                                    const Icon(Icons.verified,
                                        color: Colors.blue, size: 20),
                                  ],
                                ],
                              ),
                              const SizedBox(height: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 12, vertical: 4),
                                decoration: BoxDecoration(
                                  color: kPrimary.withValues(alpha: 0.18),
                                  borderRadius: BorderRadius.circular(16),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(Icons.school,
                                        color: isDark
                                            ? kPrimary
                                            : const Color(0xFF3F6212),
                                        size: 14),
                                    const SizedBox(width: 6),
                                    Text(
                                      'STUDENT DRIVER',
                                      style: TextStyle(
                                        color: isDark
                                            ? kPrimary
                                            : const Color(0xFF3F6212),
                                        fontSize: 11,
                                        fontWeight: FontWeight.bold,
                                        letterSpacing: 1,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 12),
                              Text(
                                'NIM: $nim · $faculty',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  color: textMutedColor,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                'Motor: $vehicleBrand${vehicleYear != '-' ? ' ($vehicleYear)' : ''} · $vehiclePlate',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  color: textMutedColor,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        ),

                        // Stats Sub-section
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 24),
                          child: Row(
                            children: [
                              Expanded(
                                child: _buildStatCard(
                                  title: 'Trips',
                                  value: '$totalTrips',
                                  isDark: isDark,
                                  textColor: textColor,
                                  textMutedColor: textMutedColor,
                                  cardBg: cardBg,
                                  borderColor: borderColor,
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: _buildStatCard(
                                  title: 'Rating',
                                  value: rating > 0 ? rating.toStringAsFixed(1) : '-',
                                  icon: Icons.star,
                                  iconColor: Colors.orange,
                                  isDark: isDark,
                                  textColor: textColor,
                                  textMutedColor: textMutedColor,
                                  cardBg: cardBg,
                                  borderColor: borderColor,
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: _buildStatCard(
                                  title: 'Member',
                                  value: memberLabel,
                                  isDark: isDark,
                                  textColor: textColor,
                                  textMutedColor: textMutedColor,
                                  cardBg: cardBg,
                                  borderColor: borderColor,
                                ),
                              ),
                            ],
                          ),
                        ),

                        const SizedBox(height: 20),

                        // Switch Mode Pelanggan (Fitur Khas Driver Mahasiswa)
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 24),
                          child: InkWell(
                            onTap: _switchToPassengerMode,
                            borderRadius: BorderRadius.circular(18),
                            child: Container(
                              padding: const EdgeInsets.all(16),
                              decoration: BoxDecoration(
                                color: const Color(0xFF1A1A1A),
                                borderRadius: BorderRadius.circular(18),
                                border: Border.all(
                                  color: kPrimary.withValues(alpha: 0.45),
                                ),
                              ),
                              child: Row(
                                children: [
                                  Container(
                                    width: 44,
                                    height: 44,
                                    decoration: BoxDecoration(
                                      color: kPrimary.withValues(alpha: 0.16),
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                    child: const Icon(
                                      Icons.swap_horiz_rounded,
                                      color: kPrimary,
                                      size: 24,
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  const Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          'Pindah ke Mode Pelanggan',
                                          style: TextStyle(
                                            color: Colors.white,
                                            fontSize: 14,
                                            fontWeight: FontWeight.bold,
                                          ),
                                        ),
                                        SizedBox(height: 2),
                                        Text(
                                          'Pesan ojek, GasMakan, atau GasTitip sebagai Mahasiswa',
                                          style: TextStyle(
                                            color: Color(0xFF94A3B8),
                                            fontSize: 11.5,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 6,
                                    ),
                                    decoration: BoxDecoration(
                                      color: kPrimary,
                                      borderRadius: BorderRadius.circular(99),
                                    ),
                                    child: const Text(
                                      'Pindah',
                                      style: TextStyle(
                                        color: Colors.black,
                                        fontSize: 11,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),

                        const SizedBox(height: 24),

                        // Menu List
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 24),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Padding(
                                padding: const EdgeInsets.only(left: 4, bottom: 12),
                                child: Text(
                                  'MENU UTAMA',
                                  style: TextStyle(
                                    color: textMutedColor,
                                    fontSize: 11,
                                    fontWeight: FontWeight.bold,
                                    letterSpacing: 1.5,
                                  ),
                                ),
                              ),
                              _buildMenuItem(
                                icon: Icons.calendar_month_outlined,
                                title: 'Kelola Jadwal Kuliah (One-Way)',
                                subtitle:
                                    'Atur jadwal Senin–Jumat untuk rekomendasi jam narik',
                                isDark: isDark,
                                textColor: textColor,
                                textMutedColor: textMutedColor,
                                onTap: () {
                                  Navigator.push(
                                    context,
                                    MaterialPageRoute(
                                      builder: (_) =>
                                          const JadwalKuliahScreen(),
                                    ),
                                  );
                                },
                              ),
                              _buildMenuItem(
                                icon: Icons.two_wheeler_outlined,
                                title: 'Edit Profil & Data Motor',
                                subtitle:
                                    '$vehicleBrand${vehicleYear != '-' ? ' ($vehicleYear)' : ''} · $vehiclePlate',
                                isDark: isDark,
                                textColor: textColor,
                                textMutedColor: textMutedColor,
                                onTap: () => _showEditVehicleModal(
                                  context,
                                  currentName: name,
                                  currentPhone: phone,
                                  currentPlate: vehiclePlate,
                                  currentBrand: vehicleBrand,
                                  currentYear: vehicleYear,
                                  cardBg: cardBg,
                                ),
                              ),
                              _buildMenuItem(
                                icon: Icons.notifications_none_outlined,
                                title: 'Notifikasi & Pesan',
                                isDark: isDark,
                                textColor: textColor,
                                textMutedColor: textMutedColor,
                                onTap: () {
                                  Navigator.push(
                                    context,
                                    MaterialPageRoute(
                                      builder: (context) => const NotificationsScreen(),
                                    ),
                                  );
                                },
                              ),
                              _buildMenuItem(
                                icon: Icons.account_balance_wallet_outlined,
                                title: 'Dompet & Tarik Tunai (Komisi 10%)',
                                subtitle: 'Pendapatan bersih 90% khusus Driver Mahasiswa',
                                isDark: isDark,
                                textColor: textColor,
                                textMutedColor: textMutedColor,
                                onTap: () {
                                  Navigator.push(
                                    context,
                                    MaterialPageRoute(
                                      builder: (context) =>
                                          WalletScreen(onBack: () => Navigator.pop(context)),
                                    ),
                                  );
                                },
                              ),
                              _buildMenuItem(
                                icon: isDark
                                    ? Icons.light_mode_outlined
                                    : Icons.dark_mode_outlined,
                                title: 'Mode Tampilan',
                                subtitle: isDark
                                    ? 'Tema Gelap Aktif · Ketuk untuk Terang'
                                    : 'Tema Terang Aktif · Ketuk untuk Gelap',
                                isDark: isDark,
                                textColor: textColor,
                                textMutedColor: textMutedColor,
                                onTap: () {
                                  themeNotifier.value = isDark
                                      ? ThemeMode.light
                                      : ThemeMode.dark;
                                },
                              ),
                            ],
                          ),
                        ),

                        // Logout Button
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
                          child: InkWell(
                            onTap: () async {
                              final currentUid =
                                  FirebaseAuth.instance.currentUser?.uid;
                              if (currentUid != null) {
                                try {
                                  await FirebaseFirestore.instance
                                      .collection('users')
                                      .doc(currentUid)
                                      .set({
                                        'isOnline': false,
                                        'updatedAt':
                                            DateTime.now().toIso8601String(),
                                      }, SetOptions(merge: true));
                                } catch (_) {}
                              }
                              await AuthService().logout();
                              if (!context.mounted) return;
                              Navigator.pushAndRemoveUntil(
                                context,
                                MaterialPageRoute(
                                  builder: (context) => const LoginScreen(),
                                ),
                                (route) => false,
                              );
                            },
                            borderRadius: BorderRadius.circular(16),
                            child: Container(
                              padding: const EdgeInsets.symmetric(vertical: 16),
                              decoration: BoxDecoration(
                                border: Border.all(
                                  color: Colors.red.withValues(alpha: 0.3),
                                  width: 2,
                                ),
                                borderRadius: BorderRadius.circular(16),
                                color: isDark
                                    ? Colors.red.withValues(alpha: 0.05)
                                    : Colors.red.shade50,
                              ),
                              alignment: Alignment.center,
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Icon(Icons.logout, color: Colors.red[500]),
                                  const SizedBox(width: 8),
                                  Text(
                                    'Keluar Sesi',
                                    style: TextStyle(
                                      color: Colors.red[500],
                                      fontWeight: FontWeight.bold,
                                      fontSize: 16,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  String _shortMonth(int month) {
    const names = [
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
    if (month < 1 || month > 12) return '';
    return names[month];
  }

  Widget _buildStatCard({
    required String title,
    required String value,
    IconData? icon,
    Color? iconColor,
    required bool isDark,
    required Color textColor,
    required Color textMutedColor,
    required Color cardBg,
    required Color borderColor,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 8),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: borderColor),
      ),
      child: Column(
        children: [
          Text(
            title.toUpperCase(),
            style: TextStyle(
              color: textMutedColor,
              fontSize: 10,
              fontWeight: FontWeight.bold,
              letterSpacing: 1,
            ),
          ),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Flexible(
                child: Text(
                  value,
                  style: TextStyle(
                    color: textColor,
                    fontSize: 15,
                    fontWeight: FontWeight.bold,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (icon != null) ...[
                const SizedBox(width: 4),
                Icon(icon, color: iconColor, size: 16),
              ],
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildMenuItem({
    required IconData icon,
    required String title,
    String? subtitle,
    required bool isDark,
    required Color textColor,
    required Color textMutedColor,
    VoidCallback? onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 16),
        child: Row(
          children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: kPrimary.withValues(alpha: 0.15),
                shape: BoxShape.circle,
              ),
              alignment: Alignment.center,
              child: Icon(
                icon,
                color: isDark ? const Color(0xFFE2E8F0) : const Color(0xFF334155),
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      color: textColor,
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (subtitle != null) ...[
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: TextStyle(
                        color: textMutedColor,
                        fontSize: 11,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            Icon(Icons.chevron_right, color: textMutedColor),
          ],
        ),
      ),
    );
  }
}
