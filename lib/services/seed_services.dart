import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:gas_kampusapp/services/zone_service.dart';
import '../firebase_options.dart';
import 'auth_services.dart';
import 'voucher_service.dart';

/// Mengisi data dummy ke Firebase (Auth + Firestore). Hanya untuk development.
/// Akun demo (password semua: gaskampus123):
///   mahasiswa  -> username "mahasiswa",  NIM "140610240001", HP "081200000001"
///   mahasiswa2 -> username "mahasiswa2", NIM "140610240010", HP "081200000010"
///   mahasiswa3 -> username "mahasiswa3", NIM "140610240011", HP "081200000011"
///   driverm    -> username "driverm",    NIM "140810230002", HP "081200000002"
///   driverm2   -> username "driverm2",   NIM "140810230012", HP "081200000012"
///   driverm3   -> username "driverm3",   NIM "241402099",    HP "081200000019" (1 zona dengan NIM 241402011)
///   driveru    -> username "driveru",    tanpa NIM,          HP "081200000003"
///   driveru2   -> username "driveru2",   tanpa NIM,          HP "081200000013"
///   merchant   -> username "merchant",   Warung Geprek Bunda USU
///   merchant2  -> username "merchant2",  Kedai Kopi & Mie Fasilkom
///   admin      -> username "admin",      tanpa NIM,          tanpa HP
class SeedService {
  final FirebaseAuth _auth = FirebaseAuth.instance;
  final FirebaseFirestore _db = FirebaseFirestore.instance;

  static const String demoPassword = 'gaskampus123';
  static const String targetStudentNim = '241402011';
  static const String companionDriverUsername = 'driverm3';
  static const String companionDriverEmail = 'driverm3.demo@gaskampus-dev.com';
  static bool _startupSeedCompleted = false;
  static Future<void>? _startupSeedInFlight;

  static final List<Map<String, dynamic>> _demoUsers = [
    // ── Mahasiswa ────────────────────────────────────────────────────────────
    {
      'username': 'mahasiswa',
      'email': 'mahasiswa.demo@gaskampus-dev.com',
      'name': 'Ahmad Zaki',
      'role': 'mahasiswa',
      'nim': '140610240001',
      'phone': '081200000001',
      'facultas': 'FISIP',
      'isVerified': true,
      'walletBalance': 75000,
      'walletCoins': 3500,
    },
    {
      'username': 'mahasiswa2',
      'email': 'mahasiswa2.demo@gaskampus-dev.com',
      'name': 'Siti Nurhaliza',
      'role': 'mahasiswa',
      'nim': '140610240010',
      'phone': '081200000010',
      'facultas': 'FT',
      'jurusan': 'KIMIA', // Zona B
      'isVerified': true,
      'walletBalance': 125000,
      'walletCoins': 8200,
    },
    {
      'username': 'mahasiswa3',
      'email': 'mahasiswa3.demo@gaskampus-dev.com',
      'name': 'Rafi Alamsyah',
      'role': 'mahasiswa',
      'nim': '140610240011',
      'phone': '081200000011',
      'facultas': 'FMIPA',
      'isVerified': true,
      'walletBalance': 32000,
      'walletCoins': 1250,
    },

    // ── Driver Kampus ────────────────────────────────────────────────────────
    {
      'username': 'driverm',
      'email': 'driverm.demo@gaskampus-dev.com',
      'name': 'Budi Santoso',
      'role': 'driver_kampus',
      'nim': '140810230002',
      'phone': '081200000002',
      'facultas': 'FMIPA',
      'isVerified': true,
      'rating': 4.9,
      'totalTrips': 120,
      'walletBalance': 210000,
      'walletCoins': 500,
      'driverProfile': {
        'vehicleType': 'motor',
        'vehiclePlate': 'BK 1234 GKS',
        'vehicleBrand': 'Honda Vario 125',
        'isOnline': true,
      },
      'schedules': [
        // Senin–Jumat (1..5) di Zona D (FMIPA) dengan 4 jam mulai per hari
        for (int day = 1; day <= 5; day++) ...[
          {'courseName': 'Kalkulus II', 'room': 'R.101', 'building': 'Gedung FMIPA', 'dayOfWeek': day, 'startTime': '08:00', 'endTime': '09:40'},
          {'courseName': 'Fisika Dasar', 'room': 'R.204', 'building': 'Gedung FMIPA', 'dayOfWeek': day, 'startTime': '10:00', 'endTime': '11:40'},
          {'courseName': 'Statistika Matematika', 'room': 'R.302', 'building': 'Gedung FMIPA', 'dayOfWeek': day, 'startTime': '13:00', 'endTime': '14:40'},
          {'courseName': 'Praktikum Komputasi', 'room': 'Lab FMIPA 2', 'building': 'Gedung FMIPA', 'dayOfWeek': day, 'startTime': '15:30', 'endTime': '17:10', 'courseType': 'praktikum'},
        ],
      ],
    },
    {
      'username': 'driverm2',
      'email': 'driverm2.demo@gaskampus-dev.com',
      'name': 'Siti Aminah',
      'role': 'driver_kampus',
      'nim': '140810230012',
      'phone': '081200000012',
      'facultas': 'FEB',
      'isVerified': true,
      'rating': 5.0,
      'totalTrips': 98,
      'walletBalance': 165000,
      'walletCoins': 750,
      'driverProfile': {
        'vehicleType': 'motor',
        'vehiclePlate': 'BK 4567 KMP',
        'vehicleBrand': 'Yamaha Fazzio',
        'isOnline': true,
      },
      'schedules': [
        // Senin–Jumat (1..5) di Zona F (FEB) dengan 4 jam mulai per hari
        for (int day = 1; day <= 5; day++) ...[
          {'courseName': 'Ekonomi Mikro', 'room': 'R.101', 'building': 'Gedung FEB', 'dayOfWeek': day, 'startTime': '08:00', 'endTime': '09:40'},
          {'courseName': 'Akuntansi Dasar', 'room': 'R.205', 'building': 'Gedung FEB', 'dayOfWeek': day, 'startTime': '10:00', 'endTime': '11:40'},
          {'courseName': 'Manajemen Keuangan', 'room': 'R.301', 'building': 'Gedung FEB', 'dayOfWeek': day, 'startTime': '13:00', 'endTime': '14:40'},
          {'courseName': 'Ekonomi Makro', 'room': 'R.104', 'building': 'Gedung FEB', 'dayOfWeek': day, 'startTime': '15:30', 'endTime': '17:10'},
        ],
      ],
    },
    {
      'username': 'driverm3',
      'email': 'driverm3.demo@gaskampus-dev.com',
      'name': 'Dimas Pratama',
      'role': 'driver_kampus',
      'nim': '241402099',
      'phone': '081200000019',
      'facultas': 'FASILKOMTI',
      'isVerified': true,
      'rating': 4.9,
      'totalTrips': 84,
      'walletBalance': 185000,
      'walletCoins': 600,
      'driverProfile': {
        'vehicleType': 'motor',
        'vehiclePlate': 'BK 2414 TI',
        'vehicleBrand': 'Honda Beat Deluxe',
        'isOnline': true,
      },
      'schedules': [
        // Senin–Jumat (1..5) di Zona A (Fasilkom-TI — 1 zona dengan NIM 241402011 / San Jossye)
        for (int day = 1; day <= 5; day++) ...[
          {'courseName': 'Pemrograman Mobile', 'room': 'Lab TI 1', 'building': 'Gedung Fasilkom-TI USU', 'dayOfWeek': day, 'startTime': '08:00', 'endTime': '09:40'},
          {'courseName': 'Basis Data Lanjut', 'room': 'R.202', 'building': 'Gedung Fasilkom-TI USU', 'dayOfWeek': day, 'startTime': '10:00', 'endTime': '11:40'},
          {'courseName': 'Jaringan Komputer', 'room': 'R.305', 'building': 'Gedung Fasilkom-TI USU', 'dayOfWeek': day, 'startTime': '13:00', 'endTime': '14:40'},
        ],
      ],
    },

    // ── Driver Umum ──────────────────────────────────────────────────────────
    {
      'username': 'driveru',
      'email': 'driveru.demo@gaskampus-dev.com',
      'name': 'Agus Prabowo',
      'role': 'driver_umum',
      'nik': '1271012345670001',
      // tanpa NIM
      'phone': '081200000003',
      'isVerified': true,
      'rating': 4.7,
      'totalTrips': 512,
      'walletBalance': 340000,
      'walletCoins': 300,
      'driverProfile': {
        'vehicleType': 'motor',
        'vehiclePlate': 'BK 5678 UMM',
        'vehicleBrand': 'Honda Beat',
        'isOnline': true,
      },
    },
    {
      'username': 'driveru2',
      'email': 'driveru2.demo@gaskampus-dev.com',
      'name': 'Rizky Pratama',
      'role': 'driver_umum',
      'nik': '1271012345670013',
      // tanpa NIM
      'phone': '081200000013',
      'isVerified': true,
      'rating': 4.8,
      'totalTrips': 310,
      'walletBalance': 85000,
      'walletCoins': 100,
      'driverProfile': {
        'vehicleType': 'motor',
        'vehiclePlate': 'BK 9012 UMM',
        'vehicleBrand': 'Honda Beat Street',
        'isOnline': false,
      },
    },

    // ── Merchant Toko Makanan ───────────────────────────────────────────────
    {
      'username': 'merchant',
      'email': 'merchant.demo@gaskampus-dev.com',
      'name': 'Ibu Sari (Warung Bunda)',
      'role': 'merchant',
      'phone': '081200008801',
      'isVerified': true,
      'walletBalance': 0,
      'walletCoins': 0,
      'merchantProfile': {
        'name': 'Warung Geprek Bunda USU',
        'category': 'Ayam & Nasi',
        'address': 'Kantin Pusat USU Lt. 1, Jl. Universitas No. 9, Medan',
        'latitude': 3.5628,
        'longitude': 98.6578,
        'bannerHeadline': 'Gratis Es Teh setiap pembelian Paket Komplit!',
        'bannerTheme': 'orange',
        'bannerData': '',
        'isOpen': true,
        'rating': 4.9,
        'menus': [
          {
            'id': 'm1',
            'name': 'Paket Ayam Geprek Komplit',
            'description': 'Nasi putih, ayam geprek sambal bawang, tahu & lalapan',
            'price': 15000,
            'category': 'Paket Hemat',
            'imageData': '',
            'isAvailable': true,
          },
          {
            'id': 'm2',
            'name': 'Ayam Bakar Madu + Nasi',
            'description': 'Bumbu madu bakar khas dengan sambal kecap terasi',
            'price': 18000,
            'category': 'Makanan Berat',
            'imageData': '',
            'isAvailable': true,
          },
          {
            'id': 'm3',
            'name': 'Es Teh Manis Jumbo',
            'description': 'Segar dingin manis pas untuk menemani makan siang',
            'price': 5000,
            'category': 'Minuman',
            'imageData': '',
            'isAvailable': true,
          },
        ],
      },
    },
    {
      'username': 'merchant2',
      'email': 'merchant2.demo@gaskampus-dev.com',
      'name': 'Bang Rizky (Kedai Fasilkom)',
      'role': 'merchant',
      'phone': '081200008802',
      'isVerified': true,
      'walletBalance': 0,
      'walletCoins': 0,
      'merchantProfile': {
        'name': 'Kedai Kopi & Mie Fasilkom',
        'category': 'Kopi & Minuman',
        'address': 'Jl. Dr. T. Mansyur Pintu 1 USU, Padang Bulan, Medan',
        'latitude': 3.5648,
        'longitude': 98.6562,
        'bannerHeadline': 'Kopi Susu Gula Aren mulai Rp 10.000 khusus Mahasiswa!',
        'bannerTheme': 'lime',
        'bannerData': '',
        'isOpen': true,
        'rating': 4.8,
        'menus': [
          {
            'id': 'k1',
            'name': 'Es Kopi Susu Gula Aren',
            'description': 'Espresso robusta Medan + susu segar + gula aren asli',
            'price': 12000,
            'category': 'Minuman',
            'imageData': '',
            'isAvailable': true,
          },
          {
            'id': 'k2',
            'name': 'Mie Ayam Jamur Spesial',
            'description': 'Mie kenyal dengan topping ayam kecap & pangsit renyah',
            'price': 16000,
            'category': 'Makanan Berat',
            'imageData': '',
            'isAvailable': true,
          },
          {
            'id': 'k3',
            'name': 'Roti Bakar Coklat Keju',
            'description': 'Roti tebal panggang mentega isi coklat lumer & keju parut',
            'price': 10000,
            'category': 'Snack & Cemilan',
            'imageData': '',
            'isAvailable': true,
          },
        ],
      },
    },

    // ── Admin ────────────────────────────────────────────────────────────────
    {
      'username': 'admin',
      'email': 'admin.demo@gaskampus-dev.com',
      'name': 'Admin Kampus',
      'role': 'admin',
      // tanpa NIM, tanpa HP
      'isVerified': true,
      'walletBalance': 0,
      'walletCoins': 0,
    },
  ];

  /// Buat akun demo di Auth + profil + login_index di Firestore. Aman dijalankan berulang.
  Future<List<String>> seedDemoAccounts() async {
    final log = <String>[];
    final now = DateTime.now().toIso8601String();

    for (final u in _demoUsers) {
      final email = u['email'] as String? ?? '${u['username']}@gaskampus-dev.com';
      final username = u['username'] as String;
      String uid;

      // ── 1. Buat / ambil akun Auth ──────────────────────────────────────────
      try {
        final cred = await _auth.createUserWithEmailAndPassword(
          email: email,
          password: demoPassword,
        );
        uid = cred.user!.uid;
        log.add('Auth dibuat: $email');
      } on FirebaseAuthException catch (e) {
        if (e.code != 'email-already-in-use') rethrow;
        final cred = await _auth.signInWithEmailAndPassword(
          email: email,
          password: demoPassword,
        );
        uid = cred.user!.uid;
        log.add('Auth sudah ada: $email');
      }

      // ── 2. Normalisasi identifier ──────────────────────────────────────────
      final normalizedUsername = AuthService.normalizeIdentifier(username);
      final String? normalizedNim = u['nim'] != null
          ? AuthService.normalizeIdentifier(u['nim'] as String)
          : null;
      final String? normalizedPhone = u['phone'] != null
          ? AuthService.normalizeIdentifier(u['phone'] as String)
          : null;

      // ── 3. Tulis users/{uid} dan login_index dalam satu batch ──────────────
      final dp = u['driverProfile'] as Map<String, dynamic>?;
      final bool isOnline = dp != null ? (dp['isOnline'] == true) : false;

      final batch = _db.batch();

      batch.set(_db.collection('users').doc(uid), {
        'name': u['name'],
        'email': email,
        'username': normalizedUsername,
        'nim': normalizedNim,
        'phone': normalizedPhone,
        'photoUrl': null,
        'role': u['role'],
        'facultas': u['facultas'],
        'jurusan': u['jurusan'],
        'isVerified': u['isVerified'] ?? false,
        'verificationStatus': (u['isVerified'] == true) ? 'approved' : 'pending',
        'isActive': true,
        'isOnline': isOnline,
        'vehiclePlate': dp?['vehiclePlate'],
        'vehicleBrand': dp?['vehicleBrand'],
        'rating': u['rating'] ?? 0.0,
        'totalTrips': u['totalTrips'] ?? 0,
        'createdAt': now,
        'updatedAt': now,
      });

      // login_index: username (selalu ada)
      batch.set(_db.collection('login_index').doc(normalizedUsername), {
        'email': email,
        'uid': uid,
        'type': 'username',
      });

      // login_index: NIM (jika ada)
      if (normalizedNim != null) {
        batch.set(_db.collection('login_index').doc(normalizedNim), {
          'email': email,
          'uid': uid,
          'type': 'nim',
        });
      }

      // login_index: phone (jika ada)
      if (normalizedPhone != null) {
        batch.set(_db.collection('login_index').doc(normalizedPhone), {
          'email': email,
          'uid': uid,
          'type': 'phone',
        });
      }

      await batch.commit();

      // ── 4. Sub-collection driver_profile ───────────────────────────────────
      if (dp != null) {
        await _db
            .collection('users')
            .doc(uid)
            .collection('driver_profile')
            .doc(uid)
            .set({
          ...dp,
          'status': isOnline ? 'available' : 'offline',
          'memberSince': now,
        });
      }

      // ── 5. Sub-collection schedules ────────────────────────────────────────
      final schedules = (u['schedules'] as List? ?? []);
      for (var i = 0; i < schedules.length; i++) {
        final s = schedules[i] as Map<String, dynamic>;
        await _db
            .collection('users')
            .doc(uid)
            .collection('schedules')
            .doc('seed_$i')
            .set({
          'userId': uid,
          'courseType': 'regular',
          ...s,
          'createdAt': now,
        });
      }

      // ── 6. Wallet ─────────────────────────────────────────────────────────
      final walletBal = u['walletBalance'] ?? 0;
      await _db.collection('wallets').doc(uid).set({
        'userId': uid,
        'balance': walletBal,
        'coins': u['walletCoins'] ?? 0,
        'updatedAt': now,
      });

      // Transaksi awal dompet demo
      await _db
          .collection('wallets')
          .doc(uid)
          .collection('transactions')
          .doc('init_balance')
          .set({
        'transactionId': 'init_balance',
        'walletId': uid,
        'type': 'topup',
        'amount': walletBal,
        'description': 'Saldo Awal Akun Demo',
        'createdAt': now,
      });

      // ── 7. Dokumen (KTP untuk Driver Umum, KTM untuk Mahasiswa) ─────────────
      if (u['role'] == 'driver_umum') {
        final nik = u['nik'] ?? '1271012345670001';
        // Subkoleksi documents/ktp
        await _db
            .collection('users')
            .doc(uid)
            .collection('documents')
            .doc('ktp')
            .set({
          'base64':
              '/9j/4AAQSkZJRgABAQEASABIAAD/2wBDAP//////////////////////////////////////////////////////////////////////////////////////wgALCAABAAEBAREA/8QAFBABAAAAAAAAAAAAAAAAAAAAAP/aAAgBAQABPxA=',
          'contentType': 'image/jpeg',
          'fileName': 'scaled_IMG_0226.jpg',
          'nik': nik,
          'uploadedAt': now,
          'docType': 'ktp',
        });

        // Subkoleksi documents/sim
        await _db
            .collection('users')
            .doc(uid)
            .collection('documents')
            .doc('sim')
            .set({
          'base64':
              '/9j/4AAQSkZJRgABAQEASABIAAD/2wBDAP//////////////////////////////////////////////////////////////////////////////////////wgALCAABAAEBAREA/8QAFBABAAAAAAAAAAAAAAAAAAAAAP/aAAgBAQABPxA=',
          'contentType': 'image/jpeg',
          'fileName': 'sim_c_driver.jpg',
          'uploadedAt': now,
          'docType': 'sim',
        });

        // Buat 1 contoh pesanan aktif dan 1 riwayat selesai untuk driver umum
        if (username == 'driveru') {
          // Order Selesai (GasPay)
          await _db.collection('orders').doc('demo_order_completed').set({
            'orderId': 'demo_order_completed',
            'driverId': uid,
            'passengerName': 'Andi Pratama',
            'passengerPhone': '08123456789',
            'passengerRole': 'mahasiswa',
            'pickupAddress': 'Stasiun Medan',
            'dropoffAddress': 'Gedung C - Zona B (Fakultas Teknik USU)',
            'destinationZoneId': 'Zona B',
            'fareAmount': 15000,
            'commissionAmount': 2250,
            'netEarnings': 12750,
            'paymentMethod': 'GasPay',
            'matchTier': 3,
            'distanceKm': 2.5,
            'status': 'completed',
            'createdAt': DateTime.now().subtract(const Duration(hours: 2)).toIso8601String(),
            'completedAt': DateTime.now().subtract(const Duration(hours: 1)).toIso8601String(),
          });

          // Transaksi pendapatan
          await _db
              .collection('wallets')
              .doc(uid)
              .collection('transactions')
              .doc('tx_order_demo')
              .set({
            'transactionId': 'tx_order_demo',
            'walletId': uid,
            'type': 'earning',
            'amount': 12750,
            'description': 'Pendapatan Bersih Trip GasPay #demo_order_completed (Tarif Rp 15.000 - Komisi Rp 2.250)',
            'relatedOrderId': 'demo_order_completed',
            'createdAt': DateTime.now().subtract(const Duration(hours: 1)).toIso8601String(),
          });
        }
      }

      // ── 4b. Koleksi merchants/{uid} untuk role merchant ────────────────────
      final mp = u['merchantProfile'] as Map<String, dynamic>?;
      if (mp != null) {
        await _db.collection('merchants').doc(uid).set({
          'ownerUid': uid,
          'ownerName': u['name'],
          'phone': normalizedPhone ?? '',
          'totalOrders': 0,
          ...mp,
          'createdAt': now,
          'updatedAt': now,
        });
      }

      log.add('Firestore diisi: users/$uid (${u['role']})');
      await _auth.signOut();
    }

    // ── Seed Zona (dijalankan setelah user terakhir masih signed in,
    //    sebelum signOut akhir, agar rules dev terpenuhi) ───────────────────
    // Catatan: loop di atas sudah signOut setiap iterasi, jadi kita sign in
    // kembali dengan akun pertama untuk punya request.auth != null.
    try {
      await _auth.signInWithEmailAndPassword(
        email: _demoUsers.first['email'] as String,
        password: demoPassword,
      );
      await seedZones();
      await seedVouchers();
      await _auth.signOut();
      log.add('Zona & Voucher seeder: 6 zona (A–F) & ${VoucherService.defaultVouchers.length} kupon promo ditulis ke Firestore');
    } catch (e) {
      log.add('Zona / Voucher seeder gagal: $e');
    }

    // ── Seed jadwal One-Way relatif hari ini & jam saat ini untuk presentasi ──
    try {
      final relMsg = await seedRelativeDemoSchedule();
      log.add(relMsg);
    } catch (e) {
      log.add('Jadwal One-Way relatif gagal: $e');
    }

    return log;
  }

  /// Tulis 6 zona USU dari asset GeoJSON ke Firestore `zones/{id}`.
  /// Aman dijalankan berulang (merge). Butuh request.auth != null.
  Future<void> seedZones() async {
    final zones = await ZoneService.parseGeoJsonAsset();
    for (final z in zones) {
      await _db.collection('zones').doc(z.id).set(z.toMap(), SetOptions(merge: true));
    }
  }

  /// Tulis kupon/voucher promo default ke Firestore `vouchers/{id}` (override bersih, tidak duplikat).
  /// Memastikan voucher **Diskon Mahasiswa Baru 50% (`MABAGAS` / `default_1`)** selalu aktif
  /// sebagai voucher default agar langsung bisa disimulasikan.
  Future<void> seedVouchers({bool preserveExistingUsage = false}) async {
    final batch = _db.batch();
    for (final v in VoucherService.defaultVouchers) {
      final ref = _db.collection(VoucherService.collectionName).doc(v.id);
      if (preserveExistingUsage) {
        final existing = await ref.get();
        if (existing.exists) {
          if (v.id == 'default_1') {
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
                'isActive': true,
                'quota': v.quota,
              },
              SetOptions(merge: true),
            );
          }
          continue;
        }
      }
      batch.set(ref, v.toMap(), SetOptions(merge: true));
    }
    await batch.commit();
    VoucherService.invalidateCache();
  }

  static String _buildingForZone(String zoneId) {
    switch (zoneId.toUpperCase()) {
      case 'A':
        return 'Gedung Fasilkom-TI USU';
      case 'B':
        return 'Gedung Fakultas Teknik USU';
      case 'C':
        return 'Gedung Politeknik Negeri Medan';
      case 'D':
        return 'Gedung FMIPA USU';
      case 'E':
        return 'Gedung Fakultas Pertanian USU';
      case 'F':
        return 'Gedung FEB USU';
      default:
        return 'Gedung Fasilkom-TI USU';
    }
  }

  Future<String?> _findUidByNim(String nim) async {
    final normalized = AuthService.normalizeIdentifier(nim);
    try {
      final idx = await _db.collection('login_index').doc(normalized).get();
      final uid = (idx.data()?['uid'] ?? '').toString().trim();
      if (uid.isNotEmpty) return uid;
    } catch (_) {}
    try {
      final q = await _db
          .collection('users')
          .where('nim', isEqualTo: normalized)
          .limit(1)
          .get();
      if (q.docs.isNotEmpty) return q.docs.first.id;
    } catch (_) {}
    return null;
  }

  Future<String?> _findUidByUsername(String username) async {
    final normalized = AuthService.normalizeIdentifier(username);
    try {
      final idx = await _db.collection('login_index').doc(normalized).get();
      final uid = (idx.data()?['uid'] ?? '').toString().trim();
      if (uid.isNotEmpty) return uid;
    } catch (_) {}
    try {
      final q = await _db
          .collection('users')
          .where('username', isEqualTo: normalized)
          .limit(1)
          .get();
      if (q.docs.isNotEmpty) return q.docs.first.id;
    } catch (_) {}
    return null;
  }

  /// Buat/pastikan akun Driver Mahasiswa `driverm3` (1 zona dengan NIM `241402011`)
  /// tersedia di Firebase Auth + Firestore **tanpa** mengganggu sesi user yang sedang login.
  Future<String?> _ensureCompanionDriverAccountWithoutSignOut({
    required String facultas,
    String? jurusan,
  }) async {
    final existingUid = await _findUidByUsername(companionDriverUsername);
    if (existingUid != null) return existingUid;

    FirebaseApp? auxApp;
    try {
      auxApp = await Firebase.initializeApp(
        name: 'seeder_companion_${DateTime.now().millisecondsSinceEpoch}',
        options: DefaultFirebaseOptions.currentPlatform,
      );
      final auxAuth = FirebaseAuth.instanceFor(app: auxApp);
      final auxDb = FirebaseFirestore.instanceFor(app: auxApp);

      String uid;
      try {
        final cred = await auxAuth.createUserWithEmailAndPassword(
          email: companionDriverEmail,
          password: demoPassword,
        );
        uid = cred.user!.uid;
      } on FirebaseAuthException catch (e) {
        if (e.code != 'email-already-in-use') rethrow;
        final cred = await auxAuth.signInWithEmailAndPassword(
          email: companionDriverEmail,
          password: demoPassword,
        );
        uid = cred.user!.uid;
      }

      final now = DateTime.now().toIso8601String();
      const normUser = companionDriverUsername;
      final normNim = AuthService.normalizeIdentifier('241402099');
      final normPhone = AuthService.normalizeIdentifier('081200000019');

      final batch = auxDb.batch();
      batch.set(
        auxDb.collection('users').doc(uid),
        {
          'name': 'Dimas Pratama',
          'email': companionDriverEmail,
          'username': normUser,
          'nim': normNim,
          'phone': normPhone,
          'photoUrl': null,
          'role': 'driver_kampus',
          'facultas': facultas,
          'jurusan': jurusan,
          'isVerified': true,
          'verificationStatus': 'approved',
          'isActive': true,
          'isOnline': true,
          'vehiclePlate': 'BK 2414 TI',
          'vehicleBrand': 'Honda Beat Deluxe',
          'rating': 4.9,
          'totalTrips': 84,
          'createdAt': now,
          'updatedAt': now,
        },
        SetOptions(merge: true),
      );
      batch.set(auxDb.collection('login_index').doc(normUser), {
        'email': companionDriverEmail,
        'uid': uid,
        'type': 'username',
      });
      batch.set(auxDb.collection('login_index').doc(normNim), {
        'email': companionDriverEmail,
        'uid': uid,
        'type': 'nim',
      });
      batch.set(auxDb.collection('login_index').doc(normPhone), {
        'email': companionDriverEmail,
        'uid': uid,
        'type': 'phone',
      });
      await batch.commit();

      await auxDb
          .collection('users')
          .doc(uid)
          .collection('driver_profile')
          .doc(uid)
          .set({
        'vehicleType': 'motor',
        'vehiclePlate': 'BK 2414 TI',
        'vehicleBrand': 'Honda Beat Deluxe',
        'isOnline': true,
        'status': 'available',
        'memberSince': now,
      }, SetOptions(merge: true));

      await auxDb.collection('wallets').doc(uid).set({
        'userId': uid,
        'balance': 185000,
        'coins': 600,
        'updatedAt': now,
      }, SetOptions(merge: true));

      await auxAuth.signOut();
      return uid;
    } catch (_) {
      return null;
    } finally {
      if (auxApp != null) {
        try {
          await auxApp.delete();
        } catch (_) {}
      }
    }
  }

  /// Seeding otomatis satu kali setiap aplikasi pertama kali berjalan:
  /// 1. Memastikan 6 zona kampus USU & voucher default (**Diskon Mahasiswa Baru 50% / `MABAGAS`**) siap pakai.
  /// 2. Memperbarui jadwal kuliah hari ini (mencatat jam saat ini + 20 menit, gap aman > 3 menit)
  ///    untuk mahasiswa NIM `241402011` (San Jossye) **dan** Driver Mahasiswa 1 zona (`driverm3`)
  ///    dengan fakultas/zona otomatis disamakan agar simulasi One-Way langsung berjalan.
  /// 3. Tidak pernah mengeluarkan sesi user yang sudah login otomatis.
  Future<void> ensureStartupDemoSeed() {
    if (_startupSeedCompleted) return Future.value();
    _startupSeedInFlight ??= _runStartupDemoSeed().whenComplete(() {
      _startupSeedCompleted = true;
      _startupSeedInFlight = null;
    });
    return _startupSeedInFlight!;
  }

  Future<void> _runStartupDemoSeed() async {
    try {
      final currentUser = _auth.currentUser;
      if (currentUser == null) {
        // Pastikan driver 1 zona (driverm3) tersedia (cepat, 1 akun saja, tidak timeout)
        await _ensureCompanionDriverAccountWithoutSignOut(
          facultas: 'FASILKOMTI',
        );
        // Login sebentar dengan driverm3 untuk menulis zona, voucher Mahasiswa Baru 50%,
        // dan jadwal kuliah hari ini (NIM 241402011 + driverm3)
        await _auth.signInWithEmailAndPassword(
          email: companionDriverEmail,
          password: demoPassword,
        );
        try {
          await _syncZonesVouchersAndOneWayForSignedInSession();
        } finally {
          await _auth.signOut();
        }
      } else {
        // User sudah auto-login -> jalankan sinkronisasi tanpa memutus sesi aktif
        await _syncZonesVouchersAndOneWayForSignedInSession();
      }
    } catch (_) {}
  }

  Future<void> _syncZonesVouchersAndOneWayForSignedInSession() async {
    // 1. Pastikan voucher Mahasiswa Baru 50% (`MABA50` / `default_maba_50`) & kupon default tersedia
    //    serta reset status klaim demo `default_maba_50` milik NIM 241402011 saat seeder startup jalan
    //    agar setiap cold-start demo bisa langsung membuktikan alur 1× klaim & 1× pakai dari awal.
    try {
      await VoucherService.ensureStudentDefaultVoucher();
      final sanUid = await _findUidByNim(targetStudentNim);
      if (sanUid != null) {
        await _db
            .collection('users')
            .doc(sanUid)
            .collection('claimed_vouchers')
            .doc('default_maba_50')
            .delete();
      }
      VoucherService.invalidateCache();
    } catch (_) {}

    // 2. Pastikan 6 zona USU tersedia
    try {
      final zA = await _db.collection('zones').doc('A').get();
      if (!zA.exists) {
        await seedZones();
      }
    } catch (_) {}

    // 3. Sinkron jadwal One-Way hari ini (jam saat ini + 25 menit) untuk NIM 241402011 & driver 1 zona
    try {
      await seedRelativeOneWayForTargetNim();
    } catch (_) {}
  }

  /// Isi jadwal kuliah HARI INI (mencatat tanggal & waktu saat ini + 25 menit, gap > 3 menit)
  /// untuk mahasiswa NIM `241402011` (San Jossye) dan Driver Mahasiswa `driverm3` dengan
  /// fakultas & zona yang **identik** agar simulasi One-Way langsung cocok.
  /// Membutuhkan `request.auth != null` (aman dipanggil tanpa signOut).
  Future<String> seedRelativeOneWayForTargetNim({
    String targetNim = targetStudentNim,
    DateTime? nowOverride,
  }) async {
    final now = nowOverride ?? DateTime.now();
    DateTime startDt =
        DateTime(now.year, now.month, now.day, now.hour, now.minute)
            .add(const Duration(minutes: 25));
    if (startDt.day != now.day) {
      startDt = DateTime(now.year, now.month, now.day, 23, 50);
    }
    DateTime endDt = startDt.add(const Duration(minutes: 100));
    if (endDt.day != now.day) {
      endDt = DateTime(now.year, now.month, now.day, 23, 59);
    }

    String fmtHm(DateTime dt) =>
        '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';

    final startTime = fmtHm(startDt);
    final endTime = fmtHm(endDt);
    final dayOfWeek = now.weekday;
    final isoNow = now.toIso8601String();

    // Cari user NIM 241402011 (San Jossye) dan baca fakultas/jurusannya secara dinamis
    final studentUid = await _findUidByNim(targetNim);
    String resolvedFacultas = 'FASILKOMTI';
    String? resolvedJurusan;
    if (studentUid != null) {
      final studentSnap = await _db.collection('users').doc(studentUid).get();
      final sData = studentSnap.data() ?? {};
      final rawFac =
          (sData['facultas'] ?? sData['faculty'] ?? '').toString().trim();
      final rawJur =
          (sData['jurusan'] ?? sData['department'] ?? '').toString().trim();
      if (rawFac.isNotEmpty &&
          zoneOfUser(rawFac, rawJur.isEmpty ? null : rawJur) != null) {
        resolvedFacultas = rawFac;
        if (rawJur.isNotEmpty) resolvedJurusan = rawJur;
      }
    }

    final resolvedZone =
        zoneOfUser(resolvedFacultas, resolvedJurusan) ?? 'A';
    final building = _buildingForZone(resolvedZone);
    final courseName = 'Kuliah Terjadwal ($resolvedFacultas · Zona $resolvedZone)';

    // 1. Tulis/perbarui jadwal hari ini untuk NIM 241402011 (tanpa menghapus jadwal manual miliknya)
    if (studentUid != null) {
      await _db
          .collection('users')
          .doc(studentUid)
          .collection('schedules')
          .doc('demo_relative')
          .set({
        'userId': studentUid,
        'courseName': courseName,
        'courseType': 'regular',
        'room': 'R.101',
        'building': building,
        'dayOfWeek': dayOfWeek,
        'startTime': startTime,
        'endTime': endTime,
        'createdAt': isoNow,
      });
      await _db.collection('users').doc(studentUid).set({
        'hasSchedule': true,
        'updatedAt': isoNow,
      }, SetOptions(merge: true));
    }

    // 2. Pastikan Driver Mahasiswa 1 zona (`driverm3`) ada, fakultas/zona identik, online, di luar kampus
    final driverUid = await _ensureCompanionDriverAccountWithoutSignOut(
      facultas: resolvedFacultas,
      jurusan: resolvedJurusan,
    );
    if (driverUid != null) {
      await _db
          .collection('users')
          .doc(driverUid)
          .collection('schedules')
          .doc('demo_relative')
          .set({
        'userId': driverUid,
        'courseName': courseName,
        'courseType': 'regular',
        'room': 'R.101',
        'building': building,
        'dayOfWeek': dayOfWeek,
        'startTime': startTime,
        'endTime': endTime,
        'createdAt': isoNow,
      });
      await _db.collection('users').doc(driverUid).set({
        'facultas': resolvedFacultas,
        'jurusan': resolvedJurusan,
        'isVerified': true,
        'verificationStatus': 'approved',
        'isActive': true,
        'isOnline': true,
        'lastSeenAt': isoNow,
        'lastLat': 3.5595,
        'lastLng': 98.6512,
        'hasSchedule': true,
        'updatedAt': isoNow,
      }, SetOptions(merge: true));
    }

    return 'Jadwal One-Way hari ini (hari ke-$dayOfWeek) $startTime-$endTime disinkronkan untuk NIM $targetNim & $companionDriverUsername ($resolvedFacultas · Zona $resolvedZone · $building).';
  }

  /// Buat jadwal kuliah HARI INI (mengambil tanggal & jam saat seeding dijalankan)
  /// untuk NIM `241402011` (San Jossye) + driver 1 zona (`driverm3`), serta driver demo lainnya.
  Future<String> seedRelativeDemoSchedule({DateTime? nowOverride}) async {
    final now = nowOverride ?? DateTime.now();
    DateTime startDt =
        DateTime(now.year, now.month, now.day, now.hour, now.minute)
            .add(const Duration(minutes: 20));
    if (startDt.day != now.day) {
      startDt = DateTime(now.year, now.month, now.day, 23, 50);
    }
    DateTime endDt = startDt.add(const Duration(minutes: 100));
    if (endDt.day != now.day) {
      endDt = DateTime(now.year, now.month, now.day, 23, 59);
    }

    String fmtHm(DateTime dt) =>
        '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';

    final startTime = fmtHm(startDt);
    final endTime = fmtHm(endDt);
    final dayOfWeek = now.weekday;
    final isoNow = now.toIso8601String();

    final targets = [
      {
        'username': 'driverm',
        'email': 'driverm.demo@gaskampus-dev.com',
        'courseName': 'Kelas Demo One-Way (FMIPA)',
        'room': 'R.101',
        'building': 'Gedung FMIPA USU',
        'isDriver': 'true',
      },
      {
        'username': 'driverm2',
        'email': 'driverm2.demo@gaskampus-dev.com',
        'courseName': 'Kelas Demo One-Way (FEB)',
        'room': 'R.101',
        'building': 'Gedung FEB USU',
        'isDriver': 'true',
      },
    ];

    for (final t in targets) {
      final cred = await _auth.signInWithEmailAndPassword(
        email: t['email']!,
        password: demoPassword,
      );
      final uid = cred.user!.uid;
      final schedCol = _db.collection('users').doc(uid).collection('schedules');

      await schedCol.doc('demo_relative').set({
        'userId': uid,
        'courseName': t['courseName'],
        'courseType': 'regular',
        'room': t['room'],
        'building': t['building'],
        'dayOfWeek': dayOfWeek,
        'startTime': startTime,
        'endTime': endTime,
        'createdAt': isoNow,
      });

      await _db.collection('users').doc(uid).set({
        'isOnline': true,
        'lastSeenAt': isoNow,
        'lastLat': 3.5595,
        'lastLng': 98.6512,
        'hasSchedule': true,
        'updatedAt': isoNow,
      }, SetOptions(merge: true));
      await _auth.signOut();
    }

    // Sinkronisasi utama untuk NIM 241402011 (San Jossye) & driver 1 zona (driverm3)
    String primaryMsg = '';
    try {
      await _auth.signInWithEmailAndPassword(
        email: companionDriverEmail,
        password: demoPassword,
      );
      primaryMsg = await seedRelativeOneWayForTargetNim(nowOverride: now);
    } finally {
      await _auth.signOut();
    }

    return primaryMsg.isNotEmpty
        ? primaryMsg
        : 'Jadwal One-Way hari ini (hari ke-$dayOfWeek) diset $startTime-$endTime.';
  }
}
