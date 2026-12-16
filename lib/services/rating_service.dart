import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

/// Service pengelolaan rating nyata berbasis Firestore untuk:
/// - Mahasiswa menilai Driver (GasRide / GasCar / GasMakan / GasTitip)
/// - Driver menilai Penumpang (Mahasiswa)
/// - Mahasiswa menilai Merchant (GasMakan)
///
/// Seluruh perhitungan rata-rata dilakukan secara atomik & idempoten
/// melalui transaksi Firestore agar tidak ada rating dummy ataupun dobel-hitung.
class RatingService {
  final FirebaseFirestore _db = FirebaseFirestore.instance;

  /// Mengonversi pilihan mood wajah GasKampus ke skor bintang 1.0 - 5.0.
  static double moodToScore(String moodName) {
    switch (moodName.toLowerCase().trim()) {
      case 'happy':
        return 5.0;
      case 'neutral':
        return 3.5;
      case 'sad':
        return 2.0;
      default:
        return 5.0;
    }
  }

  /// Format tampilan rating agar akun/toko yang belum pernah dinilai
  /// tidak menampilkan angka dummy (seperti `4.9` atau `5.0`).
  static String formatDisplay(double rating, {String emptyLabel = 'Baru'}) {
    if (rating <= 0) return emptyLabel;
    return rating.toStringAsFixed(1);
  }

  /// Menghitung rata-rata rating baru (dibulatkan 1 angka di belakang koma).
  static ({double newAverage, int newCount}) computeNewAverage({
    required double currentAverage,
    required int currentCount,
    required double addedRating,
  }) {
    final clamped = addedRating.clamp(1.0, 5.0).toDouble();
    final effectiveCount =
        currentCount > 0 ? currentCount : (currentAverage > 0 ? 1 : 0);
    if (effectiveCount == 0 || currentAverage <= 0) {
      return (
        newAverage: (clamped * 10).round() / 10.0,
        newCount: 1,
      );
    }
    final nextCount = effectiveCount + 1;
    final rawAvg = ((currentAverage * effectiveCount) + clamped) / nextCount;
    final rounded = ((rawAvg * 10).round() / 10.0).clamp(1.0, 5.0);
    return (newAverage: rounded, newCount: nextCount);
  }

  bool _isRemoteOrderId(String orderId) {
    final trimmed = orderId.trim();
    return trimmed.isNotEmpty &&
        !trimmed.startsWith('local_') &&
        !trimmed.startsWith('food_') &&
        !trimmed.startsWith('ride_');
  }

  /// Simpan rating nyata untuk user (Driver atau Mahasiswa) dan perbarui
  /// `users/{targetUid}.rating` serta `users/{targetUid}.ratingCount` secara atomik.
  Future<double?> rateUser({
    required String targetUid,
    required double score,
    required String orderId,
    required String raterRole, // 'mahasiswa' | 'driver'
    String? note,
    List<String> tags = const [],
  }) async {
    final cleanTarget = targetUid.trim();
    if (cleanTarget.isEmpty) return null;

    final clampedScore = score.clamp(1.0, 5.0).toDouble();
    final now = DateTime.now().toIso8601String();
    final raterUid = FirebaseAuth.instance.currentUser?.uid ?? '';
    final targetRef = _db.collection('users').doc(cleanTarget);
    final bool hasOrder = _isRemoteOrderId(orderId);
    final orderRef = hasOrder ? _db.collection('orders').doc(orderId) : null;
    final String flagField = raterRole == 'mahasiswa'
        ? 'passengerRatedDriver'
        : 'driverRatedPassenger';
    final String valueField = raterRole == 'mahasiswa'
        ? 'passengerRatingValue'
        : 'driverRatingValue';

    return _db.runTransaction<double?>((tx) async {
      if (orderRef != null) {
        final orderSnap = await tx.get(orderRef);
        if (orderSnap.exists && orderSnap.data()?[flagField] == true) {
          final existingSnap = await tx.get(targetRef);
          return (existingSnap.data()?['rating'] as num?)?.toDouble();
        }
      }

      final targetSnap = await tx.get(targetRef);
      final targetData = targetSnap.data() ?? <String, dynamic>{};
      final curAvg = (targetData['rating'] as num?)?.toDouble() ?? 0.0;
      final curCount = (targetData['ratingCount'] as num?)?.toInt() ?? 0;

      final next = computeNewAverage(
        currentAverage: curAvg,
        currentCount: curCount,
        addedRating: clampedScore,
      );

      tx.set(
        targetRef,
        {
          'rating': next.newAverage,
          'ratingCount': next.newCount,
          'updatedAt': now,
        },
        SetOptions(merge: true),
      );

      if (orderRef != null) {
        tx.set(
          orderRef,
          {
            flagField: true,
            valueField: clampedScore,
            'updatedAt': now,
          },
          SetOptions(merge: true),
        );
      }

      final reviewRef = _db.collection('reviews').doc();
      tx.set(reviewRef, {
        'orderId': orderId,
        'reviewerId': raterUid,
        'reviewerRole': raterRole,
        'targetType': 'user',
        'targetId': cleanTarget,
        'rating': clampedScore,
        'note': (note ?? '').trim(),
        'tags': tags,
        'createdAt': now,
      });

      return next.newAverage;
    });
  }

  /// Simpan rating nyata untuk Merchant (`merchants/{merchantId}`) secara atomik
  /// saat pesanan makanan selesai.
  Future<double?> rateMerchant({
    required String merchantId,
    required double score,
    required String orderId,
    String? note,
  }) async {
    final cleanMerchant = merchantId.trim();
    if (cleanMerchant.isEmpty) return null;

    final clampedScore = score.clamp(1.0, 5.0).toDouble();
    final now = DateTime.now().toIso8601String();
    final raterUid = FirebaseAuth.instance.currentUser?.uid ?? '';
    final merchantRef = _db.collection('merchants').doc(cleanMerchant);
    final bool hasOrder = _isRemoteOrderId(orderId);
    final orderRef = hasOrder ? _db.collection('orders').doc(orderId) : null;

    return _db.runTransaction<double?>((tx) async {
      if (orderRef != null) {
        final orderSnap = await tx.get(orderRef);
        if (orderSnap.exists && orderSnap.data()?['merchantRated'] == true) {
          final existingSnap = await tx.get(merchantRef);
          return (existingSnap.data()?['rating'] as num?)?.toDouble();
        }
      }

      final mSnap = await tx.get(merchantRef);
      final mData = mSnap.data() ?? <String, dynamic>{};
      final curAvg = (mData['rating'] as num?)?.toDouble() ?? 0.0;
      final curCount = (mData['ratingCount'] as num?)?.toInt() ?? 0;

      final next = computeNewAverage(
        currentAverage: curAvg,
        currentCount: curCount,
        addedRating: clampedScore,
      );

      tx.set(
        merchantRef,
        {
          'rating': next.newAverage,
          'ratingCount': next.newCount,
          'updatedAt': now,
        },
        SetOptions(merge: true),
      );

      if (orderRef != null) {
        tx.set(
          orderRef,
          {
            'merchantRated': true,
            'merchantRatingValue': clampedScore,
            'updatedAt': now,
          },
          SetOptions(merge: true),
        );
      }

      final reviewRef = _db.collection('reviews').doc();
      tx.set(reviewRef, {
        'orderId': orderId,
        'reviewerId': raterUid,
        'reviewerRole': 'mahasiswa',
        'targetType': 'merchant',
        'targetId': cleanMerchant,
        'rating': clampedScore,
        'note': (note ?? '').trim(),
        'createdAt': now,
      });

      return next.newAverage;
    });
  }
}

