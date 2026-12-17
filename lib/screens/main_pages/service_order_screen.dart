import 'dart:async';
import 'dart:math' as math;
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import '../../models/voucher_model.dart';
import '../../services/fare_pricing_service.dart';
import '../../services/form_draft_store.dart';
import '../../services/map_route_service.dart';
import '../../services/notification_service.dart';
import '../../services/ride_dispatch_service.dart';
import '../../services/voucher_service.dart';
import '../../services/wallet_service.dart';
import '../../widgets/app_popup_dialog.dart';
import '../../widgets/insufficient_gaspay_sheet.dart';
import '../../widgets/location_map_picker_screen.dart';
import '../payment_success_screen.dart';
import 'food_order_tracking_screen.dart';
import 'titip_order_tracking_screen.dart';
import 'topup_modal.dart';

const Color kPrimary = Color(0xFFC0F637);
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

/// Penyimpanan pesanan sesi lokal agar pesanan Makan / Titip / Antar tetap
/// langsung tampil di Riwayat Pesanan meskipun pengguna sedang mode offline / demo.
class LocalOrderRecord {
  final String id;
  final String serviceType; // 'makan' | 'titip' | 'antar'
  final String items;
  final String originAddress;
  final String destinationAddress;
  final String note;
  final String status;
  final String price;
  final DateTime createdAt;

  const LocalOrderRecord({
    required this.id,
    required this.serviceType,
    required this.items,
    required this.originAddress,
    required this.destinationAddress,
    required this.note,
    this.status = 'pending',
    this.price = 'Rp 10.000',
    required this.createdAt,
  });
}

class SessionOrderStore {
  /// Batas waktu retensi riwayat pesanan: 1 bulan (30 hari).
  /// Pesanan yang berusia >= 30 hari otomatis dihapus dari memori & database Firestore.
  static const int maxRetentionDays = 30;

  static String? _ownerUid;
  static final List<LocalOrderRecord> _orders = [];

  /// Pastikan list lokal hanya berisi riwayat milik [uid] yang sedang aktif.
  static void ensureOwner(String? uid) {
    if (uid == null || uid.isEmpty) {
      clearAll();
      return;
    }
    if (_ownerUid != uid) {
      _ownerUid = uid;
      _orders.clear();
    }
  }

  static List<LocalOrderRecord> get orders {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (_ownerUid != null && uid != null && _ownerUid != uid) {
      clearAll();
    }
    return _orders;
  }

  static bool isOlderThanOneMonth(DateTime createdAt) {
    return DateTime.now().difference(createdAt).inDays >= maxRetentionDays;
  }

  static void addOrder(LocalOrderRecord record) {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    ensureOwner(uid);
    purgeOlderThanOneMonthLocal();
    _orders.insert(0, record);
  }

  static void clearAll() {
    _ownerUid = null;
    _orders.clear();
  }

  static void purgeOlderThanOneMonthLocal() {
    _orders.removeWhere((o) => isOlderThanOneMonth(o.createdAt));
  }

  /// Algoritma pembersihan otomatis pesanan yang sudah berusia >= 1 bulan (30 hari)
  /// dari koleksi Firestore `orders` agar tidak memberatkan database.
  static Future<int> purgeOlderThanOneMonthDatabase() async {
    purgeOlderThanOneMonthLocal();
    int deletedCount = 0;
    try {
      final uid = FirebaseAuth.instance.currentUser?.uid;
      if (uid == null) return 0;
      final snap = await FirebaseFirestore.instance
          .collection('orders')
          .where('passengerId', isEqualTo: uid)
          .get()
          .timeout(const Duration(seconds: 8));

      final batch = FirebaseFirestore.instance.batch();
      for (final doc in snap.docs) {
        final rawDate = doc.data()['createdAt']?.toString() ?? '';
        final createdAt = DateTime.tryParse(rawDate);
        if (createdAt != null && isOlderThanOneMonth(createdAt)) {
          batch.delete(doc.reference);
          deletedCount++;
        }
      }
      if (deletedCount > 0) {
        await batch.commit();
      }
    } catch (_) {}
    return deletedCount;
  }

  /// Hapus seluruh riwayat pesanan pengguna dari database Firestore dan sesi lokal.
  static Future<void> deleteAllUserOrdersFromDatabase() async {
    clearAll();
    try {
      final uid = FirebaseAuth.instance.currentUser?.uid;
      if (uid == null) return;
      final snap = await FirebaseFirestore.instance
          .collection('orders')
          .where('passengerId', isEqualTo: uid)
          .get()
          .timeout(const Duration(seconds: 8));

      if (snap.docs.isEmpty) return;
      final batch = FirebaseFirestore.instance.batch();
      for (final doc in snap.docs) {
        batch.delete(doc.reference);
      }
      await batch.commit();
    } catch (_) {}
  }
}

class AppNotificationItem {
  final String id;
  final String title;
  final String message;
  final DateTime createdAt;
  final IconData icon;
  final Color color;
  bool isRead;

  AppNotificationItem({
    required this.id,
    required this.title,
    required this.message,
    required this.createdAt,
    required this.icon,
    required this.color,
    this.isRead = false,
  });
}

class AppNotificationStore {
  static final ValueNotifier<int> version = ValueNotifier<int>(0);

  /// Mulai kosong (tanpa notifikasi dummy) — notifikasi nyata diisi dari transaksi/order & Firestore.
  static final List<AppNotificationItem> items = [];

  static int get unreadCount => items.where((n) => !n.isRead).length;

  static void add({
    required String title,
    required String message,
    IconData icon = Icons.notifications_active_rounded,
    Color color = const Color(0xFF16A34A),
    String type = 'order',
  }) {
    items.insert(
      0,
      AppNotificationItem(
        id: 'notif_${DateTime.now().millisecondsSinceEpoch}',
        title: title,
        message: message,
        createdAt: DateTime.now(),
        icon: icon,
        color: color,
      ),
    );
    version.value++;
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid != null) {
      NotificationService.addNotification(
        uid: uid,
        title: title,
        body: message,
        type: type,
      );
    }
  }

  static void markAllAsRead() {
    for (final item in items) {
      item.isRead = true;
    }
    version.value++;
  }

  static void clearAll() {
    items.clear();
    version.value++;
  }
}

/// Formulir pesanan layanan Makan dan Titip.
///
/// - `makan`: makanan yang dipesan + alamat pengantaran (+ warung/kantin opsional)
/// - `titip`: barang apa yang mau dititip + dari alamat mana (+ alamat tujuan)
///
/// Setelah disimpan, pesanan masuk ke koleksi Firestore `orders` serta
/// `SessionOrderStore`, lalu langsung tampil di halaman Riwayat Pesanan.
class ServiceOrderScreen extends StatefulWidget {
  /// 'makan' atau 'titip'
  final String serviceType;
  final VoucherModel? initialVoucher;

  const ServiceOrderScreen({
    super.key,
    required this.serviceType,
    this.initialVoucher,
  });

  @override
  State<ServiceOrderScreen> createState() => _ServiceOrderScreenState();
}

class _ServiceOrderScreenState extends State<ServiceOrderScreen> {
  final _formKey = GlobalKey<FormState>();

  final _itemsController = TextEditingController();
  final _vendorController = TextEditingController();
  final _originController = TextEditingController();
  final _destinationController = TextEditingController();
  final _noteController = TextEditingController();

  int _selectedPayment = 0;
  bool _loading = false;
  VoucherModel? _selectedVoucher;

  final MapController _mapController = MapController();
  LatLng _studentPos =
      MapRouteService.lastKnownDriverGps?.position ??
      MapRouteService.defaultKampusCenter;
  LatLng? _originPos;
  LatLng? _destPos;
  double _distanceKm = 1.0;
  List<LatLng> _previewRoutePoints = const [];
  bool _isMapReady = false;
  String _detectedStreet = 'Kampus USU Medan';
  int _walletBalance = 0;
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _walletSub;

  @override
  void initState() {
    super.initState();
    final targetCat = _isMakan ? 'MAKAN' : 'TITIP';
    if (widget.initialVoucher != null &&
        VoucherService.matchesServiceCategory(
          widget.initialVoucher!,
          targetCat,
        )) {
      _selectedVoucher = widget.initialVoucher;
    }
    final uid = FirebaseAuth.instance.currentUser?.uid;
    final draft = FormDraftStore.getServiceDraft(uid, widget.serviceType);
    if (draft != null) {
      _itemsController.text = draft.items;
      _vendorController.text = draft.vendor;
      _originController.text = draft.origin;
      _destinationController.text = draft.destination;
      _noteController.text = draft.note;
      _originPos = draft.originPos;
      _destPos = draft.destPos;
      _selectedPayment = draft.selectedPayment.clamp(0, 1);
    }
    _itemsController.addListener(_saveDraft);
    _vendorController.addListener(_saveDraft);
    _originController.addListener(_saveDraft);
    _destinationController.addListener(_saveDraft);
    _noteController.addListener(_saveDraft);
    _initGps();
    _listenWallet();
  }

  void _saveDraft() {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    FormDraftStore.saveServiceDraft(
      uid,
      widget.serviceType,
      ServiceOrderDraft(
        items: _itemsController.text,
        vendor: _vendorController.text,
        origin: _originController.text,
        destination: _destinationController.text,
        note: _noteController.text,
        originPos: _originPos,
        destPos: _destPos,
        selectedPayment: _selectedPayment,
      ),
    );
  }

  int get _voucherDiscount {
    if (_selectedVoucher == null) return 0;
    return VoucherService.calculateDiscount(_selectedVoucher!, _estimatedFare);
  }

  int get _finalPayableFare => math.max(1000, _estimatedFare - _voucherDiscount);

  Future<void> _pickServiceVoucher(
    Color cardBg,
    Color tp,
    Color ts,
  ) async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    final cat = _isMakan ? 'MAKAN' : 'TITIP';
    final list = uid != null
        ? await VoucherService.fetchUserClaimedVouchers(
            uid,
            targetCategory: cat,
            forceRefresh: true,
          )
        : <VoucherModel>[];
    if (!mounted) return;

    await showDialog(
      context: context,
      builder: (dlgCtx) => AlertDialog(
        backgroundColor: cardBg,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text(
          'Pilih Voucher ${_isMakan ? 'Makan' : 'Titip'}',
          style: _body(tp, 16, FontWeight.bold),
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (list.isEmpty)
                Text(
                  'Belum ada voucher $cat yang diklaim. Klaim voucher dulu di menu Promo → Promo Menarik.',
                  style: _body(ts, 12.5, FontWeight.normal, h: 1.4),
                )
              else
                ...list.map((v) {
                  final err = VoucherService.validateForOrder(
                    v,
                    orderAmount: _estimatedFare,
                    targetCategory: cat,
                  );
                  final disc = VoucherService.calculateDiscount(
                    v,
                    _estimatedFare,
                  );
                  final ok = err == null && disc > 0;
                  final sel = _selectedVoucher?.id == v.id;
                  return ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(
                      Icons.local_offer_rounded,
                      color: ok ? const Color(0xFF65A30D) : Colors.grey,
                    ),
                    title: Text(
                      '${v.title} (${v.code})',
                      style: _body(tp, 13, FontWeight.bold),
                    ),
                    subtitle: Text(
                      ok
                          ? 'Hemat Rp ${WalletService.formatRupiah(disc)}'
                          : (err ?? 'Belum memenuhi syarat'),
                      style: _body(
                        ok ? const Color(0xFF65A30D) : Colors.orange,
                        11,
                        FontWeight.w600,
                      ),
                    ),
                    trailing: sel
                        ? const Icon(Icons.check_circle, color: Color(0xFF65A30D))
                        : null,
                    onTap: () {
                      if (!ok) {
                        AppPopupDialog.showInfo(
                          dlgCtx,
                          title: 'Syarat Voucher Belum Terpenuhi',
                          message: err ?? 'Minimal transaksi belum terpenuhi.',
                          icon: Icons.info_outline_rounded,
                          accentColor: Colors.orange,
                        );
                        return;
                      }
                      setState(() => _selectedVoucher = v);
                      Navigator.pop(dlgCtx);
                    },
                  );
                }),
            ],
          ),
        ),
        actions: [
          if (_selectedVoucher != null)
            TextButton(
              onPressed: () {
                setState(() => _selectedVoucher = null);
                Navigator.pop(dlgCtx);
              },
              child: const Text(
                'Lepas',
                style: TextStyle(color: Colors.redAccent),
              ),
            ),
          TextButton(
            onPressed: () => Navigator.pop(dlgCtx),
            child: Text('Tutup', style: TextStyle(color: ts)),
          ),
        ],
      ),
    );
  }

  void _listenWallet() {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return;
    _walletSub = WalletService().streamWallet(uid).listen((doc) {
      if (!mounted) return;
      final bal = (doc.data()?['balance'] as num?)?.toInt() ?? 0;
      setState(() => _walletBalance = bal);
    });
  }

  Future<void> _initGps() async {
    final gps = await MapRouteService.getCurrentDriverPosition(
      campusFallback: MapRouteService.defaultKampusCenter,
    );
    if (!mounted) return;
    setState(() => _studentPos = gps.position);
    final street = await MapRouteService.reverseGeocodePosition(gps.position);
    if (!mounted) return;
    setState(() {
      _detectedStreet = street;
      if (_isMakan) {
        _destPos ??= gps.position;
        if (_destinationController.text.trim().isEmpty) {
          _destinationController.text = street;
        }
      } else {
        _originPos ??= gps.position;
        if (_originController.text.trim().isEmpty) {
          _originController.text = street;
        }
      }
    });
    _recalculateRouteAndFare();
  }

  Future<void> _pickLocationOnMap({required bool isOrigin}) async {
    FocusScope.of(context).unfocus();
    final initialPos = isOrigin
        ? (_originPos ?? _studentPos)
        : (_destPos ?? _studentPos);
    final initialAddr = isOrigin
        ? (_isMakan
              ? _vendorController.text.trim()
              : _originController.text.trim())
        : _destinationController.text.trim();

    final title = _isMakan
        ? (isOrigin ? 'Lokasi Warung / Kantin' : 'Alamat Pengantaran')
        : (isOrigin ? 'Alamat Pengambilan Barang' : 'Alamat Tujuan Titipan');
    final searchHint = _isMakan
        ? (isOrigin
              ? 'Cari kafe/warung (mis. Kopken, Mie Gacoan)...'
              : 'Cari alamat pengantaran...')
        : (isOrigin
              ? 'Cari alamat ambil barang (mis. Kopken, Fotokopi)...'
              : 'Cari alamat tujuan pengantaran...');

    final result = await Navigator.push<PickedLocationResult>(
      context,
      MaterialPageRoute(
        builder: (_) => LocationMapPickerScreen(
          title: title,
          searchHint: searchHint,
          confirmLabel: isOrigin
              ? (_isMakan ? 'Pilih Lokasi Warung' : 'Pilih Alamat Pengambilan')
              : 'Pilih Alamat Tujuan',
          initialPosition: initialPos,
          initialAddress: initialAddr,
          deviceGpsPosition: _studentPos,
        ),
      ),
    );
    if (result == null || !mounted) return;

    setState(() {
      if (isOrigin) {
        _originPos = result.position;
        if (_isMakan) {
          _vendorController.text = result.address;
        } else {
          _originController.text = result.address;
        }
      } else {
        _destPos = result.position;
        _destinationController.text = result.address;
      }
    });
    await _recalculateRouteAndFare();
  }

  Future<void> _recalculateRouteAndFare() async {
    final origin = _originPos;
    final dest = _destPos;
    if (origin != null && dest != null) {
      final route = await MapRouteService.fetchRoadRoute(origin, dest);
      if (!mounted) return;
      setState(() {
        _previewRoutePoints = route.points;
        _distanceKm = math.max(0.8, route.distanceKm);
      });
      if (_isMapReady) {
        try {
          final pts = <LatLng>[origin, dest, ...route.points];
          _mapController.fitCamera(
            CameraFit.bounds(
              bounds: LatLngBounds.fromPoints(pts),
              padding: const EdgeInsets.all(28),
              maxZoom: 16.0,
            ),
          );
        } catch (_) {}
      }
      return;
    }

    final single = dest ?? origin ?? _studentPos;
    if (!mounted) return;
    setState(() {
      _previewRoutePoints = const [];
      _distanceKm = 1.0;
    });
    if (_isMapReady) {
      try {
        _mapController.move(single, 15.4);
      } catch (_) {}
    }
  }

  int get _estimatedFare => FarePricingService.calculateMotorFare(_distanceKm);

  bool get _isMakan => widget.serviceType == 'makan';

  String get _title => _isMakan ? 'Pesan Makan' : 'Titip Barang';

  String get _subtitle => _isMakan
      ? 'Pilih atau tulis makanan yang mau dipesan beserta alamat pengantarannya.'
      : 'Tulis barang apa yang mau dititip dan dari alamat mana barang diambil.';

  static const List<String> _foodPresets = [
    'Nasi Ayam Geprek + Es Teh',
    'Mie Goreng Kampus + Telur',
    'Soto Ayam + Nasi Putih',
    'Kopi Susu Gula Aren',
    'Nasi Padang Ayam Bakar',
  ];

  static const List<String> _titipPresets = [
    'Print & Fotokopi Tugas',
    'Dokumen / Map KTM',
    'Beli Alat Tulis (ATK)',
    'Ambil Paket / Barang',
    'Buku / Modul Kuliah',
  ];

  static const List<Map<String, dynamic>> _paymentMethods = [
    {
      'label': 'GasPay',
      'code': 'wallet',
      'icon': Icons.account_balance_wallet_rounded,
    },
    {
      'label': 'Tunai (COD)',
      'code': 'cash',
      'icon': Icons.payments_rounded,
    },
  ];

  @override
  void dispose() {
    _saveDraft();
    _itemsController.removeListener(_saveDraft);
    _vendorController.removeListener(_saveDraft);
    _originController.removeListener(_saveDraft);
    _destinationController.removeListener(_saveDraft);
    _noteController.removeListener(_saveDraft);
    _walletSub?.cancel();
    _itemsController.dispose();
    _vendorController.dispose();
    _originController.dispose();
    _destinationController.dispose();
    _noteController.dispose();
    super.dispose();
  }

  void _applyPreset(String preset) {
    final current = _itemsController.text.trim();
    setState(() {
      if (current.isEmpty) {
        _itemsController.text = preset;
      } else if (!current.contains(preset)) {
        _itemsController.text = '$current, $preset';
      }
    });
  }

  Future<void> _submit() async {
    FocusScope.of(context).unfocus();
    if (!(_formKey.currentState?.validate() ?? false)) return;

    final int calculatedFare = _finalPayableFare;
    final String formattedFare = FarePricingService.formatRupiah(calculatedFare);
    final paymentCode =
        _paymentMethods[_selectedPayment]['code'] as String? ?? 'wallet';
    final bool isGasPay = paymentCode == 'wallet';
    final bool isCash = !isGasPay;
    final String paymentLabel = isGasPay ? 'GasPay' : 'Tunai';

    if (isGasPay && _walletBalance < calculatedFare) {
      await showInsufficientGasPaySheet(
        context: context,
        currentBalance: _walletBalance,
        requiredAmount: calculatedFare,
        onTopUp: () => showTopUpModal(context),
        onSwitchToCash: () => setState(() => _selectedPayment = 1),
      );
      return;
    }

    setState(() => _loading = true);

    final now = DateTime.now();
    final itemsText = _itemsController.text.trim();
    final originText = _isMakan
        ? (_vendorController.text.trim().isEmpty
              ? 'Kantin Kampus'
              : _vendorController.text.trim())
        : _originController.text.trim();
    final destinationText = _destinationController.text.trim().isEmpty
        ? 'Area Kampus'
        : _destinationController.text.trim();
    final noteText = _noteController.text.trim();

    String docId = 'local_${now.millisecondsSinceEpoch}';
    int? remainingBalance;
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

        if (isGasPay) {
          remainingBalance = await WalletService().payOrder(
            uid: uid,
            amount: calculatedFare,
            relatedOrderId: docId,
            description: _isMakan
                ? 'Pesan Makan ($itemsText)'
                : 'Titip Barang ($itemsText)',
          );
          walletCharged = true;
        }

        final pickupLatLng = _originPos ?? _studentPos;
        final destLatLng = _destPos ?? _studentPos;
        final String initialOrderStatus = _isMakan ? 'pending' : 'searching';

        await docRef.set({
          'passengerId': uid,
          'passengerName': passengerName,
          'driverId': null,
          'serviceType': widget.serviceType,
          'status': initialOrderStatus,
          'rejectedDrivers': <String>[],
          'items': itemsText,
          'originName': _isMakan ? originText : null,
          'originAddress': originText,
          'destinationAddress': destinationText,
          'pickupLat': pickupLatLng.latitude,
          'pickupLng': pickupLatLng.longitude,
          'destLat': destLatLng.latitude,
          'destLng': destLatLng.longitude,
          'distanceKm': double.parse(_distanceKm.toStringAsFixed(2)),
          'note': noteText,
          'fareAmount': calculatedFare,
          'deliveryFare': calculatedFare,
          'paymentMethod': paymentLabel,
          'paymentStatus': !isGasPay ? 'unpaid' : 'paid',
          'walletCharged': walletCharged,
          'walletSettled': false,
          'createdAt': now.toIso8601String(),
          'updatedAt': now.toIso8601String(),
        }).timeout(const Duration(seconds: 10));

        // Untuk GasTitip: langsung dispatch real-time ke Driver Mahasiswa & Driver Umum aktif!
        if (!_isMakan) {
          await RideDispatchService().dispatchRideOrder(
            orderId: docId,
            pickupPos: pickupLatLng,
          );
        }

        if (_selectedVoucher != null && _voucherDiscount > 0) {
          await VoucherService.redeemVoucher(
            uid: uid,
            voucher: _selectedVoucher!,
            savedAmount: _voucherDiscount,
            serviceLabel: _isMakan ? 'GasMakan' : 'GasTitip',
            note: '$itemsText → $destinationText',
            orderId: docId,
          );
          if (mounted) setState(() => _selectedVoucher = null);
        }
      }
    } on InsufficientBalanceException catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
      await showInsufficientGasPaySheet(
        context: context,
        currentBalance: e.currentBalance,
        requiredAmount: e.requiredAmount,
        onTopUp: () => showTopUpModal(context),
        onSwitchToCash: () => setState(() => _selectedPayment = 1),
      );
      return;
    } catch (e) {
      if (walletCharged) {
        final uid = FirebaseAuth.instance.currentUser?.uid;
        if (uid != null) {
          try {
            await WalletService().refundOrder(
              uid: uid,
              amount: calculatedFare,
              relatedOrderId: docId,
              description: 'Pengembalian dana gagal membuat pesanan',
            );
          } catch (_) {}
        }
      }
      if (!mounted) return;
      setState(() => _loading = false);
      await AppPopupDialog.showError(
        context,
        title: 'Gagal Membuat Pesanan',
        message: 'Pesanan tidak dapat diproses saat ini: $e',
      );
      return;
    }

    FormDraftStore.clearServiceDraft(widget.serviceType);
    SessionOrderStore.addOrder(
      LocalOrderRecord(
        id: docId,
        serviceType: widget.serviceType,
        items: itemsText,
        originAddress: originText,
        destinationAddress: destinationText,
        note: noteText,
        status: _isMakan ? 'pending' : 'searching',
        price: formattedFare,
        createdAt: now,
      ),
    );
    AppNotificationStore.add(
      title: _isMakan ? 'Pesanan Makan Dibuat' : 'Pesanan Titip Barang Dibuat',
      message: '$itemsText → $destinationText ($formattedFare · $paymentLabel)',
      icon: _isMakan ? Icons.restaurant_rounded : Icons.shopping_bag_rounded,
      color: _isMakan ? const Color(0xFFFF9F43) : const Color(0xFF54A0FF),
    );

    if (!mounted) return;
    setState(() => _loading = false);
    if (_isMakan) {
      await Navigator.of(context).pushReplacement(
        MaterialPageRoute(
          builder: (_) => FoodOrderTrackingScreen(
            orderId: docId,
            merchantName: originText.isNotEmpty ? originText : 'Merchant GasMakan',
            merchantAddress: originText,
            destinationAddress: destinationText,
            itemsSummary: itemsText,
            totalLabel: formattedFare,
            paymentMethod: paymentLabel,
            initialPaymentStatus: isCash ? 'unpaid' : 'paid',
          ),
        ),
      );
      return;
    } else {
      // PENTING: PaymentSuccessScreen sudah memanggil Navigator.pop() sekali di _finish().
      // Jangan tambahkan onDone: () => Navigator.pop() agar tidak double-pop (layar putih)!
      await Navigator.of(context).push(
        MaterialPageRoute(
          fullscreenDialog: true,
          builder: (_) => PaymentSuccessScreen(
            title: isCash ? 'Pesanan Titip Berhasil!' : 'Pembayaran Berhasil!',
            receiverName: 'GasTitip Kampus',
            receiverSub: '$originText → $destinationText',
            amountLabel: formattedFare,
            amountCaption: isCash
                ? 'Total Tagihan (Bayar Tunai)'
                : 'Terpotong dari $paymentLabel',
            isPaid: !isCash,
            paymentStatusNote: isCash
                ? 'Bayar tunai ke driver saat barang tiba'
                : null,
            details: [
              MapEntry('Barang', itemsText),
              MapEntry('Metode', paymentLabel),
              if (isGasPay && remainingBalance != null)
                MapEntry(
                  'Sisa saldo GasPay',
                  'Rp ${WalletService.formatRupiah(remainingBalance)}',
                ),
            ],
          ),
        ),
      );
      if (!mounted) return;
      // Langsung ganti ke layar Lacak GasTitip agar mahasiswa melihat progres driver real-time
      // dan saat kembali dari pelacakan langsung mendarat dengan aman di Beranda.
      await Navigator.of(context).pushReplacement(
        MaterialPageRoute(
          builder: (_) => TitipOrderTrackingScreen(
            orderId: docId,
            itemsSummary: itemsText,
            originAddress: originText,
            destinationAddress: destinationText,
            totalLabel: formattedFare,
            paymentMethod: paymentLabel,
            initialPaymentStatus: isCash ? 'unpaid' : 'paid',
            initialStatus: 'searching',
            pickupLatLng: _originPos ?? _studentPos,
            destLatLng: _destPos ?? _studentPos,
          ),
        ),
      );
      return;
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? kBgDark : kBgLight;
    final cardBg = isDark ? const Color(0xFF1A2210) : Colors.white;
    final border = isDark ? const Color(0xFF2A3518) : const Color(0xFFE2E8F0);
    final textPrimary = isDark ? Colors.white : const Color(0xFF0F172A);
    final textSecondary = isDark ? Colors.white70 : const Color(0xFF64748B);
    final accent = _isMakan ? const Color(0xFFFF9F43) : const Color(0xFF54A0FF);
    final presets = _isMakan ? _foodPresets : _titipPresets;

    return Scaffold(
      backgroundColor: bg,
      appBar: AppBar(
        backgroundColor: bg,
        elevation: 0,
        leading: IconButton(
          icon: Icon(Icons.arrow_back_rounded, color: textPrimary),
          onPressed: () => Navigator.pop(context),
        ),
        title: Text(_title, style: _body(textPrimary, 18, FontWeight.bold)),
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          physics: const BouncingScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
          children: [
            // Banner Info Layanan
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: cardBg,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: border),
              ),
              child: Row(
                children: [
                  Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      color: accent.withOpacity(0.15),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Icon(
                      _isMakan
                          ? Icons.restaurant_rounded
                          : Icons.shopping_bag_rounded,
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
                          _isMakan
                              ? 'Layanan Pesan Makan Kampus'
                              : 'Layanan Titip Barang & Dokumen',
                          style: _body(textPrimary, 14, FontWeight.bold),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          _subtitle,
                          style: _body(
                            textSecondary,
                            12,
                            FontWeight.w400,
                            h: 1.4,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),

            // Peta Lokasi Live Kampus USU Medan (menampilkan titik asal, tujuan & rute)
            ClipRRect(
              borderRadius: BorderRadius.circular(18),
              child: SizedBox(
                height: 175,
                width: double.infinity,
                child: Stack(
                  children: [
                    Positioned.fill(
                      child: GasKampusLiveMap(
                        mapController: _mapController,
                        mapStyle: GasMapStyle.street,
                        initialCenter: _destPos ?? _originPos ?? _studentPos,
                        initialZoom: 15.0,
                        onMapReady: () {
                          _isMapReady = true;
                          _recalculateRouteAndFare();
                        },
                        polylines: [
                          if (_previewRoutePoints.length >= 2)
                            Polyline(
                              points: _previewRoutePoints,
                              color: kPrimary,
                              strokeWidth: 5.0,
                              borderStrokeWidth: 1.5,
                              borderColor: kBgDark,
                            ),
                        ],
                        markers: [
                          if (_originPos != null)
                            MapRouteService.buildPlacePinMarker(
                              point: _originPos!,
                              label: _isMakan ? 'Warung / Kantin' : 'Ambil Barang',
                              color: accent,
                              icon: _isMakan
                                  ? Icons.storefront_rounded
                                  : Icons.inventory_2_rounded,
                            ),
                          if (_destPos != null)
                            MapRouteService.buildPlacePinMarker(
                              point: _destPos!,
                              label: 'Tujuan Antar',
                              color: const Color(0xFF16A34A),
                              icon: Icons.flag_rounded,
                            ),
                          if (_originPos == null && _destPos == null)
                            MapRouteService.buildPlacePinMarker(
                              point: _studentPos,
                              label: _detectedStreet,
                              color: accent,
                              icon: _isMakan
                                  ? Icons.restaurant_rounded
                                  : Icons.shopping_bag_rounded,
                            ),
                        ],
                      ),
                    ),
                    Positioned(
                      top: 10,
                      left: 10,
                      right: 10,
                      child: Row(
                        children: [
                          Flexible(
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 5,
                              ),
                              decoration: BoxDecoration(
                                color: kBgDark.withValues(alpha: 0.88),
                                borderRadius: BorderRadius.circular(99),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(
                                    Icons.gps_fixed,
                                    color: kPrimary,
                                    size: 12,
                                  ),
                                  const SizedBox(width: 5),
                                  Flexible(
                                    child: Text(
                                      _originPos != null && _destPos != null
                                          ? 'Jarak ${_distanceKm.toStringAsFixed(1)} km · ${FarePricingService.formatRupiah(_estimatedFare)}'
                                          : 'Titik GPS: $_detectedStreet',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.bold,
                                      ),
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
              ),
            ),
            const SizedBox(height: 18),

            // Pilihan Cepat (Quick Chips)
            Text(
              _isMakan ? 'Pilihan Cepat Menu Kampus' : 'Pilihan Cepat Titipan',
              style: _body(textSecondary, 12, FontWeight.w600),
            ),
            const SizedBox(height: 8),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              physics: const BouncingScrollPhysics(),
              child: Row(
                children: presets.map((preset) {
                  return Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ActionChip(
                      onPressed: () => _applyPreset(preset),
                      backgroundColor: cardBg,
                      side: BorderSide(color: border),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(99),
                      ),
                      avatar: Icon(
                        Icons.add_circle_outline_rounded,
                        size: 16,
                        color: accent,
                      ),
                      label: Text(
                        preset,
                        style: _body(textPrimary, 12, FontWeight.w500),
                      ),
                    ),
                  );
                }).toList(),
              ),
            ),
            const SizedBox(height: 18),

            // Input Makanan yang Dipesan / Barang yang Mau Dititip
            _buildField(
              label: _isMakan
                  ? 'Makanan yang Dipesan'
                  : 'Barang Apa yang Mau Dititip',
              hint: _isMakan
                  ? 'Contoh: 1 Nasi Ayam Geprek pedas + 1 Es Teh Manis'
                  : 'Contoh: Dokumen KTM, 1 map plastik / Print modul 20 lembar',
              icon: _isMakan
                  ? Icons.fastfood_outlined
                  : Icons.inventory_2_outlined,
              iconColor: accent,
              controller: _itemsController,
              cardBg: cardBg,
              border: border,
              textPrimary: textPrimary,
              textSecondary: textSecondary,
              maxLines: 2,
            ),
            const SizedBox(height: 16),

            if (_isMakan) ...[
              // Untuk Makan Manual: Pilih Alamat Pengantaran & Warung/Kantin lewat Peta
              _buildField(
                label: 'Alamat Pengantaran',
                hint: 'Ketik alamat atau pilih titik lewat peta',
                icon: Icons.location_on_outlined,
                iconColor: accent,
                controller: _destinationController,
                cardBg: cardBg,
                border: border,
                textPrimary: textPrimary,
                textSecondary: textSecondary,
                maxLines: 2,
                onPickMap: () => _pickLocationOnMap(isOrigin: false),
                mapButtonLabel: 'Pilih di Peta',
              ),
              const SizedBox(height: 16),
              _buildField(
                label: 'Lokasi Warung / Kantin (Opsional)',
                hint: 'Contoh: Kopken Dr. Mansyur / Kantin Pusat USU',
                icon: Icons.storefront_outlined,
                iconColor: accent,
                controller: _vendorController,
                cardBg: cardBg,
                border: border,
                textPrimary: textPrimary,
                textSecondary: textSecondary,
                isRequired: false,
                onPickMap: () => _pickLocationOnMap(isOrigin: true),
                mapButtonLabel: 'Pilih di Peta',
              ),
            ] else ...[
              // Untuk Titip: Dari Alamat Mana & Alamat Tujuan bisa dipilih lewat Peta
              _buildField(
                label: 'Dari Alamat Mana (Lokasi Pengambilan)',
                hint: 'Pilih lokasi ambil barang lewat peta atau ketik alamat',
                icon: Icons.my_location_rounded,
                iconColor: accent,
                controller: _originController,
                cardBg: cardBg,
                border: border,
                textPrimary: textPrimary,
                textSecondary: textSecondary,
                maxLines: 2,
                onPickMap: () => _pickLocationOnMap(isOrigin: true),
                mapButtonLabel: 'Pilih di Peta',
              ),
              const SizedBox(height: 16),
              _buildField(
                label: 'Alamat Tujuan Pengantaran',
                hint: 'Pilih alamat tujuan lewat peta atau ketik alamat',
                icon: Icons.location_on_outlined,
                iconColor: const Color(0xFF16A34A),
                controller: _destinationController,
                cardBg: cardBg,
                border: border,
                textPrimary: textPrimary,
                textSecondary: textSecondary,
                maxLines: 2,
                onPickMap: () => _pickLocationOnMap(isOrigin: false),
                mapButtonLabel: 'Pilih di Peta',
              ),
            ],
            const SizedBox(height: 16),

            // Catatan Tambahan
            _buildField(
              label: 'Catatan untuk Driver (Opsional)',
              hint: _isMakan
                  ? 'Contoh: Jangan pakai sambal, hubungi jika sudah sampai'
                  : 'Contoh: Barang mudah lecek, harap hati-hati',
              icon: Icons.sticky_note_2_outlined,
              iconColor: textSecondary,
              controller: _noteController,
              cardBg: cardBg,
              border: border,
              textPrimary: textPrimary,
              textSecondary: textSecondary,
              isRequired: false,
              maxLines: 2,
            ),
            const SizedBox(height: 20),

            // Metode Pembayaran + Info Saldo GasPay Live
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Metode Pembayaran',
                  style: _body(textPrimary, 14, FontWeight.w600),
                ),
                Text(
                  'Saldo GasPay: Rp ${WalletService.formatRupiah(_walletBalance)}',
                  style: _body(
                    const Color(0xFF65A30D),
                    12,
                    FontWeight.bold,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: List.generate(_paymentMethods.length, (i) {
                final pm = _paymentMethods[i];
                final selected = _selectedPayment == i;
                return Expanded(
                  child: GestureDetector(
                    onTap: () => setState(() => _selectedPayment = i),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 180),
                      margin: EdgeInsets.only(
                        right: i < _paymentMethods.length - 1 ? 8 : 0,
                      ),
                      padding: const EdgeInsets.symmetric(
                        vertical: 12,
                        horizontal: 8,
                      ),
                      decoration: BoxDecoration(
                        color: selected
                            ? kPrimary.withOpacity(isDark ? 0.2 : 0.25)
                            : cardBg,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: selected ? kPrimary : border,
                          width: selected ? 2 : 1,
                        ),
                      ),
                      child: Column(
                        children: [
                          Icon(
                            pm['icon'] as IconData,
                            size: 20,
                            color: selected ? textPrimary : textSecondary,
                          ),
                          const SizedBox(height: 6),
                          Text(
                            pm['label'] as String,
                            textAlign: TextAlign.center,
                            style: _body(
                              textPrimary,
                              11,
                              selected ? FontWeight.bold : FontWeight.w500,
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

            // Voucher Layanan (Makan / Titip)
            InkWell(
              onTap: () => _pickServiceVoucher(cardBg, textPrimary, textSecondary),
              borderRadius: BorderRadius.circular(14),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                decoration: BoxDecoration(
                  color: _selectedVoucher != null
                      ? kPrimary.withValues(alpha: 0.16)
                      : cardBg,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: _selectedVoucher != null ? kPrimary : border,
                  ),
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.local_offer_rounded,
                      color: Color(0xFF65A30D),
                      size: 18,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        _selectedVoucher != null
                            ? '${_selectedVoucher!.title} (-Rp ${WalletService.formatRupiah(_voucherDiscount)})'
                            : 'Gunakan Voucher ${_isMakan ? 'Makan' : 'Titip'} (Voucher Saya)',
                        style: _body(textPrimary, 12.5, FontWeight.bold),
                      ),
                    ),
                    Icon(Icons.chevron_right_rounded, color: textSecondary),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 20),

            // Tombol Submit
            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                onPressed: _loading ? null : _submit,
                style: ElevatedButton.styleFrom(
                  backgroundColor: kPrimary,
                  foregroundColor: const Color(0xFF0F172A),
                  shape: const StadiumBorder(),
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  elevation: 0,
                ),
                icon: _loading
                    ? const SizedBox.shrink()
                    : Icon(
                        _isMakan
                            ? Icons.restaurant_menu_rounded
                            : Icons.local_shipping_outlined,
                        size: 20,
                      ),
                label: _loading
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.5,
                          color: Color(0xFF0F172A),
                        ),
                      )
                    : Text(
                        _isMakan
                            ? 'Pesan Makan · ${FarePricingService.formatRupiah(_finalPayableFare)}'
                            : 'Kirim Titipan · ${FarePricingService.formatRupiah(_finalPayableFare)}',
                        style: _body(
                          const Color(0xFF0F172A),
                          15,
                          FontWeight.bold,
                        ),
                      ),
              ),
            ),
            const SizedBox(height: 12),
            Text(
              'Pesanan akan langsung tercatat di Riwayat Pesanan dan diteruskan ke driver terdekat.',
              textAlign: TextAlign.center,
              style: _body(textSecondary, 11, FontWeight.normal, h: 1.4),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildField({
    required String label,
    required String hint,
    required IconData icon,
    required Color iconColor,
    required TextEditingController controller,
    required Color cardBg,
    required Color border,
    required Color textPrimary,
    required Color textSecondary,
    bool isRequired = true,
    int maxLines = 1,
    VoidCallback? onPickMap,
    String mapButtonLabel = 'Pilih di Peta',
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(
              child: Text(label, style: _body(textPrimary, 14, FontWeight.w600)),
            ),
            if (onPickMap != null)
              TextButton.icon(
                onPressed: onPickMap,
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  backgroundColor: kPrimary.withValues(alpha: 0.22),
                  foregroundColor: textPrimary,
                  shape: const StadiumBorder(),
                ),
                icon: const Icon(Icons.map_rounded, size: 15),
                label: Text(
                  mapButtonLabel,
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 8),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
          decoration: BoxDecoration(
            color: cardBg,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: border),
          ),
          child: Row(
            crossAxisAlignment: maxLines > 1
                ? CrossAxisAlignment.start
                : CrossAxisAlignment.center,
            children: [
              Padding(
                padding: EdgeInsets.only(top: maxLines > 1 ? 14 : 0),
                child: Icon(icon, color: iconColor, size: 20),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: TextFormField(
                  controller: controller,
                  maxLines: maxLines,
                  style: _body(textPrimary, 14, FontWeight.w500),
                  decoration: InputDecoration(
                    hintText: hint,
                    hintStyle: _body(
                      textSecondary.withOpacity(0.6),
                      13,
                      FontWeight.normal,
                    ),
                    border: InputBorder.none,
                    contentPadding: const EdgeInsets.symmetric(vertical: 12),
                  ),
                  validator: isRequired
                      ? (value) {
                          if ((value ?? '').trim().isEmpty) {
                            return '$label wajib diisi.';
                          }
                          return null;
                        }
                      : null,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
