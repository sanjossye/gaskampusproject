import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:latlong2/latlong.dart';
import '../orders/driver_orders_screen.dart';
import '../jadwal/driver_jadwal_screen.dart';
import '../profile/driver_profile_screen.dart';
import '../../notifications_screen.dart';
import '../../wallet_screen.dart';
import '../../../models/user_model.dart';
import '../../../services/map_route_service.dart';
import '../../../services/notification_service.dart';
import '../../../services/ride_dispatch_service.dart';
import '../../../services/wallet_service.dart';
import '../../../services/zone_service.dart';
import '../../../widgets/driver_food_orders_section.dart';
import '../../../widgets/driver_ride_orders_section.dart';

const Color kPrimary = Color(0xFFC0F637);
const Color kBackgroundLight = Color(0xFFF7F8F5);
const Color kBackgroundDark = Color(0xFF1D2210);

class DriverHomeScreen extends StatefulWidget {
  const DriverHomeScreen({super.key});

  @override
  State<DriverHomeScreen> createState() => _DriverHomeScreenState();
}

class _DriverHomeScreenState extends State<DriverHomeScreen> {
  final RideDispatchService _dispatch = RideDispatchService();
  bool _isWorking = false;
  int _navIndex = 0;
  bool _isLeaderboardExpanded = false;

  String _driverName = 'Driver Mahasiswa';
  String _facultyLabel = 'Universitas Sumatera Utara';
  String _vehicleBrand = 'Motor Kampus';
  String _vehiclePlate = '-';
  int _walletBalance = 0;
  int _todayEarnings = 0;
  int _totalTrips = 0;
  String? _activeOrderId;
  bool _isVerified = false;
  bool _isActive = true;
  String _verificationStatus = 'pending';
  String _verificationNote = '';
  bool _profileLoaded = false;

  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _userSub;
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _walletSub;
  Timer? _presenceTimer;

  bool get _canTakeOrders =>
      _isActive && _isVerified && _verificationStatus == 'approved';
  bool get _effectiveOnline => _canTakeOrders && _isWorking;

  LatLng _driverGps = MapRouteService.lastKnownDriverGps?.position ??
      MapRouteService.defaultDriverSpawn;
  StreamSubscription<DriverGpsResult>? _gpsSub;

  @override
  void initState() {
    super.initState();
    _listenDriverProfile();
    _initDeviceGps();
    _presenceTimer = Timer.periodic(
      const Duration(seconds: 15),
      (_) => _syncPresence(),
    );
  }

  void _listenDriverProfile() {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;
    _userSub = FirebaseFirestore.instance
        .collection('users')
        .doc(user.uid)
        .snapshots()
        .listen((doc) {
      if (!doc.exists || !mounted) return;
      final data = doc.data() ?? {};
      final profile = (data['driverProfile'] as Map<String, dynamic>?) ?? {};
      final verified = data['isVerified'] == true;
      final active = data['isActive'] != false;
      final status = UserModel.resolveVerificationStatus(data);
      final note = (data['verificationNote'] ?? '').toString().trim();
      final canDrive = active && verified && status == 'approved';
      final rawFaculty = (data['facultas'] ?? '').toString().trim();
      final todayKey = WalletService.todayDateKey();
      final storedDate = (data['todayEarningsDate'] ?? '').toString();
      final rawToday = (data['todayEarnings'] as num?)?.toInt() ?? 0;
      final resolvedToday =
          storedDate.isEmpty || storedDate == todayKey ? rawToday : 0;
      final activeOrderRaw = (data['activeOrderId'] ?? '').toString().trim();

      setState(() {
        _profileLoaded = true;
        _driverName = (data['name'] ?? _driverName).toString();
        if (rawFaculty.isNotEmpty) {
          _facultyLabel = '${facultyDisplayName(rawFaculty)} - USU';
        }
        _vehicleBrand =
            (data['vehicleBrand'] ?? profile['vehicleBrand'] ?? _vehicleBrand)
                .toString();
        _vehiclePlate =
            (data['vehiclePlate'] ?? profile['vehiclePlate'] ?? _vehiclePlate)
                .toString();
        _totalTrips =
            (data['totalTrips'] as num?)?.toInt() ??
            (profile['totalTrips'] as num?)?.toInt() ??
            _totalTrips;
        _todayEarnings = resolvedToday;
        _activeOrderId = activeOrderRaw.isEmpty ? null : activeOrderRaw;
        _isVerified = verified;
        _isActive = active;
        _verificationStatus = status;
        _verificationNote = note;
        if (!canDrive) {
          _isWorking = false;
        } else if (data['isOnline'] is bool) {
          _isWorking = data['isOnline'] as bool;
        }
      });
      _syncPresence();
    });

    _walletSub = FirebaseFirestore.instance
        .collection('wallets')
        .doc(user.uid)
        .snapshots()
        .listen((doc) {
      if (!doc.exists || !mounted) return;
      final data = doc.data() ?? {};
      setState(() {
        _walletBalance = (data['balance'] as num?)?.toInt() ?? _walletBalance;
      });
    });
  }

  Future<void> _syncPresence() async {
    if (!_profileLoaded) return;
    await _dispatch.syncDriverPresence(
      isOnline: _effectiveOnline,
      canTakeOrders: _canTakeOrders,
      position: _driverGps,
      role: 'driver_kampus',
      name: _driverName,
      vehicleBrand: _vehicleBrand,
      vehiclePlate: _vehiclePlate,
    );
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid != null && _activeOrderId != null && _activeOrderId!.isNotEmpty) {
      await MapRouteService.syncDriverLocation(
        driverId: uid,
        position: _driverGps,
        activeOrderId: _activeOrderId,
      );
    }
  }

  Future<void> _updateOnlineStatus(bool val) async {
    if (val && !_canTakeOrders) {
      _showApprovalRequiredDialog();
      return;
    }
    setState(() => _isWorking = val);
    await _syncPresence();
    final user = FirebaseAuth.instance.currentUser;
    if (user != null) {
      try {
        await FirebaseFirestore.instance.collection('users').doc(user.uid).set({
          'isOnline': val,
          'lastSeenAt': DateTime.now().toIso8601String(),
          'updatedAt': DateTime.now().toIso8601String(),
        }, SetOptions(merge: true));
      } catch (_) {}
    }
  }

  void _showApprovalRequiredDialog() {
    final isRejected = _verificationStatus == 'rejected';
    final isSuspended = !_isActive;
    final title = isSuspended
        ? 'Akun Dinonaktifkan Admin'
        : (isRejected
            ? 'Pendaftaran Belum Disetujui'
            : 'Menunggu Persetujuan Admin');
    final body = isSuspended
        ? 'Akun Anda sedang dinonaktifkan Admin sehingga tidak dapat narik atau mengambil tumpangan.'
        : (isRejected
            ? 'Pendaftaran Driver Mahasiswa Anda belum disetujui Admin sehingga belum bisa mengambil tumpangan.${_verificationNote.isNotEmpty ? '\n\nCatatan Admin: $_verificationNote' : ''}'
            : 'Akun Driver Mahasiswa Anda sudah berhasil masuk, namun masih menunggu persetujuan Admin sebelum bisa mengaktifkan Mode Siap Narik dan mengambil tumpangan.${_verificationNote.isNotEmpty ? '\n\nCatatan Admin: $_verificationNote' : ''}');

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
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ],
        ),
        content: Text(body, style: const TextStyle(fontSize: 13, height: 1.45)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Mengerti'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: kPrimary,
              foregroundColor: Colors.black,
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            onPressed: () {
              Navigator.pop(ctx);
              setState(() => _navIndex = 4);
            },
            child: const Text(
              'Lihat Profil',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _initDeviceGps() async {
    final gps = await MapRouteService.getCurrentDriverPosition();
    if (!mounted) return;
    setState(() => _driverGps = gps.position);
    _syncPresence();

    _gpsSub = MapRouteService.watchDriverPosition().listen((liveGps) {
      if (!mounted) return;
      final moved =
          MapRouteService.distanceInMeters(_driverGps, liveGps.position);
      setState(() => _driverGps = liveGps.position);
      if (moved > 25) {
        _syncPresence();
      }
    });
  }

  @override
  void dispose() {
    _presenceTimer?.cancel();
    _userSub?.cancel();
    _walletSub?.cancel();
    _gpsSub?.cancel();
    _dispatch.syncDriverPresence(
      isOnline: false,
      position: _driverGps,
      role: 'driver_kampus',
      name: _driverName,
      vehicleBrand: _vehicleBrand,
      vehiclePlate: _vehiclePlate,
    );
    super.dispose();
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
        driverRole: 'driver_kampus',
        vehicleBrand: _vehicleBrand,
        vehiclePlate: _vehiclePlate,
        driverPosition: _driverGps,
        onOrderAccepted: () {
          if (mounted) setState(() => _navIndex = 0);
        },
        child: _buildBodyContent(isDark),
      ),
      bottomNavigationBar: _buildBottomNav(isDark),
      floatingActionButton: _navIndex == 0 ? Container(
        margin: const EdgeInsets.only(bottom: 16),
        width: 56,
        height: 56,
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF1E293B) : Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: kPrimary, width: 2),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.1),
              blurRadius: 10,
              offset: const Offset(0, 4),
            )
          ],
        ),
        child: InkWell(
          onTap: () => _showCampusRadarModal(isDark),
          borderRadius: BorderRadius.circular(14),
          child: const Center(
            child: Icon(Icons.map_rounded, color: kPrimary, size: 28),
          ),
        ),
      ) : null,
    );
  }

  Widget _buildBodyContent(bool isDark) {
    if (_navIndex == 1) {
      return DriverOrdersScreen(
        onBack: () => setState(() => _navIndex = 0),
      );
    }
    
    if (_navIndex == 2) {
      return DriverJadwalScreen(
        onBack: () => setState(() => _navIndex = 0),
      );
    }
    
    if (_navIndex == 3) {
      return WalletScreen(
        onBack: () => setState(() => _navIndex = 0),
      );
    }
    
    if (_navIndex == 4) {
      return DriverProfileScreen(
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
              driverRole: 'driver_kampus',
              vehicleBrand: _vehicleBrand,
              vehiclePlate: _vehiclePlate,
              driverPosition: _driverGps,
            ),
            DriverFoodOrdersSection(
              driverName: _driverName,
              canTakeOrders: _canTakeOrders,
            ),
            _buildEarningsCard(isDark),
            _buildScheduleCard(isDark),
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
              Row(
                children: [
                  Stack(
                    children: [
                      Container(
                        width: 48,
                        height: 48,
                        decoration: BoxDecoration(
                          color: kPrimary.withOpacity(0.18),
                          shape: BoxShape.circle,
                          border: Border.all(color: kPrimary, width: 2),
                        ),
                        child: const Center(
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
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Text(_driverName,
                              style: TextStyle(color: textColorPrimary, fontSize: 18, fontWeight: FontWeight.bold)),
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                            decoration: BoxDecoration(
                              color: kPrimary.withOpacity(0.2),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: const Text(
                              'STUDENT DRIVER',
                              style: TextStyle(
                                  color: Colors.black, fontSize: 10, fontWeight: FontWeight.bold, letterSpacing: 0.5),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          Icon(Icons.location_on, size: 14, color: textColorSecondary),
                          const SizedBox(width: 4),
                          Text(_facultyLabel,
                              style: TextStyle(color: textColorSecondary, fontSize: 12)),
                        ],
                      ),
                    ],
                  ),
                ],
              ),
              Row(
                children: [
                  GestureDetector(
                    onTap: () {
                      setState(() {
                        _isLeaderboardExpanded = !_isLeaderboardExpanded;
                      });
                    },
                    child: Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: _isLeaderboardExpanded ? kPrimary.withOpacity(0.2) : cardBg,
                        shape: BoxShape.circle,
                        boxShadow: [
                          BoxShadow(color: Colors.black.withOpacity(0.05), blurRadius: 4, offset: const Offset(0, 2))
                        ],
                      ),
                      child: Icon(Icons.emoji_events_outlined, color: _isLeaderboardExpanded ? kPrimary : textColorSecondary),
                    ),
                  ),
                  const SizedBox(width: 8),
                  StreamBuilder<int>(
                    stream: FirebaseAuth.instance.currentUser?.uid != null
                        ? NotificationService.streamUnreadCount(
                            FirebaseAuth.instance.currentUser!.uid,
                          )
                        : const Stream<int>.empty(),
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
                              width: 40,
                              height: 40,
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
          const SizedBox(height: 24),
          // Availability Toggle
          InkWell(
            onTap: !_canTakeOrders ? _showApprovalRequiredDialog : null,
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
                                : kPrimary.withValues(alpha: 0.14),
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
                    onChanged: _updateOnlineStatus,
                    activeThumbColor: kPrimary,
                    activeTrackColor: kPrimary.withValues(alpha: 0.5),
                  ),
                ],
              ),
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
                      ? 'Pengajuan Driver Mahasiswa Anda ditolak oleh Admin. Anda belum bisa mengaktifkan Mode Siap Narik atau mengambil tumpangan.'
                      : 'Akun Anda sudah berhasil masuk! Namun Anda masih belum bisa narik atau mengambil tumpangan sebelum Admin memeriksa berkas KTM & foto BK motor serta menyetujui akun Anda.'),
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
      onTap: () => setState(() => _navIndex = 3), // Navigasi ke tab Dompet
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
        child: Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: const Color(0xFF1A1A1A),
            borderRadius: BorderRadius.circular(24),
            boxShadow: [
              BoxShadow(
                color: kPrimary.withOpacity(0.2),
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
                  color: Colors.white.withOpacity(0.05),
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
                          style: TextStyle(
                            color: Colors.grey,
                            fontSize: 14,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(width: 4),
                        Text(
                          WalletService.formatRupiah(_walletBalance),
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
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.trending_up,
                              color: kPrimary,
                              size: 14,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              'Hari ini: +Rp ${WalletService.formatRupiah(_todayEarnings)}',
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 6,
                        ),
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
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                              ),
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

  Widget _buildScheduleCard(bool isDark) {
    final cardBg = isDark ? const Color(0xFF1E293B) : Colors.white;
    final borderColor = isDark ? const Color(0xFF334110) : const Color(0xFFE2E8F0);
    final textColorPrimary = isDark ? Colors.white : const Color(0xFF0F172A);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  const Icon(Icons.auto_stories, color: kPrimary, size: 20),
                  const SizedBox(width: 8),
                  Text('Jadwal Kuliah Hari Ini',
                      style: TextStyle(color: textColorPrimary, fontSize: 16, fontWeight: FontWeight.bold)),
                ],
              ),
            ],
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: cardBg,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: borderColor),
            ),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: isDark ? const Color(0xFF334155) : kBackgroundLight,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Column(
                    children: [
                      const Text('NEXT', style: TextStyle(color: Colors.grey, fontSize: 10, fontWeight: FontWeight.bold)),
                      Text('10:00',
                          style: TextStyle(color: textColorPrimary, fontSize: 18, fontWeight: FontWeight.w900)),
                    ],
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Kalkulus II',
                          style: TextStyle(color: textColorPrimary, fontSize: 14, fontWeight: FontWeight.bold)),
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          Row(
                            children: const [
                              Icon(Icons.apartment, size: 14, color: Colors.grey),
                              SizedBox(width: 4),
                              Text('Gedung C, R.302', style: TextStyle(color: Colors.grey, fontSize: 12)),
                            ],
                          ),
                          const SizedBox(width: 12),
                          Row(
                            children: const [
                              Icon(Icons.timer, size: 14, color: Colors.orange),
                              SizedBox(width: 4),
                              Text('Mulai dlm 45m',
                                  style: TextStyle(
                                      color: Colors.orange, fontSize: 12, fontWeight: FontWeight.w500)),
                            ],
                          ),
                        ],
                      )
                    ],
                  ),
                )
              ],
            ),
          )
        ],
      ),
    );
  }

  void _showCampusRadarModal(bool isDark) {
    final mapStyle = isDark ? GasMapStyle.dark : GasMapStyle.street;
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: isDark ? const Color(0xFF1E293B) : Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => SafeArea(
        child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
          stream: FirebaseFirestore.instance
              .collection('orders')
              .where('status', whereIn: ['searching', 'pending'])
              .snapshots(),
          builder: (context, snap) {
            final waitingDocs = snap.data?.docs ?? [];
            final orderPins = waitingDocs.map((doc) {
              final d = doc.data();
              final lat = (d['pickupLat'] as num?)?.toDouble();
              final lng = (d['pickupLng'] as num?)?.toDouble();
              final pos = (lat != null && lng != null)
                  ? LatLng(lat, lng)
                  : MapRouteService.resolveCoordinate(
                      (d['originAddress'] ?? '').toString(),
                    );
              return MapRouteService.buildPlacePinMarker(
                point: pos,
                label: (d['passengerName'] ?? 'Order').toString(),
                color: Colors.orange,
                icon: Icons.person_pin_circle_rounded,
              );
            }).toList();

            return Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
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
                      const Row(
                        children: [
                          Icon(Icons.radar_rounded, color: kPrimary, size: 22),
                          SizedBox(width: 8),
                          Text(
                            'Peta Radar Kampus USU',
                            style: TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ],
                      ),
                      IconButton(
                        icon: const Icon(Icons.close),
                        onPressed: () => Navigator.pop(ctx),
                      ),
                    ],
                  ),
                  Text(
                    '${waitingDocs.length} order aktif menunggu di sekitar USU · Posisi GPS Anda aktif.',
                    style: const TextStyle(color: Colors.grey, fontSize: 12),
                  ),
                  const SizedBox(height: 12),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(18),
                    child: SizedBox(
                      height: 280,
                      width: double.infinity,
                      child: GasKampusLiveMap(
                        mapStyle: mapStyle,
                        initialCenter: _driverGps,
                        initialZoom: 14.6,
                        markers: [
                          ...orderPins,
                          MapRouteService.buildDriverMotorMarker(
                            point: _driverGps,
                            headingDegrees: 0,
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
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
        child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
          stream: FirebaseFirestore.instance
              .collection('users')
              .where('role', isEqualTo: 'driver_kampus')
              .snapshots(),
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
                name: (data['name'] ?? 'Driver Mahasiswa').toString(),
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
                    const Icon(
                      Icons.emoji_events_rounded,
                      color: Colors.amber,
                      size: 16,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      'Leaderboard Driver Mahasiswa (Real-Time)',
                      style: TextStyle(
                        color: textColorPrimary,
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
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
                    if (i > 0) const Divider(height: 12),
                    _buildLeaderboardItem(
                      i + 1,
                      '${top[i].name} (${top[i].trips} trip)',
                      'Rp ${WalletService.formatRupiah(top[i].todayEarnings)}',
                      isDark,
                      top[i].uid == myUid,
                    ),
                  ],
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildLeaderboardItem(int rank, String name, String amount, bool isDark, bool isMe) {
    final textColor = isDark ? Colors.white : const Color(0xFF0F172A);
    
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
          style: TextStyle(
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
                Text(label,
                    style: TextStyle(
                        color: isActive ? (isDark ? Colors.white : Colors.black) : color,
                        fontSize: 10,
                        fontWeight: FontWeight.bold)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
