import 'package:flutter/material.dart';
import '../services/fare_pricing_service.dart';

/// Kartu rincian tarif terpadu (Harga Asli, Potongan One-Way 30%, Potongan Voucher Promo,
/// Total Hemat, & Harga Akhir). Dipakai seragam di layar Mahasiswa, Popup Order Masuk Driver,
/// dan Navigasi/Selesai Driver agar angka & alasan potongan selalu konsisten 100%.
class OneWayFareBreakdownCard extends StatelessWidget {
  final int baseFare;
  final int finalFare;
  final int pricePerKm;
  final double distanceKm;
  final int discountPercent;
  final bool isOneWay;
  final int oneWayDiscountAmount;
  final int voucherDiscount;
  final String? voucherTitle;
  final String? badgeSubtitle;

  const OneWayFareBreakdownCard({
    super.key,
    required this.baseFare,
    required this.finalFare,
    required this.pricePerKm,
    required this.distanceKm,
    required this.discountPercent,
    this.isOneWay = true,
    this.oneWayDiscountAmount = 0,
    this.voucherDiscount = 0,
    this.voucherTitle,
    this.badgeSubtitle,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final tp = isDark ? Colors.white : const Color(0xFF0F172A);
    final ts = isDark ? Colors.white70 : const Color(0xFF64748B);
    const accent = Color(0xFF16A34A);
    const voucherAccent = Color(0xFFD97706);

    final computed = FarePricingService.calculateFinalBreakdown(
      baseFare: baseFare,
      isOneWay: isOneWay,
      oneWayDiscountPercentOverride: discountPercent > 0 ? discountPercent : null,
      voucherDiscount: voucherDiscount,
      voucherTitle: voucherTitle,
    );

    final int effectivePct = computed.oneWayDiscountPercent;
    final int effectiveOneWayDisc =
        (isOneWay && oneWayDiscountAmount > 0 && oneWayDiscountAmount <= baseFare)
            ? oneWayDiscountAmount
            : computed.oneWayDiscount;
    final int effectiveVoucherDisc = computed.voucherDiscount;
    final int effectiveFinal =
        (finalFare > 0 &&
                finalFare <= baseFare &&
                (baseFare - effectiveOneWayDisc - effectiveVoucherDisc) == finalFare)
            ? finalFare
            : computed.finalFare;
    final int totalSaved = (baseFare - effectiveFinal).clamp(0, baseFare);
    final bool showOneWayRow = isOneWay && effectiveOneWayDisc > 0;
    final bool showVoucherRow = effectiveVoucherDisc > 0;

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
          Wrap(
            spacing: 6,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (showOneWayRow)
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
              if (showVoucherRow)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: voucherAccent,
                    borderRadius: BorderRadius.circular(99),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.local_offer_rounded,
                        color: Colors.white,
                        size: 12,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        'PROMO VOUCHER',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 10.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                ),
              if (badgeSubtitle != null && badgeSubtitle!.trim().isNotEmpty)
                Text(
                  badgeSubtitle!,
                  style: const TextStyle(
                    color: accent,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          if (pricePerKm > 0 && distanceKm > 0) ...[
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
          ],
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
                  decoration:
                      totalSaved > 0 ? TextDecoration.lineThrough : null,
                  decorationColor: Colors.redAccent,
                  decorationThickness: 2,
                ),
              ),
            ],
          ),
          if (showOneWayRow) ...[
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
                  '- ${FarePricingService.formatRupiah(effectiveOneWayDisc)}',
                  style: const TextStyle(
                    color: accent,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ),
          ],
          if (showVoucherRow) ...[
            const SizedBox(height: 4),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Text(
                    voucherTitle != null && voucherTitle!.trim().isNotEmpty
                        ? 'Potongan Voucher (${voucherTitle!.trim()})'
                        : 'Potongan Voucher Promo',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: voucherAccent,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  '- ${FarePricingService.formatRupiah(effectiveVoucherDisc)}',
                  style: const TextStyle(
                    color: voucherAccent,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ),
          ],
          if (showOneWayRow && showVoucherRow) ...[
            const SizedBox(height: 4),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Total Akumulasi Potongan',
                  style: TextStyle(
                    color: tp,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  '- ${FarePricingService.formatRupiah(totalSaved)}',
                  style: const TextStyle(
                    color: accent,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ],
            ),
          ],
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
