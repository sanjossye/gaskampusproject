import 'package:cloud_firestore/cloud_firestore.dart';
import '../models/voucher_model.dart';

/// Catatan pemakaian voucher nyata per user di `users/{uid}/voucher_usages`.
class VoucherUsageRecord {
  final String id;
  final String voucherId;
  final String code;
  final String title;
  final String category;
  final String serviceLabel;
  final int savedAmount;
  final String note;
  final String status; // 'Terpakai' | 'Kedaluwarsa'
  final DateTime usedAt;

  const VoucherUsageRecord({
    required this.id,
    required this.voucherId,
    required this.code,
    required this.title,
    required this.category,
    required this.serviceLabel,
    required this.savedAmount,
    required this.note,
    required this.status,
    required this.usedAt,
  });

  factory VoucherUsageRecord.fromMap(Map<String, dynamic> map, String docId) {
    DateTime parseDt(dynamic raw) {
      if (raw is Timestamp) return raw.toDate();
      if (raw is String) return DateTime.tryParse(raw) ?? DateTime.now();
      return DateTime.now();
    }

    return VoucherUsageRecord(
      id: docId,
      voucherId: (map['voucherId'] ?? '').toString(),
      code: (map['code'] ?? '').toString(),
      title: (map['title'] ?? 'Voucher Promo').toString(),
      category: (map['category'] ?? 'ANTAR').toString().toUpperCase(),
      serviceLabel: (map['serviceLabel'] ?? 'GasKampus').toString(),
      savedAmount: (map['savedAmount'] as num?)?.toInt() ?? 0,
      note: (map['note'] ?? '').toString(),
      status: (map['status'] ?? 'Terpakai').toString(),
      usedAt: parseDt(map['usedAt'] ?? map['createdAt']),
    );
  }
}

/// Service untuk mengelola voucher & promo secara sinkron antara Admin dan Mahasiswa
/// di Cloud Firestore (`vouchers`, `users/{uid}/claimed_vouchers`, `users/{uid}/voucher_usages`).
class VoucherService {
  static final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  static const String collectionName = 'vouchers';

  static CollectionReference<Map<String, dynamic>> get _vouchersCol =>
      _firestore.collection(collectionName);

  static CollectionReference<Map<String, dynamic>> _claimedCol(String uid) =>
      _firestore.collection('users').doc(uid).collection('claimed_vouchers');

  static CollectionReference<Map<String, dynamic>> _usageCol(String uid) =>
      _firestore.collection('users').doc(uid).collection('voucher_usages');

  static List<VoucherModel>? _cachedActiveVouchers;
  static DateTime? _cachedActiveVouchersAt;
  static const Duration _activeVoucherCacheTtl = Duration(minutes: 2);

  static void invalidateCache() {
    _cachedActiveVouchers = null;
    _cachedActiveVouchersAt = null;
  }

  // ─── Validasi & Kalkulasi Potongan Sesuai Logic Admin ──────────────────────

  /// Cek apakah voucher belum kedaluwarsa berdasarkan `validUntil`.
  static bool isExpired(VoucherModel v, {DateTime? now}) {
    if (v.validUntil == null) return false;
    final ref = now ?? DateTime.now();
    final endOfDay = DateTime(
      v.validUntil!.year,
      v.validUntil!.month,
      v.validUntil!.day,
      23,
      59,
      59,
    );
    return ref.isAfter(endOfDay);
  }

  /// Cek apakah kuota voucher masih tersedia sesuai pengaturan Admin.
  static bool hasRemainingQuota(VoucherModel v) {
    if (v.quota <= 0) return true;
    return v.usedCount < v.quota;
  }

  /// Cek apakah voucher aktif, belum kedaluwarsa, dan kuota masih tersedia.
  static bool isVoucherUsable(VoucherModel v, {DateTime? now}) {
    return v.isActive && !isExpired(v, now: now) && hasRemainingQuota(v);
  }

  /// Cek kecocokan kategori voucher dengan layanan (`ANTAR`, `MAKAN`, `TITIP`, `DOMPET`, `EVENT`).
  static bool matchesServiceCategory(VoucherModel v, String targetCategory) {
    final cat = v.category.toUpperCase().trim();
    final target = targetCategory.toUpperCase().trim();
    if (cat == 'EVENT') return true;
    return cat == target;
  }

  /// Hitung nilai potongan (Rp) berdasarkan `discountType`, `discountValue`, `maxDiscount`, dan `minOrder`.
  static int calculateDiscount(VoucherModel v, int orderAmount) {
    if (!isVoucherUsable(v)) return 0;
    if (orderAmount <= 0 || orderAmount < v.minOrder) return 0;

    int raw;
    if (v.discountType.toLowerCase() == 'percent') {
      raw = ((orderAmount * v.discountValue) / 100).floor();
      if (v.maxDiscount > 0 && raw > v.maxDiscount) {
        raw = v.maxDiscount;
      }
    } else {
      raw = v.discountValue;
    }
    if (raw < 0) return 0;
    return raw > orderAmount ? orderAmount : raw;
  }

  /// Mengembalikan alasan kenapa voucher tidak dapat dipakai pada transaksi ini,
  /// atau `null` jika valid 100% sesuai aturan Admin.
  static String? validateForOrder(
    VoucherModel v, {
    required int orderAmount,
    required String targetCategory,
  }) {
    if (!v.isActive) return 'Voucher sedang dinonaktifkan oleh Admin.';
    if (isExpired(v)) return 'Voucher sudah melewati masa berlaku.';
    if (!hasRemainingQuota(v)) return 'Kuota voucher sudah habis.';
    if (!matchesServiceCategory(v, targetCategory)) {
      return 'Voucher ini khusus kategori ${v.category}.';
    }
    if (orderAmount < v.minOrder) {
      return 'Minimal transaksi Rp ${_formatRp(v.minOrder)} untuk memakai voucher ini.';
    }
    return null;
  }

  static String formatBenefitSummary(VoucherModel v) {
    if (v.discountType.toLowerCase() == 'percent') {
      final maxStr = v.maxDiscount > 0
          ? ' (maks. Rp ${_formatRp(v.maxDiscount)})'
          : '';
      return 'Diskon ${v.discountValue}%$maxStr';
    }
    return 'Potongan Rp ${_formatRp(v.discountValue)}';
  }

  static String _formatRp(int val) {
    return val.toString().replaceAllMapped(
      RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))'),
      (m) => '${m[1]}.',
    );
  }

  /// Default voucher sampel awal (otomatis di-seed saat aplikasi berjalan)
  static List<VoucherModel> get defaultVouchers => [
    VoucherModel(
      id: 'default_maba_50',
      code: 'MABA50',
      title: 'Diskon Mahasiswa Baru 50%',
      description: 'Min. order Rp5rb untuk semua rute antar kampus (maks. Rp5.000)',
      category: 'ANTAR',
      discountType: 'percent',
      discountValue: 50,
      maxDiscount: 5000,
      minOrder: 5000,
      validUntilText: 'Hingga 31 Des 2026',
      quota: 200,
      usedCount: 0,
      createdAt: DateTime(2026, 12, 31, 23, 59),
    ),
    VoucherModel(
      id: 'default_1',
      code: 'MABAGAS',
      title: 'Diskon Mahasiswa Baru 50%',
      description: 'Min. order Rp5rb untuk semua rute antar kampus',
      category: 'ANTAR',
      discountType: 'percent',
      discountValue: 50,
      maxDiscount: 5000,
      minOrder: 5000,
      validUntilText: 'Hingga 31 Des 2026',
      quota: 200,
      usedCount: 0,
      createdAt: DateTime.now(),
    ),
    VoucherModel(
      id: 'default_2',
      code: 'MAKANHEMAT',
      title: 'Gratis Ongkir Kantin Kampus',
      description: 'Khusus pesanan makan dari kantin fakultas',
      category: 'MAKAN',
      discountType: 'fixed',
      discountValue: 4000,
      minOrder: 15000,
      validUntilText: 'Hingga 31 Des 2026',
      quota: 150,
      usedCount: 0,
      createdAt: DateTime.now(),
    ),
    VoucherModel(
      id: 'default_3',
      code: 'GASPAYSERU',
      title: 'Cashback 30% Top Up GasPay',
      description: 'Maksimal Rp10.000 untuk isi saldo GasPay mahasiswa',
      category: 'DOMPET',
      discountType: 'percent',
      discountValue: 30,
      maxDiscount: 10000,
      minOrder: 20000,
      validUntilText: 'Hingga 31 Des 2026',
      quota: 100,
      usedCount: 0,
      createdAt: DateTime.now(),
    ),
    VoucherModel(
      id: 'default_4',
      code: 'JASTIPATK',
      title: 'Potongan Jastip ATK & Print Rp5.000',
      description: 'Fotokopi, print tugas, dan jastip modul kelas',
      category: 'TITIP',
      discountType: 'fixed',
      discountValue: 5000,
      minOrder: 10000,
      validUntilText: 'Hingga 31 Des 2026',
      quota: 80,
      usedCount: 0,
      createdAt: DateTime.now(),
    ),
    VoucherModel(
      id: 'default_5',
      code: 'GASRIDE3K',
      title: 'Potongan Langsung GasRide Rp3.000',
      description: 'Tanpa min. order untuk semua rute antar kampus USU',
      category: 'ANTAR',
      discountType: 'fixed',
      discountValue: 3000,
      minOrder: 0,
      validUntilText: 'Hingga 31 Des 2026',
      quota: 250,
      usedCount: 0,
      createdAt: DateTime.now(),
    ),
  ];

  // ─── Admin Queries & Mutations ─────────────────────────────────────────────

  /// Stream seluruh voucher untuk Admin (semua status: aktif & nonaktif)
  static Stream<List<VoucherModel>> streamAllVouchers() {
    return _vouchersCol
        .orderBy('createdAt', descending: true)
        .snapshots()
        .map((snapshot) {
          return snapshot.docs
              .map((doc) => VoucherModel.fromMap(doc.data(), doc.id))
              .toList();
        });
  }

  /// Ambil seluruh voucher aktif nyata dari koleksi `vouchers` Admin via `.get()` (cache 2 menit).
  static Future<List<VoucherModel>> fetchActiveVouchersOnce({
    bool forceRefresh = false,
  }) async {
    final now = DateTime.now();
    if (!forceRefresh &&
        _cachedActiveVouchers != null &&
        _cachedActiveVouchersAt != null &&
        now.difference(_cachedActiveVouchersAt!) < _activeVoucherCacheTtl) {
      return _cachedActiveVouchers!;
    }
    try {
      final snapshot = await _vouchersCol.limit(60).get();
      final list = snapshot.docs
          .map((doc) => VoucherModel.fromMap(doc.data(), doc.id))
          .where((v) => isVoucherUsable(v, now: now))
          .toList()
        ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
      _cachedActiveVouchers = list;
      _cachedActiveVouchersAt = now;
      return list;
    } catch (_) {
      return _cachedActiveVouchers ?? const [];
    }
  }

  /// Stream voucher aktif nyata untuk Mahasiswa (selalu sinkron dengan Admin).
  static Stream<List<VoucherModel>> streamActiveVouchers() {
    return _vouchersCol.snapshots().map((snapshot) {
      final now = DateTime.now();
      final list = snapshot.docs
          .map((doc) => VoucherModel.fromMap(doc.data(), doc.id))
          .where((v) => isVoucherUsable(v, now: now))
          .toList()
        ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
      return list;
    });
  }

  /// Tambah voucher baru oleh Admin ke Firestore
  static Future<String> createVoucher(VoucherModel voucher) async {
    final docRef = await _vouchersCol.add(voucher.toMap());
    invalidateCache();
    return docRef.id;
  }

  /// Update data voucher oleh Admin
  static Future<void> updateVoucher(VoucherModel voucher) async {
    await _vouchersCol
        .doc(voucher.id)
        .set(voucher.toMap(), SetOptions(merge: true));
    invalidateCache();
  }

  /// Ubah status aktif/nonaktif voucher oleh Admin
  static Future<void> toggleVoucherStatus(String id, bool isActive) async {
    await _vouchersCol.doc(id).set({
      'isActive': isActive,
      'updatedAt': DateTime.now().toIso8601String(),
    }, SetOptions(merge: true));
    invalidateCache();
  }

  /// Hapus voucher dari Firestore oleh Admin
  static Future<void> deleteVoucher(String id) async {
    await _vouchersCol.doc(id).delete();
    invalidateCache();
  }

  /// Pastikan voucher default **Diskon Mahasiswa Baru 50% (`MABA50` / `default_maba_50`)**
  /// selalu tersedia, aktif, tidak kedaluwarsa, dan kuotanya masih tersisa di Firestore
  /// (serta seed voucher default lain jika belum ada).
  static Future<bool> ensureStudentDefaultVoucher() async {
    try {
      bool changed = false;
      final batch = _firestore.batch();
      for (final v in defaultVouchers) {
        final ref = _vouchersCol.doc(v.id);
        final snap = await ref.get();
        if (!snap.exists) {
          batch.set(ref, v.toMap(), SetOptions(merge: true));
          changed = true;
        } else if (v.id == 'default_maba_50' || v.id == 'default_1') {
          final data = snap.data() ?? {};
          final existing = VoucherModel.fromMap(data, snap.id);
          final usable = isVoucherUsable(existing);
          final minQuota = existing.usedCount + 50;
          final targetQuota = v.quota > minQuota ? v.quota : minQuota;
          if (!usable ||
              existing.minOrder != v.minOrder ||
              existing.validUntil != null ||
              existing.discountValue != v.discountValue) {
            batch.set(
              ref,
              {
                'code': v.code,
                'title': v.title,
                'description': v.description,
                'category': v.category,
                'discountType': v.discountType,
                'discountValue': v.discountValue,
                'maxDiscount': v.maxDiscount,
                'minOrder': v.minOrder,
                'validUntilText': v.validUntilText,
                'validUntil': null,
                'isActive': true,
                'quota': targetQuota,
                'updatedAt': DateTime.now().toIso8601String(),
              },
              SetOptions(merge: true),
            );
            changed = true;
          }
        }
      }
      if (changed) {
        await batch.commit();
        invalidateCache();
      }
      return changed;
    } catch (_) {
      return false;
    }
  }

  /// Inisialisasi awal voucher default ke Firestore jika koleksi benar-benar kosong
  static Future<void> seedDefaultVouchersIfEmpty() async {
    await ensureStudentDefaultVoucher();
  }

  // ─── Per-User Klaim, Voucher Saya, & Riwayat Penghematan Nyata ─────────────

  /// Ambil map status klaim voucher milik user (`voucherId -> 'claimed' | 'used'`).
  static Future<Map<String, String>> fetchUserClaimStatuses(String uid) async {
    try {
      final snap = await _claimedCol(uid).limit(100).get();
      final result = <String, String>{};
      for (final doc in snap.docs) {
        final data = doc.data();
        result[doc.id] = (data['status'] ?? 'claimed').toString();
      }
      return result;
    } catch (_) {
      return {};
    }
  }

  /// Ambil daftar voucher siap pakai milik user (hanya yang sudah diklaim & aktif di Admin).
  static Future<List<VoucherModel>> fetchUserClaimedVouchers(
    String uid, {
    String? targetCategory,
    bool forceRefresh = false,
  }) async {
    final results = await Future.wait([
      fetchActiveVouchersOnce(forceRefresh: forceRefresh),
      fetchUserClaimStatuses(uid),
    ]);
    final activeVouchers = results[0] as List<VoucherModel>;
    final claimStatuses = results[1] as Map<String, String>;

    return activeVouchers.where((v) {
      if (claimStatuses[v.id] != 'claimed') return false;
      if (targetCategory != null &&
          !matchesServiceCategory(v, targetCategory)) {
        return false;
      }
      return true;
    }).toList();
  }

  /// Hitung jumlah voucher yang sedang dimiliki (status `claimed` & masih berlaku).
  static Future<int> fetchClaimedCount(String uid) async {
    final list = await fetchUserClaimedVouchers(uid);
    return list.length;
  }

  /// Klaim voucher dari halaman Promo Menarik → masuk ke `Voucher Saya` di Firestore.
  /// Dijaga transaksi atomik: 1 voucher hanya bisa diklaim 1× per akun (tidak bisa klaim ulang).
  static Future<void> claimVoucher({
    required String uid,
    required VoucherModel voucher,
  }) async {
    if (!isVoucherUsable(voucher)) {
      throw Exception('Voucher tidak lagi aktif atau kuotanya sudah habis.');
    }
    final claimRef = _claimedCol(uid).doc(voucher.id);
    await _firestore.runTransaction<void>((tx) async {
      final existing = await tx.get(claimRef);
      if (existing.exists) {
        throw Exception('Voucher ini sudah pernah kamu klaim sebelumnya.');
      }
      tx.set(claimRef, {
        'voucherId': voucher.id,
        'code': voucher.code,
        'title': voucher.title,
        'category': voucher.category,
        'status': 'claimed',
        'claimedAt': DateTime.now().toIso8601String(),
      });
    });
  }

  /// Catat pemakaian voucher nyata saat transaksi dibuat:
  /// 1) Tandai voucher user sebagai `used`
  /// 2) Simpan catatan penghematan ke `users/{uid}/voucher_usages`
  /// 3) Tambah `usedCount` di dokumen Admin `vouchers/{voucher.id}`
  static Future<void> redeemVoucher({
    required String uid,
    required VoucherModel voucher,
    required int savedAmount,
    required String serviceLabel,
    required String note,
    String? orderId,
  }) async {
    final nowIso = DateTime.now().toIso8601String();
    final batch = _firestore.batch();

    batch.set(
      _claimedCol(uid).doc(voucher.id),
      {
        'voucherId': voucher.id,
        'code': voucher.code,
        'title': voucher.title,
        'category': voucher.category,
        'status': 'used',
        'usedAt': nowIso,
      },
      SetOptions(merge: true),
    );

    batch.set(_usageCol(uid).doc(), {
      'voucherId': voucher.id,
      'code': voucher.code,
      'title': voucher.title,
      'category': voucher.category,
      'serviceLabel': serviceLabel,
      'savedAmount': savedAmount,
      'note': note,
      'orderId': ?orderId,
      'status': 'Terpakai',
      'usedAt': nowIso,
      'createdAt': nowIso,
    });

    batch.set(
      _vouchersCol.doc(voucher.id),
      {
        'usedCount': FieldValue.increment(1),
        'updatedAt': nowIso,
      },
      SetOptions(merge: true),
    );

    await batch.commit();
    invalidateCache();
  }

  /// Ambil riwayat pemakaian voucher & total penghematan nyata milik mahasiswa dari Firestore.
  static Future<List<VoucherUsageRecord>> fetchUserUsageHistory(
    String uid,
  ) async {
    try {
      final snap = await _usageCol(uid).limit(60).get();
      final list = snap.docs
          .map((d) => VoucherUsageRecord.fromMap(d.data(), d.id))
          .toList()
        ..sort((a, b) => b.usedAt.compareTo(a.usedAt));
      return list;
    } catch (_) {
      return const [];
    }
  }
}
