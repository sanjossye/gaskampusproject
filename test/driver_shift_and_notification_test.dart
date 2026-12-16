import 'package:flutter_test/flutter_test.dart';
import 'package:gas_kampusapp/models/user_model.dart';
import 'package:gas_kampusapp/services/driver_shift_service.dart';
import 'package:gas_kampusapp/services/notification_service.dart';

void main() {
  group('DriverShiftService — status shift dinamis & weekKey', () {
    const shiftSiang = DriverShiftSlot(
      id: 'shift_siang',
      title: 'Shift Siang',
      startHour: 11,
      startMinute: 30,
      endHour: 15,
      endMinute: 30,
      zone: 'Zona B & C',
    );

    test('weekKeyFor menghasilkan tanggal Senin yang sama untuk hari dalam minggu yang sama', () {
      final mon = DateTime(2026, 12, 14); // Senin
      final wed = DateTime(2026, 12, 16); // Rabu
      final sun = DateTime(2026, 12, 20); // Minggu
      final nextMon = DateTime(2026, 12, 21); // Senin berikutnya

      expect(DriverShiftService.weekKeyFor(mon), '2026-12-14');
      expect(DriverShiftService.weekKeyFor(wed), '2026-12-14');
      expect(DriverShiftService.weekKeyFor(sun), '2026-12-14');
      expect(DriverShiftService.weekKeyFor(nextMon), '2026-12-21');
    });

    test('computeShiftStatus otomatis mengikuti jam sekarang & tanggal terpilih', () {
      final today = DateTime(2026, 12, 15);
      final before = DateTime(2026, 12, 15, 9, 0);
      final during = DateTime(2026, 12, 15, 13, 0);
      final after = DateTime(2026, 12, 15, 16, 0);

      expect(
        DriverShiftService.computeShiftStatus(
          selectedDate: today,
          now: before,
          shift: shiftSiang,
        ),
        'Mendatang',
      );
      expect(
        DriverShiftService.computeShiftStatus(
          selectedDate: today,
          now: during,
          shift: shiftSiang,
        ),
        'Aktif Narik',
      );
      expect(
        DriverShiftService.computeShiftStatus(
          selectedDate: today,
          now: after,
          shift: shiftSiang,
        ),
        'Selesai',
      );
      expect(
        DriverShiftService.computeShiftStatus(
          selectedDate: DateTime(2026, 12, 14),
          now: during,
          shift: shiftSiang,
        ),
        'Selesai',
      );
      expect(
        DriverShiftService.computeShiftStatus(
          selectedDate: DateTime(2026, 12, 16),
          now: during,
          shift: shiftSiang,
        ),
        'Mendatang',
      );
    });

    test('pickCurrentOrNextShift memilih shift aktif, mendatang, atau rollover ke besok', () {
      final duringPagi = DateTime(2026, 12, 15, 8, 0);
      final pickedPagi = DriverShiftService.pickCurrentOrNextShift(
        DriverShiftService.defaultShifts,
        duringPagi,
      );
      expect(pickedPagi?.shift.id, 'shift_pagi');
      expect(pickedPagi?.status, 'Aktif Narik');
      expect(pickedPagi?.isTomorrow, isFalse);

      final lateNight = DateTime(2026, 12, 15, 22, 30);
      final pickedTomorrow = DriverShiftService.pickCurrentOrNextShift(
        DriverShiftService.defaultShifts,
        lateNight,
      );
      expect(pickedTomorrow?.shift.id, 'shift_pagi');
      expect(pickedTomorrow?.isTomorrow, isTrue);
    });

    test('DriverScheduleState menghitung menit online termasuk sesi aktif berjalan', () {
      final now = DateTime(2026, 12, 15, 14, 0);
      final state = DriverScheduleState(
        weeklyTargetHours: 40,
        weekKey: DriverShiftService.weekKeyFor(now),
        onlineMinutesThisWeek: 120,
        activeOnlineSince: DateTime(2026, 12, 15, 13, 15),
        shifts: DriverShiftService.defaultShifts,
      );

      expect(state.effectiveOnlineMinutes(now), 165);
      expect(state.formattedOnlineDuration(now), '2 Jam 45 mnt');
    });
  });

  group('AppNotificationRecord & UserModel vehicleYear', () {
    test('AppNotificationRecord toMap() / fromMap() round-trip penarikan dana', () {
      final created = DateTime(2026, 12, 15, 13, 30);
      final record = AppNotificationRecord(
        id: 'n1',
        title: 'Penarikan Dana Berhasil',
        body: 'Penarikan Rp 50.000 ke Bank Mandiri berhasil.',
        type: 'withdrawal',
        amount: 50000,
        relatedId: 'tx_123',
        isRead: false,
        createdAt: created,
      );

      final restored = AppNotificationRecord.fromMap(record.toMap(), 'n1');
      expect(restored.id, 'n1');
      expect(restored.title, record.title);
      expect(restored.body, record.body);
      expect(restored.type, 'withdrawal');
      expect(restored.amount, 50000);
      expect(restored.relatedId, 'tx_123');
      expect(restored.isRead, isFalse);
      expect(restored.createdAt, created);
    });

    test('UserModel menyimpan vehiclePlate, vehicleBrand, vehicleYear & foto BK', () {
      final now = DateTime(2026, 12, 15);
      final driver = UserModel(
        uid: 'drv_1',
        name: 'Andi Driver',
        email: 'andi@gaskampus.id',
        username: 'andi_drv',
        role: 'driver_kampus',
        vehiclePlate: 'BK 4321 XYZ',
        vehicleBrand: 'Honda Vario 160',
        vehicleYear: 2023,
        vehiclePlatePhotoUrl: 'https://example.com/bk.jpg',
        vehiclePlateStorage: 'storage',
        createdAt: now,
        updatedAt: now,
      );

      final restored = UserModel.fromMap(driver.toMap(), 'drv_1');
      expect(restored.vehiclePlate, 'BK 4321 XYZ');
      expect(restored.vehicleBrand, 'Honda Vario 160');
      expect(restored.vehicleYear, 2023);
      expect(restored.vehiclePlatePhotoUrl, 'https://example.com/bk.jpg');
      expect(restored.vehiclePlateStorage, 'storage');
    });
  });
}

