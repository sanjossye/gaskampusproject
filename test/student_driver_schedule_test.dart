import 'package:flutter_test/flutter_test.dart';
import 'package:gas_kampusapp/screens/main_pages/jadwal_kuliah_screen.dart';
import 'package:gas_kampusapp/services/student_driver_schedule_service.dart';

void main() {
  group('StudentDriverScheduleService — dynamic classes & One-Way windows', () {
    final sampleClasses = [
      const CourseScheduleItem(
        id: 'c1',
        courseName: 'Algoritma & Struktur Data',
        room: 'Gedung C R.201',
        dayOfWeek: 3, // Rabu
        startTime: '08:00',
        endTime: '10:00',
      ),
      const CourseScheduleItem(
        id: 'c2',
        courseName: 'Basis Data',
        room: 'Lab Fasilkom',
        dayOfWeek: 3, // Rabu
        startTime: '13:00',
        endTime: '15:00',
      ),
    ];

    test('computes One-Way before class, gap between classes, and after class', () {
      // Rabu 2026-12-16 jam 07:15 (weekday = 3)
      final now = DateTime(2026, 12, 16, 7, 15);
      final windows = StudentDriverScheduleService.computeRideWindows(
        sampleClasses,
        selectedWeekday: 3,
        now: now,
      );

      expect(windows.length, 3);
      // 1. One-Way berangkat: 06:30 - 07:45 (aktif sekarang!)
      expect(windows[0].startTime, '06:30');
      expect(windows[0].endTime, '07:45');
      expect(windows[0].isOneWay, isTrue);
      expect(windows[0].isActiveNow, isTrue);

      // 2. Jam kosong antar kelas: 10:10 - 12:45
      expect(windows[1].startTime, '10:10');
      expect(windows[1].endTime, '12:45');
      expect(windows[1].isOneWay, isFalse);

      // 3. One-Way pulang: 15:10 - 21:00
      expect(windows[2].startTime, '15:10');
      expect(windows[2].endTime, '21:00');
      expect(windows[2].isOneWay, isTrue);
    });

    test('returns flexible full-day window when no classes exist on selected day', () {
      final windows = StudentDriverScheduleService.computeRideWindows(
        const [],
        selectedWeekday: 6, // Sabtu
        now: DateTime(2026, 12, 19, 10, 0),
      );
      expect(windows.length, 1);
      expect(windows.first.startTime, '07:00');
      expect(windows.first.endTime, '21:00');
      expect(windows.first.isActiveNow, isTrue);
    });

    test('evaluates ongoing, upcomingSoon, and finished statuses accurately', () {
      final cls = sampleClasses.first; // Rabu 08:00 - 10:00
      expect(
        StudentDriverScheduleService.evaluateClassStatus(
          cls,
          selectedWeekday: 3,
          now: DateTime(2026, 12, 16, 7, 30),
        ),
        ClassTimeStatus.upcomingSoon,
      );
      expect(
        StudentDriverScheduleService.evaluateClassStatus(
          cls,
          selectedWeekday: 3,
          now: DateTime(2026, 12, 16, 8, 45),
        ),
        ClassTimeStatus.ongoing,
      );
      expect(
        StudentDriverScheduleService.evaluateClassStatus(
          cls,
          selectedWeekday: 3,
          now: DateTime(2026, 12, 16, 10, 30),
        ),
        ClassTimeStatus.finished,
      );
    });

    test('buildTodaySummary picks ongoing or next class with countdown', () {
      final summary = StudentDriverScheduleService.buildTodaySummary(
        sampleClasses,
        now: DateTime(2026, 12, 16, 7, 25),
      );
      expect(summary.totalTodayCount, 2);
      expect(summary.ongoingClass, isNull);
      expect(summary.nextClass?.courseName, 'Algoritma & Struktur Data');
      expect(summary.minutesUntilNext, 35);
      expect(summary.activeWindow?.isOneWay, isTrue);
    });

    test('tidak crash (Invalid argument: 390) untuk jadwal dini hari (00:45)', () {
      final midnightClass = [
        const CourseScheduleItem(
          id: 'demo_relative',
          courseName: 'Kelas Demo One-Way (FMIPA)',
          room: 'R.101',
          dayOfWeek: 5,
          startTime: '00:45',
          endTime: '02:25',
        ),
      ];
      final summary = StudentDriverScheduleService.buildTodaySummary(
        midnightClass,
        now: DateTime(2026, 12, 18, 0, 25),
      );
      expect(summary.totalTodayCount, 1);
      expect(summary.nextClass?.courseName, 'Kelas Demo One-Way (FMIPA)');
    });
  });
}

