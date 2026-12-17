import 'package:flutter_test/flutter_test.dart';
import 'package:gas_kampusapp/models/voucher_model.dart';
import 'package:gas_kampusapp/services/voucher_service.dart';

void main() {
  group('VoucherModel toMap() / fromMap() & copyWith()', () {
    test('round-trip voucher menghasilkan data yang sama', () {
      final created = DateTime(2026, 11, 20, 10, 30);
      final validUntil = DateTime(2026, 12, 31, 23, 59);
      final original = VoucherModel(
        id: 'v_001',
        code: '  mabagas ',
        title: 'Diskon Mahasiswa Baru',
        description: 'Min order Rp 10.000',
        category: 'antar',
        discountType: 'percent',
        discountValue: 50,
        maxDiscount: 5000,
        minOrder: 10000,
        validUntilText: 'Hingga 31 Des 2026',
        validUntil: validUntil,
        isActive: true,
        quota: 200,
        usedCount: 15,
        createdAt: created,
      );

      final map = original.toMap();
      final restored = VoucherModel.fromMap(map, 'v_001');

      expect(restored.id, 'v_001');
      expect(restored.code, 'MABAGAS');
      expect(restored.title, original.title);
      expect(restored.description, original.description);
      expect(restored.category, 'ANTAR');
      expect(restored.discountType, 'percent');
      expect(restored.discountValue, 50);
      expect(restored.maxDiscount, 5000);
      expect(restored.minOrder, 10000);
      expect(restored.validUntilText, original.validUntilText);
      expect(restored.validUntil, validUntil);
      expect(restored.isActive, isTrue);
      expect(restored.quota, 200);
      expect(restored.usedCount, 15);
      expect(restored.createdAt, created);
    });

    test('fromMap() dengan map kosong menggunakan nilai default aman', () {
      final restored = VoucherModel.fromMap(<String, dynamic>{}, 'v_empty');

      expect(restored.id, 'v_empty');
      expect(restored.code, 'PROMO');
      expect(restored.title, 'Diskon Kampus');
      expect(restored.category, 'ANTAR');
      expect(restored.discountType, 'fixed');
      expect(restored.discountValue, 0);
      expect(restored.isActive, isTrue);
      expect(restored.quota, 100);
      expect(restored.usedCount, 0);
      expect(restored.validUntil, isNull);
    });

    test('copyWith() hanya memperbarui field yang diminta', () {
      final base = VoucherModel(
        id: 'v_002',
        code: 'HEMAT',
        title: 'Promo Hemat',
        description: 'Diskon harian',
        discountValue: 3000,
        validUntilText: 'Hingga 30 Des 2026',
        createdAt: DateTime(2026, 11, 20),
      );

      final updated = base.copyWith(isActive: false, discountValue: 5000);
      expect(updated.id, base.id);
      expect(updated.code, base.code);
      expect(updated.title, base.title);
      expect(updated.isActive, isFalse);
      expect(updated.discountValue, 5000);
    });
  });

  group('VoucherService.calculateDiscount, validateForOrder & VoucherUsageRecord', () {
    test('diskon persentase mematuhi maxDiscount & minOrder', () {
      final v = VoucherModel(
        id: 'default_1',
        code: 'MABAGAS',
        title: 'Diskon 50%',
        description: 'Min 10rb',
        discountType: 'percent',
        discountValue: 50,
        maxDiscount: 5000,
        minOrder: 10000,
        validUntilText: '2026',
        createdAt: DateTime(2026, 12, 18),
      );
      expect(VoucherService.calculateDiscount(v, 8000), 0); // di bawah minOrder
      expect(VoucherService.calculateDiscount(v, 10000), 5000); // tepat 50% = 5000
      expect(VoucherService.calculateDiscount(v, 20000), 5000); // dibatasi maxDiscount 5000
    });

    test('diskon fixed tidak melebihi nominal order dan memvalidasi kategori/kuota', () {
      final v = VoucherModel(
        id: 'default_fixed',
        code: 'HEMAT5K',
        title: 'Potongan 5rb',
        description: '',
        category: 'ANTAR',
        discountType: 'fixed',
        discountValue: 5000,
        minOrder: 0,
        quota: 10,
        usedCount: 2,
        validUntilText: '2026',
        createdAt: DateTime(2026, 12, 18),
      );
      expect(VoucherService.calculateDiscount(v, 12000), 5000);
      expect(VoucherService.calculateDiscount(v, 4000), 4000);
      expect(
        VoucherService.validateForOrder(
          v,
          orderAmount: 10000,
          targetCategory: 'ANTAR',
        ),
        isNull,
      );
      expect(
        VoucherService.validateForOrder(
          v,
          orderAmount: 10000,
          targetCategory: 'MAKAN',
        ),
        isNotNull,
      );
    });

    test('VoucherUsageRecord mem-parse catatan pemakaian dengan aman', () {
      final usage = VoucherUsageRecord.fromMap(
        {
          'voucherId': 'v1',
          'code': 'MABAGAS',
          'title': 'Diskon Maba',
          'category': 'antar',
          'serviceLabel': 'GasRide Kampus',
          'savedAmount': 5000,
          'status': 'Terpakai',
          'usedAt': '2026-12-18T02:00:00',
        },
        'u1',
      );
      expect(usage.id, 'u1');
      expect(usage.category, 'ANTAR');
      expect(usage.savedAmount, 5000);
      expect(usage.status, 'Terpakai');
    });
  });
}

