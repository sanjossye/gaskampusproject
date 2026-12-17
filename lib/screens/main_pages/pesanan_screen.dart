import 'dart:async';
import 'dart:math' as math;
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import '../../models/voucher_model.dart';
import '../../services/map_route_service.dart';
import '../../services/fare_pricing_service.dart';
import '../../services/form_draft_store.dart';
import '../../services/rating_service.dart';
import '../../services/ride_dispatch_service.dart';
import '../../services/voucher_service.dart';
import '../../services/wallet_service.dart';
import '../../services/zone_service.dart';
import '../../widgets/cancel_reason_sheet.dart';
import '../../widgets/gas_faces.dart';
import '../../widgets/insufficient_gaspay_sheet.dart';
import '../../widgets/location_map_picker_screen.dart';
import '../../widgets/one_way_fare_card.dart';
import '../payment_success_screen.dart';
import 'service_order_screen.dart';
import 'food_order_tracking_screen.dart';
import 'topup_modal.dart';

const Color kPrimary = Color(0xFFC0F637);
const Color kSecondaryGreen = Color(0xFF68cd5c);
const Color kBgDark = Color(0xFF1D2210);
const Color kBgLight = Color(0xFFF7F8F5);

TextStyle _body(Color c, double sz, FontWeight w, {double? ls, double? h}) =>
    TextStyle(
      color: c,
      fontSize: sz,
      fontWeight: w,
      letterSpacing: ls,
      height: h,
    );

class OrderItem {
  final String driverName;
  final String driverPhoto;
  final String serviceType;
  final String dateLabel;
  final String from;
  final String to;
  final String price;
  final String status;
  final DateTime createdAt;

  const OrderItem({
    required this.driverName,
    required this.driverPhoto,
    required this.serviceType,
    required this.dateLabel,
    required this.from,
    required this.to,
    required this.price,
    required this.status,
    required this.createdAt,
  });
}

// Tanpa riwayat pesanan dummy — seluruh riwayat dibaca real-time dari Firestore.
final List<OrderItem> _allOrders = [];

class PesananScreen extends StatefulWidget {
  /// Naikkan nilainya dari parent untuk langsung membuka Riwayat Pesanan.
  final int openHistorySignal;

  /// Naikkan nilainya dari parent untuk membuka Halaman Pesanan (Antar).
  final int openOrderSignal;
  final String? initialDestination;
  final VoidCallback onBackToHome;

  const PesananScreen({
    super.key,
    this.openHistorySignal = 0,
    this.openOrderSignal = 0,
    this.initialDestination,
    required this.onBackToHome,
  });

  @override
  State<PesananScreen> createState() => _PesananScreenState();
}

class _PesananScreenState extends State<PesananScreen>
    with SingleTickerProviderStateMixin {
  int _mainStep = 0;
  late TabController _tabController;

  String _activeOrderId = '';
  String _activePickupAddress = 'Lokasi Saya Saat Ini';
  String _activeDestinationAddress = 'Gedung Biro Rektor USU';
  String _activeServiceLabel = 'GasRide';
  String _activeFareLabel = 'Rp 5.000';
  int _activeFareAmount = 5000;
  String _activePaymentMethod = 'GasPay';
  LatLng? _activePickupLatLng;
  LatLng? _activeDestinationLatLng;

  @override
  void initState() {
    super.initState();
    FarePricingService.init();
    _tabController = TabController(length: 3, vsync: this);
    if (widget.initialDestination != null &&
        widget.initialDestination!.trim().isNotEmpty) {
      _activeDestinationAddress = widget.initialDestination!.trim();
    }
    if (widget.openHistorySignal > 0 &&
        widget.openHistorySignal > widget.openOrderSignal) {
      _mainStep = 2;
    } else {
      _mainStep = 0;
    }
  }

  @override
  void didUpdateWidget(covariant PesananScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialDestination != oldWidget.initialDestination &&
        widget.initialDestination != null &&
        widget.initialDestination!.trim().isNotEmpty) {
      _activeDestinationAddress = widget.initialDestination!.trim();
    }
    if (widget.openOrderSignal != oldWidget.openOrderSignal) {
      setState(() => _mainStep = 0);
    } else if (widget.openHistorySignal != oldWidget.openHistorySignal) {
      setState(() => _mainStep = 2);
    }
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    switch (_mainStep) {
      case 0:
        return _FindDriverScreen(
          initialDestination: widget.initialDestination,
          onFindDriver: (
            orderId,
            pickup,
            dest,
            svc,
            fare,
            fareAmount,
            paymentMethod,
            pickupPos,
            destPos,
          ) {
            setState(() {
              _activeOrderId = orderId;
              _activePickupAddress = pickup;
              _activeDestinationAddress = dest;
              _activeServiceLabel = svc;
              _activeFareLabel = fare;
              _activeFareAmount = fareAmount;
              _activePaymentMethod = paymentMethod;
              _activePickupLatLng = pickupPos;
              _activeDestinationLatLng = destPos;
              _mainStep = 1;
            });
          },
          onShowHistory: () => setState(() => _mainStep = 2),
        );
      case 1:
        return _ActiveOrderScreen(
          orderId: _activeOrderId,
          pickupAddress: _activePickupAddress,
          destinationAddress: _activeDestinationAddress,
          serviceLabel: _activeServiceLabel,
          fareLabel: _activeFareLabel,
          fareAmount: _activeFareAmount,
          paymentMethod: _activePaymentMethod,
          initialPickupLatLng: _activePickupLatLng,
          initialDropoffLatLng: _activeDestinationLatLng,
          onBack: () => setState(() => _mainStep = 0),
          onShowHistory: () => setState(() => _mainStep = 2),
        );
      case 2:
        return _RiwayatScreen(
          tabController: _tabController,
          onBack: () => setState(() => _mainStep = 0),
          onOpenActiveRide: (order) {
            setState(() {
              _activeOrderId = order.id;
              _activePickupAddress = order.originAddress;
              _activeDestinationAddress = order.destinationAddress;
              _activeServiceLabel =
                  order.items.contains('GasCar') ? 'GasCar' : 'GasRide';
              _activeFareLabel = order.priceLabel;
              _activeFareAmount = order.fareAmount;
              _activePaymentMethod = order.paymentMethod;
              _activePickupLatLng =
                  (order.pickupLat != null && order.pickupLng != null)
                      ? LatLng(order.pickupLat!, order.pickupLng!)
                      : null;
              _activeDestinationLatLng =
                  (order.destLat != null && order.destLng != null)
                      ? LatLng(order.destLat!, order.destLng!)
                      : null;
              _mainStep = 1;
            });
          },
        );
      default:
        return const SizedBox.shrink();
    }
  }
}

class _FindDriverScreen extends StatefulWidget {
  final String? initialDestination;
  final void Function(
    String orderId,
    String pickup,
    String destination,
    String serviceLabel,
    String fareLabel,
    int fareAmount,
    String paymentMethod,
    LatLng pickupPos,
    LatLng destPos,
  ) onFindDriver;
  final VoidCallback onShowHistory;

  const _FindDriverScreen({
    this.initialDestination,
    required this.onFindDriver,
    required this.onShowHistory,
  });

  @override
  State<_FindDriverScreen> createState() => _FindDriverScreenState();
}

class _FindDriverScreenState extends State<_FindDriverScreen> {
  int _selectedService = 0;
  int _selectedPayment = 0;
  int _walletBalance = 0;
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _walletSub;
  StreamSubscription<DriverGpsResult>? _gpsLiveSub;

  // State untuk Opsi Lainnya (Catatan, Voucher, Penumpang Lain, Jadwal)
  String _driverNote = '';
  String? _selectedVoucherId;
  String? _selectedVoucherTitle;
  int _voucherDiscount = 0;
  String? _otherPassengerInfo;
  String? _scheduledTimeLabel;

  final TextEditingController _pickupController = TextEditingController(
    text: 'Mendeteksi lokasi perangkat...',
  );
  final TextEditingController _destinationController = TextEditingController();

  LatLng _devicePos = MapRouteService.lastKnownDriverGps?.position ??
      MapRouteService.defaultKampusCenter;
  LatLng _pickupPos = MapRouteService.lastKnownDriverGps?.position ??
      MapRouteService.defaultKampusCenter;
  String _detectedPickupAddress = '';
  bool _isManualPickup = false;
  LatLng? _customPickupPos;
  int _pickupSelectionEpoch = 0;
  LatLng _destPos = MapRouteService.resolveCoordinate('Gedung Biro Rektor USU');
  LatLng? _customTappedDestPos;
  String _customTappedDestAddress = '';
  double _routeDistanceKm = 1.0;
  int _routeEtaMinutes = 3;
  Timer? _routeDebounce;
  final MapController _previewMapController = MapController();
  List<LatLng> _previewRoutePoints = const [];
  bool _isPreviewMapReady = false;
  bool _submittingOrder = false;

  static const List<String> _campusQuickLocations = [
    'Biro Rektor USU (Zona A)',
    'Fakultas Teknik USU (Zona B)',
    'Fasilkom-TI USU',
    'Perpustakaan Pusat USU (Zona C)',
    'Pintu 1 USU',
    'Asrama Mahasiswa USU',
    'Kosan Sumber (Zona D)',
    'Stasiun Medan',
    'Plaza Medan Fair',
  ];

  @override
  void initState() {
    super.initState();
    FarePricingService.init();
    FarePricingService.versionNotifier.addListener(_onFareUpdated);
    _listenWalletBalance();

    // Pulihkan draft input sebelumnya agar tidak hilang saat berpindah halaman/tab
    final uid = FirebaseAuth.instance.currentUser?.uid;
    final draft = FormDraftStore.getRideDraft(uid);
    if (draft != null) {
      _selectedService = draft.selectedService;
      _selectedPayment = draft.selectedPayment;
      _driverNote = draft.driverNote;
      _selectedVoucherId = draft.selectedVoucherId;
      _selectedVoucherTitle = draft.selectedVoucherTitle;
      _voucherDiscount = draft.voucherDiscount;
      _otherPassengerInfo = draft.otherPassengerInfo;
      _scheduledTimeLabel = draft.scheduledTimeLabel;
      if (draft.isManualPickup &&
          draft.pickupPos != null &&
          draft.pickupAddress.trim().isNotEmpty) {
        _isManualPickup = true;
        _customPickupPos = draft.pickupPos;
        _pickupPos = draft.pickupPos!;
        _pickupController.text = draft.pickupAddress;
        _pickupSelectionEpoch++;
      }
      if (draft.destAddress.trim().isNotEmpty) {
        _destinationController.text = draft.destAddress;
        if (draft.destPos != null) {
          _destPos = draft.destPos!;
          _customTappedDestPos = draft.destPos;
          _customTappedDestAddress = draft.destAddress;
        }
      }
    }

    if (widget.initialDestination != null &&
        widget.initialDestination!.trim().isNotEmpty) {
      _destinationController.text = widget.initialDestination!.trim();
    }
    _destinationController.addListener(_onDestChanged);
    _pickupController.addListener(_onDestChanged);
    _detectDevicePickup(forceResetPickup: !_isManualPickup);
    _startLiveGpsListener();
    if (_isManualPickup) {
      _refreshPreviewRoute();
    }
  }

  void _saveDraft() {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    final rawPickup = _pickupController.text.trim();
    final pickupText =
        rawPickup == 'Mendeteksi lokasi perangkat...' ? '' : rawPickup;
    FormDraftStore.saveRideDraft(
      uid,
      RideOrderDraft(
        pickupAddress: pickupText,
        pickupPos: _isManualPickup ? (_customPickupPos ?? _pickupPos) : null,
        isManualPickup: _isManualPickup,
        destAddress: _destinationController.text.trim(),
        destPos: _customTappedDestPos ?? _destPos,
        selectedService: _selectedService,
        selectedPayment: _selectedPayment,
        driverNote: _driverNote,
        selectedVoucherId: _selectedVoucherId,
        selectedVoucherTitle: _selectedVoucherTitle,
        voucherDiscount: _voucherDiscount,
        otherPassengerInfo: _otherPassengerInfo,
        scheduledTimeLabel: _scheduledTimeLabel,
      ),
    );
  }

  void _onFareUpdated() {
    if (mounted) setState(() {});
  }

  void _listenWalletBalance() {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;
    _walletSub = FirebaseFirestore.instance
        .collection('wallets')
        .doc(user.uid)
        .snapshots()
        .listen((doc) {
          if (!mounted) return;
          final bal = (doc.data()?['balance'] as num?)?.toInt() ?? 0;
          setState(() => _walletBalance = bal);
        });
  }

  void _startLiveGpsListener() {
    _gpsLiveSub?.cancel();
    _gpsLiveSub = MapRouteService.watchDriverPosition().listen((liveGps) {
      if (!mounted) return;
      final isUsingCurrentGps =
          !_isManualPickup &&
          (_pickupController.text.trim().isEmpty ||
              _pickupController.text.trim() == 'Mendeteksi lokasi perangkat...' ||
              _pickupController.text.trim() == _detectedPickupAddress);
      setState(() {
        _devicePos = liveGps.position;
        if (isUsingCurrentGps) {
          _pickupPos = liveGps.position;
        }
      });
    });
  }

  @override
  void didUpdateWidget(covariant _FindDriverScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialDestination != oldWidget.initialDestination &&
        widget.initialDestination != null &&
        widget.initialDestination!.trim().isNotEmpty) {
      _destinationController.text = widget.initialDestination!.trim();
      _refreshPreviewRoute();
    }
  }

  void _onDestChanged() {
    if (!mounted) return;
    _saveDraft();
    setState(() {});
    _routeDebounce?.cancel();
    _routeDebounce = Timer(
      const Duration(milliseconds: 350),
      _refreshPreviewRoute,
    );
  }

  Future<void> _detectDevicePickup({bool forceResetPickup = false}) async {
    if (forceResetPickup) {
      _pickupSelectionEpoch++;
      _isManualPickup = false;
      _customPickupPos = null;
    }
    final epoch = _pickupSelectionEpoch;
    final gps = await MapRouteService.getCurrentDriverPosition(
      campusFallback: MapRouteService.defaultKampusCenter,
    );
    if (!mounted) return;
    final bool canApplyPickup =
        epoch == _pickupSelectionEpoch && !_isManualPickup;
    setState(() {
      _devicePos = gps.position;
      if (canApplyPickup) {
        _pickupPos = gps.position;
      }
    });

    final street = await MapRouteService.reverseGeocodePosition(gps.position);
    if (!mounted) return;
    _detectedPickupAddress = street;
    if (epoch != _pickupSelectionEpoch || _isManualPickup) return;
    if (forceResetPickup ||
        _pickupController.text == 'Mendeteksi lokasi perangkat...' ||
        _pickupController.text.trim().isEmpty) {
      _pickupController.text = street;
    }
    await _refreshPreviewRoute();
  }

  Future<void> _showOutOfRangeDialog() async {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? const Color(0xFF1A2210) : Colors.white;
    final tp = isDark ? Colors.white : const Color(0xFF0F172A);
    final ts = isDark ? Colors.white70 : const Color(0xFF64748B);
    await showDialog<void>(
      context: context,
      builder: (dlgCtx) => Dialog(
        backgroundColor: bg,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 24, 24, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 64,
                height: 64,
                decoration: BoxDecoration(
                  color: Colors.redAccent.withValues(alpha: 0.14),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.location_off_rounded,
                  color: Colors.redAccent,
                  size: 34,
                ),
              ),
              const SizedBox(height: 16),
              Text(
                'Tujuan Di Luar Jangkauan',
                textAlign: TextAlign.center,
                style: _body(tp, 18, FontWeight.bold),
              ),
              const SizedBox(height: 8),
              Text(
                'Maaf tujuan yang mau dituju diluar range jangkauan',
                textAlign: TextAlign.center,
                style: _body(ts, 13.5, FontWeight.w500, h: 1.45),
              ),
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                height: 46,
                child: ElevatedButton(
                  onPressed: () => Navigator.of(dlgCtx).pop(),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: kPrimary,
                    foregroundColor: const Color(0xFF0F172A),
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(99),
                    ),
                  ),
                  child: const Text(
                    'Mengerti',
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _openMapLocationPicker({required bool isPickup}) async {
    FocusScope.of(context).unfocus();
    final initialLatLng = isPickup ? _pickupPos : _destPos;
    final initialAddr = isPickup
        ? (_pickupController.text.trim() == 'Mendeteksi lokasi perangkat...'
              ? _detectedPickupAddress
              : _pickupController.text.trim())
        : _destinationController.text.trim();

    final result = await Navigator.push<PickedLocationResult>(
      context,
      MaterialPageRoute(
        builder: (_) => LocationMapPickerScreen(
          title: isPickup ? 'Lokasi Jemput' : 'Titik Pengantaran',
          searchHint: isPickup
              ? 'Cari lokasi jemput (mis. Kopken, Fasilkom)...'
              : 'Cari tujuan (mis. Kopken, Sun Plaza, USU)...',
          confirmLabel: isPickup ? 'Pilih Lokasi Jemput' : 'Pilih Tujuan',
          initialPosition: initialLatLng,
          initialAddress: initialAddr,
          deviceGpsPosition: _devicePos,
        ),
      ),
    );

    if (result == null || !mounted) return;

    if (!isPickup && !isWithinServiceArea(result.position)) {
      await _showOutOfRangeDialog();
      return;
    }

    _routeDebounce?.cancel();
    setState(() {
      if (isPickup) {
        _pickupSelectionEpoch++;
        final pickedAddr = result.address.trim();
        final distToDevice = MapRouteService.distanceInMeters(
          result.position,
          _devicePos,
        );
        final pickedCurrentGps =
            distToDevice <= 20 &&
            _detectedPickupAddress.isNotEmpty &&
            pickedAddr == _detectedPickupAddress.trim();
        _isManualPickup = !pickedCurrentGps;
        _customPickupPos = _isManualPickup ? result.position : null;
        _pickupPos = result.position;
        _pickupController.text = pickedAddr;
      } else {
        final pickedAddr = result.address.trim();
        _customTappedDestPos = result.position;
        _customTappedDestAddress = pickedAddr;
        _destPos = result.position;
        _destinationController.text = pickedAddr;
      }
    });
    _routeDebounce?.cancel();
    await _refreshPreviewRoute();
  }

  Future<void> _refreshPreviewRoute() async {
    final rawPickup = _pickupController.text.trim();
    LatLng pickupLatLng;
    if (_isManualPickup && _customPickupPos != null) {
      pickupLatLng = _customPickupPos!;
    } else if (!_isManualPickup &&
        (rawPickup.isEmpty ||
            rawPickup == 'Mendeteksi lokasi perangkat...' ||
            rawPickup == _detectedPickupAddress)) {
      pickupLatLng = _devicePos;
    } else {
      pickupLatLng = await MapRouteService.searchOrResolveCoordinate(
        rawPickup,
        nearPos: _devicePos,
      );
    }

    final destText = _destinationController.text.trim().isEmpty
        ? 'Gedung Biro Rektor USU'
        : _destinationController.text.trim();
    LatLng dropoffLatLng;
    if (_customTappedDestPos != null && destText == _customTappedDestAddress) {
      dropoffLatLng = _customTappedDestPos!;
    } else {
      dropoffLatLng = await MapRouteService.searchOrResolveCoordinate(
        destText,
        nearPos: pickupLatLng,
      );
    }

    final route = await MapRouteService.fetchRoadRoute(
      pickupLatLng,
      dropoffLatLng,
    );
    if (!mounted) return;
    setState(() {
      _pickupPos = pickupLatLng;
      _destPos = dropoffLatLng;
      _previewRoutePoints = route.points;
      _routeDistanceKm = route.distanceKm;
      _routeEtaMinutes = route.durationMinutes;
    });
    _fitPreviewMapBounds();
  }

  void _fitPreviewMapBounds() {
    if (!_isPreviewMapReady) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_isPreviewMapReady) return;
      try {
        final pts = <LatLng>[
          _pickupPos,
          _destPos,
          ..._previewRoutePoints,
        ];
        final bounds = LatLngBounds.fromPoints(pts);
        _previewMapController.fitCamera(
          CameraFit.bounds(
            bounds: bounds,
            padding: const EdgeInsets.all(34),
            maxZoom: 16.0,
          ),
        );
      } catch (_) {}
    });
  }

  @override
  void dispose() {
    _saveDraft();
    FarePricingService.versionNotifier.removeListener(_onFareUpdated);
    _walletSub?.cancel();
    _gpsLiveSub?.cancel();
    _routeDebounce?.cancel();
    _previewMapController.dispose();
    _destinationController.removeListener(_onDestChanged);
    _pickupController.removeListener(_onDestChanged);
    _pickupController.dispose();
    _destinationController.dispose();
    super.dispose();
  }

  Future<void> _handleFindDriver() async {
    if (_submittingOrder) return;
    if (!isWithinServiceArea(_destPos)) {
      await _showOutOfRangeDialog();
      return;
    }
    final rawPickup = _pickupController.text.trim();
    final pickup = (rawPickup.isEmpty ||
            rawPickup == 'Mendeteksi lokasi perangkat...')
        ? (_detectedPickupAddress.isNotEmpty
            ? _detectedPickupAddress
            : 'Lokasi Saya Saat Ini (${_pickupPos.latitude.toStringAsFixed(4)}, ${_pickupPos.longitude.toStringAsFixed(4)})')
        : rawPickup;
    final dest = _destinationController.text.trim().isEmpty
        ? 'Gedung Biro Rektor USU'
        : _destinationController.text.trim();
    final svcLabel = _services[_selectedService]['label'] as String;

    // Hitung tarif normal awal (evaluasi One-Way dilakukan tepat saat driver menerima pesanan)
    final int baseFare = _selectedService == 1
        ? FarePricingService.calculateCarFare(_routeDistanceKm)
        : FarePricingService.calculateMotorFare(_routeDistanceKm);
    final int dynamicFare = math.max(1000, baseFare - _voucherDiscount);
    final String fareStr = FarePricingService.formatRupiah(dynamicFare);

    // Validasi saldo jika memilih pembayaran GasPay
    if (_selectedPayment == 0 && _walletBalance < dynamicFare) {
      await showInsufficientGasPaySheet(
        context: context,
        currentBalance: _walletBalance,
        requiredAmount: dynamicFare,
        onTopUp: () => showTopUpModal(context),
        onSwitchToCash: () => setState(() => _selectedPayment = 2),
      );
      return;
    }

    setState(() => _submittingOrder = true);

    final now = DateTime.now();
    String docId = 'ride_${now.millisecondsSinceEpoch}';
    final paymentCode = _selectedPayment == 0
        ? 'GasPay'
        : (_selectedPayment == 1 ? 'QRIS' : 'Tunai');

    final List<String> noteParts = [];
    if (_driverNote.trim().isNotEmpty) {
      noteParts.add('Catatan: ${_driverNote.trim()}');
    }
    if (_selectedVoucherTitle != null) {
      noteParts.add('Voucher: $_selectedVoucherTitle (-Rp ${WalletService.formatRupiah(_voucherDiscount)})');
    }
    if (_otherPassengerInfo != null && _otherPassengerInfo!.trim().isNotEmpty) {
      noteParts.add('Penumpang: ${_otherPassengerInfo!.trim()}');
    }
    if (_scheduledTimeLabel != null && _scheduledTimeLabel!.trim().isNotEmpty) {
      noteParts.add('Jadwal: ${_scheduledTimeLabel!.trim()}');
    }
    final String combinedNote = noteParts.join(' • ');

    bool walletCharged = false;
    try {
      final uid = FirebaseAuth.instance.currentUser?.uid;
      if (uid != null) {
        final db = FirebaseFirestore.instance;
        String passengerName = 'Mahasiswa';
        try {
          final uSnap = await db.collection('users').doc(uid).get();
          passengerName = (uSnap.data()?['name'] ?? 'Mahasiswa').toString();
        } catch (_) {}

        final docRef = db.collection('orders').doc();
        docId = docRef.id;
        final receiptNumber = generateReceiptNumber();

        // Jika memilih GasPay, potong saldo dompet secara atomik saat order dibuat
        if (_selectedPayment == 0) {
          await WalletService().payOrder(
            uid: uid,
            amount: dynamicFare,
            relatedOrderId: docId,
            description: 'Pembayaran $svcLabel ke $dest',
          );
          walletCharged = true;
        }

        await docRef.set({
          'passengerId': uid,
          'passengerName': passengerName,
          'driverId': null,
          'offeredDriverId': '__dispatching__',
          'dispatchState': 'dispatching',
          'receiptNumber': receiptNumber,
          'serviceType': 'antar',
          'status': 'searching',
          'items': 'Layanan Antar ($svcLabel)',
          'originAddress': pickup,
          'destinationAddress': dest,
          'pickupLat': _pickupPos.latitude,
          'pickupLng': _pickupPos.longitude,
          'destLat': _destPos.latitude,
          'destLng': _destPos.longitude,
          'note': combinedNote,
          'fareAmount': dynamicFare,
          'baseFareAmount': baseFare,
          'pricePerKm': FarePricingService.effectiveOneKmPrice,
          'oneWayDiscountPercent': 0,
          'voucherId': _selectedVoucherId,
          'voucherDiscount': _voucherDiscount,
          'matchTier': 2,
          'isOneWayPromo': false,
          'distanceKm': _routeDistanceKm,
          'paymentMethod': paymentCode,
          'paymentStatus': paymentCode == 'Tunai' ? 'unpaid' : 'paid',
          'walletCharged': walletCharged,
          'walletSettled': false,
          'rejectedDrivers': <String>[],
          'createdAt': now.toIso8601String(),
        }).timeout(const Duration(seconds: 8));

        // Jika memakai voucher promo, tandai terpakai secara atomik agar hanya bisa dipakai 1×
        if (_selectedVoucherId != null && _selectedVoucherId!.isNotEmpty) {
          await VoucherService.redeemClaimedVoucher(
            uid: uid,
            voucherId: _selectedVoucherId!,
            orderId: docId,
            savedAmount: _voucherDiscount,
          );
          if (mounted) {
            setState(() {
              _selectedVoucherId = null;
              _selectedVoucherTitle = null;
              _voucherDiscount = 0;
            });
          }
        }

        // Deteksi & tawarkan otomatis ke driver terdekat / aktif (One-Way Tier 1 -> Mahasiswa -> Umum)
        await RideDispatchService().dispatchRideOrder(
          orderId: docId,
          pickupPos: _pickupPos,
          destPos: _destPos,
          serviceType: svcLabel,
        );
      }
    } on InsufficientBalanceException catch (e) {
      if (mounted) {
        setState(() => _submittingOrder = false);
        await showInsufficientGasPaySheet(
          context: context,
          currentBalance: e.currentBalance,
          requiredAmount: e.requiredAmount,
          onTopUp: () => showTopUpModal(context),
          onSwitchToCash: () => setState(() => _selectedPayment = 2),
        );
      }
      return;
    } catch (e) {
      if (walletCharged) {
        final uid = FirebaseAuth.instance.currentUser?.uid;
        if (uid != null) {
          try {
            await WalletService().refundOrder(
              uid: uid,
              amount: dynamicFare,
              relatedOrderId: docId,
              description: 'Pengembalian dana gagal membuat order $svcLabel',
            );
          } catch (_) {}
        }
      }
      if (mounted) {
        setState(() => _submittingOrder = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Gagal memproses pesanan: $e'),
            backgroundColor: Colors.redAccent,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
      return;
    } finally {
      if (mounted) setState(() => _submittingOrder = false);
    }

    SessionOrderStore.addOrder(
      LocalOrderRecord(
        id: docId,
        serviceType: 'antar',
        items: 'Layanan Antar ($svcLabel)',
        originAddress: pickup,
        destinationAddress: dest,
        note: combinedNote,
        status: 'searching',
        price: fareStr,
        createdAt: now,
      ),
    );
    AppNotificationStore.add(
      title: 'Mencari driver ($svcLabel)',
      message: 'Pesananmu dari $pickup ke $dest ($fareStr) sedang ditawarkan ke driver terdekat.',
      icon: Icons.search_rounded,
      color: const Color(0xFF64748B),
    );

    FormDraftStore.clearRideDraft();
    if (mounted) {
      widget.onFindDriver(
        docId,
        pickup,
        dest,
        svcLabel,
        fareStr,
        dynamicFare,
        paymentCode,
        _pickupPos,
        _destPos,
      );
    }
  }

  static const _services = [
    {
      'label': 'GasRide',
      'icon': Icons.motorcycle_rounded,
      'time': '3-5',
    },
    {
      'label': 'GasCar',
      'icon': Icons.directions_car_rounded,
      'time': '5-7',
    },
    {
      'label': 'Lainnya',
      'icon': Icons.more_horiz_rounded,
      'time': '3-5',
    },
  ];

  List<Map<String, dynamic>> get _paymentMethods => [
    {
      'label': 'GasPay',
      'sub': 'Saldo: Rp ${WalletService.formatRupiah(_walletBalance)}',
      'icon': Icons.account_balance_wallet_rounded,
      'color': const Color(0xFF2B6CB0),
    },
    {
      'label': 'QRIS',
      'sub': 'Scan & Pay',
      'icon': Icons.qr_code_scanner_rounded,
      'color': const Color(0xFF7C3AED),
    },
    {
      'label': 'Tunai',
      'sub': 'Bayar di tempat',
      'icon': Icons.payments_rounded,
      'color': const Color(0xFF059669),
    },
  ];

  void _showPaymentSheet(
    BuildContext context,
    bool isDark,
    Color textColorPrimary,
    Color textColorSecondary,
    Color cardBg,
    Color borderColor,
  ) {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (_) {
        return StatefulBuilder(
          builder: (ctx, setModal) => Container(
            decoration: BoxDecoration(
              color: cardBg,
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(32),
              ),
            ),
            padding: EdgeInsets.fromLTRB(
              24,
              20,
              24,
              MediaQuery.of(ctx).padding.bottom + 24,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    margin: const EdgeInsets.only(bottom: 20),
                    decoration: BoxDecoration(
                      color: isDark ? Colors.white24 : Colors.black12,
                      borderRadius: BorderRadius.circular(99),
                    ),
                  ),
                ),
                Text(
                  'Metode Pembayaran',
                  style: _body(textColorPrimary, 18, FontWeight.bold),
                ),
                const SizedBox(height: 6),
                Text(
                  'Pilih cara kamu membayar perjalanan',
                  style: _body(textColorSecondary, 13, FontWeight.normal),
                ),
                const SizedBox(height: 20),
                ...List.generate(_paymentMethods.length, (i) {
                  final pm = _paymentMethods[i];
                  final isSelected = _selectedPayment == i;
                  final accentColor = pm['color'] as Color;

                  return GestureDetector(
                    onTap: () {
                      setModal(() {});
                      setState(() => _selectedPayment = i);
                    },
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 200),
                      margin: const EdgeInsets.only(bottom: 12),
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: isSelected
                            ? accentColor.withOpacity(isDark ? 0.18 : 0.08)
                            : (isDark
                                  ? const Color(0xFF232A18)
                                  : const Color(0xFFF8FAFC)),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                          color: isSelected ? accentColor : borderColor,
                          width: isSelected ? 2 : 1,
                        ),
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: 48,
                            height: 48,
                            decoration: BoxDecoration(
                              color: accentColor.withOpacity(0.15),
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: Icon(
                              pm['icon'] as IconData,
                              color: accentColor,
                              size: 24,
                            ),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  pm['label'] as String,
                                  style: _body(
                                    textColorPrimary,
                                    15,
                                    FontWeight.bold,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  pm['sub'] as String,
                                  style: _body(
                                    textColorSecondary,
                                    12,
                                    FontWeight.normal,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          AnimatedContainer(
                            duration: const Duration(milliseconds: 200),
                            width: 22,
                            height: 22,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: isSelected
                                  ? accentColor
                                  : Colors.transparent,
                              border: Border.all(
                                color: isSelected ? accentColor : borderColor,
                                width: 2,
                              ),
                            ),
                            child: isSelected
                                ? const Icon(
                                    Icons.check,
                                    color: Colors.white,
                                    size: 13,
                                  )
                                : null,
                          ),
                        ],
                      ),
                    ),
                  );
                }),
                const SizedBox(height: 8),
                GestureDetector(
                  onTap: () => Navigator.pop(context),
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    decoration: BoxDecoration(
                      color: kPrimary,
                      borderRadius: BorderRadius.circular(99),
                      boxShadow: [
                        BoxShadow(
                          color: kPrimary.withOpacity(0.35),
                          blurRadius: 12,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: Text(
                      'Konfirmasi',
                      textAlign: TextAlign.center,
                      style: _body(
                        const Color(0xFF0F172A),
                        16,
                        FontWeight.bold,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  void _showLainnyaSheet(
    BuildContext context,
    bool isDark,
    Color textColorPrimary,
    Color textColorSecondary,
    Color cardBg,
    Color borderColor,
  ) {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (_) => StatefulBuilder(
        builder: (sheetCtx, setSheet) => Container(
          decoration: BoxDecoration(
            color: cardBg,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(32)),
          ),
          padding: EdgeInsets.fromLTRB(
            24,
            20,
            24,
            MediaQuery.of(sheetCtx).padding.bottom + 24,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 20),
                  decoration: BoxDecoration(
                    color: isDark ? Colors.white24 : Colors.black12,
                    borderRadius: BorderRadius.circular(99),
                  ),
                ),
              ),
              Text(
                'Opsi Lainnya',
                style: _body(textColorPrimary, 18, FontWeight.bold),
              ),
              const SizedBox(height: 6),
              Text(
                'Fitur tambahan untuk perjalananmu',
                style: _body(textColorSecondary, 13, FontWeight.normal),
              ),
              const SizedBox(height: 20),
              _lainnyaItem(
                icon: Icons.note_alt_outlined,
                iconColor: const Color(0xFF2B6CB0),
                title: 'Catatan untuk Driver',
                subtitle: _driverNote.isNotEmpty
                    ? _driverNote
                    : 'Tambahkan instruksi khusus',
                isActive: _driverNote.isNotEmpty,
                isDark: isDark,
                textColorPrimary: textColorPrimary,
                textColorSecondary: textColorSecondary,
                borderColor: borderColor,
                onTap: () => _openNoteDialog(
                  sheetCtx,
                  setSheet,
                  isDark,
                  textColorPrimary,
                  textColorSecondary,
                  cardBg,
                  borderColor,
                ),
              ),
              const SizedBox(height: 10),
              _lainnyaItem(
                icon: Icons.discount_outlined,
                iconColor: const Color(0xFFE53E3E),
                title: 'Gunakan Voucher',
                subtitle: _selectedVoucherTitle != null
                    ? '$_selectedVoucherTitle (-Rp ${WalletService.formatRupiah(_voucherDiscount)})'
                    : 'Hemat lebih banyak',
                isActive: _selectedVoucherTitle != null,
                isDark: isDark,
                textColorPrimary: textColorPrimary,
                textColorSecondary: textColorSecondary,
                borderColor: borderColor,
                onTap: () => _openVoucherSheet(
                  sheetCtx,
                  setSheet,
                  isDark,
                  textColorPrimary,
                  textColorSecondary,
                  cardBg,
                  borderColor,
                ),
              ),
              const SizedBox(height: 10),
              _lainnyaItem(
                icon: Icons.group_outlined,
                iconColor: const Color(0xFF7C3AED),
                title: 'Pesan untuk Orang Lain',
                subtitle: _otherPassengerInfo != null
                    ? 'Penumpang: $_otherPassengerInfo'
                    : 'Kirim pesanan ke kontak',
                isActive: _otherPassengerInfo != null,
                isDark: isDark,
                textColorPrimary: textColorPrimary,
                textColorSecondary: textColorSecondary,
                borderColor: borderColor,
                onTap: () => _openOtherPassengerDialog(
                  sheetCtx,
                  setSheet,
                  isDark,
                  textColorPrimary,
                  textColorSecondary,
                  cardBg,
                  borderColor,
                ),
              ),
              const SizedBox(height: 10),
              _lainnyaItem(
                icon: Icons.schedule_rounded,
                iconColor: const Color(0xFF059669),
                title: 'Jadwalkan Perjalanan',
                subtitle: _scheduledTimeLabel != null
                    ? 'Penjemputan: $_scheduledTimeLabel'
                    : 'Atur waktu penjemputan',
                isActive: _scheduledTimeLabel != null,
                isDark: isDark,
                textColorPrimary: textColorPrimary,
                textColorSecondary: textColorSecondary,
                borderColor: borderColor,
                onTap: () => _openScheduleSheet(
                  sheetCtx,
                  setSheet,
                  isDark,
                  textColorPrimary,
                  textColorSecondary,
                  cardBg,
                  borderColor,
                ),
              ),
              const SizedBox(height: 12),
            ],
          ),
        ),
      ),
    );
  }

  void _openNoteDialog(
    BuildContext sheetCtx,
    StateSetter setSheet,
    bool isDark,
    Color tp,
    Color ts,
    Color cardBg,
    Color borderColor,
  ) {
    final noteCtrl = TextEditingController(text: _driverNote);
    const quickNotes = [
      'Tunggu di depan gerbang utama',
      'Saya pakai jaket/kemeja hijau',
      'Titik jemput sesuai pin peta',
      'Hubungi saya jika sudah dekat',
    ];

    showDialog(
      context: sheetCtx,
      builder: (dlgCtx) => AlertDialog(
        backgroundColor: cardBg,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
        title: Text(
          'Catatan untuk Driver',
          style: _body(tp, 17, FontWeight.bold),
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: noteCtrl,
                maxLines: 2,
                style: _body(tp, 14, FontWeight.w500),
                decoration: InputDecoration(
                  hintText: 'Contoh: Tunggu di dekat pos satpam...',
                  hintStyle: _body(ts, 13, FontWeight.normal),
                  filled: true,
                  fillColor: isDark
                      ? const Color(0xFF232A18)
                      : const Color(0xFFF8FAFC),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide(color: borderColor),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Text(
                'Pilih Cepat:',
                style: _body(ts, 11.5, FontWeight.bold),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: quickNotes.map((qn) {
                  return InkWell(
                    onTap: () => noteCtrl.text = qn,
                    borderRadius: BorderRadius.circular(99),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: kPrimary.withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(99),
                      ),
                      child: Text(
                        qn,
                        style: _body(tp, 11, FontWeight.w600),
                      ),
                    ),
                  );
                }).toList(),
              ),
            ],
          ),
        ),
        actions: [
          if (_driverNote.isNotEmpty)
            TextButton(
              onPressed: () {
                setState(() => _driverNote = '');
                setSheet(() {});
                Navigator.pop(dlgCtx);
              },
              child: const Text(
                'Hapus',
                style: TextStyle(color: Colors.redAccent),
              ),
            ),
          TextButton(
            onPressed: () => Navigator.pop(dlgCtx),
            child: Text('Batal', style: TextStyle(color: ts)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: kPrimary,
              foregroundColor: const Color(0xFF0F172A),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(99),
              ),
            ),
            onPressed: () {
              setState(() => _driverNote = noteCtrl.text.trim());
              setSheet(() {});
              Navigator.pop(dlgCtx);
            },
            child: const Text(
              'Simpan',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _openVoucherSheet(
    BuildContext sheetCtx,
    StateSetter? setSheet,
    bool isDark,
    Color tp,
    Color ts,
    Color cardBg,
    Color borderColor,
  ) async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    final int currentBaseFare = _selectedService == 1
        ? FarePricingService.calculateCarFare(_routeDistanceKm)
        : FarePricingService.calculateMotorFare(_routeDistanceKm);

    final results = await Future.wait([
      if (uid != null)
        VoucherService.fetchUserClaimedVouchers(uid)
      else
        Future.value(const <ClaimedVoucherRecord>[]),
      VoucherService.fetchActiveVouchersOnce(forceRefresh: true),
    ]);
    if (!sheetCtx.mounted) return;

    final claimedList = results[0] as List<ClaimedVoucherRecord>;
    final allActive = results[1] as List<VoucherModel>;
    final claimedById = {for (final c in claimedList) c.voucherId: c};

    // Voucher yang relevan untuk Antar / Dompet / Semua
    bool isEligibleCategory(String cat) {
      final c = cat.toUpperCase();
      return c == 'ANTAR' || c == 'DOMPET' || c == 'SEMUA' || c.isEmpty;
    }

    final readyClaimed = claimedList
        .where((c) => c.isAvailableToUse && isEligibleCategory(c.category))
        .toList();
    final unclaimedActive = allActive
        .where(
          (v) =>
              !claimedById.containsKey(v.id) &&
              isEligibleCategory(v.category),
        )
        .toList();

    showDialog(
      context: sheetCtx,
      builder: (dlgCtx) => StatefulBuilder(
        builder: (dCtx, setDlg) => AlertDialog(
          backgroundColor: cardBg,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
          title: Text(
            'Pilih Voucher Promo',
            style: _body(tp, 17, FontWeight.bold),
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (readyClaimed.isEmpty && unclaimedActive.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: Text(
                      'Belum ada voucher promo tersedia untuk pesanan ini (atau semua voucher sudah kamu pakai).',
                      style: _body(ts, 12.5, FontWeight.w500, h: 1.4),
                    ),
                  ),
                if (readyClaimed.isNotEmpty) ...[
                  Text(
                    'VOUCHER SUDAH DIKLAIM',
                    style: _body(ts, 10.5, FontWeight.w800, ls: 0.6),
                  ),
                  const SizedBox(height: 8),
                  ...readyClaimed.map((c) {
                    final vm = c.toVoucherModel();
                    final disc = VoucherService.calculateDiscount(
                      vm,
                      currentBaseFare,
                    );
                    final meetsMin = currentBaseFare >= c.minOrder && disc > 0;
                    final isSelected = _selectedVoucherId == c.voucherId;

                    return GestureDetector(
                      onTap: !meetsMin
                          ? null
                          : () {
                              setState(() {
                                _selectedVoucherId = c.voucherId;
                                _selectedVoucherTitle = c.title;
                                _voucherDiscount = disc;
                              });
                              _saveDraft();
                              setSheet?.call(() {});
                              Navigator.pop(dlgCtx);
                            },
                      child: Opacity(
                        opacity: meetsMin ? 1.0 : 0.55,
                        child: Container(
                          margin: const EdgeInsets.only(bottom: 10),
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: isSelected
                                ? kPrimary.withValues(alpha: 0.22)
                                : (isDark
                                      ? const Color(0xFF232A18)
                                      : const Color(0xFFF8FAFC)),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: isSelected ? kPrimary : borderColor,
                              width: isSelected ? 1.8 : 1,
                            ),
                          ),
                          child: Row(
                            children: [
                              const Icon(
                                Icons.local_offer_rounded,
                                color: Color(0xFF16A34A),
                                size: 20,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      meetsMin
                                          ? '${c.title} (-Rp ${WalletService.formatRupiah(disc)})'
                                          : c.title,
                                      style: _body(tp, 13, FontWeight.bold),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      meetsMin
                                          ? 'Kode: ${c.code} · Siap dipakai (1× pakai)'
                                          : 'Min. transaksi Rp ${WalletService.formatRupiah(c.minOrder)}',
                                      style: _body(
                                        meetsMin ? ts : Colors.orange,
                                        11,
                                        FontWeight.w500,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              if (isSelected)
                                const Icon(
                                  Icons.check_circle_rounded,
                                  color: kSecondaryGreen,
                                  size: 18,
                                ),
                            ],
                          ),
                        ),
                      ),
                    );
                  }),
                ],
                if (unclaimedActive.isNotEmpty) ...[
                  if (readyClaimed.isNotEmpty) const SizedBox(height: 6),
                  Text(
                    'BELUM DIKLAIM (KLAIM 1× UNTUK DIPAKAI)',
                    style: _body(ts, 10.5, FontWeight.w800, ls: 0.6),
                  ),
                  const SizedBox(height: 8),
                  ...unclaimedActive.map((v) {
                    final disc = VoucherService.calculateDiscount(
                      v,
                      currentBaseFare,
                    );
                    final meetsMin = currentBaseFare >= v.minOrder && disc > 0;
                    return Container(
                      margin: const EdgeInsets.only(bottom: 10),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: isDark
                            ? const Color(0xFF232A18)
                            : const Color(0xFFF8FAFC),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: borderColor),
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.confirmation_number_outlined,
                            color: Color(0xFFE53E3E),
                            size: 20,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  v.title,
                                  style: _body(tp, 12.5, FontWeight.bold),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  meetsMin
                                      ? 'Hemat Rp ${WalletService.formatRupiah(disc)} · Kode ${v.code}'
                                      : 'Min. order Rp ${WalletService.formatRupiah(v.minOrder)}',
                                  style: _body(ts, 11, FontWeight.normal),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 6),
                          TextButton(
                            style: TextButton.styleFrom(
                              backgroundColor: kPrimary,
                              foregroundColor: const Color(0xFF0F172A),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 6,
                              ),
                              minimumSize: Size.zero,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(99),
                              ),
                            ),
                            onPressed: uid == null
                                ? null
                                : () async {
                                    final res =
                                        await VoucherService.claimVoucher(
                                      uid: uid,
                                      voucher: v,
                                    );
                                    if (!dCtx.mounted || !mounted) return;
                                    if (res == VoucherClaimResult.claimed) {
                                      if (meetsMin) {
                                        setState(() {
                                          _selectedVoucherId = v.id;
                                          _selectedVoucherTitle = v.title;
                                          _voucherDiscount = disc;
                                        });
                                        _saveDraft();
                                        setSheet?.call(() {});
                                        Navigator.pop(dlgCtx);
                                      } else {
                                        ScaffoldMessenger.of(context)
                                            .showSnackBar(
                                          SnackBar(
                                            content: Text(
                                              'Voucher diklaim! Min. order Rp ${WalletService.formatRupiah(v.minOrder)} untuk memakainya.',
                                            ),
                                            behavior: SnackBarBehavior.floating,
                                          ),
                                        );
                                        Navigator.pop(dlgCtx);
                                      }
                                    } else {
                                      ScaffoldMessenger.of(context)
                                          .showSnackBar(
                                        const SnackBar(
                                          content: Text(
                                            'Voucher ini sudah pernah diklaim sebelumnya.',
                                          ),
                                          behavior: SnackBarBehavior.floating,
                                        ),
                                      );
                                      Navigator.pop(dlgCtx);
                                    }
                                  },
                            child: Text(
                              meetsMin ? 'Klaim & Pakai' : 'Klaim',
                              style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ],
                      ),
                    );
                  }),
                ],
              ],
            ),
          ),
          actions: [
            if (_selectedVoucherId != null || _selectedVoucherTitle != null)
              TextButton(
                onPressed: () {
                  setState(() {
                    _selectedVoucherId = null;
                    _selectedVoucherTitle = null;
                    _voucherDiscount = 0;
                  });
                  _saveDraft();
                  setSheet?.call(() {});
                  Navigator.pop(dlgCtx);
                },
                child: const Text(
                  'Lepas Voucher',
                  style: TextStyle(color: Colors.redAccent),
                ),
              ),
            TextButton(
              onPressed: () => Navigator.pop(dlgCtx),
              child: Text('Tutup', style: TextStyle(color: ts)),
            ),
          ],
        ),
      ),
    );
  }

  void _openOtherPassengerDialog(
    BuildContext sheetCtx,
    StateSetter setSheet,
    bool isDark,
    Color tp,
    Color ts,
    Color cardBg,
    Color borderColor,
  ) {
    final nameCtrl = TextEditingController(text: _otherPassengerInfo ?? '');
    showDialog(
      context: sheetCtx,
      builder: (dlgCtx) => AlertDialog(
        backgroundColor: cardBg,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
        title: Text(
          'Pesan untuk Orang Lain',
          style: _body(tp, 17, FontWeight.bold),
        ),
        content: TextField(
          controller: nameCtrl,
          style: _body(tp, 14, FontWeight.w500),
          decoration: InputDecoration(
            hintText: 'Nama & No. HP teman (mis: Rina - 0812xxx)',
            hintStyle: _body(ts, 13, FontWeight.normal),
            filled: true,
            fillColor: isDark
                ? const Color(0xFF232A18)
                : const Color(0xFFF8FAFC),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: BorderSide(color: borderColor),
            ),
          ),
        ),
        actions: [
          if (_otherPassengerInfo != null)
            TextButton(
              onPressed: () {
                setState(() => _otherPassengerInfo = null);
                setSheet(() {});
                Navigator.pop(dlgCtx);
              },
              child: const Text(
                'Untuk Saya Sendiri',
                style: TextStyle(color: Colors.redAccent),
              ),
            ),
          TextButton(
            onPressed: () => Navigator.pop(dlgCtx),
            child: Text('Batal', style: TextStyle(color: ts)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: kPrimary,
              foregroundColor: const Color(0xFF0F172A),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(99),
              ),
            ),
            onPressed: () {
              final val = nameCtrl.text.trim();
              setState(() => _otherPassengerInfo = val.isEmpty ? null : val);
              setSheet(() {});
              Navigator.pop(dlgCtx);
            },
            child: const Text(
              'Simpan',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ),
    );
  }

  void _openScheduleSheet(
    BuildContext sheetCtx,
    StateSetter setSheet,
    bool isDark,
    Color tp,
    Color ts,
    Color cardBg,
    Color borderColor,
  ) {
    const scheduleOptions = [
      'Sekarang (Langsung Dijemput)',
      '15 Menit Lagi',
      '30 Menit Lagi',
      '1 Jam Lagi',
      'Selesai Kelas Sore (16:00 WIB)',
    ];

    showDialog(
      context: sheetCtx,
      builder: (dlgCtx) => AlertDialog(
        backgroundColor: cardBg,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
        title: Text(
          'Jadwalkan Perjalanan',
          style: _body(tp, 17, FontWeight.bold),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ...scheduleOptions.map((opt) {
              final isNow = opt.startsWith('Sekarang');
              final isSelected =
                  (isNow && _scheduledTimeLabel == null) ||
                  (_scheduledTimeLabel == opt);
              return ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: Icon(
                  Icons.access_time_rounded,
                  color: isSelected ? kSecondaryGreen : ts,
                  size: 20,
                ),
                title: Text(
                  opt,
                  style: _body(
                    tp,
                    13.5,
                    isSelected ? FontWeight.bold : FontWeight.w500,
                  ),
                ),
                trailing: isSelected
                    ? const Icon(
                        Icons.check_circle_rounded,
                        color: kSecondaryGreen,
                        size: 18,
                      )
                    : null,
                onTap: () {
                  setState(() {
                    _scheduledTimeLabel = isNow ? null : opt;
                  });
                  setSheet(() {});
                  Navigator.pop(dlgCtx);
                },
              );
            }),
            const Divider(),
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: const Icon(
                Icons.edit_calendar_rounded,
                color: Color(0xFF059669),
                size: 20,
              ),
              title: Text(
                'Pilih Jam Penjemputan Manual...',
                style: _body(const Color(0xFF059669), 13.5, FontWeight.bold),
              ),
              onTap: () async {
                final picked = await showTimePicker(
                  context: dlgCtx,
                  initialTime: TimeOfDay.now(),
                );
                if (picked != null && mounted) {
                  final hh = picked.hour.toString().padLeft(2, '0');
                  final mm = picked.minute.toString().padLeft(2, '0');
                  setState(() {
                    _scheduledTimeLabel = 'Pukul $hh:$mm WIB';
                  });
                  setSheet(() {});
                  if (dlgCtx.mounted) Navigator.pop(dlgCtx);
                }
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _lainnyaItem({
    required IconData icon,
    required Color iconColor,
    required String title,
    required String subtitle,
    required bool isDark,
    required Color textColorPrimary,
    required Color textColorSecondary,
    required Color borderColor,
    required VoidCallback onTap,
    bool isActive = false,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: isActive
              ? iconColor.withValues(alpha: isDark ? 0.16 : 0.08)
              : (isDark ? const Color(0xFF232A18) : const Color(0xFFF8FAFC)),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: isActive ? iconColor : borderColor,
            width: isActive ? 1.5 : 1.0,
          ),
        ),
        child: Row(
          children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: iconColor.withOpacity(0.12),
                borderRadius: BorderRadius.circular(13),
              ),
              child: Icon(icon, color: iconColor, size: 22),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: _body(textColorPrimary, 14, FontWeight.bold),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: _body(
                      isActive ? iconColor : textColorSecondary,
                      12,
                      isActive ? FontWeight.w600 : FontWeight.normal,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            Icon(
              isActive
                  ? Icons.check_circle_rounded
                  : Icons.chevron_right_rounded,
              color: isActive ? iconColor : textColorSecondary,
              size: 20,
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? kBgDark : kBgLight;
    final textColorPrimary = isDark ? Colors.white : const Color(0xFF0F172A);
    final textColorSecondary = isDark
        ? Colors.white70
        : const Color(0xFF64748B);
    final inputBg = isDark ? const Color(0xFF181E10) : Colors.white;
    final cardBg = isDark ? const Color(0xFF1A2210) : Colors.white;
    final borderColor = isDark
        ? const Color(0xFF2A3518)
        : const Color(0xFFE2E8F0);

    final pm = _paymentMethods[_selectedPayment];
    final pmColor = pm['color'] as Color;

    return Container(
      color: bg,
      child: Column(
        children: [
          Expanded(
            child: SingleChildScrollView(
              physics: const BouncingScrollPhysics(),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 16,
                    ),
                    child: Row(
                      children: [
                        const SizedBox(width: 24),
                        Expanded(
                          child: Text(
                            'Pesan Antar',
                            textAlign: TextAlign.center,
                            style: _body(textColorPrimary, 18, FontWeight.bold),
                          ),
                        ),
                        GestureDetector(
                          onTap: widget.onShowHistory,
                          behavior: HitTestBehavior.opaque,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 4,
                              vertical: 6,
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.receipt_long_rounded,
                                  color: textColorPrimary,
                                  size: 18,
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  'Riwayat',
                                  style: _body(
                                    textColorPrimary,
                                    13,
                                    FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Preview Peta Rute Live (Jemput -> Tujuan)
                        ClipRRect(
                          borderRadius: BorderRadius.circular(20),
                          child: Container(
                            height: 190,
                            width: double.infinity,
                            decoration: BoxDecoration(
                              border: Border.all(color: borderColor),
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Stack(
                              children: [
                                Positioned.fill(
                                  child: GasKampusLiveMap(
                                    mapController: _previewMapController,
                                    mapStyle: isDark
                                        ? GasMapStyle.dark
                                        : GasMapStyle.street,
                                    initialCenter: _pickupPos,
                                    initialZoom: 14.6,
                                    onMapReady: () {
                                      _isPreviewMapReady = true;
                                      _fitPreviewMapBounds();
                                    },
                                    onTap: (_, _) =>
                                        _openMapLocationPicker(isPickup: false),
                                    polylines: [
                                      if (_previewRoutePoints.length >= 2)
                                        Polyline(
                                          points: _previewRoutePoints,
                                          color: kPrimary,
                                          strokeWidth: 5.5,
                                          borderStrokeWidth: 2,
                                          borderColor: kBgDark,
                                        ),
                                    ],
                                    markers: [
                                      MapRouteService.buildPlacePinMarker(
                                        point: _pickupPos,
                                        label: 'Jemput',
                                        color: kSecondaryGreen,
                                        icon: Icons.my_location_rounded,
                                      ),
                                      MapRouteService.buildPlacePinMarker(
                                        point: _destPos,
                                        label: 'Tujuan',
                                        color: Colors.redAccent,
                                        icon: Icons.flag_rounded,
                                      ),
                                    ],
                                  ),
                                ),
                                Positioned(
                                  left: 10,
                                  top: 10,
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 5,
                                    ),
                                    decoration: BoxDecoration(
                                      color: Colors.black.withValues(alpha: 0.78),
                                      borderRadius: BorderRadius.circular(99),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        const Icon(
                                          Icons.route_rounded,
                                          size: 13,
                                          color: kPrimary,
                                        ),
                                        const SizedBox(width: 5),
                                        Text(
                                          '${_routeDistanceKm.toStringAsFixed(1)} km · ~$_routeEtaMinutes mnt',
                                          style: const TextStyle(
                                            color: Colors.white,
                                            fontSize: 11,
                                            fontWeight: FontWeight.bold,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                                Positioned(
                                  right: 10,
                                  bottom: 10,
                                  child: Material(
                                    color: kPrimary,
                                    borderRadius: BorderRadius.circular(99),
                                    elevation: 3,
                                    child: InkWell(
                                      borderRadius: BorderRadius.circular(99),
                                      onTap: () =>
                                          _openMapLocationPicker(isPickup: false),
                                      child: const Padding(
                                        padding: EdgeInsets.symmetric(
                                          horizontal: 11,
                                          vertical: 6,
                                        ),
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Icon(
                                              Icons.map_rounded,
                                              size: 14,
                                              color: Color(0xFF0F172A),
                                            ),
                                            SizedBox(width: 5),
                                            Text(
                                              'Pilih di Peta',
                                              style: TextStyle(
                                                color: Color(0xFF0F172A),
                                                fontSize: 11,
                                                fontWeight: FontWeight.bold,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 16),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              'LOKASI JEMPUT',
                              style: _body(
                                textColorSecondary,
                                11.5,
                                FontWeight.w700,
                                ls: 0.8,
                              ),
                            ),
                            if (_isManualPickup)
                              GestureDetector(
                                onTap: () =>
                                    _detectDevicePickup(forceResetPickup: true),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Icon(
                                      Icons.my_location_rounded,
                                      size: 13,
                                      color: kSecondaryGreen,
                                    ),
                                    const SizedBox(width: 4),
                                    Text(
                                      'Gunakan Lokasi Saya',
                                      style: _body(
                                        kSecondaryGreen,
                                        11.5,
                                        FontWeight.w700,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        _locationField(
                          icon: Icons.my_location_rounded,
                          iconColor: kPrimary,
                          hint: 'Pilih lokasi penjemputan...',
                          controller: _pickupController,
                          inputBg: inputBg,
                          borderColor: borderColor,
                          textColorPrimary: textColorPrimary,
                          textColorSecondary: textColorSecondary,
                          onTapMapPicker: () =>
                              _openMapLocationPicker(isPickup: true),
                        ),
                        const SizedBox(height: 16),
                        Text(
                          'TITIK PENGANTARAN',
                          style: _body(
                            textColorSecondary,
                            11.5,
                            FontWeight.w700,
                            ls: 0.8,
                          ),
                        ),
                        const SizedBox(height: 8),
                        _locationField(
                          icon: Icons.flag_rounded,
                          iconColor: kSecondaryGreen,
                          hint: 'Pilih titik pengantaran...',
                          controller: _destinationController,
                          inputBg: inputBg,
                          borderColor: borderColor,
                          textColorPrimary: textColorPrimary,
                          textColorSecondary: textColorSecondary,
                          onTapMapPicker: () =>
                              _openMapLocationPicker(isPickup: false),
                        ),
                        const SizedBox(height: 16),

                        // Pilihan Cepat Lokasi Kampus USU & Medan (Slide ke Samping)
                        Text(
                          'PILIH CEPAT TITIK KAMPUS USU & MEDAN',
                          style: _body(
                            textColorSecondary,
                            11,
                            FontWeight.w700,
                            ls: 0.8,
                          ),
                        ),
                        const SizedBox(height: 10),
                        SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          physics: const BouncingScrollPhysics(),
                          child: Row(
                            children: _campusQuickLocations.map((loc) {
                              final isCurrent =
                                  _destinationController.text.trim() == loc;
                              return Padding(
                                padding: const EdgeInsets.only(right: 8),
                                child: GestureDetector(
                                  onTap: () {
                                    setState(() {
                                      _customTappedDestPos = null;
                                      _customTappedDestAddress = '';
                                      _destinationController.text = loc;
                                    });
                                    _refreshPreviewRoute();
                                  },
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 13,
                                      vertical: 8,
                                    ),
                                    decoration: BoxDecoration(
                                      color: isCurrent ? kPrimary : inputBg,
                                      borderRadius: BorderRadius.circular(99),
                                      border: Border.all(
                                        color:
                                            isCurrent ? kPrimary : borderColor,
                                      ),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(
                                          Icons.place_rounded,
                                          size: 14,
                                          color: isCurrent
                                              ? Colors.black
                                              : kSecondaryGreen,
                                        ),
                                        const SizedBox(width: 5),
                                        Text(
                                          loc,
                                          style: TextStyle(
                                            color: isCurrent
                                                ? Colors.black
                                                : textColorPrimary,
                                            fontSize: 12,
                                            fontWeight: isCurrent
                                                ? FontWeight.bold
                                                : FontWeight.w500,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              );
                            }).toList(),
                          ),
                        ),
                        if (_driverNote.isNotEmpty ||
                            _selectedVoucherTitle != null ||
                            _otherPassengerInfo != null ||
                            _scheduledTimeLabel != null) ...[
                          const SizedBox(height: 14),
                          SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            physics: const BouncingScrollPhysics(),
                            child: Row(
                              children: [
                                if (_selectedVoucherTitle != null)
                                  Padding(
                                    padding: const EdgeInsets.only(right: 8),
                                    child: Text(
                                      '🏷️ $_selectedVoucherTitle (-Rp ${WalletService.formatRupiah(_voucherDiscount)})',
                                      style: _body(
                                        kSecondaryGreen,
                                        12,
                                        FontWeight.bold,
                                      ),
                                    ),
                                  ),
                                if (_scheduledTimeLabel != null)
                                  Padding(
                                    padding: const EdgeInsets.only(right: 8),
                                    child: Text(
                                      '🕒 $_scheduledTimeLabel',
                                      style: _body(
                                        textColorPrimary,
                                        12,
                                        FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                if (_driverNote.isNotEmpty)
                                  Padding(
                                    padding: const EdgeInsets.only(right: 8),
                                    child: Text(
                                      '📝 $_driverNote',
                                      style: _body(
                                        textColorSecondary,
                                        12,
                                        FontWeight.w500,
                                      ),
                                    ),
                                  ),
                                if (_otherPassengerInfo != null)
                                  Text(
                                    '👤 $_otherPassengerInfo',
                                    style: _body(
                                      textColorSecondary,
                                      12,
                                      FontWeight.w500,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),
                ],
              ),
            ),
          ),
          Container(
            decoration: BoxDecoration(
              color: cardBg,
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(32),
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withOpacity(0.10),
                  blurRadius: 24,
                  offset: const Offset(0, -8),
                ),
              ],
            ),
            padding: const EdgeInsets.fromLTRB(24, 20, 24, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: List.generate(_services.length, (i) {
                    final s = _services[i];
                    final isSel = _selectedService == i;
                    final isLainnya = i == _services.length - 1;

                    return Expanded(
                      child: GestureDetector(
                        onTap: () {
                          if (isLainnya) {
                            _showLainnyaSheet(
                              context,
                              isDark,
                              textColorPrimary,
                              textColorSecondary,
                              cardBg,
                              borderColor,
                            );
                          } else {
                            setState(() => _selectedService = i);
                          }
                        },
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 200),
                          margin: EdgeInsets.only(
                            right: i < _services.length - 1 ? 8 : 0,
                          ),
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          decoration: BoxDecoration(
                            color: isSel
                                ? kPrimary
                                : (isDark
                                      ? const Color(0xFF232A18)
                                      : const Color(0xFFF1F5F0)),
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(
                              color: isSel ? Colors.transparent : borderColor,
                            ),
                            boxShadow: isSel
                                ? [
                                    BoxShadow(
                                      color: kPrimary.withOpacity(0.25),
                                      blurRadius: 10,
                                      offset: const Offset(0, 4),
                                    ),
                                  ]
                                : [],
                          ),
                          child: Column(
                            children: [
                              Icon(
                                s['icon'] as IconData,
                                size: 26,
                                color: isSel
                                    ? const Color(0xFF0F172A)
                                    : (isDark
                                          ? Colors.white54
                                          : Colors.black38),
                              ),
                              const SizedBox(height: 5),
                              Text(
                                s['label'] as String,
                                style: _body(
                                  isSel
                                      ? const Color(0xFF0F172A)
                                      : (isDark
                                            ? Colors.white54
                                            : Colors.black38),
                                  11,
                                  isSel ? FontWeight.bold : FontWeight.w500,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  }),
                ),
                const SizedBox(height: 16),

                // ── Harga & Jarak (Simpel tanpa cover box & tanpa teks Tarif Admin) ──
                ValueListenableBuilder<int>(
                  valueListenable: FarePricingService.versionNotifier,
                  builder: (context, _, _) {
                    final int baseFare = _selectedService == 1
                        ? FarePricingService.calculateCarFare(_routeDistanceKm)
                        : FarePricingService.calculateMotorFare(_routeDistanceKm);
                    final int finalFare =
                        math.max(1000, baseFare - _voucherDiscount);
                    final String displayFare =
                        FarePricingService.formatRupiah(finalFare);
                    final bool hasDiscount = finalFare < baseFare;

                    return Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 4,
                        vertical: 4,
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Text(
                                    displayFare,
                                    style: _body(
                                      textColorPrimary,
                                      18,
                                      FontWeight.bold,
                                    ),
                                  ),
                                  if (hasDiscount) ...[
                                    const SizedBox(width: 8),
                                    Text(
                                      FarePricingService.formatRupiah(baseFare),
                                      style: TextStyle(
                                        color: textColorSecondary,
                                        fontSize: 13,
                                        decoration: TextDecoration.lineThrough,
                                        decorationColor: Colors.redAccent,
                                        decorationThickness: 2,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                              Text(
                                '${FarePricingService.formatRupiah(FarePricingService.effectiveOneKmPrice)}/km',
                                style: _body(
                                  textColorSecondary,
                                  11,
                                  FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                          Text(
                            '${_routeDistanceKm.toStringAsFixed(1)} km · ~$_routeEtaMinutes mnt',
                            style: _body(
                              textColorSecondary,
                              13,
                              FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
                const SizedBox(height: 14),

                // ── Baris Pilih Voucher Promo langsung sebelum pemesanan ──
                GestureDetector(
                  onTap: () => _openVoucherSheet(
                    context,
                    null,
                    isDark,
                    textColorPrimary,
                    textColorSecondary,
                    cardBg,
                    borderColor,
                  ),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: _selectedVoucherTitle != null
                          ? kSecondaryGreen.withValues(alpha: 0.12)
                          : (isDark
                                ? const Color(0xFF232A18)
                                : const Color(0xFFF8FAFC)),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: _selectedVoucherTitle != null
                            ? kSecondaryGreen.withValues(alpha: 0.5)
                            : borderColor,
                      ),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.local_offer_rounded,
                          size: 18,
                          color: _selectedVoucherTitle != null
                              ? kSecondaryGreen
                              : const Color(0xFFE53E3E),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            _selectedVoucherTitle != null
                                ? '$_selectedVoucherTitle (-Rp ${WalletService.formatRupiah(_voucherDiscount)})'
                                : 'Pakai Voucher Promo',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: _body(
                              _selectedVoucherTitle != null
                                  ? kSecondaryGreen
                                  : textColorPrimary,
                              12.5,
                              FontWeight.bold,
                            ),
                          ),
                        ),
                        Text(
                          _selectedVoucherTitle != null ? 'Ganti' : 'Pilih',
                          style: _body(kSecondaryGreen, 11.5, FontWeight.bold),
                        ),
                        const SizedBox(width: 2),
                        const Icon(
                          Icons.chevron_right_rounded,
                          size: 16,
                          color: kSecondaryGreen,
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 10),

                // ── Payment selector row ──
                GestureDetector(
                  onTap: () => _showPaymentSheet(
                    context,
                    isDark,
                    textColorPrimary,
                    textColorSecondary,
                    cardBg,
                    borderColor,
                  ),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 12,
                    ),
                    decoration: BoxDecoration(
                      color: pmColor.withOpacity(isDark ? 0.12 : 0.07),
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: pmColor.withOpacity(0.3)),
                    ),
                    child: Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(6),
                          decoration: BoxDecoration(
                            color: pmColor,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Icon(
                            pm['icon'] as IconData,
                            color: Colors.white,
                            size: 16,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              pm['label'] as String,
                              style: _body(
                                textColorPrimary,
                                13,
                                FontWeight.bold,
                              ),
                            ),
                            Text(
                              pm['sub'] as String,
                              style: _body(
                                textColorSecondary,
                                11,
                                FontWeight.normal,
                              ),
                            ),
                          ],
                        ),
                        const Spacer(),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: pmColor.withOpacity(0.15),
                            borderRadius: BorderRadius.circular(99),
                          ),
                          child: Row(
                            children: [
                              Text(
                                'Ganti',
                                style: _body(pmColor, 11, FontWeight.bold),
                              ),
                              const SizedBox(width: 4),
                              Icon(
                                Icons.keyboard_arrow_down_rounded,
                                color: pmColor,
                                size: 14,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 16),

                GestureDetector(
                  onTap: _submittingOrder ? null : _handleFindDriver,
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    decoration: BoxDecoration(
                      color: _submittingOrder
                          ? kPrimary.withValues(alpha: 0.65)
                          : kPrimary,
                      borderRadius: BorderRadius.circular(99),
                      boxShadow: [
                        BoxShadow(
                          color: kPrimary.withOpacity(0.4),
                          blurRadius: 16,
                          offset: const Offset(0, 6),
                        ),
                      ],
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        if (_submittingOrder)
                          const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2.2,
                              color: Color(0xFF0F172A),
                            ),
                          )
                        else
                          const Icon(
                            Icons.search_rounded,
                            color: Color(0xFF0F172A),
                            size: 22,
                          ),
                        const SizedBox(width: 8),
                        Text(
                          _submittingOrder ? 'Memproses...' : 'Cari Driver',
                          style: _body(
                            const Color(0xFF0F172A),
                            17,
                            FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _locationField({
    required IconData icon,
    required Color iconColor,
    required String hint,
    required TextEditingController controller,
    required Color inputBg,
    required Color borderColor,
    required Color textColorPrimary,
    required Color textColorSecondary,
    required VoidCallback onTapMapPicker,
  }) {
    return GestureDetector(
      onTap: onTapMapPicker,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
        decoration: BoxDecoration(
          color: inputBg,
          borderRadius: BorderRadius.circular(99),
          border: Border.all(color: borderColor),
        ),
        child: Row(
          children: [
            Icon(icon, color: iconColor, size: 20),
            const SizedBox(width: 12),
            Expanded(
              child: TextField(
                controller: controller,
                readOnly: true,
                onTap: onTapMapPicker,
                decoration: InputDecoration(
                  border: InputBorder.none,
                  hintText: hint,
                  hintStyle: _body(textColorSecondary, 14, FontWeight.w500),
                ),
                style: _body(textColorPrimary, 14, FontWeight.w600),
              ),
            ),
            Icon(
              Icons.map_outlined,
              size: 20,
              color: textColorSecondary,
            ),
          ],
        ),
      ),
    );
  }
}

class _ActiveOrderScreen extends StatefulWidget {
  final String orderId;
  final String pickupAddress;
  final String destinationAddress;
  final String serviceLabel;
  final String fareLabel;
  final int fareAmount;
  final String paymentMethod;
  final LatLng? initialPickupLatLng;
  final LatLng? initialDropoffLatLng;
  final VoidCallback onBack;
  final VoidCallback onShowHistory;

  const _ActiveOrderScreen({
    this.orderId = '',
    this.pickupAddress = 'Fakultas Teknik USU',
    this.destinationAddress = 'Gedung Biro Rektor USU',
    this.serviceLabel = 'GasRide',
    this.fareLabel = 'Rp 5.000',
    this.fareAmount = 5000,
    this.paymentMethod = 'GasPay',
    this.initialPickupLatLng,
    this.initialDropoffLatLng,
    required this.onBack,
    required this.onShowHistory,
  });

  @override
  State<_ActiveOrderScreen> createState() => _ActiveOrderScreenState();
}

enum _RidePhase { searching, found, otw, pickupArrived, onTrip, arrived }

class _ActiveOrderScreenState extends State<_ActiveOrderScreen>
    with SingleTickerProviderStateMixin {
  final MapController _mapController = MapController();
  late AnimationController _pulseController;
  late Animation<double> _pulseAnimation;

  late LatLng _pickupLatLng;
  late LatLng _dropoffLatLng;
  late LatLng _driverLatLng;
  double _driverHeading = 0.0;

  GasMapStyle _mapStyle = GasMapStyle.street;
  List<LatLng> _routePoints = [];
  List<LatLng> _simulationPath = [];
  int _simulationIndex = 0;

  // Fase pesanan: mencari driver -> ditemukan -> OTW -> tiba di jemput -> antar -> selesai
  _RidePhase _phase = _RidePhase.searching;
  List<LatLng> _otwPath = [];
  int _otwIndex = 0;
  double _tripDistanceKm = 0.8;
  int _tripEtaMinutes = 3;
  Timer? _phaseTimer;
  Timer? _otwTimer;
  Timer? _escalateTimer;
  Timer? _searchTimeoutTimer;
  int _escalateAttempts = 0;
  static const int _maxEscalateAttempts = 3;
  bool _hasHandledCancel = false;
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _orderSub;
  String _driverId = '';
  String _driverName = 'Driver GasKampus';
  String _driverVehicle = 'Motor Kampus';
  String _driverPlate = '-';
  String _driverRoleLabel = 'Driver Aktif';
  String _dispatchTierLabel = 'Mendeteksi driver terdekat & aktif...';
  String _receiptNumber = '';
  bool _isOneWayOrder = false;
  int _orderBaseFare = 0;
  int _liveFareAmount = 0;
  int _orderPricePerKm = 0;
  int _orderDiscountPercent = 0;
  double _orderDistanceKm = 0.0;
  String get _liveFareLabel => _liveFareAmount > 0
      ? FarePricingService.formatRupiah(_liveFareAmount)
      : widget.fareLabel;
  bool _hasHandledFound = false;
  bool _hasHandledComplete = false;
  DateTime _lastSimSync = DateTime.fromMillisecondsSinceEpoch(0);

  bool _isMapReady = false;
  bool _isSimulating = false;
  bool _hasArrived = false;
  bool _hasDeductedGasPay = false;
  int? _remainingWalletBalance;
  double _distanceKm = 0.8;
  int _etaMinutes = 3;
  Timer? _simulationTimer;

  @override
  void initState() {
    super.initState();
    _liveFareAmount = widget.fareAmount;
    _pickupLatLng =
        widget.initialPickupLatLng ??
        MapRouteService.lastKnownDriverGps?.position ??
        MapRouteService.resolveCoordinate(widget.pickupAddress);
    _dropoffLatLng =
        widget.initialDropoffLatLng ??
        MapRouteService.resolveCoordinate(widget.destinationAddress);
    _driverLatLng = _pickupLatLng;

    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1800),
    )..repeat();
    _pulseAnimation = Tween<double>(begin: 0.9, end: 1.25).animate(
      CurvedAnimation(
        parent: _pulseController,
        curve: Curves.easeInOutSine,
      ),
    );

    _initUserLocationAndRoute();
    // Dengarkan status pesanan real-time dari Firestore (tanpa driver dummy)
    _listenLiveRideOrder();
  }

  void _listenLiveRideOrder() {
    if (widget.orderId.isEmpty || widget.orderId.startsWith('ride_')) return;
    _escalateTimer?.cancel();
    _searchTimeoutTimer?.cancel();
    _escalateAttempts = 0;
    _escalateTimer = Timer.periodic(const Duration(seconds: 15), (timer) {
      if (!mounted || _phase != _RidePhase.searching) {
        timer.cancel();
        return;
      }
      _escalateAttempts++;
      if (_escalateAttempts > _maxEscalateAttempts) {
        timer.cancel();
        return;
      }
      RideDispatchService().escalateIfTimedOut(
        orderId: widget.orderId,
        pickupPos: _pickupLatLng,
      );
    });
    // Batas waktu pencarian 1 menit: jika belum ada driver yang menerima, otomatis batalkan
    _searchTimeoutTimer = Timer(
      const Duration(seconds: RideDispatchService.maxSearchTimeoutSeconds),
      () async {
        if (!mounted || _phase != _RidePhase.searching || _hasHandledFound) {
          return;
        }
        await RideDispatchService().cancelRideOrderByPassenger(
          widget.orderId,
          reason:
              'Waktu pencarian habis (> 1 menit), tidak ada driver yang menerima',
        );
      },
    );
    _orderSub = FirebaseFirestore.instance
        .collection('orders')
        .doc(widget.orderId)
        .snapshots()
        .listen((snap) {
      if (!mounted || !snap.exists) return;
      final data = snap.data() ?? {};
      final status = (data['status'] ?? 'searching').toString();
      final tierLabel = (data['dispatchTierLabel'] ?? '').toString().trim();
      final dId = (data['driverId'] ?? '').toString().trim();
      final dName = (data['driverName'] ?? '').toString().trim();
      final dVeh = (data['driverVehicle'] ?? '').toString().trim();
      final dPlate = (data['driverPlate'] ?? '').toString().trim();
      final dRole = (data['driverRole'] ?? '').toString().trim();
      final dLat = (data['driverLat'] as num?)?.toDouble();
      final dLng = (data['driverLng'] as num?)?.toDouble();
      final dHeading = (data['driverHeading'] as num?)?.toDouble();
      final receiptNo = (data['receiptNumber'] ?? '').toString().trim();
      final matchTier = (data['matchTier'] as num?)?.toInt();
      // Hanya tampilkan One-Way di sisi user SETELAH driver_kampus benar-benar menerima pesanan
      final isOneWay = dId.isNotEmpty &&
          dRole == 'driver_kampus' &&
          (data['isOneWayPromo'] == true || matchTier == 1);
      final liveFare = (data['fareAmount'] as num?)?.toInt();
      final baseFare = (data['baseFareAmount'] as num?)?.toInt() ?? 0;
      final pricePerKm = (data['pricePerKm'] as num?)?.toInt() ??
          FarePricingService.effectiveOneKmPrice;
      final rawDiscountPct = (data['oneWayDiscountPercent'] as num?)?.toInt() ?? 0;
      final discountPct = isOneWay
          ? (rawDiscountPct > 0
              ? rawDiscountPct
              : FarePricingService.oneWayDiscountPercent)
          : 0;
      final orderDist = (data['distanceKm'] as num?)?.toDouble() ?? 0.0;
      final isLocallySimulating =
          _isSimulating || (_otwTimer != null && _otwTimer!.isActive);

      setState(() {
        if (tierLabel.isNotEmpty) _dispatchTierLabel = tierLabel;
        if (dId.isNotEmpty) _driverId = dId;
        if (dName.isNotEmpty) _driverName = dName;
        if (dVeh.isNotEmpty) _driverVehicle = dVeh;
        if (dPlate.isNotEmpty) _driverPlate = dPlate;
        if (receiptNo.isNotEmpty) _receiptNumber = receiptNo;
        _isOneWayOrder = isOneWay;
        if (liveFare != null && liveFare > 0) _liveFareAmount = liveFare;
        if (baseFare > 0) _orderBaseFare = baseFare;
        if (pricePerKm > 0) _orderPricePerKm = pricePerKm;
        if (discountPct > 0) _orderDiscountPercent = discountPct;
        if (orderDist > 0) _orderDistanceKm = orderDist;
        if (dRole == 'driver_kampus') {
          _driverRoleLabel = 'Driver Mahasiswa';
        } else if (dRole == 'driver_umum') {
          _driverRoleLabel = 'Driver Umum';
        }
        if (dLat != null &&
            dLng != null &&
            _phase != _RidePhase.searching &&
            !isLocallySimulating) {
          final remotePos = LatLng(dLat, dLng);
          _driverLatLng = remotePos;
          if (dHeading != null) _driverHeading = dHeading;
          final targetPos =
              (_phase == _RidePhase.onTrip || _phase == _RidePhase.arrived)
                  ? _dropoffLatLng
                  : _pickupLatLng;
          final remKm = math.max(
            0.0,
            MapRouteService.distanceInMeters(remotePos, targetPos) / 1000.0,
          );
          _distanceKm = remKm;
          _etaMinutes = remKm <= 0.05
              ? 0
              : math.max(1, ((remKm / 24.0) * 60.0).ceil());
        }
      });

      if (dLat != null &&
          dLng != null &&
          _phase != _RidePhase.searching &&
          !isLocallySimulating &&
          _isMapReady) {
        try {
          _mapController.move(
            LatLng(dLat, dLng),
            math.max(_mapController.camera.zoom, 15.2),
          );
        } catch (_) {}
      }

      if (status == 'cancelled') {
        if (!_hasHandledCancel) {
          _hasHandledCancel = true;
          _escalateTimer?.cancel();
          _searchTimeoutTimer?.cancel();
          final reason = (data['cancelReason'] ??
                  'Pesanan dibatalkan (tidak ada driver yang tersedia)')
              .toString()
              .trim();
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                widget.paymentMethod == 'GasPay'
                    ? '$reason. Dana GasPay dikembalikan.'
                    : reason,
              ),
              backgroundColor: Colors.orange.shade800,
              behavior: SnackBarBehavior.floating,
            ),
          );
          widget.onBack();
        }
        return;
      }

      if ((status == 'accepted' || status == 'onPickup') && !_hasHandledFound) {
        _hasHandledFound = true;
        _escalateTimer?.cancel();
        _searchTimeoutTimer?.cancel();
        final startPos = (dLat != null && dLng != null)
            ? LatLng(dLat, dLng)
            : LatLng(
                _pickupLatLng.latitude + 0.0045,
                _pickupLatLng.longitude - 0.0032,
              );
        _onDriverFound(driverStartPos: startPos);
      } else if (status == 'arrived' &&
          _phase != _RidePhase.pickupArrived &&
          _phase != _RidePhase.onTrip &&
          _phase != _RidePhase.arrived &&
          !_hasArrived) {
        _otwTimer?.cancel();
        setState(() {
          _phase = _RidePhase.pickupArrived;
          _driverLatLng = _pickupLatLng;
          _distanceKm = 0.0;
          _etaMinutes = 0;
        });
        AppNotificationStore.add(
          title: 'Driver sudah tiba',
          message: '$_driverName menunggu di ${widget.pickupAddress}.',
          icon: Icons.location_on_rounded,
          color: const Color(0xFF64748B),
        );
      } else if (status == 'onTrip' &&
          _phase != _RidePhase.onTrip &&
          _phase != _RidePhase.arrived &&
          !_hasArrived) {
        _otwTimer?.cancel();
        _beginTrip();
      } else if (status == 'completed' && !_hasHandledComplete) {
        _hasHandledComplete = true;
        _otwTimer?.cancel();
        _simulationTimer?.cancel();
        setState(() {
          _isSimulating = false;
          _hasArrived = true;
          _phase = _RidePhase.arrived;
          _driverLatLng = _dropoffLatLng;
          _distanceKm = 0.0;
          _etaMinutes = 0;
        });
        _handleArrivalAndShowPopup();
      }
    });
  }

  String get _phaseTitle {
    switch (_phase) {
      case _RidePhase.searching:
        return 'Mencari driver terdekat...';
      case _RidePhase.found:
        return 'Driver ditemukan!';
      case _RidePhase.otw:
        return 'Driver sedang menuju lokasimu';
      case _RidePhase.pickupArrived:
        return 'Driver sudah tiba di lokasi jemput';
      case _RidePhase.onTrip:
        return 'Driver sedang mengantar ke tujuan';
      case _RidePhase.arrived:
        return 'Perjalanan telah selesai!';
    }
  }

  String get _etaChipLabel {
    switch (_phase) {
      case _RidePhase.searching:
        return 'Mencari';
      case _RidePhase.pickupArrived:
      case _RidePhase.arrived:
        return 'Tiba';
      default:
        return '$_etaMinutes Menit';
    }
  }

  String get _topPillLabel {
    switch (_phase) {
      case _RidePhase.searching:
        return 'Mencari driver...';
      case _RidePhase.found:
        return 'Driver ditemukan';
      case _RidePhase.otw:
        return 'Driver OTW · ${_distanceKm.toStringAsFixed(1)} km';
      case _RidePhase.pickupArrived:
        return 'Driver sudah tiba';
      case _RidePhase.onTrip:
        return '${widget.serviceLabel} · ${_distanceKm.toStringAsFixed(1)} km';
      case _RidePhase.arrived:
        return 'Sampai di Tujuan';
    }
  }

  List<LatLng> get _activePolyline {
    switch (_phase) {
      case _RidePhase.searching:
        return const [];
      case _RidePhase.found:
      case _RidePhase.otw:
        if (_otwPath.length < 2) return const [];
        return _otwPath.sublist(math.min(_otwIndex, _otwPath.length - 1));
      case _RidePhase.pickupArrived:
        return _routePoints;
      case _RidePhase.onTrip:
      case _RidePhase.arrived:
        return _isSimulating && _simulationIndex > 0
            ? _simulationPath.sublist(
                math.min(_simulationIndex, _simulationPath.length - 1),
              )
            : _routePoints;
    }
  }

  /// Fase 2: driver real menyetujui order -> munculkan pop up "driver OTW".
  Future<void> _onDriverFound({LatLng? driverStartPos}) async {
    if (!mounted) return;
    final start =
        driverStartPos ??
        LatLng(
          _pickupLatLng.latitude + 0.0045,
          _pickupLatLng.longitude - 0.0032,
        );
    final res = await MapRouteService.fetchRoadRoute(start, _pickupLatLng);
    if (!mounted) return;
    final dense = MapRouteService.densifyRoutePoints(res.points);
    final path = dense.length >= 2 ? dense : [start, _pickupLatLng];
    setState(() {
      _otwPath = path;
      _otwIndex = 0;
      _driverLatLng = path.first;
      _driverHeading = MapRouteService.calculateBearingDegrees(
        path.first,
        path[1],
      );
      _distanceKm = res.distanceKm;
      _etaMinutes = res.durationMinutes;
      _phase = _RidePhase.found;
    });
    _fitBounds();
    final int effectiveBaseFare = _orderBaseFare > _liveFareAmount
        ? _orderBaseFare
        : _liveFareAmount;
    final int effectivePct = _orderDiscountPercent > 0
        ? _orderDiscountPercent
        : FarePricingService.oneWayDiscountPercent;
    AppNotificationStore.add(
      title: _isOneWayOrder
          ? 'Driver One-Way Ditemukan! (Diskon $effectivePct%)'
          : 'Driver ditemukan',
      message: _isOneWayOrder
          ? '$_driverName ($_driverPlate) searah denganmu! Harga asli ${FarePricingService.formatRupiah(effectiveBaseFare)} → potongan One-Way $effectivePct% → $_liveFareLabel.'
          : '$_driverName ($_driverPlate) sedang OTW ke ${widget.pickupAddress}.',
      icon: _isOneWayOrder ? Icons.bolt_rounded : Icons.two_wheeler_rounded,
      color: _isOneWayOrder ? kSecondaryGreen : const Color(0xFF64748B),
    );
    await _showDriverOtwBottomSheet();
    if (!mounted) return;
    if (_phase == _RidePhase.found) {
      _startOtwPhase();
    }
  }

  Future<void> _showDriverOtwBottomSheet() async {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final sheetBg = isDark ? const Color(0xFF1A2210) : Colors.white;
    final tp = isDark ? Colors.white : const Color(0xFF0F172A);
    final ts = isDark ? Colors.white70 : const Color(0xFF64748B);

    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (ctx) {
        // Tutup otomatis agar fase OTW langsung berjalan
        Timer(const Duration(milliseconds: 3800), () {
          if (ctx.mounted) Navigator.of(ctx).pop();
        });
        return Container(
          padding: EdgeInsets.fromLTRB(
            24,
            14,
            24,
            MediaQuery.of(ctx).padding.bottom + 24,
          ),
          decoration: BoxDecoration(
            color: sheetBg,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 44,
                height: 5,
                decoration: BoxDecoration(
                  color: isDark ? Colors.white24 : Colors.black12,
                  borderRadius: BorderRadius.circular(99),
                ),
              ),
              const SizedBox(height: 22),
              const Icon(
                Icons.two_wheeler_rounded,
                color: kSecondaryGreen,
                size: 52,
              ),
              const SizedBox(height: 12),
              Text(
                _isOneWayOrder
                    ? 'Driver One-Way Ditemukan!'
                    : 'Driver Ditemukan!',
                textAlign: TextAlign.center,
                style: _body(tp, 20, FontWeight.bold),
              ),
              const SizedBox(height: 6),
              Text(
                _isOneWayOrder
                    ? 'Kamu dapat driver mahasiswa searah (One-Way)! Nikmati potongan harga langsung.'
                    : 'Tunggu sebentar ya, driver lagi OTW ke lokasi penjemputan kamu.',
                textAlign: TextAlign.center,
                style: _body(ts, 14, FontWeight.w500, h: 1.4),
              ),
              if (_isOneWayOrder) ...[
                const SizedBox(height: 14),
                OneWayFareBreakdownCard(
                  baseFare: _orderBaseFare > _liveFareAmount
                      ? _orderBaseFare
                      : _liveFareAmount,
                  finalFare: _liveFareAmount,
                  pricePerKm: _orderPricePerKm > 0
                      ? _orderPricePerKm
                      : FarePricingService.effectiveOneKmPrice,
                  distanceKm: _orderDistanceKm > 0
                      ? _orderDistanceKm
                      : _tripDistanceKm,
                  discountPercent: _orderDiscountPercent > 0
                      ? _orderDiscountPercent
                      : FarePricingService.oneWayDiscountPercent,
                  badgeSubtitle: 'Driver Searah',
                ),
              ],
              const SizedBox(height: 16),
              Row(
                children: [
                  Icon(Icons.person_rounded, color: tp, size: 30),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _driverName,
                          style: _body(tp, 14.5, FontWeight.bold),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '$_driverVehicle • $_driverPlate',
                          style: _body(ts, 12, FontWeight.w600),
                        ),
                      ],
                    ),
                  ),
                  Text(
                    _liveFareLabel,
                    style: _body(
                      _isOneWayOrder ? kSecondaryGreen : tp,
                      15,
                      FontWeight.w800,
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }

  void _syncSimLocationToOrder(
    LatLng pos,
    double heading, {
    bool force = false,
  }) {
    if (widget.orderId.isEmpty || widget.orderId.startsWith('ride_')) return;
    final now = DateTime.now();
    if (!force && now.difference(_lastSimSync).inMilliseconds < 900) return;
    _lastSimSync = now;
    FirebaseFirestore.instance
        .collection('orders')
        .doc(widget.orderId)
        .set({
          'driverLat': pos.latitude,
          'driverLng': pos.longitude,
          'driverHeading': heading,
          'driverLocUpdatedAt': now.toIso8601String(),
        }, SetOptions(merge: true))
        .catchError((_) {});
  }

  /// Fase 3: driver bergerak menuju titik jemput.
  void _startOtwPhase() {
    setState(() => _phase = _RidePhase.otw);
    _fitBounds();
    _otwTimer?.cancel();
    _otwTimer = Timer.periodic(const Duration(milliseconds: 420), (_) {
      if (!mounted) return;
      if (_otwIndex >= _otwPath.length - 1) {
        _otwTimer?.cancel();
        setState(() {
          _phase = _RidePhase.pickupArrived;
          _driverLatLng = _pickupLatLng;
          _distanceKm = 0.0;
          _etaMinutes = 0;
        });
        _syncSimLocationToOrder(_pickupLatLng, _driverHeading, force: true);
        AppNotificationStore.add(
          title: 'Driver sudah tiba',
          message: '$_driverName menunggu di ${widget.pickupAddress}.',
          icon: Icons.location_on_rounded,
          color: const Color(0xFF64748B),
        );
        return;
      }

      final step = math.min(2, _otwPath.length - 1 - _otwIndex);
      final current = _otwPath[_otwIndex];
      final next = _otwPath[_otwIndex + step];
      final remainingKm = math.max(
        0.0,
        MapRouteService.distanceInMeters(next, _pickupLatLng) / 1000.0,
      );
      final remainingEta = remainingKm <= 0.05
          ? 0
          : math.max(1, ((remainingKm / 24.0) * 60.0).ceil());

      final heading = MapRouteService.calculateBearingDegrees(current, next);
      setState(() {
        _otwIndex += step;
        _driverLatLng = next;
        _driverHeading = heading;
        _distanceKm = remainingKm;
        _etaMinutes = remainingEta;
      });
      _syncSimLocationToOrder(next, heading);

      if (_isMapReady) {
        _mapController.move(next, math.max(_mapController.camera.zoom, 15.4));
      }
    });
  }

  /// Fase 4: setelah driver sampai di titik jemput, simulasi antar baru aktif.
  void _beginTrip() {
    if (!mounted) return;
    if (_simulationPath.length < 2) {
      _phaseTimer = Timer(const Duration(milliseconds: 800), _beginTrip);
      return;
    }
    setState(() {
      _phase = _RidePhase.onTrip;
      _simulationIndex = 0;
      _driverLatLng = _simulationPath.first;
      _driverHeading = MapRouteService.calculateBearingDegrees(
        _simulationPath.first,
        _simulationPath[1],
      );
      _distanceKm = _tripDistanceKm;
      _etaMinutes = _tripEtaMinutes;
    });
    _fitBounds();
    _toggleSimulation();
  }

  void _onManualSimulationToggle() {
    if (_phase == _RidePhase.onTrip) _toggleSimulation();
  }

  Future<void> _promptAndCancelOrder() async {
    final reason = await showCancelReasonSheet(
      context,
      title: 'Batalkan Pesanan Antar?',
      subtitle: 'Pilih alasan kenapa kamu membatalkan pesanan ini:',
    );
    if (reason == null || !mounted) return;

    bool refunded = false;
    if (widget.orderId.isNotEmpty && !widget.orderId.startsWith('ride_')) {
      refunded = await RideDispatchService().cancelRideOrderByPassenger(
        widget.orderId,
        reason: reason,
      );
    }
    if (!mounted) return;
    AppNotificationStore.add(
      title: 'Pesanan Antar Dibatalkan',
      message: refunded
          ? 'Alasan: $reason. Dana ${widget.fareLabel} telah dikembalikan ke saldo GasPay.'
          : 'Alasan: $reason.',
      icon: Icons.cancel_rounded,
      color: Colors.redAccent,
    );
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          refunded
              ? 'Pesanan dibatalkan ($reason). Dana ${widget.fareLabel} dikembalikan ke GasPay.'
              : 'Pesanan dibatalkan · Alasan: $reason',
        ),
        backgroundColor: refunded ? Colors.green : Colors.redAccent,
        behavior: SnackBarBehavior.floating,
      ),
    );
    widget.onBack();
  }

  Widget _buildSearchingPanel(Color tp, Color ts) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          height: 150,
          child: AnimatedBuilder(
            animation: _pulseController,
            builder: (_, _) {
              Widget ring(double offset) {
                final t = (_pulseController.value + offset) % 1.0;
                return Container(
                  width: 40 + 110 * t,
                  height: 40 + 110 * t,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: kSecondaryGreen.withValues(alpha: (1 - t) * 0.7),
                      width: 2,
                    ),
                  ),
                );
              }

              return Stack(
                alignment: Alignment.center,
                children: [
                  ring(0.0),
                  ring(0.33),
                  ring(0.66),
                  const GasMoodFace(mood: GasMood.happy, size: 46),
                ],
              );
            },
          ),
        ),
        const SizedBox(height: 6),
        Text(
          'Mencari driver terdekat...',
          style: _body(tp, 17, FontWeight.bold),
        ),
        const SizedBox(height: 4),
        Text(
          '$_dispatchTierLabel · Menunggu driver menyetujui pesanan di sekitar ${widget.pickupAddress}',
          textAlign: TextAlign.center,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: _body(ts, 12.5, FontWeight.w500, h: 1.35),
        ),
        const SizedBox(height: 10),
        TextButton(
          onPressed: _promptAndCancelOrder,
          child: Text(
            'Batalkan pesanan',
            style: _body(Colors.redAccent, 13, FontWeight.bold),
          ),
        ),
      ],
    );
  }

  Future<void> _initUserLocationAndRoute() async {
    if (widget.initialPickupLatLng == null) {
      final gps = await MapRouteService.getCurrentDriverPosition(
        campusFallback: MapRouteService.resolveCoordinate(widget.pickupAddress),
      );
      if (!mounted) return;
      _pickupLatLng = gps.position;
    }
    if (widget.initialDropoffLatLng == null) {
      final resolvedDest = await MapRouteService.searchOrResolveCoordinate(
        widget.destinationAddress,
        nearPos: _pickupLatLng,
      );
      if (!mounted) return;
      _dropoffLatLng = resolvedDest;
    }
    setState(() {});
    await _loadRoute();
  }

  Future<void> _loadRoute() async {
    final res = await MapRouteService.fetchRoadRoute(
      _pickupLatLng,
      _dropoffLatLng,
    );
    if (!mounted) return;
    final densified = MapRouteService.densifyRoutePoints(res.points);

    setState(() {
      _routePoints = res.points;
      _simulationPath = densified;
      _simulationIndex = 0;
      _tripDistanceKm = res.distanceKm;
      _tripEtaMinutes = res.durationMinutes;
    });
    _fitBounds();
  }

  void _toggleSimulation() {
    if (_isSimulating) {
      _simulationTimer?.cancel();
      setState(() => _isSimulating = false);
      return;
    }

    if (_hasArrived ||
        _phase == _RidePhase.arrived ||
        _simulationPath.length < 2 ||
        _simulationIndex >= _simulationPath.length - 1) {
      return;
    }

    setState(() => _isSimulating = true);
    _simulationTimer?.cancel();
    _simulationTimer = Timer.periodic(const Duration(milliseconds: 450), (_) {
      if (!mounted) return;
      if (_simulationIndex >= _simulationPath.length - 1) {
        _simulationTimer?.cancel();
        setState(() {
          _isSimulating = false;
          _hasArrived = true;
          _phase = _RidePhase.arrived;
          _driverLatLng = _dropoffLatLng;
          _distanceKm = 0.0;
          _etaMinutes = 0;
        });
        _syncSimLocationToOrder(_dropoffLatLng, _driverHeading, force: true);
        _handleArrivalAndShowPopup();
        return;
      }

      final current = _simulationPath[_simulationIndex];
      final next = _simulationPath[_simulationIndex + 1];
      final bearing = MapRouteService.calculateBearingDegrees(current, next);
      final remainingMeters = MapRouteService.distanceInMeters(
        next,
        _dropoffLatLng,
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
      _syncSimLocationToOrder(next, bearing);

      if (_isMapReady) {
        final targetZoom = math.max(_mapController.camera.zoom, 15.4);
        _mapController.move(next, targetZoom);
      }
    });
  }

  Future<void> _handleArrivalAndShowPopup() async {
    // Jika metode pembayaran GasPay, pastikan tidak dipotong dua kali:
    // cek `walletCharged` di dokumen order. Jika sudah terpotong saat pesan / selesai,
    // cukup baca sisa saldo live dari `wallets/{uid}`.
    if (widget.paymentMethod == 'GasPay' && !_hasDeductedGasPay) {
      _hasDeductedGasPay = true;
      try {
        final uid = FirebaseAuth.instance.currentUser?.uid;
        if (uid != null) {
          final db = FirebaseFirestore.instance;
          bool alreadyCharged = false;
          if (widget.orderId.isNotEmpty && !widget.orderId.startsWith('ride_')) {
            final orderSnap =
                await db.collection('orders').doc(widget.orderId).get();
            alreadyCharged = orderSnap.data()?['walletCharged'] == true;
          }

          if (alreadyCharged) {
            final wSnap = await db.collection('wallets').doc(uid).get();
            final liveBal = (wSnap.data()?['balance'] as num?)?.toInt() ?? 0;
            if (mounted) setState(() => _remainingWalletBalance = liveBal);
          } else if (widget.fareAmount > 0) {
            final newBal = await WalletService().payOrder(
              uid: uid,
              amount: widget.fareAmount,
              relatedOrderId: widget.orderId,
              description:
                  'Pembayaran ${widget.serviceLabel} ke ${widget.destinationAddress}',
            );
            if (widget.orderId.isNotEmpty && !widget.orderId.startsWith('ride_')) {
              await db.collection('orders').doc(widget.orderId).set({
                'walletCharged': true,
                'paymentStatus': 'paid',
              }, SetOptions(merge: true));
            }
            if (mounted) setState(() => _remainingWalletBalance = newBal);
          }
        }
      } catch (_) {}
    }

    if (!mounted) return;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final dialogBg = isDark ? const Color(0xFF1A2210) : Colors.white;
    final tp = isDark ? Colors.white : const Color(0xFF0F172A);
    final ts = isDark ? Colors.white70 : const Color(0xFF64748B);
    final borderCol = isDark ? const Color(0xFF2A3518) : const Color(0xFFE2E8F0);

    // Rating bersifat opsional (3 wajah logo GasKampus, tanpa teks)
    GasMood? selectedMood;
    final ratingNoteCtrl = TextEditingController();

    await showDialog<void>(
      context: context,
      barrierDismissible: true,
      builder: (dlgCtx) {
        return StatefulBuilder(
          builder: (ctx, setDialog) {
            return Dialog(
              backgroundColor: dialogBg,
              insetPadding: const EdgeInsets.symmetric(horizontal: 24),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(26),
              ),
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(24, 24, 24, 20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.check_circle_rounded,
                      color: kSecondaryGreen,
                      size: 46,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'Anda Telah Diantar Sampai ke Tujuan!',
                      textAlign: TextAlign.center,
                      style: _body(tp, 18, FontWeight.bold, h: 1.3),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${widget.pickupAddress} → ${widget.destinationAddress}',
                      textAlign: TextAlign.center,
                      style: _body(ts, 12.5, FontWeight.w500),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 16),

                    if (widget.paymentMethod == 'QRIS') ...[
                      Text(
                        'Scan QRIS di bawah ini untuk membayar:',
                        textAlign: TextAlign.center,
                        style: _body(ts, 12.5, FontWeight.w500),
                      ),
                      const SizedBox(height: 12),
                      _buildQrisCodeBox(widget.fareLabel),
                      const SizedBox(height: 10),
                      Text(
                        'Total Tagihan: ${widget.fareLabel}',
                        style: _body(tp, 16, FontWeight.bold),
                      ),
                    ] else if (widget.paymentMethod == 'GasPay') ...[
                      Text(
                        'Terpotong otomatis dari saldo GasPay',
                        textAlign: TextAlign.center,
                        style: _body(ts, 13, FontWeight.w600),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        '- ${widget.fareLabel}',
                        style: _body(tp, 24, FontWeight.bold),
                      ),
                      if (_remainingWalletBalance != null) ...[
                        const SizedBox(height: 4),
                        Text(
                          'Sisa saldo: Rp ${WalletService.formatRupiah(_remainingWalletBalance!)}',
                          style: _body(ts, 12, FontWeight.w500),
                        ),
                      ],
                    ] else ...[
                      Text(
                        'Bayarlah ke driver sesuai harga:',
                        textAlign: TextAlign.center,
                        style: _body(ts, 13, FontWeight.w600),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        widget.fareLabel,
                        style: _body(tp, 26, FontWeight.bold),
                      ),
                    ],

                    const SizedBox(height: 18),
                    Divider(color: borderCol, height: 1),
                    const SizedBox(height: 16),

                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      children: GasMood.values.map((m) {
                        final isSelected = selectedMood == m;
                        return GestureDetector(
                          onTap: () => setDialog(
                            () => selectedMood = isSelected ? null : m,
                          ),
                          behavior: HitTestBehavior.opaque,
                          child: AnimatedScale(
                            scale: isSelected ? 1.18 : 0.94,
                            duration: const Duration(milliseconds: 180),
                            curve: Curves.easeOutBack,
                            child: Padding(
                              padding: const EdgeInsets.all(4),
                              child: GasMoodFace(
                                mood: m,
                                size: 58,
                                active: selectedMood == null || isSelected,
                              ),
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                    if (selectedMood != null) ...[
                      const SizedBox(height: 14),
                      TextField(
                        controller: ratingNoteCtrl,
                        maxLines: 2,
                        style: _body(tp, 13, FontWeight.w500),
                        decoration: InputDecoration(
                          hintText: 'Catatan untuk driver (opsional)',
                          hintStyle: _body(ts, 12.5, FontWeight.normal),
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 10,
                          ),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(14),
                            borderSide: BorderSide(color: borderCol),
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(14),
                            borderSide: BorderSide(color: borderCol),
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(14),
                            borderSide: const BorderSide(
                              color: kSecondaryGreen,
                              width: 1.4,
                            ),
                          ),
                        ),
                      ),
                    ],

                    const SizedBox(height: 18),
                    SizedBox(
                      width: double.infinity,
                      height: 48,
                      child: ElevatedButton(
                        onPressed: () => Navigator.pop(dlgCtx),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: kPrimary,
                          foregroundColor: const Color(0xFF0F172A),
                          elevation: 0,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(99),
                          ),
                        ),
                        child: const Text(
                          'Selesai',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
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

    // Dialog ditutup (lewat tombol Selesai maupun ketuk di luar kotak).
    // Rating hanya disimpan bila pengguna memilih.
    if (selectedMood != null) {
      _saveDriverRating(selectedMood!.name, ratingNoteCtrl.text.trim());
    }

    if (!mounted) return;
    _openPaymentSuccess();
  }

  Future<void> _saveDriverRating(String moodId, String note) async {
    final score = RatingService.moodToScore(moodId);
    try {
      String targetDriverId = _driverId.trim();
      if (targetDriverId.isEmpty &&
          widget.orderId.isNotEmpty &&
          !widget.orderId.startsWith('ride_')) {
        final orderSnap = await FirebaseFirestore.instance
            .collection('orders')
            .doc(widget.orderId)
            .get();
        targetDriverId = (orderSnap.data()?['driverId'] ?? '').toString().trim();
      }
      if (targetDriverId.isNotEmpty) {
        await RatingService().rateUser(
          targetUid: targetDriverId,
          score: score,
          orderId: widget.orderId,
          raterRole: 'mahasiswa',
          note: note,
        );
      }
      await FirebaseFirestore.instance
          .collection('driver_ratings')
          .add({
            'orderId': widget.orderId,
            'passengerId': FirebaseAuth.instance.currentUser?.uid,
            'driverId': targetDriverId,
            'driverName': _driverName,
            'mood': moodId,
            'rating': score,
            'note': note,
            'serviceLabel': widget.serviceLabel,
            'fareLabel': widget.fareLabel,
            'paymentMethod': widget.paymentMethod,
            'createdAt': DateTime.now().toIso8601String(),
          })
          .timeout(const Duration(seconds: 4));
    } catch (_) {}
  }

  void _openPaymentSuccess() {
    final method = widget.paymentMethod;
    if (_receiptNumber.isEmpty) {
      _receiptNumber = generateReceiptNumber();
      if (widget.orderId.isNotEmpty && !widget.orderId.startsWith('ride_')) {
        FirebaseFirestore.instance
            .collection('orders')
            .doc(widget.orderId)
            .set({'receiptNumber': _receiptNumber}, SetOptions(merge: true))
            .catchError((_) {});
      }
    }
    AppNotificationStore.add(
      title: 'Pembayaran berhasil',
      message:
          '${widget.serviceLabel} ke ${widget.destinationAddress} • ${widget.fareLabel} via $method',
      icon: Icons.receipt_long_rounded,
      color: const Color(0xFF64748B),
    );
    Navigator.of(context).push(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => PaymentSuccessScreen(
          receiverName: 'GasKampus ${widget.serviceLabel}',
          receiverSub: '$_driverRoleLabel · $_driverName • $_driverPlate',
          amountLabel: _liveFareLabel,
          receiptNumber: _receiptNumber,
          details: [
            MapEntry(
              'Metode',
              method == 'Tunai' ? 'Tunai ke driver' : method,
            ),
            MapEntry('Dari', widget.pickupAddress),
            MapEntry('Tujuan', widget.destinationAddress),
            if (method == 'GasPay' && _remainingWalletBalance != null)
              MapEntry(
                'Sisa saldo',
                'Rp ${WalletService.formatRupiah(_remainingWalletBalance!)}',
              ),
          ],
          onDone: widget.onShowHistory,
        ),
      ),
    );
  }

  Widget _buildQrisCodeBox(String fareLabel) {
    // Representasi matriks QR Code 11x11 yang rapi & realistis untuk pembayaran QRIS
    const List<List<int>> qrMatrix = [
      [1, 1, 1, 0, 1, 0, 1, 0, 1, 1, 1],
      [1, 0, 1, 0, 0, 1, 1, 0, 1, 0, 1],
      [1, 1, 1, 0, 1, 1, 0, 0, 1, 1, 1],
      [0, 0, 0, 0, 1, 0, 1, 0, 0, 0, 0],
      [1, 0, 1, 1, 0, 1, 1, 1, 0, 1, 1],
      [0, 1, 1, 0, 1, 1, 0, 1, 1, 0, 1],
      [1, 1, 0, 1, 0, 0, 1, 0, 1, 1, 0],
      [0, 0, 0, 0, 1, 1, 0, 1, 0, 1, 1],
      [1, 1, 1, 0, 0, 1, 1, 0, 1, 0, 0],
      [1, 0, 1, 0, 1, 0, 1, 1, 0, 1, 1],
      [1, 1, 1, 0, 1, 1, 0, 1, 1, 0, 1],
    ];

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFFE2E8F0), width: 1.5),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text(
            'QRIS · GASKAMPUS USU',
            style: TextStyle(
              color: Color(0xFF0F172A),
              fontSize: 12,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.8,
            ),
          ),
          const SizedBox(height: 10),
          SizedBox(
            width: 154,
            height: 154,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: qrMatrix.map((row) {
                return Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: row.map((cell) {
                    return Container(
                      width: 12,
                      height: 12,
                      decoration: BoxDecoration(
                        color: cell == 1
                            ? const Color(0xFF0F172A)
                            : Colors.white,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    );
                  }).toList(),
                );
              }).toList(),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'NMID: ID1026000USU • $fareLabel',
            style: const TextStyle(
              color: Color(0xFF64748B),
              fontSize: 10.5,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }

  void _cycleMapStyle() {
    const styles = GasMapStyle.values;
    final nextIdx = (styles.indexOf(_mapStyle) + 1) % styles.length;
    setState(() => _mapStyle = styles[nextIdx]);
  }

  void _fitBounds() {
    if (!_isMapReady) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_isMapReady) return;
      try {
        final bounds = LatLngBounds.fromPoints([
          _pickupLatLng,
          _dropoffLatLng,
          _driverLatLng,
          ..._routePoints,
        ]);
        _mapController.fitCamera(
          CameraFit.bounds(
            bounds: bounds,
            padding: const EdgeInsets.fromLTRB(48, 110, 64, 310),
            maxZoom: 16.8,
          ),
        );
      } catch (_) {}
    });
  }

  @override
  void dispose() {
    _orderSub?.cancel();
    _escalateTimer?.cancel();
    _searchTimeoutTimer?.cancel();
    _simulationTimer?.cancel();
    _phaseTimer?.cancel();
    _otwTimer?.cancel();
    _pulseController.dispose();
    _mapController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final textColorPrimary = isDark ? Colors.white : const Color(0xFF0F172A);
    final textColorSecondary = isDark
        ? Colors.white70
        : const Color(0xFF64748B);
    final cardColor = isDark ? const Color(0xFF181E10) : Colors.white;

    final remainingRoute = _activePolyline;

    return Scaffold(
      backgroundColor: isDark ? kBgDark : kBgLight,
      body: SizedBox.expand(
        child: Stack(
          fit: StackFit.expand,
          children: [
            Positioned.fill(
              child: GasKampusLiveMap(
                mapController: _mapController,
                mapStyle: _mapStyle,
                initialCenter: _pickupLatLng,
                initialZoom: 15.4,
                onMapReady: () {
                  _isMapReady = true;
                  _fitBounds();
                },
                polylines: [
                  if (remainingRoute.length >= 2)
                    Polyline(
                      points: remainingRoute,
                      color: kPrimary,
                      strokeWidth: 6.0,
                      borderStrokeWidth: 2.0,
                      borderColor: kBgDark,
                    ),
                ],
                markers: [
                  MapRouteService.buildPlacePinMarker(
                    point: _pickupLatLng,
                    label: 'Jemput · ${widget.pickupAddress}',
                    color: kSecondaryGreen,
                    icon: Icons.person_pin_circle_rounded,
                  ),
                  MapRouteService.buildPlacePinMarker(
                    point: _dropoffLatLng,
                    label: 'Tujuan · ${widget.destinationAddress}',
                    color: Colors.redAccent,
                    icon: Icons.flag_rounded,
                  ),
                  if (_phase == _RidePhase.searching)
                    Marker(
                      point: _pickupLatLng,
                      width: 240,
                      height: 240,
                      child: IgnorePointer(
                        child: AnimatedBuilder(
                          animation: _pulseController,
                          builder: (_, _) {
                            Widget ring(double offset) {
                              final t = (_pulseController.value + offset) % 1.0;
                              return Container(
                                width: 40 + 190 * t,
                                height: 40 + 190 * t,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: kSecondaryGreen.withValues(
                                    alpha: (1 - t) * 0.16,
                                  ),
                                  border: Border.all(
                                    color: kSecondaryGreen.withValues(
                                      alpha: (1 - t) * 0.7,
                                    ),
                                    width: 2,
                                  ),
                                ),
                              );
                            }

                            return Stack(
                              alignment: Alignment.center,
                              children: [ring(0.0), ring(0.5)],
                            );
                          },
                        ),
                      ),
                    ),
                  if (_phase != _RidePhase.searching)
                    MapRouteService.buildDriverMotorMarker(
                      point: _driverLatLng,
                      headingDegrees: _driverHeading,
                      pulseAnimation: _pulseAnimation,
                    ),
                ],
              ),
            ),
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: Container(
                padding: EdgeInsets.fromLTRB(
                  16,
                  MediaQuery.of(context).padding.top + 16,
                  16,
                  16,
                ),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      (isDark ? Colors.black : Colors.white).withOpacity(0.82),
                      Colors.transparent,
                    ],
                  ),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    _floatingIcon(
                      Icons.arrow_back_rounded,
                      isDark,
                      onTap: widget.onBack,
                    ),
                    Expanded(
                      child: Center(
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: isDark
                                ? const Color(0xFF181E10)
                                : Colors.white,
                            borderRadius: BorderRadius.circular(99),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withOpacity(0.1),
                                blurRadius: 8,
                                offset: const Offset(0, 2),
                              ),
                            ],
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                _hasArrived
                                    ? Icons.check_circle_rounded
                                    : Icons.navigation_rounded,
                                color: _hasArrived ? Colors.green : kPrimary,
                                size: 16,
                              ),
                              const SizedBox(width: 6),
                              Flexible(
                                child: Text(
                                  _topPillLabel,
                                  style: _body(
                                    textColorPrimary,
                                    13,
                                    FontWeight.bold,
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
                    _floatingIcon(
                      Icons.receipt_long_rounded,
                      isDark,
                      onTap: widget.onShowHistory,
                    ),
                  ],
                ),
              ),
            ),

            // Kontrol Peta + Bottom Sheet Info Card
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(right: 16, bottom: 12),
                    child: GasKampusMapControls(
                      currentStyle: _mapStyle,
                      isSimulating: _isSimulating,
                      onToggleSimulation: _onManualSimulationToggle,
                      onCycleStyle: _cycleMapStyle,
                      onFitRoute: _fitBounds,
                      onZoomIn: () {
                        if (!_isMapReady) return;
                        _mapController.move(
                          _mapController.camera.center,
                          math.min(19.0, _mapController.camera.zoom + 1.0),
                        );
                      },
                      onZoomOut: () {
                        if (!_isMapReady) return;
                        _mapController.move(
                          _mapController.camera.center,
                          math.max(11.0, _mapController.camera.zoom - 1.0),
                        );
                      },
                    ),
                  ),
                  Container(
                    decoration: BoxDecoration(
                      color: cardColor,
                      borderRadius: const BorderRadius.vertical(
                        top: Radius.circular(24),
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withOpacity(0.12),
                          blurRadius: 30,
                          offset: const Offset(0, -8),
                        ),
                      ],
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const SizedBox(height: 12),
                        Container(
                          width: 48,
                          height: 6,
                          decoration: BoxDecoration(
                            color: isDark ? Colors.white30 : Colors.black12,
                            borderRadius: BorderRadius.circular(99),
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(24, 18, 24, 24),
                          child: _phase == _RidePhase.searching
                              ? _buildSearchingPanel(
                                  textColorPrimary,
                                  textColorSecondary,
                                )
                              : Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          _phaseTitle,
                                          style: _body(
                                            textColorPrimary,
                                            17,
                                            FontWeight.bold,
                                          ),
                                        ),
                                        const SizedBox(height: 4),
                                        Text(
                                          '${widget.pickupAddress} → ${widget.destinationAddress}',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: _body(
                                            textColorSecondary,
                                            12.5,
                                            FontWeight.w500,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 12,
                                      vertical: 6,
                                    ),
                                    decoration: BoxDecoration(
                                      color: kPrimary.withOpacity(0.2),
                                      borderRadius: BorderRadius.circular(99),
                                    ),
                                    child: Text(
                                      _etaChipLabel,
                                      style: _body(
                                        textColorPrimary,
                                        13,
                                        FontWeight.bold,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 16),
                              Container(
                                padding: const EdgeInsets.all(14),
                                decoration: BoxDecoration(
                                  color: isDark
                                      ? const Color(0xFF232A18)
                                      : const Color(0xFFF8FAFC),
                                  borderRadius: BorderRadius.circular(16),
                                ),
                                child: Row(
                                  children: [
                                    SizedBox(
                                      width: 52,
                                      height: 52,
                                      child: Stack(
                                        children: [
                                          Container(
                                            decoration: BoxDecoration(
                                              shape: BoxShape.circle,
                                              color: kPrimary.withOpacity(0.18),
                                              border: Border.all(
                                                color: cardColor,
                                                width: 2,
                                              ),
                                            ),
                                            child: const Center(
                                              child: Icon(
                                                Icons.person_rounded,
                                                color: Colors.black87,
                                                size: 28,
                                              ),
                                            ),
                                          ),
                                          Positioned(
                                            bottom: 0,
                                            right: 0,
                                            child: Container(
                                              padding: const EdgeInsets.all(2),
                                              decoration: BoxDecoration(
                                                color: cardColor,
                                                shape: BoxShape.circle,
                                              ),
                                              child: const Icon(
                                                Icons.star_rounded,
                                                color: Colors.amber,
                                                size: 14,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(width: 14),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Row(
                                            children: [
                                              Text(
                                                _driverName,
                                                style: _body(
                                                  textColorPrimary,
                                                  15,
                                                  FontWeight.bold,
                                                ),
                                              ),
                                              const SizedBox(width: 6),
                                              Text(
                                                '• $_driverRoleLabel',
                                                style: _body(
                                                  textColorPrimary,
                                                  12.5,
                                                  FontWeight.w600,
                                                ),
                                              ),
                                            ],
                                          ),
                                          const SizedBox(height: 3),
                                          Text(
                                            '$_driverPlate · ${widget.fareLabel}',
                                            style: TextStyle(
                                              color: textColorSecondary,
                                              fontSize: 12.5,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    GestureDetector(
                                      onTap: () {
                                        MapRouteService
                                            .openGoogleMapsNavigation(
                                              origin: _pickupLatLng,
                                              destination: _dropoffLatLng,
                                            );
                                      },
                                      child: _actionBtn(
                                        Icons.directions_rounded,
                                        kSecondaryGreen,
                                        isDark,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 14),
                              Row(
                                children: [
                                  Expanded(
                                    child: InkWell(
                                      onTap: _phase == _RidePhase.onTrip
                                          ? _toggleSimulation
                                          : null,
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(
                                          vertical: 14,
                                        ),
                                        decoration: BoxDecoration(
                                          color: kPrimary,
                                          borderRadius: BorderRadius.circular(
                                            99,
                                          ),
                                        ),
                                        child: Row(
                                          mainAxisAlignment:
                                              MainAxisAlignment.center,
                                          children: [
                                            Icon(
                                              _isSimulating
                                                  ? Icons.pause_rounded
                                                  : Icons.two_wheeler_rounded,
                                              color: Colors.black87,
                                              size: 20,
                                            ),
                                            const SizedBox(width: 8),
                                            Text(
                                              _phase == _RidePhase.onTrip
                                                  ? (_isSimulating
                                                        ? 'Jeda Perjalanan'
                                                        : 'Lanjutkan Perjalanan')
                                                  : (_phase == _RidePhase.arrived
                                                        ? 'Perjalanan Selesai'
                                                        : (_phase ==
                                                                  _RidePhase
                                                                      .pickupArrived
                                                              ? 'Driver Tiba, Berangkat...'
                                                              : 'Driver Menuju Lokasimu...')),
                                              style: _body(
                                                Colors.black87,
                                                14,
                                                FontWeight.bold,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              if (_phase == _RidePhase.found ||
                                  _phase == _RidePhase.otw ||
                                  _phase == _RidePhase.pickupArrived) ...[
                                const SizedBox(height: 6),
                                Center(
                                  child: TextButton(
                                    onPressed: _promptAndCancelOrder,
                                    child: Text(
                                      'Batalkan pesanan',
                                      style: _body(
                                        Colors.redAccent,
                                        12.5,
                                        FontWeight.bold,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                              SizedBox(
                                height:
                                    MediaQuery.of(context).padding.bottom + 8,
                              ),
                            ],
                          ),
                        ),
                      ],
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

  Widget _floatingIcon(
    IconData icon,
    bool isDark, {
    Color? iconColor,
    VoidCallback? onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF181E10) : Colors.white,
          shape: BoxShape.circle,
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.1),
              blurRadius: 10,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Icon(
          icon,
          color:
              iconColor ?? (isDark ? Colors.white70 : const Color(0xFF334155)),
          size: 24,
        ),
      ),
    );
  }

  Widget _actionBtn(IconData icon, Color color, bool isDark) {
    return Container(
      width: 40,
      height: 40,
      decoration: BoxDecoration(
        color: color.withOpacity(0.1),
        shape: BoxShape.circle,
        border: Border.all(color: color.withOpacity(isDark ? 0.3 : 0.2)),
      ),
      child: Icon(icon, color: color, size: 20),
    );
  }
}

class _RiwayatScreen extends StatefulWidget {
  final TabController tabController;
  final VoidCallback onBack;
  final ValueChanged<_ServiceOrderData>? onOpenActiveRide;

  const _RiwayatScreen({
    required this.tabController,
    required this.onBack,
    this.onOpenActiveRide,
  });

  @override
  State<_RiwayatScreen> createState() => _RiwayatScreenState();
}

class _RiwayatScreenState extends State<_RiwayatScreen> {
  int _selectedTab = 0;
  bool _isDeletingAll = false;
  Stream<QuerySnapshot<Map<String, dynamic>>>? _passengerOrdersStream;

  @override
  void initState() {
    super.initState();
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid != null) {
      _passengerOrdersStream = FirebaseFirestore.instance
          .collection('orders')
          .where('passengerId', isEqualTo: uid)
          .snapshots()
          .asBroadcastStream();
    }
    _runOneMonthAutoCleanup();
  }

  /// Algoritma otomatis: hapus pesanan yang berusia >= 1 bulan (30 hari)
  /// dari memori lokal maupun database Firestore agar tidak memberatkan database.
  Future<void> _runOneMonthAutoCleanup() async {
    _allOrders.removeWhere(
      (o) => SessionOrderStore.isOlderThanOneMonth(o.createdAt),
    );
    final purgedCount =
        await SessionOrderStore.purgeOlderThanOneMonthDatabase();
    if (mounted) {
      setState(() {});
      if (purgedCount > 0) {
        AppNotificationStore.add(
          title: 'Pembersihan Otomatis Riwayat (1 Bulan)',
          message:
              '$purgedCount riwayat pesanan berusia > 1 bulan telah dihapus otomatis dari database.',
          icon: Icons.auto_delete_rounded,
          color: const Color(0xFF64748B),
        );
      }
    }
  }

  Future<void> _confirmAndDeleteAllHistory(
    BuildContext context,
    Color cardBg,
    Color tp,
    Color ts,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dlgCtx) => AlertDialog(
        backgroundColor: cardBg,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
        title: Text(
          'Hapus Semua Riwayat?',
          style: _body(tp, 17, FontWeight.bold),
        ),
        content: Text(
          'Seluruh riwayat pesanan Anda akan dihapus permanen dari aplikasi dan database.',
          style: _body(ts, 13.5, FontWeight.normal, h: 1.4),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dlgCtx, false),
            child: Text('Batal', style: TextStyle(color: ts)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.redAccent,
              foregroundColor: Colors.white,
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(99),
              ),
            ),
            onPressed: () => Navigator.pop(dlgCtx, true),
            child: const Text(
              'Hapus Semua',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;
    setState(() => _isDeletingAll = true);
    _allOrders.clear();
    await SessionOrderStore.deleteAllUserOrdersFromDatabase();
    AppNotificationStore.add(
      title: 'Riwayat Pesanan Dihapus',
      message: 'Seluruh riwayat pesanan telah dibersihkan dari database.',
      icon: Icons.delete_sweep_rounded,
      color: Colors.redAccent,
    );
    if (mounted) {
      setState(() => _isDeletingAll = false);
    }
  }

  List<OrderItem> get _filteredOrders {
    _allOrders.removeWhere(
      (o) => SessionOrderStore.isOlderThanOneMonth(o.createdAt),
    );
    switch (_selectedTab) {
      case 1:
        return _allOrders.where((o) => o.status == 'proses').toList();
      case 2:
        return _allOrders.where((o) => o.status == 'selesai').toList();
      default:
        return _allOrders;
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final textColorPrimary = isDark ? Colors.white : const Color(0xFF0F172A);
    final textColorSecondary = isDark
        ? Colors.white70
        : const Color(0xFF64748B);
    final bg = isDark ? kBgDark : kBgLight;
    final cardBg = isDark ? const Color(0xFF1A2210) : Colors.white;
    final borderColor = isDark
        ? const Color(0xFF2A3518)
        : const Color(0xFFE2E8F0);

    return Container(
      color: bg,
      child: Column(
        children: [
          Container(
            color: isDark
                ? kBgDark.withOpacity(0.95)
                : Colors.white.withOpacity(0.9),
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 12,
                  ),
                  child: Row(
                    children: [
                      GestureDetector(
                        onTap: widget.onBack,
                        child: Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                            color: isDark
                                ? const Color(0xFF232A18)
                                : Colors.grey[100],
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            Icons.arrow_back_rounded,
                            color: textColorPrimary,
                            size: 22,
                          ),
                        ),
                      ),
                      Expanded(
                        child: Text(
                          'Riwayat Pesanan',
                          textAlign: TextAlign.center,
                          style: _body(textColorPrimary, 18, FontWeight.bold),
                        ),
                      ),
                      GestureDetector(
                        onTap: _isDeletingAll
                            ? null
                            : () => _confirmAndDeleteAllHistory(
                                context,
                                cardBg,
                                textColorPrimary,
                                textColorSecondary,
                              ),
                        behavior: HitTestBehavior.opaque,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 4,
                            vertical: 6,
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                Icons.delete_sweep_rounded,
                                color: Colors.redAccent,
                                size: 18,
                              ),
                              const SizedBox(width: 4),
                              Text(
                                'Hapus Semua',
                                style: _body(
                                  Colors.redAccent,
                                  12,
                                  FontWeight.bold,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                Row(
                  children: [
                    for (int i = 0; i < 3; i++)
                      Expanded(
                        child: GestureDetector(
                          onTap: () => setState(() => _selectedTab = i),
                          child: Container(
                            padding: const EdgeInsets.only(bottom: 12, top: 8),
                            decoration: BoxDecoration(
                              border: Border(
                                bottom: BorderSide(
                                  color: _selectedTab == i
                                      ? kPrimary
                                      : Colors.transparent,
                                  width: 2,
                                ),
                              ),
                            ),
                            child: Text(
                              ['Semua', 'Proses', 'Selesai'][i],
                              textAlign: TextAlign.center,
                              style: _body(
                                _selectedTab == i
                                    ? textColorPrimary
                                    : textColorSecondary,
                                14,
                                _selectedTab == i
                                    ? FontWeight.bold
                                    : FontWeight.w500,
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
                Divider(height: 1, thickness: 1, color: borderColor),
              ],
            ),
          ),
          Expanded(
            child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
              stream: _passengerOrdersStream,
              builder: (context, snapshot) {
                final seenIds = <String>{};
                final serviceOrders = <_ServiceOrderData>[];

                // 1. Pesanan dari Firestore (otomatis hapus jika berusia >= 1 bulan / 30 hari)
                if (snapshot.hasData) {
                  for (final doc in snapshot.data!.docs) {
                    final data = doc.data();
                    final item = _ServiceOrderData.fromMap(doc.id, data);
                    if (SessionOrderStore.isOlderThanOneMonth(item.createdAt)) {
                      doc.reference.delete().catchError((_) {});
                      continue;
                    }
                    // Otomatis batalkan pesanan `searching` yang sudah menggantung > 1 menit
                    if (item.status == 'searching' &&
                        DateTime.now().difference(item.createdAt).inSeconds >=
                            RideDispatchService.maxSearchTimeoutSeconds) {
                      RideDispatchService()
                          .cancelRideOrderByPassenger(
                            doc.id,
                            reason:
                                'Waktu pencarian habis (> 1 menit), dibatalkan otomatis',
                          )
                          .catchError((_) => false);
                    }
                    seenIds.add(doc.id);
                    final isDone =
                        item.status == 'completed' ||
                        item.status == 'cancelled';
                    if (_selectedTab == 1 && isDone) continue;
                    if (_selectedTab == 2 && !isDone) continue;
                    serviceOrders.add(item);
                  }
                }

                // 2. Pesanan dari sesi lokal (SessionOrderStore) yang belum ada di snapshot
                SessionOrderStore.ensureOwner(
                  FirebaseAuth.instance.currentUser?.uid,
                );
                SessionOrderStore.purgeOlderThanOneMonthLocal();
                for (final loc in SessionOrderStore.orders) {
                  if (seenIds.contains(loc.id)) continue;
                  final item = _ServiceOrderData(
                    id: loc.id,
                    serviceType: loc.serviceType,
                    items: loc.items,
                    originAddress: loc.originAddress,
                    destinationAddress: loc.destinationAddress,
                    note: loc.note,
                    status: loc.status,
                    priceLabel: loc.price,
                    createdAt: loc.createdAt,
                  );
                  final isDone =
                      item.status == 'completed' || item.status == 'cancelled';
                  if (_selectedTab == 1 && isDone) continue;
                  if (_selectedTab == 2 && !isDone) continue;
                  serviceOrders.add(item);
                }

                serviceOrders.sort(
                  (a, b) => b.createdAt.compareTo(a.createdAt),
                );

                final staticOrders = _filteredOrders;
                final total = serviceOrders.length + staticOrders.length;

                if (total == 0) {
                  return Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.receipt_long_outlined,
                          size: 64,
                          color: textColorSecondary.withOpacity(0.4),
                        ),
                        const SizedBox(height: 12),
                        Text(
                          'Tidak ada pesanan',
                          style: _body(textColorSecondary, 16, FontWeight.w500),
                        ),
                      ],
                    ),
                  );
                }

                return ListView.separated(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
                  itemCount: total,
                  separatorBuilder: (_, _) => const SizedBox(height: 12),
                  itemBuilder: (context, index) {
                    if (index < serviceOrders.length) {
                      final ord = serviceOrders[index];
                      return _ServiceOrderCard(
                        order: ord,
                        cardBg: cardBg,
                        borderColor: borderColor,
                        textColorPrimary: textColorPrimary,
                        textColorSecondary: textColorSecondary,
                        onOpenActiveRide:
                            ord.isAntar &&
                                ord.status != 'completed' &&
                                ord.status != 'cancelled' &&
                                widget.onOpenActiveRide != null
                            ? () => widget.onOpenActiveRide!(ord)
                            : null,
                      );
                    }

                    final order = staticOrders[index - serviceOrders.length];
                    return _OrderCard(
                      order: order,
                      cardBg: cardBg,
                      borderColor: borderColor,
                      textColorPrimary: textColorPrimary,
                      textColorSecondary: textColorSecondary,
                      isDark: isDark,
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _OrderCard extends StatelessWidget {
  final OrderItem order;
  final Color cardBg;
  final Color borderColor;
  final Color textColorPrimary;
  final Color textColorSecondary;
  final bool isDark;

  const _OrderCard({
    required this.order,
    required this.cardBg,
    required this.borderColor,
    required this.textColorPrimary,
    required this.textColorSecondary,
    required this.isDark,
  });

  bool get isProses => order.status == 'proses';

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(
          color: isProses ? kPrimary : borderColor,
          width: isProses ? 2 : 1,
        ),
        boxShadow: [
          BoxShadow(
            color: isProses
                ? kPrimary.withOpacity(0.12)
                : Colors.black.withOpacity(0.04),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: kPrimary.withOpacity(0.3),
                        width: 2,
                      ),
                    ),
                    child: ClipOval(
                      child: Image.network(
                        order.driverPhoto,
                        fit: BoxFit.cover,
                        errorBuilder: (_, _, _) => Container(
                          color: Colors.grey[300],
                          child: const Icon(Icons.person),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        order.driverName,
                        style: _body(textColorPrimary, 14, FontWeight.bold),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${order.serviceType} • ${order.dateLabel}',
                        style: _body(textColorSecondary, 12, FontWeight.normal),
                      ),
                    ],
                  ),
                ],
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: isProses
                      ? kPrimary.withOpacity(0.2)
                      : kSecondaryGreen.withOpacity(0.12),
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Text(
                  isProses ? 'Proses' : 'Selesai',
                  style: _body(
                    isProses ? textColorPrimary : kSecondaryGreen,
                    12,
                    FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Column(
                children: [
                  const SizedBox(height: 2),
                  Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: kPrimary,
                      shape: BoxShape.circle,
                    ),
                  ),
                  Container(
                    width: 1,
                    height: 16,
                    color: isDark ? Colors.white24 : Colors.black12,
                  ),
                  Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: isDark ? Colors.white38 : Colors.black26,
                        width: 2,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      order.from,
                      style: _body(textColorSecondary, 12, FontWeight.normal),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      order.to,
                      style: _body(textColorSecondary, 12, FontWeight.normal),
                    ),
                  ],
                ),
              ),
              Text(
                order.price,
                style: _body(textColorPrimary, 14, FontWeight.bold),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Divider(color: borderColor, height: 1),
          const SizedBox(height: 14),
          if (isProses)
            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                onPressed: () {},
                style: ElevatedButton.styleFrom(
                  backgroundColor: kPrimary,
                  foregroundColor: Colors.black87,
                  shape: const StadiumBorder(),
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  elevation: 0,
                ),
                icon: const Icon(Icons.location_on_rounded, size: 18),
                label: Text(
                  'Lacak Driver',
                  style: _body(Colors.black87, 14, FontWeight.bold),
                ),
              ),
            )
          else
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: () {},
                style: OutlinedButton.styleFrom(
                  foregroundColor: textColorPrimary,
                  side: const BorderSide(color: kPrimary, width: 2),
                  shape: const StadiumBorder(),
                  padding: const EdgeInsets.symmetric(vertical: 12),
                ),
                icon: Icon(
                  Icons.replay_rounded,
                  size: 18,
                  color: textColorPrimary,
                ),
                label: Text(
                  'Pesan Lagi',
                  style: _body(textColorPrimary, 14, FontWeight.bold),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Data pesanan layanan Makan / Titip dari koleksi Firestore `orders`.
class _ServiceOrderData {
  final String id;
  final String serviceType;
  final String merchantName;
  final String items;
  final String originAddress;
  final String destinationAddress;
  final String note;
  final String status;
  final String priceLabel;
  final int fareAmount;
  final double? pickupLat;
  final double? pickupLng;
  final double? destLat;
  final double? destLng;
  final String paymentMethod;
  final String paymentStatus;
  final DateTime createdAt;

  const _ServiceOrderData({
    required this.id,
    required this.serviceType,
    this.merchantName = '',
    required this.items,
    required this.originAddress,
    required this.destinationAddress,
    required this.note,
    required this.status,
    this.priceLabel = '',
    this.fareAmount = 0,
    this.pickupLat,
    this.pickupLng,
    this.destLat,
    this.destLng,
    this.paymentMethod = 'GasPay',
    this.paymentStatus = 'paid',
    required this.createdAt,
  });

  factory _ServiceOrderData.fromMap(String id, Map<String, dynamic> data) {
    final fareNum = (data['fareAmount'] as num?)?.toInt();
    final distNum = (data['distanceKm'] as num?)?.toDouble() ?? 1.0;
    final computedFare =
        fareNum ?? FarePricingService.calculateMotorFare(distNum);
    final merchantName = (data['merchantName'] ?? data['originName'] ?? '')
        .toString()
        .trim();
    final rawItems = (data['items'] ?? '').toString().trim();
    final displayItems = merchantName.isNotEmpty && rawItems.isNotEmpty
        ? '$merchantName: $rawItems'
        : rawItems;
    final payMethod = (data['paymentMethod'] ?? 'GasPay').toString();
    final payStatus = (data['paymentStatus'] ??
            (payMethod.toLowerCase() == 'tunai' ? 'unpaid' : 'paid'))
        .toString();
    return _ServiceOrderData(
      id: id,
      serviceType: (data['serviceType'] ?? '').toString(),
      merchantName: merchantName,
      items: displayItems,
      originAddress: (data['originAddress'] ?? '').toString(),
      destinationAddress: (data['destinationAddress'] ?? '').toString(),
      note: (data['note'] ?? '').toString(),
      status: (data['status'] ?? 'pending').toString(),
      priceLabel: FarePricingService.formatRupiah(computedFare),
      fareAmount: computedFare,
      pickupLat: (data['pickupLat'] as num?)?.toDouble(),
      pickupLng: (data['pickupLng'] as num?)?.toDouble(),
      destLat: (data['destLat'] as num?)?.toDouble(),
      destLng: (data['destLng'] as num?)?.toDouble(),
      paymentMethod: payMethod,
      paymentStatus: payStatus,
      createdAt:
          DateTime.tryParse(data['createdAt']?.toString() ?? '') ??
          DateTime.now(),
    );
  }

  bool get isUnpaidCash =>
      paymentStatus == 'unpaid' ||
      (paymentMethod.toLowerCase() == 'tunai' &&
          paymentStatus != 'paid' &&
          status != 'completed');

  bool get isMakan => serviceType == 'makan';
  bool get isTitip => serviceType == 'titip';
  bool get isAntar => serviceType == 'antar';

  String get title {
    if (isMakan) return 'Pesanan Makan';
    if (isTitip) return 'Titip Barang';
    return 'Pesan Antar';
  }

  String get statusLabel {
    switch (status) {
      case 'searching':
        return 'Mencari Driver';
      case 'pending':
        return 'Menunggu';
      case 'accepted':
      case 'preparing':
        return 'Diproses Merchant';
      case 'going_to_merchant':
        return 'Driver ke Merchant';
      case 'picked_up':
        return 'Diambil Driver';
      case 'onPickup':
        return 'Driver Menjemput';
      case 'arrived':
        return 'Driver Tiba';
      case 'onTrip':
        return 'Diantar';
      case 'completed':
        return 'Selesai';
      case 'cancelled':
        return 'Batal';
      default:
        return status;
    }
  }

  String get dateLabel {
    final d = createdAt;
    final hh = d.hour.toString().padLeft(2, '0');
    final mm = d.minute.toString().padLeft(2, '0');
    return '${d.day}/${d.month}/${d.year} • $hh:$mm';
  }
}

class _ServiceOrderCard extends StatelessWidget {
  final _ServiceOrderData order;
  final Color cardBg;
  final Color borderColor;
  final Color textColorPrimary;
  final Color textColorSecondary;
  final VoidCallback? onOpenActiveRide;

  const _ServiceOrderCard({
    required this.order,
    required this.cardBg,
    required this.borderColor,
    required this.textColorPrimary,
    required this.textColorSecondary,
    this.onOpenActiveRide,
  });

  @override
  Widget build(BuildContext context) {
    final accent = order.isMakan
        ? const Color(0xFFFF9F43)
        : (order.isTitip ? const Color(0xFF54A0FF) : kPrimary);
    final isFinished =
        order.status == 'completed' || order.status == 'cancelled';

    return Container(
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(
          color: isFinished ? borderColor : accent,
          width: isFinished ? 1 : 2,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.04),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: accent.withOpacity(0.15),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(
                  order.isMakan
                      ? Icons.restaurant_rounded
                      : (order.isTitip
                            ? Icons.shopping_bag_rounded
                            : Icons.motorcycle_rounded),
                  color: order.isAntar ? textColorPrimary : accent,
                  size: 22,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      order.title,
                      style: _body(textColorPrimary, 14, FontWeight.bold),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      order.dateLabel,
                      style: _body(textColorSecondary, 12, FontWeight.normal),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: isFinished
                      ? kSecondaryGreen.withOpacity(0.12)
                      : accent.withOpacity(0.18),
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Text(
                  order.statusLabel,
                  style: _body(
                    isFinished ? kSecondaryGreen : textColorPrimary,
                    12,
                    FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          if (order.items.isNotEmpty)
            _detailRow(
              order.isMakan
                  ? Icons.restaurant_menu_rounded
                  : (order.isTitip
                        ? Icons.inventory_2_outlined
                        : Icons.two_wheeler_rounded),
              order.isMakan
                  ? 'Makanan dipesan'
                  : (order.isTitip ? 'Barang dititip' : 'Layanan'),
              order.items,
            ),
          if (order.originAddress.isNotEmpty) ...[
            const SizedBox(height: 8),
            _detailRow(
              order.isMakan
                  ? Icons.storefront_outlined
                  : Icons.my_location_rounded,
              order.isMakan
                  ? 'Alamat warung / kantin'
                  : (order.isTitip ? 'Dari alamat' : 'Lokasi jemput'),
              order.originAddress,
            ),
          ],
          if (order.destinationAddress.isNotEmpty) ...[
            const SizedBox(height: 8),
            _detailRow(
              Icons.location_on_outlined,
              order.isMakan ? 'Alamat pengantaran' : 'Alamat tujuan',
              order.destinationAddress,
            ),
          ],
          if (order.note.isNotEmpty) ...[
            const SizedBox(height: 8),
            _detailRow(Icons.sticky_note_2_outlined, 'Catatan', order.note),
          ],
          if (order.priceLabel.isNotEmpty) ...[
            const SizedBox(height: 8),
            _detailRow(Icons.payments_outlined, 'Tarif', order.priceLabel),
          ],
          if (order.isUnpaidCash) ...[
            const SizedBox(height: 8),
            _detailRow(
              Icons.hourglass_bottom_rounded,
              'Status Pembayaran',
              'Belum Dibayar (Tunai)',
            ),
          ],
          if (order.isAntar && !isFinished && onOpenActiveRide != null) ...[
            const SizedBox(height: 14),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                onPressed: onOpenActiveRide,
                style: ElevatedButton.styleFrom(
                  backgroundColor: kPrimary,
                  foregroundColor: const Color(0xFF0A0F02),
                  elevation: 0,
                  shape: const StadiumBorder(),
                  padding: const EdgeInsets.symmetric(vertical: 11),
                ),
                icon: const Icon(Icons.map_rounded, size: 18),
                label: Text(
                  'Lacak Perjalanan di Peta',
                  style: _body(const Color(0xFF0A0F02), 13.5, FontWeight.bold),
                ),
              ),
            ),
          ],
          if (order.isMakan && !isFinished) ...[
            const SizedBox(height: 14),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                onPressed: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => FoodOrderTrackingScreen(
                        orderId: order.id,
                        merchantName: order.merchantName.isNotEmpty
                            ? order.merchantName
                            : (order.originAddress.isNotEmpty
                                ? order.originAddress
                                : 'Merchant GasMakan'),
                        merchantAddress: order.originAddress,
                        destinationAddress: order.destinationAddress,
                        itemsSummary: order.items,
                        totalLabel: order.priceLabel,
                        paymentMethod: order.paymentMethod,
                        initialPaymentStatus: order.isUnpaidCash
                            ? 'unpaid'
                            : 'paid',
                        initialStatus: order.status,
                      ),
                    ),
                  );
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: kPrimary,
                  foregroundColor: const Color(0xFF0A0F02),
                  elevation: 0,
                  shape: const StadiumBorder(),
                  padding: const EdgeInsets.symmetric(vertical: 11),
                ),
                icon: const Icon(Icons.delivery_dining_rounded, size: 18),
                label: Text(
                  'Lacak Proses Makanan',
                  style: _body(const Color(0xFF0A0F02), 13.5, FontWeight.bold),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _detailRow(IconData icon, String label, String value) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 16, color: textColorSecondary),
        const SizedBox(width: 8),
        Expanded(
          child: RichText(
            text: TextSpan(
              style: _body(textColorSecondary, 12, FontWeight.normal, h: 1.4),
              children: [
                TextSpan(
                  text: '$label: ',
                  style: _body(textColorSecondary, 12, FontWeight.w600),
                ),
                TextSpan(
                  text: value,
                  style: _body(textColorPrimary, 12, FontWeight.w500),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
