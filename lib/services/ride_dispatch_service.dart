import 'dart:math' as math;
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:latlong2/latlong.dart';
import '../models/user_model.dart';
import 'map_route_service.dart';
import 'notification_service.dart';
import 'wallet_service.dart';

class _DriverCandidate {
  final String uid;
  final String name;
  final String role;
  final double? distanceMeters;
  final String vehicleBrand;
  final String vehiclePlate;

  const _DriverCandidate({
    required this.uid,
    required this.name,
    required this.role,
    required this.distanceMeters,
    required this.vehicleBrand,
    required this.vehiclePlate,
  });

  bool get isStudentDriver => role == 'driver_kampus';
  bool get isGeneralDriver => role == 'driver_umum';
}

/// Service pencocokan driver real-time untuk pesanan Antar (tanpa data dummy).
/// Menggunakan heartbeat `lastSeenAt` agar akun driver lama / tab yang sudah ditutup
/// TIDAK mencuri pesanan dari driver yang sedang aktif membuka aplikasi sekarang.
///
/// Urutan prioritas matching:
/// 1. Driver Mahasiswa (`driver_kampus`) online & aktif saat ini, terdekat (<= 3 km)
/// 2. Jika tidak ada, Driver Umum (`driver_umum`) online & aktif saat ini, terdekat (<= 3 km)
/// 3. Jika tidak ada yang terdekat, masuk ke Driver aktif saat ini manapun
///    (Mahasiswa aktif lalu Umum aktif)
/// 4. Jika belum ada heartbeat driver / melewati timeout 15 detik -> order terbuka
///    otomatis ke semua driver aktif online (Mahasiswa maupun Umum).
class RideDispatchService {
  static const double _nearbyRadiusMeters = 3000.0;
  static const int presenceFreshSeconds = 240;
  static const int offerTimeoutSeconds = 15;
  static const int _minPresenceWriteIntervalSeconds = 45;

  static final Map<String, DateTime> _lastPresenceWriteAt = {};
  static final Map<String, bool> _lastPresenceOnlineState = {};

  final FirebaseFirestore _db = FirebaseFirestore.instance;

  /// Cek apakah driver benar-benar sedang online aktif sekarang (heartbeat <= 90 detik).
  static bool isDriverPresenceFresh(Map<String, dynamic> data) {
    if (data['isOnline'] != true) return false;
    final raw = (data['lastSeenAt'] ?? '').toString().trim();
    if (raw.isEmpty) return false;
    final seen = DateTime.tryParse(raw);
    if (seen == null) return false;
    return DateTime.now().difference(seen).inSeconds <= presenceFreshSeconds;
  }

  /// Cek apakah sebuah pesanan antar layak ditampilkan & memunculkan notifikasi
  /// ke driver dengan [driverUid] saat ini.
  static bool isOfferOpenForDriver(
    Map<String, dynamic> data,
    String driverUid,
  ) {
    final st = (data['status'] ?? '').toString();
    if (st != 'searching' && st != 'pending') return false;

    final assignedDriver = (data['driverId'] ?? '').toString().trim();
    if (assignedDriver.isNotEmpty) return false;

    final rejected = (data['rejectedDrivers'] as List?)
            ?.map((e) => e.toString())
            .toList() ??
        const <String>[];
    if (rejected.contains(driverUid)) return false;

    final offeredTo = (data['offeredDriverId'] ?? '').toString().trim();
    // 1. Ditargetkan langsung ke driver ini, atau terbuka untuk semua driver aktif
    if (offeredTo.isEmpty || offeredTo == driverUid) return true;

    // 2. Jika target sebelumnya tidak merespons > 15 detik, otomatis terbuka
    //    ke driver aktif lain agar tidak macet.
    final offeredAt = DateTime.tryParse((data['offeredAt'] ?? '').toString());
    if (offeredAt != null &&
        DateTime.now().difference(offeredAt).inSeconds >= offerTimeoutSeconds) {
      return true;
    }
    return false;
  }

  /// Sinkronisasi status online + heartbeat `lastSeenAt` + lokasi GPS driver
  /// ke Firestore `users/{uid}` agar sistem dispatch mendeteksi driver aktif real-time.
  ///
  /// PENTING: Hanya memperbarui status kehadiran & koordinat GPS, TIDAK PERNAH
  /// menimpa `role`, `name`, atau data kendaraan milik user — serta memvalidasi
  /// [driverUid] agar pergantian akun/tab tidak pernah menimpa profil akun lain.
  Future<void> syncDriverPresence({
    required bool isOnline,
    bool canTakeOrders = true,
    LatLng? position,
    String? driverUid,
    String? role,
    String? name,
    String? vehicleBrand,
    String? vehiclePlate,
    bool force = false,
  }) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;
    if (driverUid != null && driverUid.isNotEmpty && user.uid != driverUid) {
      return;
    }
    final effectiveOnline = isOnline && canTakeOrders;
    final nowDt = DateTime.now();
    final lastWrite = _lastPresenceWriteAt[user.uid];
    final lastOnline = _lastPresenceOnlineState[user.uid];

    // Guard keras anti-spam kuota Firestore: abaikan write berulang dalam <25 detik
    // selama status online tidak berubah dan tidak dipaksa (force).
    if (!force &&
        lastWrite != null &&
        lastOnline == effectiveOnline &&
        nowDt.difference(lastWrite).inSeconds < _minPresenceWriteIntervalSeconds) {
      return;
    }
    _lastPresenceWriteAt[user.uid] = nowDt;
    _lastPresenceOnlineState[user.uid] = effectiveOnline;

    final now = nowDt.toIso8601String();
    final payload = <String, dynamic>{
      'isOnline': effectiveOnline,
      'lastSeenAt': now,
      'updatedAt': now,
      if (position != null) 'lastLat': position.latitude,
      if (position != null) 'lastLng': position.longitude,
    };
    try {
      await _db
          .collection('users')
          .doc(user.uid)
          .set(payload, SetOptions(merge: true));
    } catch (_) {}
  }

  /// Stream pesanan aktif (belum selesai/batal) untuk panel driver.
  /// Menggunakan filter single-field `whereIn` pada `status` agar tidak memerlukan
  /// composite index dan TIDAK pernah membaca ulang riwayat pesanan lama.
  Stream<QuerySnapshot<Map<String, dynamic>>> streamRideOrders() {
    return _db
        .collection('orders')
        .where(
          'status',
          whereIn: const [
            'pending',
            'searching',
            'accepted',
            'onPickup',
            'arrived',
            'onTrip',
          ],
        )
        .limit(30)
        .snapshots();
  }

  /// Menentukan dan menawarkan pesanan antar ke driver online yang benar-benar aktif sekarang:
  /// 1) Driver Mahasiswa terdekat -> 2) Driver Umum terdekat -> 3) Driver aktif lainnya.
  Future<Map<String, dynamic>> dispatchRideOrder({
    required String orderId,
    required LatLng pickupPos,
    List<String> excludedDriverIds = const [],
  }) async {
    final now = DateTime.now().toIso8601String();
    try {
      final snap = await _db
          .collection('users')
          .where('isOnline', isEqualTo: true)
          .get();

      final candidates = <_DriverCandidate>[];
      for (final doc in snap.docs) {
        if (excludedDriverIds.contains(doc.id)) continue;
        final data = doc.data();
        final role = (data['role'] ?? '').toString();
        if (role != 'driver_kampus' && role != 'driver_umum') continue;

        // Hanya pilih driver yang aktif, sudah disetujui Admin, dan heartbeat segar
        if (!isDriverPresenceFresh(data)) continue;
        if (!UserModel.canDriverTakeOrders(data)) continue;

        final activeOrderId = (data['activeOrderId'] ?? '').toString().trim();
        if (activeOrderId.isNotEmpty && activeOrderId != orderId) continue;

        final lat = (data['lastLat'] as num?)?.toDouble();
        final lng = (data['lastLng'] as num?)?.toDouble();
        final double? dist = (lat != null && lng != null)
            ? MapRouteService.distanceInMeters(pickupPos, LatLng(lat, lng))
            : null;

        final profile = (data['driverProfile'] as Map<String, dynamic>?) ?? {};
        candidates.add(
          _DriverCandidate(
            uid: doc.id,
            name: (data['name'] ?? 'Driver GasKampus').toString(),
            role: role,
            distanceMeters: dist,
            vehicleBrand: (data['vehicleBrand'] ??
                    profile['vehicleBrand'] ??
                    'Motor Kampus')
                .toString(),
            vehiclePlate:
                (data['vehiclePlate'] ?? profile['vehiclePlate'] ?? '-')
                    .toString(),
          ),
        );
      }

      int byDistance(_DriverCandidate a, _DriverCandidate b) {
        final da = a.distanceMeters ?? double.infinity;
        final db = b.distanceMeters ?? double.infinity;
        return da.compareTo(db);
      }

      // Prioritas 1: Driver Mahasiswa terdekat (<= 3 km)
      final nearbyStudents = candidates
          .where(
            (c) =>
                c.isStudentDriver &&
                c.distanceMeters != null &&
                c.distanceMeters! <= _nearbyRadiusMeters,
          )
          .toList()
        ..sort(byDistance);

      // Prioritas 2: Driver Umum terdekat (<= 3 km)
      final nearbyGeneral = candidates
          .where(
            (c) =>
                c.isGeneralDriver &&
                c.distanceMeters != null &&
                c.distanceMeters! <= _nearbyRadiusMeters,
          )
          .toList()
        ..sort(byDistance);

      // Prioritas 3: Semua driver aktif/online saat ini (Mahasiswa dulu lalu Umum)
      final activeStudents =
          candidates.where((c) => c.isStudentDriver).toList()..sort(byDistance);
      final activeGeneral =
          candidates.where((c) => c.isGeneralDriver).toList()..sort(byDistance);

      _DriverCandidate? chosen;
      String tierLabel;

      if (nearbyStudents.isNotEmpty) {
        chosen = nearbyStudents.first;
        tierLabel = 'Driver Mahasiswa Terdekat';
      } else if (nearbyGeneral.isNotEmpty) {
        chosen = nearbyGeneral.first;
        tierLabel = 'Driver Umum Terdekat';
      } else if (activeStudents.isNotEmpty) {
        chosen = activeStudents.first;
        tierLabel = 'Driver Mahasiswa Aktif';
      } else if (activeGeneral.isNotEmpty) {
        chosen = activeGeneral.first;
        tierLabel = 'Driver Umum Aktif';
      } else {
        tierLabel = 'Menunggu Driver Aktif Online';
      }

      final update = <String, dynamic>{
        'status': 'searching',
        'offeredDriverId': chosen?.uid,
        'offeredDriverName': chosen?.name,
        'offeredDriverRole': chosen?.role,
        'offeredDistanceKm': chosen?.distanceMeters != null
            ? double.parse((chosen!.distanceMeters! / 1000.0).toStringAsFixed(2))
            : null,
        'dispatchTierLabel': tierLabel,
        'offeredAt': now,
        'updatedAt': now,
      };

      await _db
          .collection('orders')
          .doc(orderId)
          .set(update, SetOptions(merge: true));

      return update;
    } catch (_) {
      return {
        'status': 'searching',
        'offeredDriverId': null,
        'dispatchTierLabel': 'Menunggu Driver Aktif Online',
      };
    }
  }

  /// Eskalasi otomatis bila driver yang ditawari tidak merespons > 15 detik:
  /// teruskan ke driver berikutnya atau buka ke semua driver aktif online.
  Future<void> escalateIfTimedOut({
    required String orderId,
    required LatLng pickupPos,
  }) async {
    try {
      final ref = _db.collection('orders').doc(orderId);
      final snap = await ref.get();
      if (!snap.exists) return;
      final data = snap.data() ?? {};
      final st = (data['status'] ?? '').toString();
      final driverId = (data['driverId'] ?? '').toString().trim();
      if ((st != 'searching' && st != 'pending') || driverId.isNotEmpty) return;

      final offeredTo = (data['offeredDriverId'] ?? '').toString().trim();
      final offeredAt = DateTime.tryParse((data['offeredAt'] ?? '').toString());
      final isExpired = offeredAt == null ||
          DateTime.now().difference(offeredAt).inSeconds >= offerTimeoutSeconds;
      if (!isExpired) return;

      final excluded = (data['rejectedDrivers'] as List?)
              ?.map((e) => e.toString())
              .toList() ??
          <String>[];
      if (offeredTo.isNotEmpty && !excluded.contains(offeredTo)) {
        excluded.add(offeredTo);
      }

      await dispatchRideOrder(
        orderId: orderId,
        pickupPos: pickupPos,
        excludedDriverIds: excluded,
      );
    } catch (_) {}
  }

  /// Driver menyetujui pesanan antar secara atomik (mencegah diambil 2 driver).
  /// Status langsung berubah ke `onPickup` (driver menjemput user).
  Future<bool> acceptRideOrder({
    required String orderId,
    required String driverId,
    required String driverName,
    required String driverRole,
    required String vehicleBrand,
    required String vehiclePlate,
    LatLng? driverPos,
  }) async {
    final now = DateTime.now().toIso8601String();
    final orderRef = _db.collection('orders').doc(orderId);
    final driverRef = _db.collection('users').doc(driverId);

    String acceptedServiceType = 'antar';
    final accepted = await _db.runTransaction<bool>((tx) async {
      final driverSnap = await tx.get(driverRef);
      if (driverSnap.exists) {
        final driverData = driverSnap.data() ?? {};
        if (!UserModel.canDriverTakeOrders(driverData)) {
          return false;
        }
      }

      final snap = await tx.get(orderRef);
      if (!snap.exists) return false;
      final data = snap.data() ?? {};
      final currentDriverId = (data['driverId'] ?? '').toString().trim();
      final status = (data['status'] ?? '').toString();
      acceptedServiceType = (data['serviceType'] ?? 'antar').toString();
      if (currentDriverId.isNotEmpty ||
          (status != 'searching' && status != 'pending')) {
        return false;
      }

      tx.set(
        orderRef,
        {
          'status': 'onPickup',
          'driverId': driverId,
          'driverName': driverName,
          'driverRole': driverRole,
          'driverVehicle': vehicleBrand,
          'driverPlate': vehiclePlate,
          if (driverPos != null) 'driverLat': driverPos.latitude,
          if (driverPos != null) 'driverLng': driverPos.longitude,
          'offeredDriverId': null,
          'acceptedAt': now,
          'updatedAt': now,
        },
        SetOptions(merge: true),
      );

      tx.set(
        driverRef,
        {
          'activeOrderId': orderId,
          'updatedAt': now,
        },
        SetOptions(merge: true),
      );
      return true;
    });

    if (accepted) {
      final isTitip = acceptedServiceType == 'titip';
      try {
        await NotificationService.addNotification(
          uid: driverId,
          title: isTitip ? 'Pesanan GasTitip Diterima' : 'Pesanan Antar Diterima',
          body: isTitip
              ? 'Anda mengambil pesanan Titip Barang #$orderId. Segera menuju lokasi pengambilan barang.'
              : 'Anda mengambil pesanan antar #$orderId. Segera jemput penumpang di titik pickup.',
          type: 'order',
          relatedId: orderId,
        );
      } catch (_) {}
    }
    return accepted;
  }

  /// Driver menolak pesanan antar -> otomatis diteruskan ke driver terdekat/aktif berikutnya.
  Future<void> declineRideOrder({
    required String orderId,
    required String driverId,
  }) async {
    final now = DateTime.now().toIso8601String();
    final orderRef = _db.collection('orders').doc(orderId);
    final snap = await orderRef.get();
    if (!snap.exists) return;
    final data = snap.data() ?? {};

    final existingRejected = (data['rejectedDrivers'] as List?)
            ?.map((e) => e.toString())
            .toList() ??
        <String>[];
    if (!existingRejected.contains(driverId)) {
      existingRejected.add(driverId);
    }

    await orderRef.set({
      'rejectedDrivers': existingRejected,
      'offeredDriverId': null,
      'updatedAt': now,
    }, SetOptions(merge: true));

    final pickupLat = (data['pickupLat'] as num?)?.toDouble();
    final pickupLng = (data['pickupLng'] as num?)?.toDouble();
    final pickupPos = (pickupLat != null && pickupLng != null)
        ? LatLng(pickupLat, pickupLng)
        : MapRouteService.defaultDriverSpawn;

    await dispatchRideOrder(
      orderId: orderId,
      pickupPos: pickupPos,
      excludedDriverIds: existingRejected,
    );
  }

  /// Driver menandai sudah tiba di lokasi penjemputan user.
  Future<void> markArrivedAtPickup(String orderId) async {
    final now = DateTime.now().toIso8601String();
    await _db.collection('orders').doc(orderId).set({
      'status': 'arrived',
      'arrivedAt': now,
      'updatedAt': now,
    }, SetOptions(merge: true));
  }

  /// Driver mulai mengantar user menuju lokasi tujuan.
  Future<void> startRideToDestination(String orderId) async {
    final now = DateTime.now().toIso8601String();
    await _db.collection('orders').doc(orderId).set({
      'status': 'onTrip',
      'startedAt': now,
      'updatedAt': now,
    }, SetOptions(merge: true));
  }

  /// Driver menyelesaikan pengantaran saat sudah sampai di tujuan user.
  /// Sekaligus mengeksekusi penyelesaian keuangan secara atomik & idempoten:
  /// - Memastikan pembayaran GasPay penumpang sudah terpotong (tanpa dobel potong)
  /// - Menambahkan pendapatan bersih driver ke `wallets/{driverId}` (atau memotong komisi jika Tunai)
  /// - Mencatat mutasi di `wallets/{driverId}/transactions` & memperbarui `todayEarnings` / `totalTrips`
  /// - Mengirim notifikasi nyata ke driver dan penumpang.
  Future<DriverSettlement> completeRideOrder({
    required String orderId,
    required String driverId,
  }) async {
    final now = DateTime.now();
    final nowIso = now.toIso8601String();
    final todayKey = WalletService.todayDateKey(now);

    final orderRef = _db.collection('orders').doc(orderId);
    final driverRef = _db.collection('users').doc(driverId);
    final driverWalletRef = _db.collection('wallets').doc(driverId);

    String passengerId = '';
    String destinationLabel = 'tujuan';
    String serviceType = 'antar';
    bool didSettleNow = false;

    final settlement = await _db.runTransaction<DriverSettlement>((tx) async {
      final orderSnap = await tx.get(orderRef);
      final orderData = orderSnap.data() ?? <String, dynamic>{};

      final int fareAmount = (orderData['fareAmount'] as num?)?.toInt() ?? 0;
      final String paymentMethod =
          (orderData['paymentMethod'] ?? 'GasPay').toString();
      final String orderDriverRole =
          (orderData['driverRole'] ?? '').toString().trim();
      serviceType = (orderData['serviceType'] ?? 'antar').toString();
      passengerId = (orderData['passengerId'] ?? '').toString().trim();
      destinationLabel =
          (orderData['destinationAddress'] ??
                  orderData['dropoffAddress'] ??
                  'tujuan')
              .toString();

      final driverSnap = await tx.get(driverRef);
      final driverData = driverSnap.data() ?? <String, dynamic>{};
      final String resolvedRole = orderDriverRole.isNotEmpty
          ? orderDriverRole
          : (driverData['role'] ?? 'driver_umum').toString();

      final DriverSettlement calc = WalletService.calculateDriverSettlement(
        fareAmount: fareAmount,
        driverRole: resolvedRole,
        paymentMethod: paymentMethod,
      );

      final bool alreadySettled = orderData['walletSettled'] == true;
      final bool alreadyCharged = orderData['walletCharged'] == true;

      // Baca dompet driver (dan dompet penumpang bila belum terpotong saat pesan)
      final driverWalletSnap = await tx.get(driverWalletRef);
      final int curDriverBal =
          (driverWalletSnap.data()?['balance'] as num?)?.toInt() ?? 0;

      DocumentReference<Map<String, dynamic>>? passengerWalletRef;
      int curPassengerBal = 0;
      final bool shouldChargePassengerNow =
          !alreadySettled &&
          !alreadyCharged &&
          calc.isGasPay &&
          passengerId.isNotEmpty &&
          fareAmount > 0;
      if (shouldChargePassengerNow) {
        passengerWalletRef = _db.collection('wallets').doc(passengerId);
        final passengerWalletSnap = await tx.get(passengerWalletRef);
        curPassengerBal =
            (passengerWalletSnap.data()?['balance'] as num?)?.toInt() ?? 0;
      }

      // 1. Perbarui dokumen order
      tx.set(
        orderRef,
        {
          'status': 'completed',
          'paymentStatus': 'paid',
          'walletCharged': true,
          'walletSettled': true,
          'commissionAmount': calc.commission,
          'netEarnings': calc.netEarnings,
          'completedAt': nowIso,
          'updatedAt': nowIso,
        },
        SetOptions(merge: true),
      );

      // 2. Eksekusi dompet & statistik driver (hanya sekali / idempoten)
      if (!alreadySettled) {
        didSettleNow = true;

        final prevTodayDate = (driverData['todayEarningsDate'] ?? '').toString();
        final prevTodayEarnings = prevTodayDate == todayKey
            ? ((driverData['todayEarnings'] as num?)?.toInt() ?? 0)
            : 0;
        final nextTodayEarnings = prevTodayEarnings + calc.netEarnings;

        tx.set(
          driverRef,
          {
            'activeOrderId': null,
            'totalTrips': FieldValue.increment(1),
            'todayEarnings': nextTodayEarnings,
            'todayEarningsDate': todayKey,
            'updatedAt': nowIso,
          },
          SetOptions(merge: true),
        );

        final int nextDriverBal = curDriverBal + calc.driverWalletDelta;
        tx.set(
          driverWalletRef,
          {
            'userId': driverId,
            'balance': nextDriverBal,
            'updatedAt': nowIso,
          },
          SetOptions(merge: true),
        );

        if (fareAmount > 0) {
          final driverTxRef = driverWalletRef.collection('transactions').doc();
          final int pct = (calc.commissionRate * 100).round();
          if (calc.isCash) {
            tx.set(driverTxRef, {
              'transactionId': driverTxRef.id,
              'walletId': driverId,
              'type': 'commission',
              'amount': calc.commission,
              'description':
                  'Komisi platform $pct% trip tunai ke $destinationLabel (Tarif Rp ${WalletService.formatRupiah(fareAmount)})',
              'relatedOrderId': orderId,
              'createdAt': nowIso,
            });
          } else {
            tx.set(driverTxRef, {
              'transactionId': driverTxRef.id,
              'walletId': driverId,
              'type': 'earning',
              'amount': calc.netEarnings,
              'description':
                  'Pendapatan bersih trip $paymentMethod ke $destinationLabel (Tarif Rp ${WalletService.formatRupiah(fareAmount)} - Komisi $pct% Rp ${WalletService.formatRupiah(calc.commission)})',
              'relatedOrderId': orderId,
              'createdAt': nowIso,
            });
          }
        }

        if (shouldChargePassengerNow && passengerWalletRef != null) {
          final int nextPassengerBal = math.max(0, curPassengerBal - fareAmount);
          tx.set(
            passengerWalletRef,
            {
              'userId': passengerId,
              'balance': nextPassengerBal,
              'updatedAt': nowIso,
            },
            SetOptions(merge: true),
          );
          final pTxRef = passengerWalletRef.collection('transactions').doc();
          tx.set(pTxRef, {
            'transactionId': pTxRef.id,
            'walletId': passengerId,
            'type': 'payment',
            'amount': fareAmount,
            'description': 'Pembayaran perjalanan antar ke $destinationLabel',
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
      final int pct = (settlement.commissionRate * 100).round();
      final isTitip = serviceType == 'titip';
      final labelTrip = isTitip ? 'GasTitip' : 'Trip';
      try {
        await NotificationService.addNotification(
          uid: driverId,
          title: settlement.isCash
              ? (isTitip ? 'GasTitip Tunai Selesai' : 'Perjalanan Tunai Selesai')
              : (isTitip ? 'Pendapatan GasTitip Masuk!' : 'Pendapatan Trip Masuk!'),
          body: settlement.isCash
              ? '$labelTrip ke $destinationLabel selesai (Tunai Rp ${WalletService.formatRupiah(settlement.fareAmount)}). Komisi $pct% (Rp ${WalletService.formatRupiah(settlement.commission)}) dipotong dari saldo GasPay.'
              : '$labelTrip ke $destinationLabel selesai via GasPay. Pendapatan bersih Rp ${WalletService.formatRupiah(settlement.netEarnings)} masuk ke dompet GasPay Anda.',
          type: 'earning',
          amount: settlement.netEarnings,
          relatedId: orderId,
        );
      } catch (_) {}

      if (passengerId.isNotEmpty) {
        try {
          await NotificationService.addNotification(
            uid: passengerId,
            title: isTitip ? 'Pesanan GasTitip Selesai' : 'Perjalanan Selesai',
            body: isTitip
                ? 'Barang titipan Anda telah sampai di $destinationLabel. Tarif Rp ${WalletService.formatRupiah(settlement.fareAmount)}.'
                : 'Anda telah tiba di $destinationLabel. Tarif Rp ${WalletService.formatRupiah(settlement.fareAmount)}.',
            type: 'order',
            amount: settlement.fareAmount,
            relatedId: orderId,
          );
        } catch (_) {}
      }
    }

    return settlement;
  }

  /// Penumpang membatalkan pesanan antar (saat mencari driver atau sebelum berangkat).
  /// Menyimpan `cancelReason` ke Firestore, melepas `activeOrderId` driver jika sudah
  /// terhubung, dan otomatis mengembalikan (refund) saldo GasPay bila sudah terpotong.
  Future<bool> cancelRideOrderByPassenger(
    String orderId, {
    String? reason,
  }) async {
    final now = DateTime.now().toIso8601String();
    final orderRef = _db.collection('orders').doc(orderId);
    final cleanReason = (reason != null && reason.trim().isNotEmpty)
        ? reason.trim()
        : 'Dibatalkan oleh penumpang';

    String refundUid = '';
    int refundAmount = 0;
    String assignedDriverId = '';
    String destLabel = 'tujuan';

    await _db.runTransaction<void>((tx) async {
      final snap = await tx.get(orderRef);
      if (!snap.exists) return;
      final data = snap.data() ?? {};
      final status = (data['status'] ?? '').toString();
      if (status == 'completed' || status == 'cancelled') return;

      final bool charged = data['walletCharged'] == true;
      final bool refunded = data['walletRefunded'] == true;
      final int fare = (data['fareAmount'] as num?)?.toInt() ?? 0;
      final String pUid = (data['passengerId'] ?? '').toString().trim();
      final String dUid = (data['driverId'] ?? '').toString().trim();
      final String payMethod = (data['paymentMethod'] ?? '').toString().toLowerCase();
      destLabel = (data['destinationAddress'] ?? 'tujuan').toString();
      assignedDriverId = dUid;

      final bool shouldRefund =
          charged &&
          !refunded &&
          fare > 0 &&
          pUid.isNotEmpty &&
          (payMethod.contains('gaspay') || payMethod.contains('wallet'));

      DocumentReference<Map<String, dynamic>>? walletRef;
      int curBal = 0;
      if (shouldRefund) {
        walletRef = _db.collection('wallets').doc(pUid);
        final wSnap = await tx.get(walletRef);
        curBal = (wSnap.data()?['balance'] as num?)?.toInt() ?? 0;
      }

      tx.set(
        orderRef,
        {
          'status': 'cancelled',
          'cancelReason': cleanReason,
          'cancelledBy': 'passenger',
          'cancelledAt': now,
          'offeredDriverId': null,
          if (shouldRefund) 'walletRefunded': true,
          if (shouldRefund) 'paymentStatus': 'refunded',
          'updatedAt': now,
        },
        SetOptions(merge: true),
      );

      if (dUid.isNotEmpty) {
        tx.set(
          _db.collection('users').doc(dUid),
          {
            'activeOrderId': null,
            'updatedAt': now,
          },
          SetOptions(merge: true),
        );
      }

      if (shouldRefund && walletRef != null) {
        tx.set(
          walletRef,
          {
            'userId': pUid,
            'balance': curBal + fare,
            'updatedAt': now,
          },
          SetOptions(merge: true),
        );
        final txRef = walletRef.collection('transactions').doc();
        tx.set(txRef, {
          'transactionId': txRef.id,
          'walletId': pUid,
          'type': 'refund',
          'amount': fare,
          'description':
              'Pengembalian dana pembatalan antar ke $destLabel ($cleanReason)',
          'relatedOrderId': orderId,
          'createdAt': now,
        });
        refundUid = pUid;
        refundAmount = fare;
      }
    });

    if (assignedDriverId.isNotEmpty) {
      try {
        await NotificationService.addNotification(
          uid: assignedDriverId,
          title: 'Pesanan Dibatalkan Penumpang',
          body: 'Pesanan antar ke $destLabel dibatalkan. Alasan: $cleanReason.',
          type: 'order',
          relatedId: orderId,
        );
      } catch (_) {}
    }

    if (refundUid.isNotEmpty && refundAmount > 0) {
      try {
        await NotificationService.addNotification(
          uid: refundUid,
          title: 'Dana GasPay Dikembalikan',
          body:
              'Pesanan antar ke $destLabel dibatalkan ($cleanReason). Saldo Rp ${WalletService.formatRupiah(refundAmount)} telah dikembalikan ke dompet GasPay Anda.',
          type: 'topup',
          amount: refundAmount,
          relatedId: orderId,
        );
      } catch (_) {}
      return true;
    }
    return false;
  }
}
