import 'dart:math' as math;
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:latlong2/latlong.dart';
import '../models/user_model.dart';
import 'fare_pricing_service.dart';
import 'map_route_service.dart';
import 'notification_service.dart';
import 'wallet_service.dart';
import 'zone_service.dart';

class TierMatchResult {
  final int tier;
  final String? driverId;
  final String? driverName;
  final String? destZone;

  const TierMatchResult({
    required this.tier,
    this.driverId,
    this.driverName,
    this.destZone,
  });

  bool get isOneWayTier1 => tier == 1;
}

class _DriverCandidate {
  final String uid;
  final String name;
  final String role;
  final double? distanceMeters;
  final String vehicleBrand;
  final String vehiclePlate;
  final String? facultas;
  final String? jurusan;
  final LatLng? position;

  const _DriverCandidate({
    required this.uid,
    required this.name,
    required this.role,
    required this.distanceMeters,
    required this.vehicleBrand,
    required this.vehiclePlate,
    this.facultas,
    this.jurusan,
    this.position,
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
  static const int presenceFreshSeconds = 600;
  static const int offerTimeoutSeconds = 15;
  static const int maxSearchTimeoutSeconds = 60;
  static const int _minPresenceWriteIntervalSeconds = 45;

  static final Map<String, DateTime> _lastPresenceWriteAt = {};
  static final Map<String, bool> _lastPresenceOnlineState = {};

  static void clearPresenceThrottle() {
    _lastPresenceWriteAt.clear();
    _lastPresenceOnlineState.clear();
  }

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
  ///
  /// Aturan anti-bocor ketat:
  /// - Selama `dispatchState == 'dispatching'` -> TIDAK tampil ke siapa pun.
  /// - Jika `escalatedToGeneralOnly == true` -> HANYA boleh tampil ke `driver_umum`,
  ///   TIDAK BOLEH bocor kembali ke `driver_kampus`.
  /// - Jika tawaran ke `driver_kampus` melewati timeout 15 detik -> langsung ditutup
  ///   untuk `driver_kampus` dan terbuka ke `driver_umum`.
  static bool isOfferOpenForDriver(
    Map<String, dynamic> data,
    String driverUid, {
    String? driverRole,
  }) {
    final st = (data['status'] ?? '').toString();
    if (st != 'searching' && st != 'pending') return false;

    final assignedDriver = (data['driverId'] ?? '').toString().trim();
    if (assignedDriver.isNotEmpty) return false;

    // Jika pencarian sudah melewati batas 1 menit, jangan tampilkan ke driver mana pun lagi
    final createdAt = DateTime.tryParse((data['createdAt'] ?? '').toString());
    if (createdAt != null &&
        DateTime.now().difference(createdAt).inSeconds >= maxSearchTimeoutSeconds) {
      return false;
    }

    final rejected = (data['rejectedDrivers'] as List?)
            ?.map((e) => e.toString())
            .toList() ??
        const <String>[];
    if (rejected.contains(driverUid)) return false;

    final dispatchState = (data['dispatchState'] ?? '').toString().trim();
    final offeredTo = (data['offeredDriverId'] ?? '').toString().trim();
    // 0. Sedang dalam proses pemilihan Tier: jangan tampilkan ke driver mana pun dulu
    if (dispatchState == 'dispatching' || offeredTo == '__dispatching__') {
      return false;
    }

    final isStudentDriver = driverRole == 'driver_kampus';
    final escalatedGeneralOnly = data['escalatedToGeneralOnly'] == true;
    // 0b. Sudah dieskalasi ke Driver Umum: tutup total dari seluruh Driver Mahasiswa
    if (escalatedGeneralOnly && isStudentDriver) {
      return false;
    }

    final offeredAt = DateTime.tryParse((data['offeredAt'] ?? '').toString());
    final isExpired = offeredAt != null &&
        DateTime.now().difference(offeredAt).inSeconds >= offerTimeoutSeconds;
    final offeredRole = (data['offeredDriverRole'] ?? '').toString().trim();

    // 1. Ditargetkan langsung ke driver ini
    if (offeredTo == driverUid) {
      // Jika driver mahasiswa tidak merespons hingga timeout 15 detik, langsung tutup
      // supaya tidak bisa diambil lagi dan lanjut ke Driver Umum.
      if (isStudentDriver && isExpired) return false;
      return true;
    }

    // 2. Broadcast terbuka (hanya jika tidak ada target driver spesifik)
    if (offeredTo.isEmpty) {
      if (escalatedGeneralOnly && isStudentDriver) return false;
      return dispatchState == 'broadcast' || dispatchState.isEmpty;
    }

    // 3. Jika target sebelumnya melewati timeout 15 detik:
    //    eskalasi HANYA ke Driver Umum (jangan bocor ke Driver Mahasiswa).
    if (isExpired) {
      if (isStudentDriver &&
          (offeredRole == 'driver_kampus' || escalatedGeneralOnly)) {
        return false;
      }
      return driverRole == 'driver_umum' || driverRole == null;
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

  /// Parse jadwal hari ini (`ScheduleInfo`) dari subkoleksi `users/{uid}/schedules`
  /// (dengan fallback ke array `jadwalKuliah` di dokumen user).
  Future<List<ScheduleInfo>> _loadDriverSchedulesForDay(
    String driverUid,
    Map<String, dynamic> userData,
    int weekday,
  ) async {
    final result = <ScheduleInfo>[];
    void parseEntry(Map<String, dynamic> m) {
      final day = (m['dayOfWeek'] as num?)?.toInt();
      if (day != weekday) return;
      final rawStart = (m['startTime'] ?? '').toString().trim();
      final parts = rawStart.split(':');
      if (parts.length < 2) return;
      final h = int.tryParse(parts[0]);
      final min = int.tryParse(parts[1]);
      if (h == null || min == null) return;
      int? endH;
      int? endM;
      final rawEnd = (m['endTime'] ?? '').toString().trim();
      final endParts = rawEnd.split(':');
      if (endParts.length >= 2) {
        endH = int.tryParse(endParts[0]);
        endM = int.tryParse(endParts[1]);
      }
      result.add(
        ScheduleInfo(
          startHour: h,
          startMinute: min,
          endHour: endH,
          endMinute: endM,
        ),
      );
    }

    try {
      final snap = await _db
          .collection('users')
          .doc(driverUid)
          .collection('schedules')
          .where('dayOfWeek', isEqualTo: weekday)
          .get();
      for (final d in snap.docs) {
        parseEntry(d.data());
      }
    } catch (_) {}

    if (result.isEmpty && userData['jadwalKuliah'] is List) {
      for (final raw in (userData['jadwalKuliah'] as List)) {
        if (raw is Map<String, dynamic>) {
          parseEntry(raw);
        } else if (raw is Map) {
          parseEntry(Map<String, dynamic>.from(raw));
        }
      }
    }
    return result;
  }

  /// Evaluasi tier terbaik (`1` = One-Way searah + diskon, `2` = Driver Mahasiswa,
  /// `3` = Driver Umum) untuk rute `[pickupPos] -> [destPos]` pada saat ini.
  Future<TierMatchResult> evaluateBestTierForRoute({
    required LatLng pickupPos,
    required LatLng destPos,
    required String serviceType,
    DateTime? now,
  }) async {
    final checkTime = now ?? DateTime.now();
    try {
      final zones = await ZoneService.loadZones();
      await ZoneService.loadDispatchConfig();
      final destZone = zoneOfPoint(destPos, zones);

      if (serviceType.trim().toLowerCase() != 'gasride') {
        return TierMatchResult(tier: 2, destZone: destZone);
      }
      final pickupInCampus =
          isInsideCampusArea(pickupPos) || zoneOfPoint(pickupPos, zones) != null;
      if (destZone == null && !pickupInCampus) {
        return const TierMatchResult(tier: 2);
      }

      final snap = await _db
          .collection('users')
          .where('isOnline', isEqualTo: true)
          .get();

      bool hasOnlineStudentDriver = false;
      for (final doc in snap.docs) {
        final data = doc.data();
        final role = (data['role'] ?? '').toString();
        if (role != 'driver_kampus') continue;
        if (!isDriverPresenceFresh(data)) continue;
        if (!UserModel.canDriverTakeOrders(data)) continue;
        final activeOrderId = (data['activeOrderId'] ?? '').toString().trim();
        if (activeOrderId.isNotEmpty) continue;

        hasOnlineStudentDriver = true;
        final facultas = (data['facultas'] ?? data['faculty'])?.toString();
        final jurusan = (data['jurusan'] ?? data['department'])?.toString();

        final schedules = await _loadDriverSchedulesForDay(
          doc.id,
          data,
          checkTime.weekday,
        );
        if (schedules.isEmpty) continue;

        final lat = (data['lastLat'] as num?)?.toDouble();
        final lng = (data['lastLng'] as num?)?.toDouble();
        final driverPos =
            (lat != null && lng != null) ? LatLng(lat, lng) : pickupPos;

        final tier = evaluateTier(
          driverRole: role,
          driverIsOnline: true,
          driverFacultas: facultas,
          driverJurusan: jurusan,
          driverSchedulesToday: schedules,
          pickup: pickupPos,
          destination: destPos,
          driverPosition: driverPos,
          now: checkTime,
          zones: zones,
          serviceType: serviceType,
          config: ZoneService.dispatchConfig,
        );

        if (tier == 1) {
          return TierMatchResult(
            tier: 1,
            driverId: doc.id,
            driverName: (data['name'] ?? 'Driver Mahasiswa').toString(),
            destZone: destZone ?? zoneOfPoint(pickupPos, zones),
          );
        }
      }

      return TierMatchResult(
        tier: hasOnlineStudentDriver ? 2 : 3,
        destZone: destZone,
      );
    } catch (_) {
      return const TierMatchResult(tier: 2);
    }
  }

  /// Menentukan dan menawarkan pesanan antar ke driver online yang benar-benar aktif sekarang:
  /// 0) Driver Mahasiswa One-Way Tier 1 -> 1) Driver Mahasiswa terdekat -> 2) Driver Umum terdekat -> 3) Driver aktif lainnya.
  Future<Map<String, dynamic>> dispatchRideOrder({
    required String orderId,
    required LatLng pickupPos,
    LatLng? destPos,
    String serviceType = 'GasRide',
    List<String> excludedDriverIds = const [],
    bool onlyGeneralDrivers = false,
  }) async {
    final nowDt = DateTime.now();
    final now = nowDt.toIso8601String();
    try {
      final zones = (!onlyGeneralDrivers && destPos != null)
          ? await ZoneService.loadZones()
          : const <CampusZone>[];
      if (!onlyGeneralDrivers && destPos != null) {
        await ZoneService.loadDispatchConfig();
      }
      final destZone =
          (!onlyGeneralDrivers && destPos != null) ? zoneOfPoint(destPos, zones) : null;

      final snap = await _db
          .collection('users')
          .where('isOnline', isEqualTo: true)
          .get();

      final candidates = <_DriverCandidate>[];
      final tier1Candidates = <_DriverCandidate>[];
      final tier2Reasons = <String, String>{};
      for (final doc in snap.docs) {
        if (excludedDriverIds.contains(doc.id)) continue;
        final data = doc.data();
        final role = (data['role'] ?? '').toString();
        if (onlyGeneralDrivers) {
          if (role != 'driver_umum') continue;
        } else if (role != 'driver_kampus' && role != 'driver_umum') {
          continue;
        }

        // Hanya pilih driver yang aktif, sudah disetujui Admin, dan heartbeat segar
        if (!isDriverPresenceFresh(data)) continue;
        if (!UserModel.canDriverTakeOrders(data)) continue;

        final activeOrderId = (data['activeOrderId'] ?? '').toString().trim();
        if (activeOrderId.isNotEmpty && activeOrderId != orderId) continue;

        final lat = (data['lastLat'] as num?)?.toDouble();
        final lng = (data['lastLng'] as num?)?.toDouble();
        final driverPos = (lat != null && lng != null) ? LatLng(lat, lng) : null;
        final double? dist = driverPos != null
            ? MapRouteService.distanceInMeters(pickupPos, driverPos)
            : null;

        final profile = (data['driverProfile'] as Map<String, dynamic>?) ?? {};
        final facultas = (data['facultas'] ?? data['faculty'])?.toString();
        final jurusan = (data['jurusan'] ?? data['department'])?.toString();
        final candidate = _DriverCandidate(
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
          facultas: facultas,
          jurusan: jurusan,
          position: driverPos,
        );
        candidates.add(candidate);

        // Evaluasi Tier 1 (One-Way Berangkat / Pulang) untuk Driver Mahasiswa
        if (role == 'driver_kampus' && destPos != null) {
          final schedules = await _loadDriverSchedulesForDay(
            doc.id,
            data,
            nowDt.weekday,
          );
          final detail = evaluateTierDetail(
            driverRole: role,
            driverIsOnline: true,
            driverFacultas: facultas,
            driverJurusan: jurusan,
            driverSchedulesToday: schedules,
            pickup: pickupPos,
            destination: destPos,
            driverPosition: driverPos ?? pickupPos,
            now: nowDt,
            zones: zones,
            serviceType: serviceType,
            config: ZoneService.dispatchConfig,
          );
          if (detail.tier == 1) {
            tier1Candidates.add(candidate);
          } else {
            tier2Reasons[doc.id] = detail.reason;
          }
        }
      }

      int byDistance(_DriverCandidate a, _DriverCandidate b) {
        final da = a.distanceMeters ?? double.infinity;
        final db = b.distanceMeters ?? double.infinity;
        return da.compareTo(db);
      }

      tier1Candidates.sort(byDistance);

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
      int matchTier = 2;

      if (tier1Candidates.isNotEmpty) {
        chosen = tier1Candidates.first;
        tierLabel = 'One-Way Tier 1 (Searah Zona $destZone)';
        matchTier = 1;
      } else if (nearbyStudents.isNotEmpty) {
        chosen = nearbyStudents.first;
        tierLabel = 'Tier 2 · Driver Mahasiswa Terdekat';
        matchTier = 2;
      } else if (activeStudents.isNotEmpty) {
        chosen = activeStudents.first;
        tierLabel = 'Tier 2 · Driver Mahasiswa Aktif';
        matchTier = 2;
      } else if (nearbyGeneral.isNotEmpty) {
        chosen = nearbyGeneral.first;
        tierLabel = 'Tier 3 · Driver Umum Terdekat';
        matchTier = 3;
      } else if (activeGeneral.isNotEmpty) {
        chosen = activeGeneral.first;
        tierLabel = 'Tier 3 · Driver Umum Aktif';
        matchTier = 3;
      } else {
        tierLabel = 'Menunggu Driver Aktif Online';
        matchTier = 2;
      }

      // Jika seluruh driver aktif sudah menolak/timeout (tidak ada kandidat tersisa),
      // batalkan pesanan otomatis agar tidak menggantung di status Diproses & dana GasPay kembali.
      if (chosen == null && excludedDriverIds.isNotEmpty) {
        await cancelRideOrderByPassenger(
          orderId,
          reason: 'Semua driver menolak atau sedang tidak tersedia',
        );
        return {
          'status': 'cancelled',
          'offeredDriverId': null,
          'dispatchTierLabel': 'Dibatalkan · Semua driver tidak tersedia',
        };
      }

      final bool finalGeneralOnly =
          onlyGeneralDrivers || (chosen != null && chosen.isGeneralDriver);
      final int oneWayOfferPct =
          matchTier == 1 ? FarePricingService.oneWayDiscountPercent : 0;

      final chosenOneWayReason =
          chosen != null ? (tier2Reasons[chosen.uid] ?? '') : '';

      final update = <String, dynamic>{
        'status': 'searching',
        'matchTier': matchTier,
        'isOneWayPromo': matchTier == 1,
        'oneWayDiscountPercent': oneWayOfferPct,
        if (chosenOneWayReason.isNotEmpty) 'oneWayReason': chosenOneWayReason,
        'escalatedToGeneralOnly': finalGeneralOnly,
        if (excludedDriverIds.isNotEmpty) 'rejectedDrivers': excludedDriverIds,
        'dispatchState': chosen != null ? 'offered' : 'broadcast',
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

      // Begitu timeout dari Driver Mahasiswa -> tutup permanen dari Driver Mahasiswa
      // dan alihkan eksklusif ke Driver Umum (tidak boleh bocor kembali ke Driver Mahasiswa).
      final offeredRole = (data['offeredDriverRole'] ?? '').toString().trim();
      final escalateToGeneral =
          data['escalatedToGeneralOnly'] == true ||
          offeredRole == 'driver_kampus' ||
          offeredRole.isEmpty;

      // Kunci dulu sebagai dispatching + simpan rejectedDrivers & escalatedToGeneralOnly
      await ref.set({
        'rejectedDrivers': excluded,
        'escalatedToGeneralOnly': escalateToGeneral,
        'offeredDriverId': '__dispatching__',
        'dispatchState': 'dispatching',
        'isOneWayPromo': false,
        'oneWayDiscountPercent': 0,
        'updatedAt': DateTime.now().toIso8601String(),
      }, SetOptions(merge: true));

      await dispatchRideOrder(
        orderId: orderId,
        pickupPos: pickupPos,
        excludedDriverIds: excluded,
        onlyGeneralDrivers: escalateToGeneral,
      );
    } catch (_) {}
  }

  /// Driver menyetujui pesanan antar secara atomik (mencegah diambil 2 driver).
  /// Evaluasi One-Way (Tier 1) dilakukan TEPAT SAAT driver menyetujui pesanan
  /// berdasarkan profil, lokasi, dan jadwal driver yang benar-benar mengambil order.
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
    final nowDt = DateTime.now();
    final now = nowDt.toIso8601String();
    final orderRef = _db.collection('orders').doc(orderId);
    final driverRef = _db.collection('users').doc(driverId);

    String acceptedServiceType = 'antar';

    // Muat zona, jadwal driver, dan hitung perbandingan rute jalan terpendek (OSRM)
    // sebelum transaksi agar toleransi mutar <= 1,5 km akurat mengikuti jalan raya nyata.
    final zones = await ZoneService.loadZones();
    await ZoneService.loadDispatchConfig();
    Map<String, dynamic> preDriverData = {};
    List<ScheduleInfo> driverSchedules = const [];
    double? realRoadDetourKm;
    List<LatLng>? directRoutePoints;
    if (driverRole == 'driver_kampus') {
      try {
        final preSnaps = await Future.wait([driverRef.get(), orderRef.get()]);
        preDriverData = preSnaps[0].data() ?? {};
        final preOrderData = preSnaps[1].data() ?? {};
        final preServiceType = (preOrderData['serviceType'] ?? 'antar').toString();
        if (preServiceType != 'titip') {
          driverSchedules = await _loadDriverSchedulesForDay(
            driverId,
            preDriverData,
            nowDt.weekday,
          );

          final pLat = (preOrderData['pickupLat'] as num?)?.toDouble();
          final pLng = (preOrderData['pickupLng'] as num?)?.toDouble();
          final dstLat = (preOrderData['destLat'] as num?)?.toDouble();
          final dstLng = (preOrderData['destLng'] as num?)?.toDouble();
          final drvLat =
              driverPos?.latitude ?? (preDriverData['lastLat'] as num?)?.toDouble();
          final drvLng =
              driverPos?.longitude ?? (preDriverData['lastLng'] as num?)?.toDouble();
          if (pLat != null &&
              pLng != null &&
              dstLat != null &&
              dstLng != null &&
              drvLat != null &&
              drvLng != null) {
            final drvCoord = LatLng(drvLat, drvLng);
            final pickCoord = LatLng(pLat, pLng);
            final dstCoord = LatLng(dstLat, dstLng);
            final routes = await Future.wait([
              MapRouteService.fetchRoadRoute(drvCoord, dstCoord),
              MapRouteService.fetchRoadRoute(drvCoord, pickCoord),
              MapRouteService.fetchRoadRoute(pickCoord, dstCoord),
            ]).timeout(const Duration(milliseconds: 4000));
            directRoutePoints = routes[0].points;
            final directKm = routes[0].distanceKm;
            final viaPickupKm = routes[1].distanceKm + routes[2].distanceKm;
            realRoadDetourKm = math.max(0.0, viaPickupKm - directKm);
          }
        }
      } catch (_) {}
    }

    int computedTier = driverRole == 'driver_kampus' ? 2 : 3;
    String oneWayReason = '';
    double computedDetourKm = 0.0;
    int oldFareAmount = 0;
    int finalFareAmount = 0;
    int baseFareAmount = 0;
    int oneWayPct = 0;
    int oneWayDiscountAmt = 0;
    int effectiveVoucherDisc = 0;
    String? voucherTitle;
    String breakdownSummary = '';
    bool refundGasPayDiff = false;
    String passengerId = '';
    final accepted = await _db.runTransaction<bool>((tx) async {
      final driverSnap = await tx.get(driverRef);
      Map<String, dynamic> driverData = preDriverData;
      if (driverSnap.exists) {
        driverData = driverSnap.data() ?? {};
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

      // Guard keras anti-bocor: driver yang sudah menolak/timeout atau Driver Mahasiswa
      // pada order yang sudah dieskalasi ke Driver Umum TIDAK BOLEH mengambil order ini.
      final rejected = (data['rejectedDrivers'] as List?)
              ?.map((e) => e.toString())
              .toList() ??
          const <String>[];
      if (rejected.contains(driverId)) {
        return false;
      }
      if (data['escalatedToGeneralOnly'] == true &&
          driverRole == 'driver_kampus') {
        return false;
      }

      passengerId = (data['passengerId'] ?? '').toString().trim();
      oldFareAmount = (data['fareAmount'] as num?)?.toInt() ?? 0;
      baseFareAmount = (data['baseFareAmount'] as num?)?.toInt() ?? oldFareAmount;
      finalFareAmount = oldFareAmount;

      // Evaluasi One-Way TEPAT saat driver ini menerima pesanan
      final pickupLat = (data['pickupLat'] as num?)?.toDouble();
      final pickupLng = (data['pickupLng'] as num?)?.toDouble();
      final destLat = (data['destLat'] as num?)?.toDouble();
      final destLng = (data['destLng'] as num?)?.toDouble();
      final itemsStr = (data['items'] ?? '').toString().toLowerCase();
      final svcType = itemsStr.contains('gascar') ? 'GasCar' : 'GasRide';

      final dLat = driverPos?.latitude ?? (driverData['lastLat'] as num?)?.toDouble();
      final dLng = driverPos?.longitude ?? (driverData['lastLng'] as num?)?.toDouble();
      final effectiveDriverPos = (dLat != null && dLng != null)
          ? LatLng(dLat, dLng)
          : (pickupLat != null && pickupLng != null
              ? LatLng(pickupLat, pickupLng)
              : MapRouteService.defaultDriverSpawn);

      if (acceptedServiceType != 'titip' &&
          driverRole == 'driver_kampus' &&
          pickupLat != null &&
          pickupLng != null &&
          destLat != null &&
          destLng != null) {
        final facultas =
            (driverData['facultas'] ?? driverData['faculty'])?.toString();
        final jurusan =
            (driverData['jurusan'] ?? driverData['department'])?.toString();
        final detail = evaluateTierDetail(
          driverRole: driverRole,
          driverIsOnline: true,
          driverFacultas: facultas,
          driverJurusan: jurusan,
          driverSchedulesToday: driverSchedules,
          pickup: LatLng(pickupLat, pickupLng),
          destination: LatLng(destLat, destLng),
          driverPosition: effectiveDriverPos,
          now: nowDt,
          zones: zones,
          serviceType: svcType,
          config: ZoneService.dispatchConfig,
          roadDetourKmOverride: realRoadDetourKm,
          driverDirectRoutePoints: directRoutePoints,
        );
        computedTier = detail.tier;
        computedDetourKm = detail.detourKm;
        oneWayReason = detail.reason;
      }

      final isOneWay = acceptedServiceType != 'titip' &&
          driverRole == 'driver_kampus' &&
          computedTier == 1;

      final int rawVoucherDisc = (data['voucherDiscount'] as num?)?.toInt() ??
          math.max(0, baseFareAmount - oldFareAmount);
      final rawVTitle = (data['voucherTitle'] ?? '').toString().trim();
      voucherTitle = rawVTitle.isNotEmpty ? rawVTitle : null;

      final FareBreakdown breakdown = FarePricingService.calculateFinalBreakdown(
        baseFare: baseFareAmount > 0 ? baseFareAmount : oldFareAmount,
        isOneWay: isOneWay,
        voucherDiscount: rawVoucherDisc,
        voucherTitle: voucherTitle,
      );

      baseFareAmount = breakdown.baseFare;
      oneWayPct = breakdown.oneWayDiscountPercent;
      oneWayDiscountAmt = breakdown.oneWayDiscount;
      effectiveVoucherDisc = breakdown.voucherDiscount;
      finalFareAmount = breakdown.finalFare;
      breakdownSummary = breakdown.summaryText;

      final String paymentMethod = (data['paymentMethod'] ?? 'GasPay').toString();
      final bool isGasPayOrder = paymentMethod.toLowerCase() == 'gaspay';
      final bool alreadyCharged = data['walletCharged'] == true;
      refundGasPayDiff =
          alreadyCharged && isGasPayOrder && oldFareAmount > finalFareAmount;

      // AKUMULASI DULU BARU EKSEKUSI:
      // Jika bayar GasPay & belum dipotong saat pesan, potong SEKALI di sini tepat sebesar `finalFareAmount`.
      DocumentReference<Map<String, dynamic>>? passengerWalletRef;
      int curPassengerBal = 0;
      final bool shouldChargePassengerNow =
          !alreadyCharged &&
          isGasPayOrder &&
          passengerId.isNotEmpty &&
          finalFareAmount > 0;
      if (shouldChargePassengerNow) {
        passengerWalletRef = _db.collection('wallets').doc(passengerId);
        final pWalletSnap = await tx.get(passengerWalletRef);
        curPassengerBal =
            (pWalletSnap.data()?['balance'] as num?)?.toInt() ?? 0;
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
          'matchTier': computedTier,
          'isOneWayPromo': breakdown.isOneWay,
          'baseFareAmount': baseFareAmount,
          'fareAmount': finalFareAmount,
          'oneWayDiscountPercent': oneWayPct,
          'oneWayDiscountAmount': oneWayDiscountAmt,
          'voucherDiscount': effectiveVoucherDisc,
          'voucherTitle': ?voucherTitle,
          'fareBreakdownSummary': breakdownSummary,
          'oneWayDetourKm': double.parse(computedDetourKm.toStringAsFixed(2)),
          if (oneWayReason.isNotEmpty) 'oneWayReason': oneWayReason,
          if (breakdown.isOneWay)
            'dispatchTierLabel': 'One-Way Tier 1 (Diskon $oneWayPct%)',
          if (shouldChargePassengerNow) 'walletCharged': true,
          if (shouldChargePassengerNow) 'paymentStatus': 'paid',
          if (driverPos != null) 'driverLat': driverPos.latitude,
          if (driverPos != null) 'driverLng': driverPos.longitude,
          'offeredDriverId': null,
          'acceptedAt': now,
          'updatedAt': now,
        },
        SetOptions(merge: true),
      );

      if (shouldChargePassengerNow && passengerWalletRef != null) {
        final nextPassengerBal = math.max(0, curPassengerBal - finalFareAmount);
        final destAddr =
            (data['destinationAddress'] ?? data['dropoffAddress'] ?? 'tujuan')
                .toString();
        tx.set(
          passengerWalletRef,
          {
            'userId': passengerId,
            'balance': nextPassengerBal,
            'updatedAt': now,
          },
          SetOptions(merge: true),
        );
        final pTxRef = passengerWalletRef.collection('transactions').doc();
        tx.set(pTxRef, {
          'transactionId': pTxRef.id,
          'walletId': passengerId,
          'type': 'payment',
          'amount': finalFareAmount,
          'description':
              'Pembayaran GasRide ke $destAddr ($breakdownSummary)',
          'relatedOrderId': orderId,
          'createdAt': now,
        });
      }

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
      // Jika penumpang bayar GasPay di awal & ternyata dapat One-Way, kembalikan selisih diskonnya
      if (!isTitip && refundGasPayDiff && passengerId.isNotEmpty) {
        final refundAmount = oldFareAmount - finalFareAmount;
        if (refundAmount > 0) {
          try {
            await WalletService().refundOrder(
              uid: passengerId,
              amount: refundAmount,
              relatedOrderId: orderId,
              description:
                  'Cashback Promo One-Way ($oneWayPct%) pesanan #$orderId',
            );
          } catch (_) {}
        }
      }

      final isOneWay = !isTitip && computedTier == 1;
      try {
        await NotificationService.addNotification(
          uid: driverId,
          title: isTitip
              ? 'Pesanan GasTitip Diterima'
              : (isOneWay
                  ? 'Pesanan One-Way Diterima! (Diskon $oneWayPct%)'
                  : 'Pesanan Antar Diterima'),
          body: isTitip
              ? 'Anda mengambil pesanan Titip Barang #$orderId. Segera menuju lokasi pengambilan barang.'
              : (breakdownSummary.isNotEmpty && (isOneWay || effectiveVoucherDisc > 0)
                  ? 'Pesanan #$orderId diterima. $breakdownSummary.'
                  : 'Anda mengambil pesanan antar #$orderId. Segera jemput penumpang di titik pickup.'),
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

    final offeredRole = (data['offeredDriverRole'] ?? '').toString().trim();
    final escalateToGeneral =
        data['escalatedToGeneralOnly'] == true ||
        offeredRole == 'driver_kampus';

    await orderRef.set({
      'rejectedDrivers': existingRejected,
      'escalatedToGeneralOnly': escalateToGeneral,
      'offeredDriverId': '__dispatching__',
      'dispatchState': 'dispatching',
      'isOneWayPromo': false,
      'oneWayDiscountPercent': 0,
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
      onlyGeneralDrivers: escalateToGeneral,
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
          final fareSummary = (orderData['fareBreakdownSummary'] ?? '').toString().trim();
          final summarySuffix = fareSummary.isNotEmpty ? ' · $fareSummary' : '';
          if (calc.isCash) {
            tx.set(driverTxRef, {
              'transactionId': driverTxRef.id,
              'walletId': driverId,
              'type': 'commission',
              'amount': calc.commission,
              'description':
                  'Komisi platform $pct% trip tunai ke $destinationLabel (Harga Akhir Rp ${WalletService.formatRupiah(fareAmount)}$summarySuffix)',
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
                  'Pendapatan bersih trip $paymentMethod ke $destinationLabel (Harga Akhir Rp ${WalletService.formatRupiah(fareAmount)} - Komisi $pct% Rp ${WalletService.formatRupiah(calc.commission)}$summarySuffix)',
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
