import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../models/user_model.dart';
import '../screens/main_pages/jadwal_kuliah_screen.dart';
import '../screens/main_pages/service_order_screen.dart';
import 'form_draft_store.dart';
import 'ride_dispatch_service.dart';

/// Service autentikasi: Firebase Auth (email + password) + profil di Firestore `users/{uid}`.
/// Password TIDAK pernah disimpan di Firestore — hanya di Firebase Auth.
///
/// Login menggunakan `login_index` collection di Firestore:
/// - Document ID = identifier yang sudah dinormalisasi (NIM / username / nomor HP)
/// - Fields: { email, uid, type }
class AuthService {
  final FirebaseAuth _auth = FirebaseAuth.instance;
  final FirebaseFirestore _db = FirebaseFirestore.instance;

  CollectionReference<Map<String, dynamic>> get _users => _db.collection('users');
  CollectionReference<Map<String, dynamic>> get _loginIndex => _db.collection('login_index');

  User? get currentUser => _auth.currentUser;

  // ─── Normalisasi Identifier ────────────────────────────────────────────────

  /// Normalisasi identifier login: trim, lowercase, format nomor HP.
  /// Dipakai saat register, seed, dan login.
  static String normalizeIdentifier(String input) {
    var value = input.trim().toLowerCase();

    // Jika mengandung karakter non-angka khas nomor HP (+ atau -) atau diawali 0/+62,
    // coba normalisasi sebagai nomor HP terlebih dahulu.
    // Hapus semua karakter selain angka dan leading '+'
    final stripped = value.replaceAll(RegExp(r'[^0-9]'), '');

    // Deteksi apakah input bermaksud sebagai nomor HP:
    // - diawali +62 atau 62 (setelah strip)
    // - diawali 0 dan cukup panjang (minimal 9 digit setelah strip)
    if (value.startsWith('+62') || value.startsWith('62') || value.startsWith('0')) {
      String phone = stripped;
      if (phone.startsWith('0')) {
        phone = '62${phone.substring(1)}';
      }
      // Cek apakah hasilnya memenuhi format nomor HP (10-15 digit, diawali 62)
      if (phone.startsWith('62') && phone.length >= 10 && phone.length <= 15) {
        return phone;
      }
    }

    // Bukan nomor HP -> kembalikan apa adanya (trim + lowercase)
    return value;
  }

  /// Deteksi tipe identifier yang sudah dinormalisasi.
  /// - Diawali "62" dan panjang 10–15 digit -> phone
  /// - Seluruhnya angka -> nim
  /// - Selain itu -> username
  static String detectIdentifierType(String normalized) {
    if (RegExp(r'^\d+$').hasMatch(normalized)) {
      if (normalized.startsWith('62') && normalized.length >= 10 && normalized.length <= 15) {
        return 'phone';
      }
      return 'nim';
    }
    return 'username';
  }

  // ─── Register ──────────────────────────────────────────────────────────────

  /// Registrasi: buat user di Auth, lalu simpan profil + login_index di Firestore.
  /// [username] wajib, unik, huruf kecil, tanpa spasi.
  Future<UserModel> register({
    required String email,
    required String password,
    required String name,
    required String username,
    required String role, // mahasiswa, driver_kampus, driver_umum, merchant, admin
    String? nim,
    String? nik,
    String? phone,
    String? faculty,
    String? jurusan,
    String? vehiclePlate,
    String? vehicleBrand,
    int? vehicleYear,
    String? storeName,
    String? storeCategory,
    String? storeAddress,
  }) async {
    final normalizedUsername = normalizeIdentifier(username);

    // Validasi format username (hanya huruf, angka, underscore, tanpa spasi)
    if (normalizedUsername.contains(' ') || normalizedUsername.isEmpty) {
      throw Exception('Username tidak boleh kosong atau mengandung spasi.');
    }

    // Kumpulkan semua identifier yang perlu dicek
    final identifiers = <String, String>{
      normalizedUsername: 'username',
    };
    if (nim != null && nim.isNotEmpty) {
      identifiers[normalizeIdentifier(nim)] = 'nim';
    }
    if (nik != null && nik.isNotEmpty) {
      identifiers[normalizeIdentifier(nik)] = 'nik';
    }
    if (phone != null && phone.isNotEmpty) {
      identifiers[normalizeIdentifier(phone)] = 'phone';
    }

    // Cek apakah identifier sudah dipakai secara paralel (lebih cepat daripada berurutan)
    final identifierEntries = identifiers.entries.toList();
    final existingDocs = await Future.wait(
      identifierEntries.map(
        (entry) => _loginIndex
            .doc(entry.key)
            .get()
            .timeout(const Duration(seconds: 15)),
      ),
    );
    for (int i = 0; i < identifierEntries.length; i++) {
      if (existingDocs[i].exists) {
        final entry = identifierEntries[i];
        final label = switch (entry.value) {
          'username' => 'Username',
          'nim' => 'NIM',
          'nik' => 'NIK',
          'phone' => 'Nomor HP',
          _ => 'Identifier',
        };
        throw Exception('$label "${entry.key}" sudah dipakai.');
      }
    }

    // Buat akun di Firebase Auth (atau pulihkan jika registrasi sebelumnya sempat timeout
    // setelah Auth terbuat tetapi dokumen Firestore belum sempat tersimpan)
    final cleanEmail = email.trim().toLowerCase();
    UserCredential cred;
    try {
      cred = await _auth
          .createUserWithEmailAndPassword(
            email: cleanEmail,
            password: password,
          )
          .timeout(const Duration(seconds: 20));
    } on FirebaseAuthException catch (e) {
      if (e.code == 'email-already-in-use') {
        try {
          final recovered = await _auth
              .signInWithEmailAndPassword(
                email: cleanEmail,
                password: password,
              )
              .timeout(const Duration(seconds: 15));
          final existingProfile = await _users
              .doc(recovered.user!.uid)
              .get()
              .timeout(const Duration(seconds: 12));
          if (existingProfile.exists) {
            await _auth.signOut();
            rethrow;
          }
          cred = recovered;
        } catch (_) {
          rethrow;
        }
      } else {
        rethrow;
      }
    }

    // Pastikan ID token terbaru sudah aktif sebelum menulis batch Firestore
    try {
      await cred.user?.getIdToken(true).timeout(const Duration(seconds: 8));
    } catch (_) {}

    final now = DateTime.now();
    final normalizedPhone = (phone != null && phone.isNotEmpty)
        ? normalizeIdentifier(phone)
        : null;

    final cleanPlate = (vehiclePlate != null && vehiclePlate.trim().isNotEmpty)
        ? vehiclePlate.trim().toUpperCase()
        : null;
    final cleanBrand = (vehicleBrand != null && vehicleBrand.trim().isNotEmpty)
        ? vehicleBrand.trim()
        : null;

    final isAutoVerified =
        role == 'mahasiswa' || role == 'admin' || role == 'merchant';
    final user = UserModel(
      uid: cred.user!.uid,
      name: name,
      email: email.trim().toLowerCase(),
      username: normalizedUsername,
      nim: nim,
      nik: nik,
      phone: normalizedPhone,
      role: role,
      facultas: faculty,
      jurusan: jurusan,
      vehiclePlate: cleanPlate,
      vehicleBrand: cleanBrand,
      vehicleYear: vehicleYear,
      isVerified: isAutoVerified,
      verificationStatus: isAutoVerified ? 'approved' : 'pending',
      createdAt: now,
      updatedAt: now,
    );

    // Tulis users/{uid}, wallets/{uid}, dan semua dokumen login_index dalam satu WriteBatch
    final batch = _db.batch();
    final userData = user.toMap();
    if (role == 'driver_kampus' || role == 'driver_umum') {
      userData['isOnline'] = false;
      userData['driverProfile'] = {
        'vehicleType': 'motor',
        'vehiclePlate': cleanPlate ?? '',
        'vehicleBrand': cleanBrand ?? '',
        'vehicleYear': vehicleYear,
        'isOnline': false,
        'status': 'offline',
        'memberSince': now.toIso8601String(),
      };
      batch.set(
        _users.doc(user.uid).collection('driver_profile').doc('default'),
        userData['driverProfile'] as Map<String, dynamic>,
      );
    }
    if (storeName != null) userData['storeName'] = storeName;
    if (storeCategory != null) userData['storeCategory'] = storeCategory;
    if (storeAddress != null) userData['storeAddress'] = storeAddress;
    batch.set(_users.doc(user.uid), userData);
    batch.set(_db.collection('wallets').doc(user.uid), {
      'userId': user.uid,
      'balance': 0,
      'coins': 0,
      'updatedAt': now.toIso8601String(),
    });

    for (final entry in identifiers.entries) {
      batch.set(_loginIndex.doc(entry.key), {
        'email': user.email,
        'uid': user.uid,
        'type': entry.value,
      });
    }

    try {
      await batch.commit().timeout(const Duration(seconds: 20));
    } catch (_) {
      // Fallback: tulis dokumen secara paralel jika WriteBatch gagal/timeout
      final writes = <Future<void>>[
        _users.doc(user.uid).set(userData, SetOptions(merge: true)),
        _db.collection('wallets').doc(user.uid).set({
          'userId': user.uid,
          'balance': 0,
          'coins': 0,
          'updatedAt': now.toIso8601String(),
        }, SetOptions(merge: true)),
        if (role == 'driver_kampus' || role == 'driver_umum')
          _users
              .doc(user.uid)
              .collection('driver_profile')
              .doc('default')
              .set(
                userData['driverProfile'] as Map<String, dynamic>,
                SetOptions(merge: true),
              ),
        ...identifiers.entries.map(
          (entry) => _loginIndex.doc(entry.key).set({
            'email': user.email,
            'uid': user.uid,
            'type': entry.value,
          }, SetOptions(merge: true)),
        ),
      ];
      await Future.wait(writes).timeout(const Duration(seconds: 20));
    }
    return user;
  }

  // ─── Login ─────────────────────────────────────────────────────────────────

  /// Login dengan NIM, NIK, username, atau nomor HP + password.
  /// User TIDAK perlu mengetik email. Mendukung berbagai variasi format nomor HP
  /// (`08...`, `628...`, `+628...`, atau tanpa awalan 0) maupun NIM mahasiswa.
  Future<UserModel> login(String identifier, String password) async {
    final trimmed = identifier.trim().toLowerCase();
    final normalized = normalizeIdentifier(identifier);
    final digitsOnly = trimmed.replaceAll(RegExp(r'[^0-9]'), '');

    // Kumpulkan kandidat kunci login_index agar NIM maupun format HP apapun tetap ketemu
    final candidates = <String>[normalized];
    if (trimmed.isNotEmpty && !candidates.contains(trimmed)) {
      candidates.add(trimmed);
    }
    if (digitsOnly.isNotEmpty) {
      if (!candidates.contains(digitsOnly)) candidates.add(digitsOnly);
      if (digitsOnly.startsWith('0') && digitsOnly.length >= 9) {
        final with62 = '62${digitsOnly.substring(1)}';
        if (!candidates.contains(with62)) candidates.add(with62);
      } else if (digitsOnly.startsWith('62') && digitsOnly.length >= 10) {
        final with0 = '0${digitsOnly.substring(2)}';
        if (!candidates.contains(with0)) candidates.add(with0);
      } else if (digitsOnly.startsWith('8') && digitsOnly.length >= 9) {
        final with62 = '62$digitsOnly';
        final with0 = '0$digitsOnly';
        if (!candidates.contains(with62)) candidates.add(with62);
        if (!candidates.contains(with0)) candidates.add(with0);
      }
    }

    DocumentSnapshot<Map<String, dynamic>>? foundDoc;
    for (final key in candidates) {
      final snap = await _loginIndex.doc(key).get();
      if (snap.exists) {
        foundDoc = snap;
        break;
      }
    }

    if (foundDoc == null || !foundDoc.exists) {
      throw Exception('NIM/username/nomor HP tidak terdaftar.');
    }
    final indexData = foundDoc.data()!;
    final email = indexData['email'] as String;

    // 3. signInWithEmailAndPassword
    final cred = await _auth.signInWithEmailAndPassword(
      email: email,
      password: password,
    );

    // 4. Ambil users/{uid}, cek isActive
    final doc = await _users.doc(cred.user!.uid).get();
    if (!doc.exists) {
      await _auth.signOut();
      throw Exception('Profil user belum ada di Firestore (users/${cred.user!.uid}).');
    }
    final user = UserModel.fromMap(doc.data()!, doc.id);
    if (!user.isActive) {
      await _auth.signOut();
      throw Exception('Akun kamu sedang dinonaktifkan admin.');
    }
    // Bersihkan cache sesi lokal milik akun sebelumnya agar jadwal & riwayat tidak tercampur
    StudentScheduleStore.ensureOwner(user.uid);
    SessionOrderStore.ensureOwner(user.uid);
    FormDraftStore.ensureOwner(user.uid);
    return user;
  }

  Future<void> logout() async {
    StudentScheduleStore.clear();
    SessionOrderStore.clearAll();
    AppNotificationStore.clearAll();
    FormDraftStore.clearAll();
    RideDispatchService.clearPresenceThrottle();
    await _auth.signOut();
  }

  // ─── Error Handling ────────────────────────────────────────────────────────

  /// Ubah error Firebase Auth jadi pesan yang bisa dibaca user.
  static String readableError(Object e) {
    if (e is TimeoutException) {
      return 'Koneksi ke server Firebase terlalu lama (timeout). Pastikan internet stabil lalu coba klik Daftar lagi.';
    }
    if (e is FirebaseException && e.code == 'resource-exhausted') {
      return 'Kuota harian Cloud Firestore pada proyek Firebase sedang habis (resource-exhausted).';
    }
    if (e is FirebaseAuthException) {
      switch (e.code) {
        case 'invalid-credential':
        case 'wrong-password':
        case 'user-not-found':
          return 'Password salah atau akun tidak ditemukan.';
        case 'invalid-email':
          return 'Format email tidak valid.';
        case 'email-already-in-use':
          return 'Email sudah terdaftar.';
        case 'weak-password':
          return 'Password minimal 6 karakter.';
        case 'operation-not-allowed':
          return 'Login Email/Password belum diaktifkan di Firebase Console.';
        case 'network-request-failed':
          return 'Tidak ada koneksi internet.';
        case 'too-many-requests':
          return 'Terlalu banyak percobaan, coba lagi beberapa menit lagi.';
        default:
          return 'Gagal (${e.code}).';
      }
    }
    return e.toString().replaceFirst('Exception: ', '');
  }
}
