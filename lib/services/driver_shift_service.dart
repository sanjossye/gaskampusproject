import 'package:cloud_firestore/cloud_firestore.dart';

/// Satu slot shift operasional untuk Driver Umum.
class DriverShiftSlot {
  final String id;
  final String title;
  final int startHour;
  final int startMinute;
  final int endHour;
  final int endMinute;
  final String zone;
  final bool isEnabled;

  const DriverShiftSlot({
    required this.id,
    required this.title,
    required this.startHour,
    required this.startMinute,
    required this.endHour,
    required this.endMinute,
    required this.zone,
    this.isEnabled = true,
  });

  String get startLabel =>
      '${startHour.toString().padLeft(2, '0')}:${startMinute.toString().padLeft(2, '0')}';

  String get endLabel =>
      '${endHour.toString().padLeft(2, '0')}:${endMinute.toString().padLeft(2, '0')}';

  String get timeRangeLabel => '$startLabel - $endLabel';

  int get startTotalMinutes => startHour * 60 + startMinute;
  int get endTotalMinutes => endHour * 60 + endMinute;

  factory DriverShiftSlot.fromMap(Map<String, dynamic> map, {String? fallbackId}) {
    return DriverShiftSlot(
      id: (map['id'] ?? fallbackId ?? 'shift_${DateTime.now().millisecondsSinceEpoch}').toString(),
      title: (map['title'] ?? 'Shift Operasional').toString(),
      startHour: ((map['startHour'] as num?)?.toInt() ?? 8).clamp(0, 23),
      startMinute: ((map['startMinute'] as num?)?.toInt() ?? 0).clamp(0, 59),
      endHour: ((map['endHour'] as num?)?.toInt() ?? 12).clamp(0, 23),
      endMinute: ((map['endMinute'] as num?)?.toInt() ?? 0).clamp(0, 59),
      zone: (map['zone'] ?? 'Area Kampus USU Medan').toString(),
      isEnabled: map['isEnabled'] != false,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'title': title,
      'startHour': startHour,
      'startMinute': startMinute,
      'endHour': endHour,
      'endMinute': endMinute,
      'zone': zone,
      'isEnabled': isEnabled,
    };
  }

  DriverShiftSlot copyWith({
    String? id,
    String? title,
    int? startHour,
    int? startMinute,
    int? endHour,
    int? endMinute,
    String? zone,
    bool? isEnabled,
  }) {
    return DriverShiftSlot(
      id: id ?? this.id,
      title: title ?? this.title,
      startHour: startHour ?? this.startHour,
      startMinute: startMinute ?? this.startMinute,
      endHour: endHour ?? this.endHour,
      endMinute: endMinute ?? this.endMinute,
      zone: zone ?? this.zone,
      isEnabled: isEnabled ?? this.isEnabled,
    );
  }
}

/// Keadaan jadwal, target jam kerja mingguan, & akumulasi jam online Driver Umum di Firestore.
class DriverScheduleState {
  final int weeklyTargetHours;
  final String weekKey;
  final int onlineMinutesThisWeek;
  final DateTime? activeOnlineSince;
  final List<DriverShiftSlot> shifts;

  const DriverScheduleState({
    required this.weeklyTargetHours,
    required this.weekKey,
    required this.onlineMinutesThisWeek,
    required this.activeOnlineSince,
    required this.shifts,
  });

  /// Hitung total menit online minggu ini termasuk sesi aktif yang sedang berjalan.
  int effectiveOnlineMinutes(DateTime now) {
    final currentKey = DriverShiftService.weekKeyFor(now);
    int baseMinutes = weekKey == currentKey ? onlineMinutesThisWeek : 0;
    if (activeOnlineSince != null &&
        DriverShiftService.weekKeyFor(activeOnlineSince!) == currentKey &&
        now.isAfter(activeOnlineSince!)) {
      final elapsed = now.difference(activeOnlineSince!).inMinutes;
      // Batasi penambahan sesi tak terputus ke maks 12 jam agar aman jika tab ditinggal
      baseMinutes += elapsed.clamp(0, 12 * 60);
    }
    return baseMinutes < 0 ? 0 : baseMinutes;
  }

  double progressRatio(DateTime now) {
    final targetMinutes = (weeklyTargetHours <= 0 ? 40 : weeklyTargetHours) * 60;
    return (effectiveOnlineMinutes(now) / targetMinutes).clamp(0.0, 1.0);
  }

  String formattedOnlineDuration(DateTime now) {
    final total = effectiveOnlineMinutes(now);
    final h = total ~/ 60;
    final m = total % 60;
    if (h == 0 && m == 0) return '0 Jam';
    if (m == 0) return '$h Jam';
    if (h == 0) return '$m mnt';
    return '$h Jam $m mnt';
  }

  factory DriverScheduleState.defaults(DateTime now) {
    return DriverScheduleState(
      weeklyTargetHours: 40,
      weekKey: DriverShiftService.weekKeyFor(now),
      onlineMinutesThisWeek: 0,
      activeOnlineSince: null,
      shifts: DriverShiftService.defaultShifts,
    );
  }

  factory DriverScheduleState.fromMap(Map<String, dynamic> map, DateTime now) {
    final rawShifts = map['shifts'];
    final parsedShifts = <DriverShiftSlot>[];
    if (rawShifts is List) {
      for (int i = 0; i < rawShifts.length; i++) {
        final item = rawShifts[i];
        if (item is Map) {
          parsedShifts.add(
            DriverShiftSlot.fromMap(
              Map<String, dynamic>.from(item),
              fallbackId: 'shift_$i',
            ),
          );
        }
      }
    }

    final currentKey = DriverShiftService.weekKeyFor(now);
    final storedKey = (map['weekKey'] ?? currentKey).toString();
    final storedMinutes =
        storedKey == currentKey ? ((map['onlineMinutesThisWeek'] as num?)?.toInt() ?? 0) : 0;

    final rawActiveSince = map['activeOnlineSince'];
    DateTime? activeSince;
    if (rawActiveSince is Timestamp) {
      activeSince = rawActiveSince.toDate();
    } else if (rawActiveSince is String && rawActiveSince.trim().isNotEmpty) {
      activeSince = DateTime.tryParse(rawActiveSince);
    }

    final target = ((map['weeklyTargetHours'] as num?)?.toInt() ?? 40).clamp(5, 100);

    return DriverScheduleState(
      weeklyTargetHours: target,
      weekKey: currentKey,
      onlineMinutesThisWeek: storedMinutes < 0 ? 0 : storedMinutes,
      activeOnlineSince: activeSince,
      shifts: parsedShifts.isNotEmpty ? parsedShifts : DriverShiftService.defaultShifts,
    );
  }
}

/// Service pengelolaan Shift Operasional, Target Mingguan, & Jam Online Driver Umum di Firestore.
/// Path Firestore: `users/{uid}/driver_schedule/config`.
class DriverShiftService {
  static final FirebaseFirestore _db = FirebaseFirestore.instance;

  static DocumentReference<Map<String, dynamic>> _configRef(String uid) =>
      _db.collection('users').doc(uid).collection('driver_schedule').doc('config');

  /// Template awal shift operasional jam ramai kampus USU.
  static const List<DriverShiftSlot> defaultShifts = [
    DriverShiftSlot(
      id: 'shift_pagi',
      title: 'Shift Pagi · Jam Sibuk Kuliah Masuk',
      startHour: 6,
      startMinute: 30,
      endHour: 11,
      endMinute: 30,
      zone: 'Zona A & B (Fak. Teknik, FK & Fasilkom-TI USU)',
    ),
    DriverShiftSlot(
      id: 'shift_siang',
      title: 'Shift Siang · Jam Makan & Pindah Kelas',
      startHour: 11,
      startMinute: 30,
      endHour: 15,
      endMinute: 30,
      zone: 'Zona B, C & D (Perpustakaan, FMIPA & Biro Rektor)',
    ),
    DriverShiftSlot(
      id: 'shift_sore',
      title: 'Shift Sore/Malam · Jam Bubar Kampus',
      startHour: 16,
      startMinute: 0,
      endHour: 21,
      endMinute: 0,
      zone: 'Seluruh Zona Kampus (Dr. Mansyur & Padang Bulan)',
    ),
  ];

  /// Kunci minggu berbasis Senin (format `YYYY-MM-DD` dari hari Senin minggu tersebut).
  /// Fungsi murni untuk unit test & konsistensi reset mingguan.
  static String weekKeyFor(DateTime date) {
    final dayOnly = DateTime(date.year, date.month, date.day);
    final monday = dayOnly.subtract(Duration(days: dayOnly.weekday - 1));
    final m = monday.month.toString().padLeft(2, '0');
    final d = monday.day.toString().padLeft(2, '0');
    return '${monday.year}-$m-$d';
  }

  /// Tentukan status shift otomatis ('Selesai', 'Aktif Narik', 'Mendatang', atau 'Nonaktif')
  /// berdasarkan tanggal yang dipilih user & waktu saat ini.
  static String computeShiftStatus({
    required DateTime selectedDate,
    required DateTime now,
    required DriverShiftSlot shift,
  }) {
    if (!shift.isEnabled) return 'Nonaktif';

    final selDay = DateTime(selectedDate.year, selectedDate.month, selectedDate.day);
    final today = DateTime(now.year, now.month, now.day);

    if (selDay.isBefore(today)) return 'Selesai';
    if (selDay.isAfter(today)) return 'Mendatang';

    final nowMinutes = now.hour * 60 + now.minute;
    if (nowMinutes < shift.startTotalMinutes) return 'Mendatang';
    if (nowMinutes >= shift.endTotalMinutes) return 'Selesai';
    return 'Aktif Narik';
  }

  /// Pilih shift yang sedang aktif saat ini, atau shift mendatang terdekat hari ini,
  /// atau shift pertama untuk besok jika semua shift hari ini sudah selesai.
  static ({DriverShiftSlot shift, String status, bool isTomorrow})? pickCurrentOrNextShift(
    List<DriverShiftSlot> shifts,
    DateTime now,
  ) {
    final enabled = shifts.where((s) => s.isEnabled).toList()
      ..sort((a, b) => a.startTotalMinutes.compareTo(b.startTotalMinutes));
    if (enabled.isEmpty) return null;

    for (final s in enabled) {
      final status = computeShiftStatus(selectedDate: now, now: now, shift: s);
      if (status == 'Aktif Narik') {
        return (shift: s, status: status, isTomorrow: false);
      }
    }
    for (final s in enabled) {
      final status = computeShiftStatus(selectedDate: now, now: now, shift: s);
      if (status == 'Mendatang') {
        return (shift: s, status: status, isTomorrow: false);
      }
    }
    return (shift: enabled.first, status: 'Besok', isTomorrow: true);
  }

  /// Stream jadwal & progres jam online real-time dari Firestore.
  static Stream<DriverScheduleState> streamSchedule(String uid) {
    return _configRef(uid).snapshots().map((doc) {
      final now = DateTime.now();
      if (!doc.exists || doc.data() == null) {
        return DriverScheduleState.defaults(now);
      }
      return DriverScheduleState.fromMap(doc.data()!, now);
    });
  }

  /// Pastikan dokumen awal jadwal ada di Firestore (dipanggil sekali saat layar dibuka).
  static Future<void> ensureInitialized(String uid) async {
    try {
      final ref = _configRef(uid);
      final snap = await ref.get();
      if (!snap.exists) {
        final now = DateTime.now();
        await ref.set({
          'weeklyTargetHours': 40,
          'weekKey': weekKeyFor(now),
          'onlineMinutesThisWeek': 0,
          'activeOnlineSince': null,
          'shifts': defaultShifts.map((s) => s.toMap()).toList(),
          'updatedAt': now.toIso8601String(),
        });
      }
    } catch (_) {}
  }

  /// Simpan target jam kerja mingguan ke Firestore.
  static Future<void> setWeeklyTargetHours(String uid, int hours) async {
    final clamped = hours.clamp(5, 100);
    final now = DateTime.now();
    await _configRef(uid).set({
      'weeklyTargetHours': clamped,
      'updatedAt': now.toIso8601String(),
    }, SetOptions(merge: true));
  }

  /// Simpan daftar shift operasional driver ke Firestore.
  static Future<void> saveShifts(String uid, List<DriverShiftSlot> shifts) async {
    final now = DateTime.now();
    await _configRef(uid).set({
      'shifts': shifts.map((s) => s.toMap()).toList(),
      'updatedAt': now.toIso8601String(),
    }, SetOptions(merge: true));
  }

  /// Catat perubahan status online/offline driver untuk mengakumulasi jam online nyata minggu ini.
  static Future<void> recordOnlineStateChange(String uid, bool isOnline) async {
    try {
      final ref = _configRef(uid);
      final now = DateTime.now();
      final currentKey = weekKeyFor(now);

      await _db.runTransaction((tx) async {
        final snap = await tx.get(ref);
        final data = snap.data() ?? {};
        final storedKey = (data['weekKey'] ?? currentKey).toString();
        int minutes = storedKey == currentKey
            ? ((data['onlineMinutesThisWeek'] as num?)?.toInt() ?? 0)
            : 0;

        final rawSince = data['activeOnlineSince'];
        DateTime? prevSince;
        if (rawSince is Timestamp) {
          prevSince = rawSince.toDate();
        } else if (rawSince is String && rawSince.isNotEmpty) {
          prevSince = DateTime.tryParse(rawSince);
        }

        if (prevSince != null &&
            weekKeyFor(prevSince) == currentKey &&
            now.isAfter(prevSince)) {
          final elapsed = now.difference(prevSince).inMinutes.clamp(0, 12 * 60);
          minutes += elapsed;
        }

        tx.set(
          ref,
          {
            'weekKey': currentKey,
            'onlineMinutesThisWeek': minutes,
            'activeOnlineSince': isOnline ? now.toIso8601String() : null,
            if (!snap.exists) 'weeklyTargetHours': 40,
            if (!snap.exists) 'shifts': defaultShifts.map((s) => s.toMap()).toList(),
            'updatedAt': now.toIso8601String(),
          },
          SetOptions(merge: true),
        );
      });
    } catch (_) {}
  }

  /// Checkpoint menit online berjalan ke Firestore secara periodik saat driver sedang online.
  static Future<void> flushOnlineProgress(String uid) async {
    await recordOnlineStateChange(uid, true);
  }
}

