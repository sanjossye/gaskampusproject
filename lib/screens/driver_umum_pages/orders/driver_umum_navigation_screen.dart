import 'dart:async';
import 'dart:math' as math;
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import '../../../services/fare_pricing_service.dart';
import '../../../services/map_route_service.dart';
import '../../../services/rating_service.dart';
import '../../../services/ride_dispatch_service.dart';
import '../../../services/wallet_service.dart';
import '../../../services/zone_service.dart';
import '../../../widgets/app_popup_dialog.dart';
import '../../../widgets/one_way_fare_card.dart';
import '../../driver_pages/home/driver_home_screen.dart';
import '../driver_umum_home_screen.dart';

const Color kPrimary = Color(0xFFC0F637);
const Color kPrimaryDeep = Color(0xFF65A30D);
const Color kCampusDark = Color(0xFF1D2210);

/// Satu layar Navigasi Driver (Driver Umum & Driver Mahasiswa) yang simpel dan
/// selaras dengan layar Mahasiswa:
/// - **Atas**: Peta navigasi penuh (rute jemput -> otomatis lanjut rute antar tujuan).
/// - **Bawah**: Kartu ringkas deskripsi penumpang & ubah status langsung
///   (`Jemput` -> `Tiba` -> `Antar` -> `Selesai`) tersinkron real-time ke Firestore.
class DriverUmumNavigationScreen extends StatefulWidget {
  final String orderId;
  final String passengerName;
  final String passengerRole;
  final int fareAmount;
  final String pickupAddress;
  final String dropoffAddress;
  final String paymentMethod;
  final String zone;
  final LatLng? pickupLatLng;
  final LatLng? dropoffLatLng;
  final String? passengerId;
  final bool initiallyArrived;
  final String initialStatus;
  final String serviceType;
  final String? itemsDescription;
  final String? driverRole;

  const DriverUmumNavigationScreen({
    super.key,
    this.orderId = 'order_live_01',
    this.passengerName = 'Mahasiswa',
    this.passengerRole = 'Mahasiswa GasKampus',
    this.fareAmount = 15000,
    this.pickupAddress = 'Titik Jemput',
    this.dropoffAddress = 'Lokasi Tujuan',
    this.paymentMethod = 'GasPay',
    this.zone = 'Kampus USU',
    this.pickupLatLng,
    this.dropoffLatLng,
    this.passengerId,
    this.initiallyArrived = false,
    this.initialStatus = 'onPickup',
    this.serviceType = 'antar',
    this.itemsDescription,
    this.driverRole,
  });

  @override
  State<DriverUmumNavigationScreen> createState() =>
      _DriverUmumNavigationScreenState();
}

class _DriverUmumNavigationScreenState extends State<DriverUmumNavigationScreen>
    with SingleTickerProviderStateMixin {
  final RideDispatchService _dispatch = RideDispatchService();
  final MapController _mapController = MapController();

  late AnimationController _pulseController;
  late Animation<double> _pulseAnimation;

  late final LatLng _pickupLatLng;
  late final LatLng _dropoffLatLng;
  LatLng _driverLatLng = MapRouteService.lastKnownDriverGps?.position ??
      MapRouteService.defaultDriverSpawn;
  LatLng _lastRoutedGps = MapRouteService.defaultDriverSpawn;
  double _driverHeading = 0.0;

  GasMapStyle _mapStyle = GasMapStyle.street;
  List<LatLng> _pickupRoutePoints = [];
  List<LatLng> _tripRoutePoints = [];
  List<LatLng> _simulationPath = [];
  int _simulationIndex = 0;

  // Status alur sederhana: 'onPickup' -> 'arrived' -> 'onTrip' -> 'completed'
  late String _status;
  double _distanceKm = 0.8;
  int _etaMinutes = 3;
  bool _isLoadingRoute = true;
  bool _isMapReady = false;
  bool _isSimulating = false;
  bool _simulationModeActive = false;
  bool _arrivedPickupLocked = false;
  bool _arrivedDropoffLocked = false;
  bool _isUpdatingStatus = false;
  bool _completedHandled = false;
  bool _isRealDeviceGps =
      MapRouteService.lastKnownDriverGps?.isRealDeviceGps ?? false;

  Timer? _simulationTimer;
  StreamSubscription<DriverGpsResult>? _gpsSub;
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _orderSub;
  DateTime _lastFirestoreSync = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime _lastOrderLocSync = DateTime.fromMillisecondsSinceEpoch(0);
  String _receiptNumber = '';
  int _liveFareAmount = 0;
  int _baseFareAmount = 0;
  bool _isOneWayOrder = false;
  int _oneWayDiscountPercent = 0;
  int _oneWayDiscountAmount = 0;
  int _voucherDiscount = 0;
  String? _voucherTitle;
  int _pricePerKm = 0;
  double _orderDistanceKm = 0.0;

  bool get _isOnTrip => _status == 'onTrip';
  bool get _isArrived => _status == 'arrived';
  bool get _isCompleted => _status == 'completed';
  bool get _isTitip => widget.serviceType == 'titip';
  LatLng get _activeTarget => _isOnTrip ? _dropoffLatLng : _pickupLatLng;

  String _normalizeStatus(String raw) {
    switch (raw) {
      case 'arrived':
        return 'arrived';
      case 'onTrip':
      case 'on_trip':
      case 'delivering':
        return 'onTrip';
      case 'completed':
      case 'done':
        return 'completed';
      case 'cancelled':
      case 'canceled':
        return 'cancelled';
      default:
        return 'onPickup';
    }
  }

  @override
  void initState() {
    super.initState();
    _status = widget.initiallyArrived
        ? 'arrived'
        : _normalizeStatus(widget.initialStatus);
    _liveFareAmount = widget.fareAmount;
    _baseFareAmount = widget.fareAmount;

    _pickupLatLng =
        widget.pickupLatLng ??
        MapRouteService.resolveCoordinate(widget.pickupAddress);
    _dropoffLatLng =
        widget.dropoffLatLng ??
        MapRouteService.resolveCoordinate(
          widget.dropoffAddress,
          fallbackZone: widget.zone,
        );

    if (_isArrived || _isOnTrip) {
      _arrivedPickupLocked = true;
      _driverLatLng = _pickupLatLng;
      _lastRoutedGps = _pickupLatLng;
    } else if (_isCompleted) {
      _arrivedPickupLocked = true;
      _arrivedDropoffLocked = true;
      _driverLatLng = _dropoffLatLng;
      _lastRoutedGps = _dropoffLatLng;
    }

    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 2),
    )..repeat(reverse: true);

    _pulseAnimation = Tween<double>(begin: 0.9, end: 1.2).animate(
      CurvedAnimation(parent: _pulseController, curve: Curves.easeInOut),
    );

    _initNavigationMap();
    _listenOrderRealtime();
  }

  @override
  void dispose() {
    _orderSub?.cancel();
    _simulationTimer?.cancel();
    _gpsSub?.cancel();
    _pulseController.dispose();
    _mapController.dispose();
    super.dispose();
  }

  void _listenOrderRealtime() {
    if (widget.orderId.isEmpty || widget.orderId.startsWith('order_live_')) {
      return;
    }
    _orderSub = FirebaseFirestore.instance
        .collection('orders')
        .doc(widget.orderId)
        .snapshots()
        .listen(
          (snap) {
            if (!mounted || !snap.exists) return;
            final data = snap.data() ?? {};
            final nextStatus = _normalizeStatus(
              (data['status'] ?? _status).toString(),
            );
            final receiptNo = (data['receiptNumber'] ?? '').toString().trim();
            if (receiptNo.isNotEmpty && receiptNo != _receiptNumber) {
              _receiptNumber = receiptNo;
            }
            final liveFare = (data['fareAmount'] as num?)?.toInt();
            final liveBase = (data['baseFareAmount'] as num?)?.toInt();
            final liveOneWay = data['isOneWayPromo'] == true ||
                (data['matchTier'] as num?)?.toInt() == 1;
            final liveOneWayPct =
                (data['oneWayDiscountPercent'] as num?)?.toInt() ?? 0;
            final liveOneWayAmt =
                (data['oneWayDiscountAmount'] as num?)?.toInt() ?? 0;
            final liveVoucherDisc =
                (data['voucherDiscount'] as num?)?.toInt() ?? 0;
            final liveVoucherTitle =
                (data['voucherTitle'] ?? '').toString().trim();
            final livePerKm = (data['pricePerKm'] as num?)?.toInt() ?? 0;
            final liveOrderDist = (data['distanceKm'] as num?)?.toDouble() ?? 0.0;
            if (liveFare != null && liveFare > 0 && liveFare != _liveFareAmount ||
                (liveBase != null && liveBase > 0 && liveBase != _baseFareAmount) ||
                liveOneWay != _isOneWayOrder ||
                liveOneWayAmt != _oneWayDiscountAmount ||
                liveVoucherDisc != _voucherDiscount) {
              setState(() {
                if (liveFare != null && liveFare > 0) _liveFareAmount = liveFare;
                if (liveBase != null && liveBase > 0) _baseFareAmount = liveBase;
                _isOneWayOrder = liveOneWay;
                _oneWayDiscountPercent = liveOneWayPct;
                _oneWayDiscountAmount = liveOneWayAmt;
                _voucherDiscount = liveVoucherDisc;
                _voucherTitle =
                    liveVoucherTitle.isNotEmpty ? liveVoucherTitle : null;
                if (livePerKm > 0) _pricePerKm = livePerKm;
                if (liveOrderDist > 0) _orderDistanceKm = liveOrderDist;
              });
            }

            if (nextStatus == 'cancelled') {
              _simulationTimer?.cancel();
              AppPopupDialog.showWarning(
                context,
                title: 'Pesanan Dibatalkan',
                message:
                    'Pesanan telah dibatalkan oleh pemesan. Anda dapat kembali menerima orderan berikutnya.',
              ).then((_) {
                _exitNavigationScreen();
              });
              return;
            }

            final remoteLat = (data['driverLat'] as num?)?.toDouble();
            final remoteLng = (data['driverLng'] as num?)?.toDouble();
            final remoteHeading = (data['driverHeading'] as num?)?.toDouble();
            final canApplyRemotePos = remoteLat != null &&
                remoteLng != null &&
                !_isSimulating &&
                !_isCompleted &&
                !_isArrived &&
                !_arrivedDropoffLocked &&
                !(_arrivedPickupLocked && !_isOnTrip);
            if (canApplyRemotePos) {
              final remotePos = LatLng(remoteLat, remoteLng);
              final moved = MapRouteService.distanceInMeters(
                _driverLatLng,
                remotePos,
              );
              if (moved > 2.0) {
                final distM = MapRouteService.distanceInMeters(
                  remotePos,
                  _activeTarget,
                );
                final distKm = math.max(0.0, distM / 1000.0);
                setState(() {
                  _driverLatLng = remotePos;
                  if (remoteHeading != null) {
                    _driverHeading = remoteHeading;
                  }
                  if (!_isOnTrip && distM <= 25.0) {
                    _arrivedPickupLocked = true;
                    _simulationModeActive = true;
                    _driverLatLng = _pickupLatLng;
                    _distanceKm = 0.0;
                    _etaMinutes = 0;
                  } else if (_isOnTrip && distM <= 25.0) {
                    _arrivedDropoffLocked = true;
                    _simulationModeActive = true;
                    _driverLatLng = _dropoffLatLng;
                    _distanceKm = 0.0;
                    _etaMinutes = 0;
                  } else if (!_isArrived) {
                    _distanceKm = distKm;
                    _etaMinutes = distKm <= 0.05
                        ? 0
                        : math.max(1, ((distKm / 24.0) * 60.0).ceil());
                  }
                });
                if (_isMapReady) {
                  try {
                    _mapController.move(
                      _driverLatLng,
                      math.max(_mapController.camera.zoom, 15.2),
                    );
                  } catch (_) {}
                }
              }
            }

            if (nextStatus != _status) {
              setState(() => _status = nextStatus);
              if (nextStatus == 'onTrip') {
                _arrivedPickupLocked = true;
                _prepareTripRouteAndBounds();
              } else if (nextStatus == 'arrived') {
                _simulationTimer?.cancel();
                _gpsSub?.cancel();
                _gpsSub = null;
                setState(() {
                  _isSimulating = false;
                  _simulationModeActive = true;
                  _arrivedPickupLocked = true;
                  _driverLatLng = _pickupLatLng;
                  _distanceKm = 0.0;
                  _etaMinutes = 0;
                });
              } else if (nextStatus == 'completed') {
                _simulationTimer?.cancel();
                _gpsSub?.cancel();
                _gpsSub = null;
                setState(() {
                  _isSimulating = false;
                  _arrivedDropoffLocked = true;
                  _driverLatLng = _dropoffLatLng;
                  _distanceKm = 0.0;
                  _etaMinutes = 0;
                });
              }
            }
          },
          onError: (_) {},
        );
  }

  Future<void> _initNavigationMap() async {
    final gps = await MapRouteService.getCurrentDriverPosition(
      campusFallback: _isOnTrip || _isArrived
          ? _pickupLatLng
          : MapRouteService.defaultDriverSpawn,
    );

    if (!mounted) return;
    if (!_simulationModeActive && !_arrivedPickupLocked && !_arrivedDropoffLocked) {
      setState(() {
        _driverLatLng = gps.position;
        _lastRoutedGps = gps.position;
        _driverHeading = gps.heading != 0.0
            ? gps.heading
            : MapRouteService.calculateBearingDegrees(
                gps.position,
                _activeTarget,
              );
        _isRealDeviceGps = gps.isRealDeviceGps;
      });
    }

    await _loadRoutes();
    if (!_simulationModeActive && !_arrivedPickupLocked && !_arrivedDropoffLocked) {
      _startGpsListener();
    }
    _syncDriverLocationThrottled(force: true);
  }

  Future<void> _loadRoutes() async {
    final results = await Future.wait([
      MapRouteService.fetchRoadRoute(_driverLatLng, _pickupLatLng),
      MapRouteService.fetchRoadRoute(
        _isOnTrip ? _driverLatLng : _pickupLatLng,
        _dropoffLatLng,
      ),
    ]);

    if (!mounted) return;
    final toPickup = results[0];
    final toDropoff = results[1];
    final activeResult = _isOnTrip ? toDropoff : toPickup;

    setState(() {
      _pickupRoutePoints = toPickup.points;
      _tripRoutePoints = toDropoff.points;
      _simulationPath = MapRouteService.densifyRoutePoints(activeResult.points);
      _simulationIndex = 0;
      _distanceKm = _isArrived ? 0.0 : activeResult.distanceKm;
      _etaMinutes = _isArrived ? 0 : activeResult.durationMinutes;
      _isLoadingRoute = false;
    });

    if (_isMapReady) {
      _fitRouteBounds();
    }
  }

  Future<void> _prepareTripRouteAndBounds() async {
    _simulationTimer?.cancel();
    setState(() {
      _isSimulating = false;
      _isLoadingRoute = true;
      _arrivedPickupLocked = true;
      _arrivedDropoffLocked = false;
    });

    // Jika sudah tiba di titik jemput / memakai simulasi, pengantaran WAJIB mulai
    // dari titik jemput (jangan pernah mundur ke GPS realtime awal).
    final startPos =
        (_simulationModeActive || _arrivedPickupLocked || !_isRealDeviceGps)
            ? _pickupLatLng
            : _driverLatLng;
    final toDropoff = await MapRouteService.fetchRoadRoute(
      startPos,
      _dropoffLatLng,
    );
    if (!mounted) return;

    setState(() {
      _driverLatLng = startPos;
      _driverHeading = MapRouteService.calculateBearingDegrees(
        startPos,
        _dropoffLatLng,
      );
      _tripRoutePoints = toDropoff.points;
      _simulationPath = MapRouteService.densifyRoutePoints(toDropoff.points);
      _simulationIndex = 0;
      _distanceKm = toDropoff.distanceKm;
      _etaMinutes = toDropoff.durationMinutes;
      _isLoadingRoute = false;
    });

    _syncDriverLocationThrottled(force: true);
    if (_isMapReady) {
      _fitRouteBounds();
    }
  }

  void _startGpsListener() {
    _gpsSub = MapRouteService.watchDriverPosition().listen((gps) async {
      if (!mounted ||
          _isSimulating ||
          _isCompleted ||
          _isArrived ||
          _simulationModeActive ||
          _arrivedPickupLocked ||
          _arrivedDropoffLocked) {
        return;
      }

      final target = _activeTarget;
      final distMeters = MapRouteService.distanceInMeters(gps.position, target);
      final newHeading = gps.heading != 0.0
          ? gps.heading
          : MapRouteService.calculateBearingDegrees(_driverLatLng, gps.position);
      final movedSinceRoute = MapRouteService.distanceInMeters(
        _lastRoutedGps,
        gps.position,
      );

      setState(() {
        _driverLatLng = gps.position;
        _driverHeading = newHeading;
        _isRealDeviceGps = true;
        if (!_isArrived) {
          _distanceKm = distMeters / 1000.0;
          _etaMinutes = _distanceKm <= 0.05
              ? 0
              : math.max(1, ((_distanceKm / 24.0) * 60.0).ceil());
        }
      });

      _syncDriverLocationThrottled();

      if (movedSinceRoute > 20) {
        _lastRoutedGps = gps.position;
        final route = await MapRouteService.fetchRoadRoute(
          gps.position,
          target,
        );
        if (!mounted) return;
        setState(() {
          if (_isOnTrip) {
            _tripRoutePoints = route.points;
          } else {
            _pickupRoutePoints = route.points;
          }
          _simulationPath = MapRouteService.densifyRoutePoints(route.points);
          if (!_isArrived) {
            _distanceKm = route.distanceKm;
            _etaMinutes = route.durationMinutes;
          }
        });
      }
    });
  }

  void _syncDriverLocationThrottled({
    bool force = false,
    bool isSim = false,
  }) {
    final now = DateTime.now();
    final isRealOrder =
        widget.orderId.isNotEmpty && !widget.orderId.startsWith('order_live_');

    // Sinkron posisi real-time ke dokumen order agar layar Mahasiswa ikut bergerak paralel
    final orderMinMs = isSim ? 900 : 3000;
    if (isRealOrder &&
        (force || now.difference(_lastOrderLocSync).inMilliseconds >= orderMinMs)) {
      _lastOrderLocSync = now;
      FirebaseFirestore.instance
          .collection('orders')
          .doc(widget.orderId)
          .set({
            'driverLat': _driverLatLng.latitude,
            'driverLng': _driverLatLng.longitude,
            'driverHeading': _driverHeading,
            'driverLocUpdatedAt': now.toIso8601String(),
          }, SetOptions(merge: true))
          .catchError((_) {});
    }

    if (!force && now.difference(_lastFirestoreSync).inSeconds < 10) return;
    _lastFirestoreSync = now;

    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return;
    MapRouteService.syncDriverLocation(
      driverId: uid,
      position: _driverLatLng,
      heading: _driverHeading,
      activeOrderId: widget.orderId,
    );
  }

  void _toggleSimulation() {
    if (_isSimulating) {
      _simulationTimer?.cancel();
      setState(() => _isSimulating = false);
      return;
    }

    if (_isArrived) {
      AppPopupDialog.showInfo(
        context,
        title: 'Lanjut ke Tahap Antar',
        message: _isTitip
            ? 'Tekan tombol "Mulai Antar Barang" terlebih dahulu untuk memulai simulasi pengantaran.'
            : 'Tekan tombol "Mulai Antar ke Tujuan" terlebih dahulu untuk lanjut mengantar.',
        icon: Icons.directions_bike_rounded,
      );
      return;
    }

    final basePoints = _isOnTrip ? _tripRoutePoints : _pickupRoutePoints;
    if (_simulationPath.length < 2 && basePoints.length >= 2) {
      _simulationPath = MapRouteService.densifyRoutePoints(basePoints);
      _simulationIndex = 0;
    }

    if (_simulationPath.length < 2) {
      AppPopupDialog.showWarning(
        context,
        title: 'Rute Belum Siap',
        message: 'Rute perjalanan masih dimuat. Tunggu sejenak lalu coba lagi.',
      );
      return;
    }

    if (_isCompleted) return;

    final alreadyAtStageTarget = (!_isOnTrip && _arrivedPickupLocked) ||
        (_isOnTrip && _arrivedDropoffLocked) ||
        _simulationIndex >= _simulationPath.length - 1;
    if (alreadyAtStageTarget) {
      AppPopupDialog.showInfo(
        context,
        title: _isOnTrip
            ? 'Sudah Tiba di Tujuan'
            : (_isTitip
                ? 'Sudah Tiba di Lokasi Pengambilan'
                : 'Sudah Tiba di Titik Jemput'),
        message: _isOnTrip
            ? 'Motor sudah berada di lokasi tujuan. Tekan tombol Selesai di bawah.'
            : 'Motor sudah tiba di titik jemput dan tidak akan mengulang dari lokasi awal. Ubah status ke Sudah Tiba.',
        icon: Icons.location_on_rounded,
      );
      return;
    }

    // Matikan listener GPS perangkat selama/setelah simulasi agar posisi tidak ditarik balik ke lokasi realtime
    _gpsSub?.cancel();
    _gpsSub = null;
    setState(() {
      _isSimulating = true;
      _simulationModeActive = true;
    });

    _simulationTimer?.cancel();
    _simulationTimer = Timer.periodic(const Duration(milliseconds: 450), (_) {
      if (!mounted) return;
      if (_simulationIndex >= _simulationPath.length - 1) {
        _simulationTimer?.cancel();
        setState(() {
          _isSimulating = false;
          if (_isOnTrip) {
            _arrivedDropoffLocked = true;
          } else {
            _arrivedPickupLocked = true;
          }
          _driverLatLng = _activeTarget;
          _distanceKm = 0.0;
          _etaMinutes = 0;
        });
        _syncDriverLocationThrottled(force: true, isSim: true);
        AppPopupDialog.showStatusUpdate(
          context,
          badgeText: _isOnTrip ? 'TIBA DI TUJUAN' : 'TIBA DI LOKASI',
          title: _isOnTrip
              ? 'Sudah Tiba di Lokasi Tujuan'
              : (_isTitip
                  ? 'Sudah Tiba di Lokasi Pengambilan'
                  : 'Sudah Tiba di Titik Jemput'),
          message: _isOnTrip
              ? 'Tekan tombol Selesai di bawah untuk menyelesaikan pesanan dan mencatat pendapatan.'
              : (_isTitip
                  ? 'Ambil barang titipan lalu perbarui status ke Sudah Tiba.'
                  : 'Perbarui status ke Sudah Tiba agar penumpang mendapat notifikasi.'),
          icon: Icons.location_on_rounded,
        );
        return;
      }

      final current = _simulationPath[_simulationIndex];
      final next = _simulationPath[_simulationIndex + 1];
      final bearing = MapRouteService.calculateBearingDegrees(current, next);
      final remainingMeters = MapRouteService.distanceInMeters(
        next,
        _activeTarget,
      );
      final remainingKm = math.max(0.0, remainingMeters / 1000.0);
      final remainingEta = remainingKm <= 0.05
          ? 0
          : math.max(1, ((remainingKm / 24.0) * 60.0).ceil());

      setState(() {
        _simulationIndex++;
        _driverLatLng = next;
        _driverHeading = bearing;
        _distanceKm = remainingKm;
        _etaMinutes = remainingEta;
      });

      if (_isMapReady) {
        try {
          final targetZoom = math.max(_mapController.camera.zoom, 15.2);
          _mapController.move(next, targetZoom);
        } catch (_) {}
      }
      _syncDriverLocationThrottled(isSim: true);
    });
  }

  void _fitRouteBounds() {
    if (!_isMapReady) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_isMapReady) return;
      try {
        final routePts = _isOnTrip ? _tripRoutePoints : _pickupRoutePoints;
        final allPoints = <LatLng>[
          _driverLatLng,
          _pickupLatLng,
          if (_isOnTrip || _isArrived) _dropoffLatLng,
          ...routePts,
        ];
        if (allPoints.length < 2) {
          _mapController.move(_driverLatLng, 15.2);
          return;
        }
        final bounds = LatLngBounds.fromPoints(allPoints);
        _mapController.fitCamera(
          CameraFit.bounds(
            bounds: bounds,
            padding: const EdgeInsets.fromLTRB(48, 100, 64, 300),
            maxZoom: 16.5,
          ),
        );
      } catch (_) {}
    });
  }

  void _cycleMapStyle() {
    const styles = GasMapStyle.values;
    final nextIdx = (styles.indexOf(_mapStyle) + 1) % styles.length;
    setState(() => _mapStyle = styles[nextIdx]);
  }

  Future<void> _openGoogleMaps() async {
    final launched = await MapRouteService.openGoogleMapsNavigation(
      origin: _driverLatLng,
      destination: _activeTarget,
    );
    if (!mounted || launched) return;
    await AppPopupDialog.showWarning(
      context,
      title: 'Google Maps Tidak Tersedia',
      message: 'Aplikasi tidak dapat membuka Google Maps eksternal di perangkat ini.',
    );
  }

  Future<String> _ensureReceiptNumber() async {
    if (_receiptNumber.trim().isNotEmpty) return _receiptNumber.trim();
    final isRealOrder =
        widget.orderId.isNotEmpty && !widget.orderId.startsWith('order_live_');
    if (isRealOrder) {
      try {
        final snap = await FirebaseFirestore.instance
            .collection('orders')
            .doc(widget.orderId)
            .get();
        final existing = (snap.data()?['receiptNumber'] ?? '').toString().trim();
        if (existing.isNotEmpty) {
          _receiptNumber = existing;
          return existing;
        }
      } catch (_) {}
    }
    final generated = generateReceiptNumber();
    _receiptNumber = generated;
    if (isRealOrder) {
      FirebaseFirestore.instance
          .collection('orders')
          .doc(widget.orderId)
          .set({'receiptNumber': generated}, SetOptions(merge: true))
          .catchError((_) {});
    }
    return generated;
  }

  Future<void> _updateStatus(String targetStatus) async {
    if (_isUpdatingStatus || _completedHandled) return;
    if (targetStatus == _status) return;

    // Validasi urutan status (onPickup -> arrived -> onTrip -> completed) & radius <= 500m
    final targetPos =
        targetStatus == 'completed' ? _dropoffLatLng : _pickupLatLng;
    final distMeters = MapRouteService.distanceInMeters(
      _driverLatLng,
      targetPos,
    );
    final validationError = validateDriverStatusTransition(
      currentStatus: _status,
      targetStatus: targetStatus,
      distanceToTargetMeters: distMeters,
      maxDistanceMeters: 500.0,
    );
    if (validationError != null) {
      await AppPopupDialog.showWarning(
        context,
        title: 'Belum Bisa Mengubah Status',
        message: validationError,
      );
      return;
    }

    setState(() => _isUpdatingStatus = true);
    try {
      final uid = FirebaseAuth.instance.currentUser?.uid ?? '';
      final isRealOrder =
          widget.orderId.isNotEmpty && !widget.orderId.startsWith('order_live_');

      if (targetStatus == 'onPickup') {
        if (isRealOrder) {
          await FirebaseFirestore.instance
              .collection('orders')
              .doc(widget.orderId)
              .set({
                'status': 'onPickup',
                'updatedAt': DateTime.now().toIso8601String(),
              }, SetOptions(merge: true));
        }
        if (!mounted) return;
        setState(() => _status = 'onPickup');
        await _loadRoutes();
      } else if (targetStatus == 'arrived') {
        _simulationTimer?.cancel();
        _gpsSub?.cancel();
        _gpsSub = null;
        if (isRealOrder) {
          await _dispatch.markArrivedAtPickup(widget.orderId);
        }
        if (!mounted) return;
        setState(() {
          _isSimulating = false;
          _simulationModeActive = true;
          _arrivedPickupLocked = true;
          _status = 'arrived';
          _driverLatLng = _pickupLatLng;
          _distanceKm = 0.0;
          _etaMinutes = 0;
        });
        _syncDriverLocationThrottled(force: true);
        await AppPopupDialog.showStatusUpdate(
          context,
          badgeText: 'STATUS DIPERBARUI',
          title: _isTitip
              ? 'Sudah Tiba di Lokasi Titip'
              : 'Sudah Tiba di Titik Jemput',
          message: _isTitip
              ? 'Pemesan telah menerima pemberitahuan bahwa Anda sudah tiba untuk mengambil barang titipan.'
              : 'Penumpang telah menerima pemberitahuan bahwa Anda sudah tiba di titik penjemputan.',
          icon: Icons.where_to_vote_rounded,
          buttonText: 'Lanjutkan',
        );
      } else if (targetStatus == 'onTrip') {
        _simulationTimer?.cancel();
        if (isRealOrder) {
          await _dispatch.startRideToDestination(widget.orderId);
        }
        if (!mounted) return;
        setState(() => _status = 'onTrip');
        await _prepareTripRouteAndBounds();
        if (!mounted) return;
        await AppPopupDialog.showStatusUpdate(
          context,
          badgeText: 'STATUS DIPERBARUI',
          title: _isTitip
              ? 'Mengantar Barang Titipan'
              : 'Sedang Mengantar ke Tujuan',
          message: _isTitip
              ? 'Rute menuju ${widget.dropoffAddress} aktif. Antarkan barang titipan dengan aman hingga tujuan.'
              : 'Rute menuju ${widget.dropoffAddress} aktif. Penumpang dapat memantau perjalanan secara langsung.',
          icon: _isTitip
              ? Icons.shopping_bag_rounded
              : Icons.two_wheeler_rounded,
          buttonText: 'Mulai Navigasi',
        );
      } else if (targetStatus == 'completed') {
        _simulationTimer?.cancel();
        DriverSettlement settlement;
        if (isRealOrder && uid.isNotEmpty) {
          settlement = await _dispatch.completeRideOrder(
            orderId: widget.orderId,
            driverId: uid,
          );
        } else {
          settlement = WalletService.calculateDriverSettlement(
            fareAmount: widget.fareAmount,
            driverRole: 'driver_umum',
            paymentMethod: widget.paymentMethod,
          );
        }
        if (!mounted) return;
        _completedHandled = true;
        setState(() {
          _isSimulating = false;
          _status = 'completed';
          _driverLatLng = _dropoffLatLng;
          _distanceKm = 0.0;
          _etaMinutes = 0;
        });
        await _showTripCompletedDialog(settlement);
      }
    } catch (e) {
      if (!mounted) return;
      await AppPopupDialog.showError(
        context,
        title: 'Gagal Memperbarui Status',
        message: 'Status pesanan tidak dapat diperbarui saat ini: $e',
      );
    } finally {
      if (mounted) setState(() => _isUpdatingStatus = false);
    }
  }

  bool _navigatingOut = false;

  /// Kembali ke Beranda Driver secara pasti (baik saat tekan tombol kembali,
  /// tombol "Kembali ke Beranda", maupun setelah dialog pesanan selesai).
  /// Menggunakan `popUntil(isFirst)` agar dialog + layar navigasi tertutup
  /// bersamaan secara atomik, dan otomatis fallback ke HomeScreen driver bila
  /// tumpukan route kosong (`!canPop`).
  Future<void> _exitNavigationScreen() async {
    if (_navigatingOut || !mounted) return;
    _navigatingOut = true;
    _orderSub?.cancel();
    _simulationTimer?.cancel();
    _gpsSub?.cancel();

    try {
      final nav = Navigator.of(context, rootNavigator: true);
      final isThisRouteFirst = ModalRoute.of(context)?.isFirst ?? false;
      if (!isThisRouteFirst && nav.canPop()) {
        nav.popUntil((route) => route.isFirst);
        return;
      }

      // Fallback darurat bila layar ini menjadi root route: langsung arahkan ke Beranda Driver.
      String resolvedRole = (widget.driverRole ?? '').trim();
      if (resolvedRole.isEmpty) {
        final uid = FirebaseAuth.instance.currentUser?.uid;
        if (uid != null) {
          try {
            final snap = await FirebaseFirestore.instance
                .collection('users')
                .doc(uid)
                .get()
                .timeout(const Duration(seconds: 3));
            resolvedRole = (snap.data()?['role'] ?? '').toString().trim();
          } catch (_) {}
        }
      }
      if (!mounted) return;
      final Widget targetHome = resolvedRole == 'driver_kampus'
          ? const DriverHomeScreen()
          : const DriverUmumHomeScreen();
      Navigator.of(context, rootNavigator: true).pushAndRemoveUntil(
        MaterialPageRoute(builder: (_) => targetHome),
        (_) => false,
      );
    } finally {
      if (mounted) _navigatingOut = false;
    }
  }

  Future<void> _showTripCompletedDialog(DriverSettlement settlement) async {
    final receiptNo = await _ensureReceiptNumber();
    if (!mounted) return;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? const Color(0xFF1A2210) : Colors.white;
    final tp = isDark ? Colors.white : const Color(0xFF0F172A);
    final ts = isDark ? Colors.white70 : const Color(0xFF64748B);
    int selectedPassengerStars = 0;
    bool isSavingRating = false;
    bool exitedFromButton = false;

    final effectiveBase =
        _baseFareAmount > settlement.fareAmount ? _baseFareAmount : settlement.fareAmount;
    final hasDiscountBreakdown =
        (_isOneWayOrder && _oneWayDiscountAmount > 0) || _voucherDiscount > 0;
    final receiptText = StringBuffer()
      ..writeln('GasKampus • Resi Perjalanan')
      ..writeln('No. Resi: $receiptNo')
      ..writeln('Penumpang: ${widget.passengerName}')
      ..writeln('Jemput: ${widget.pickupAddress}')
      ..writeln('Tujuan: ${widget.dropoffAddress}');
    if (hasDiscountBreakdown) {
      receiptText.writeln(
        'Harga Asli: Rp ${WalletService.formatRupiah(effectiveBase)}',
      );
      if (_isOneWayOrder && _oneWayDiscountAmount > 0) {
        receiptText.writeln(
          'Potongan One-Way ($_oneWayDiscountPercent%): -Rp ${WalletService.formatRupiah(_oneWayDiscountAmount)}',
        );
      }
      if (_voucherDiscount > 0) {
        final vLabel = _voucherTitle != null ? ' ($_voucherTitle)' : '';
        receiptText.writeln(
          'Potongan Voucher$vLabel: -Rp ${WalletService.formatRupiah(_voucherDiscount)}',
        );
      }
    }
    receiptText
      ..writeln('Harga Akhir: Rp ${WalletService.formatRupiah(settlement.fareAmount)}')
      ..writeln('Metode: ${widget.paymentMethod}');

    await showDialog<void>(
      context: context,
      barrierDismissible: true,
      builder: (ctx) => StatefulBuilder(
        builder: (dlgCtx, setDlg) => Dialog(
          backgroundColor: bg,
          insetPadding: const EdgeInsets.symmetric(
            horizontal: 22,
            vertical: 24,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(24),
          ),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(22, 22, 22, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: const Color(0xFF16A34A).withValues(alpha: 0.14),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.check_circle_rounded,
                    color: Color(0xFF16A34A),
                    size: 44,
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  _isTitip ? 'Pesanan GasTitip Selesai!' : 'Perjalanan Selesai!',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: tp,
                    fontSize: 19,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  _isTitip
                      ? 'Barang titipan untuk ${widget.passengerName} telah tiba di ${widget.dropoffAddress}'
                      : '${widget.passengerName} telah diantar ke ${widget.dropoffAddress}',
                  textAlign: TextAlign.center,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: ts, fontSize: 12.5, height: 1.4),
                ),
                const SizedBox(height: 12),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: kPrimary.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: kPrimaryDeep.withValues(alpha: 0.35),
                    ),
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.receipt_long_rounded,
                        size: 16,
                        color: kPrimaryDeep,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Resi: $receiptNo',
                          style: TextStyle(
                            color: tp,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.4,
                          ),
                        ),
                      ),
                      TextButton.icon(
                        style: TextButton.styleFrom(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          minimumSize: Size.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        onPressed: () async {
                          await Clipboard.setData(
                            ClipboardData(text: receiptText.toString().trim()),
                          );
                          if (!mounted) return;
                          await AppPopupDialog.showSuccess(
                            context,
                            title: 'Resi Disalin',
                            message:
                                'Nomor resi $receiptNo telah disalin ke clipboard.',
                          );
                        },
                        icon: const Icon(
                          Icons.copy_rounded,
                          size: 14,
                          color: kPrimaryDeep,
                        ),
                        label: const Text(
                          'Salin Resi',
                          style: TextStyle(
                            color: kPrimaryDeep,
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                if (hasDiscountBreakdown) ...[
                  OneWayFareBreakdownCard(
                    baseFare: effectiveBase,
                    finalFare: settlement.fareAmount,
                    pricePerKm: _pricePerKm > 0
                        ? _pricePerKm
                        : FarePricingService.effectiveOneKmPrice,
                    distanceKm: _orderDistanceKm > 0
                        ? _orderDistanceKm
                        : _distanceKm,
                    discountPercent: _oneWayDiscountPercent,
                    isOneWay: _isOneWayOrder,
                    oneWayDiscountAmount: _oneWayDiscountAmount,
                    voucherDiscount: _voucherDiscount,
                    voucherTitle: _voucherTitle,
                    badgeSubtitle: _isOneWayOrder ? 'One-Way' : null,
                  ),
                  const SizedBox(height: 12),
                ],
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: isDark
                        ? const Color(0xFF232C16)
                        : const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Column(
                    children: [
                      Text(
                        settlement.isCash
                            ? (_isTitip
                                ? 'TERIMA TUNAI DARI PEMESAN'
                                : 'TERIMA TUNAI DARI PENUMPANG')
                            : 'PENDAPATAN BERSIH MASUK GASPAY',
                        style: TextStyle(
                          color: ts,
                          fontSize: 10.5,
                          fontWeight: FontWeight.bold,
                          letterSpacing: 0.5,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        settlement.isCash
                            ? 'Rp ${WalletService.formatRupiah(settlement.fareAmount)}'
                            : '+Rp ${WalletService.formatRupiah(settlement.netEarnings)}',
                        style: const TextStyle(
                          color: Color(0xFF16A34A),
                          fontSize: 22,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        settlement.isCash
                            ? 'Komisi platform Rp ${WalletService.formatRupiah(settlement.commission)} dipotong dari saldo GasPay'
                            : 'Metode ${widget.paymentMethod} · Komisi Rp ${WalletService.formatRupiah(settlement.commission)}',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: ts, fontSize: 11.5),
                      ),
                    ],
                  ),
                ),
                if ((widget.passengerId ?? '').trim().isNotEmpty) ...[
                  const SizedBox(height: 14),
                  Text(
                    _isTitip
                        ? 'Beri Rating Pemesan (Opsional)'
                        : 'Beri Rating Penumpang (Opsional)',
                    style: TextStyle(
                      color: ts,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: List.generate(5, (i) {
                      final star = i + 1;
                      final active = star <= selectedPassengerStars;
                      return IconButton(
                        padding: const EdgeInsets.symmetric(horizontal: 2),
                        constraints: const BoxConstraints(),
                        icon: Icon(
                          active
                              ? Icons.star_rounded
                              : Icons.star_outline_rounded,
                          color: active ? Colors.amber : ts,
                          size: 30,
                        ),
                        onPressed: isSavingRating
                            ? null
                            : () => setDlg(() => selectedPassengerStars = star),
                      );
                    }),
                  ),
                ],
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  height: 48,
                  child: ElevatedButton(
                    onPressed: isSavingRating
                        ? null
                        : () async {
                            setDlg(() => isSavingRating = true);
                            final pId = (widget.passengerId ?? '').trim();
                            if (selectedPassengerStars > 0 && pId.isNotEmpty) {
                              try {
                                await RatingService()
                                    .rateUser(
                                      targetUid: pId,
                                      score: selectedPassengerStars.toDouble(),
                                      orderId: widget.orderId,
                                      raterRole: 'driver',
                                    )
                                    .timeout(const Duration(seconds: 3));
                              } catch (_) {}
                            }
                            exitedFromButton = true;
                            await _exitNavigationScreen();
                          },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: kPrimary,
                      foregroundColor: const Color(0xFF0A0F02),
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(99),
                      ),
                    ),
                    child: isSavingRating
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(
                              strokeWidth: 2.2,
                              color: Color(0xFF0A0F02),
                            ),
                          )
                        : const Text(
                            'Selesai & Kembali ke Beranda',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 14,
                            ),
                          ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    if (!exitedFromButton && mounted) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _exitNavigationScreen();
      });
    }
  }

  String get _topPillLabel {
    switch (_status) {
      case 'arrived':
        return _isTitip ? 'Tiba di Lokasi Titip' : 'Sudah Tiba di Titik Jemput';
      case 'onTrip':
        return _isTitip
            ? 'Antar Titipan · ${_distanceKm.toStringAsFixed(1)} km'
            : 'Mengantar · ${_distanceKm.toStringAsFixed(1)} km';
      case 'completed':
        return _isTitip ? 'GasTitip Selesai' : 'Perjalanan Selesai';
      default:
        return _isTitip
            ? 'Ambil Titipan · ${_distanceKm.toStringAsFixed(1)} km'
            : 'Menjemput · ${_distanceKm.toStringAsFixed(1)} km';
    }
  }

  String get _statusHeadline {
    switch (_status) {
      case 'arrived':
        return _isTitip
            ? 'Sudah Tiba di Lokasi Titip'
            : 'Sudah Tiba di Titik Jemput';
      case 'onTrip':
        return _isTitip
            ? 'Sedang Mengantar Barang Titipan'
            : 'Sedang Mengantar ke Tujuan';
      case 'completed':
        return _isTitip ? 'Pesanan GasTitip Selesai' : 'Perjalanan Selesai';
      default:
        return _isTitip ? 'Menuju Lokasi Ambil Barang' : 'Menuju Lokasi Jemput';
    }
  }

  String get _primaryActionLabel {
    switch (_status) {
      case 'arrived':
        return _isTitip ? 'Mulai Antar Barang' : 'Mulai Antar ke Tujuan';
      case 'onTrip':
        return _isTitip
            ? 'Selesai · Barang Diterima Tujuan'
            : 'Selesai · Sudah Sampai Tujuan';
      case 'completed':
        return 'Kembali ke Beranda';
      default:
        return _isTitip
            ? 'Saya Sudah Tiba di Lokasi Ambil'
            : 'Saya Sudah Sampai di Titik Jemput';
    }
  }

  String get _nextPrimaryStatus {
    switch (_status) {
      case 'arrived':
        return 'onTrip';
      case 'onTrip':
        return 'completed';
      default:
        return 'arrived';
    }
  }

  List<LatLng> get _activePolyline {
    if (_isSimulating && _simulationPath.length >= 2 && _simulationIndex > 0) {
      return _simulationPath.sublist(
        math.min(_simulationIndex, _simulationPath.length - 1),
      );
    }
    if (_isOnTrip || _isArrived) {
      return _tripRoutePoints.length >= 2
          ? _tripRoutePoints
          : [_pickupLatLng, _dropoffLatLng];
    }
    return _pickupRoutePoints.length >= 2
        ? _pickupRoutePoints
        : [_driverLatLng, _pickupLatLng];
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark ? const Color(0xFF181E10) : Colors.white;
    final tp = isDark ? Colors.white : const Color(0xFF0F172A);
    final ts = isDark ? Colors.white70 : const Color(0xFF64748B);

    SystemChrome.setSystemUIOverlayStyle(
      _mapStyle == GasMapStyle.street
          ? SystemUiOverlayStyle.dark
          : SystemUiOverlayStyle.light,
    );

    final activeLine = _activePolyline;

    return Scaffold(
      backgroundColor: isDark ? kCampusDark : const Color(0xFFF7F8F5),
      body: SizedBox.expand(
        child: Stack(
          fit: StackFit.expand,
          children: [
            // 1. ATAS / FULL: Peta Navigasi Live (sama persis seperti Mahasiswa)
            Positioned.fill(
              child: GasKampusLiveMap(
                mapController: _mapController,
                mapStyle: _mapStyle,
                initialCenter: _isOnTrip ? _dropoffLatLng : _pickupLatLng,
                initialZoom: 15.0,
                onMapReady: () {
                  _isMapReady = true;
                  _fitRouteBounds();
                },
                polylines: [
                  if (!_isOnTrip && _tripRoutePoints.length >= 2)
                    Polyline(
                      points: _tripRoutePoints,
                      color: Colors.blueGrey.withValues(alpha: 0.45),
                      strokeWidth: 4.0,
                    ),
                  if (activeLine.length >= 2)
                    Polyline(
                      points: activeLine,
                      color: kPrimary,
                      strokeWidth: 6.0,
                      borderStrokeWidth: 2.0,
                      borderColor: kCampusDark,
                    ),
                ],
                markers: [
                  MapRouteService.buildPlacePinMarker(
                    point: _pickupLatLng,
                    label: 'Jemput',
                    color: const Color(0xFF16A34A),
                    icon: Icons.person_pin_circle_rounded,
                  ),
                  MapRouteService.buildPlacePinMarker(
                    point: _dropoffLatLng,
                    label: 'Tujuan',
                    color: Colors.redAccent,
                    icon: Icons.flag_rounded,
                  ),
                  MapRouteService.buildDriverMotorMarker(
                    point: _driverLatLng,
                    headingDegrees: _driverHeading,
                    pulseAnimation: _pulseAnimation,
                  ),
                ],
              ),
            ),

            // 2. Top Bar (Tombol Kembali + Pill Status + Tombol Google Maps)
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: SafeArea(
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 10,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          _buildTopNavButton(
                            icon: Icons.arrow_back_rounded,
                            isDark: isDark,
                            onTap: _exitNavigationScreen,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Center(
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 8,
                                ),
                                decoration: BoxDecoration(
                                  color: cardBg.withValues(alpha: 0.96),
                                  borderRadius: BorderRadius.circular(99),
                                  boxShadow: const [
                                    BoxShadow(
                                      color: Colors.black26,
                                      blurRadius: 8,
                                      offset: Offset(0, 2),
                                    ),
                                  ],
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      _isArrived || _isCompleted
                                          ? Icons.check_circle_rounded
                                          : Icons.navigation_rounded,
                                      color: _isArrived || _isCompleted
                                          ? const Color(0xFF16A34A)
                                          : kPrimaryDeep,
                                      size: 16,
                                    ),
                                    const SizedBox(width: 6),
                                    Flexible(
                                      child: Text(
                                        _topPillLabel,
                                        style: TextStyle(
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.bold,
                                          color: tp,
                                        ),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          _buildTopNavButton(
                            icon: Icons.directions_rounded,
                            isDark: isDark,
                            onTap: _openGoogleMaps,
                          ),
                        ],
                      ),
                      if (_isLoadingRoute)
                        Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(4),
                            child: const LinearProgressIndicator(
                              minHeight: 3,
                              color: kPrimary,
                              backgroundColor: Colors.black26,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),

            // 3. BAWAH: Kontrol Peta + Kartu Status & Kontrol Simpel
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(right: 16, bottom: 10),
                    child: GasKampusMapControls(
                      currentStyle: _mapStyle,
                      isSimulating: _isSimulating,
                      onToggleSimulation: _toggleSimulation,
                      onCycleStyle: _cycleMapStyle,
                      onFitRoute: _fitRouteBounds,
                      onZoomIn: () {
                        if (!_isMapReady) return;
                        try {
                          _mapController.move(
                            _mapController.camera.center,
                            math.min(19.0, _mapController.camera.zoom + 1.0),
                          );
                        } catch (_) {}
                      },
                      onZoomOut: () {
                        if (!_isMapReady) return;
                        try {
                          _mapController.move(
                            _mapController.camera.center,
                            math.max(11.0, _mapController.camera.zoom - 1.0),
                          );
                        } catch (_) {}
                      },
                    ),
                  ),
                  _buildBottomStatusSheet(
                    isDark: isDark,
                    cardBg: cardBg,
                    tp: tp,
                    ts: ts,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBottomStatusSheet({
    required bool isDark,
    required Color cardBg,
    required Color tp,
    required Color ts,
  }) {
    final stepIndex = switch (_status) {
      'onPickup' => 0,
      'arrived' => 1,
      'onTrip' => 2,
      'completed' => 3,
      _ => 0,
    };

    return Container(
      padding: EdgeInsets.fromLTRB(
        20,
        12,
        20,
        MediaQuery.of(context).padding.bottom + 20,
      ),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.14),
            blurRadius: 24,
            offset: const Offset(0, -6),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Center(
            child: Container(
              width: 44,
              height: 5,
              decoration: BoxDecoration(
                color: isDark ? Colors.white24 : Colors.black12,
                borderRadius: BorderRadius.circular(99),
              ),
            ),
          ),
          const SizedBox(height: 14),

          // Status Header + ETA chip (persis gaya kartu Mahasiswa)
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _statusHeadline,
                      style: TextStyle(
                        color: tp,
                        fontSize: 16.5,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      (_isOnTrip || _isCompleted)
                          ? 'Tujuan: ${widget.dropoffAddress}'
                          : (_isTitip
                              ? 'Ambil: ${widget.pickupAddress}'
                              : 'Jemput: ${widget.pickupAddress}'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: ts,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: kPrimary.withValues(alpha: 0.22),
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Text(
                  _isArrived || _etaMinutes == 0
                      ? 'Tiba'
                      : '$_etaMinutes Menit',
                  style: TextStyle(
                    color: tp,
                    fontSize: 12.5,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),

          const SizedBox(height: 12),

          // Stepper Status yang bisa langsung diklik Driver
          Row(
            children: [
              _buildStatusChip(
                label: '1. Jemput',
                statusKey: 'onPickup',
                index: 0,
                currentIndex: stepIndex,
                isDark: isDark,
                tp: tp,
                ts: ts,
              ),
              const SizedBox(width: 6),
              _buildStatusChip(
                label: '2. Tiba',
                statusKey: 'arrived',
                index: 1,
                currentIndex: stepIndex,
                isDark: isDark,
                tp: tp,
                ts: ts,
              ),
              const SizedBox(width: 6),
              _buildStatusChip(
                label: '3. Antar',
                statusKey: 'onTrip',
                index: 2,
                currentIndex: stepIndex,
                isDark: isDark,
                tp: tp,
                ts: ts,
              ),
              const SizedBox(width: 6),
              _buildStatusChip(
                label: '4. Selesai',
                statusKey: 'completed',
                index: 3,
                currentIndex: stepIndex,
                isDark: isDark,
                tp: tp,
                ts: ts,
              ),
            ],
          ),

          const SizedBox(height: 12),

          // Kartu Ringkas Penumpang & Rute (simpel seperti Mahasiswa)
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: isDark
                  ? const Color(0xFF232A18)
                  : const Color(0xFFF8FAFC),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: kPrimary.withValues(alpha: 0.22),
                  ),
                  child: const Icon(
                    Icons.person_rounded,
                    color: Color(0xFF0F172A),
                    size: 24,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.passengerName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: tp,
                          fontSize: 14.5,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${widget.paymentMethod} · Rp ${WalletService.formatRupiah(_liveFareAmount)}',
                        style: TextStyle(
                          color: (_isOneWayOrder || _voucherDiscount > 0)
                              ? const Color(0xFF16A34A)
                              : ts,
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      if (_isOneWayOrder || _voucherDiscount > 0) ...[
                        const SizedBox(height: 2),
                        Text(
                          [
                            if (_baseFareAmount > _liveFareAmount)
                              'Asli Rp ${WalletService.formatRupiah(_baseFareAmount)}',
                            if (_isOneWayOrder && _oneWayDiscountAmount > 0)
                              'One-Way -$_oneWayDiscountPercent%',
                            if (_voucherDiscount > 0)
                              'Voucher -Rp ${WalletService.formatRupiah(_voucherDiscount)}',
                          ].join(' · '),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: ts,
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                      if (_isTitip &&
                          (widget.itemsDescription ?? '').isNotEmpty) ...[
                        const SizedBox(height: 3),
                        Text(
                          'Titipan: ${widget.itemsDescription}',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Color(0xFF3B82F6),
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                InkWell(
                  onTap: _openGoogleMaps,
                  borderRadius: BorderRadius.circular(12),
                  child: Container(
                    padding: const EdgeInsets.all(9),
                    decoration: BoxDecoration(
                      color: const Color(0xFF16A34A).withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(
                      Icons.directions_rounded,
                      color: Color(0xFF16A34A),
                      size: 20,
                    ),
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 14),

          // 1 Tombol Utama Ubah Status
          SizedBox(
            width: double.infinity,
            height: 48,
            child: ElevatedButton(
              onPressed: _isUpdatingStatus
                  ? null
                  : () {
                      if (_isCompleted) {
                        _exitNavigationScreen();
                      } else {
                        _updateStatus(_nextPrimaryStatus);
                      }
                    },
              style: ElevatedButton.styleFrom(
                backgroundColor: _isOnTrip
                    ? const Color(0xFF16A34A)
                    : kPrimary,
                foregroundColor: _isOnTrip
                    ? Colors.white
                    : const Color(0xFF0A0F02),
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(99),
                ),
              ),
              child: _isUpdatingStatus
                  ? SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.2,
                        color: _isOnTrip ? Colors.white : Colors.black,
                      ),
                    )
                  : Text(
                      _primaryActionLabel,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStatusChip({
    required String label,
    required String statusKey,
    required int index,
    required int currentIndex,
    required bool isDark,
    required Color tp,
    required Color ts,
  }) {
    final isActive = index == currentIndex;
    final isPassed = index < currentIndex;
    final bgColor = isActive
        ? kPrimary
        : (isPassed
            ? kPrimary.withValues(alpha: 0.22)
            : (isDark ? const Color(0xFF232A18) : const Color(0xFFF1F5F9)));
    final textColor = isActive
        ? const Color(0xFF0A0F02)
        : (isPassed ? tp : ts);

    return Expanded(
      child: InkWell(
        onTap: _isUpdatingStatus || _isCompleted
            ? null
            : () => _updateStatus(statusKey),
        borderRadius: BorderRadius.circular(10),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 4),
          decoration: BoxDecoration(
            color: bgColor,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: isActive
                  ? const Color(0xFF0A0F02).withValues(alpha: 0.25)
                  : Colors.transparent,
            ),
          ),
          alignment: Alignment.center,
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: textColor,
              fontSize: 10.5,
              fontWeight: isActive || isPassed
                  ? FontWeight.w800
                  : FontWeight.w600,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildTopNavButton({
    required IconData icon,
    required bool isDark,
    required VoidCallback onTap,
  }) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: Material(
        color: isDark ? const Color(0xFF181E10) : Colors.white,
        shape: const CircleBorder(),
        elevation: 3,
        child: InkWell(
          onTap: onTap,
          customBorder: const CircleBorder(),
          child: SizedBox(
            width: 42,
            height: 42,
            child: Icon(
              icon,
              color: isDark ? Colors.white : const Color(0xFF0F172A),
              size: 21,
            ),
          ),
        ),
      ),
    );
  }
}
