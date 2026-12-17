import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';
import '../../../services/map_route_service.dart';
import '../../../services/wallet_service.dart';
import '../../driver_umum_pages/orders/driver_umum_navigation_screen.dart';

const Color kPrimary = Color(0xFFC0F637);
const Color kPrimaryDeep = Color(0xFF65A30D);
const Color kBackgroundLight = Color(0xFFF7F8F5);
const Color kBackgroundDark = Color(0xFF1D2210);

/// Riwayat & Pesanan Driver Mahasiswa — 100% data nyata real-time dari Firestore
/// (`orders` dengan `driverId == uid`), tanpa data dummy.
/// Menggunakan layar navigasi terpadu [DriverUmumNavigationScreen] & komisi ringan 10%.
class DriverOrdersScreen extends StatefulWidget {
  final VoidCallback onBack;
  const DriverOrdersScreen({super.key, required this.onBack});

  @override
  State<DriverOrdersScreen> createState() => _DriverOrdersScreenState();
}

class _DriverOrdersScreenState extends State<DriverOrdersScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  Stream<QuerySnapshot<Map<String, dynamic>>>? _ordersStream;
  LatLng _devicePos =
      MapRouteService.lastKnownDriverGps?.position ??
      MapRouteService.defaultDriverSpawn;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid != null) {
      _ordersStream = FirebaseFirestore.instance
          .collection('orders')
          .where('driverId', isEqualTo: uid)
          .snapshots()
          .asBroadcastStream();
    }
    _loadDeviceGps();
  }

  Future<void> _loadDeviceGps() async {
    final gps = await MapRouteService.getCurrentDriverPosition();
    if (!mounted) return;
    setState(() => _devicePos = gps.position);
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  DateTime _parseOrderDate(Map<String, dynamic> data) {
    for (final key in ['completedAt', 'updatedAt', 'createdAt']) {
      final raw = data[key];
      if (raw is Timestamp) return raw.toDate();
      if (raw is String) {
        final parsed = DateTime.tryParse(raw);
        if (parsed != null) return parsed;
      }
    }
    return DateTime.fromMillisecondsSinceEpoch(0);
  }

  String _formatDateLabel(DateTime dt) {
    if (dt.millisecondsSinceEpoch == 0) return '-';
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final day = DateTime(dt.year, dt.month, dt.day);
    final hh = dt.hour.toString().padLeft(2, '0');
    final mm = dt.minute.toString().padLeft(2, '0');
    if (day == today) return 'Hari Ini, $hh:$mm';
    if (day == today.subtract(const Duration(days: 1))) {
      return 'Kemarin, $hh:$mm';
    }
    const months = [
      '',
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'Mei',
      'Jun',
      'Jul',
      'Agu',
      'Sep',
      'Okt',
      'Nov',
      'Des',
    ];
    return '${dt.day} ${months[dt.month]} ${dt.year}, $hh:$mm';
  }

  String _serviceLabel(Map<String, dynamic> data) {
    final raw = (data['serviceType'] ?? data['vehicleMode'] ?? 'GasRide')
        .toString()
        .toLowerCase();
    if (raw.contains('makan') || raw.contains('food')) return 'GasMakan';
    if (raw.contains('titip')) return 'GasTitip';
    return 'GasRide';
  }

  int _orderFare(Map<String, dynamic> data) {
    final raw = data['fareAmount'] ?? data['totalPrice'] ?? data['price'] ?? 0;
    if (raw is num) return raw.toInt();
    final digits = raw.toString().replaceAll(RegExp(r'[^0-9]'), '');
    return int.tryParse(digits) ?? 0;
  }

  int _orderNetEarnings(Map<String, dynamic> data) {
    final net = (data['netEarnings'] as num?)?.toInt();
    if (net != null && net > 0) return net;
    final fare = _orderFare(data);
    final comm = (data['commissionAmount'] as num?)?.toInt();
    if (comm != null && comm >= 0) return (fare - comm).clamp(0, fare);
    // Driver Mahasiswa: komisi ringan 10% -> bersih 90%
    return (fare * 0.90).round();
  }

  String _pickupOf(Map<String, dynamic> data) =>
      (data['pickupAddress'] ??
              data['originAddress'] ??
              data['storeAddress'] ??
              'Titik Jemput')
          .toString();

  String _dropoffOf(Map<String, dynamic> data) =>
      (data['dropoffAddress'] ?? data['destinationAddress'] ?? 'Lokasi Tujuan')
          .toString();

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bgColor = isDark ? const Color(0xFF0F172A) : kBackgroundLight;
    final textColor = isDark
        ? const Color(0xFFF1F5F9)
        : const Color(0xFF0F172A);
    final borderColor = isDark
        ? const Color(0xFF1E293B)
        : const Color(0xFFE2E8F0);
    final uid = FirebaseAuth.instance.currentUser?.uid;

    return Container(
      color: bgColor,
      child: SafeArea(
        child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
          stream: _ordersStream ?? const Stream.empty(),
          builder: (context, snapshot) {
            final allOrders = (snapshot.data?.docs ?? []).map((d) {
              final map = Map<String, dynamic>.from(d.data());
              map['_docId'] = d.id;
              return map;
            }).toList()
              ..sort(
                (a, b) => _parseOrderDate(b).compareTo(_parseOrderDate(a)),
              );

            final activeOrders = allOrders.where((o) {
              final st = (o['status'] ?? '').toString().toLowerCase();
              return st == 'accepted' ||
                  st == 'onpickup' ||
                  st == 'arrived' ||
                  st == 'ontrip' ||
                  st == 'on_trip' ||
                  st == 'delivering' ||
                  st == 'going_to_merchant' ||
                  st == 'picked_up';
            }).toList();

            final completedOrders = allOrders.where((o) {
              final st = (o['status'] ?? '').toString().toLowerCase();
              return st == 'completed' || st == 'done' || st == 'finished';
            }).toList();

            final cancelledOrders = allOrders.where((o) {
              final st = (o['status'] ?? '').toString().toLowerCase();
              return st == 'cancelled' || st == 'canceled';
            }).toList();

            final isWaiting =
                snapshot.connectionState == ConnectionState.waiting &&
                !snapshot.hasData;

            return Column(
              children: [
                // Header
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 12,
                  ),
                  child: Row(
                    children: [
                      InkWell(
                        onTap: widget.onBack,
                        borderRadius: BorderRadius.circular(20),
                        child: Container(
                          width: 44,
                          height: 44,
                          alignment: Alignment.center,
                          child: Icon(Icons.arrow_back, color: textColor),
                        ),
                      ),
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.only(right: 44),
                          child: Text(
                            'Riwayat Driver Mahasiswa',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: textColor,
                              fontSize: 17.5,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

                // TabBar
                Container(
                  decoration: BoxDecoration(
                    border: Border(bottom: BorderSide(color: borderColor)),
                  ),
                  child: TabBar(
                    controller: _tabController,
                    indicatorColor: kPrimary,
                    indicatorWeight: 3,
                    labelColor: textColor,
                    unselectedLabelColor: const Color(0xFF94A3B8),
                    labelStyle: const TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.bold,
                    ),
                    unselectedLabelStyle: const TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                    ),
                    tabs: [
                      Tab(text: 'Aktif (${activeOrders.length})'),
                      Tab(text: 'Selesai (${completedOrders.length})'),
                      Tab(text: 'Batal (${cancelledOrders.length})'),
                    ],
                  ),
                ),

                // Main Content
                Expanded(
                  child: uid == null
                      ? _buildEmptyState(
                          isDark: isDark,
                          icon: Icons.lock_outline_rounded,
                          title: 'Belum Login',
                          subtitle:
                              'Silakan masuk dengan akun Driver Mahasiswa untuk melihat riwayat nyata Anda.',
                        )
                      : isWaiting
                          ? const Center(
                              child: CircularProgressIndicator(color: kPrimary),
                            )
                          : TabBarView(
                              controller: _tabController,
                              children: [
                                _buildActiveTab(isDark, activeOrders),
                                _buildCompletedTab(isDark, completedOrders),
                                _buildCancelledTab(isDark, cancelledOrders),
                              ],
                            ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildActiveTab(bool isDark, List<Map<String, dynamic>> orders) {
    if (orders.isEmpty) {
      return _buildEmptyState(
        isDark: isDark,
        icon: Icons.two_wheeler_rounded,
        title: 'Belum Ada Pesanan Aktif',
        subtitle:
            'Pesanan Antar, GasMakan, atau GasTitip yang sedang Anda jemput/antar akan muncul real-time di sini.',
      );
    }

    final cardBg = isDark ? const Color(0xFF1E293B) : Colors.white;
    final borderColor = isDark
        ? const Color(0xFF334155)
        : const Color(0xFFE2E8F0);
    final textColor = isDark ? Colors.white : const Color(0xFF0F172A);
    final textMuted = isDark
        ? const Color(0xFF94A3B8)
        : const Color(0xFF64748B);

    return ListView.separated(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.all(16).copyWith(bottom: 100),
      itemCount: orders.length,
      separatorBuilder: (_, _) => const SizedBox(height: 16),
      itemBuilder: (context, index) {
        final order = orders[index];
        final orderId = (order['orderId'] ?? order['_docId'] ?? '').toString();
        final passengerName =
            (order['passengerName'] ?? order['customerName'] ?? 'Mahasiswa')
                .toString();
        final pickup = _pickupOf(order);
        final dropoff = _dropoffOf(order);
        final fare = _orderFare(order);
        final payment =
            (order['paymentMethod'] ?? 'GasPay').toString().toUpperCase();
        final service = _serviceLabel(order);
        final zone = (order['destinationZoneId'] ?? 'Area USU').toString();
        final isOneWay = order['matchTier'] == 1;
        final metrics = MapRouteService.estimateMetricsFromDevice(
          _devicePos,
          pickup,
        );
        final km = (metrics['distanceKm'] as double).toStringAsFixed(1);
        final eta = metrics['etaMinutes'] as int;

        return Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: cardBg,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: borderColor),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.03),
                blurRadius: 8,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      color: const Color(0xFF1A1A1A),
                      shape: BoxShape.circle,
                      border: Border.all(color: kPrimary, width: 2),
                    ),
                    child: const Icon(Icons.school_rounded, color: kPrimary),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          passengerName,
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                            color: textColor,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '$service${isOneWay ? ' · One-Way Tier 1' : ''} • ${_formatDateLabel(_parseOrderDate(order))}',
                          style: TextStyle(fontSize: 12, color: textMuted),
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
                      color: kPrimary,
                      borderRadius: BorderRadius.circular(99),
                    ),
                    child: Text(
                      (order['status'] ?? 'AKTIF').toString().toUpperCase(),
                      style: const TextStyle(
                        color: Color(0xFF0F172A),
                        fontSize: 10,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              _buildRouteBlock(
                isDark: isDark,
                pickup: pickup,
                dropoff: dropoff,
                textColor: textColor,
                textMuted: textMuted,
              ),
              const SizedBox(height: 14),
              Container(
                margin: const EdgeInsets.only(bottom: 12),
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: kPrimary.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.my_location,
                      size: 15,
                      color: isDark ? kPrimary : kBackgroundDark,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Estimasi ke jemput: $km km (~$eta mnt)',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          color: isDark ? kPrimary : kBackgroundDark,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(vertical: 14),
                decoration: BoxDecoration(
                  border: Border(top: BorderSide(color: borderColor)),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Row(
                      children: [
                        Icon(Icons.payments_outlined, color: textMuted),
                        const SizedBox(width: 8),
                        Text(
                          'Rp ${WalletService.formatRupiah(fare)}',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                            color: textColor,
                          ),
                        ),
                      ],
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: isDark
                            ? const Color(0xFF0F172A)
                            : const Color(0xFFF1F5F9),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        '$payment · Komisi 10%',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          color: textMuted,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              SizedBox(
                width: double.infinity,
                height: 50,
                child: ElevatedButton.icon(
                  onPressed: () {
                    final pickupLat = (order['pickupLat'] as num?)?.toDouble();
                    final pickupLng = (order['pickupLng'] as num?)?.toDouble();
                    final destLat = (order['destLat'] as num?)?.toDouble();
                    final destLng = (order['destLng'] as num?)?.toDouble();
                    final currentStatus =
                        (order['status'] ?? 'onPickup').toString();
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => DriverUmumNavigationScreen(
                          orderId: orderId,
                          passengerName: passengerName,
                          passengerRole:
                              (order['passengerRole'] ?? 'Mahasiswa GasKampus')
                                  .toString(),
                          fareAmount: fare,
                          pickupAddress: pickup,
                          dropoffAddress: dropoff,
                          paymentMethod:
                              (order['paymentMethod'] ?? 'GasPay').toString(),
                          zone: zone,
                          pickupLatLng: (pickupLat != null && pickupLng != null)
                              ? LatLng(pickupLat, pickupLng)
                              : null,
                          dropoffLatLng: (destLat != null && destLng != null)
                              ? LatLng(destLat, destLng)
                              : null,
                          passengerId: (order['passengerId'] ?? '').toString(),
                          initiallyArrived: currentStatus == 'arrived',
                          initialStatus: currentStatus,
                          serviceType:
                              (order['serviceType'] ?? 'antar').toString(),
                          itemsDescription:
                              (order['items'] ?? '').toString().trim().isEmpty
                                  ? null
                                  : (order['items'] ?? '').toString().trim(),
                          driverRole: 'driver_kampus',
                        ),
                      ),
                    );
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: kPrimary,
                    foregroundColor: const Color(0xFF0F172A),
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  icon: const Icon(Icons.navigation_rounded, size: 18),
                  label: const Text(
                    'JALANKAN NAVIGASI',
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildCompletedTab(bool isDark, List<Map<String, dynamic>> orders) {
    if (orders.isEmpty) {
      return _buildEmptyState(
        isDark: isDark,
        icon: Icons.history_rounded,
        title: 'Belum Ada Riwayat Selesai',
        subtitle:
            'Setelah Anda menyelesaikan perjalanan, pendapatan bersih (90%) & riwayat nyata akan tercatat di sini.',
      );
    }

    final totalNet = orders.fold<int>(
      0,
      (acc, o) => acc + _orderNetEarnings(o),
    );
    final totalGross = orders.fold<int>(0, (acc, o) => acc + _orderFare(o));

    return ListView(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.all(16).copyWith(bottom: 100),
      children: [
        // Ringkasan Pendapatan Nyata (Komisi Ringan 10% Khusus Mahasiswa)
        Container(
          margin: const EdgeInsets.only(bottom: 16),
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: const Color(0xFF1A1A1A),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: kPrimary.withValues(alpha: 0.35)),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'PENDAPATAN BERSIH (90% · KOMISI 10%)',
                      style: TextStyle(
                        color: Color(0xFF94A3B8),
                        fontSize: 10,
                        fontWeight: FontWeight.bold,
                        letterSpacing: 0.9,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      'Rp ${WalletService.formatRupiah(totalNet)}',
                      style: const TextStyle(
                        color: kPrimary,
                        fontSize: 23,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      'Total tarif kotor: Rp ${WalletService.formatRupiah(totalGross)}',
                      style: const TextStyle(
                        color: Color(0xFF94A3B8),
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 7,
                ),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  '${orders.length} Trip',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 12.5,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
        ),
        ...orders.map(
          (o) => Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: _buildHistoryCard(
              isDark: isDark,
              order: o,
              statusLabel: 'Selesai',
              isCancelled: false,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildCancelledTab(bool isDark, List<Map<String, dynamic>> orders) {
    if (orders.isEmpty) {
      return _buildEmptyState(
        isDark: isDark,
        icon: Icons.check_circle_outline_rounded,
        title: 'Tidak Ada Pesanan Dibatalkan',
        subtitle: 'Bagus! Belum ada perjalanan yang dibatalkan.',
      );
    }

    return ListView.separated(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.all(16).copyWith(bottom: 100),
      itemCount: orders.length,
      separatorBuilder: (_, _) => const SizedBox(height: 14),
      itemBuilder: (context, index) => _buildHistoryCard(
        isDark: isDark,
        order: orders[index],
        statusLabel: 'Dibatalkan',
        isCancelled: true,
      ),
    );
  }

  Widget _buildHistoryCard({
    required bool isDark,
    required Map<String, dynamic> order,
    required String statusLabel,
    required bool isCancelled,
  }) {
    final cardBg = isDark ? const Color(0xFF1E293B) : Colors.white;
    final borderColor = isDark
        ? const Color(0xFF334155)
        : const Color(0xFFE2E8F0);
    final textColor = isDark ? Colors.white : const Color(0xFF0F172A);
    final textMuted = isDark
        ? const Color(0xFF94A3B8)
        : const Color(0xFF64748B);

    final passengerName =
        (order['passengerName'] ?? order['customerName'] ?? 'Mahasiswa')
            .toString();
    final service = _serviceLabel(order);
    final time = _formatDateLabel(_parseOrderDate(order));
    final fare = _orderFare(order);
    final net = _orderNetEarnings(order);
    final payment = (order['paymentMethod'] ?? 'GasPay').toString();
    final pickup = _pickupOf(order);
    final dropoff = _dropoffOf(order);
    final cancelReason = (order['cancelReason'] ?? '').toString().trim();

    final Color badgeBg = isCancelled
        ? Colors.redAccent.withValues(alpha: 0.12)
        : const Color(0xFF16A34A).withValues(alpha: 0.14);
    final Color badgeText = isCancelled
        ? Colors.redAccent
        : (isDark ? kPrimary : const Color(0xFF15803D));
    final IconData badgeIcon = isCancelled
        ? Icons.cancel_outlined
        : Icons.check_circle_rounded;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: borderColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Row(
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: isCancelled
                            ? Colors.redAccent.withValues(alpha: 0.12)
                            : const Color(0xFF1A1A1A),
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: isCancelled ? Colors.redAccent : kPrimary,
                          width: 1.8,
                        ),
                      ),
                      child: Icon(
                        service == 'GasMakan'
                            ? Icons.restaurant_rounded
                            : (service == 'GasTitip'
                                  ? Icons.shopping_bag_rounded
                                  : Icons.two_wheeler_rounded),
                        color: isCancelled ? Colors.redAccent : kPrimary,
                        size: 20,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            passengerName,
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.bold,
                              color: isCancelled ? textMuted : textColor,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '$service · $payment · $time',
                            style: TextStyle(fontSize: 11.5, color: textMuted),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    isCancelled
                        ? 'Rp ${WalletService.formatRupiah(fare)}'
                        : '+Rp ${WalletService.formatRupiah(net)}',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w800,
                      color: isCancelled
                          ? textMuted
                          : (isDark ? kPrimary : kPrimaryDeep),
                      decoration: isCancelled
                          ? TextDecoration.lineThrough
                          : null,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: badgeBg,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(badgeIcon, size: 12, color: badgeText),
                        const SizedBox(width: 4),
                        Text(
                          statusLabel.toUpperCase(),
                          style: TextStyle(
                            fontSize: 9.5,
                            fontWeight: FontWeight.bold,
                            color: badgeText,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 16),
          Opacity(
            opacity: isCancelled ? 0.65 : 1.0,
            child: _buildRouteBlock(
              isDark: isDark,
              pickup: pickup,
              dropoff: dropoff,
              textColor: textColor,
              textMuted: textMuted,
            ),
          ),
          if (isCancelled && cancelReason.isNotEmpty) ...[
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              decoration: BoxDecoration(
                color: Colors.redAccent.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                'Alasan batal: $cancelReason',
                style: const TextStyle(
                  color: Colors.redAccent,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildRouteBlock({
    required bool isDark,
    required String pickup,
    required String dropoff,
    required Color textColor,
    required Color textMuted,
  }) {
    return Stack(
      children: [
        Positioned(
          left: 11,
          top: 22,
          bottom: 22,
          child: SizedBox(
            width: 2,
            child: CustomPaint(
              painter: DashedLinePainter(
                color: isDark
                    ? const Color(0xFF475569)
                    : const Color(0xFFCBD5E1),
              ),
            ),
          ),
        ),
        Column(
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 24,
                  height: 24,
                  decoration: BoxDecoration(
                    color: kPrimary.withValues(alpha: 0.2),
                    shape: BoxShape.circle,
                  ),
                  child: const Center(
                    child: Icon(
                      Icons.my_location_rounded,
                      color: kPrimaryDeep,
                      size: 14,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'JEMPUT',
                        style: TextStyle(
                          fontSize: 10,
                          color: textMuted,
                          fontWeight: FontWeight.bold,
                          letterSpacing: 0.8,
                        ),
                      ),
                      Text(
                        pickup,
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          color: textColor,
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 24,
                  height: 24,
                  decoration: BoxDecoration(
                    color: Colors.red.withValues(alpha: 0.12),
                    shape: BoxShape.circle,
                  ),
                  child: const Center(
                    child: Icon(
                      Icons.flag_rounded,
                      color: Colors.redAccent,
                      size: 14,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'TUJUAN',
                        style: TextStyle(
                          fontSize: 10,
                          color: textMuted,
                          fontWeight: FontWeight.bold,
                          letterSpacing: 0.8,
                        ),
                      ),
                      Text(
                        dropoff,
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          color: textColor,
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildEmptyState({
    required bool isDark,
    required IconData icon,
    required String title,
    required String subtitle,
  }) {
    final textColor = isDark ? Colors.white : const Color(0xFF0F172A);
    final textMuted = isDark
        ? const Color(0xFF94A3B8)
        : const Color(0xFF64748B);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 68,
              height: 68,
              decoration: BoxDecoration(
                color: kPrimary.withValues(alpha: 0.15),
                shape: BoxShape.circle,
              ),
              child: Icon(icon, color: kPrimaryDeep, size: 34),
            ),
            const SizedBox(height: 16),
            Text(
              title,
              style: TextStyle(
                color: textColor,
                fontSize: 16.5,
                fontWeight: FontWeight.bold,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 6),
            Text(
              subtitle,
              style: TextStyle(
                color: textMuted,
                fontSize: 13,
                height: 1.45,
              ),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}

class DashedLinePainter extends CustomPainter {
  final Color color;
  DashedLinePainter({required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 2
      ..style = PaintingStyle.stroke;

    final max = size.height;
    const dashWidth = 5.0;
    const dashSpace = 3.0;
    double startY = 0;
    while (startY < max) {
      canvas.drawLine(
        Offset(0, startY),
        Offset(0, startY + dashWidth),
        paint,
      );
      startY += dashWidth + dashSpace;
    }
  }

  @override
  bool shouldRepaint(CustomPainter oldDelegate) => false;
}
