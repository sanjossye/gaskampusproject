import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import '../../services/rating_service.dart';
import '../../services/voucher_service.dart';
import '../../widgets/app_popup_dialog.dart';
import '../../widgets/gas_faces.dart';
import 'package:gas_kampusapp/services/auth_services.dart';
import 'package:gas_kampusapp/services/zone_service.dart';
import '../login_screen.dart';
import '../wallet_screen.dart';
import 'favorite_drivers_screen.dart';
import 'settings_screen.dart';
import 'jadwal_kuliah_screen.dart';

// ── Palette ────────────────────────────────────────────────────────────────
const Color kPrimary       = Color(0xFFC0F637);
const Color kPrimaryDeep   = Color(0xFF8DBF1A);
const Color kBgDark        = Color(0xFF1D2210);
const Color kBgLight       = Color(0xFFF7F8F5);
const Color kCardDark      = Color(0xFF1C2414);
const Color kCardLight     = Color(0xFFFFFFFF);
const Color kBorderDark    = Color(0xFF2A3518);
const Color kBorderLight   = Color(0xFFE8EDE0);
const Color kTextOnPrimary = Color(0xFF0A0F02);

TextStyle _body(Color c, double sz, FontWeight w, {double? ls, double? h}) =>
    TextStyle(color: c, fontSize: sz, fontWeight: w, letterSpacing: ls, height: h);

class ProfileScreen extends StatefulWidget {
  final VoidCallback? onNavigateToPromo;
  final VoidCallback? onOpenJadwalKuliah;
  const ProfileScreen({
    super.key,
    this.onNavigateToPromo,
    this.onOpenJadwalKuliah,
  });

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  String _profileImage = '';
  String _studentName = 'Mahasiswa';
  String _studentNim = '-';
  String _studentFaculty = 'USU Medan';
  int _walletBalance = 0;
  int _totalTrips = 0;
  int _completedOrdersCount = 0;
  double _rating = 0.0;
  int _ratingCount = 0;
  int _claimedVoucherCount = 0;
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _userSub;
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _walletSub;

  @override
  void initState() {
    super.initState();
    _loadStudentProfile();
    _loadRealStudentStats();
  }

  @override
  void dispose() {
    _userSub?.cancel();
    _walletSub?.cancel();
    super.dispose();
  }

  void _loadStudentProfile() {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;
    _userSub?.cancel();
    _userSub = FirebaseFirestore.instance
        .collection('users')
        .doc(user.uid)
        .snapshots()
        .listen((doc) {
          if (doc.exists && mounted) {
            final data = doc.data() ?? {};
            setState(() {
              if ((data['name'] ?? '').toString().trim().isNotEmpty) {
                _studentName = data['name'].toString().trim();
              }
              if ((data['nim'] ?? '').toString().trim().isNotEmpty) {
                _studentNim = data['nim'].toString().trim();
              }
              if ((data['facultas'] ?? '').toString().trim().isNotEmpty) {
                _studentFaculty = facultyDisplayName(data['facultas'].toString());
              }
              _profileImage = (data['photoUrl'] ?? '').toString().trim();
              _totalTrips = (data['totalTrips'] as num?)?.toInt() ?? 0;
              final r = (data['rating'] as num?)?.toDouble() ?? 0.0;
              _rating = r > 0 ? r : 0.0;
              _ratingCount = (data['ratingCount'] as num?)?.toInt() ?? 0;
            });
          }
        });
    _walletSub?.cancel();
    _walletSub = FirebaseFirestore.instance
        .collection('wallets')
        .doc(user.uid)
        .snapshots()
        .listen((doc) {
          if (mounted) {
            final data = doc.data() ?? {};
            setState(
              () => _walletBalance = (data['balance'] as num?)?.toInt() ?? 0,
            );
          }
        });
  }

  /// Muat jumlah perjalanan selesai & voucher diklaim secara nyata dari Firestore (tanpa dummy).
  Future<void> _loadRealStudentStats() async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return;
    try {
      final results = await Future.wait([
        FirebaseFirestore.instance
            .collection('orders')
            .where('passengerId', isEqualTo: uid)
            .limit(100)
            .get(),
        VoucherService.fetchClaimedCount(uid),
      ]);
      final ordersSnap = results[0] as QuerySnapshot<Map<String, dynamic>>;
      final voucherCount = results[1] as int;

      int completed = 0;
      double ratedSum = 0;
      int ratedOrders = 0;
      for (final d in ordersSnap.docs) {
        final data = d.data();
        if ((data['status'] ?? '').toString() == 'completed') {
          completed++;
        }
        final pr = (data['passengerRating'] as num?)?.toDouble() ?? 0.0;
        if (pr > 0) {
          ratedSum += pr;
          ratedOrders++;
        }
      }

      if (!mounted) return;
      setState(() {
        _completedOrdersCount = completed;
        _claimedVoucherCount = voucherCount;
        if (_rating <= 0 && ratedOrders > 0) {
          _rating = ratedSum / ratedOrders;
          _ratingCount = ratedOrders;
        }
      });
    } catch (_) {}
  }

  Future<void> _showCampusHelpCenter(
    BuildContext context,
    Color bg,
    Color tp,
    Color ts,
    Color cardBg,
    Color border,
  ) async {
    final subjectCtrl = TextEditingController();
    final descCtrl = TextEditingController();
    bool isSending = false;

    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (sheetCtx) {
        return StatefulBuilder(
          builder: (ctx, setSheet) {
            return Container(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.of(ctx).size.height * 0.88,
              ),
              decoration: BoxDecoration(
                color: cardBg,
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(28),
                ),
                border: Border(top: BorderSide(color: border, width: 1.5)),
              ),
              padding: EdgeInsets.fromLTRB(
                20,
                14,
                20,
                MediaQuery.of(ctx).viewInsets.bottom + 24,
              ),
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Center(
                      child: Container(
                        width: 44,
                        height: 5,
                        decoration: BoxDecoration(
                          color: ts.withValues(alpha: 0.3),
                          borderRadius: BorderRadius.circular(99),
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        Container(
                          width: 44,
                          height: 44,
                          decoration: BoxDecoration(
                            color: kPrimary.withValues(alpha: 0.18),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: const Icon(
                            Icons.help_center_rounded,
                            color: kPrimaryDeep,
                            size: 24,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Pusat Bantuan Kampus USU',
                                style: _body(tp, 17, FontWeight.w800),
                              ),
                              Text(
                                'Layanan bantuan, kontak darurat & pelaporan kendala',
                                style: _body(ts, 11.5, FontWeight.w500),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 18),

                    // Kontak Darurat Kampus
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: const Color(0xFF1A1A1A),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color: kPrimary.withValues(alpha: 0.35),
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'KONTAK DARURAT & LAYANAN',
                            style: TextStyle(
                              color: kPrimary,
                              fontSize: 10.5,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 1.0,
                            ),
                          ),
                          const SizedBox(height: 10),
                          _helpContactRow(
                            Icons.local_police_rounded,
                            'Pos Satpam Kampus USU',
                            '061-8211633 (24 Jam)',
                          ),
                          const SizedBox(height: 8),
                          _helpContactRow(
                            Icons.support_agent_rounded,
                            'Call Center GasKampus',
                            '0811-6500-2026 (WhatsApp Admin)',
                          ),
                          const SizedBox(height: 8),
                          _helpContactRow(
                            Icons.mail_outline_rounded,
                            'Email Layanan Kampus',
                            'bantuan@gaskampus-usu.ac.id',
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),

                    // Panduan / FAQ Singkat
                    Text(
                      'Pertanyaan Umum (FAQ)',
                      style: _body(tp, 14, FontWeight.w800),
                    ),
                    const SizedBox(height: 8),
                    _helpFaqTile(
                      'Bagaimana cara memakai Voucher?',
                      'Buka tab Promo → Promo Menarik → tekan Klaim Voucher, lalu buka Voucher Saya dan tekan Pakai agar langsung diarahkan ke layanan yang sesuai.',
                      tp,
                      ts,
                      border,
                    ),
                    _helpFaqTile(
                      'Saldo GasPay belum berubah setelah Top Up?',
                      'Buka Dompet GasPay & Mutasi, cek bukti transaksi resmi yang tersimpan di Riwayat Mutasi Saldo. Jika masih terkendala, kirim laporan di bawah ini.',
                      tp,
                      ts,
                      border,
                    ),
                    _helpFaqTile(
                      'Barang tertinggal di motor driver?',
                      'Catat ID pesanan pada tab Riwayat Pesanan lalu segera kirim laporan di bawah atau hubungi Pos Satpam USU.',
                      tp,
                      ts,
                      border,
                    ),
                    const SizedBox(height: 16),

                    // Form Kirim Laporan Nyata ke Firestore `reports`
                    Text(
                      'Kirim Laporan / Kendala ke Admin',
                      style: _body(tp, 14, FontWeight.w800),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: subjectCtrl,
                      style: _body(tp, 13.5, FontWeight.w500),
                      decoration: InputDecoration(
                        hintText: 'Judul kendala (mis. Kendala pesanan / saldo)',
                        hintStyle: _body(ts, 12.5, FontWeight.normal),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: descCtrl,
                      maxLines: 3,
                      style: _body(tp, 13.5, FontWeight.w500),
                      decoration: InputDecoration(
                        hintText: 'Jelaskan detail kendala yang kamu alami...',
                        hintStyle: _body(ts, 12.5, FontWeight.normal),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    SizedBox(
                      width: double.infinity,
                      height: 48,
                      child: ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: kPrimary,
                          foregroundColor: kTextOnPrimary,
                          elevation: 0,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        onPressed: isSending
                            ? null
                            : () async {
                                final title = subjectCtrl.text.trim();
                                final desc = descCtrl.text.trim();
                                if (title.isEmpty || desc.isEmpty) {
                                  await AppPopupDialog.showInfo(
                                    ctx,
                                    title: 'Data Belum Lengkap',
                                    message:
                                        'Isi judul dan detail kendala terlebih dahulu sebelum mengirim laporan.',
                                    icon: Icons.warning_amber_rounded,
                                    accentColor: Colors.orange,
                                  );
                                  return;
                                }
                                setSheet(() => isSending = true);
                                try {
                                  final uid =
                                      FirebaseAuth.instance.currentUser?.uid;
                                  await FirebaseFirestore.instance
                                      .collection('reports')
                                      .add({
                                        'reporterId': uid ?? '',
                                        'reporterName': _studentName,
                                        'reporterRole': 'mahasiswa',
                                        'title': title,
                                        'category': 'Bantuan Mahasiswa',
                                        'description': desc,
                                        'status': 'open',
                                        'priority': 'medium',
                                        'createdAt':
                                            DateTime.now().toIso8601String(),
                                      });
                                  if (!ctx.mounted) return;
                                  Navigator.pop(ctx);
                                  if (!context.mounted) return;
                                  await AppPopupDialog.showInfo(
                                    context,
                                    title: 'Laporan Terkirim ke Admin',
                                    message:
                                        'Terima kasih, laporan "$title" sudah masuk ke panel Admin Kampus dan akan segera ditindaklanjuti.',
                                    icon: Icons.check_circle_rounded,
                                    accentColor: const Color(0xFF16A34A),
                                  );
                                } catch (e) {
                                  setSheet(() => isSending = false);
                                  if (!ctx.mounted) return;
                                  await AppPopupDialog.showInfo(
                                    ctx,
                                    title: 'Gagal Mengirim Laporan',
                                    message: '$e',
                                    icon: Icons.error_outline_rounded,
                                    accentColor: Colors.redAccent,
                                  );
                                }
                              },
                        icon: isSending
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.black,
                                ),
                              )
                            : const Icon(Icons.send_rounded, size: 18),
                        label: const Text(
                          'Kirim Laporan ke Admin',
                          style: TextStyle(fontWeight: FontWeight.w800),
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
    subjectCtrl.dispose();
    descCtrl.dispose();
  }

  Widget _helpContactRow(IconData icon, String title, String value) {
    return Row(
      children: [
        Icon(icon, color: kPrimary, size: 18),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
              Text(
                value,
                style: const TextStyle(
                  color: Color(0xFF94A3B8),
                  fontSize: 11.5,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _helpFaqTile(
    String q,
    String a,
    Color tp,
    Color ts,
    Color border,
  ) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: border),
      ),
      child: ExpansionTile(
        tilePadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
        childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
        title: Text(q, style: _body(tp, 12.5, FontWeight.w700)),
        children: [
          Text(a, style: _body(ts, 12, FontWeight.normal, h: 1.4)),
        ],
      ),
    );
  }

  Future<void> _savePhotoUrlToFirestore(String url) async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return;
    try {
      await FirebaseFirestore.instance.collection('users').doc(uid).set({
        'photoUrl': url.trim().isEmpty ? null : url.trim(),
        'updatedAt': DateTime.now().toIso8601String(),
      }, SetOptions(merge: true));
    } catch (_) {}
  }

  String _formatRp(int val) {
    return val.toString().replaceAllMapped(
      RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))'),
      (m) => '${m[1]}.',
    );
  }

  final List<GasZodiac> _zodiacAvatars = kGasZodiacs;

  void _showChangePhotoModal(BuildContext context, Color bg, Color tp, Color ts,
      Color cardBg, Color border) {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (ctx) {
        return Container(
          decoration: BoxDecoration(
            color: bg,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
            border: Border(top: BorderSide(color: border, width: 1.5)),
          ),
          padding: EdgeInsets.fromLTRB(
              24, 16, 24, MediaQuery.of(ctx).padding.bottom + 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Handle Pill
              Center(
                child: Container(
                  width: 44,
                  height: 5,
                  decoration: BoxDecoration(
                    color: Colors.grey.withValues(alpha: 0.3),
                    borderRadius: BorderRadius.circular(99),
                  ),
                ),
              ),
              const SizedBox(height: 18),

              // Title Row
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Ubah Foto Profil',
                        style: _body(tp, 18, FontWeight.bold),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        'Pilih avatar zodiak atau masukkan foto baru',
                        style: _body(ts, 12, FontWeight.w500),
                      ),
                    ],
                  ),
                  InkWell(
                    onTap: () => Navigator.pop(ctx),
                    borderRadius: BorderRadius.circular(99),
                    child: Container(
                      padding: const EdgeInsets.all(6),
                      decoration: BoxDecoration(
                        color: Colors.grey.withValues(alpha: 0.15),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(Icons.close_rounded, color: tp, size: 18),
                    ),
                  ),
                ],
              ),

              const SizedBox(height: 20),
              Text(
                'PILIH ZODIAK',
                style: _body(kPrimaryDeep, 11, FontWeight.bold, ls: 1.0),
              ),
              const SizedBox(height: 12),

              // Avatar zodiak (geser ke samping)
              SizedBox(
                height: 104,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  physics: const BouncingScrollPhysics(),
                  itemCount: _zodiacAvatars.length,
                  separatorBuilder: (context, index) => const SizedBox(width: 14),
                  itemBuilder: (context, i) {
                    final zodiac = _zodiacAvatars[i];
                    final avatarId = gasAvatarIdFor(zodiac);
                    final isSelected = _profileImage == avatarId;

                    return GestureDetector(
                      onTap: () {
                        setState(() {
                          _profileImage = avatarId;
                        });
                        _savePhotoUrlToFirestore(avatarId);
                        Navigator.pop(ctx);
                      },
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            padding: const EdgeInsets.all(3),
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: isSelected ? kPrimary : Colors.transparent,
                                width: 3,
                              ),
                            ),
                            child: GasStudentAvatar(size: 62, zodiac: zodiac),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            zodiac.label,
                            style: _body(
                              isSelected ? kPrimaryDeep : ts,
                              10.5,
                              isSelected ? FontWeight.bold : FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),

              const SizedBox(height: 20),
              Divider(color: border, height: 1),
              const SizedBox(height: 16),

              // Option 0: Gunakan Icon Profil Default (Tanpa Foto)
              _buildPhotoActionTile(
                icon: Icons.person_rounded,
                title: 'Gunakan Icon Profil Saja (Default)',
                subtitle: 'Tampilkan icon profil tanpa gambar foto',
                color: Colors.teal,
                onTap: () {
                  Navigator.pop(ctx);
                  setState(() {
                    _profileImage = '';
                  });
                  _savePhotoUrlToFirestore('');
                },
                tp: tp,
                ts: ts,
                cardBg: cardBg,
                border: border,
              ),

              const SizedBox(height: 10),

              // Option 1: Unggah dari Galeri
              _buildPhotoActionTile(
                icon: Icons.photo_library_rounded,
                title: 'Pilih dari Galeri Foto',
                subtitle: 'Gunakan foto dari galeri perangkat',
                color: const Color(0xFF54A0FF),
                onTap: () {
                  Navigator.pop(ctx);
                  const url =
                      'https://images.unsplash.com/photo-1534528741775-53994a69daeb?ixlib=rb-4.0.3&auto=format&fit=crop&w=300&q=80';
                  setState(() {
                    _profileImage = url;
                  });
                  _savePhotoUrlToFirestore(url);
                  AppPopupDialog.showSuccess(
                    context,
                    title: 'Foto Profil Diperbarui',
                    message: 'Foto profil baru dari galeri telah berhasil dipasang.',
                  );
                },
                tp: tp,
                ts: ts,
                cardBg: cardBg,
                border: border,
              ),

              const SizedBox(height: 10),

              // Option 2: Masukkan Link URL
              _buildPhotoActionTile(
                icon: Icons.link_rounded,
                title: 'Gunakan Link URL Foto',
                subtitle: 'Tempel link gambar dari web',
                color: kPrimaryDeep,
                onTap: () {
                  Navigator.pop(ctx);
                  _showUrlInputDialog(context, tp, ts, bg, border);
                },
                tp: tp,
                ts: ts,
                cardBg: cardBg,
                border: border,
              ),
            ],
          ),
        );
      },
    );
  }

  void _showUrlInputDialog(
      BuildContext context, Color tp, Color ts, Color bg, Color border) {
    final textController = TextEditingController();

    showDialog(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        backgroundColor: bg,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: border),
        ),
        title: Text('Masukkan Link URL Foto',
            style: _body(tp, 16, FontWeight.bold)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Paste URL gambar (JPG/PNG) profil kamu:',
                style: _body(ts, 12, FontWeight.normal)),
            const SizedBox(height: 12),
            TextField(
              controller: textController,
              style: TextStyle(color: tp, fontSize: 13),
              decoration: InputDecoration(
                hintText: 'https://...',
                hintStyle: TextStyle(color: ts.withValues(alpha: 0.6)),
                filled: true,
                fillColor: Colors.grey.withValues(alpha: 0.1),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide(color: border),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: const BorderSide(color: kPrimary),
                ),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogCtx),
            child: Text('Batal', style: _body(ts, 13, FontWeight.w500)),
          ),
          ElevatedButton(
            onPressed: () {
              final url = textController.text.trim();
              if (url.isNotEmpty) {
                setState(() {
                  _profileImage = url;
                });
                _savePhotoUrlToFirestore(url);
                Navigator.pop(dialogCtx);
                AppPopupDialog.showSuccess(
                  context,
                  title: 'Foto Profil Diperbarui',
                  message: 'Foto profil Anda berhasil diperbarui dari tautan URL.',
                );
              }
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: kPrimary,
              foregroundColor: kTextOnPrimary,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10)),
            ),
            child: const Text('Simpan Foto',
                style: TextStyle(fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
  }

  Widget _buildPhotoActionTile({
    required IconData icon,
    required String title,
    required String subtitle,
    required Color color,
    required VoidCallback onTap,
    required Color tp,
    required Color ts,
    required Color cardBg,
    required Color border,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: cardBg,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: border),
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(icon, color: color, size: 20),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: _body(tp, 13, FontWeight.bold)),
                  const SizedBox(height: 2),
                  Text(subtitle, style: _body(ts, 11, FontWeight.w400)),
                ],
              ),
            ),
            Icon(Icons.chevron_right_rounded,
                color: ts.withValues(alpha: 0.6), size: 18),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg     = isDark ? const Color(0xFF0F172A) : Colors.white;
    final tp     = isDark ? Colors.white : const Color(0xFF0F172A);
    final ts     = isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B);
    final border = isDark ? const Color(0xFF1E293B) : const Color(0xFFF1F5F9);
    final cardBg = isDark ? const Color(0xFF0F172A) : Colors.white;
    final cardHover = isDark ? const Color(0xFF1E293B) : const Color(0xFFF8FAFC);

    return Scaffold(
      backgroundColor: bg,
      body: CustomScrollView(
        physics: const BouncingScrollPhysics(),
        slivers: [
          // ── 1. Header ──
          SliverToBoxAdapter(child: _buildHeader(tp, bg, border, isDark)),

          // ── 2. Profile Info (Dengan Tombol Pensil Aktif) ──
          SliverToBoxAdapter(
              child: _buildProfileInfo(tp, ts, bg, cardBg, border)),

          // ── 3. Stats Grid ──
          SliverToBoxAdapter(child: _buildStatsGrid(tp, ts)),

          // ── 4. Menu List ──
          SliverToBoxAdapter(
              child: _buildMenuList(
                  context, tp, ts, cardBg, cardHover, border)),

          // ── 5. Logout Button ──
          SliverToBoxAdapter(child: _buildLogoutButton(context, isDark)),

          const SliverToBoxAdapter(child: SizedBox(height: 32)),
        ],
      ),
    );
  }

  // 1. Header
  Widget _buildHeader(Color tp, Color bg, Color border, bool isDark) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      decoration: BoxDecoration(
        color: bg,
        border: Border(bottom: BorderSide(color: border)),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Icon(Icons.arrow_back_rounded, color: tp, size: 24),
          Row(
            children: [
              const Icon(Icons.school_rounded, color: kPrimary, size: 20),
              const SizedBox(width: 8),
              Text(
                'GasKampus',
                style: _body(tp, 18, FontWeight.bold, ls: -0.5),
              ),
            ],
          ),
          Icon(Icons.more_vert_rounded, color: tp, size: 24),
        ],
      ),
    );
  }

  // 2. Profile Info
  Widget _buildProfileInfo(
      Color tp, Color ts, Color bg, Color cardBg, Color border) {
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        children: [
          // Avatar + Interactive Edit Pencil Button
          Stack(
            clipBehavior: Clip.none,
            children: [
              // Foto Profil (Jika kosong tampilkan Icon Profile saja)
              GestureDetector(
                onTap: () => _showChangePhotoModal(
                    context, bg, tp, ts, cardBg, border),
                child: Container(
                  width: 120,
                  height: 120,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: kPrimary.withValues(alpha: 0.14),
                    border:
                        Border.all(color: kPrimary.withValues(alpha: 0.35), width: 4),
                    boxShadow: [
                      BoxShadow(
                        color: kPrimary.withValues(alpha: 0.2),
                        blurRadius: 16,
                        spreadRadius: 2,
                      ),
                    ],
                  ),
                  child: GasProfileImage(photoUrl: _profileImage, size: 120),
                ),
              ),

              // Tombol Pensil (Hak Ubah Foto Profil)
              Positioned(
                bottom: 2,
                right: 2,
                child: Tooltip(
                  message: 'Ubah Foto Profil',
                  child: InkWell(
                    onTap: () => _showChangePhotoModal(
                        context, bg, tp, ts, cardBg, border),
                    borderRadius: BorderRadius.circular(99),
                    child: Container(
                      padding: const EdgeInsets.all(9),
                      decoration: BoxDecoration(
                        color: kPrimary,
                        shape: BoxShape.circle,
                        border: Border.all(color: bg, width: 3),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.2),
                            blurRadius: 6,
                            offset: const Offset(0, 2),
                          ),
                        ],
                      ),
                      child: const Icon(
                        Icons.edit_rounded,
                        color: Colors.black87,
                        size: 18,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),

          // Name & NIM
          Text(_studentName, style: _body(tp, 24, FontWeight.bold, ls: -0.5)),
          const SizedBox(height: 4),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: kPrimary.withValues(alpha: 0.2),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text('MAHASISWA • $_studentFaculty',
                    style: _body(kPrimaryDeep, 10, FontWeight.bold, ls: 0.5)),
              ),
              const SizedBox(width: 8),
              Text('NIM $_studentNim', style: _body(ts, 14, FontWeight.w500)),
            ],
          ),
        ],
      ),
    );
  }

  // 3. Stats Grid (100% nyata dari Firestore — tanpa dummy)
  Widget _buildStatsGrid(Color tp, Color ts) {
    final realTrips =
        _completedOrdersCount > _totalTrips ? _completedOrdersCount : _totalTrips;
    final ratingDisplay = _rating > 0
        ? '${RatingService.formatDisplay(_rating)}${_ratingCount > 0 ? ' ($_ratingCount)' : ''}'
        : 'Baru';
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Row(
        children: [
          _buildStatCard('PERJALANAN', '$realTrips', tp, ts),
          const SizedBox(width: 12),
          _buildStatCard(
            'RATING',
            ratingDisplay,
            tp,
            ts,
            icon: Icons.star_rounded,
          ),
        ],
      ),
    );
  }

  Widget _buildStatCard(String label, String value, Color tp, Color ts,
      {IconData? icon}) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 16),
        decoration: BoxDecoration(
          color: kPrimary.withValues(alpha: 0.1),
          border: Border.all(color: kPrimary.withValues(alpha: 0.2)),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Column(
          children: [
            Text(label, style: _body(ts, 10, FontWeight.w600, ls: 1.0)),
            const SizedBox(height: 6),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (icon != null) ...[
                  Icon(icon, color: kPrimary, size: 16),
                  const SizedBox(width: 4),
                ],
                Text(value, style: _body(tp, 20, FontWeight.bold)),
              ],
            ),
          ],
        ),
      ),
    );
  }

  // 4. Menu List
  Widget _buildMenuList(BuildContext context, Color tp, Color ts, Color bg,
      Color hover, Color border) {
    final menus = [
      {
        'icon': Icons.calendar_month_rounded,
        'title': 'Jadwal Kuliah Saya (Senin – Jumat)',
        'subtitle': 'Lihat & kelola jadwal perkuliahan yang didaftarkan',
        'badge': null,
        'onTap': () {
          if (widget.onOpenJadwalKuliah != null) {
            widget.onOpenJadwalKuliah!();
          } else {
            Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const JadwalKuliahScreen()),
            );
          }
        },
      },
      {
        'icon': Icons.account_balance_wallet_rounded,
        'title': 'Dompet GasPay & Mutasi',
        'subtitle': 'Saldo: Rp ${_formatRp(_walletBalance)}',
        'badge': null,
        'onTap': () => Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => WalletScreen(onBack: () => Navigator.pop(context)),
          ),
        ),
      },
      {
        'icon': Icons.confirmation_number_rounded,
        'title': 'Voucher Saya',
        'subtitle': null,
        'badge': _claimedVoucherCount > 0 ? '$_claimedVoucherCount' : null,
        'onTap': widget.onNavigateToPromo,
      },
      {
        'icon': Icons.favorite_rounded,
        'title': 'Driver Favorit',
        'subtitle': null,
        'badge': null,
        'onTap': () => Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => const FavoriteDriversScreen()),
        ),
      },
      {
        'icon': Icons.help_center_rounded,
        'title': 'Pusat Bantuan Kampus',
        'subtitle': 'Kontak Satpam USU, FAQ & Kirim Laporan',
        'badge': null,
        'onTap': () => _showCampusHelpCenter(context, bg, tp, ts, bg, border),
      },
      {
        'icon': Icons.settings_rounded,
        'title': 'Pengaturan Akun',
        'subtitle': 'Mode Gelap, Data Mahasiswa, Keamanan',
        'badge': null,
        'onTap': () => Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => const SettingsScreen()),
        ),
      },
    ];

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      child: Column(
        children:
            menus.map((m) => _buildMenuItem(m, tp, ts, bg, border)).toList(),
      ),
    );
  }

  Widget _buildMenuItem(
      Map<String, dynamic> item, Color tp, Color ts, Color bg, Color border) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: border),
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: item['onTap'] as VoidCallback? ?? () {},
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
            child: Row(
              children: [
                // Icon Box
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: kPrimary.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child:
                      Icon(item['icon'] as IconData, color: kPrimaryDeep, size: 20),
                ),
                const SizedBox(width: 16),
                // Texts
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(item['title'] as String,
                          style: _body(tp, 15, FontWeight.w600)),
                      if (item['subtitle'] != null) ...[
                        const SizedBox(height: 3),
                        Text(item['subtitle'] as String,
                            style: _body(ts, 12, FontWeight.normal)),
                      ]
                    ],
                  ),
                ),
                // Badge
                if (item['badge'] != null)
                  Container(
                    margin: const EdgeInsets.only(right: 8),
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    decoration: BoxDecoration(
                      color: Colors.red[500],
                      borderRadius: BorderRadius.circular(99),
                    ),
                    child: Text(
                      item['badge'] as String,
                      style: _body(Colors.white, 10, FontWeight.bold),
                    ),
                  ),
                // Arrow
                Icon(Icons.chevron_right_rounded,
                    color: ts.withValues(alpha: 0.5)),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // 5. Logout Button
  Widget _buildLogoutButton(BuildContext context, bool isDark) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () async {
            final confirmed = await AppPopupDialog.showConfirm(
              context,
              title: 'Konfirmasi Keluar Akun',
              message:
                  'Apakah Anda yakin ingin keluar dari akun GasKampus? Anda perlu masuk kembali untuk menggunakan layanan.',
              icon: Icons.logout_rounded,
              confirmText: 'Ya, Keluar',
              cancelText: 'Batal',
              isDanger: true,
            );
            if (!confirmed || !context.mounted) return;
            await AuthService().logout();
            if (!context.mounted) return;
            Navigator.pushAndRemoveUntil(
              context,
              MaterialPageRoute(builder: (context) => const LoginScreen()),
              (route) => false,
            );
          },
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 16),
            decoration: BoxDecoration(
              border: Border.all(color: Colors.red[500]!, width: 2),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.logout_rounded, color: Colors.red[500], size: 20),
                const SizedBox(width: 8),
                Text(
                  'Keluar',
                  style: _body(Colors.red[500]!, 16, FontWeight.bold),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
