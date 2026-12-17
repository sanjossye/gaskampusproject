import 'dart:math' as math;
import 'package:cloud_firestore/cloud_firestore.dart';
import '../models/voucher_model.dart';

/// Catatan voucher yang sudah diklaim / dipakai oleh user tertentu
/// di subkoleksi `users/{uid}/claimed_vouchers/{voucherId}`.
class ClaimedVoucherRecord {
  final String voucherId;
  final String code;
  final String title;
  final String description;
  final String category;
  final String discountType; // 'percent' | 'fixed'
  final int discountValue;
  final int maxDiscount;
  final int minOrder;
  final String validUntilText;
  final String status; // 'claimed' | 'used'
  final DateTime claimedAt;
  final DateTime? usedAt;
  final String? usedOrderId;
  final int savedAmount;

  const ClaimedVoucherRecord({
    required this.voucherId,
    required this.code,
    required this.title,
    this.description = '',
    this.category = 'ANTAR',
    this.discountType = 'fixed',
    required this.discountValue,
    this.maxDiscount = 0,
    this.minOrder = 0,
    this.validUntilText = '',
    this.status = 'claimed',
    required this.claimedAt,
    this.usedAt,
    this.usedOrderId,
    this.savedAmount = 0,
  });

  bool get isUsed => status == 'used';
  bool get isAvailableToUse => status == 'claimed';

  VoucherModel toVoucherModel() => VoucherModel(
        id: voucherId,
        code: code,
        title: title,
        description: description,
        category: category,
        discountType: discountType,
        discountValue: discountValue,
        maxDiscount: maxDiscount,
        minOrder: minOrder,
        validUntilText: validUntilText,
        createdAt: claimedAt,
      );

  factory ClaimedVoucherRecord.fromMap(Map<String, dynamic> map, String docId) {
    DateTime parseDt(dynamic raw, DateTime fallback) {
      if (raw is Timestamp) return raw.toDate();
      if (raw is String) return DateTime.tryParse(raw) ?? fallback;
      return fallback;
    }

    return ClaimedVoucherRecord(
      voucherId: (map['voucherId'] ?? docId).toString(),
      code: (map['code'] ?? '').toString(),
      title: (map['title'] ?? 'Voucher Promo').toString(),
      description: (map['description'] ?? '').toString(),
      category: (map['category'] ?? 'ANTAR').toString(),
      discountType: (map['discountType'] ?? 'fixed').toString(),
      discountValue: (map['discountValue'] as num?)?.toInt() ?? 0,
      maxDiscount: (map['maxDiscount'] as num?)?.toInt() ?? 0,
      minOrder: (map['minOrder'] as num?)?.toInt() ?? 0,
      validUntilText: (map['validUntilText'] ?? '').toString(),
      status: (map['status'] ?? 'claimed').toString(),
      claimedAt: parseDt(map['claimedAt'], DateTime.now()),
      usedAt: map['usedAt'] != null ? parseDt(map['usedAt'], DateTime.now()) : null,
      usedOrderId: map['usedOrderId']?.toString(),
      savedAmount: (map['savedAmount'] as num?)?.toInt() ?? 0,
    );
  }
}

enum VoucherClaimResult { claimed, alreadyClaimed, quotaExhausted, failed }

/// Service untuk mengelola voucher & promo secara realtime di Cloud Firestore.
/// Koleksi Firestore: `vouchers` (English collection name).
class VoucherService {
  static final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  static const String collectionName = 'vouchers';

  static CollectionReference<Map<String, dynamic>> get _vouchersCol =>
      _firestore.collection(collectionName);

  /// Default voucher sampel awal jika di Firestore belum ada data
  static List<VoucherModel> get defaultVouchers => [
    VoucherModel(
      id: 'default_1',
      code: 'MABAGAS',
      title: 'Diskon Mahasiswa Baru 50%',
      description: 'Min. order Rp10rb untuk semua rute antar kampus',
      category: 'ANTAR',
      discountType: 'percent',
      discountValue: 50,
      maxDiscount: 5000,
      minOrder: 10000,
      validUntilText: 'Hingga 30 Nov 2026',
      quota: 200,
      usedCount: 24,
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
      validUntilText: 'Hingga 15 Des 2026',
      quota: 150,
      usedCount: 42,
      createdAt: DateTime.now(),
    ),
    VoucherModel(
      id: 'default_3',
      code: 'GASPAYSERU',
      title: 'Cashback 30% Koin GasPay',
      description: 'Maksimal Rp10.000 untuk top-up dan bayar ojek',
      category: 'DOMPET',
      discountType: 'percent',
      discountValue: 30,
      maxDiscount: 10000,
      minOrder: 20000,
      validUntilText: 'Hingga 25 Nov 2026',
      quota: 100,
      usedCount: 65,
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
      validUntilText: 'Hingga 10 Des 2026',
      quota: 80,
      usedCount: 18,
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

  /// Stream seluruh voucher untuk Admin (semua status: aktif & nonaktif)
  static Stream<List<VoucherModel>> streamAllVouchers() {
    return _vouchersCol
        .orderBy('createdAt', descending: true)
        .snapshots()
        .map((snapshot) {
      if (snapshot.docs.isEmpty) {
        return defaultVouchers;
      }
      return snapshot.docs
          .map((doc) => VoucherModel.fromMap(doc.data(), doc.id))
          .toList();
    });
  }

  static List<VoucherModel>? _cachedActiveVouchers;
  static DateTime? _cachedActiveVouchersAt;
  static const Duration _activeVoucherCacheTtl = Duration(minutes: 2);

  /// Ambil voucher aktif sekali via `.get()` dengan cache 2 menit (hemat kuota Firestore).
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
      final snapshot = await _vouchersCol.limit(50).get();
      if (snapshot.docs.isEmpty) {
        _cachedActiveVouchers = defaultVouchers;
      } else {
        final list = snapshot.docs
            .map((doc) => VoucherModel.fromMap(doc.data(), doc.id))
            .where((v) => v.isActive)
            .toList()
          ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
        _cachedActiveVouchers = list;
      }
      _cachedActiveVouchersAt = now;
      return _cachedActiveVouchers!;
    } catch (_) {
      return _cachedActiveVouchers ?? defaultVouchers;
    }
  }

  /// Stream voucher aktif untuk Mahasiswa di halaman Promo & Pesanan
  static Stream<List<VoucherModel>> streamActiveVouchers() {
    return _vouchersCol.snapshots().map((snapshot) {
      if (snapshot.docs.isEmpty) {
        return defaultVouchers;
      }
      final list = snapshot.docs
          .map((doc) => VoucherModel.fromMap(doc.data(), doc.id))
          .where((v) => v.isActive)
          .toList();
      list.sort((a, b) => b.createdAt.compareTo(a.createdAt));
      return list;
    });
  }

  /// Tambah voucher baru oleh Admin ke Firestore
  static Future<String> createVoucher(VoucherModel voucher) async {
    final docRef = await _vouchersCol.add(voucher.toMap());
    return docRef.id;
  }

  /// Update data voucher
  static Future<void> updateVoucher(VoucherModel voucher) async {
    await _vouchersCol
        .doc(voucher.id)
        .set(voucher.toMap(), SetOptions(merge: true));
  }

  /// Ubah status aktif/nonaktif voucher
  static Future<void> toggleVoucherStatus(String id, bool isActive) async {
    await _vouchersCol.doc(id).set({
      'isActive': isActive,
      'updatedAt': DateTime.now().toIso8601String(),
    }, SetOptions(merge: true));
  }

  /// Hapus voucher dari Firestore
  static Future<void> deleteVoucher(String id) async {
    await _vouchersCol.doc(id).delete();
  }

  /// Hitung nominal potongan voucher secara murni (tanpa I/O):
  /// - Return `0` jika [orderAmount] < [voucher.minOrder].
  /// - Jika `discountType == 'percent'`, dihitung persentase dan dibatasi `maxDiscount` bila ada.
  /// - Jika `discountType == 'fixed'`, langsung memakai `discountValue`.
  /// - Tidak pernah membuat tarif akhir di bawah Rp 1.000.
  static int calculateDiscount(VoucherModel voucher, int orderAmount) {
    if (orderAmount <= 0) return 0;
    if (voucher.minOrder > 0 && orderAmount < voucher.minOrder) return 0;
    int rawDiscount;
    if (voucher.discountType.toLowerCase() == 'percent') {
      rawDiscount = ((orderAmount * voucher.discountValue) / 100.0).round();
      if (voucher.maxDiscount > 0) {
        rawDiscount = math.min(rawDiscount, voucher.maxDiscount);
      }
    } else {
      rawDiscount = voucher.discountValue;
    }
    final maxAllowed = math.max(0, orderAmount - 1000);
    return rawDiscount.clamp(0, maxAllowed);
  }

  static CollectionReference<Map<String, dynamic>> _userClaimedCol(String uid) =>
      _firestore.collection('users').doc(uid).collection('claimed_vouchers');

  /// Stream daftar voucher yang sudah diklaim / dipakai milik user [uid].
  static Stream<List<ClaimedVoucherRecord>> streamUserClaimedVouchers(String uid) {
    return _userClaimedCol(uid).snapshots().map((snap) {
      final list = snap.docs
          .map((d) => ClaimedVoucherRecord.fromMap(d.data(), d.id))
          .toList()
        ..sort((a, b) => b.claimedAt.compareTo(a.claimedAt));
      return list;
    });
  }

  /// Ambil daftar voucher milik user [uid] sekali.
  static Future<List<ClaimedVoucherRecord>> fetchUserClaimedVouchers(String uid) async {
    try {
      final snap = await _userClaimedCol(uid).get();
      final list = snap.docs
          .map((d) => ClaimedVoucherRecord.fromMap(d.data(), d.id))
          .toList()
        ..sort((a, b) => b.claimedAt.compareTo(a.claimedAt));
      return list;
    } catch (_) {
      return const [];
    }
  }

  /// Klaim voucher untuk user [uid] secara atomik (hanya boleh 1× per voucher per user).
  static Future<VoucherClaimResult> claimVoucher({
    required String uid,
    required VoucherModel voucher,
  }) async {
    final claimRef = _userClaimedCol(uid).doc(voucher.id);
    final voucherRef = _vouchersCol.doc(voucher.id);
    final nowIso = DateTime.now().toIso8601String();
    try {
      return await _firestore.runTransaction<VoucherClaimResult>((tx) async {
        final existing = await tx.get(claimRef);
        if (existing.exists) {
          return VoucherClaimResult.alreadyClaimed;
        }
        final vSnap = await tx.get(voucherRef);
        if (vSnap.exists) {
          final vData = vSnap.data() ?? {};
          final quota = (vData['quota'] as num?)?.toInt() ?? 0;
          final used = (vData['usedCount'] as num?)?.toInt() ?? 0;
          if (quota > 0 && used >= quota) {
            return VoucherClaimResult.quotaExhausted;
          }
        }
        tx.set(claimRef, {
          'voucherId': voucher.id,
          'code': voucher.code,
          'title': voucher.title,
          'description': voucher.description,
          'category': voucher.category,
          'discountType': voucher.discountType,
          'discountValue': voucher.discountValue,
          'maxDiscount': voucher.maxDiscount,
          'minOrder': voucher.minOrder,
          'validUntilText': voucher.validUntilText,
          'status': 'claimed',
          'claimedAt': nowIso,
          'usedAt': null,
          'usedOrderId': null,
          'savedAmount': 0,
        });
        return VoucherClaimResult.claimed;
      });
    } catch (_) {
      return VoucherClaimResult.failed;
    }
  }

  /// Tandai voucher yang sudah diklaim menjadi `used` secara atomik saat pesanan dibuat,
  /// sehingga tidak bisa dipakai ulang pada pesanan berikutnya.
  static Future<bool> redeemClaimedVoucher({
    required String uid,
    required String voucherId,
    required String orderId,
    required int savedAmount,
  }) async {
    final claimRef = _userClaimedCol(uid).doc(voucherId);
    final voucherRef = _vouchersCol.doc(voucherId);
    final nowIso = DateTime.now().toIso8601String();
    try {
      return await _firestore.runTransaction<bool>((tx) async {
        final snap = await tx.get(claimRef);
        if (!snap.exists) return false;
        final data = snap.data() ?? {};
        if ((data['status'] ?? '').toString() == 'used') {
          return false;
        }
        final vSnap = await tx.get(voucherRef);
        tx.set(
          claimRef,
          {
            'status': 'used',
            'usedAt': nowIso,
            'usedOrderId': orderId,
            'savedAmount': savedAmount,
          },
          SetOptions(merge: true),
        );
        if (vSnap.exists) {
          final curUsed = (vSnap.data()?['usedCount'] as num?)?.toInt() ?? 0;
          tx.set(
            voucherRef,
            {'usedCount': curUsed + 1, 'updatedAt': nowIso},
            SetOptions(merge: true),
          );
        }
        return true;
      });
    } catch (_) {
      return false;
    }
  }

  /// Inisialisasi awal voucher default ke Firestore jika kosong
  static Future<void> seedDefaultVouchersIfEmpty() async {
    try {
      final snap = await _vouchersCol.limit(1).get();
      if (snap.docs.isEmpty) {
        final batch = _firestore.batch();
        for (final v in defaultVouchers) {
          final ref = _vouchersCol.doc(v.id);
          batch.set(ref, v.toMap(), SetOptions(merge: true));
        }
        await batch.commit();
      }
    } catch (_) {}
  }
}
