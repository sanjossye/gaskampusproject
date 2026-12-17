import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'orders/driver_umum_orders_screen.dart';
import 'jadwal/driver_umum_jadwal_screen.dart';
import 'driver_umum_profile_screen.dart';
import '../notifications_screen.dart';
import '../wallet_screen.dart';
import '../../models/user_model.dart';
import '../../services/document_service.dart';
import '../../services/driver_shift_service.dart';
import '../../services/map_route_service.dart';
import '../../services/notification_service.dart';
import '../../services/ride_dispatch_service.dart';
import '../../services/wallet_service.dart';
import '../../widgets/driver_food_orders_section.dart';
import '../../widgets/driver_ride_orders_section.dart';

const Color kPrimary = Color(0xFFC0F637);
const Color kBackgroundLight = Color(0xFFF7F8F5);
const Color kBackgroundDark = Color(0xFF1D2210);

class DriverUmumHomeScreen extends StatefulWidget {
  const DriverUmumHomeScreen({super.key});

  @override
  State<DriverUmumHomeScreen> createState() => _DriverUmumHomeScreenState();
}

class _DriverUmumHomeScreenState extends State<DriverUmumHomeScreen> {
  final DocumentService _docService = DocumentService();
  final RideDispatchService _dispatch = RideDispatchService();

  bool _isWorking = false;
  int _navIndex = 0;
  bool _isLeaderboardExpanded = false;

  // Data profil dari Firestore
  String _driverName = 'Driver Umum';
  String _vehiclePlate = '-';
  String _vehicleBrand = '-';
  String _photoUrl = '';
  int _totalTrips = 0;
  int _todayEarnings = 0;
  int _walletBalance = 0;
  String? _activeOrderId;
  bool _isActive = true;
  bool _isVerified = false;
  String _verificationStatus = 'pending';
  String _verificationNote = '';
  bool _profileLoaded = false;
  String? _boundDriverUid;

  bool get _canTakeOrders =>
      _isActive && _isVerified && _verificationStatus == 'approved';
  bool get _effectiveOnline => _canTakeOrders && _isWorking;

  // Stream subscription & cached streams (hemat kuota Firestore)
  StreamSubscription? _userSub;
  StreamSubscription? _walletSub;
  StreamSubscription<DriverGpsResult>? _gpsStreamSub;
  Stream<int>? _unreadNotifStream;
  Stream<DriverScheduleState>? _shiftStream;
  Future<QuerySnapshot<Map<String, dynamic>>>? _leaderboardFuture;

  // Lokasi perangkat real-time (GPS)
  LatLng _driverGps = MapRouteService.lastKnownDriverGps?.position ??
      MapRouteService.defaultDriverSpawn;
  String _driverAddress = 'Mendeteksi lokasi perangkat...';
  bool _isRealGps = MapRouteService.lastKnownDriverGps?.isRealDeviceGps ?? false;
  DateTime _lastGeocodeTime = DateTime.fromMillisecondsSinceEpoch(0);

  Timer? _presenceTimer;
  Timer? _onlineHoursTimer;
  bool _didInitialPresenceSync = false;

  @override
  void initState() {
    super.initState();
    _boundDriverUid = FirebaseAuth.instance.currentUser?.uid;
    if (_boundDriverUid != null) {
      _unreadNotifStream = NotificationService.streamUnreadCount(
        _boundDriverUid!,
      ).asBroadcastStream();
      _shiftStream = DriverShiftService.streamSchedule(
        _boundDriverUid!,
      ).asBroadcastStream();
    }
    _listenToFirebaseData();
    _initDeviceGps();
    _presenceTimer = Timer.periodic(
      const Duration(seconds: 120),
      (_) {
        if (_effectiveOnline) _syncPresence();
      },
    );
    _onlineHoursTimer = Timer.periodic(
      const Duration(minutes: 3),
      (_) {
        final uid = FirebaseAuth.instance.currentUser?.uid;
        if (uid != null && _effectiveOnline) {
          DriverShiftService.flushOnlineProgress(uid);
        }
      },
    );
  }

  Future<QuerySnapshot<Map<String, dynamic>>> _loadLeaderboardOnce() {
    return FirebaseFirestore.instance
        .collection('users')
        .where('role', isEqualTo: 'driver_umum')
        .limit(30)
        .get();
  }

  Future<void> _syncPresence({bool force = false}) async {
    if (!_profileLoaded) return;
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null || (_boundDriverUid != null && uid != _boundDriverUid)) {
      return;
    }
    await _dispatch.syncDriverPresence(
      driverUid: _boundDriverUid,
      isOnline: _effectiveOnline,
      canTakeOrders: _canTakeOrders,
      position: _driverGps,
      force: force,
    );
    if (_activeOrderId != null && _activeOrderId!.isNotEmpty) {
      await MapRouteService.syncDriverLocation(
        driverId: uid,
        position: _driverGps,
        activeOrderId: _activeOrderId,
      );
    }
  }

  Future<void> _initDeviceGps() async {
    final gps = await MapRouteService.getCurrentDriverPosition();
    if (!mounted) return;
    setState(() {
      _driverGps = gps.position;
      _isRealGps = gps.isRealDeviceGps;
    });
    _syncPresence();
    await _refreshDriverAddress(gps.position);

    _gpsStreamSub?.cancel();
    _gpsStreamSub = MapRouteService.watchDriverPosition().listen((liveGps) {
      if (!mounted) return;
      final moved = MapRouteService.distanceInMeters(_driverGps, liveGps.position);
      setState(() {
        _driverGps = liveGps.position;
        _isRealGps = true;
      });
      if (_effectiveOnline && moved > 40) {
        _syncPresence();
      }
      if (moved > 35 ||
          DateTime.now().difference(_lastGeocodeTime).inSeconds > 20) {
        _refreshDriverAddress(liveGps.position);
      }
    });
  }

  Future<void> _refreshDriverAddress(LatLng pos) async {
    _lastGeocodeTime = DateTime.now();
    final addr = await MapRouteService.reverseGeocodePosition(pos);
    if (!mounted) return;
    setState(() => _driverAddress = addr);
  }

  @override
  void dispose() {
    _presenceTimer?.cancel();
    _onlineHoursTimer?.cancel();
    _userSub?.cancel();
    _walletSub?.cancel();
    _gpsStreamSub?.cancel();
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid != null && (_boundDriverUid == null || uid == _boundDriverUid)) {
      DriverShiftService.recordOnlineStateChange(uid, false);
    }
    _dispatch.syncDriverPresence(
      driverUid: _boundDriverUid,
      isOnline: false,
      position: _driverGps,
    );
    super.dispose();
  }

  void _listenToFirebaseData() {
    final user = FirebaseAuth.instance.currentUser;
    if (user != null) {
      // 1. Listen Firestore: users/{uid}
      _userSub = FirebaseFirestore.instance.collection('users').doc(user.uid).snapshots().listen((doc) {
        if (doc.exists && mounted) {
          final data = doc.data() ?? {};
          final profile = (data['driverProfile'] as Map<String, dynamic>?) ?? {};
          final verified = data['isVerified'] == true;
          final active = data['isActive'] != false;
          final status = UserModel.resolveVerificationStatus(data);
          final note = (data['verificationNote'] ?? '').toString().trim();
          final canDrive = active && verified && status == 'approved';

          // Hanya seed sample KTP untuk akun demo lama yang belum punya dokumen KTP
          if ((data['nik'] ?? '').toString() == '1271012345670001' &&
              (data['ktpUrl'] ?? '').toString().isEmpty &&
              (data['ktpStorage'] ?? '').toString().isEmpty) {
            _ensureKtpDocumentExists(user.uid);
          }

          final todayKey = WalletService.todayDateKey();
          final storedDate = (data['todayEarningsDate'] ?? '').toString();
          final rawTodayEarnings = (data['todayEarnings'] as num?)?.toInt() ?? 0;
          final resolvedTodayEarnings =
              storedDate.isEmpty || storedDate == todayKey ? rawTodayEarnings : 0;
          final activeOrderRaw = (data['activeOrderId'] ?? '').toString().trim();

          setState(() {
            _profileLoaded = true;
            _driverName = data['name'] ?? _driverName;
            _photoUrl = (data['photoUrl'] ?? '').toString().trim();
            _vehiclePlate = data['vehiclePlate'] ?? profile['vehiclePlate'] ?? _vehiclePlate;
            _vehicleBrand = data['vehicleBrand'] ?? profile['vehicleBrand'] ?? _vehicleBrand;
            _totalTrips = (data['totalTrips'] as num?)?.toInt() ?? (profile['totalTrips'] as num?)?.toInt() ?? _totalTrips;
            _todayEarnings = resolvedTodayEarnings;
            _activeOrderId = activeOrderRaw.isEmpty ? null : activeOrderRaw;
            _isActive = active;
            _isVerified = verified;
            _verificationStatus = status;
            _verificationNote = note;
            if (!canDrive) {
              _isWorking = false;
            } else if (data['isOnline'] is bool) {
              _isWorking = data['isOnline'] as bool;
            }
          });
          if (!_didInitialPresenceSync) {
            _didInitialPresenceSync = true;
            _syncPresence();
            DriverShiftService.recordOnlineStateChange(user.uid, _effectiveOnline);
          } else if (!canDrive && data['isOnline'] == true) {
            // Hanya paksa offline sekali bila Firestore masih menandai online
            _syncPresence(force: true);
            DriverShiftService.recordOnlineStateChange(user.uid, false);
          }
        }
      });

      // 2. Listen Firestore: wallets/{uid}
      _walletSub = FirebaseFirestore.instance.collection('wallets').doc(user.uid).snapshots().listen((doc) {
        if (doc.exists && mounted) {
          final data = doc.data() ?? {};
          setState(() {
            _walletBalance = (data['balance'] as num?)?.toInt() ?? _walletBalance;
          });
        }
      });
    }
  }

  Future<void> _ensureKtpDocumentExists(String uid) async {
    try {
      final docRef = FirebaseFirestore.instance.collection('users').doc(uid).collection('documents').doc('ktp');
      final doc = await docRef.get();
      if (!doc.exists) {
        await _docService.uploadKtpDriverUmum(
          uid: uid,
          nik: '1271012345670001',
          fileName: 'scaled_IMG_0226.jpg',
        );
      }
    } catch (_) {}
  }

  Future<void> _updateOnlineStatus(bool val) async {
    // Blokir jika akun belum disetujui Admin atau sedang dinonaktifkan/suspend
    if (val && !_canTakeOrders) {
      _showVerificationWarningDialog();
      return;
    }

    setState(() => _isWorking = val);
    await _syncPresence(force: true);
    final user = FirebaseAuth.instance.currentUser;
    if (user != null) {
      DriverShiftService.recordOnlineStateChange(user.uid, val);
    }
  }

  void _showVerificationWarningDialog() {
    final isRejected = _verificationStatus == 'rejected';
    final isSuspended = !_isActive;
    final title = isSuspended
        ? 'Akun Dinonaktifkan Admin'
        : (isRejected
            ? 'Pendaftaran Belum Disetujui'
            : 'Menunggu Persetujuan Admin');
    final message = isSuspended
        ? 'Akun Mitra Driver Umum Anda sedang dinonaktifkan oleh Admin sehingga belum dapat mengaktifkan status Online.'
        : (isRejected
            ? 'Pendaftaran Mitra Driver Umum Anda belum disetujui Admin sehingga belum bisa narik atau mengambil tumpangan.${_verificationNote.isNotEmpty ? '\n\nCatatan Admin: $_verificationNote' : ''}'
            : 'Akun Anda sudah berhasil masuk! Namun status Anda masih Menunggu Persetujuan Admin. Anda baru bisa mengaktifkan Mode Siap Narik dan mengambil tumpangan setelah Admin menyetujui berkas KTP & foto BK motor Anda.${_verificationNote.isNotEmpty ? '\n\nCatatan Admin: $_verificationNote' : ''}');

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Row(
          children: [
            Icon(
              isSuspended || isRejected
                  ? Icons.block_rounded
                  : Icons.hourglass_top_rounded,
              color: isSuspended || isRejected ? Colors.red : Colors.orange,
              size: 26,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                title,
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
            ),
          ],
        ),
        content: Text(
          message,
          style: const TextStyle(fontSize: 13, height: 1.45),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Mengerti', style: TextStyle(color: Colors.grey)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: kPrimary,
              foregroundColor: Colors.black,
              elevation: 0,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
            onPressed: () {
              Navigator.pop(ctx);
              setState(() => _navIndex = 4); // Buka Profil
            },
            child: const Text('Cek Profil & Berkas', style: TextStyle(fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bgColor = isDark ? kBackgroundDark : kBackgroundLight;

    SystemChrome.setSystemUIOverlayStyle(
      isDark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
    );

    return Scaffold(
      backgroundColor: bgColor,
      body: DriverIncomingOrderListener(
        isOnline: _effectiveOnline,
        canTakeOrders: _canTakeOrders,
        driverName: _driverName,
        driverRole: 'driver_umum',
        vehicleBrand: _vehicleBrand,
        vehiclePlate: _vehiclePlate,
        driverPosition: _driverGps,
        onOrderAccepted: () {
          if (mounted) setState(() => _navIndex = 0);
        },
        child: _buildBodyContent(isDark),
      ),
      bottomNavigationBar: _buildBottomNav(isDark),
      floatingActionButton: _navIndex == 0
          ? Container(
              margin: const EdgeInsets.only(bottom: 16),
              width: 56,
              height: 56,
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF1E293B) : Colors.white,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: kPrimary, width: 2),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.1),
                    blurRadius: 10,
                    offset: const Offset(0, 4),
                  )
                ],
              ),
              child: InkWell(
                onTap: () => _showHotspotRadarModal(isDark),
                borderRadius: BorderRadius.circular(14),
                child: const Center(
                  child: Icon(Icons.map_rounded, color: kPrimary, size: 28),
                ),
              ),
            )
          : null,
    );
  }

  Widget _buildBodyContent(bool isDark) {
    if (_navIndex == 1) {
      return DriverUmumOrdersScreen(
        onBack: () => setState(() => _navIndex = 0),
      );
    }

    if (_navIndex == 2) {
      return DriverUmumJadwalScreen(
        onBack: () => setState(() => _navIndex = 0),
      );
    }

    if (_navIndex == 3) {
      return WalletScreen(
        onBack: () => setState(() => _navIndex = 0),
      );
    }

    if (_navIndex == 4) {
      return DriverUmumProfileScreen(
        onBack: () => setState(() => _navIndex = 0),
      );
    }

    return SafeArea(
      child: SingleChildScrollView(
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.only(bottom: 100),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildHeader(isDark),
            if (_profileLoaded && !_canTakeOrders)
              _buildApprovalStatusBanner(isDark),
            if (_isLeaderboardExpanded) _buildLeaderboardSection(isDark),
            DriverRideOrdersSection(
              isOnline: _effectiveOnline,
              canTakeOrders: _canTakeOrders,
              verificationStatus: _verificationStatus,
              verificationNote: _verificationNote,
              driverName: _driverName,
              driverRole: 'driver_umum',
              vehicleBrand: _vehicleBrand,
              vehiclePlate: _vehiclePlate,
              driverPosition: _driverGps,
            ),
            DriverFoodOrdersSection(
              driverName: _driverName,
              canTakeOrders: _canTakeOrders,
            ),
            _buildEarningsCard(isDark),
            _buildScheduleShiftCard(isDark),
          ],
        ),
      ),
    );
  }

  Widget _buildHeader(bool isDark) {
    final cardBg = isDark ? const Color(0xFF1E293B) : Colors.white;
    final borderColor = isDark ? const Color(0xFF334110) : const Color(0xFFE2E8F0);
    final textColorPrimary = isDark ? Colors.white : const Color(0xFF0F172A);
    final textColorSecondary = isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B);

    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 24, 24, 16),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Row(
                  children: [
                    Stack(
                      children: [
                        Container(
                          width: 48,
                          height: 48,
                          decoration: BoxDecoration(
                            color: kPrimary.withValues(alpha: 0.18),
                            shape: BoxShape.circle,
                            border: Border.all(color: kPrimary, width: 2),
                          ),
                          child: _photoUrl.isNotEmpty
                              ? ClipOval(
                                  child: Image.network(
                                    _photoUrl,
                                    width: 48,
                                    height: 48,
                                    fit: BoxFit.cover,
                                    errorBuilder: (_, _, _) => const Center(
                                      child: Icon(
                                        Icons.person_rounded,
                                        color: Colors.black87,
                                        size: 26,
                                      ),
                                    ),
                                  ),
                                )
                              : const Center(
                                  child: Icon(
                                    Icons.person_rounded,
                                    color: Colors.black87,
                                    size: 26,
                                  ),
                                ),
                        ),
                        Positioned(
                          bottom: -2,
                          right: -2,
                          child: Container(
                            padding: const EdgeInsets.all(2),
                            decoration: BoxDecoration(
                              color: _canTakeOrders
                                  ? kPrimary
                                  : (_verificationStatus == 'rejected'
                                      ? Colors.red
                                      : Colors.orange),
                              shape: BoxShape.circle,
                              border: Border.all(color: Colors.white, width: 2),
                            ),
                            child: Icon(
                              _canTakeOrders
                                  ? Icons.check
                                  : (_verificationStatus == 'rejected'
                                      ? Icons.close
                                      : Icons.hourglass_top_rounded),
                              size: 10,
                              color: _canTakeOrders ? Colors.black : Colors.white,
                              weight: 700,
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
                          Wrap(
                            spacing: 6,
                            runSpacing: 4,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text(
                                _driverName,
                                style: TextStyle(color: textColorPrimary, fontSize: 16, fontWeight: FontWeight.bold),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                decoration: BoxDecoration(
                                  color: kPrimary.withValues(alpha: 0.2),
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: const Text(
                                  'TIER 3 · MITRA UMUM',
                                  style: TextStyle(
                                    color: Colors.black,
                                    fontSize: 9,
                                    fontWeight: FontWeight.bold,
                                    letterSpacing: 0.4,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Row(
                            children: [
                              Icon(Icons.two_wheeler, size: 14, color: textColorSecondary),
                              const SizedBox(width: 4),
                              Expanded(
                                child: Text(
                                  '$_vehiclePlate · $_vehicleBrand',
                                  style: TextStyle(color: textColorSecondary, fontSize: 12),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  GestureDetector(
                    onTap: () {
                      setState(() {
                        _isLeaderboardExpanded = !_isLeaderboardExpanded;
                        if (_isLeaderboardExpanded &&
                            _leaderboardFuture == null) {
                          _leaderboardFuture = _loadLeaderboardOnce();
                        }
                      });
                    },
                    child: Container(
                      width: 38,
                      height: 38,
                      decoration: BoxDecoration(
                        color: _isLeaderboardExpanded ? kPrimary.withValues(alpha: 0.2) : cardBg,
                        shape: BoxShape.circle,
                        boxShadow: [
                          BoxShadow(color: Colors.black.withValues(alpha: 0.05), blurRadius: 4, offset: const Offset(0, 2))
                        ],
                      ),
                      child: Icon(Icons.emoji_events_outlined, color: _isLeaderboardExpanded ? kPrimary : textColorSecondary, size: 20),
                    ),
                  ),
                  const SizedBox(width: 8),
                  StreamBuilder<int>(
                    stream: _unreadNotifStream ?? const Stream<int>.empty(),
                    builder: (context, notifSnap) {
                      final unread = notifSnap.data ?? 0;
                      return GestureDetector(
                        onTap: () {
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (context) => const NotificationsScreen(),
                            ),
                          );
                        },
                        child: Stack(
                          clipBehavior: Clip.none,
                          children: [
                            Container(
                              width: 38,
                              height: 38,
                              decoration: BoxDecoration(
                                color: cardBg,
                                shape: BoxShape.circle,
                                boxShadow: [
                                  BoxShadow(
                                    color: Colors.black.withValues(alpha: 0.05),
                                    blurRadius: 4,
                                    offset: const Offset(0, 2),
                                  ),
                                ],
                              ),
                              child: Icon(
                                Icons.notifications_outlined,
                                color: textColorSecondary,
                                size: 20,
                              ),
                            ),
                            if (unread > 0)
                              Positioned(
                                right: 2,
                                top: 2,
                                child: Container(
                                  width: 10,
                                  height: 10,
                                  decoration: BoxDecoration(
                                    color: kPrimary,
                                    shape: BoxShape.circle,
                                    border: Border.all(
                                      color: cardBg,
                                      width: 1.5,
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      );
                    },
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 20),

          // Availability Toggle
          InkWell(
            onTap: !_canTakeOrders ? _showVerificationWarningDialog : null,
            borderRadius: BorderRadius.circular(16),
            child: Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: cardBg,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: !_canTakeOrders
                      ? (_verificationStatus == 'rejected'
                          ? Colors.red.withValues(alpha: 0.45)
                          : Colors.orange.withValues(alpha: 0.5))
                      : borderColor,
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.02),
                    blurRadius: 8,
                    offset: const Offset(0, 2),
                  ),
                ],
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Row(
                      children: [
                        Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                            color: !_canTakeOrders
                                ? (_verificationStatus == 'rejected'
                                    ? Colors.red.withValues(alpha: 0.14)
                                    : Colors.orange.withValues(alpha: 0.15))
                                : kPrimary.withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Icon(
                            !_canTakeOrders
                                ? Icons.lock_clock_rounded
                                : Icons.electric_bolt,
                            color: !_canTakeOrders
                                ? (_verificationStatus == 'rejected'
                                    ? Colors.red
                                    : Colors.orange)
                                : kPrimary,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'Status Pekerjaan',
                                style: TextStyle(
                                  color: Colors.grey,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                !_canTakeOrders
                                    ? (_verificationStatus == 'rejected'
                                        ? 'Ditolak Admin · Belum Bisa Narik'
                                        : 'Menunggu Admin · Belum Bisa Narik')
                                    : (_effectiveOnline
                                        ? 'Mode: Siap Narik'
                                        : 'Mode: Istirahat'),
                                style: TextStyle(
                                  color: !_canTakeOrders
                                      ? (_verificationStatus == 'rejected'
                                          ? Colors.red
                                          : Colors.orange.shade700)
                                      : (_effectiveOnline
                                          ? kPrimary
                                          : textColorPrimary),
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.bold,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  Switch(
                    value: _effectiveOnline,
                    onChanged: (val) => _updateOnlineStatus(val),
                    activeThumbColor: kPrimary,
                    activeTrackColor: kPrimary.withValues(alpha: 0.5),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),

          // Live Device GPS Bar
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: cardBg,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: borderColor),
            ),
            child: Row(
              children: [
                Icon(
                  _isRealGps ? Icons.gps_fixed : Icons.location_searching,
                  color: _isRealGps ? Colors.green : Colors.orange,
                  size: 18,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _driverAddress,
                        style: TextStyle(
                          color: textColorPrimary,
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      Text(
                        '${_driverGps.latitude.toStringAsFixed(4)}, ${_driverGps.longitude.toStringAsFixed(4)}',
                        style: TextStyle(color: textColorSecondary, fontSize: 10),
                      ),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                  decoration: BoxDecoration(
                    color: _isRealGps
                        ? Colors.green.withValues(alpha: 0.14)
                        : kPrimary.withValues(alpha: 0.25),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    _isRealGps ? 'GPS ASLI' : 'SIMULASI MEDAN',
                    style: TextStyle(
                      color: _isRealGps ? Colors.green[700] : Colors.black87,
                      fontSize: 9,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                InkWell(
                  onTap: _initDeviceGps,
                  borderRadius: BorderRadius.circular(12),
                  child: const Padding(
                    padding: EdgeInsets.all(4),
                    child: Icon(Icons.refresh_rounded, color: kPrimary, size: 18),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildApprovalStatusBanner(bool isDark) {
    final isRejected = _verificationStatus == 'rejected';
    final isSuspended = !_isActive;
    final accent = (isRejected || isSuspended) ? Colors.red : Colors.orange;
    final tp = isDark ? Colors.white : const Color(0xFF0F172A);
    final ts = isDark ? const Color(0xFFCBD5E1) : const Color(0xFF475569);

    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 0, 24, 14),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: accent.withValues(alpha: isDark ? 0.16 : 0.1),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: accent.withValues(alpha: 0.55),
            width: 1.4,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  isRejected || isSuspended
                      ? Icons.cancel_outlined
                      : Icons.hourglass_top_rounded,
                  color: accent,
                  size: 20,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    isSuspended
                        ? 'Akun Dinonaktifkan Admin'
                        : (isRejected
                            ? 'Pendaftaran Driver Belum Disetujui'
                            : 'Menunggu Persetujuan Admin'),
                    style: TextStyle(
                      color: tp,
                      fontSize: 14,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: 0.2),
                    borderRadius: BorderRadius.circular(99),
                  ),
                  child: Text(
                    'BELUM BISA NARIK',
                    style: TextStyle(
                      color: accent,
                      fontSize: 9.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              isSuspended
                  ? 'Akun Anda sedang dinonaktifkan oleh Admin dan tidak dapat mengambil tumpangan.'
                  : (isRejected
                      ? 'Pengajuan Mitra Driver Umum Anda belum disetujui Admin. Anda belum bisa mengaktifkan Mode Siap Narik atau mengambil tumpangan.'
                      : 'Akun Anda sudah berhasil masuk! Namun Anda masih belum bisa narik atau mengambil tumpangan sebelum Admin memeriksa berkas KTP & foto BK motor serta menyetujui akun Anda.'),
              style: TextStyle(color: ts, fontSize: 12, height: 1.45),
            ),
            if (_verificationNote.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                'Catatan Admin: $_verificationNote',
                style: TextStyle(
                  color: tp,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildEarningsCard(bool isDark) {
    return GestureDetector(
      onTap: () => setState(() => _navIndex = 3), // Dompet
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
        child: Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: const Color(0xFF1A1A1A),
            borderRadius: BorderRadius.circular(24),
            boxShadow: [
              BoxShadow(
                color: kPrimary.withValues(alpha: 0.2),
                blurRadius: 15,
                offset: const Offset(0, 5),
              )
            ],
          ),
          child: Stack(
            children: [
              Positioned(
                right: -30,
                bottom: -30,
                child: Icon(
                  Icons.account_balance_wallet,
                  size: 140,
                  color: Colors.white.withValues(alpha: 0.05),
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'SALDO DOMPET GASPAY',
                    style: TextStyle(
                      color: Colors.grey,
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      letterSpacing: 1.5,
                    ),
                  ),
                  const SizedBox(height: 8),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.baseline,
                      textBaseline: TextBaseline.alphabetic,
                      children: [
                        const Text(
                          'Rp',
                          style: TextStyle(color: Colors.grey, fontSize: 14, fontWeight: FontWeight.bold),
                        ),
                        const SizedBox(width: 4),
                        Text(
                          _formatNumber(_walletBalance),
                          style: const TextStyle(
                            color: kPrimary,
                            fontSize: 32,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.trending_up, color: kPrimary, size: 14),
                            const SizedBox(width: 4),
                            Text(
                              'Hari ini: +Rp ${_formatNumber(_todayEarnings)}',
                              style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold),
                            ),
                          ],
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.moped, color: kPrimary, size: 14),
                            const SizedBox(width: 4),
                            Text(
                              '$_totalTrips Trip',
                              style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Rekomendasi Jam Sibuk Narik Kampus (dinamis real-time dari DriverShiftService & Firestore)
  Widget _buildScheduleShiftCard(bool isDark) {
    final cardBg = isDark ? const Color(0xFF1E293B) : Colors.white;
    final borderColor = isDark ? const Color(0xFF334110) : const Color(0xFFE2E8F0);
    final textColorPrimary = isDark ? Colors.white : const Color(0xFF0F172A);
    final now = DateTime.now();

    return StreamBuilder<DriverScheduleState>(
      stream: _shiftStream ?? Stream.value(DriverScheduleState.defaults(now)),
      builder: (context, snapshot) {
        final state = snapshot.data ?? DriverScheduleState.defaults(now);
        final picked = DriverShiftService.pickCurrentOrNextShift(state.shifts, now);
        final shift = picked?.shift;
        final isActive = picked?.status == 'Aktif Narik';
        final isTomorrow = picked?.isTomorrow == true;
        final badgeTop = isActive ? 'AKTIF' : (isTomorrow ? 'BESOK' : 'NEXT');
        final badgeTime = shift?.startLabel ?? '--:--';
        final title = shift?.title ?? 'Belum ada shift aktif';
        final zone = shift?.zone ?? 'Atur shift operasional di menu Jadwal';
        final onlineLabel =
            '${state.formattedOnlineDuration(now)} / ${state.weeklyTargetHours} Jam';

        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
          child: Column(
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Row(
                      children: [
                        const Icon(Icons.schedule, color: kPrimary, size: 20),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Shift & Jam Sibuk Kampus',
                            style: TextStyle(
                              color: textColorPrimary,
                              fontSize: 15,
                              fontWeight: FontWeight.bold,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  InkWell(
                    onTap: () => setState(() => _navIndex = 2), // Jadwal
                    child: Text(
                      'Lihat Shift',
                      style: TextStyle(
                        color: isDark ? kPrimary : const Color(0xFF65A30D),
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              InkWell(
                onTap: () => setState(() => _navIndex = 2),
                borderRadius: BorderRadius.circular(16),
                child: Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: cardBg,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: isActive ? kPrimary : borderColor,
                      width: isActive ? 1.5 : 1,
                    ),
                  ),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: isActive
                              ? const Color(0xFF1A1A1A)
                              : (isDark
                                  ? const Color(0xFF334155)
                                  : kBackgroundLight),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Column(
                          children: [
                            Text(
                              badgeTop,
                              style: TextStyle(
                                color: isActive ? kPrimary : Colors.grey,
                                fontSize: 10,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            Text(
                              badgeTime,
                              style: TextStyle(
                                color: isActive ? Colors.white : textColorPrimary,
                                fontSize: 18,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              title,
                              style: TextStyle(
                                color: textColorPrimary,
                                fontSize: 13.5,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Wrap(
                              spacing: 10,
                              runSpacing: 4,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Icon(
                                      Icons.location_city,
                                      size: 14,
                                      color: Colors.grey,
                                    ),
                                    const SizedBox(width: 4),
                                    Flexible(
                                      child: Text(
                                        zone,
                                        style: const TextStyle(
                                          color: Colors.grey,
                                          fontSize: 11.5,
                                        ),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                  ],
                                ),
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Icon(
                                      Icons.timer,
                                      size: 14,
                                      color: Colors.orange,
                                    ),
                                    const SizedBox(width: 4),
                                    Text(
                                      'Online: $onlineLabel',
                                      style: const TextStyle(
                                        color: Colors.orange,
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildLeaderboardSection(bool isDark) {
    final cardBg = isDark ? const Color(0xFF1E293B) : const Color(0xFFF1F5F9);
    final borderColor = isDark ? const Color(0xFF334110) : const Color(0xFFE2E8F0);
    final textColorPrimary = isDark ? Colors.white : const Color(0xFF0F172A);
    final myUid = FirebaseAuth.instance.currentUser?.uid ?? '';
    final todayKey = WalletService.todayDateKey();

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 0),
      child: Container(
        margin: const EdgeInsets.only(bottom: 16),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: cardBg,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: borderColor),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.05),
              blurRadius: 10,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: FutureBuilder<QuerySnapshot<Map<String, dynamic>>>(
          future: _leaderboardFuture,
          builder: (context, snapshot) {
            final docs = snapshot.data?.docs ?? [];
            final ranked = docs.map((d) {
              final data = d.data();
              final dateKey = (data['todayEarningsDate'] ?? '').toString();
              final rawToday = (data['todayEarnings'] as num?)?.toInt() ?? 0;
              final todayVal =
                  dateKey.isEmpty || dateKey == todayKey ? rawToday : 0;
              final trips = (data['totalTrips'] as num?)?.toInt() ?? 0;
              return (
                uid: d.id,
                name: (data['name'] ?? 'Driver Umum').toString(),
                todayEarnings: todayVal,
                trips: trips,
              );
            }).toList()
              ..sort((a, b) {
                final byEarn = b.todayEarnings.compareTo(a.todayEarnings);
                if (byEarn != 0) return byEarn;
                return b.trips.compareTo(a.trips);
              });
            final top = ranked.take(5).toList();

            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.emoji_events_rounded, color: Colors.amber, size: 16),
                    const SizedBox(width: 8),
                    const Expanded(
                      child: Text(
                        'Leaderboard Driver Umum',
                        style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                      ),
                    ),
                    InkWell(
                      borderRadius: BorderRadius.circular(99),
                      onTap: () => setState(
                        () => _leaderboardFuture = _loadLeaderboardOnce(),
                      ),
                      child: const Padding(
                        padding: EdgeInsets.all(4),
                        child: Icon(Icons.refresh_rounded, size: 16),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                if (top.isEmpty)
                  const Text(
                    'Belum ada data peringkat driver hari ini.',
                    style: TextStyle(color: Colors.grey, fontSize: 12),
                  )
                else
                  for (int i = 0; i < top.length; i++) ...[
                    if (i > 0) const Divider(height: 14),
                    _buildLeaderboardRow(
                      i + 1,
                      '${top[i].name} (${top[i].trips} trip)',
                      'Rp ${_formatNumber(top[i].todayEarnings)}',
                      top[i].uid == myUid,
                      textColorPrimary,
                    ),
                  ],
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildLeaderboardRow(int rank, String name, String amount, bool isMe, Color textColor) {
    return Row(
      children: [
        Container(
          width: 24,
          alignment: Alignment.center,
          child: Text(
            rank.toString(),
            style: TextStyle(
              color: rank == 1 ? Colors.amber : Colors.grey,
              fontWeight: FontWeight.bold,
              fontSize: 14,
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            name + (isMe ? ' (Anda)' : ''),
            style: TextStyle(
              color: textColor,
              fontSize: 13,
              fontWeight: isMe ? FontWeight.bold : FontWeight.normal,
            ),
          ),
        ),
        Text(
          amount,
          style: const TextStyle(
            color: kPrimary,
            fontSize: 13,
            fontWeight: FontWeight.bold,
          ),
        ),
      ],
    );
  }

  Widget _buildBottomNav(bool isDark) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 24),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF0F172A) : Colors.white,
        border: Border(top: BorderSide(color: isDark ? const Color(0xFF1E293B) : Colors.grey[100]!)),
      ),
      child: SafeArea(
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            _buildNavItem(Icons.grid_view_rounded, 'Home', 0, isDark, _navIndex == 0),
            _buildNavItem(Icons.moped, 'Orders', 1, isDark, _navIndex == 1),
            _buildNavItem(Icons.calendar_today, 'Jadwal', 2, isDark, _navIndex == 2),
            _buildNavItem(Icons.account_balance_wallet, 'Dompet', 3, isDark, _navIndex == 3),
            _buildNavItem(Icons.person_outline, 'Profil', 4, isDark, _navIndex == 4),
          ],
        ),
      ),
    );
  }

  Widget _buildNavItem(IconData icon, String label, int index, bool isDark, bool isActive) {
    final activeColor = kPrimary;
    final inactiveColor = isDark ? Colors.grey[500] : Colors.grey[400];
    final color = isActive ? activeColor : inactiveColor;

    return Expanded(
      child: InkWell(
        onTap: () {
          setState(() {
            _navIndex = index;
          });
        },
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Opacity(
            opacity: isActive ? 1.0 : 0.4,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, color: color, size: 28),
                const SizedBox(height: 4),
                Text(
                  label,
                  style: TextStyle(
                    color: isActive ? (isDark ? Colors.white : Colors.black) : color,
                    fontSize: 10,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _showHotspotRadarModal(bool isDark) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      backgroundColor: isDark ? const Color(0xFF1E293B) : Colors.white,
      builder: (ctx) => _HotspotRadarSheet(
        isDark: isDark,
        driverGps: _driverGps,
      ),
    );
  }

  String _formatNumber(int number) {
    return number.toString().replaceAllMapped(
      RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))'),
      (match) => '${match[1]}.',
    );
  }
}

class _HotspotRadarSheet extends StatefulWidget {
  final bool isDark;
  final LatLng driverGps;
  const _HotspotRadarSheet({required this.isDark, required this.driverGps});

  @override
  State<_HotspotRadarSheet> createState() => _HotspotRadarSheetState();
}

class _HotspotRadarSheetState extends State<_HotspotRadarSheet> {
  final MapController _radarMapController = MapController();
  int _selectedIndex = 0;
  bool _isMapReady = false;

  // Titik area strategis kampus USU (jumlah order dihitung real-time dari Firestore)
  static const _hotspots = [
    {'title': 'Pintu 1 USU & Jl. Dr. Mansyur', 'lat': 3.5658, 'lng': 98.6565, 'color': 0xFFC0F637},
    {'title': 'Fak. Teknik & Fasilkom-TI USU', 'lat': 3.5608, 'lng': 98.6542, 'color': 0xFF38BDF8},
    {'title': 'Perpustakaan & Pintu 4 USU', 'lat': 3.5595, 'lng': 98.6598, 'color': 0xFFFB923C},
    {'title': 'FMIPA & Teknik Elektro USU', 'lat': 3.5607, 'lng': 98.6545, 'color': 0xFFA78BFA},
    {'title': 'Vokasi & Fak. Pertanian USU', 'lat': 3.5577, 'lng': 98.6545, 'color': 0xFF34D399},
    {'title': 'FISIP & Fak. Ekonomi Bisnis USU', 'lat': 3.5582, 'lng': 98.6577, 'color': 0xFFF472B6},
  ];

  @override
  void dispose() {
    _radarMapController.dispose();
    super.dispose();
  }

  void _focusHotspot(int index) {
    final h = _hotspots[index];
    setState(() => _selectedIndex = index);
    if (_isMapReady) {
      _radarMapController.move(
        LatLng(h['lat'] as double, h['lng'] as double),
        15.6,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final mapStyle = widget.isDark ? GasMapStyle.dark : GasMapStyle.street;

    return SafeArea(
      child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: FirebaseFirestore.instance
            .collection('orders')
            .where('status', whereIn: ['searching', 'pending'])
            .limit(25)
            .snapshots(),
        builder: (context, orderSnap) {
          final liveOrders = orderSnap.data?.docs ?? [];
          final orderCoords = liveOrders.map((doc) {
            final d = doc.data();
            final lat = (d['pickupLat'] as num?)?.toDouble();
            final lng = (d['pickupLng'] as num?)?.toDouble();
            if (lat != null && lng != null) return LatLng(lat, lng);
            return MapRouteService.resolveCoordinate(
              (d['originAddress'] ?? '').toString(),
            );
          }).toList();

          int countNear(double lat, double lng) {
            final center = LatLng(lat, lng);
            int c = 0;
            for (final p in orderCoords) {
              if (MapRouteService.distanceInMeters(center, p) <= 900) c++;
            }
            return c;
          }

          return Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: Colors.grey.withValues(alpha: 0.4),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Expanded(
                      child: Row(
                        children: [
                          Icon(Icons.radar, color: kPrimary, size: 22),
                          SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Peta Area Ramai Kampus USU',
                              style: TextStyle(
                                fontSize: 17,
                                fontWeight: FontWeight.bold,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close),
                      onPressed: () => Navigator.pop(context),
                    ),
                  ],
                ),
                Text(
                  '${liveOrders.length} order aktif menunggu di sekitar kampus · Posisi GPS Anda ditandai di peta.',
                  style: const TextStyle(color: Colors.grey, fontSize: 12.5),
                ),
                const SizedBox(height: 12),

                // Peta Area Ramai Kampus + GPS Driver + Order Menunggu
                ClipRRect(
                  borderRadius: BorderRadius.circular(18),
                  child: SizedBox(
                    height: 220,
                    width: double.infinity,
                    child: GasKampusLiveMap(
                      mapController: _radarMapController,
                      mapStyle: mapStyle,
                      initialCenter: widget.driverGps,
                      initialZoom: 14.4,
                      onMapReady: () => _isMapReady = true,
                      markers: [
                        ...List.generate(_hotspots.length, (i) {
                          final h = _hotspots[i];
                          final isSelected = i == _selectedIndex;
                          final color = Color(h['color'] as int);
                          final liveCount = countNear(
                            h['lat'] as double,
                            h['lng'] as double,
                          );
                          return Marker(
                            point: LatLng(h['lat'] as double, h['lng'] as double),
                            width: 78,
                            height: 40,
                            child: GestureDetector(
                              onTap: () => _focusHotspot(i),
                              child: AnimatedContainer(
                                duration: const Duration(milliseconds: 200),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: isSelected
                                      ? kPrimary
                                      : const Color(0xFF1D2210),
                                  borderRadius: BorderRadius.circular(14),
                                  border: Border.all(
                                    color: isSelected ? Colors.black : color,
                                    width: 2,
                                  ),
                                  boxShadow: const [
                                    BoxShadow(
                                      color: Colors.black38,
                                      blurRadius: 5,
                                      offset: Offset(0, 2),
                                    ),
                                  ],
                                ),
                                child: Center(
                                  child: Text(
                                    '$liveCount Order',
                                    style: TextStyle(
                                      fontSize: 9.5,
                                      fontWeight: FontWeight.w900,
                                      color: isSelected
                                          ? Colors.black
                                          : Colors.white,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          );
                        }),
                        ...orderCoords.map(
                          (pt) => MapRouteService.buildPlacePinMarker(
                            point: pt,
                            label: 'Order',
                            color: Colors.orange,
                            icon: Icons.person_pin_circle_rounded,
                          ),
                        ),
                        MapRouteService.buildDriverMotorMarker(
                          point: widget.driverGps,
                          headingDegrees: 0,
                        ),
                      ],
                    ),
                  ),
                ),

                const SizedBox(height: 14),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 210),
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: _hotspots.length,
                    separatorBuilder: (context, index) =>
                        const SizedBox(height: 8),
                    itemBuilder: (context, index) {
                      final h = _hotspots[index];
                      final isSelected = index == _selectedIndex;
                      final color = Color(h['color'] as int);
                      final lat = h['lat'] as double;
                      final lng = h['lng'] as double;
                      final liveCount = countNear(lat, lng);
                      final distKm =
                          MapRouteService.distanceInMeters(
                            widget.driverGps,
                            LatLng(lat, lng),
                          ) /
                          1000.0;
                      return InkWell(
                        onTap: () => _focusHotspot(index),
                        borderRadius: BorderRadius.circular(12),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
                          decoration: BoxDecoration(
                            color: isSelected
                                ? kPrimary.withValues(alpha: 0.14)
                                : (widget.isDark
                                    ? const Color(0xFF0F172A)
                                    : const Color(0xFFF8FAFC)),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: isSelected
                                  ? kPrimary
                                  : (widget.isDark
                                      ? const Color(0xFF334155)
                                      : const Color(0xFFE2E8F0)),
                            ),
                          ),
                          child: Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.all(8),
                                decoration: BoxDecoration(
                                  color: color.withValues(alpha: 0.2),
                                  shape: BoxShape.circle,
                                ),
                                child: Icon(
                                  Icons.near_me,
                                  color: color,
                                  size: 16,
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      h['title'] as String,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 12.5,
                                      ),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      '$liveCount order menunggu · ${distKm.toStringAsFixed(1)} km dari lokasi Anda',
                                      style: const TextStyle(
                                        color: Colors.grey,
                                        fontSize: 11,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 6),
                              IconButton(
                                tooltip: 'Navigasi ke ${h['title']}',
                                onPressed: () {
                                  MapRouteService.openGoogleMapsNavigation(
                                    origin: widget.driverGps,
                                    destination: LatLng(lat, lng),
                                  );
                                },
                                icon: const Icon(
                                  Icons.directions_rounded,
                                  color: kPrimary,
                                  size: 20,
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
