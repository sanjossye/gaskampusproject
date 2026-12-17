import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:latlong2/latlong.dart';
import '../screens/driver_umum_pages/orders/driver_umum_navigation_screen.dart';
import '../screens/main_pages/service_order_screen.dart';
import '../services/map_route_service.dart';
import '../services/fare_pricing_service.dart';
import '../services/merchant_service.dart';
import 'one_way_fare_card.dart';
import '../services/ride_dispatch_service.dart';
import '../services/wallet_service.dart';
import 'app_popup_dialog.dart';

const Color _kPrimary = Color(0xFFC0F637);
const Color _kPrimaryDeep = Color(0xFF7EB50F);
const Color _kTitipAccent = Color(0xFF3B82F6);

/// Membuka 1 layar penuh Navigasi & Ubah Status Driver (atas peta, bawah status)
/// yang selaras dengan alur layar Mahasiswa (mendukung GasRide & GasTitip).
void openDriverRideNavigation(
  BuildContext context, {
  required String orderId,
  required Map<String, dynamic> data,
  String? driverRole,
}) {
  final serviceType = (data['serviceType'] ?? 'antar').toString();
  final itemsDesc = (data['items'] ?? '').toString().trim();
  final resolvedDriverRole =
      (driverRole ?? data['driverRole'] ?? '').toString().trim();
  final pickup =
      (data['originAddress'] ?? data['pickupAddress'] ?? 'Titik Jemput')
          .toString();
  final dest =
      (data['destinationAddress'] ?? data['dropoffAddress'] ?? 'Lokasi Tujuan')
          .toString();
  final pickupLat = (data['pickupLat'] as num?)?.toDouble();
  final pickupLng = (data['pickupLng'] as num?)?.toDouble();
  final destLat = (data['destLat'] as num?)?.toDouble();
  final destLng = (data['destLng'] as num?)?.toDouble();
  final pickupCoord = (pickupLat != null && pickupLng != null)
      ? LatLng(pickupLat, pickupLng)
      : MapRouteService.resolveCoordinate(pickup);
  final destCoord = (destLat != null && destLng != null)
      ? LatLng(destLat, destLng)
      : MapRouteService.resolveCoordinate(dest);
  final status = (data['status'] ?? 'onPickup').toString();

  Navigator.of(context, rootNavigator: true).push(
    MaterialPageRoute(
      builder: (_) => DriverUmumNavigationScreen(
        orderId: orderId,
        passengerName:
            (data['passengerName'] ?? data['customerName'] ?? 'Mahasiswa')
                .toString(),
        passengerRole:
            (data['passengerRole'] ?? 'Mahasiswa GasKampus').toString(),
        fareAmount: (data['fareAmount'] as num?)?.toInt() ?? 0,
        pickupAddress: pickup,
        dropoffAddress: dest,
        paymentMethod: (data['paymentMethod'] ?? 'GasPay').toString(),
        zone: (data['zone'] ?? data['destinationZoneId'] ?? 'Kampus USU')
            .toString(),
        pickupLatLng: pickupCoord,
        dropoffLatLng: destCoord,
        passengerId: (data['passengerId'] ?? '').toString(),
        initiallyArrived: status == 'arrived',
        initialStatus: status,
        serviceType: serviceType,
        itemsDescription: itemsDesc.isNotEmpty ? itemsDesc : null,
        driverRole: resolvedDriverRole.isNotEmpty ? resolvedDriverRole : null,
      ),
    ),
  );
}

/// Wrapper pendengar real-time yang dipasang di root `DriverHomeScreen` dan
/// `DriverUmumHomeScreen`. Begitu ada pesanan antar masuk yang cocok (termasuk
/// dari laptop/perangkat mahasiswa lain), langsung memunculkan **popup notifikasi
/// penerimaan pesanan** (Setuju & Jemput / Tolak) di layar driver, bahkan jika
/// driver sedang berada di tab lain atau belum scroll ke bawah.
class DriverIncomingOrderListener extends StatefulWidget {
  final bool isOnline;
  final bool canTakeOrders;
  final String driverName;
  final String driverRole; // 'driver_kampus' | 'driver_umum'
  final String vehicleBrand;
  final String vehiclePlate;
  final LatLng driverPosition;
  final VoidCallback? onOrderAccepted;
  final Widget child;

  const DriverIncomingOrderListener({
    super.key,
    required this.isOnline,
    this.canTakeOrders = true,
    required this.driverName,
    required this.driverRole,
    required this.vehicleBrand,
    required this.vehiclePlate,
    required this.driverPosition,
    this.onOrderAccepted,
    required this.child,
  });

  @override
  State<DriverIncomingOrderListener> createState() =>
      _DriverIncomingOrderListenerState();
}

class _DriverIncomingOrderListenerState
    extends State<DriverIncomingOrderListener> {
  final RideDispatchService _dispatch = RideDispatchService();
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _sub;
  Timer? _recheckTimer;
  List<QueryDocumentSnapshot<Map<String, dynamic>>> _latestDocs = const [];

  final Set<String> _alertedOrderIds = {};
  String? _openDialogOrderId;
  BuildContext? _dialogCtx;
  bool _handlingDialogAction = false;

  @override
  void initState() {
    super.initState();
    _sub = _dispatch.streamRideOrders().listen((snap) {
      _latestDocs = snap.docs.where((d) {
        final st = (d.data()['serviceType'] ?? '').toString();
        return st == 'antar' || st == 'titip';
      }).toList();
      _evaluateIncomingOffers();
    });
    // Periksa ulang tiap 3 detik agar order yang baru melewati timeout 15 detik
    // langsung memunculkan notifikasi popup ke driver aktif ini.
    _recheckTimer = Timer.periodic(
      const Duration(seconds: 3),
      (_) => _evaluateIncomingOffers(),
    );
  }

  @override
  void didUpdateWidget(covariant DriverIncomingOrderListener oldWidget) {
    super.didUpdateWidget(oldWidget);
    if ((!widget.canTakeOrders || !widget.isOnline) &&
        !_handlingDialogAction &&
        _openDialogOrderId != null &&
        _dialogCtx != null &&
        _dialogCtx!.mounted &&
        (ModalRoute.of(_dialogCtx!)?.isCurrent ?? false)) {
      final dCtx = _dialogCtx!;
      _openDialogOrderId = null;
      _dialogCtx = null;
      Navigator.of(dCtx).pop();
      return;
    }
    if (widget.canTakeOrders &&
        widget.isOnline &&
        (!oldWidget.isOnline || !oldWidget.canTakeOrders)) {
      _evaluateIncomingOffers();
    }
  }

  @override
  void dispose() {
    _recheckTimer?.cancel();
    _sub?.cancel();
    super.dispose();
  }

  void _evaluateIncomingOffers() {
    if (!mounted) return;
    final uid = FirebaseAuth.instance.currentUser?.uid ?? '';
    if (uid.isEmpty) return;

    // Jika dialog sedang terbuka tetapi pesanan sudah diambil driver lain / batal -> tutup otomatis
    if (_openDialogOrderId != null) {
      if (_handlingDialogAction) return;
      final match = _latestDocs.where((d) => d.id == _openDialogOrderId);
      final stillOpen = match.isNotEmpty &&
          RideDispatchService.isOfferOpenForDriver(
            match.first.data(),
            uid,
            driverRole: widget.driverRole,
          );
      final dCtx = _dialogCtx;
      final isDialogCurrent =
          dCtx != null && dCtx.mounted && (ModalRoute.of(dCtx)?.isCurrent ?? false);
      if (!stillOpen && isDialogCurrent) {
        _openDialogOrderId = null;
        _dialogCtx = null;
        Navigator.of(dCtx).pop();
      }
      return;
    }

    if (!widget.canTakeOrders || !widget.isOnline) return;

    // Jangan tampilkan popup baru jika driver sedang membawa order aktif
    final hasActiveTrip = _latestDocs.any((d) {
      final data = d.data();
      final st = (data['status'] ?? '').toString();
      return (data['driverId'] ?? '').toString() == uid &&
          (st == 'accepted' ||
              st == 'onPickup' ||
              st == 'arrived' ||
              st == 'onTrip');
    });
    if (hasActiveTrip) return;

    final eligible = _latestDocs
        .where(
          (d) => RideDispatchService.isOfferOpenForDriver(
            d.data(),
            uid,
            driverRole: widget.driverRole,
          ),
        )
        .toList()
      ..sort((a, b) {
        final da = DateTime.tryParse(a.data()['createdAt']?.toString() ?? '');
        final db = DateTime.tryParse(b.data()['createdAt']?.toString() ?? '');
        return (db ?? DateTime.now()).compareTo(da ?? DateTime.now());
      });

    for (final doc in eligible) {
      if (_alertedOrderIds.contains(doc.id)) continue;
      _alertedOrderIds.add(doc.id);
      _showIncomingOrderDialog(doc, uid);
      break;
    }
  }

  Future<void> _showIncomingOrderDialog(
    QueryDocumentSnapshot<Map<String, dynamic>> doc,
    String uid,
  ) async {
    if (!mounted) return;
    final data = doc.data();
    final isTitip = (data['serviceType'] ?? '').toString() == 'titip';
    final passengerName = (data['passengerName'] ?? 'Mahasiswa').toString();
    final pickup = (data['originAddress'] ?? '-').toString();
    final dest = (data['destinationAddress'] ?? '-').toString();
    final items =
        (data['items'] ?? (isTitip ? 'Barang Titipan' : 'Layanan Antar'))
            .toString();
    final fare = (data['fareAmount'] as num?)?.toInt() ?? 0;
    final rawBaseFare = (data['baseFareAmount'] as num?)?.toInt() ?? fare;
    final baseFare = rawBaseFare > 0 ? rawBaseFare : fare;
    final rawVoucherDisc = (data['voucherDiscount'] as num?)?.toInt() ?? 0;
    final voucherTitle = (data['voucherTitle'] ?? '').toString().trim();
    // Driver Umum & GasTitip tidak pernah mendapatkan sistem One-Way
    final isStudentDriver = widget.driverRole == 'driver_kampus';
    final isOneWay = !isTitip &&
        isStudentDriver &&
        (data['isOneWayPromo'] == true ||
            (data['matchTier'] as num?)?.toInt() == 1);
    final rawPct = (data['oneWayDiscountPercent'] as num?)?.toInt() ?? 0;
    final breakdown = FarePricingService.calculateFinalBreakdown(
      baseFare: baseFare,
      isOneWay: isOneWay,
      oneWayDiscountPercentOverride: rawPct > 0 ? rawPct : null,
      voucherDiscount: rawVoucherDisc,
      voucherTitle: voucherTitle.isNotEmpty ? voucherTitle : null,
    );
    final discountPct = breakdown.oneWayDiscountPercent;
    final displayFare = breakdown.finalFare > 0 ? breakdown.finalFare : fare;
    final hasAnyDiscount = breakdown.hasAnyDiscount;
    final pricePerKm = (data['pricePerKm'] as num?)?.toInt() ??
        FarePricingService.effectiveOneKmPrice;
    final distanceKm = (data['distanceKm'] as num?)?.toDouble() ?? 1.0;
    final method = (data['paymentMethod'] ?? 'GasPay').toString();
    final tierLabel = isTitip
        ? (data['dispatchTierLabel'] ?? 'Orderan GasTitip Masuk').toString()
        : (isStudentDriver
            ? (data['dispatchTierLabel'] ?? 'Orderan Antar Masuk').toString()
            : 'Tier 3 · Orderan Driver Umum');

    HapticFeedback.heavyImpact();
    AppNotificationStore.add(
      title: isTitip
          ? 'Orderan GasTitip Masuk!'
          : (isOneWay
              ? 'Penumpang One-Way Masuk! (Diskon $discountPct%)'
              : 'Orderan Antar Masuk!'),
      message: isTitip
          ? '$passengerName · Titip: $items ($pickup → $dest · ${MerchantService.formatRupiah(displayFare)})'
          : (hasAnyDiscount
              ? '$passengerName · ${breakdown.summaryText}'
              : '$passengerName · $pickup → $dest (${MerchantService.formatRupiah(displayFare)})'),
      icon: isTitip
          ? Icons.shopping_bag_rounded
          : (isOneWay ? Icons.bolt_rounded : Icons.two_wheeler_rounded),
      color: isTitip ? _kTitipAccent : _kPrimaryDeep,
    );

    _openDialogOrderId = doc.id;
    _handlingDialogAction = false;
    bool submitting = false;

    final bool? acceptedResult = await showDialog<bool>(
      context: context,
      barrierDismissible: true,
      builder: (ctx) {
        _dialogCtx = ctx;
        final isDark = Theme.of(ctx).brightness == Brightness.dark;
        final cardBg = isDark ? const Color(0xFF171E0F) : Colors.white;
        final tp = isDark ? Colors.white : const Color(0xFF0F172A);
        final ts = isDark ? const Color(0xFF94A87B) : const Color(0xFF64748B);
        final border =
            isDark ? const Color(0xFF2B371C) : const Color(0xFFE2E8F0);

        return StatefulBuilder(
          builder: (dCtx, setDlg) {
            return Dialog(
              backgroundColor: cardBg,
              insetPadding: const EdgeInsets.symmetric(horizontal: 20),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(24),
                side: const BorderSide(color: _kPrimary, width: 1.8),
              ),
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 20, 20, 18),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          isTitip
                              ? Icons.shopping_bag_rounded
                              : Icons.notifications_active_rounded,
                          color: isTitip ? _kTitipAccent : _kPrimaryDeep,
                          size: 22,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            isTitip
                                ? 'Orderan GasTitip Masuk!'
                                : (isOneWay
                                    ? 'Orderan One-Way Masuk!'
                                    : 'Orderan Antar Masuk!'),
                            style: TextStyle(
                              color: tp,
                              fontSize: 17,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ),
                        Text(
                          MerchantService.formatRupiah(displayFare),
                          style: TextStyle(
                            color: isOneWay ? const Color(0xFF16A34A) : tp,
                            fontSize: 16,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '$tierLabel · $method',
                      style: TextStyle(
                        color: isTitip ? _kTitipAccent : _kPrimaryDeep,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (hasAnyDiscount) ...[
                      const SizedBox(height: 12),
                      OneWayFareBreakdownCard(
                        baseFare: breakdown.baseFare,
                        finalFare: breakdown.finalFare,
                        pricePerKm: pricePerKm,
                        distanceKm: distanceKm,
                        discountPercent: breakdown.oneWayDiscountPercent,
                        isOneWay: breakdown.isOneWay,
                        oneWayDiscountAmount: breakdown.oneWayDiscount,
                        voucherDiscount: breakdown.voucherDiscount,
                        voucherTitle: breakdown.voucherTitle,
                        badgeSubtitle:
                            breakdown.isOneWay ? 'Penumpang Searah' : null,
                      ),
                    ],
                    const SizedBox(height: 14),
                    Divider(color: border, height: 1),
                    const SizedBox(height: 12),
                    Text(
                      isTitip
                          ? '$passengerName · GasTitip'
                          : '$passengerName · $items',
                      style: TextStyle(
                        color: tp,
                        fontSize: 14.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    if (isTitip) ...[
                      const SizedBox(height: 6),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: _kTitipAccent.withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          'Barang Titipan: $items',
                          style: TextStyle(
                            color: tp,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 10),
                    _popupLocRow(
                      Icons.my_location_rounded,
                      isTitip ? _kTitipAccent : _kPrimaryDeep,
                      isTitip ? 'Ambil di' : 'Jemput',
                      pickup,
                      tp,
                    ),
                    const SizedBox(height: 8),
                    _popupLocRow(
                      Icons.location_on_rounded,
                      const Color(0xFFEF4444),
                      isTitip ? 'Antar ke' : 'Tujuan',
                      dest,
                      tp,
                    ),
                    const SizedBox(height: 18),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton(
                            onPressed: submitting
                                ? null
                                : () async {
                                    _handlingDialogAction = true;
                                    setDlg(() => submitting = true);
                                    try {
                                      await _dispatch.declineRideOrder(
                                        orderId: doc.id,
                                        driverId: uid,
                                      );
                                    } finally {
                                      if (dCtx.mounted) {
                                        Navigator.of(dCtx).pop(null);
                                      }
                                    }
                                  },
                            style: OutlinedButton.styleFrom(
                              foregroundColor: Colors.redAccent,
                              side: const BorderSide(color: Colors.redAccent),
                              shape: const StadiumBorder(),
                              padding: const EdgeInsets.symmetric(vertical: 12),
                            ),
                            child: const Text(
                              'Tolak',
                              style: TextStyle(fontWeight: FontWeight.bold),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          flex: 2,
                          child: ElevatedButton.icon(
                            onPressed: submitting
                                ? null
                                : () async {
                                    _handlingDialogAction = true;
                                    setDlg(() => submitting = true);
                                    bool ok = false;
                                    try {
                                      ok = await _dispatch.acceptRideOrder(
                                        orderId: doc.id,
                                        driverId: uid,
                                        driverName: widget.driverName,
                                        driverRole: widget.driverRole,
                                        vehicleBrand: widget.vehicleBrand,
                                        vehiclePlate: widget.vehiclePlate,
                                        driverPos: widget.driverPosition,
                                      );
                                    } catch (_) {
                                      ok = false;
                                    }
                                    if (dCtx.mounted) {
                                      Navigator.of(dCtx).pop(ok);
                                    }
                                  },
                            style: ElevatedButton.styleFrom(
                              backgroundColor: _kPrimary,
                              foregroundColor: const Color(0xFF0A0F02),
                              elevation: 0,
                              shape: const StadiumBorder(),
                              padding: const EdgeInsets.symmetric(vertical: 12),
                            ),
                            icon: const Icon(Icons.check_rounded, size: 18),
                            label: Text(
                              submitting ? 'Memproses...' : 'Setuju & Jemput',
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Center(
                      child: Text(
                        'Tutup jendela ini jika ingin melihatnya di daftar order.',
                        style: TextStyle(color: ts, fontSize: 11),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );

    _openDialogOrderId = null;
    _dialogCtx = null;
    _handlingDialogAction = false;

    if (!mounted) return;
    if (acceptedResult == true) {
      widget.onOrderAccepted?.call();
      await _openAcceptedOrderWithFreshData(
        context: context,
        orderId: doc.id,
        driverRole: widget.driverRole,
        fallbackData: data,
        passengerName: passengerName,
        fallbackFare: fare,
      );
    } else if (acceptedResult == false) {
      await AppPopupDialog.showWarning(
        context,
        title: 'Order Tidak Tersedia',
        message:
            'Order tidak dapat diambil karena sudah diterima driver lain atau akun belum disetujui Admin.',
      );
    }
  }

  Widget _popupLocRow(
    IconData icon,
    Color iconColor,
    String label,
    String addr,
    Color tp,
  ) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 16, color: iconColor),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            '$label: $addr',
            style: TextStyle(
              color: tp,
              fontSize: 13,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Panel orderan antar (GasRide / GasCar) real-time tanpa data dummy
/// untuk Driver Mahasiswa (`driver_kampus`) & Driver Umum (`driver_umum`).
/// - Menampilkan order yang ditawarkan ke driver ini (atau order terbuka saat tidak ada driver dekat / timeout 15s).
/// - Menyediakan sistem **Setuju** dan **Tolak**.
/// - Jika **Setuju**: Driver menjemput dulu (`onPickup` -> `arrived`), lalu mengantar ke tujuan (`onTrip` -> `completed`).
class DriverRideOrdersSection extends StatefulWidget {
  final bool isOnline;
  final bool canTakeOrders;
  final String verificationStatus;
  final String verificationNote;
  final String driverName;
  final String driverRole; // 'driver_kampus' | 'driver_umum'
  final String vehicleBrand;
  final String vehiclePlate;
  final LatLng driverPosition;

  const DriverRideOrdersSection({
    super.key,
    required this.isOnline,
    this.canTakeOrders = true,
    this.verificationStatus = 'approved',
    this.verificationNote = '',
    required this.driverName,
    required this.driverRole,
    required this.vehicleBrand,
    required this.vehiclePlate,
    required this.driverPosition,
  });

  @override
  State<DriverRideOrdersSection> createState() =>
      _DriverRideOrdersSectionState();
}

class _DriverRideOrdersSectionState extends State<DriverRideOrdersSection> {
  final RideDispatchService _dispatch = RideDispatchService();
  final Set<String> _busyIds = {};
  late final Stream<QuerySnapshot<Map<String, dynamic>>> _ordersStream;
  Timer? _tickTimer;

  @override
  void initState() {
    super.initState();
    _ordersStream = _dispatch.streamRideOrders().asBroadcastStream();
    // Refresh tampilan lokal tiap 5 detik agar order yang baru melewati timeout 15s otomatis tampil
    // (stream sudah di-cache di initState sehingga TIDAK pernah re-subscribe ke Firestore).
    _tickTimer = Timer.periodic(const Duration(seconds: 5), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tickTimer?.cancel();
    super.dispose();
  }

  Future<void> _runAction(String orderId, Future<void> Function() task) async {
    if (_busyIds.contains(orderId)) return;
    setState(() => _busyIds.add(orderId));
    try {
      await task();
    } catch (e) {
      if (mounted) {
        await AppPopupDialog.showError(
          context,
          title: 'Gagal Memproses Order',
          message: 'Terjadi kendala saat memproses orderan: $e',
        );
      }
    } finally {
      if (mounted) setState(() => _busyIds.remove(orderId));
    }
  }

  @override
  Widget build(BuildContext context) {
    final uid = FirebaseAuth.instance.currentUser?.uid ?? '';
    if (uid.isEmpty) return const SizedBox.shrink();

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark ? const Color(0xFF1E293B) : Colors.white;
    final borderColor =
        isDark ? const Color(0xFF334110) : const Color(0xFFE2E8F0);
    final tp = isDark ? Colors.white : const Color(0xFF0F172A);
    final ts = isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B);

    if (!widget.canTakeOrders) {
      final isRejected = widget.verificationStatus == 'rejected';
      final accent = isRejected ? Colors.red : Colors.orange;
      final noteText = widget.verificationNote.trim();
      return Padding(
        padding: const EdgeInsets.fromLTRB(24, 10, 24, 8),
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: cardBg,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: accent.withValues(alpha: 0.45),
              width: 1.4,
            ),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(
                  isRejected
                      ? Icons.block_rounded
                      : Icons.hourglass_top_rounded,
                  color: accent,
                  size: 24,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      isRejected
                          ? 'Belum Bisa Mengambil Tumpangan'
                          : 'Menunggu Persetujuan Admin',
                      style: TextStyle(
                        color: tp,
                        fontSize: 14.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      isRejected
                          ? 'Pendaftaran driver Anda belum disetujui Admin sehingga orderan antar belum dibuka.${noteText.isNotEmpty ? '\nCatatan Admin: $noteText' : ''}'
                          : 'Orderan antar belum dapat diambil sebelum Admin memeriksa berkas dan mengubah status akun Anda menjadi Bisa Narik.${noteText.isNotEmpty ? '\nCatatan Admin: $noteText' : ''}',
                      style: TextStyle(
                        color: ts,
                        fontSize: 12,
                        height: 1.45,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    }

    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: _ordersStream,
      builder: (context, snapshot) {
        final docs = (snapshot.data?.docs ?? []).where((d) {
          final st = (d.data()['serviceType'] ?? '').toString();
          return st == 'antar' || st == 'titip';
        }).toList();

        // 1. Order aktif yang sedang dijalankan oleh driver ini
        final myActiveTrips = docs.where((d) {
          final data = d.data();
          final st = (data['status'] ?? '').toString();
          return (data['driverId'] ?? '').toString() == uid &&
              (st == 'accepted' ||
                  st == 'onPickup' ||
                  st == 'arrived' ||
                  st == 'onTrip');
        }).toList();

        // 2. Tawaran order baru (hanya jika driver sedang online & tidak sedang membawa order)
        final incomingOffers = (!widget.isOnline || myActiveTrips.isNotEmpty)
            ? <QueryDocumentSnapshot<Map<String, dynamic>>>[]
            : docs
                .where(
                  (d) => RideDispatchService.isOfferOpenForDriver(
                    d.data(),
                    uid,
                    driverRole: widget.driverRole,
                  ),
                )
                .toList()
          ..sort((a, b) {
            final da = DateTime.tryParse(a.data()['createdAt']?.toString() ?? '');
            final db = DateTime.tryParse(b.data()['createdAt']?.toString() ?? '');
            return (db ?? DateTime.now()).compareTo(da ?? DateTime.now());
          });

        return Padding(
          padding: const EdgeInsets.fromLTRB(24, 10, 24, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.bolt_rounded, color: _kPrimaryDeep, size: 20),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      myActiveTrips.isNotEmpty
                          ? 'Orderan Aktif (Antar / Titip)'
                          : 'Orderan Masuk · Antar & Titip (${incomingOffers.length})',
                      style: TextStyle(
                        color: tp,
                        fontSize: 15.5,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              if (myActiveTrips.isNotEmpty)
                for (final doc in myActiveTrips)
                  _buildActiveTripCard(
                    doc: doc,
                    uid: uid,
                    cardBg: cardBg,
                    borderColor: borderColor,
                    tp: tp,
                    ts: ts,
                  )
              else if (!widget.isOnline)
                _buildEmptyBox(
                  cardBg: cardBg,
                  borderColor: borderColor,
                  tp: tp,
                  ts: ts,
                  icon: Icons.bedtime_outlined,
                  title: 'Mode Istirahat',
                  subtitle:
                      'Aktifkan "Mode: Siap Narik" agar orderan antar terdekat bisa masuk ke akunmu.',
                )
              else if (incomingOffers.isEmpty)
                _buildEmptyBox(
                  cardBg: cardBg,
                  borderColor: borderColor,
                  tp: tp,
                  ts: ts,
                  icon: Icons.radar_rounded,
                  title: 'Menunggu Orderan Masuk',
                  subtitle:
                      'Lokasi & status aktifmu sudah online. Orderan antar terdekat akan langsung tampil & muncul notifikasi di sini.',
                )
              else
                for (final doc in incomingOffers)
                  _buildIncomingOfferCard(
                    doc: doc,
                    uid: uid,
                    cardBg: cardBg,
                    borderColor: borderColor,
                    tp: tp,
                    ts: ts,
                  ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildIncomingOfferCard({
    required QueryDocumentSnapshot<Map<String, dynamic>> doc,
    required String uid,
    required Color cardBg,
    required Color borderColor,
    required Color tp,
    required Color ts,
  }) {
    final data = doc.data();
    final isTitip = (data['serviceType'] ?? '').toString() == 'titip';
    final passengerName = (data['passengerName'] ?? 'Mahasiswa').toString();
    final pickup = (data['originAddress'] ?? '-').toString();
    final dest = (data['destinationAddress'] ?? '-').toString();
    final items = (data['items'] ?? (isTitip ? 'Titip Barang' : 'GasRide'))
        .toString();
    final fare = (data['fareAmount'] as num?)?.toInt() ?? 0;
    final rawBaseFare = (data['baseFareAmount'] as num?)?.toInt() ?? fare;
    final baseFare = rawBaseFare > 0 ? rawBaseFare : fare;
    final rawVoucherDisc = (data['voucherDiscount'] as num?)?.toInt() ?? 0;
    final voucherTitle = (data['voucherTitle'] ?? '').toString().trim();
    // Driver Umum & GasTitip tidak pernah mendapatkan sistem One-Way
    final isStudentDriver = widget.driverRole == 'driver_kampus';
    final isOneWay = !isTitip &&
        isStudentDriver &&
        (data['isOneWayPromo'] == true ||
            (data['matchTier'] as num?)?.toInt() == 1);
    final rawPct = (data['oneWayDiscountPercent'] as num?)?.toInt() ?? 0;
    final breakdown = FarePricingService.calculateFinalBreakdown(
      baseFare: baseFare,
      isOneWay: isOneWay,
      oneWayDiscountPercentOverride: rawPct > 0 ? rawPct : null,
      voucherDiscount: rawVoucherDisc,
      voucherTitle: voucherTitle.isNotEmpty ? voucherTitle : null,
    );
    final displayFare = breakdown.finalFare > 0 ? breakdown.finalFare : fare;
    final hasAnyDiscount = breakdown.hasAnyDiscount;
    final pricePerKm = (data['pricePerKm'] as num?)?.toInt() ??
        FarePricingService.effectiveOneKmPrice;
    final orderDistKm = (data['distanceKm'] as num?)?.toDouble() ?? 1.0;
    final method = (data['paymentMethod'] ?? 'GasPay').toString();
    final tierLabel = isStudentDriver
        ? (data['dispatchTierLabel'] ?? 'Order Masuk Driver Aktif').toString()
        : 'Tier 3 · Orderan Driver Umum';
    final distKm = (data['offeredDistanceKm'] as num?)?.toDouble();
    final busy = _busyIds.contains(doc.id);
    final settlementPreview = WalletService.calculateDriverSettlement(
      fareAmount: displayFare,
      driverRole: widget.driverRole,
      paymentMethod: method,
    );

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: isTitip
              ? _kTitipAccent
              : (isOneWay ? const Color(0xFF16A34A) : _kPrimary),
          width: 1.8,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                margin: const EdgeInsets.only(right: 8),
                decoration: BoxDecoration(
                  color: (isTitip ? _kTitipAccent : _kPrimaryDeep)
                      .withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      isTitip
                          ? Icons.shopping_bag_rounded
                          : Icons.two_wheeler_rounded,
                      size: 12,
                      color: isTitip ? _kTitipAccent : _kPrimaryDeep,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      isTitip ? 'GasTitip' : 'GasRide',
                      style: TextStyle(
                        color: isTitip ? _kTitipAccent : _kPrimaryDeep,
                        fontSize: 10.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: Text(
                  distKm != null
                      ? '$tierLabel · ${distKm.toStringAsFixed(1)} km'
                      : tierLabel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: isTitip ? _kTitipAccent : _kPrimaryDeep,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              if (hasAnyDiscount && breakdown.baseFare > displayFare) ...[
                Text(
                  MerchantService.formatRupiah(breakdown.baseFare),
                  style: TextStyle(
                    color: ts,
                    fontSize: 12,
                    decoration: TextDecoration.lineThrough,
                    decorationColor: Colors.redAccent,
                    decorationThickness: 2,
                  ),
                ),
                const SizedBox(width: 6),
              ],
              Text(
                MerchantService.formatRupiah(displayFare),
                style: TextStyle(
                  color: hasAnyDiscount ? const Color(0xFF16A34A) : tp,
                  fontSize: 15,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ],
          ),
          if (hasAnyDiscount) ...[
            const SizedBox(height: 10),
            OneWayFareBreakdownCard(
              baseFare: breakdown.baseFare,
              finalFare: breakdown.finalFare,
              pricePerKm: pricePerKm,
              distanceKm: orderDistKm,
              discountPercent: breakdown.oneWayDiscountPercent,
              isOneWay: breakdown.isOneWay,
              oneWayDiscountAmount: breakdown.oneWayDiscount,
              voucherDiscount: breakdown.voucherDiscount,
              voucherTitle: breakdown.voucherTitle,
              badgeSubtitle: breakdown.isOneWay ? 'Penumpang Searah' : null,
            ),
          ],
          const SizedBox(height: 8),
          Text(
            isTitip ? '$passengerName · Titip Barang' : '$passengerName · $items',
            style: TextStyle(
              color: tp,
              fontSize: 14.5,
              fontWeight: FontWeight.w800,
            ),
          ),
          if (isTitip) ...[
            const SizedBox(height: 6),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              decoration: BoxDecoration(
                color: _kTitipAccent.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                'Barang: $items',
                style: TextStyle(
                  color: tp,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
          const SizedBox(height: 8),
          _locRow(
            Icons.my_location_rounded,
            isTitip ? _kTitipAccent : _kPrimaryDeep,
            isTitip ? 'Ambil di' : 'Jemput',
            pickup,
            tp,
            ts,
          ),
          const SizedBox(height: 6),
          _locRow(
            Icons.location_on_rounded,
            const Color(0xFFEF4444),
            isTitip ? 'Antar ke' : 'Tujuan',
            dest,
            tp,
            ts,
          ),
          const SizedBox(height: 8),
          Text(
            'Pembayaran: $method · Estimasi bersih: Rp ${WalletService.formatRupiah(settlementPreview.netEarnings)}',
            style: TextStyle(
              color: ts,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: busy
                      ? null
                      : () => _runAction(
                            doc.id,
                            () => _dispatch.declineRideOrder(
                              orderId: doc.id,
                              driverId: uid,
                            ),
                          ),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.redAccent,
                    side: const BorderSide(color: Colors.redAccent),
                    shape: const StadiumBorder(),
                    padding: const EdgeInsets.symmetric(vertical: 11),
                  ),
                  child: const Text(
                    'Tolak',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                flex: 2,
                child: ElevatedButton.icon(
                  onPressed: busy
                      ? null
                      : () => _runAction(doc.id, () async {
                            final ok = await _dispatch.acceptRideOrder(
                              orderId: doc.id,
                              driverId: uid,
                              driverName: widget.driverName,
                              driverRole: widget.driverRole,
                              vehicleBrand: widget.vehicleBrand,
                              vehiclePlate: widget.vehiclePlate,
                              driverPos: widget.driverPosition,
                            );
                            if (ok && mounted) {
                              await _openAcceptedOrderWithFreshData(
                                context: context,
                                orderId: doc.id,
                                driverRole: widget.driverRole,
                                fallbackData: data,
                                passengerName: passengerName,
                                fallbackFare: fare,
                              );
                            } else if (!ok && mounted) {
                              await AppPopupDialog.showWarning(
                                context,
                                title: 'Order Tidak Tersedia',
                                message:
                                    'Order tidak dapat diambil karena sudah diterima driver lain atau akun belum disetujui Admin.',
                              );
                            }
                          }),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: _kPrimary,
                    foregroundColor: const Color(0xFF0A0F02),
                    elevation: 0,
                    shape: const StadiumBorder(),
                    padding: const EdgeInsets.symmetric(vertical: 11),
                  ),
                  icon: const Icon(Icons.check_rounded, size: 18),
                  label: Text(
                    busy ? 'Memproses...' : 'Setuju & Jemput',
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildActiveTripCard({
    required QueryDocumentSnapshot<Map<String, dynamic>> doc,
    required String uid,
    required Color cardBg,
    required Color borderColor,
    required Color tp,
    required Color ts,
  }) {
    final data = doc.data();
    final isTitip = (data['serviceType'] ?? '').toString() == 'titip';
    final items = (data['items'] ?? '').toString().trim();
    final status = (data['status'] ?? 'onPickup').toString();
    final passengerName = (data['passengerName'] ?? 'Mahasiswa').toString();
    final pickup = (data['originAddress'] ?? '-').toString();
    final dest = (data['destinationAddress'] ?? '-').toString();
    final fare = (data['fareAmount'] as num?)?.toInt() ?? 0;
    final method = (data['paymentMethod'] ?? 'GasPay').toString();
    final busy = _busyIds.contains(doc.id);

    final stageText = isTitip
        ? switch (status) {
            'accepted' || 'onPickup' => 'GasTitip · Tahap 1: Menuju Lokasi Titip',
            'arrived' => 'GasTitip · Tahap 2: Tiba di Lokasi Titip',
            'onTrip' => 'GasTitip · Tahap 3: Mengantar Barang Titipan',
            _ => status,
          }
        : switch (status) {
            'accepted' || 'onPickup' => 'Tahap 1: Menjemput Penumpang',
            'arrived' => 'Tahap 2: Sudah Tiba di Titik Jemput',
            'onTrip' => 'Tahap 3: Mengantar ke Tujuan',
            _ => status,
          };

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: _kPrimary, width: 2),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  stageText,
                  style: const TextStyle(
                    color: _kPrimaryDeep,
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              Text(
                MerchantService.formatRupiah(fare),
                style: TextStyle(
                  color: tp,
                  fontSize: 15,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            isTitip && items.isNotEmpty
                ? '$passengerName · Titip: $items'
                : passengerName,
            style: TextStyle(
              color: tp,
              fontSize: 15,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 8),
          _locRow(
            Icons.my_location_rounded,
            _kPrimaryDeep,
            'Jemput',
            pickup,
            tp,
            ts,
          ),
          const SizedBox(height: 6),
          _locRow(
            Icons.location_on_rounded,
            const Color(0xFFEF4444),
            'Tujuan',
            dest,
            tp,
            ts,
          ),
          const SizedBox(height: 8),
          Text(
            'Pembayaran: $method',
            style: TextStyle(
              color: ts,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              onPressed: () => openDriverRideNavigation(
                context,
                orderId: doc.id,
                driverRole: widget.driverRole,
                data: data,
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: _kPrimary,
                foregroundColor: const Color(0xFF0A0F02),
                elevation: 0,
                shape: const StadiumBorder(),
                padding: const EdgeInsets.symmetric(vertical: 12),
              ),
              icon: const Icon(Icons.navigation_rounded, size: 18),
              label: const Text(
                'Buka Peta Navigasi',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
          ),
          const SizedBox(height: 8),
          if (status == 'accepted' || status == 'onPickup')
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: busy
                    ? null
                    : () => _runAction(
                          doc.id,
                          () => _dispatch.markArrivedAtPickup(doc.id),
                        ),
                style: OutlinedButton.styleFrom(
                  foregroundColor: tp,
                  side: BorderSide(color: borderColor, width: 1.4),
                  shape: const StadiumBorder(),
                  padding: const EdgeInsets.symmetric(vertical: 11),
                ),
                icon: const Icon(
                  Icons.location_on_rounded,
                  size: 17,
                  color: _kPrimaryDeep,
                ),
                label: Text(
                  busy ? 'Memproses...' : 'Saya Sudah Tiba di Titik Jemput',
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
              ),
            )
          else if (status == 'arrived')
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: busy
                    ? null
                    : () => _runAction(
                          doc.id,
                          () => _dispatch.startRideToDestination(doc.id),
                        ),
                style: OutlinedButton.styleFrom(
                  foregroundColor: tp,
                  side: BorderSide(color: borderColor, width: 1.4),
                  shape: const StadiumBorder(),
                  padding: const EdgeInsets.symmetric(vertical: 11),
                ),
                icon: const Icon(
                  Icons.two_wheeler_rounded,
                  size: 17,
                  color: _kPrimaryDeep,
                ),
                label: Text(
                  busy ? 'Memproses...' : 'Mulai Antar ke Tujuan',
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
              ),
            )
          else if (status == 'onTrip')
            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                onPressed: busy
                    ? null
                    : () => _runAction(
                          doc.id,
                          () async {
                            final settlement = await _dispatch.completeRideOrder(
                              orderId: doc.id,
                              driverId: uid,
                            );
                            if (mounted) {
                              await AppPopupDialog.showOrderCompleted(
                                context,
                                badgeText: isTitip
                                    ? 'GASTITIP SELESAI'
                                    : 'PERJALANAN SELESAI',
                                title: isTitip
                                    ? 'Pesanan GasTitip Selesai!'
                                    : 'Perjalanan Selesai!',
                                message: settlement.isCash
                                    ? 'Terima tunai Rp ${WalletService.formatRupiah(settlement.fareAmount)} dari pemesan. Komisi platform Rp ${WalletService.formatRupiah(settlement.commission)} dipotong dari saldo GasPay.'
                                    : 'Pendapatan bersih dari pesanan ini telah masuk secara otomatis ke saldo GasPay Anda.',
                                amountCaption: settlement.isCash
                                    ? 'Total Diterima Tunai'
                                    : 'Pendapatan Bersih GasPay',
                                amountLabel: settlement.isCash
                                    ? 'Rp ${WalletService.formatRupiah(settlement.fareAmount)}'
                                    : '+Rp ${WalletService.formatRupiah(settlement.netEarnings)}',
                                buttonText: 'Oke, Mengerti',
                              );
                            }
                          },
                        ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF16A34A),
                  foregroundColor: Colors.white,
                  elevation: 0,
                  shape: const StadiumBorder(),
                  padding: const EdgeInsets.symmetric(vertical: 12),
                ),
                icon: const Icon(Icons.check_circle_rounded, size: 18),
                label: Text(
                  busy ? 'Memproses...' : 'Selesai · Sudah Sampai Tujuan',
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildEmptyBox({
    required Color cardBg,
    required Color borderColor,
    required Color tp,
    required Color ts,
    required IconData icon,
    required String title,
    required String subtitle,
  }) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: borderColor),
      ),
      child: Row(
        children: [
          Icon(icon, color: _kPrimaryDeep, size: 26),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    color: tp,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: TextStyle(color: ts, fontSize: 12, height: 1.35),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _locRow(
    IconData icon,
    Color iconColor,
    String label,
    String addr,
    Color tp,
    Color ts,
  ) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 15, color: iconColor),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            '$label: $addr',
            style: TextStyle(
              color: tp,
              fontSize: 12.5,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
      ],
    );
  }
}

Future<void> _openAcceptedOrderWithFreshData({
  required BuildContext context,
  required String orderId,
  required String driverRole,
  required Map<String, dynamic> fallbackData,
  required String passengerName,
  required int fallbackFare,
}) async {
  Map<String, dynamic> freshData = {
    ...fallbackData,
    'status': 'onPickup',
  };
  try {
    final snap = await FirebaseFirestore.instance
        .collection('orders')
        .doc(orderId)
        .get();
    if (snap.exists && snap.data() != null) {
      freshData = snap.data()!;
    }
  } catch (_) {}

  final isTitip = (freshData['serviceType'] ?? '').toString() == 'titip';
  final acceptedOneWay = !isTitip &&
      driverRole == 'driver_kampus' &&
      (freshData['isOneWayPromo'] == true ||
          (freshData['matchTier'] as num?)?.toInt() == 1);
  final finalFare = (freshData['fareAmount'] as num?)?.toInt() ?? fallbackFare;
  final origFare = (freshData['baseFareAmount'] as num?)?.toInt() ?? finalFare;
  final rawFreshPct =
      (freshData['oneWayDiscountPercent'] as num?)?.toInt() ?? 0;
  final oneWayDiscAmt =
      (freshData['oneWayDiscountAmount'] as num?)?.toInt() ?? 0;
  final voucherDiscAmt = (freshData['voucherDiscount'] as num?)?.toInt() ?? 0;
  final voucherTitle = (freshData['voucherTitle'] ?? '').toString().trim();
  final breakdown = FarePricingService.calculateFinalBreakdown(
    baseFare: origFare,
    isOneWay: acceptedOneWay,
    oneWayDiscountPercentOverride: rawFreshPct > 0 ? rawFreshPct : null,
    voucherDiscount: voucherDiscAmt,
    voucherTitle: voucherTitle.isNotEmpty ? voucherTitle : null,
  );
  final pct = breakdown.oneWayDiscountPercent;
  final effectiveFinal = finalFare > 0 ? finalFare : breakdown.finalFare;
  final effectiveSummary = (freshData['fareBreakdownSummary'] ?? '')
          .toString()
          .trim()
          .isNotEmpty
      ? freshData['fareBreakdownSummary'].toString().trim()
      : breakdown.summaryText;

  if (acceptedOneWay || breakdown.voucherDiscount > 0) {
    final titleStr = acceptedOneWay && breakdown.voucherDiscount > 0
        ? 'One-Way (-$pct%) + Voucher Aktif!'
        : (acceptedOneWay
            ? 'One-Way Aktif! (-$pct%)'
            : 'Voucher Promo Aktif!');
    final highlightParts = <String>[
      'Harga Asli ${MerchantService.formatRupiah(origFare)}',
      if (acceptedOneWay && (oneWayDiscAmt > 0 || breakdown.oneWayDiscount > 0))
        'One-Way -$pct% (-${MerchantService.formatRupiah(oneWayDiscAmt > 0 ? oneWayDiscAmt : breakdown.oneWayDiscount)})',
      if (breakdown.voucherDiscount > 0)
        'Voucher (-${MerchantService.formatRupiah(breakdown.voucherDiscount)})',
    ];
    AppNotificationStore.add(
      title: titleStr,
      message: '$passengerName · $effectiveSummary',
      icon: acceptedOneWay ? Icons.bolt_rounded : Icons.local_offer_rounded,
      color: const Color(0xFF16A34A),
    );
    if (context.mounted) {
      await AppPopupDialog.showStatusUpdate(
        context,
        title: titleStr,
        badgeText: acceptedOneWay ? 'ONE-WAY TIER 1' : 'PROMO VOUCHER',
        icon: acceptedOneWay ? Icons.bolt_rounded : Icons.local_offer_rounded,
        accentColor: const Color(0xFF16A34A),
        message: acceptedOneWay
            ? 'Penumpang $passengerName searah dengan rute kuliahmu. Seluruh potongan sudah diakumulasikan ke harga akhir.'
            : 'Penumpang $passengerName memakai voucher promo. Harga akhir sudah disesuaikan.',
        highlightLabel: highlightParts.join(' · '),
        highlightValue: MerchantService.formatRupiah(effectiveFinal),
        buttonText: 'Mulai Navigasi',
      );
    }
  }

  if (!context.mounted) return;
  openDriverRideNavigation(
    context,
    orderId: orderId,
    driverRole: driverRole,
    data: freshData,
  );
}
