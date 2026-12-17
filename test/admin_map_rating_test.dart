import 'package:flutter_test/flutter_test.dart';
import 'package:gas_kampusapp/services/admin_service.dart';
import 'package:gas_kampusapp/services/map_route_service.dart';
import 'package:gas_kampusapp/services/rating_service.dart';

void main() {
  group('MapRouteService alias & search helpers', () {
    test('expandPlaceQueryAliases expands popular Medan/USU abbreviations', () {
      expect(
        MapRouteService.expandPlaceQueryAliases('kopken'),
        'kopi kenangan',
      );
      expect(
        MapRouteService.expandPlaceQueryAliases('kopken ringroad'),
        'kopi kenangan ringroad',
      );
      expect(
        MapRouteService.expandPlaceQueryAliases('rcw'),
        'ringroad city walks',
      );
      expect(
        MapRouteService.expandPlaceQueryAliases('sbux sun plaza'),
        'starbucks sun plaza',
      );
      expect(
        MapRouteService.expandPlaceQueryAliases('polmed'),
        'politeknik negeri medan',
      );
    });

    test('popularCampusAndMedanPlaces includes Kopi Kenangan entries', () {
      final matches = MapRouteService.popularCampusAndMedanPlaces
          .where((p) => (p['title'] as String).toLowerCase().contains('kopi kenangan'))
          .toList();
      expect(matches.length, greaterThanOrEqualTo(3));
    });
  });

  group('AdminService.computeRevenueSummary (real-time financial aggregation)', () {
    test('returns clean zeroes when no orders exist (no dummy fallbacks)', () {
      final summary = AdminService.computeRevenueSummary(
        const [],
        chartRange: '7 Hari Terakhir',
        now: DateTime(2026, 12, 16, 14, 0),
      );

      expect(summary.totalGrossRevenue, 0);
      expect(summary.totalAdminCommission, 0);
      expect(summary.totalPaidToPartners, 0);
      expect(summary.completedTrips, 0);
      expect(summary.activeTrips, 0);
      expect(summary.issueTrips, 0);
      expect(summary.chartBars.length, 7);
      expect(summary.recentTransactions, isEmpty);
    });

    test('computes detailed commission deductions and live chart buckets', () {
      final now = DateTime(2026, 12, 16, 14, 0);
      final summary = AdminService.computeRevenueSummary(
        [
          {
            'id': 'ord_1',
            'serviceType': 'antar',
            'driverRole': 'driver_umum',
            'status': 'completed',
            'fareAmount': 20000,
            'paymentMethod': 'GasPay',
            'passengerName': 'Budi',
            'completedAt': DateTime(2026, 12, 16, 10, 0).toIso8601String(),
          },
          {
            'id': 'ord_2',
            'serviceType': 'antar',
            'driverRole': 'driver_kampus',
            'status': 'completed',
            'fareAmount': 10000,
            'paymentMethod': 'Tunai',
            'passengerName': 'Siti',
            'completedAt': DateTime(2026, 12, 16, 11, 30).toIso8601String(),
          },
          {
            'id': 'ord_3',
            'serviceType': 'makan',
            'status': 'completed',
            'fareAmount': 35000,
            'deliveryFare': 8000,
            'paymentMethod': 'GasPay',
            'passengerName': 'Rani',
            'completedAt': DateTime(2026, 12, 15, 13, 0).toIso8601String(),
          },
          {
            'id': 'ord_4',
            'serviceType': 'titip',
            'status': 'pending',
            'fareAmount': 9000,
            'paymentMethod': 'QRIS',
            'passengerName': 'Dika',
            'createdAt': DateTime(2026, 12, 16, 13, 45).toIso8601String(),
          },
          {
            'id': 'ord_5',
            'serviceType': 'antar',
            'status': 'cancelled',
            'fareAmount': 12000,
            'createdAt': DateTime(2026, 12, 16, 12, 0).toIso8601String(),
          },
        ],
        chartRange: '7 Hari Terakhir',
        now: now,
      );

      // Driver umum: 15% of 20000 = 3000
      expect(summary.driverUmumCommission, 3000);
      expect(summary.driverUmumOrders, 1);

      // Driver kampus: 10% of 10000 = 1000
      expect(summary.driverKampusCommission, 1000);
      expect(summary.driverKampusOrders, 1);

      // GasMakan: 10% of deliveryFare (8000) = 800
      expect(summary.foodTitipCommission, 800);
      expect(summary.foodTitipOrders, 1);

      expect(summary.totalGrossRevenue, 65000);
      expect(summary.totalAdminCommission, 4800);
      expect(summary.totalPaidToPartners, 60200);

      // Today (16 Dec): ord_1 (3000) + ord_2 (1000) = 4000
      expect(summary.todayAdminCommission, 4000);
      expect(summary.todayCompletedTrips, 2);

      expect(summary.completedTrips, 3);
      expect(summary.activeTrips, 1);
      expect(summary.cancelledTrips, 1);
      expect(summary.chartBars.length, 7);
      // Last bucket is today (16 Dec): ord_1, ord_2, ord_4 (non-cancelled) = 3 orders, comm = 4000
      expect(summary.chartBars.last.orderCount, 3);
      expect(summary.chartBars.last.adminCommission, 4000);
    });
  });

  group('RatingService real average calculation', () {
    test('first rating replaces 0 with exact clamped rating', () {
      final res = RatingService.computeNewAverage(
        currentAverage: 0.0,
        currentCount: 0,
        addedRating: 4.5,
      );
      expect(res.newAverage, 4.5);
      expect(res.newCount, 1);
    });

    test('computes weighted running average accurately', () {
      final res = RatingService.computeNewAverage(
        currentAverage: 4.5,
        currentCount: 2,
        addedRating: 3.0,
      );
      // (4.5 * 2 + 3.0) / 3 = 4.0
      expect(res.newAverage, 4.0);
      expect(res.newCount, 3);
    });

    test('formats unrated display as Baru instead of dummy 5.0', () {
      expect(RatingService.formatDisplay(0.0), 'Baru');
      expect(RatingService.formatDisplay(4.7), '4.7');
      expect(RatingService.moodToScore('happy'), 5.0);
      expect(RatingService.moodToScore('neutral'), 3.5);
      expect(RatingService.moodToScore('sad'), 2.0);
    });
  });
}
