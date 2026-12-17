import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import '../../services/map_route_service.dart';
import '../../services/rating_service.dart';
import '../../services/ride_dispatch_service.dart';
import '../../widgets/app_popup_dialog.dart';
import '../../widgets/cancel_reason_sheet.dart';

const Color _kPrimary = Color(0xFFC0F637);
const Color _kPrimaryDeep = Color(0xFF65A30D);
const Color _kTitipAccent = Color(0xFF3B82F6);
const Color _kBgDark = Color(0xFF0E1009);
const Color _kBgLight = Color(0xFFF6F8F2);
const Color _kCardDark = Color(0xFF1A2211);
const Color _kBorderDark = Color(0xFF2B371C);
const Color _kBorderLight = Color(0xFFE5EAE0);

/// Halaman pelacakan real-time untuk pesanan **GasTitip** (Titip Barang).
/// Terhubung langsung ke dokumen `orders/{orderId}` di Firestore sehingga
/// status pencarian driver, pengambilan barang, pengantaran, hingga selesai
/// tampil secara langsung dan akurat.
class TitipOrderTrackingScreen extends StatefulWidget {
  final String orderId;
  final String itemsSummary;
  final String originAddress;
  final String destinationAddress;
  final String totalLabel;
  final String paymentMethod;
  final String initialPaymentStatus;
  final String initialStatus;
  final LatLng? pickupLatLng;
  final LatLng? destLatLng;

  const TitipOrderTrackingScreen({
    super.key,
    required this.orderId,
    required this.itemsSummary,
    required this.originAddress,
    required this.destinationAddress,
    required this.totalLabel,
    this.paymentMethod = 'GasPay',
    this.initialPaymentStatus = 'paid',
    this.initialStatus = 'searching',
    this.pickupLatLng,
    this.destLatLng,
  });

  @override
  State<TitipOrderTrackingScreen> createState() =>
      _TitipOrderTrackingScreenState();
}

class _TitipOrderTrackingScreenState extends State<TitipOrderTrackingScreen> {
  final RideDispatchService _dispatch = RideDispatchService();
  final MapController _mapController = MapController();

  Stream<DocumentSnapshot<Map<String, dynamic>>>? _orderStream;
  Timer? _escalationTimer;
  int _escalationAttempts = 0;
  static const int _maxEscalationAttempts = 3;

  late LatLng _pickupPos;
  late LatLng _destPos;
  List<LatLng> _routePoints = [];
  bool _isMapReady = false;
  bool _isCancelling = false;
  bool _completedPopupShown = false;

  int _selectedDriverStars = 0;
  bool _submittingRating = false;
  bool _ratingSentLocal = false;

  bool get _isRemoteOrder => !widget.orderId.startsWith('local_');

  @override
  void initState() {
    super.initState();
    _pickupPos =
        widget.pickupLatLng ??
        MapRouteService.resolveCoordinate(widget.originAddress);
    _destPos =
        widget.destLatLng ??
        MapRouteService.resolveCoordinate(widget.destinationAddress);

    if (_isRemoteOrder) {
      _orderStream = FirebaseFirestore.instance
          .collection('orders')
          .doc(widget.orderId)
          .snapshots()
          .asBroadcastStream();

      _escalationTimer = Timer.periodic(
        const Duration(seconds: 15),
        (_) => _runEscalationStep(),
      );
    }
    _loadRoute();
  }

  @override
  void dispose() {
    _escalationTimer?.cancel();
    _mapController.dispose();
    super.dispose();
  }

  Future<void> _loadRoute() async {
    try {
      final result = await MapRouteService.fetchRoadRoute(_pickupPos, _destPos);
      if (!mounted) return;
      setState(() => _routePoints = result.points);
      _fitMapBounds();
    } catch (_) {}
  }

  void _fitMapBounds([LatLng? driverPos]) {
    if (!_isMapReady) return;
    final pts = <LatLng>[_pickupPos, _destPos];
    if (driverPos != null) pts.add(driverPos);
    if (_routePoints.length >= 2) {
      pts.add(_routePoints.first);
      pts.add(_routePoints.last);
    }
    try {
      _mapController.fitCamera(
        CameraFit.coordinates(
          coordinates: pts,
          padding: const EdgeInsets.fromLTRB(44, 56, 44, 56),
          maxZoom: 16.2,
        ),
      );
    } catch (_) {}
  }

  Future<void> _runEscalationStep() async {
    if (!mounted || !_isRemoteOrder) return;
    if (_escalationAttempts >= _maxEscalationAttempts) {
      _escalationTimer?.cancel();
      return;
    }
    _escalationAttempts++;
    await _dispatch.escalateIfTimedOut(
      orderId: widget.orderId,
      pickupPos: _pickupPos,
    );
  }

  int _stepForStatus(String status) {
    return switch (status) {
      'accepted' || 'onPickup' => 1,
      'arrived' => 2,
      'onTrip' => 3,
      'completed' => 4,
      'cancelled' => -1,
      _ => 0, // searching / pending
    };
  }

  Future<void> _handleCancelOrder() async {
    if (_isCancelling || !_isRemoteOrder) return;
    final reason = await showCancelReasonSheet(
      context,
      title: 'Batalkan Pesanan GasTitip?',
      subtitle: 'Pilih alasan pembatalan pesanan titip barang Anda:',
    );
    if (reason == null || !mounted) return;

    setState(() => _isCancelling = true);
    try {
      final refunded = await _dispatch.cancelRideOrderByPassenger(
        widget.orderId,
        reason: reason,
      );
      if (!mounted) return;
      await AppPopupDialog.showInfo(
        context,
        title: 'Pesanan GasTitip Dibatalkan',
        message: refunded
            ? 'Pesanan telah dibatalkan ($reason). Dana GasPay Anda telah dikembalikan secara otomatis ke dompet.'
            : 'Pesanan titip barang berhasil dibatalkan ($reason).',
        icon: Icons.cancel_outlined,
        accentColor: Colors.orange,
      );
    } catch (e) {
      if (!mounted) return;
      await AppPopupDialog.showError(
        context,
        title: 'Gagal Membatalkan',
        message: 'Tidak dapat membatalkan pesanan saat ini: $e',
      );
    } finally {
      if (mounted) setState(() => _isCancelling = false);
    }
  }

  Future<void> _submitDriverRating(String driverId) async {
    if (_selectedDriverStars <= 0) {
      await AppPopupDialog.showWarning(
        context,
        title: 'Pilih Rating Bintang',
        message: 'Silakan pilih jumlah bintang (1–5) terlebih dahulu sebelum mengirim penilaian.',
      );
      return;
    }
    if (driverId.isEmpty) return;

    setState(() => _submittingRating = true);
    try {
      await RatingService().rateUser(
        targetUid: driverId,
        score: _selectedDriverStars.toDouble(),
        orderId: widget.orderId,
        raterRole: 'mahasiswa',
      );
      if (!mounted) return;
      setState(() => _ratingSentLocal = true);
      await AppPopupDialog.showSuccess(
        context,
        title: 'Rating Terkirim',
        message: 'Terima kasih! Penilaian bintang $_selectedDriverStars untuk driver telah tersimpan.',
      );
    } catch (e) {
      if (!mounted) return;
      await AppPopupDialog.showError(
        context,
        title: 'Gagal Mengirim Rating',
        message: 'Terjadi kendala saat menyimpan penilaian: $e',
      );
    } finally {
      if (mounted) setState(() => _submittingRating = false);
    }
  }

  void _maybeShowCompletedPopup(String dest, String fareLabel) {
    if (_completedPopupShown) return;
    _completedPopupShown = true;
    _escalationTimer?.cancel();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      AppPopupDialog.showOrderCompleted(
        context,
        badgeText: 'GASTITIP SELESAI',
        title: 'Barang Titipan Sudah Tiba!',
        message:
            'Barang titipan Anda (${widget.itemsSummary}) telah diterima di $dest. Terima kasih telah menggunakan GasTitip Kampus.',
        amountCaption: 'Total Ongkos Titip',
        amountLabel: fareLabel,
        buttonText: 'Oke, Mengerti',
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? _kBgDark : _kBgLight;
    final cardBg = isDark ? _kCardDark : Colors.white;
    final border = isDark ? _kBorderDark : _kBorderLight;
    final tp = isDark ? Colors.white : const Color(0xFF0F172A);
    final ts = isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B);

    return Scaffold(
      backgroundColor: bg,
      appBar: AppBar(
        backgroundColor: cardBg,
        elevation: 0,
        leading: IconButton(
          icon: Icon(Icons.arrow_back_rounded, color: tp),
          onPressed: () => Navigator.of(context).maybePop(),
        ),
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Lacak GasTitip',
              style: TextStyle(
                color: tp,
                fontSize: 16.5,
                fontWeight: FontWeight.w800,
              ),
            ),
            Text(
              'Titip Barang Kampus · Real-Time',
              style: TextStyle(
                color: ts,
                fontSize: 11.5,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
      body: StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
        stream: _orderStream,
        builder: (context, snapshot) {
          final data = snapshot.data?.data() ?? const <String, dynamic>{};
          final status = (data['status'] ?? widget.initialStatus).toString();
          final step = _stepForStatus(status);
          final isCancelled = status == 'cancelled';
          final isCompleted = status == 'completed';

          final items =
              (data['items'] ?? widget.itemsSummary).toString().trim();
          final origin =
              (data['originAddress'] ?? widget.originAddress).toString().trim();
          final dest = (data['destinationAddress'] ?? widget.destinationAddress)
              .toString()
              .trim();
          final paymentMethod =
              (data['paymentMethod'] ?? widget.paymentMethod).toString();
          final paymentStatus =
              (data['paymentStatus'] ?? widget.initialPaymentStatus).toString();
          final driverId = (data['driverId'] ?? '').toString().trim();
          final driverName = (data['driverName'] ?? '').toString().trim();
          final driverRole = (data['driverRole'] ?? '').toString().trim();
          final driverVehicle = (data['driverVehicle'] ?? '').toString().trim();
          final driverPlate = (data['driverPlate'] ?? '').toString().trim();
          final tierLabel = (data['dispatchTierLabel'] ??
                  'Menghubungi Driver Mahasiswa & Umum terdekat...')
              .toString();
          final cancelReason = (data['cancelReason'] ?? '').toString().trim();
          final bool alreadyRated =
              _ratingSentLocal || data['passengerRatedDriver'] == true;

          final dLat = (data['driverLat'] as num?)?.toDouble();
          final dLng = (data['driverLng'] as num?)?.toDouble();
          final LatLng? driverPos =
              (dLat != null && dLng != null) ? LatLng(dLat, dLng) : null;

          if (step >= 1 || isCancelled) {
            _escalationTimer?.cancel();
          }
          if (isCompleted) {
            _maybeShowCompletedPopup(dest, widget.totalLabel);
          }

          final headline = switch (status) {
            'accepted' || 'onPickup' => 'Driver Menuju Lokasi Pengambilan',
            'arrived' => 'Driver Tiba di Lokasi Titip Barang',
            'onTrip' => 'Driver Sedang Mengantar Barang Anda',
            'completed' => 'Barang Titipan Telah Sampai!',
            'cancelled' => 'Pesanan GasTitip Dibatalkan',
            _ => 'Mencari Driver Terdekat...',
          };

          final subHeadline = switch (status) {
            'accepted' || 'onPickup' =>
              'Driver sedang menuju $origin untuk mengambil barang titipan Anda.',
            'arrived' =>
              'Driver sudah berada di lokasi pengambilan barang.',
            'onTrip' =>
              'Barang titipan dalam perjalanan menuju $dest.',
            'completed' =>
              'Pesanan selesai diterima di $dest.',
            'cancelled' => cancelReason.isNotEmpty
                ? 'Alasan: $cancelReason'
                : 'Pesanan telah dibatalkan.',
            _ => tierLabel,
          };

          final canCancel = !isCancelled && !isCompleted && status != 'onTrip';

          return Column(
            children: [
              // 1. Peta Live Rute & Posisi Driver
              SizedBox(
                height: 235,
                width: double.infinity,
                child: Stack(
                  children: [
                    GasKampusLiveMap(
                      mapController: _mapController,
                      mapStyle: GasMapStyle.street,
                      initialCenter: driverPos ?? _pickupPos,
                      initialZoom: 14.8,
                      onMapReady: () {
                        _isMapReady = true;
                        _fitMapBounds(driverPos);
                      },
                      polylines: [
                        if (_routePoints.length >= 2)
                          Polyline(
                            points: _routePoints,
                            color: _kTitipAccent,
                            strokeWidth: 5,
                          ),
                      ],
                      markers: [
                        MapRouteService.buildPlacePinMarker(
                          point: _pickupPos,
                          label: 'Ambil',
                          color: _kTitipAccent,
                          icon: Icons.shopping_bag_rounded,
                        ),
                        MapRouteService.buildPlacePinMarker(
                          point: _destPos,
                          label: 'Tujuan',
                          color: Colors.redAccent,
                          icon: Icons.flag_rounded,
                        ),
                        if (driverPos != null)
                          MapRouteService.buildDriverMotorMarker(
                            point: driverPos,
                            headingDegrees: 0.0,
                          ),
                      ],
                    ),
                    Positioned(
                      right: 12,
                      bottom: 12,
                      child: Material(
                        color: cardBg,
                        shape: const CircleBorder(),
                        elevation: 3,
                        child: IconButton(
                          tooltip: 'Fokuskan Rute',
                          icon: Icon(
                            Icons.my_location_rounded,
                            color: _kPrimaryDeep,
                            size: 20,
                          ),
                          onPressed: () => _fitMapBounds(driverPos),
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              // 2. Detail Status & Progres Live
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(18, 16, 18, 28),
                  children: [
                    // Kartu Status Utama
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: cardBg,
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                          color: isCancelled
                              ? Colors.redAccent.withValues(alpha: 0.45)
                              : (isCompleted
                                  ? const Color(0xFF16A34A)
                                      .withValues(alpha: 0.5)
                                  : _kTitipAccent.withValues(alpha: 0.4)),
                          width: 1.4,
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Container(
                                width: 42,
                                height: 42,
                                decoration: BoxDecoration(
                                  color: (isCancelled
                                          ? Colors.redAccent
                                          : (isCompleted
                                              ? const Color(0xFF16A34A)
                                              : _kTitipAccent))
                                      .withValues(alpha: 0.14),
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Icon(
                                  isCancelled
                                      ? Icons.cancel_rounded
                                      : (isCompleted
                                          ? Icons.check_circle_rounded
                                          : Icons.shopping_bag_rounded),
                                  color: isCancelled
                                      ? Colors.redAccent
                                      : (isCompleted
                                          ? const Color(0xFF16A34A)
                                          : _kTitipAccent),
                                  size: 24,
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      headline,
                                      style: TextStyle(
                                        color: tp,
                                        fontSize: 15.5,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                    const SizedBox(height: 3),
                                    Text(
                                      subHeadline,
                                      style: TextStyle(
                                        color: ts,
                                        fontSize: 12.2,
                                        height: 1.35,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                          if (!isCancelled) ...[
                            const SizedBox(height: 16),
                            _buildStepBar(step, tp, ts, border),
                          ],
                          if (step == 0 && !isCancelled) ...[
                            const SizedBox(height: 12),
                            ClipRRect(
                              borderRadius: BorderRadius.circular(6),
                              child: const LinearProgressIndicator(
                                minHeight: 4,
                                color: _kTitipAccent,
                                backgroundColor: Color(0x223B82F6),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),

                    const SizedBox(height: 14),

                    // Kartu Info Driver (bila sudah ditemukan)
                    if (driverName.isNotEmpty) ...[
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: cardBg,
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(color: border),
                        ),
                        child: Row(
                          children: [
                            Container(
                              width: 46,
                              height: 46,
                              decoration: BoxDecoration(
                                color: _kPrimary.withValues(alpha: 0.22),
                                shape: BoxShape.circle,
                              ),
                              child: const Icon(
                                Icons.two_wheeler_rounded,
                                color: Color(0xFF0A0F02),
                                size: 24,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Flexible(
                                        child: Text(
                                          driverName,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            color: tp,
                                            fontSize: 14.5,
                                            fontWeight: FontWeight.w800,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 6),
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 8,
                                          vertical: 2,
                                        ),
                                        decoration: BoxDecoration(
                                          color: _kPrimary.withValues(
                                            alpha: 0.22,
                                          ),
                                          borderRadius: BorderRadius.circular(
                                            99,
                                          ),
                                        ),
                                        child: Text(
                                          driverRole == 'driver_kampus'
                                              ? 'Driver Mahasiswa'
                                              : 'Driver Umum',
                                          style: TextStyle(
                                            color: isDark
                                                ? _kPrimary
                                                : const Color(0xFF3F6212),
                                            fontSize: 10.5,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    [
                                      if (driverVehicle.isNotEmpty)
                                        driverVehicle,
                                      if (driverPlate.isNotEmpty &&
                                          driverPlate != '-')
                                        driverPlate,
                                    ].join(' · '),
                                    style: TextStyle(
                                      color: ts,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 14),
                    ],

                    // Kartu Detail Barang & Rute
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: cardBg,
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(color: border),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Rincian Titip Barang',
                            style: TextStyle(
                              color: tp,
                              fontSize: 14,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(height: 12),
                          _infoRow(
                            Icons.inventory_2_outlined,
                            _kTitipAccent,
                            'Barang Titipan',
                            items,
                            tp,
                            ts,
                          ),
                          const SizedBox(height: 10),
                          _infoRow(
                            Icons.my_location_rounded,
                            _kPrimaryDeep,
                            'Ambil dari',
                            origin,
                            tp,
                            ts,
                          ),
                          const SizedBox(height: 10),
                          _infoRow(
                            Icons.location_on_rounded,
                            Colors.redAccent,
                            'Antar ke',
                            dest,
                            tp,
                            ts,
                          ),
                          Divider(height: 22, color: border),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                'Pembayaran ($paymentMethod)',
                                style: TextStyle(
                                  color: ts,
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              Text(
                                widget.totalLabel,
                                style: TextStyle(
                                  color: tp,
                                  fontSize: 15,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text(
                            paymentStatus == 'paid'
                                ? 'Status: Lunas'
                                : (paymentStatus == 'refunded'
                                    ? 'Status: Dana Dikembalikan'
                                    : 'Status: Bayar Tunai ke Driver'),
                            style: TextStyle(
                              color: paymentStatus == 'paid'
                                  ? const Color(0xFF16A34A)
                                  : ts,
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ),

                    // Rating Driver bila sudah selesai
                    if (isCompleted && driverId.isNotEmpty && !alreadyRated) ...[
                      const SizedBox(height: 14),
                      Container(
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: cardBg,
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(
                            color: _kPrimary.withValues(alpha: 0.6),
                          ),
                        ),
                        child: Column(
                          children: [
                            Text(
                              'Beri Penilaian untuk ${driverName.isNotEmpty ? driverName : 'Driver'}',
                              style: TextStyle(
                                color: tp,
                                fontSize: 14,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: List.generate(5, (i) {
                                final star = i + 1;
                                final active = star <= _selectedDriverStars;
                                return IconButton(
                                  onPressed: () => setState(
                                    () => _selectedDriverStars = star,
                                  ),
                                  icon: Icon(
                                    active
                                        ? Icons.star_rounded
                                        : Icons.star_outline_rounded,
                                    color: active ? Colors.amber : ts,
                                    size: 32,
                                  ),
                                );
                              }),
                            ),
                            const SizedBox(height: 8),
                            SizedBox(
                              width: double.infinity,
                              height: 44,
                              child: ElevatedButton(
                                onPressed: _submittingRating
                                    ? null
                                    : () => _submitDriverRating(driverId),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: _kPrimary,
                                  foregroundColor: const Color(0xFF0A0F02),
                                  elevation: 0,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                ),
                                child: Text(
                                  _submittingRating
                                      ? 'Mengirim...'
                                      : 'Kirim Penilaian',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],

                    const SizedBox(height: 18),

                    // Tombol Aksi Bawah
                    if (canCancel)
                      SizedBox(
                        width: double.infinity,
                        height: 48,
                        child: OutlinedButton.icon(
                          onPressed: _isCancelling ? null : _handleCancelOrder,
                          style: OutlinedButton.styleFrom(
                            foregroundColor: Colors.redAccent,
                            side: const BorderSide(color: Colors.redAccent),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                          icon: const Icon(Icons.cancel_outlined, size: 19),
                          label: Text(
                            _isCancelling
                                ? 'Membatalkan...'
                                : 'Batalkan Pesanan',
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ),
                      ),
                    if (isCompleted || isCancelled)
                      SizedBox(
                        width: double.infinity,
                        height: 48,
                        child: ElevatedButton(
                          onPressed: () => Navigator.of(context).maybePop(),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: _kPrimary,
                            foregroundColor: const Color(0xFF0A0F02),
                            elevation: 0,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                          child: const Text(
                            'Kembali ke Beranda',
                            style: TextStyle(fontWeight: FontWeight.w800),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildStepBar(int currentStep, Color tp, Color ts, Color border) {
    const labels = ['Cari', 'Jemput', 'Tiba', 'Antar', 'Selesai'];
    return Row(
      children: List.generate(labels.length, (idx) {
        final active = idx <= currentStep;
        return Expanded(
          child: Column(
            children: [
              Container(
                height: 5,
                margin: const EdgeInsets.symmetric(horizontal: 2),
                decoration: BoxDecoration(
                  color: active ? _kTitipAccent : border,
                  borderRadius: BorderRadius.circular(99),
                ),
              ),
              const SizedBox(height: 5),
              Text(
                labels[idx],
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: active ? tp : ts,
                  fontSize: 10,
                  fontWeight: active ? FontWeight.w800 : FontWeight.w500,
                ),
              ),
            ],
          ),
        );
      }),
    );
  }

  Widget _infoRow(
    IconData icon,
    Color iconColor,
    String label,
    String value,
    Color tp,
    Color ts,
  ) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 17, color: iconColor),
        const SizedBox(width: 9),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: TextStyle(
                  color: ts,
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 1),
              Text(
                value.isEmpty ? '-' : value,
                style: TextStyle(
                  color: tp,
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
