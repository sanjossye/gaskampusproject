/// Model data user untuk semua role (mahasiswa, driver_kampus, driver_umum, merchant, admin).
/// Firestore collection: `users`
class UserModel {
  final String uid;
  final String name;
  final String email;
  final String username;
  final String? nim;
  final String? phone;
  final String? photoUrl;
  final String role; // mahasiswa, driver_kampus, driver_umum, admin
  final String? facultas;
  final String? jurusan; // Nullable. Wajib jika fakultas = Teknik (zona B vs D).
  final bool isVerified;
  final String verificationStatus; // 'pending', 'approved', 'rejected'
  final String? verificationNote;
  final DateTime? verifiedAt;
  final bool isActive;
  final double rating;
  final int totalTrips;
  final String? ktmUrl;
  final String? ktmStorage; // 'storage' atau 'firestore' (subkoleksi documents/ktm)
  final String? ktpUrl;
  final String? nik;
  final String? vehiclePlate;
  final String? vehicleBrand;
  final int? vehicleYear;
  final String? vehiclePlatePhotoUrl;
  final String? vehiclePlateStorage;
  final DateTime createdAt;
  final DateTime updatedAt;

  const UserModel({
    required this.uid,
    required this.name,
    required this.email,
    required this.username,
    this.nim,
    this.phone,
    this.photoUrl,
    required this.role,
    this.facultas,
    this.jurusan,
    this.isVerified = false,
    this.verificationStatus = 'pending',
    this.verificationNote,
    this.verifiedAt,
    this.isActive = true,
    this.rating = 0.0,
    this.totalTrips = 0,
    this.ktmUrl,
    this.ktmStorage,
    this.ktpUrl,
    this.nik,
    this.vehiclePlate,
    this.vehicleBrand,
    this.vehicleYear,
    this.vehiclePlatePhotoUrl,
    this.vehiclePlateStorage,
    required this.createdAt,
    required this.updatedAt,
  });

  factory UserModel.fromMap(Map<String, dynamic> data, String docId) {
    final rawYear = data['vehicleYear'];
    final parsedYear = rawYear is num
        ? rawYear.toInt()
        : int.tryParse(rawYear?.toString() ?? '');
    final role = (data['role'] ?? 'mahasiswa').toString();
    final isVerified = data['isVerified'] == true;
    final resolvedStatus = resolveVerificationStatus(data);
    final rawNote = (data['verificationNote'] ?? '').toString().trim();
    return UserModel(
      uid: docId,
      name: data['name'] ?? '',
      email: data['email'] ?? '',
      username: data['username'] ?? '',
      nim: data['nim'],
      phone: data['phone'],
      photoUrl: data['photoUrl'],
      role: role,
      facultas: data['facultas'],
      jurusan: data['jurusan'],
      isVerified: isVerified,
      verificationStatus: resolvedStatus,
      verificationNote: rawNote.isEmpty ? null : rawNote,
      verifiedAt: data['verifiedAt'] is DateTime
          ? data['verifiedAt'] as DateTime
          : DateTime.tryParse(data['verifiedAt']?.toString() ?? ''),
      isActive: data['isActive'] ?? true,
      rating: (data['rating'] ?? 0).toDouble(),
      totalTrips: data['totalTrips'] ?? 0,
      ktmUrl: data['ktmUrl'],
      ktmStorage: data['ktmStorage'],
      ktpUrl: data['ktpUrl'],
      nik: data['nik'],
      vehiclePlate: data['vehiclePlate'],
      vehicleBrand: data['vehicleBrand'],
      vehicleYear: parsedYear,
      vehiclePlatePhotoUrl: data['vehiclePlatePhotoUrl'],
      vehiclePlateStorage: data['vehiclePlateStorage'],
      createdAt: data['createdAt'] is DateTime
          ? data['createdAt']
          : DateTime.tryParse(data['createdAt']?.toString() ?? '') ?? DateTime.now(),
      updatedAt: data['updatedAt'] is DateTime
          ? data['updatedAt']
          : DateTime.tryParse(data['updatedAt']?.toString() ?? '') ?? DateTime.now(),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'name': name,
      'email': email,
      'username': username,
      'nim': nim,
      'phone': phone,
      'photoUrl': photoUrl,
      'role': role,
      'facultas': facultas,
      'jurusan': jurusan,
      'isVerified': isVerified,
      'verificationStatus': verificationStatus,
      if (verificationNote != null) 'verificationNote': verificationNote,
      if (verifiedAt != null) 'verifiedAt': verifiedAt!.toIso8601String(),
      'isActive': isActive,
      'rating': rating,
      'totalTrips': totalTrips,
      'ktmUrl': ktmUrl,
      'ktmStorage': ktmStorage,
      'ktpUrl': ktpUrl,
      'nik': nik,
      'vehiclePlate': vehiclePlate,
      'vehicleBrand': vehicleBrand,
      'vehicleYear': vehicleYear,
      'vehiclePlatePhotoUrl': vehiclePlatePhotoUrl,
      'vehiclePlateStorage': vehiclePlateStorage,
      'createdAt': createdAt.toIso8601String(),
      'updatedAt': updatedAt.toIso8601String(),
    };
  }

  UserModel copyWith({
    String? uid,
    String? name,
    String? email,
    String? username,
    String? nim,
    String? phone,
    String? photoUrl,
    String? role,
    String? facultas,
    String? jurusan,
    bool? isVerified,
    String? verificationStatus,
    String? verificationNote,
    DateTime? verifiedAt,
    bool? isActive,
    double? rating,
    int? totalTrips,
    String? vehiclePlate,
    String? vehicleBrand,
    int? vehicleYear,
    String? vehiclePlatePhotoUrl,
    String? vehiclePlateStorage,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return UserModel(
      uid: uid ?? this.uid,
      name: name ?? this.name,
      email: email ?? this.email,
      username: username ?? this.username,
      nim: nim ?? this.nim,
      phone: phone ?? this.phone,
      photoUrl: photoUrl ?? this.photoUrl,
      role: role ?? this.role,
      facultas: facultas ?? this.facultas,
      jurusan: jurusan ?? this.jurusan,
      isVerified: isVerified ?? this.isVerified,
      verificationStatus: verificationStatus ?? this.verificationStatus,
      verificationNote: verificationNote ?? this.verificationNote,
      verifiedAt: verifiedAt ?? this.verifiedAt,
      isActive: isActive ?? this.isActive,
      rating: rating ?? this.rating,
      totalTrips: totalTrips ?? this.totalTrips,
      ktmUrl: ktmUrl,
      ktmStorage: ktmStorage,
      ktpUrl: ktpUrl,
      nik: nik,
      vehiclePlate: vehiclePlate ?? this.vehiclePlate,
      vehicleBrand: vehicleBrand ?? this.vehicleBrand,
      vehicleYear: vehicleYear ?? this.vehicleYear,
      vehiclePlatePhotoUrl: vehiclePlatePhotoUrl ?? this.vehiclePlatePhotoUrl,
      vehiclePlateStorage: vehiclePlateStorage ?? this.vehiclePlateStorage,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  /// Menentukan status persetujuan driver secara aman & kompatibel dengan data lama.
  /// Mengembalikan salah satu dari: `'pending'`, `'approved'`, atau `'rejected'`.
  static String resolveVerificationStatus(Map<String, dynamic> data) {
    final role = (data['role'] ?? '').toString();
    final isDriverRole = role == 'driver_kampus' || role == 'driver_umum';
    final isVerified = data['isVerified'] == true;
    final raw = (data['verificationStatus'] ?? '').toString().trim().toLowerCase();

    if (raw == 'approved' || raw == 'pending' || raw == 'rejected') {
      if (isDriverRole && raw == 'approved' && !isVerified) {
        return 'pending';
      }
      return raw;
    }
    if (!isDriverRole) return 'approved';
    return isVerified ? 'approved' : 'pending';
  }

  /// Apakah driver sudah disetujui admin & aktif sehingga boleh narik / mengambil tumpangan.
  static bool canDriverTakeOrders(Map<String, dynamic> data) {
    final isActive = data['isActive'] != false;
    final isVerified = data['isVerified'] == true;
    final status = resolveVerificationStatus(data);
    return isActive && isVerified && status == 'approved';
  }

  /// Cek apakah user adalah driver (kampus atau umum)
  bool get isDriver => role == 'driver_kampus' || role == 'driver_umum';

  /// Apakah driver sudah disetujui admin & boleh narik / mengambil tumpangan
  bool get canTakeOrders =>
      !isDriver || (isActive && isVerified && verificationStatus == 'approved');

  /// Apakah driver masih menunggu persetujuan admin
  bool get isDriverPendingApproval =>
      isDriver && !isVerified && verificationStatus != 'rejected';

  /// Apakah pendaftaran driver ditolak admin
  bool get isDriverRejected => isDriver && verificationStatus == 'rejected';

  /// Cek apakah user adalah admin
  bool get isAdmin => role == 'admin';

  /// Cek apakah user adalah mahasiswa (passenger)
  bool get isMahasiswa => role == 'mahasiswa';

  /// Cek apakah user adalah merchant (pemilik toko makanan)
  bool get isMerchant => role == 'merchant';

  @override
  String toString() => 'UserModel(uid: $uid, name: $name, role: $role)';
}

/// Profil tambahan khusus driver.
/// Firestore collection: `users/{uid}/driver_profile` (subcollection)
class DriverProfileModel {
  final String uid;
  final String vehicleType; // motor, mobil
  final String vehiclePlate;
  final String vehicleBrand;
  final int? vehicleYear;
  final String? simNumber;
  final String? stnkNumber;
  final String? ktmNumber;
  final bool isOnline;
  final double? currentLatitude;
  final double? currentLongitude;
  final String status; // available, on_trip, offline
  final DateTime memberSince;

  const DriverProfileModel({
    required this.uid,
    required this.vehicleType,
    required this.vehiclePlate,
    required this.vehicleBrand,
    this.vehicleYear,
    this.simNumber,
    this.stnkNumber,
    this.ktmNumber,
    this.isOnline = false,
    this.currentLatitude,
    this.currentLongitude,
    this.status = 'offline',
    required this.memberSince,
  });

  factory DriverProfileModel.fromMap(Map<String, dynamic> data, String docId) {
    final rawYear = data['vehicleYear'];
    final parsedYear = rawYear is num
        ? rawYear.toInt()
        : int.tryParse(rawYear?.toString() ?? '');
    return DriverProfileModel(
      uid: docId,
      vehicleType: data['vehicleType'] ?? 'motor',
      vehiclePlate: data['vehiclePlate'] ?? '',
      vehicleBrand: data['vehicleBrand'] ?? '',
      vehicleYear: parsedYear,
      simNumber: data['simNumber'],
      stnkNumber: data['stnkNumber'],
      ktmNumber: data['ktmNumber'],
      isOnline: data['isOnline'] ?? false,
      currentLatitude: (data['currentLatitude'] as num?)?.toDouble(),
      currentLongitude: (data['currentLongitude'] as num?)?.toDouble(),
      status: data['status'] ?? 'offline',
      memberSince: data['memberSince'] is DateTime
          ? data['memberSince']
          : DateTime.tryParse(data['memberSince']?.toString() ?? '') ?? DateTime.now(),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'vehicleType': vehicleType,
      'vehiclePlate': vehiclePlate,
      'vehicleBrand': vehicleBrand,
      'vehicleYear': vehicleYear,
      'simNumber': simNumber,
      'stnkNumber': stnkNumber,
      'ktmNumber': ktmNumber,
      'isOnline': isOnline,
      'currentLatitude': currentLatitude,
      'currentLongitude': currentLongitude,
      'status': status,
      'memberSince': memberSince.toIso8601String(),
    };
  }

  DriverProfileModel copyWith({
    String? uid,
    String? vehicleType,
    String? vehiclePlate,
    String? vehicleBrand,
    int? vehicleYear,
    String? simNumber,
    String? stnkNumber,
    String? ktmNumber,
    bool? isOnline,
    double? currentLatitude,
    double? currentLongitude,
    String? status,
    DateTime? memberSince,
  }) {
    return DriverProfileModel(
      uid: uid ?? this.uid,
      vehicleType: vehicleType ?? this.vehicleType,
      vehiclePlate: vehiclePlate ?? this.vehiclePlate,
      vehicleBrand: vehicleBrand ?? this.vehicleBrand,
      vehicleYear: vehicleYear ?? this.vehicleYear,
      simNumber: simNumber ?? this.simNumber,
      stnkNumber: stnkNumber ?? this.stnkNumber,
      ktmNumber: ktmNumber ?? this.ktmNumber,
      isOnline: isOnline ?? this.isOnline,
      currentLatitude: currentLatitude ?? this.currentLatitude,
      currentLongitude: currentLongitude ?? this.currentLongitude,
      status: status ?? this.status,
      memberSince: memberSince ?? this.memberSince,
    );
  }

  @override
  String toString() =>
      'DriverProfileModel(uid: $uid, plate: $vehiclePlate, status: $status)';
}
