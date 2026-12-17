import 'package:flutter/material.dart';
import '../services/fare_pricing_service.dart';

/// Kartu rincian tarif One-Way (harga/km, harga asli dicoret, label One-Way + %, & harga akhir)
/// dipakai bersama di layar Pesan, notifikasi Driver Ditemukan (User), dan popup Order Masuk (Driver).
class OneWayFareBreakdownCard extends StatelessWidget {
  final int baseFare;
  final int finalFare;
  final int pricePerKm;
  final double distanceKm;
  final int discountPercent;
  final String? badgeSubtitle;

  const OneWayFareBreakdownCard({
    super.key,
    required this.baseFare,
    required this.finalFare,
    required this.pricePerKm,
    required this.distanceKm,
    required this.discountPercent,
    this.badgeSubtitle,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final tp = isDark ? Colors.white : const Color(0xFF0F172A);
    final ts = isDark ? Colors.white70 : const Color(0xFF64748B);
    const accent = Color(0xFF16A34A);
    // Jamin diskon One-Way tidak pernah tampil 0% atau -Rp 0
    final effectivePct = discountPercent > 0
        ? discountPercent
        : FarePricingService.oneWayDiscountPercent;
    final effectiveFinal = (finalFare > 0 && finalFare < baseFare)
        ? finalFare
        : (baseFare > 0
            ? FarePricingService.applyTierMultiplier(baseFare, 1)
            : finalFare);
    final savedAmount = (baseFare - effectiveFinal).clamp(0, baseFare);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: isDark ? 0.14 : 0.08),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: accent.withValues(alpha: 0.4)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: accent,
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.bolt_rounded, color: Colors.white, size: 13),
                    const SizedBox(width: 3),
                    Text(
                      'ONE-WAY · Diskon $effectivePct%',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
              ),
              if (badgeSubtitle != null && badgeSubtitle!.trim().isNotEmpty) ...[
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    badgeSubtitle!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: accent,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Tarif per km',
                style: TextStyle(color: ts, fontSize: 12),
              ),
              Text(
                '${FarePricingService.formatRupiah(pricePerKm)}/km × ${distanceKm.toStringAsFixed(1)} km',
                style: TextStyle(
                  color: tp,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Harga Asli',
                style: TextStyle(color: ts, fontSize: 12),
              ),
              Text(
                FarePricingService.formatRupiah(baseFare),
                style: TextStyle(
                  color: ts,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  decoration: TextDecoration.lineThrough,
                  decorationColor: Colors.redAccent,
                  decorationThickness: 2,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Potongan One-Way ($effectivePct%)',
                style: const TextStyle(
                  color: accent,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
              Text(
                '- ${FarePricingService.formatRupiah(savedAmount)}',
                style: const TextStyle(
                  color: accent,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Divider(
              height: 1,
              color: accent.withValues(alpha: 0.25),
            ),
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Harga Akhir',
                style: TextStyle(
                  color: tp,
                  fontSize: 13.5,
                  fontWeight: FontWeight.w800,
                ),
              ),
              Text(
                FarePricingService.formatRupiah(effectiveFinal),
                style: const TextStyle(
                  color: accent,
                  fontSize: 17,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
