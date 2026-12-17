import 'dart:typed_data';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import '../../../models/user_model.dart';
import '../../../services/admin_service.dart';
import '../../../services/zone_service.dart';
import '../../../widgets/app_popup_dialog.dart';
import '../admin_theme.dart';

const Color kPrimary = AdminTheme.primary;
const Color kBgDark = AdminTheme.bgDark;
const Color kBgLight = AdminTheme.bgLight;

class DriverVerificationScreen extends StatefulWidget {
  final int initialTab; // 0: Driver Mahasiswa, 1: Driver Umum
  final String initialFilter; // 'all' | 'pending' | 'approved' | 'rejected'

  const DriverVerificationScreen({
    super.key,
    this.initialTab = 0,
    this.initialFilter = 'all',
  });

  @override
  State<DriverVerificationScreen> createState() =>
      _DriverVerificationScreenState();
}

class _DriverVerificationScreenState extends State<DriverVerificationScreen>
    with SingleTickerProviderStateMixin {
  final AdminService _adminService = AdminService();
  late final Stream<List<UserModel>> _driversStream;
  late TabController _tabController;
  String _searchQuery = '';
  late String _statusFilter;
  final Set<String> _busyUids = {};

  @override
  void initState() {
    super.initState();
    _driversStream = _adminService.getDriversStream().asBroadcastStream();
    _statusFilter = widget.initialFilter;
    _tabController = TabController(
      length: 2,
      vsync: this,
      initialIndex: widget.initialTab.clamp(0, 1),
    );
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  String _formatDate(DateTime dt) {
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
    final h = dt.hour.toString().padLeft(2, '0');
    final m = dt.minute.toString().padLeft(2, '0');
    return '${dt.day} ${months[dt.month]} ${dt.year}, $h:$m';
  }

  Future<void> _updateDriverStatus(
    UserModel driver,
    String newStatus, {
    String? note,
  }) async {
    if (_busyUids.contains(driver.uid)) return;
    setState(() => _busyUids.add(driver.uid));
    try {
      final adminEmail = FirebaseAuth.instance.currentUser?.email ?? 'Admin';
      await _adminService.updateDriverApprovalStatus(
        uid: driver.uid,
        status: newStatus,
        note: note,
        adminName: adminEmail,
      );
      if (!mounted) return;
      final title = switch (newStatus) {
        'approved' => 'Driver Disetujui',
        'rejected' => 'Pendaftaran Ditolak',
        _ => 'Status Verifikasi Diperbarui',
      };
      final label = switch (newStatus) {
        'approved' =>
          '${driver.name} kini disetujui dan SUDAH BISA NARIK / mengambil tumpangan.',
        'rejected' =>
          'Pendaftaran ${driver.name} ditolak (belum bisa mengambil tumpangan).',
        _ =>
          'Status ${driver.name} diubah menjadi Menunggu Persetujuan (belum bisa narik).',
      };
      final color = switch (newStatus) {
        'approved' => AdminTheme.primaryDeep,
        'rejected' => Colors.red.shade700,
        _ => Colors.orange.shade800,
      };
      await AppPopupDialog.showStatusUpdate(
        context,
        badgeText: 'VERIFIKASI DRIVER',
        title: title,
        message: label,
        icon: newStatus == 'approved'
            ? Icons.verified_rounded
            : (newStatus == 'rejected'
                ? Icons.block_rounded
                : Icons.hourglass_top_rounded),
        accentColor: color,
        buttonText: 'Oke',
      );
    } catch (e) {
      if (mounted) {
        await AppPopupDialog.showError(
          context,
          title: 'Gagal Memperbarui Status',
          message: 'Tidak dapat memperbarui status verifikasi driver: $e',
        );
      }
    } finally {
      if (mounted) setState(() => _busyUids.remove(driver.uid));
    }
  }

  void _showInspectionModal(UserModel driver) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = AdminTheme.card(isDark);
    final textPrimary = AdminTheme.textPrimary(isDark);
    final textSec = AdminTheme.textSecondary(isDark);
    final borderColor = AdminTheme.border(isDark);
    final bool isMahasiswa = driver.role == 'driver_kampus';
    final String docType = isMahasiswa ? 'ktm' : 'ktp';

    String selectedStatus = driver.verificationStatus;
    final noteCtrl = TextEditingController(text: driver.verificationNote ?? '');
    bool saving = false;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (modalCtx, setModalState) {
            return Padding(
              padding: EdgeInsets.only(
                bottom: MediaQuery.of(modalCtx).viewInsets.bottom,
              ),
              child: Container(
                height: MediaQuery.of(context).size.height * 0.9,
                decoration: BoxDecoration(
                  color: cardBg,
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(24),
                  ),
                ),
                child: Column(
                  children: [
                    // Drag handle
                    Container(
                      margin: const EdgeInsets.symmetric(vertical: 12),
                      width: 48,
                      height: 5,
                      decoration: BoxDecoration(
                        color: Colors.grey.withValues(alpha: 0.35),
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),

                    // Header
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 4, 12, 10),
                      child: Row(
                        children: [
                          CircleAvatar(
                            radius: 22,
                            backgroundColor: AdminTheme.heroDark,
                            child: Text(
                              driver.name.isNotEmpty
                                  ? driver.name[0].toUpperCase()
                                  : 'D',
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                color: AdminTheme.primary,
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  driver.name,
                                  style: TextStyle(
                                    color: textPrimary,
                                    fontSize: 17,
                                    fontWeight: FontWeight.bold,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  isMahasiswa
                                      ? 'Driver Mahasiswa · NIM ${driver.nim ?? '-'}'
                                      : 'Driver Umum · NIK ${driver.nik ?? '-'}',
                                  style: TextStyle(color: textSec, fontSize: 12),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ],
                            ),
                          ),
                          _buildStatusChip(driver.verificationStatus, isDark),
                          IconButton(
                            icon: Icon(Icons.close_rounded, color: textSec),
                            onPressed: () => Navigator.pop(ctx),
                          ),
                        ],
                      ),
                    ),

                    Divider(height: 1, color: borderColor),

                    // Scrollable Body
                    Expanded(
                      child: ListView(
                        padding: const EdgeInsets.all(20),
                        children: [
                          // 1. Data Pendaftar & Kendaraan
                          Container(
                            padding: const EdgeInsets.all(16),
                            decoration: BoxDecoration(
                              color: isDark
                                  ? const Color(0xFF0F172A)
                                  : const Color(0xFFF8FAFC),
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(color: borderColor),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Data Pendaftaran & Motor',
                                  style: TextStyle(
                                    color: textPrimary,
                                    fontSize: 14,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                const SizedBox(height: 10),
                                _buildInfoRow(
                                  Icons.email_outlined,
                                  'Email',
                                  driver.email,
                                  textPrimary,
                                ),
                                const SizedBox(height: 6),
                                _buildInfoRow(
                                  Icons.phone_outlined,
                                  'No. HP',
                                  driver.phone ?? '-',
                                  textPrimary,
                                ),
                                if (isMahasiswa) ...[
                                  const SizedBox(height: 6),
                                  _buildInfoRow(
                                    Icons.school_outlined,
                                    'Fakultas',
                                    '${facultyDisplayName(driver.facultas)}${driver.jurusan != null && driver.jurusan!.isNotEmpty ? ' (${driver.jurusan})' : ''}',
                                    textPrimary,
                                  ),
                                ],
                                const SizedBox(height: 6),
                                _buildInfoRow(
                                  Icons.two_wheeler_outlined,
                                  'Motor',
                                  '${driver.vehicleBrand ?? '-'}${driver.vehicleYear != null ? ' (${driver.vehicleYear})' : ''}',
                                  textPrimary,
                                ),
                                const SizedBox(height: 6),
                                _buildInfoRow(
                                  Icons.confirmation_number_outlined,
                                  'Plat BK',
                                  driver.vehiclePlate ?? '-',
                                  textPrimary,
                                ),
                                const SizedBox(height: 6),
                                _buildInfoRow(
                                  Icons.calendar_today_outlined,
                                  'Daftar',
                                  _formatDate(driver.createdAt),
                                  textPrimary,
                                ),
                              ],
                            ),
                          ),

                          const SizedBox(height: 18),

                          // 2. Foto Identitas (KTM / KTP)
                          _buildDocumentCard(
                            title: isMahasiswa
                                ? 'Kartu Tanda Mahasiswa (KTM)'
                                : 'Kartu Tanda Penduduk (KTP)',
                            subtitle: isMahasiswa
                                ? 'NIM: ${driver.nim ?? '-'} • ${facultyDisplayName(driver.facultas)}'
                                : 'NIK: ${driver.nik ?? '-'}',
                            icon: isMahasiswa
                                ? Icons.school_rounded
                                : Icons.credit_card_rounded,
                            isDark: isDark,
                            textPrimary: textPrimary,
                            borderColor: borderColor,
                            child: _buildIdentityPhoto(driver, docType),
                          ),

                          const SizedBox(height: 16),

                          // 3. Foto BK / Plat Motor
                          _buildDocumentCard(
                            title: 'Foto BK / Plat Motor',
                            subtitle:
                                '${driver.vehicleBrand ?? '-'}${driver.vehicleYear != null ? ' (${driver.vehicleYear})' : ''} • ${driver.vehiclePlate ?? '-'}',
                            icon: Icons.two_wheeler_rounded,
                            isDark: isDark,
                            textPrimary: textPrimary,
                            borderColor: borderColor,
                            child: _buildVehiclePlatePhoto(driver),
                          ),

                          const SizedBox(height: 20),

                          // 4. Ubah Status Izin Narik Driver
                          Text(
                            'Ubah Status Izin Narik Driver',
                            style: TextStyle(
                              color: textPrimary,
                              fontSize: 15,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Pilih status persetujuan di bawah. Begitu diubah menjadi "Bisa Narik", driver dapat langsung online dan mengambil tumpangan.',
                            style: TextStyle(
                              color: textSec,
                              fontSize: 12,
                              height: 1.4,
                            ),
                          ),
                          const SizedBox(height: 12),

                          _buildStatusOptionTile(
                            value: 'approved',
                            selectedValue: selectedStatus,
                            title: 'Disetujui — Bisa Narik / Ambil Tumpangan',
                            subtitle:
                                'Driver dapat mengaktifkan Mode Siap Narik dan menerima orderan.',
                            icon: Icons.verified_rounded,
                            accentColor: Colors.green,
                            isDark: isDark,
                            textPrimary: textPrimary,
                            textSec: textSec,
                            onTap: () =>
                                setModalState(() => selectedStatus = 'approved'),
                          ),
                          const SizedBox(height: 8),
                          _buildStatusOptionTile(
                            value: 'pending',
                            selectedValue: selectedStatus,
                            title: 'Menunggu Persetujuan — Belum Bisa Narik',
                            subtitle:
                                'Driver tetap bisa masuk ke akun, namun belum bisa online atau ambil tumpangan.',
                            icon: Icons.hourglass_top_rounded,
                            accentColor: Colors.orange,
                            isDark: isDark,
                            textPrimary: textPrimary,
                            textSec: textSec,
                            onTap: () =>
                                setModalState(() => selectedStatus = 'pending'),
                          ),
                          const SizedBox(height: 8),
                          _buildStatusOptionTile(
                            value: 'rejected',
                            selectedValue: selectedStatus,
                            title: 'Tolak Pendaftaran — Tidak Bisa Narik',
                            subtitle:
                                'Pendaftaran ditolak; driver tidak dapat narik hingga disetujui ulang.',
                            icon: Icons.cancel_rounded,
                            accentColor: Colors.red,
                            isDark: isDark,
                            textPrimary: textPrimary,
                            textSec: textSec,
                            onTap: () =>
                                setModalState(() => selectedStatus = 'rejected'),
                          ),

                          const SizedBox(height: 14),
                          TextField(
                            controller: noteCtrl,
                            maxLines: 2,
                            style: TextStyle(color: textPrimary, fontSize: 13),
                            decoration: InputDecoration(
                              labelText: 'Catatan Admin (Opsional)',
                              hintText:
                                  'Contoh: Berkas KTM & plat BK valid, selamat bertugas / Foto BK kurang jelas',
                              hintStyle: TextStyle(
                                color: textSec.withValues(alpha: 0.7),
                                fontSize: 12,
                              ),
                              filled: true,
                              fillColor: isDark
                                  ? const Color(0xFF0F172A)
                                  : const Color(0xFFF8FAFC),
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(12),
                                borderSide: BorderSide(color: borderColor),
                              ),
                              enabledBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(12),
                                borderSide: BorderSide(color: borderColor),
                              ),
                            ),
                          ),
                          const SizedBox(height: 20),
                        ],
                      ),
                    ),

                    // Sticky Bottom Button
                    Container(
                      padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
                      decoration: BoxDecoration(
                        color: cardBg,
                        border: Border(top: BorderSide(color: borderColor)),
                      ),
                      child: SafeArea(
                        top: false,
                        child: SizedBox(
                          width: double.infinity,
                          child: ElevatedButton.icon(
                            onPressed: saving
                                ? null
                                : () async {
                                    setModalState(() => saving = true);
                                    final note = noteCtrl.text.trim();
                                    Navigator.pop(ctx);
                                    await _updateDriverStatus(
                                      driver,
                                      selectedStatus,
                                      note: note,
                                    );
                                  },
                            style: ElevatedButton.styleFrom(
                              backgroundColor: selectedStatus == 'approved'
                                  ? kPrimary
                                  : (selectedStatus == 'rejected'
                                      ? Colors.red
                                      : AdminTheme.heroDark),
                              foregroundColor: selectedStatus == 'approved'
                                  ? AdminTheme.onPrimary
                                  : Colors.white,
                              elevation: 0,
                              padding: const EdgeInsets.symmetric(vertical: 15),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                            ),
                            icon: Icon(
                              selectedStatus == 'approved'
                                  ? Icons.check_circle_rounded
                                  : (selectedStatus == 'rejected'
                                      ? Icons.block_rounded
                                      : Icons.hourglass_top_rounded),
                              size: 20,
                            ),
                            label: Text(
                              selectedStatus == 'approved'
                                  ? 'Simpan: Setujui & Izinkan Narik'
                                  : (selectedStatus == 'rejected'
                                      ? 'Simpan: Tolak Pendaftaran'
                                      : 'Simpan: Tahan (Belum Bisa Narik)'),
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 14,
                              ),
                            ),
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
    ).whenComplete(noteCtrl.dispose);
  }

  Widget _buildStatusOptionTile({
    required String value,
    required String selectedValue,
    required String title,
    required String subtitle,
    required IconData icon,
    required Color accentColor,
    required bool isDark,
    required Color textPrimary,
    required Color textSec,
    required VoidCallback onTap,
  }) {
    final isSelected = value == selectedValue;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.all(13),
        decoration: BoxDecoration(
          color: isSelected
              ? accentColor.withValues(alpha: isDark ? 0.16 : 0.09)
              : (isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC)),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: isSelected ? accentColor : AdminTheme.border(isDark),
            width: isSelected ? 1.8 : 1,
          ),
        ),
        child: Row(
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: accentColor.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(icon, color: accentColor, size: 20),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      color: textPrimary,
                      fontSize: 13,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: TextStyle(color: textSec, fontSize: 11, height: 1.35),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Icon(
              isSelected
                  ? Icons.radio_button_checked_rounded
                  : Icons.radio_button_off_rounded,
              color: isSelected ? accentColor : Colors.grey,
              size: 20,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDocumentCard({
    required String title,
    required String subtitle,
    required IconData icon,
    required bool isDark,
    required Color textPrimary,
    required Color borderColor,
    required Widget child,
  }) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: borderColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 18, color: AdminTheme.accentText(isDark)),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(
                    color: textPrimary,
                    fontWeight: FontWeight.bold,
                    fontSize: 14,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(subtitle, style: const TextStyle(color: Colors.grey, fontSize: 11)),
          const SizedBox(height: 12),
          child,
        ],
      ),
    );
  }

  Widget _buildIdentityPhoto(UserModel driver, String docType) {
    return FutureBuilder<Uint8List?>(
      future: _adminService.getUserDocumentBase64(driver.uid, docType),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.done &&
            snapshot.data != null) {
          return ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: AspectRatio(
              aspectRatio: 16 / 10,
              child: Image.memory(snapshot.data!, fit: BoxFit.cover),
            ),
          );
        }

        final fallbackUrl = docType == 'ktp' ? driver.ktpUrl : driver.ktmUrl;
        if (fallbackUrl != null && fallbackUrl.trim().isNotEmpty) {
          return ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: AspectRatio(
              aspectRatio: 16 / 10,
              child: Image.network(
                fallbackUrl,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) =>
                    _buildPlaceholderPhoto('Gagal memuat foto identitas'),
              ),
            ),
          );
        }

        if (snapshot.connectionState == ConnectionState.waiting) {
          return const SizedBox(
            height: 140,
            child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
          );
        }

        return _buildPlaceholderPhoto(
          'Foto ${docType.toUpperCase()} belum diunggah',
        );
      },
    );
  }

  Widget _buildVehiclePlatePhoto(UserModel driver) {
    final hasUrl = driver.vehiclePlatePhotoUrl != null &&
        driver.vehiclePlatePhotoUrl!.trim().isNotEmpty;
    if (hasUrl) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: AspectRatio(
          aspectRatio: 16 / 9,
          child: Image.network(
            driver.vehiclePlatePhotoUrl!,
            fit: BoxFit.cover,
            errorBuilder: (_, _, _) =>
                _buildPlaceholderPhoto('Gagal memuat foto BK motor'),
          ),
        ),
      );
    }

    return FutureBuilder<Uint8List?>(
      future: _adminService.getUserDocumentBase64(driver.uid, 'vehicle_plate'),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const SizedBox(
            height: 140,
            child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
          );
        }
        if (snapshot.hasData && snapshot.data != null) {
          return ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: AspectRatio(
              aspectRatio: 16 / 9,
              child: Image.memory(snapshot.data!, fit: BoxFit.cover),
            ),
          );
        }
        return _buildPlaceholderPhoto('Foto BK / plat motor belum diunggah');
      },
    );
  }

  Widget _buildPlaceholderPhoto(String message) {
    return Container(
      height: 130,
      width: double.infinity,
      decoration: BoxDecoration(
        color: Colors.grey.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.grey.withValues(alpha: 0.3)),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Icon(
            Icons.document_scanner_outlined,
            size: 36,
            color: Colors.grey,
          ),
          const SizedBox(height: 8),
          Text(
            message,
            style: const TextStyle(color: Colors.grey, fontSize: 12),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = AdminTheme.bg(isDark);
    final cardBg = AdminTheme.card(isDark);
    final textPrimary = AdminTheme.textPrimary(isDark);
    final textSec = AdminTheme.textSecondary(isDark);
    final borderColor = AdminTheme.border(isDark);

    return StreamBuilder<List<UserModel>>(
      stream: _driversStream,
      builder: (context, snapshot) {
        final allDrivers = snapshot.data ?? [];
        final isLoading =
            snapshot.connectionState == ConnectionState.waiting &&
            allDrivers.isEmpty;

        final mhsDrivers =
            allDrivers.where((u) => u.role == 'driver_kampus').toList();
        final umumDrivers =
            allDrivers.where((u) => u.role == 'driver_umum').toList();

        final pendingMhs =
            mhsDrivers.where((u) => u.verificationStatus == 'pending').length;
        final pendingUmum =
            umumDrivers.where((u) => u.verificationStatus == 'pending').length;
        final totalPending = pendingMhs + pendingUmum;
        final totalApproved =
            allDrivers.where((u) => u.canTakeOrders).length;
        final totalRejected =
            allDrivers.where((u) => u.verificationStatus == 'rejected').length;

        return Scaffold(
          backgroundColor: bg,
          appBar: AppBar(
            backgroundColor: bg,
            elevation: 0,
            scrolledUnderElevation: 0,
            leading: IconButton(
              icon: Icon(Icons.arrow_back_rounded, color: textPrimary),
              onPressed: () => Navigator.pop(context),
            ),
            title: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Verifikasi & Izin Narik Driver',
                  style: TextStyle(
                    color: textPrimary,
                    fontWeight: FontWeight.bold,
                    fontSize: 17,
                  ),
                ),
                Text(
                  'Periksa berkas & aktifkan status bisa narik',
                  style: TextStyle(color: textSec, fontSize: 11),
                ),
              ],
            ),
            bottom: PreferredSize(
              preferredSize: const Size.fromHeight(52),
              child: Container(
                margin: const EdgeInsets.fromLTRB(20, 4, 20, 4),
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  color: isDark ? AdminTheme.navDark : const Color(0xFFE9ECEF),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: TabBar(
                  controller: _tabController,
                  dividerColor: Colors.transparent,
                  indicatorSize: TabBarIndicatorSize.tab,
                  indicator: BoxDecoration(
                    color: kPrimary,
                    borderRadius: BorderRadius.circular(11),
                  ),
                  labelColor: AdminTheme.onPrimary,
                  unselectedLabelColor: textSec,
                  labelStyle: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 12.5,
                  ),
                  tabs: [
                    Tab(
                      height: 36,
                      text: pendingMhs > 0
                          ? 'Driver Mhs ($pendingMhs Menunggu)'
                          : 'Driver Mhs (${mhsDrivers.length})',
                    ),
                    Tab(
                      height: 36,
                      text: pendingUmum > 0
                          ? 'Driver Umum ($pendingUmum Menunggu)'
                          : 'Driver Umum (${umumDrivers.length})',
                    ),
                  ],
                ),
              ),
            ),
          ),
          body: Column(
            children: [
              // Ringkasan status realtime
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 6),
                child: Row(
                  children: [
                    Expanded(
                      child: _buildMiniSummaryCard(
                        label: 'Menunggu',
                        count: totalPending,
                        color: Colors.orange,
                        isDark: isDark,
                        selected: _statusFilter == 'pending',
                        onTap: () => setState(() => _statusFilter = 'pending'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _buildMiniSummaryCard(
                        label: 'Bisa Narik',
                        count: totalApproved,
                        color: Colors.green,
                        isDark: isDark,
                        selected: _statusFilter == 'approved',
                        onTap: () => setState(() => _statusFilter = 'approved'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _buildMiniSummaryCard(
                        label: 'Ditolak',
                        count: totalRejected,
                        color: Colors.red,
                        isDark: isDark,
                        selected: _statusFilter == 'rejected',
                        onTap: () => setState(() => _statusFilter = 'rejected'),
                      ),
                    ),
                  ],
                ),
              ),

              // Search Bar
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 6, 20, 6),
                child: Container(
                  height: 46,
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  decoration: BoxDecoration(
                    color: cardBg,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: borderColor),
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.search_rounded,
                        color: Colors.grey,
                        size: 20,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          style: TextStyle(color: textPrimary, fontSize: 13.5),
                          decoration: const InputDecoration(
                            hintText: 'Cari nama, NIM/NIK, motor, atau plat BK...',
                            hintStyle: TextStyle(
                              color: Colors.grey,
                              fontSize: 12.5,
                            ),
                            border: InputBorder.none,
                          ),
                          onChanged: (val) =>
                              setState(() => _searchQuery = val.toLowerCase()),
                        ),
                      ),
                    ],
                  ),
                ),
              ),

              // Filter Chips
              SizedBox(
                height: 42,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
                  children: [
                    _buildFilterChip('all', 'Semua (${allDrivers.length})', isDark),
                    const SizedBox(width: 8),
                    _buildFilterChip('pending', 'Belum Bisa Narik', isDark),
                    const SizedBox(width: 8),
                    _buildFilterChip('approved', 'Sudah Bisa Narik', isDark),
                    const SizedBox(width: 8),
                    _buildFilterChip('rejected', 'Ditolak', isDark),
                  ],
                ),
              ),

              // Tab Views
              Expanded(
                child: isLoading
                    ? const Center(child: CircularProgressIndicator())
                    : TabBarView(
                        controller: _tabController,
                        children: [
                          _buildDriverList(
                            mhsDrivers,
                            isMahasiswa: true,
                            isDark: isDark,
                            cardBg: cardBg,
                            borderColor: borderColor,
                            textPrimary: textPrimary,
                            textSec: textSec,
                          ),
                          _buildDriverList(
                            umumDrivers,
                            isMahasiswa: false,
                            isDark: isDark,
                            cardBg: cardBg,
                            borderColor: borderColor,
                            textPrimary: textPrimary,
                            textSec: textSec,
                          ),
                        ],
                      ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildMiniSummaryCard({
    required String label,
    required int count,
    required Color color,
    required bool isDark,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
        decoration: BoxDecoration(
          color: selected
              ? color.withValues(alpha: isDark ? 0.22 : 0.14)
              : AdminTheme.card(isDark),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: selected ? color : AdminTheme.border(isDark),
            width: selected ? 1.5 : 1,
          ),
        ),
        child: Column(
          children: [
            Text(
              '$count',
              style: TextStyle(
                color: color,
                fontSize: 18,
                fontWeight: FontWeight.w900,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              label,
              style: TextStyle(
                color: AdminTheme.textSecondary(isDark),
                fontSize: 10.5,
                fontWeight: FontWeight.w600,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFilterChip(String value, String label, bool isDark) {
    final selected = _statusFilter == value;
    return ChoiceChip(
      label: Text(
        label,
        style: TextStyle(
          color: selected
              ? AdminTheme.onPrimary
              : AdminTheme.textSecondary(isDark),
          fontSize: 11.5,
          fontWeight: FontWeight.bold,
        ),
      ),
      selected: selected,
      onSelected: (_) => setState(() => _statusFilter = value),
      selectedColor: kPrimary,
      backgroundColor: AdminTheme.card(isDark),
      side: BorderSide(
        color: selected ? kPrimary : AdminTheme.border(isDark),
      ),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(99)),
      showCheckmark: false,
      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
      visualDensity: VisualDensity.compact,
    );
  }

  Widget _buildDriverList(
    List<UserModel> drivers, {
    required bool isMahasiswa,
    required bool isDark,
    required Color cardBg,
    required Color borderColor,
    required Color textPrimary,
    required Color textSec,
  }) {
    final filtered = drivers.where((u) {
      if (_statusFilter != 'all' && u.verificationStatus != _statusFilter) {
        return false;
      }
      if (_searchQuery.isEmpty) return true;
      return u.name.toLowerCase().contains(_searchQuery) ||
          (u.nim ?? '').toLowerCase().contains(_searchQuery) ||
          (u.nik ?? '').toLowerCase().contains(_searchQuery) ||
          (u.vehiclePlate ?? '').toLowerCase().contains(_searchQuery) ||
          (u.vehicleBrand ?? '').toLowerCase().contains(_searchQuery) ||
          u.email.toLowerCase().contains(_searchQuery);
    }).toList();

    // Urutkan: Menunggu (pending) paling atas, lalu Ditolak, lalu Sudah Disetujui (terbaru dulu)
    int rank(UserModel u) => switch (u.verificationStatus) {
          'pending' => 0,
          'rejected' => 1,
          _ => 2,
        };
    filtered.sort((a, b) {
      final r = rank(a).compareTo(rank(b));
      if (r != 0) return r;
      return b.createdAt.compareTo(a.createdAt);
    });

    if (filtered.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                Icons.assignment_turned_in_outlined,
                size: 60,
                color: Colors.grey.withValues(alpha: 0.45),
              ),
              const SizedBox(height: 12),
              Text(
                _statusFilter == 'pending'
                    ? 'Tidak ada pendaftar driver yang menunggu persetujuan'
                    : 'Tidak ada data driver pada filter ini',
                textAlign: TextAlign.center,
                style: TextStyle(color: textSec, fontSize: 13.5),
              ),
            ],
          ),
        ),
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(20, 10, 20, 32),
      itemCount: filtered.length,
      itemBuilder: (context, index) {
        final driver = filtered[index];
        final isPending = driver.verificationStatus == 'pending';
        final isApproved = driver.canTakeOrders;
        final isBusy = _busyUids.contains(driver.uid);

        final borderTint = isPending
            ? Colors.orange.withValues(alpha: 0.55)
            : (isApproved
                ? Colors.green.withValues(alpha: 0.35)
                : Colors.red.withValues(alpha: 0.45));

        return Container(
          margin: const EdgeInsets.only(bottom: 14),
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: cardBg,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: borderTint, width: isPending ? 1.4 : 1),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Card Header
              Row(
                children: [
                  CircleAvatar(
                    radius: 21,
                    backgroundColor: isPending
                        ? Colors.orange.withValues(alpha: 0.16)
                        : (isApproved
                            ? AdminTheme.heroDark
                            : Colors.red.withValues(alpha: 0.14)),
                    child: Text(
                      driver.name.isNotEmpty
                          ? driver.name[0].toUpperCase()
                          : 'D',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        color: isPending
                            ? Colors.orange.shade800
                            : (isApproved ? kPrimary : Colors.red),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          driver.name,
                          style: TextStyle(
                            color: textPrimary,
                            fontWeight: FontWeight.bold,
                            fontSize: 15,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Daftar: ${_formatDate(driver.createdAt)}',
                          style: TextStyle(color: textSec, fontSize: 11),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  _buildStatusChip(driver.verificationStatus, isDark),
                ],
              ),

              const SizedBox(height: 12),
              Divider(height: 1, color: borderColor),
              const SizedBox(height: 10),

              // Detail rows
              _buildInfoRow(
                Icons.badge_outlined,
                isMahasiswa ? 'NIM' : 'NIK',
                isMahasiswa ? (driver.nim ?? '-') : (driver.nik ?? '-'),
                textPrimary,
              ),
              if (isMahasiswa) ...[
                const SizedBox(height: 5),
                _buildInfoRow(
                  Icons.school_outlined,
                  'Fakultas',
                  '${facultyDisplayName(driver.facultas)}${driver.jurusan != null && driver.jurusan!.isNotEmpty ? ' • ${driver.jurusan}' : ''}',
                  textPrimary,
                ),
              ],
              const SizedBox(height: 5),
              _buildInfoRow(
                Icons.phone_outlined,
                'Telepon',
                driver.phone ?? '-',
                textPrimary,
              ),
              const SizedBox(height: 5),
              _buildInfoRow(
                Icons.two_wheeler_outlined,
                'Motor',
                '${driver.vehicleBrand ?? '-'}${driver.vehicleYear != null ? ' (${driver.vehicleYear})' : ''} • ${driver.vehiclePlate ?? '-'}',
                textPrimary,
              ),

              if (driver.verificationNote != null &&
                  driver.verificationNote!.isNotEmpty) ...[
                const SizedBox(height: 10),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 7,
                  ),
                  decoration: BoxDecoration(
                    color: isDark
                        ? Colors.white.withValues(alpha: 0.05)
                        : const Color(0xFFF1F5F9),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    'Catatan Admin: ${driver.verificationNote}',
                    style: TextStyle(color: textSec, fontSize: 11.5),
                  ),
                ),
              ],

              const SizedBox(height: 14),

              // Action Buttons
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      icon: const Icon(Icons.description_outlined, size: 16),
                      label: const Text(
                        'Periksa Berkas',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      onPressed: isBusy ? null : () => _showInspectionModal(driver),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: textPrimary,
                        side: BorderSide(color: borderColor),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(11),
                        ),
                        padding: const EdgeInsets.symmetric(vertical: 11),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  if (!isApproved) ...[
                    Expanded(
                      child: ElevatedButton.icon(
                        icon: isBusy
                            ? const SizedBox(
                                width: 14,
                                height: 14,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.black,
                                ),
                              )
                            : const Icon(Icons.check_circle_rounded, size: 16),
                        label: const Text(
                          'Bisa Narik',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        onPressed: isBusy
                            ? null
                            : () => _updateDriverStatus(driver, 'approved'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: kPrimary,
                          foregroundColor: AdminTheme.onPrimary,
                          elevation: 0,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(11),
                          ),
                          padding: const EdgeInsets.symmetric(vertical: 11),
                        ),
                      ),
                    ),
                    if (isPending) ...[
                      const SizedBox(width: 6),
                      IconButton(
                        icon: const Icon(
                          Icons.close_rounded,
                          color: Colors.red,
                        ),
                        tooltip: 'Tolak Pendaftaran',
                        onPressed: isBusy
                            ? null
                            : () => _updateDriverStatus(driver, 'rejected'),
                        style: IconButton.styleFrom(
                          backgroundColor: Colors.red.withValues(alpha: 0.1),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(11),
                          ),
                        ),
                      ),
                    ],
                  ] else ...[
                    Expanded(
                      child: OutlinedButton.icon(
                        icon: const Icon(Icons.pause_circle_outline, size: 16),
                        label: const Text(
                          'Cabut Izin Narik',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        onPressed: isBusy
                            ? null
                            : () => _updateDriverStatus(driver, 'pending'),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Colors.orange.shade800,
                          side: BorderSide(
                            color: Colors.orange.withValues(alpha: 0.6),
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(11),
                          ),
                          padding: const EdgeInsets.symmetric(vertical: 11),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildInfoRow(
    IconData icon,
    String label,
    String value,
    Color textColor,
  ) {
    return Row(
      children: [
        Icon(icon, size: 15, color: Colors.grey),
        const SizedBox(width: 8),
        Text(
          '$label: ',
          style: const TextStyle(color: Colors.grey, fontSize: 12),
        ),
        Expanded(
          child: Text(
            value,
            style: TextStyle(
              color: textColor,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }

  Widget _buildStatusChip(String status, bool isDark) {
    final Color bg;
    final Color text;
    final String label;

    switch (status) {
      case 'approved':
        bg = Colors.green.withValues(alpha: isDark ? 0.2 : 0.14);
        text = isDark ? const Color(0xFF4ADE80) : Colors.green.shade800;
        label = 'BISA NARIK';
        break;
      case 'rejected':
        bg = Colors.red.withValues(alpha: isDark ? 0.22 : 0.14);
        text = isDark ? const Color(0xFFF87171) : Colors.red.shade700;
        label = 'DITOLAK';
        break;
      default:
        bg = Colors.orange.withValues(alpha: isDark ? 0.22 : 0.15);
        text = isDark ? const Color(0xFFFBBF24) : Colors.orange.shade800;
        label = 'BELUM BISA NARIK';
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(99),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: text,
          fontSize: 9.5,
          fontWeight: FontWeight.w800,
          letterSpacing: 0.3,
        ),
      ),
    );
  }
}
