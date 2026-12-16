import 'dart:math' as math;
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../models/user_model.dart';
import 'notification_service.dart';
import 'rating_service.dart';
import 'wallet_service.dart';

/// Service untuk menangani alur perjalanan (Trip) dan kalkulasi keuangan
/// sesuai spesifikasi README GasKampus (Sistem Matching 3 Tier & Bagi Hasil).
class TripService {
  final FirebaseFirestore _db = FirebaseFirestore.instance;
  final FirebaseAuth _auth = FirebaseAuth.instance;

  String? get currentUid => _auth.currentUser?.uid;

  /// Stream order aktif yang sedang dijalankan oleh driver ini
  Stream<DocumentSnapshot<Map<String, dynamic>>?> streamActiveTrip(String driverId) {
    return _db
        .collection('orders')
        .where('driverId', isEqualTo: driverId)
        .where('status', whereIn: ['accepted', 'onPickup', 'arrived', 'onTrip'])
        .limit(1)
        .snapshots()
        .map((snap) => snap.docs.isNotEmpty ? snap.docs.first : null);
  }

  /// Stream daftar riwayat order untuk driver
  Stream<QuerySnapshot<Map<String, dynamic>>> streamDriverOrderHistory(String driverId) {
    return _db
        .collection('orders')
        .where('driverId', isEqualTo: driverId)
        .orderBy('createdAt', descending: true)
        .snapshots();
  }

  /// Stream order yang sedang mencari driver (status 'searching' atau 'pending')
  Stream<QuerySnapshot<Map<String, dynamic>>> streamAvailableOrders() {
    return _db
        .collection('orders')
        .where('status', whereIn: ['searching', 'pending'])
        .snapshots();
  }

  /// Driver menerima order (README Bagian 7 - Kunci Order & Match Tier 3)
  Future<void> acceptOrder({
    required String orderId,
    required String driverId,
    int matchTier = 3,
  }) async {
    final driverSnap = await _db.collection('users').doc(driverId).get();
    if (driverSnap.exists) {
      final driverData = driverSnap.data() ?? {};
      if (!UserModel.canDriverTakeOrders(driverData)) {
        throw Exception(
          'Akun driver Anda belum disetujui Admin sehingga belum bisa mengambil tumpangan.',
        );
      }
    }

    final now = DateTime.now().toIso8601String();
    final batch = _db.batch();

    // 1. Kunci order (gunakan merge agar order simulasi langsung terbuat di Firestore)
    final orderRef = _db.collection('orders').doc(orderId);
    batch.set(
      orderRef,
      {
        'orderId': orderId,
        'status': 'accepted',
        'driverId': driverId,
        'matchTier': matchTier,
        'acceptedAt': now,
        'updatedAt': now,
      },
      SetOptions(merge: true),
    );

    // 2. Tandai driver sedang aktif membawa order
    final userRef = _db.collection('users').doc(driverId);
    batch.set(
      userRef,
      {
        'activeOrderId': orderId,
        'updatedAt': now,
      },
      SetOptions(merge: true),
    );

    await batch.commit();

    await NotificationService.addNotification(
      uid: driverId,
      title: 'Pesanan Diterima',
      body: 'Anda menerima pesanan #$orderId. Segera menuju titik penjemputan penumpang.',
      type: 'order',
      relatedId: orderId,
    );
  }

  /// Update status perjalanan (accepted -> onPickup -> arrived -> onTrip)
  Future<void> updateTripStatus({
    required String orderId,
    required String status,
  }) async {
    final now = DateTime.now().toIso8601String();
    final data = <String, dynamic>{
      'orderId': orderId,
      'status': status,
      'updatedAt': now,
    };

    if (status == 'arrived') {
      data['arrivedAt'] = now;
    } else if (status == 'onTrip') {
      data['startedAt'] = now;
    }

    await _db.collection('orders').doc(orderId).set(data, SetOptions(merge: true));
  }

  /// Driver membatalkan pesanan (README Bagian 11)
  Future<void> cancelTripByDriver({
    required String orderId,
    required String driverId,
    required String reason,
  }) async {
    final now = DateTime.now().toIso8601String();
    final batch = _db.batch();

    // Kembalikan status order ke searching agar dicari driver lain
    final orderRef = _db.collection('orders').doc(orderId);
    batch.set(
      orderRef,
      {
        'status': 'searching',
        'driverId': null,
        'cancelReason': reason,
        'rejectedDrivers': FieldValue.arrayUnion([driverId]),
        'updatedAt': now,
      },
      SetOptions(merge: true),
    );

    // Bebaskan driver dari activeOrderId
    final userRef = _db.collection('users').doc(driverId);
    batch.set(
      userRef,
      {
        'activeOrderId': null,
        'updatedAt': now,
      },
      SetOptions(merge: true),
    );

    await batch.commit();

    await NotificationService.addNotification(
      uid: driverId,
      title: 'Pesanan Dibatalkan',
      body: 'Pesanan #$orderId dibatalkan ($reason) dan diteruskan ke driver lain.',
      type: 'order',
      relatedId: orderId,
    );
  }

  /// Selesaikan Perjalanan & Eksekusi Bagi Hasil / Pembayaran (README Bagian 10)
  ///
  /// Aturan Perhitungan Keuangan Driver Umum (Tier 3):
  /// - Komisi Platform: 15% dari total tarif final.
  /// - Pendapatan Bersih Driver: 85% dari tarif.
  ///
  /// KASUS A: Pembayaran GasPay / QRIS
  /// - Uang masuk ke sistem platform.
  /// - Saldo dompet driver (wallets/{driverId}) DITAMBAHKAN sebesar Pendapatan Bersih (85%).
  /// - Dicatat transaksi 'earning' (+Rp bersih).
  ///
  /// KASUS B: Pembayaran Tunai (Cash)
  /// - Penumpang membayar tunai 100% langsung ke tangan driver di tempat.
  /// - Komisi hak platform 15% DIPOTONG LANGSUNG dari saldo GasPay driver (wallets/{driverId}).
  /// - Dicatat transaksi 'commission' (-Rp komisi 15%).
  /// - Kalo misalnya
  Future<Map<String, dynamic>> completeTripAndProcessFinancials({
    required String orderId,
    required String driverId,
    required int fareAmount,
    required String paymentMethod,
    String? passengerId,
  }) async {
    final now = DateTime.now();
    final nowIso = now.toIso8601String();
    final todayKey = WalletService.todayDateKey(now);

    final orderRef = _db.collection('orders').doc(orderId);
    final driverRef = _db.collection('users').doc(driverId);
    final driverWalletRef = _db.collection('wallets').doc(driverId);

    String resolvedPassengerId = (passengerId ?? '').trim();
    bool didSettleNow = false;

    final settlement = await _db.runTransaction<DriverSettlement>((tx) async {
      final orderSnap = await tx.get(orderRef);
      final orderData = orderSnap.data() ?? <String, dynamic>{};

      final int effectiveFare =
          (orderData['fareAmount'] as num?)?.toInt() ?? fareAmount;
      final String effectivePayment =
          (orderData['paymentMethod'] ?? paymentMethod).toString();
      if (resolvedPassengerId.isEmpty) {
        resolvedPassengerId = (orderData['passengerId'] ?? '').toString().trim();
      }

      final driverSnap = await tx.get(driverRef);
      final driverData = driverSnap.data() ?? <String, dynamic>{};
      final String driverRole =
          (driverData['role'] ?? 'driver_umum').toString();

      final DriverSettlement calc = WalletService.calculateDriverSettlement(
        fareAmount: effectiveFare,
        driverRole: driverRole,
        paymentMethod: effectivePayment,
      );

      final bool alreadySettled = orderData['walletSettled'] == true;
      final bool alreadyCharged = orderData['walletCharged'] == true;

      final driverWalletSnap = await tx.get(driverWalletRef);
      final int curDriverBal =
          (driverWalletSnap.data()?['balance'] as num?)?.toInt() ?? 0;

      DocumentReference<Map<String, dynamic>>? passengerWalletRef;
      int curPassengerBal = 0;
      final bool shouldChargePassengerNow =
          !alreadySettled &&
          !alreadyCharged &&
          calc.isGasPay &&
          resolvedPassengerId.isNotEmpty &&
          effectiveFare > 0;
      if (shouldChargePassengerNow) {
        passengerWalletRef = _db.collection('wallets').doc(resolvedPassengerId);
        final pSnap = await tx.get(passengerWalletRef);
        curPassengerBal = (pSnap.data()?['balance'] as num?)?.toInt() ?? 0;
      }

      // 1. Update Order ke Completed (idempoten)
      tx.set(
        orderRef,
        {
          'orderId': orderId,
          'driverId': driverId,
          'status': 'completed',
          'paymentStatus': 'paid',
          'walletCharged': true,
          'walletSettled': true,
          'completedAt': nowIso,
          'fareAmount': effectiveFare,
          'commissionAmount': calc.commission,
          'netEarnings': calc.netEarnings,
          'paymentMethod': effectivePayment,
          'fareBreakdown': {
            'totalFare': effectiveFare,
            'platformCommission': calc.commission,
            'driverNetEarnings': calc.netEarnings,
            'matchTier': driverRole == 'driver_umum' ? 3 : 1,
            'tierLabel': driverRole == 'driver_umum'
                ? 'Tier 3 · Mitra Umum'
                : 'Tier 1 · Driver Mahasiswa',
          },
          'updatedAt': nowIso,
        },
        SetOptions(merge: true),
      );

      // 2. Update driver & dompet (hanya jika belum pernah diselesaikan)
      if (!alreadySettled) {
        didSettleNow = true;

        final prevTodayDate = (driverData['todayEarningsDate'] ?? '').toString();
        final prevTodayEarnings = prevTodayDate == todayKey
            ? ((driverData['todayEarnings'] as num?)?.toInt() ?? 0)
            : 0;

        tx.set(
          driverRef,
          {
            'activeOrderId': null,
            'totalTrips': FieldValue.increment(1),
            'todayEarnings': prevTodayEarnings + calc.netEarnings,
            'todayEarningsDate': todayKey,
            'updatedAt': nowIso,
          },
          SetOptions(merge: true),
        );

        tx.set(
          driverWalletRef,
          {
            'userId': driverId,
            'balance': curDriverBal + calc.driverWalletDelta,
            'updatedAt': nowIso,
          },
          SetOptions(merge: true),
        );

        if (effectiveFare > 0) {
          final pct = (calc.commissionRate * 100).round();
          final txRef = driverWalletRef.collection('transactions').doc();
          if (calc.isCash) {
            tx.set(txRef, {
              'transactionId': txRef.id,
              'walletId': driverId,
              'type': 'commission',
              'amount': calc.commission,
              'description':
                  'Potongan komisi platform $pct% order tunai #$orderId (Tarif Rp ${WalletService.formatRupiah(effectiveFare)})',
              'relatedOrderId': orderId,
              'createdAt': nowIso,
            });
          } else {
            tx.set(txRef, {
              'transactionId': txRef.id,
              'walletId': driverId,
              'type': 'earning',
              'amount': calc.netEarnings,
              'description':
                  'Pendapatan bersih trip $effectivePayment #$orderId (Tarif Rp ${WalletService.formatRupiah(effectiveFare)} - Komisi Rp ${WalletService.formatRupiah(calc.commission)})',
              'relatedOrderId': orderId,
              'createdAt': nowIso,
            });
          }
        }

        if (shouldChargePassengerNow && passengerWalletRef != null) {
          tx.set(
            passengerWalletRef,
            {
              'userId': resolvedPassengerId,
              'balance': math.max(0, curPassengerBal - effectiveFare),
              'updatedAt': nowIso,
            },
            SetOptions(merge: true),
          );
          final ptxRef = passengerWalletRef.collection('transactions').doc();
          tx.set(ptxRef, {
            'transactionId': ptxRef.id,
            'walletId': resolvedPassengerId,
            'type': 'payment',
            'amount': effectiveFare,
            'description': 'Pembayaran ojek kampus trip #$orderId',
            'relatedOrderId': orderId,
            'createdAt': nowIso,
          });
        }
      } else {
        tx.set(
          driverRef,
          {
            'activeOrderId': null,
            'updatedAt': nowIso,
          },
          SetOptions(merge: true),
        );
      }

      return calc;
    });

    if (didSettleNow) {
      final pct = (settlement.commissionRate * 100).round();
      await NotificationService.addNotification(
        uid: driverId,
        title: settlement.isCash
            ? 'Perjalanan Tunai Selesai'
            : 'Pendapatan Trip Masuk!',
        body: settlement.isCash
            ? 'Order #$orderId selesai (Tunai Rp ${WalletService.formatRupiah(settlement.fareAmount)}). Komisi platform $pct% sebesar Rp ${WalletService.formatRupiah(settlement.commission)} dipotong dari saldo GasPay.'
            : 'Order #$orderId selesai via $paymentMethod. Pendapatan bersih Rp ${WalletService.formatRupiah(settlement.netEarnings)} telah masuk ke saldo GasPay Anda.',
        type: 'earning',
        amount: settlement.netEarnings,
        relatedId: orderId,
      );
    }

    return {
      'totalFare': settlement.fareAmount,
      'commission': settlement.commission,
      'netEarnings': settlement.netEarnings,
      'isCash': settlement.isCash,
    };
  }

  /// Rating 2 Arah: Driver menilai penumpang (README Bagian 11)
  Future<void> submitPassengerReview({
    required String orderId,
    required String driverId,
    required String passengerName,
    required double rating,
    required List<String> tags,
    String? feedback,
    String? passengerId,
  }) async {
    final now = DateTime.now().toIso8601String();
    String targetUid = (passengerId ?? '').trim();
    if (targetUid.isEmpty) {
      try {
        final orderSnap = await _db.collection('orders').doc(orderId).get();
        targetUid = (orderSnap.data()?['passengerId'] ?? '').toString().trim();
      } catch (_) {}
    }

    if (targetUid.isNotEmpty) {
      await RatingService().rateUser(
        targetUid: targetUid,
        score: rating,
        orderId: orderId,
        raterRole: 'driver',
        note: feedback,
        tags: tags,
      );
      return;
    }

    final reviewRef = _db.collection('reviews').doc('rev_$orderId');
    await reviewRef.set({
      'orderId': orderId,
      'reviewerId': driverId,
      'reviewerRole': 'driver_umum',
      'targetName': passengerName,
      'rating': rating,
      'tags': tags,
      'feedback': feedback ?? '',
      'createdAt': now,
    });

    await _db.collection('orders').doc(orderId).set(
      {
        'driverRated': true,
        'driverRatedPassenger': true,
        'driverRatingValue': rating,
        'updatedAt': now,
      },
      SetOptions(merge: true),
    );
  }

  /// Buat pesanan simulasi di Firestore untuk pengetesan real-time
  Future<String> createSimulationOrder({
    required String passengerName,
    required String passengerPhone,
    required String fromAddress,
    required String toAddress,
    required String zone,
    required int fareAmount,
    required String paymentMethod,
    String? driverId,
  }) async {
    final now = DateTime.now().toIso8601String();
    final docRef = _db.collection('orders').doc();

    await docRef.set({
      'orderId': docRef.id,
      'passengerName': passengerName,
      'passengerPhone': passengerPhone,
      'passengerRole': 'mahasiswa',
      'pickupAddress': fromAddress,
      'dropoffAddress': toAddress,
      'destinationZoneId': zone,
      'fareAmount': fareAmount,
      'paymentMethod': paymentMethod,
      'status': driverId != null ? 'accepted' : 'searching',
      'driverId': driverId,
      'matchTier': 3,
      'distanceKm': 3.2,
      'createdAt': now,
      'updatedAt': now,
    });

    return docRef.id;
  }
}
