import 'dart:convert';
import 'dart:typed_data';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../models/user_model.dart';
import 'notification_service.dart';
import 'wallet_service.dart';

/// Satu batang data real-time untuk Grafik Aktivitas & Pendapatan Admin.
class AdminChartBarBucket {
  final String label;
  final String subLabel;
  final int orderCount;
  final int grossRevenue;
  final int adminCommission;

  const AdminChartBarBucket({
    required this.label,
    required this.subLabel,
    required this.orderCount,
    required this.grossRevenue,
    required this.adminCommission,
  });
}

/// Rincian satu transaksi order beserta potongan komisi yang masuk ke Admin.
class AdminRecentTransaction {
  final String id;
  final String title;
  final String subtitle;
  final String serviceType;
  final String status;
  final String paymentMethod;
  final String driverRoleLabel;
  final int grossAmount;
  final int adminCommission;
  final int partnerNet;
  final int commissionPercent;
  final String timeAgo;
  final DateTime timestamp;

  const AdminRecentTransaction({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.serviceType,
    required this.status,
    required this.paymentMethod,
    required this.driverRoleLabel,
    required this.grossAmount,
    required this.adminCommission,
    required this.partnerNet,
    required this.commissionPercent,
    required this.timeAgo,
    required this.timestamp,
  });
}

/// Ringkasan keuangan, potongan komisi, & grafik aktivitas real-time Admin.
class AdminRevenueSummary {
  final int totalGrossRevenue;
  final int totalAdminCommission;
  final int totalPaidToPartners;
  final int todayGrossRevenue;
  final int todayAdminCommission;
  final int todayCompletedTrips;
  final int driverUmumCommission;
  final int driverUmumGross;
  final int driverUmumOrders;
  final int driverKampusCommission;
  final int driverKampusGross;
  final int driverKampusOrders;
  final int foodTitipCommission;
  final int foodTitipGross;
  final int foodTitipOrders;
  final int completedTrips;
  final int activeTrips;
  final int cancelledTrips;
  final int issueTrips;
  final List<AdminChartBarBucket> chartBars;
  final List<AdminRecentTransaction> recentTransactions;

  const AdminRevenueSummary({
    this.totalGrossRevenue = 0,
    this.totalAdminCommission = 0,
    this.totalPaidToPartners = 0,
    this.todayGrossRevenue = 0,
    this.todayAdminCommission = 0,
    this.todayCompletedTrips = 0,
    this.driverUmumCommission = 0,
    this.driverUmumGross = 0,
    this.driverUmumOrders = 0,
    this.driverKampusCommission = 0,
    this.driverKampusGross = 0,
    this.driverKampusOrders = 0,
    this.foodTitipCommission = 0,
    this.foodTitipGross = 0,
    this.foodTitipOrders = 0,
    this.completedTrips = 0,
    this.activeTrips = 0,
    this.cancelledTrips = 0,
    this.issueTrips = 0,
    this.chartBars = const [],
    this.recentTransactions = const [],
  });
}

/// Service untuk menangani query Firebase Firestore khusus modul Admin
class AdminService {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  CollectionReference<Map<String, dynamic>> get _usersCol =>
      _firestore.collection('users');

  CollectionReference<Map<String, dynamic>> get _ordersCol =>
      _firestore.collection('orders');

  CollectionReference<Map<String, dynamic>> get _promosCol =>
      _firestore.collection('promos');

  CollectionReference<Map<String, dynamic>> get _announcementsCol =>
      _firestore.collection('announcements');

  /// Stream seluruh user dari koleksi `users`
  Stream<List<UserModel>> getAllUsersStream() {
    return _usersCol.snapshots().map((snapshot) {
      return snapshot.docs.map((doc) {
        return UserModel.fromMap(doc.data(), doc.id);
      }).toList();
    });
  }

  /// Stream seluruh user dengan role driver (driver_kampus & driver_umum)
  Stream<List<UserModel>> getDriversStream() {
    return _usersCol
        .where('role', whereIn: ['driver_kampus', 'driver_umum'])
        .snapshots()
        .map((snapshot) {
          return snapshot.docs.map((doc) {
            return UserModel.fromMap(doc.data(), doc.id);
          }).toList();
        });
  }

  /// Stream user berdasarkan role spesifik ('mahasiswa', 'driver_kampus', 'driver_umum')
  Stream<List<UserModel>> getUsersByRoleStream(String role) {
    return _usersCol
        .where('role', isEqualTo: role)
        .snapshots()
        .map((snapshot) {
          return snapshot.docs.map((doc) {
            return UserModel.fromMap(doc.data(), doc.id);
          }).toList();
        });
  }

  /// Ambil data foto identitas base64 dari subkoleksi users/{uid}/documents/{docType}
  Future<Uint8List?> getUserDocumentBase64(String uid, String docType) async {
    try {
      final doc = await _usersCol
          .doc(uid)
          .collection('documents')
          .doc(docType)
          .get();

      if (doc.exists && doc.data() != null) {
        final data = doc.data()!;
        final base64String = data['base64'] as String?;
        if (base64String != null && base64String.isNotEmpty) {
          return base64Decode(base64String);
        }
      }
    } catch (_) {}
    return null;
  }

  /// Stream ringkasan statistik dashboard dari Firestore
  Stream<Map<String, int>> getDashboardStatsStream() {
    return _usersCol.snapshots().map((snapshot) {
      int totalMahasiswa = 0;
      int driverMahasiswa = 0;
      int driverUmum = 0;
      int totalMerchants = 0;
      int pendingDriverMahasiswa = 0;
      int pendingDriverUmum = 0;
      int approvedDrivers = 0;

      for (var doc in snapshot.docs) {
        final data = doc.data();
        final role = (data['role'] ?? 'mahasiswa').toString();

        if (role == 'mahasiswa') {
          totalMahasiswa++;
        } else if (role == 'driver_kampus') {
          driverMahasiswa++;
          final st = UserModel.resolveVerificationStatus(data);
          if (st == 'pending') pendingDriverMahasiswa++;
          if (UserModel.canDriverTakeOrders(data)) approvedDrivers++;
        } else if (role == 'driver_umum') {
          driverUmum++;
          final st = UserModel.resolveVerificationStatus(data);
          if (st == 'pending') pendingDriverUmum++;
          if (UserModel.canDriverTakeOrders(data)) approvedDrivers++;
        } else if (role == 'merchant') {
          totalMerchants++;
        }
      }

      return {
        'totalMahasiswa': totalMahasiswa,
        'driverMahasiswa': driverMahasiswa,
        'driverUmum': driverUmum,
        'totalMerchants': totalMerchants,
        'pendingDriverMahasiswa': pendingDriverMahasiswa,
        'pendingDriverUmum': pendingDriverUmum,
        'pendingVerification': pendingDriverMahasiswa + pendingDriverUmum,
        'approvedDrivers': approvedDrivers,
      };
    });
  }

  /// Format angka ringkas untuk label grafik (mis. `15rb`, `1,2jt`, `0`).
  static String formatShortRupiah(int amount) {
    if (amount <= 0) return '0';
    if (amount >= 1000000) {
      final val = amount / 1000000.0;
      return '${val.toStringAsFixed(val >= 10 ? 0 : 1).replaceAll('.', ',')}jt';
    }
    if (amount >= 1000) {
      final val = amount / 1000.0;
      return '${val.toStringAsFixed(val >= 10 || amount % 1000 == 0 ? 0 : 1).replaceAll('.', ',')}rb';
    }
    return '$amount';
  }

  static DateTime? _parseOrderTime(dynamic value) {
    if (value == null) return null;
    if (value is Timestamp) return value.toDate();
    if (value is DateTime) return value;
    if (value is String && value.trim().isNotEmpty) {
      return DateTime.tryParse(value.trim());
    }
    return null;
  }

  static String _formatRelativeTime(DateTime time, DateTime now) {
    final diff = now.difference(time);
    if (diff.isNegative || diff.inSeconds < 60) return 'Baru saja';
    if (diff.inMinutes < 60) return '${diff.inMinutes} mnt lalu';
    if (diff.inHours < 24) return '${diff.inHours} jam lalu';
    if (diff.inDays < 7) return '${diff.inDays} hari lalu';
    return '${time.day}/${time.month}/${time.year}';
  }

  /// Menghitung ringkasan keuangan real-time Admin (gross, potongan komisi per kategori,
  /// hak mitra, grafik 7 bucket, dan feed transaksi) murni dari daftar dokumen order.
  static AdminRevenueSummary computeRevenueSummary(
    List<Map<String, dynamic>> orders, {
    String chartRange = '7 Hari Terakhir',
    DateTime? now,
  }) {
    final refNow = now ?? DateTime.now();
    final todayStart = DateTime(refNow.year, refNow.month, refNow.day);

    int totalGross = 0;
    int totalAdminComm = 0;
    int todayGross = 0;
    int todayAdminComm = 0;
    int todayCompleted = 0;

    int umumComm = 0;
    int umumGross = 0;
    int umumOrders = 0;

    int kampusComm = 0;
    int kampusGross = 0;
    int kampusOrders = 0;

    int foodTitipComm = 0;
    int foodTitipGross = 0;
    int foodTitipOrders = 0;

    int completedTrips = 0;
    int activeTrips = 0;
    int cancelledTrips = 0;
    int issueTrips = 0;

    // Siapkan 7 bucket grafik sesuai rentang waktu
    const dayNames = ['SEN', 'SEL', 'RAB', 'KAM', 'JUM', 'SAB', 'MIN'];
    final bucketStarts = <DateTime>[];
    final bucketEnds = <DateTime>[];
    final bucketLabels = <String>[];
    final bucketSubLabels = <String>[];

    if (chartRange == '30 Hari Terakhir') {
      final rangeStart = todayStart.subtract(const Duration(days: 27));
      for (int i = 0; i < 7; i++) {
        final s = rangeStart.add(Duration(days: i * 4));
        final e = s.add(const Duration(days: 4));
        bucketStarts.add(s);
        bucketEnds.add(e);
        bucketLabels.add('${s.day}/${s.month}');
        bucketSubLabels.add('4hr');
      }
    } else if (chartRange == 'Bulan Ini') {
      final monthStart = DateTime(refNow.year, refNow.month, 1);
      final nextMonth = DateTime(refNow.year, refNow.month + 1, 1);
      final daysInMonth = nextMonth.difference(monthStart).inDays;
      final step = (daysInMonth / 7).ceil();
      for (int i = 0; i < 7; i++) {
        final s = monthStart.add(Duration(days: i * step));
        final e = i == 6 ? nextMonth : monthStart.add(Duration(days: (i + 1) * step));
        bucketStarts.add(s);
        bucketEnds.add(e);
        bucketLabels.add('${s.day}');
        bucketSubLabels.add('${s.day}/${s.month}');
      }
    } else {
      // Default: 7 Hari Terakhir (berakhir di hari ini)
      for (int i = 6; i >= 0; i--) {
        final day = todayStart.subtract(Duration(days: i));
        bucketStarts.add(day);
        bucketEnds.add(day.add(const Duration(days: 1)));
        bucketLabels.add(dayNames[day.weekday - 1]);
        bucketSubLabels.add('${day.day}/${day.month}');
      }
    }

    final bucketOrderCounts = List<int>.filled(7, 0);
    final bucketGross = List<int>.filled(7, 0);
    final bucketComm = List<int>.filled(7, 0);

    final recentList = <AdminRecentTransaction>[];

    for (final data in orders) {
      final id = (data['id'] ?? '').toString();
      final status = (data['status'] ?? '').toString().toLowerCase().trim();
      final serviceType = (data['serviceType'] ?? 'antar').toString().toLowerCase().trim();
      final driverRole = (data['driverRole'] ?? '').toString().toLowerCase().trim();
      final paymentMethod = (data['paymentMethod'] ?? 'GasPay').toString();
      final isIssue = data['isIssue'] == true || status == 'issue';

      final int gross = (data['fareAmount'] as num?)?.toInt() ?? 0;
      final int deliveryFare = (data['deliveryFare'] as num?)?.toInt() ?? 0;
      final int storedComm = (data['commissionAmount'] as num?)?.toInt() ?? 0;

      final bool isCompleted =
          status == 'completed' || status == 'done' || status == 'finished';
      final bool isCancelled = status == 'cancelled' || status == 'canceled';
      final bool isActive = !isCompleted && !isCancelled && status.isNotEmpty;

      final bool isFoodOrTitip =
          serviceType == 'makan' ||
          serviceType == 'food' ||
          serviceType == 'titip' ||
          serviceType == 'jastip';

      int commPct;
      int commission;
      String roleLabel;

      if (isFoodOrTitip) {
        commPct = 10;
        final baseForFee = deliveryFare > 0 ? deliveryFare : gross;
        commission = storedComm > 0 ? storedComm : (baseForFee * 0.10).round();
        roleLabel = serviceType == 'titip' || serviceType == 'jastip'
            ? 'GasTitip'
            : 'GasMakan';
      } else if (driverRole == 'driver_kampus') {
        commPct = 10;
        commission = storedComm > 0 ? storedComm : (gross * 0.10).round();
        roleLabel = 'Driver Mahasiswa';
      } else {
        commPct = 15;
        commission = storedComm > 0 ? storedComm : (gross * 0.15).round();
        roleLabel = 'Driver Umum';
      }

      if (gross > 0) {
        commission = commission.clamp(0, gross);
      } else {
        commission = 0;
      }
      final int partnerNet = (gross - commission).clamp(0, gross);

      final DateTime orderTime =
          _parseOrderTime(data['completedAt']) ??
          _parseOrderTime(data['updatedAt']) ??
          _parseOrderTime(data['createdAt']) ??
          refNow;

      if (isCompleted) {
        completedTrips++;
        totalGross += gross;
        totalAdminComm += commission;

        if (!orderTime.isBefore(todayStart)) {
          todayCompleted++;
          todayGross += gross;
          todayAdminComm += commission;
        }

        if (isFoodOrTitip) {
          foodTitipOrders++;
          foodTitipGross += gross;
          foodTitipComm += commission;
        } else if (driverRole == 'driver_kampus') {
          kampusOrders++;
          kampusGross += gross;
          kampusComm += commission;
        } else {
          umumOrders++;
          umumGross += gross;
          umumComm += commission;
        }
      } else if (isCancelled) {
        cancelledTrips++;
      } else if (isActive) {
        activeTrips++;
      }

      if (isIssue) {
        issueTrips++;
      }

      // Masukkan ke bucket grafik real-time (abaikan yang cancelled)
      if (!isCancelled) {
        for (int i = 0; i < 7; i++) {
          if (!orderTime.isBefore(bucketStarts[i]) &&
              orderTime.isBefore(bucketEnds[i])) {
            bucketOrderCounts[i]++;
            if (isCompleted) {
              bucketGross[i] += gross;
              bucketComm[i] += commission;
            }
            break;
          }
        }
      }

      final passengerName = (data['passengerName'] ?? 'Mahasiswa').toString();
      final pickup = (data['originName'] ??
              data['originAddress'] ??
              data['pickupAddress'] ??
              'Kampus USU')
          .toString();
      final dest = (data['destinationAddress'] ??
              data['dropoffAddress'] ??
              'Tujuan')
          .toString();
      final svcDisplay = switch (serviceType) {
        'makan' || 'food' => 'GasMakan',
        'titip' || 'jastip' => 'GasTitip',
        _ => (data['serviceLabel'] ?? 'GasRide').toString(),
      };

      recentList.add(
        AdminRecentTransaction(
          id: id,
          title: '$passengerName • $svcDisplay',
          subtitle: '$pickup → $dest',
          serviceType: serviceType,
          status: status.isEmpty ? 'pending' : status,
          paymentMethod: paymentMethod,
          driverRoleLabel: roleLabel,
          grossAmount: gross,
          adminCommission: isCompleted ? commission : 0,
          partnerNet: isCompleted ? partnerNet : 0,
          commissionPercent: commPct,
          timeAgo: _formatRelativeTime(orderTime, refNow),
          timestamp: orderTime,
        ),
      );
    }

    recentList.sort((a, b) => b.timestamp.compareTo(a.timestamp));

    final chartBars = List<AdminChartBarBucket>.generate(
      7,
      (i) => AdminChartBarBucket(
        label: bucketLabels[i],
        subLabel: bucketSubLabels[i],
        orderCount: bucketOrderCounts[i],
        grossRevenue: bucketGross[i],
        adminCommission: bucketComm[i],
      ),
    );

    return AdminRevenueSummary(
      totalGrossRevenue: totalGross,
      totalAdminCommission: totalAdminComm,
      totalPaidToPartners: (totalGross - totalAdminComm).clamp(0, totalGross),
      todayGrossRevenue: todayGross,
      todayAdminCommission: todayAdminComm,
      todayCompletedTrips: todayCompleted,
      driverUmumCommission: umumComm,
      driverUmumGross: umumGross,
      driverUmumOrders: umumOrders,
      driverKampusCommission: kampusComm,
      driverKampusGross: kampusGross,
      driverKampusOrders: kampusOrders,
      foodTitipCommission: foodTitipComm,
      foodTitipGross: foodTitipGross,
      foodTitipOrders: foodTitipOrders,
      completedTrips: completedTrips,
      activeTrips: activeTrips,
      cancelledTrips: cancelledTrips,
      issueTrips: issueTrips,
      chartBars: chartBars,
      recentTransactions: recentList.take(8).toList(),
    );
  }

  /// Stream mentah dokumen `orders` terbaru (dibatasi [limit] agar hemat kuota baca Firestore).
  Stream<List<Map<String, dynamic>>> getOrdersRawStream({int limit = 250}) {
    return _ordersCol.limit(limit).snapshots().map((snapshot) {
      return snapshot.docs.map((doc) {
        final d = Map<String, dynamic>.from(doc.data());
        d['id'] = doc.id;
        return d;
      }).toList();
    });
  }

  /// Stream real-time ringkasan keuangan, komisi masuk Admin, dan grafik aktivitas.
  Stream<AdminRevenueSummary> getRevenueSummaryStream({
    String chartRange = '7 Hari Terakhir',
  }) {
    return getOrdersRawStream().map(
      (list) => computeRevenueSummary(list, chartRange: chartRange),
    );
  }

  /// Stream jumlah laporan/komplain pengguna yang belum terselesaikan secara real-time.
  Stream<int> getOpenReportsCountStream() {
    return _firestore.collection('reports').snapshots().map((snapshot) {
      int open = 0;
      for (final doc in snapshot.docs) {
        final st = (doc.data()['status'] ?? 'open').toString().toLowerCase();
        if (st != 'resolved' && st != 'selesai' && st != 'closed') {
          open++;
        }
      }
      return open;
    });
  }

  /// Stream realtime data pendapatan & total trip dari Firestore (tanpa angka dummy).
  Stream<Map<String, dynamic>> getDashboardRevenueAndTripsStream() {
    return getRevenueSummaryStream().map((s) {
      return {
        'revenueText': 'Rp ${WalletService.formatRupiah(s.totalAdminCommission)}',
        'grossRevenueText': 'Rp ${WalletService.formatRupiah(s.totalGrossRevenue)}',
        'rawRevenue': s.totalAdminCommission,
        'rawGrossRevenue': s.totalGrossRevenue,
        'weeklyTripText': '${s.completedTrips}',
        'completedTrips': s.completedTrips,
        'activeTrips': s.activeTrips,
        'issueTrips': s.issueTrips,
      };
    });
  }

  /// Stream aktivitas terkini (Live Activity Feed) murni dari Firestore tanpa data dummy.
  Stream<List<Map<String, dynamic>>> getLiveActivitiesStream() {
    return getRevenueSummaryStream().map((summary) {
      return summary.recentTransactions.map((tx) {
        final iconKey = switch (tx.serviceType) {
          'makan' || 'food' => 'food',
          'titip' || 'jastip' => 'jastip',
          _ => tx.status == 'completed' ? 'check' : 'ride',
        };
        return {
          'id': tx.id,
          'title': tx.title,
          'desc': tx.subtitle,
          'time': tx.timeAgo,
          'icon': iconKey,
          'amount': 'Rp ${WalletService.formatRupiah(tx.grossAmount)}',
          'commission': tx.adminCommission > 0
              ? '+Rp ${WalletService.formatRupiah(tx.adminCommission)}'
              : '-',
          'status': tx.status,
        };
      }).toList();
    });
  }

  /// Kirim pengumuman kampus ke Firestore (Broadcast Alert)
  Future<void> sendBroadcastAnnouncement({
    required String title,
    required String message,
    required String targetRole,
  }) async {
    await _announcementsCol.add({
      'title': title,
      'message': message,
      'target': targetRole,
      'sender': 'Administrator Kampus',
      'createdAt': DateTime.now().toIso8601String(),
    });
  }

  /// Buat kupon promo baru dan simpan ke Firestore
  Future<void> createPromoVoucher({
    required String code,
    required String title,
    required int discount,
    required int minOrder,
  }) async {
    await _promosCol.add({
      'code': code.toUpperCase().trim(),
      'title': title,
      'description': 'Potongan Rp $discount min belanja Rp $minOrder',
      'discountType': 'fixed',
      'discountValue': discount,
      'minOrder': minOrder,
      'isActive': true,
      'validFrom': DateTime.now().toIso8601String(),
      'validUntil': DateTime.now().add(const Duration(days: 30)).toIso8601String(),
    });
  }

  /// Update status aktif/suspend driver atau user di Firestore
  Future<void> updateDriverActiveStatus(String uid, bool isActive) async {
    await _usersCol.doc(uid).update({
      'isActive': isActive,
      'updatedAt': DateTime.now().toIso8601String(),
    });
  }

  /// Update status izin narik / verifikasi driver secara menyeluruh:
  /// - `'approved'`: disetujui Admin, driver boleh online & mengambil tumpangan.
  /// - `'pending'`: menunggu persetujuan Admin, driver bisa login tapi belum bisa narik.
  /// - `'rejected'`: ditolak Admin, driver tidak bisa narik.
  /// Otomatis mematikan status online driver jika izin narik dicabut/ditolak,
  /// serta mengirim notifikasi realtime ke `users/{uid}/notifications`.
  Future<void> updateDriverApprovalStatus({
    required String uid,
    required String status,
    String? note,
    String? adminName,
  }) async {
    final normalized = (status == 'approved' || status == 'rejected')
        ? status
        : 'pending';
    final bool canDrive = normalized == 'approved';
    final now = DateTime.now().toIso8601String();
    final trimmedNote = (note ?? '').trim();

    final updateData = <String, dynamic>{
      'isVerified': canDrive,
      'verificationStatus': normalized,
      'verificationNote': trimmedNote,
      'verifiedAt': now,
      if (adminName != null && adminName.trim().isNotEmpty)
        'verifiedBy': adminName.trim(),
      'updatedAt': now,
    };

    if (!canDrive) {
      updateData['isOnline'] = false;
      updateData['driverProfile'] = {
        'isOnline': false,
        'status': 'offline',
      };
    }

    final batch = _firestore.batch();
    batch.set(_usersCol.doc(uid), updateData, SetOptions(merge: true));
    if (!canDrive) {
      batch.set(
        _usersCol.doc(uid).collection('driver_profile').doc('default'),
        {
          'isOnline': false,
          'status': 'offline',
        },
        SetOptions(merge: true),
      );
    }
    await batch.commit();

    final String notifTitle;
    final String notifBody;
    if (normalized == 'approved') {
      notifTitle = 'Akun Driver Disetujui Admin';
      notifBody = trimmedNote.isNotEmpty
          ? 'Selamat! Akun driver Anda telah disetujui dan kini sudah bisa narik serta mengambil tumpangan. Catatan: $trimmedNote'
          : 'Selamat! Akun driver Anda telah disetujui Admin. Anda sekarang bisa mengaktifkan Mode Siap Narik dan mengambil tumpangan.';
    } else if (normalized == 'rejected') {
      notifTitle = 'Pendaftaran Driver Belum Disetujui';
      notifBody = trimmedNote.isNotEmpty
          ? 'Status akun driver Anda ditolak Admin sehingga belum bisa narik. Alasan: $trimmedNote'
          : 'Status akun driver Anda belum disetujui Admin sehingga belum bisa mengambil tumpangan.';
    } else {
      notifTitle = 'Izin Narik Menunggu Persetujuan';
      notifBody = trimmedNote.isNotEmpty
          ? 'Status driver Anda dikembalikan ke Menunggu Persetujuan Admin (belum bisa narik). Catatan: $trimmedNote'
          : 'Status driver Anda dikembalikan ke Menunggu Persetujuan Admin. Anda sementara belum dapat mengambil tumpangan.';
    }

    await NotificationService.addNotification(
      uid: uid,
      title: notifTitle,
      body: notifBody,
      type: 'system',
    );
  }

  /// Update status verifikasi driver (Approve / Pending) — wrapper kompatibel.
  Future<void> updateDriverVerification(String uid, bool isVerified) async {
    await updateDriverApprovalStatus(
      uid: uid,
      status: isVerified ? 'approved' : 'pending',
    );
  }

  /// Menambahkan user/driver baru secara langsung ke Firestore
  Future<void> addUser(UserModel user) async {
    await _usersCol.doc(user.uid).set(user.toMap());
  }

  /// Fungsi bantuan untuk mengisi data contoh (Seed) Mahasiswa dan Driver ke Firestore
  Future<int> seedSampleDriversIfEmpty() async {
    final snapshot = await _usersCol.limit(1).get();

    // Jika sudah ada data di Firebase, tidak perlu seed
    if (snapshot.docs.isNotEmpty) {
      return 0;
    }

    final now = DateTime.now();
    final sampleUsers = [
      // 1. Mahasiswa (Penumpang)
      UserModel(
        uid: 'mhs_01',
        name: 'Andi Pratama',
        email: 'andi.pratama@ui.ac.id',
        username: 'andipratama',
        nim: '2208101045',
        phone: '0812-1122-3344',
        photoUrl: 'https://images.unsplash.com/photo-1534528741775-53994a69daeb?w=200',
        role: 'mahasiswa',
        facultas: 'Fakultas Ilmu Komputer',
        ktmUrl: 'https://images.unsplash.com/photo-1544717305-2782549b5136?w=600',
        ktmStorage: 'storage',
        isVerified: true,
        isActive: true,
        rating: 5.0,
        totalTrips: 48,
        createdAt: now.subtract(const Duration(days: 90)),
        updatedAt: now,
      ),
      UserModel(
        uid: 'mhs_02',
        name: 'Siti Aisyah',
        email: 'siti.aisyah@ui.ac.id',
        username: 'sitiaisyah',
        nim: '2109203011',
        phone: '0857-8899-0011',
        photoUrl: 'https://images.unsplash.com/photo-1517841905240-472988babdf9?w=200',
        role: 'mahasiswa',
        facultas: 'Fakultas Ekonomi dan Bisnis',
        ktmUrl: 'https://images.unsplash.com/photo-1586281380349-632531db7ed4?w=600',
        ktmStorage: 'storage',
        isVerified: true,
        isActive: true,
        rating: 4.9,
        totalTrips: 62,
        createdAt: now.subtract(const Duration(days: 75)),
        updatedAt: now,
      ),
      // 2. Driver Mahasiswa
      UserModel(
        uid: 'drv_mhs_01',
        name: 'Dimas Anggara',
        email: 'dimas.anggara@ui.ac.id',
        username: 'dimas.anggara',
        nim: '2205356012',
        phone: '0812-3344-5566',
        photoUrl: 'https://images.unsplash.com/photo-1535713875002-d1d0cf377fde?w=200',
        role: 'driver_kampus',
        facultas: 'Fakultas Ilmu Komputer',
        ktmUrl: 'https://images.unsplash.com/photo-1544717305-2782549b5136?w=600',
        ktmStorage: 'storage',
        vehiclePlate: 'BK 4120 KLP',
        vehicleBrand: 'Honda Vario 125',
        isVerified: true,
        isActive: true,
        rating: 4.9,
        totalTrips: 342,
        createdAt: now.subtract(const Duration(days: 60)),
        updatedAt: now,
      ),
      UserModel(
        uid: 'drv_mhs_02',
        name: 'Rian Hidayat',
        email: 'rian.hidayat@ui.ac.id',
        username: 'rian.hidayat',
        nim: '2105102033',
        phone: '0813-9900-1122',
        photoUrl: 'https://images.unsplash.com/photo-1527980965255-d3b416303d12?w=200',
        role: 'driver_kampus',
        facultas: 'Fakultas Teknik Mesin',
        ktmUrl: 'https://images.unsplash.com/photo-1586281380349-632531db7ed4?w=600',
        ktmStorage: 'storage',
        vehiclePlate: 'BK 6678 TYU',
        vehicleBrand: 'Honda Beat Street',
        isVerified: true,
        isActive: true,
        rating: 4.8,
        totalTrips: 198,
        createdAt: now.subtract(const Duration(days: 45)),
        updatedAt: now,
      ),
      // 3. Driver Umum
      UserModel(
        uid: 'drv_umum_01',
        name: 'Agus Prabowo',
        email: 'agus.prabowo@gmail.com',
        username: 'agus.prabowo',
        nik: '1271092801850003',
        phone: '0857-1122-3344',
        photoUrl: 'https://images.unsplash.com/photo-1570295999919-56ceb5ecca61?w=200',
        role: 'driver_umum',
        facultas: null,
        ktpUrl: 'https://images.unsplash.com/photo-1506794778202-cad84cf45f1d?w=600',
        vehiclePlate: 'BK 5590 XZZ',
        vehicleBrand: 'Yamaha Jupiter Z',
        isVerified: true,
        isActive: true,
        rating: 4.7,
        totalTrips: 512,
        createdAt: now.subtract(const Duration(days: 120)),
        updatedAt: now,
      ),
      UserModel(
        uid: 'drv_umum_02',
        name: 'Samsul Arifin',
        email: 'samsul.arifin@gmail.com',
        username: 'samsul.arifin',
        nik: '1271081504900002',
        phone: '0822-4455-8899',
        photoUrl: 'https://images.unsplash.com/photo-1580489944761-15a19d654956?w=200',
        role: 'driver_umum',
        facultas: null,
        ktpUrl: 'https://images.unsplash.com/photo-1472099645785-5658abf4ff4e?w=600',
        vehiclePlate: 'BK 3012 WQA',
        vehicleBrand: 'Honda Supra X',
        isVerified: true,
        isActive: false, // Suspended
        rating: 3.4,
        totalTrips: 85,
        createdAt: now.subtract(const Duration(days: 30)),
        updatedAt: now,
      ),
    ];

    final batch = _firestore.batch();
    for (var user in sampleUsers) {
      batch.set(_usersCol.doc(user.uid), user.toMap());
    }
    await batch.commit();

    return sampleUsers.length;
  }
}
