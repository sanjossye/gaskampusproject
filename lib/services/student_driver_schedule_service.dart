import 'package:cloud_firestore/cloud_firestore.dart';
import '../screens/main_pages/jadwal_kuliah_screen.dart';

enum ClassTimeStatus { ongoing, upcomingSoon, upcoming, finished }

/// Rekomendasi slot waktu narik otomatis bagi Driver Mahasiswa berdasarkan
/// celah jam kosong & waktu berangkat/pulang kuliah (One-Way Pick-Up).
class RecommendedRideWindow {
  final String startTime;
  final String endTime;
  final String title;
  final String subtitle;
  final bool isOneWay;
  final bool isActiveNow;

  const RecommendedRideWindow({
    required this.startTime,
    required this.endTime,
    required this.title,
    required this.subtitle,
    this.isOneWay = false,
    this.isActiveNow = false,
  });
}

/// Ringkasan jadwal kuliah hari ini untuk ditampilkan di Beranda Driver Mahasiswa.
class TodayScheduleSummary {
  final CourseScheduleItem? ongoingClass;
  final CourseScheduleItem? nextClass;
  final int? minutesUntilNext;
  final int totalTodayCount;
  final List<RecommendedRideWindow> recommendedWindows;
  final RecommendedRideWindow? activeWindow;

  const TodayScheduleSummary({
    this.ongoingClass,
    this.nextClass,
    this.minutesUntilNext,
    this.totalTodayCount = 0,
    this.recommendedWindows = const [],
    this.activeWindow,
  });
}

/// Service dinamis Jadwal Kuliah & Rekomendasi Jam Narik khusus Driver Mahasiswa.
/// 100% terhubung ke Firestore (`users/{uid}/schedules`) tanpa data dummy.
class StudentDriverScheduleService {
  static int parseMinutes(String hhmm) {
    final parts = hhmm.trim().split(':');
    if (parts.length < 2) return 0;
    final h = int.tryParse(parts[0]) ?? 0;
    final m = int.tryParse(parts[1]) ?? 0;
    return (h.clamp(0, 23) * 60) + m.clamp(0, 59);
  }

  static String formatMinutes(int totalMinutes) {
    final clamped = totalMinutes.clamp(0, 23 * 60 + 59);
    final h = (clamped ~/ 60).toString().padLeft(2, '0');
    final m = (clamped % 60).toString().padLeft(2, '0');
    return '$h:$m';
  }

  /// Mengevaluasi status real-time satu kelas berdasarkan jam saat ini.
  static ClassTimeStatus evaluateClassStatus(
    CourseScheduleItem item, {
    required int selectedWeekday,
    DateTime? now,
  }) {
    final refNow = now ?? DateTime.now();
    if (selectedWeekday != refNow.weekday) {
      return ClassTimeStatus.upcoming;
    }
    final nowMin = refNow.hour * 60 + refNow.minute;
    final startMin = parseMinutes(item.startTime);
    final endMin = parseMinutes(item.endTime);

    if (nowMin >= startMin && nowMin < endMin) {
      return ClassTimeStatus.ongoing;
    }
    if (nowMin < startMin) {
      return (startMin - nowMin) <= 60
          ? ClassTimeStatus.upcomingSoon
          : ClassTimeStatus.upcoming;
    }
    return ClassTimeStatus.finished;
  }

  /// Menghitung rekomendasi jam narik & One-Way Pick-Up otomatis dari daftar
  /// mata kuliah pada hari tertentu (1=Senin .. 7=Minggu).
  static List<RecommendedRideWindow> computeRideWindows(
    List<CourseScheduleItem> dayClasses, {
    required int selectedWeekday,
    DateTime? now,
  }) {
    final refNow = now ?? DateTime.now();
    final isToday = selectedWeekday == refNow.weekday;
    final nowMin = refNow.hour * 60 + refNow.minute;

    bool isInWindow(int start, int end) =>
        isToday && nowMin >= start && nowMin <= end;

    if (dayClasses.isEmpty) {
      const start = 7 * 60;
      const end = 21 * 60;
      return [
        RecommendedRideWindow(
          startTime: formatMinutes(start),
          endTime: formatMinutes(end),
          title: 'Bebas Kuliah · Jam Narik Fleksibel',
          subtitle:
              'Tidak ada kelas hari ini. Anda bebas mengaktifkan Mode Siap Narik kapan saja.',
          isOneWay: false,
          isActiveNow: isInWindow(start, end),
        ),
      ];
    }

    final sorted = List<CourseScheduleItem>.from(dayClasses)
      ..sort(
        (a, b) => parseMinutes(a.startTime).compareTo(parseMinutes(b.startTime)),
      );

    final windows = <RecommendedRideWindow>[];

    // 1. Slot One-Way Berangkat Kuliah (sebelum kelas pertama)
    final first = sorted.first;
    final firstStart = parseMinutes(first.startTime);
    final beforeEnd = firstStart - 15;
    final int minStart = firstStart >= 6 * 60 + 30 ? 6 * 60 + 30 : 0;
    if (beforeEnd > minStart) {
      final beforeStart = (firstStart - 90).clamp(minStart, beforeEnd);
      if (beforeEnd - beforeStart >= 25) {
        windows.add(
          RecommendedRideWindow(
            startTime: formatMinutes(beforeStart),
            endTime: formatMinutes(beforeEnd),
            title: 'One-Way Berangkat (${first.courseName})',
            subtitle:
                'Ambil penumpang searah menuju kampus sebelum kelas pukul ${first.startTime}.',
            isOneWay: true,
            isActiveNow: isInWindow(beforeStart, beforeEnd),
          ),
        );
      }
    }

    // 2. Slot Jam Kosong Antar Kelas (minimal 45 menit jeda aman)
    for (int i = 0; i < sorted.length - 1; i++) {
      final curEnd = parseMinutes(sorted[i].endTime);
      final nextStart = parseMinutes(sorted[i + 1].startTime);
      final gapStart = curEnd + 10;
      final gapEnd = nextStart - 15;
      if (gapEnd - gapStart >= 45) {
        windows.add(
          RecommendedRideWindow(
            startTime: formatMinutes(gapStart),
            endTime: formatMinutes(gapEnd),
            title: 'Jam Kosong Antar Kelas',
            subtitle:
                'Sela waktu aman setelah ${sorted[i].courseName} sebelum ${sorted[i + 1].courseName}.',
            isOneWay: false,
            isActiveNow: isInWindow(gapStart, gapEnd),
          ),
        );
      }
    }

    // 3. Slot One-Way Pulang / Setelah Kuliah Selesai
    final last = sorted.last;
    final lastEnd = parseMinutes(last.endTime);
    final afterStart = lastEnd + 10;
    const afterEnd = 21 * 60;
    if (afterEnd - afterStart >= 45) {
      windows.add(
        RecommendedRideWindow(
          startTime: formatMinutes(afterStart),
          endTime: formatMinutes(afterEnd),
          title: 'One-Way Pulang & Sore',
          subtitle:
              'Setelah kelas ${last.courseName} selesai — cocok ambil order searah pulang dari kampus.',
          isOneWay: true,
          isActiveNow: isInWindow(afterStart, afterEnd),
        ),
      );
    }

    return windows;
  }

  /// Ringkasan kelas hari ini + kelas berikutnya + rekomendasi narik saat ini.
  static TodayScheduleSummary buildTodaySummary(
    List<CourseScheduleItem> allSchedules, {
    DateTime? now,
  }) {
    final refNow = now ?? DateTime.now();
    final todayWeekday = refNow.weekday;
    final nowMin = refNow.hour * 60 + refNow.minute;

    final todayClasses = allSchedules
        .where((s) => s.dayOfWeek == todayWeekday)
        .toList()
      ..sort(
        (a, b) => parseMinutes(a.startTime).compareTo(parseMinutes(b.startTime)),
      );

    CourseScheduleItem? ongoing;
    CourseScheduleItem? next;
    int? minsUntilNext;

    for (final c in todayClasses) {
      final start = parseMinutes(c.startTime);
      final end = parseMinutes(c.endTime);
      if (nowMin >= start && nowMin < end) {
        ongoing ??= c;
      } else if (nowMin < start) {
        next ??= c;
        minsUntilNext ??= start - nowMin;
      }
    }

    final windows = computeRideWindows(
      todayClasses,
      selectedWeekday: todayWeekday,
      now: refNow,
    );
    RecommendedRideWindow? active;
    for (final w in windows) {
      if (w.isActiveNow) {
        active = w;
        break;
      }
    }

    return TodayScheduleSummary(
      ongoingClass: ongoing,
      nextClass: next,
      minutesUntilNext: minsUntilNext,
      totalTodayCount: todayClasses.length,
      recommendedWindows: windows,
      activeWindow: active,
    );
  }

  /// Stream real-time jadwal kuliah user dari Firestore `users/{uid}/schedules`.
  /// Jika subkoleksi kosong tetapi dokumen user punya array `jadwalKuliah`,
  /// tetap dibaca agar data registrasi lama langsung tampil.
  static Stream<List<CourseScheduleItem>> streamUserSchedules(String uid) {
    final db = FirebaseFirestore.instance;
    return db
        .collection('users')
        .doc(uid)
        .collection('schedules')
        .snapshots()
        .asyncMap((snap) async {
      if (snap.docs.isNotEmpty) {
        final list = snap.docs
            .map((d) => CourseScheduleItem.fromMap(d.id, d.data()))
            .toList()
          ..sort((a, b) {
            final cmp = a.dayOfWeek.compareTo(b.dayOfWeek);
            if (cmp != 0) return cmp;
            return a.startTime.compareTo(b.startTime);
          });
        StudentScheduleStore.setSchedules(list, ownerUid: uid);
        return list;
      }

      // Fallback satu kali baca array `jadwalKuliah` pada users/{uid} bila subkoleksi kosong
      try {
        final userDoc = await db.collection('users').doc(uid).get();
        final raw = userDoc.data()?['jadwalKuliah'];
        if (raw is List && raw.isNotEmpty) {
          final parsed = <CourseScheduleItem>[];
          for (int i = 0; i < raw.length; i++) {
            final entry = raw[i];
            if (entry is Map) {
              parsed.add(
                CourseScheduleItem.fromMap(
                  'embedded_$i',
                  Map<String, dynamic>.from(entry),
                ),
              );
            }
          }
          parsed.sort((a, b) {
            final cmp = a.dayOfWeek.compareTo(b.dayOfWeek);
            if (cmp != 0) return cmp;
            return a.startTime.compareTo(b.startTime);
          });
          StudentScheduleStore.setSchedules(parsed, ownerUid: uid);
          return parsed;
        }
      } catch (_) {}

      StudentScheduleStore.setSchedules(const [], ownerUid: uid);
      return const <CourseScheduleItem>[];
    });
  }

  /// Tambah jadwal kuliah baru ke Firestore `users/{uid}/schedules`.
  static Future<void> addSchedule(String uid, CourseScheduleItem item) async {
    final userRef = FirebaseFirestore.instance.collection('users').doc(uid);
    final docRef = userRef.collection('schedules').doc();
    await docRef.set(item.toMap(userId: uid));
    await userRef.set({'hasSchedule': true}, SetOptions(merge: true));
    StudentScheduleStore.addSchedule(
      CourseScheduleItem(
        id: docRef.id,
        courseName: item.courseName,
        room: item.room,
        building: item.building,
        dayOfWeek: item.dayOfWeek,
        startTime: item.startTime,
        endTime: item.endTime,
      ),
      ownerUid: uid,
    );
  }

  /// Hapus jadwal kuliah dari Firestore `users/{uid}/schedules`.
  static Future<void> deleteSchedule(String uid, String scheduleId) async {
    if (!scheduleId.startsWith('embedded_')) {
      await FirebaseFirestore.instance
          .collection('users')
          .doc(uid)
          .collection('schedules')
          .doc(scheduleId)
          .delete();
    }
    StudentScheduleStore.removeSchedule(scheduleId, ownerUid: uid);
  }
}

