import 'package:flutter_test/flutter_test.dart';
import 'package:gas_kampusapp/models/user_model.dart';

void main() {
  group('Driver approval & canTakeOrders logic', () {
    test('driver baru (pending) bisa login tapi belum bisa narik', () {
      final data = {
        'name': 'Driver Baru',
        'email': 'baru@usu.ac.id',
        'username': '22050001',
        'role': 'driver_kampus',
        'isVerified': false,
        'verificationStatus': 'pending',
        'isActive': true,
        'createdAt': '2026-12-16T10:00:00.000',
        'updatedAt': '2026-12-16T10:00:00.000',
      };

      expect(UserModel.resolveVerificationStatus(data), 'pending');
      expect(UserModel.canDriverTakeOrders(data), isFalse);

      final user = UserModel.fromMap(data, 'uid_1');
      expect(user.isDriver, isTrue);
      expect(user.isActive, isTrue);
      expect(user.isDriverPendingApproval, isTrue);
      expect(user.isDriverRejected, isFalse);
      expect(user.canTakeOrders, isFalse);
    });

    test('driver yang disetujui admin (approved) langsung bisa narik', () {
      final data = {
        'name': 'Driver Disetujui',
        'email': 'ok@gmail.com',
        'username': '12710001',
        'role': 'driver_umum',
        'isVerified': true,
        'verificationStatus': 'approved',
        'verificationNote': 'Berkas KTP dan BK motor valid',
        'verifiedAt': '2026-12-16T11:00:00.000',
        'isActive': true,
        'createdAt': '2026-12-16T10:00:00.000',
        'updatedAt': '2026-12-16T11:00:00.000',
      };

      expect(UserModel.resolveVerificationStatus(data), 'approved');
      expect(UserModel.canDriverTakeOrders(data), isTrue);

      final user = UserModel.fromMap(data, 'uid_2');
      expect(user.canTakeOrders, isTrue);
      expect(user.isDriverPendingApproval, isFalse);
      expect(user.verificationNote, 'Berkas KTP dan BK motor valid');
      expect(user.verifiedAt, isNotNull);

      final serialized = user.toMap();
      expect(serialized['verificationStatus'], 'approved');
      expect(serialized['verificationNote'], 'Berkas KTP dan BK motor valid');
      expect(serialized['verifiedAt'], isNotNull);
    });

    test('driver yang ditolak admin (rejected) tidak bisa narik', () {
      final data = {
        'role': 'driver_umum',
        'isVerified': false,
        'verificationStatus': 'rejected',
        'verificationNote': 'Foto plat BK buram',
        'isActive': true,
      };

      expect(UserModel.resolveVerificationStatus(data), 'rejected');
      expect(UserModel.canDriverTakeOrders(data), isFalse);

      final user = UserModel.fromMap(data, 'uid_3');
      expect(user.isDriverRejected, isTrue);
      expect(user.canTakeOrders, isFalse);
    });

    test('driver demo lama tanpa field verificationStatus tetap kompatibel', () {
      final legacyVerified = {
        'role': 'driver_kampus',
        'isVerified': true,
        'isActive': true,
      };
      expect(UserModel.resolveVerificationStatus(legacyVerified), 'approved');
      expect(UserModel.canDriverTakeOrders(legacyVerified), isTrue);

      final legacyUnverified = {
        'role': 'driver_umum',
        'isVerified': false,
        'isActive': true,
      };
      expect(UserModel.resolveVerificationStatus(legacyUnverified), 'pending');
      expect(UserModel.canDriverTakeOrders(legacyUnverified), isFalse);
    });

    test('driver suspended atau data tidak sinkron tidak boleh narik', () {
      final suspendedApproved = {
        'role': 'driver_kampus',
        'isVerified': true,
        'verificationStatus': 'approved',
        'isActive': false,
      };
      expect(UserModel.canDriverTakeOrders(suspendedApproved), isFalse);

      final unsynced = {
        'role': 'driver_umum',
        'isVerified': false,
        'verificationStatus': 'approved',
        'isActive': true,
      };
      expect(UserModel.resolveVerificationStatus(unsynced), 'pending');
      expect(UserModel.canDriverTakeOrders(unsynced), isFalse);
    });
  });
}

