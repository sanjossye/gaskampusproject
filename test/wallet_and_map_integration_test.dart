import 'package:flutter_test/flutter_test.dart';
import 'package:gas_kampusapp/services/map_route_service.dart';
import 'package:gas_kampusapp/services/wallet_service.dart';

void main() {
  group('WalletService.calculateDriverSettlement', () {
    test('driver_umum GasPay credits 85% net earnings (15% commission)', () {
      final s = WalletService.calculateDriverSettlement(
        fareAmount: 20000,
        driverRole: 'driver_umum',
        paymentMethod: 'GasPay',
      );
      expect(s.fareAmount, 20000);
      expect(s.commissionRate, closeTo(0.15, 0.0001));
      expect(s.commission, 3000);
      expect(s.netEarnings, 17000);
      expect(s.isCash, isFalse);
      expect(s.isGasPay, isTrue);
      expect(s.driverWalletDelta, 17000);
    });

    test('driver_umum Tunai deducts 15% platform commission from driver wallet', () {
      final s = WalletService.calculateDriverSettlement(
        fareAmount: 20000,
        driverRole: 'driver_umum',
        paymentMethod: 'Tunai',
      );
      expect(s.commission, 3000);
      expect(s.netEarnings, 17000);
      expect(s.isCash, isTrue);
      expect(s.isGasPay, isFalse);
      expect(s.driverWalletDelta, -3000);
    });

    test('driver_kampus GasPay credits 90% net earnings (10% commission)', () {
      final s = WalletService.calculateDriverSettlement(
        fareAmount: 10000,
        driverRole: 'driver_kampus',
        paymentMethod: 'GasPay',
      );
      expect(s.commissionRate, closeTo(0.10, 0.0001));
      expect(s.commission, 1000);
      expect(s.netEarnings, 9000);
      expect(s.driverWalletDelta, 9000);
    });

    test('driver_kampus Tunai deducts 10% platform commission from driver wallet', () {
      final s = WalletService.calculateDriverSettlement(
        fareAmount: 10000,
        driverRole: 'driver_kampus',
        paymentMethod: 'Cash',
      );
      expect(s.commission, 1000);
      expect(s.netEarnings, 9000);
      expect(s.isCash, isTrue);
      expect(s.driverWalletDelta, -1000);
    });

    test('QRIS behaves as non-cash credit without charging GasPay balance', () {
      final s = WalletService.calculateDriverSettlement(
        fareAmount: 15000,
        driverRole: 'driver_umum',
        paymentMethod: 'QRIS',
      );
      expect(s.isCash, isFalse);
      expect(s.isGasPay, isFalse);
      expect(s.commission, 2250);
      expect(s.netEarnings, 12750);
      expect(s.driverWalletDelta, 12750);
    });

    test('handles zero or negative fare safely', () {
      final s = WalletService.calculateDriverSettlement(
        fareAmount: 0,
        driverRole: 'driver_umum',
        paymentMethod: 'GasPay',
      );
      expect(s.fareAmount, 0);
      expect(s.commission, 0);
      expect(s.netEarnings, 0);
      expect(s.driverWalletDelta, 0);
    });
  });

  group('WalletService formatting & date key', () {
    test('todayDateKey formats YYYY-MM-DD with zero padding', () {
      final key = WalletService.todayDateKey(DateTime(2026, 4, 7));
      expect(key, '2026-04-07');
    });

    test('formatRupiah formats thousands with dots', () {
      expect(WalletService.formatRupiah(0), '0');
      expect(WalletService.formatRupiah(5000), '5.000');
      expect(WalletService.formatRupiah(125500), '125.500');
      expect(WalletService.formatRupiah(1500000), '1.500.000');
    });
  });

  group('GasMapStyle CORS-safe tiles for Flutter Web', () {
    test('all map styles avoid non-CORS Google tile endpoints', () {
      for (final style in GasMapStyle.values) {
        final url = style.urlTemplate;
        expect(url, startsWith('https://'));
        expect(url.contains('google.com'), isFalse);
        expect(url.contains('{z}'), isTrue);
        expect(url.contains('{x}'), isTrue);
        expect(url.contains('{y}'), isTrue);
      }
    });

    test('fallback tile URL points to HTTPS OpenStreetMap', () {
      for (final style in GasMapStyle.values) {
        expect(
          style.fallbackUrlTemplate,
          'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
        );
      }
    });
  });
}

