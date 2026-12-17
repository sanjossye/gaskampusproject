import 'dart:async';
import 'dart:math' as math;
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import '../../models/user_model.dart';
import '../../services/map_route_service.dart';
import '../../services/ride_dispatch_service.dart';
import '../../services/zone_service.dart';

const Color kPrimary = Color(0xFFC0F637);
const Color kPrimaryDeep = Color(0xFF8DBF1A);
const Color kTextOnPrimary = Color(0xFF1D2210);
const Color kCardDark = Color(0xFF1C2414);
const Color kBorderDark = Color(0xFF2A3518);
const Color kBorderLight = Color(0xFFE5EAD7);

void showNearbyDriversModal(
  BuildContext context, {
  ValueChanged<Map<String, dynamic>>? onOrderWithDriver,
}) {
  showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) => _NearbyDriversSheet(onOrderWithDriver: onOrderWithDriver),
  );
}

class _NearbyDriversSheet extends StatefulWidget {
  final ValueChanged<Map<String, dynamic>>? onOrderWithDriver;

  const _NearbyDriversSheet({this.onOrderWithDriver});

  @override
  State<_NearbyDriversSheet> createState() => _NearbyDriversSheetState();
}

class _NearbyDriversSheetState extends State<_NearbyDriversSheet>
    with SingleTickerProviderStateMixin {
  late AnimationController _radarCtrl;
  final MapController _mapController = MapController();
  bool _isMapReady = false;
  bool _isSearching = true;
  String _searchStatusText = 'Mendeteksi sinyal GPS mahasiswa di Medan...';
  Timer? _statusTimer;
  Timer? _completeTimer;
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _driversSub;

  LatLng _studentPos =
      MapRouteService.lastKnownDriverGps?.position ??
      MapRouteService.defaultKampusCenter;
  String _studentStreet = 'Area Kampus USU Medan';

  int _selectedDriverIndex = 0;
  List<Map<String, dynamic>> _drivers = [];

  @override
  void initState() {
    super.initState();
    _radarCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1800),
    )..repeat();

    _initStudentGps();
    _listenOnlineDrivers();
    _startSearchProcess();
  }

  void _listenOnlineDrivers() {
    _driversSub?.cancel();
    _driversSub = FirebaseFirestore.instance
        .collection('users')
        .where('isOnline', isEqualTo: true)
        .snapshots()
        .listen((snap) {
          if (!mounted) return;
          final live = <Map<String, dynamic>>[];
          for (final doc in snap.docs) {
            final data = doc.data();
            final role = (data['role'] ?? '').toString();
            if (role != 'driver_kampus' && role != 'driver_umum') continue;
            if (!UserModel.canDriverTakeOrders(data)) continue;
            if (!RideDispatchService.isDriverPresenceFresh(data)) continue;

            final profile =
                (data['driverProfile'] as Map<String, dynamic>?) ?? {};
            final dLat = (data['lastLat'] as num?)?.toDouble();
            final dLng = (data['lastLng'] as num?)?.toDouble();
            final pos = (dLat != null && dLng != null)
                ? LatLng(dLat, dLng)
                : MapRouteService.defaultKampusCenter;
            final isMhs = role == 'driver_kampus';
            final ratingVal = (data['rating'] as num?)?.toDouble() ?? 0.0;
            final trips = (data['totalTrips'] as num?)?.toInt() ?? 0;

            live.add({
              'uid': doc.id,
              'name': (data['name'] ?? 'Driver GasKampus').toString(),
              'role': isMhs
                  ? 'Driver Mahasiswa · ${facultyDisplayName(data['facultas']?.toString())}'
                  : 'Driver Umum · Mitra Reguler',
              'bike': (data['vehicleBrand'] ??
                      profile['vehicleBrand'] ??
                      'Motor Kampus')
                  .toString(),
              'plat': (data['vehiclePlate'] ?? profile['vehiclePlate'] ?? '-')
                  .toString(),
              'rating': ratingVal > 0 ? ratingVal.toStringAsFixed(1) : 'Baru',
              'trips': '$trips trip',
              'locationName': 'Gedung Biro Rektor USU',
              'latLng': pos,
              'color': isMhs
                  ? const Color(0xFFC0F637)
                  : const Color(0xFFFF9F43),
            });
          }

          live.sort((a, b) {
            final da = MapRouteService.distanceInMeters(
              _studentPos,
              a['latLng'] as LatLng,
            );
            final db = MapRouteService.distanceInMeters(
              _studentPos,
              b['latLng'] as LatLng,
            );
            return da.compareTo(db);
          });

          setState(() {
            _drivers = live;
            if (_selectedDriverIndex >= _drivers.length) {
              _selectedDriverIndex = 0;
            }
          });
        });
  }

  Future<void> _initStudentGps() async {
    final gps = await MapRouteService.getCurrentDriverPosition(
      campusFallback: MapRouteService.defaultKampusCenter,
    );
    if (!mounted) return;
    setState(() {
      _studentPos = gps.position;
    });
    if (_isMapReady) {
      try {
        _mapController.move(gps.position, 15.0);
      } catch (_) {}
    }
    final addr = await MapRouteService.reverseGeocodePosition(gps.position);
    if (!mounted) return;
    setState(() => _studentStreet = addr);
  }

  void _selectDriver(int index) {
    if (index < 0 || index >= _drivers.length) return;
    setState(() => _selectedDriverIndex = index);
    final pos = _drivers[index]['latLng'] as LatLng;
    if (_isMapReady) {
      try {
        _mapController.move(pos, 15.8);
      } catch (_) {}
    }
  }

  void _startSearchProcess() {
    setState(() {
      _isSearching = true;
      _searchStatusText = 'Mendeteksi sinyal GPS mahasiswa di Medan...';
    });

    _statusTimer?.cancel();
    _completeTimer?.cancel();

    _statusTimer = Timer(const Duration(milliseconds: 700), () {
      if (mounted) {
        setState(() {
          _searchStatusText =
              'Memindai driver aktif di Zona A, B, C, dan D Kampus USU...';
        });
      }
    });

    _completeTimer = Timer(const Duration(milliseconds: 1600), () {
      if (mounted) {
        setState(() {
          _isSearching = false;
        });
      }
    });
  }

  @override
  void dispose() {
    _driversSub?.cancel();
    _radarCtrl.dispose();
    _mapController.dispose();
    _statusTimer?.cancel();
    _completeTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? const Color(0xFF141A0E) : Colors.white;
    final cardBg = isDark ? kCardDark : const Color(0xFFF9FAF6);
    final tp = isDark ? Colors.white : const Color(0xFF0F1A02);
    final ts = isDark ? const Color(0xFF8A9E70) : const Color(0xFF6B7A5A);
    final border = isDark ? kBorderDark : kBorderLight;

    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.90,
      ),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        border: Border(top: BorderSide(color: border, width: 1.5)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.3),
            blurRadius: 24,
            offset: const Offset(0, -6),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(height: 12),
          Container(
            width: 44,
            height: 5,
            decoration: BoxDecoration(
              color: isDark ? Colors.white24 : Colors.black12,
              borderRadius: BorderRadius.circular(99),
            ),
          ),
          const SizedBox(height: 14),

          // Header Bar
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: kPrimary.withValues(alpha: 0.2),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: const Icon(
                          Icons.radar_rounded,
                          color: kPrimaryDeep,
                          size: 20,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Radar Driver Kampus',
                              style: TextStyle(
                                color: tp,
                                fontSize: 17,
                                fontWeight: FontWeight.bold,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            Text(
                              'Meradar driver aktif di sekitar: $_studentStreet',
                              style: TextStyle(color: ts, fontSize: 11.5),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                InkWell(
                  onTap: () => Navigator.pop(context),
                  borderRadius: BorderRadius.circular(99),
                  child: Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: isDark
                          ? Colors.white10
                          : Colors.black.withValues(alpha: 0.05),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(Icons.close_rounded, color: tp, size: 18),
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 12),
          Divider(color: border, height: 1),

          // Main Animated Body
          Flexible(
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 350),
              child: _isSearching
                  ? _buildRadarAnimation(tp, ts, isDark)
                  : _buildLiveMapAndDriversList(
                      tp,
                      ts,
                      cardBg,
                      border,
                      isDark,
                    ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRadarAnimation(Color tp, Color ts, bool isDark) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 36, horizontal: 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: 180,
            height: 180,
            child: AnimatedBuilder(
              animation: _radarCtrl,
              builder: (context, child) {
                return Stack(
                  alignment: Alignment.center,
                  children: [
                    _buildPulseRing(
                      scale: (_radarCtrl.value + 0.66) % 1.0,
                      maxSize: 180,
                    ),
                    _buildPulseRing(
                      scale: (_radarCtrl.value + 0.33) % 1.0,
                      maxSize: 180,
                    ),
                    _buildPulseRing(scale: _radarCtrl.value, maxSize: 180),
                    Container(
                      width: 64,
                      height: 64,
                      decoration: BoxDecoration(
                        color: kPrimary,
                        shape: BoxShape.circle,
                        boxShadow: [
                          BoxShadow(
                            color: kPrimary.withValues(alpha: 0.6),
                            blurRadius: 20,
                            spreadRadius: 4,
                          ),
                        ],
                      ),
                      child: const Center(
                        child: Icon(
                          Icons.motorcycle_rounded,
                          color: kTextOnPrimary,
                          size: 30,
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
          const SizedBox(height: 24),
          Text(
            'Memindai Peta Kampus USU Medan...',
            style: TextStyle(
              color: tp,
              fontSize: 16,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            _searchStatusText,
            textAlign: TextAlign.center,
            style: TextStyle(color: ts, fontSize: 13),
          ),
          const SizedBox(height: 18),
          SizedBox(
            width: 160,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(99),
              child: const LinearProgressIndicator(
                backgroundColor: Colors.black12,
                valueColor: AlwaysStoppedAnimation<Color>(kPrimary),
                minHeight: 4,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPulseRing({required double scale, required double maxSize}) {
    final size = maxSize * scale;
    final opacity = (1.0 - scale).clamp(0.0, 1.0);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(
          color: kPrimary.withValues(alpha: opacity * 0.65),
          width: 2.2,
        ),
        color: kPrimary.withValues(alpha: opacity * 0.08),
      ),
    );
  }

  Widget _buildLiveMapAndDriversList(
    Color tp,
    Color ts,
    Color cardBg,
    Color border,
    bool isDark,
  ) {
    return ListView(
      shrinkWrap: true,
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
      children: [
        // Peta Live Posisi Mahasiswa & Driver Aktif
        ClipRRect(
          borderRadius: BorderRadius.circular(18),
          child: SizedBox(
            height: 210,
            width: double.infinity,
            child: GasKampusLiveMap(
              mapController: _mapController,
              mapStyle: isDark ? GasMapStyle.dark : GasMapStyle.street,
              initialCenter: _studentPos,
              initialZoom: 14.8,
              onMapReady: () => _isMapReady = true,
              markers: [
                MapRouteService.buildPlacePinMarker(
                  point: _studentPos,
                  label: 'Lokasimu',
                  color: const Color(0xFF16A34A),
                  icon: Icons.my_location_rounded,
                ),
                ...List.generate(_drivers.length, (i) {
                  final d = _drivers[i];
                  final pos = d['latLng'] as LatLng;
                  final isSel = i == _selectedDriverIndex;
                  return Marker(
                    point: pos,
                    width: 44,
                    height: 44,
                    child: GestureDetector(
                      onTap: () => _selectDriver(i),
                      child: Container(
                        decoration: BoxDecoration(
                          color: isSel ? kPrimary : const Color(0xFF1D2210),
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: isSel ? Colors.black : kPrimary,
                            width: 2.2,
                          ),
                          boxShadow: const [
                            BoxShadow(
                              color: Colors.black38,
                              blurRadius: 6,
                              offset: Offset(0, 2),
                            ),
                          ],
                        ),
                        child: Icon(
                          Icons.two_wheeler_rounded,
                          size: 20,
                          color: isSel ? Colors.black : kPrimary,
                        ),
                      ),
                    ),
                  );
                }),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),

        // Info Bar Radar Driver Aktif Live
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: kPrimary.withValues(alpha: isDark ? 0.14 : 0.22),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: kPrimary.withValues(alpha: 0.5)),
          ),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: const BoxDecoration(
                  color: kPrimary,
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.radar_rounded,
                  color: kTextOnPrimary,
                  size: 18,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _drivers.isEmpty
                          ? 'Belum Ada Driver Aktif Online'
                          : '${_drivers.length} Driver Aktif Online Terdeteksi',
                      style: TextStyle(
                        color: tp,
                        fontSize: 13,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      _drivers.isEmpty
                          ? 'Driver yang sudah disetujui Admin & menyalakan Mode Siap Narik akan tampil otomatis di peta.'
                          : 'Pilih salah satu driver aktif di bawah untuk memesan langsung.',
                      style: TextStyle(
                        color: ts,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
              TextButton.icon(
                onPressed: _startSearchProcess,
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                ),
                icon: const Icon(
                  Icons.refresh_rounded,
                  size: 15,
                  color: kPrimaryDeep,
                ),
                label: const Text(
                  'Scan Ulang',
                  style: TextStyle(
                    color: kPrimaryDeep,
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
        ),

        const SizedBox(height: 14),

        if (_drivers.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 14),
            child: SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                onPressed: () {
                  Navigator.pop(context);
                  widget.onOrderWithDriver?.call({
                    'locationName': 'Gedung Biro Rektor USU',
                  });
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: kPrimary,
                  foregroundColor: kTextOnPrimary,
                  elevation: 0,
                  padding: const EdgeInsets.symmetric(vertical: 13),
                  shape: const StadiumBorder(),
                ),
                icon: const Icon(Icons.two_wheeler_rounded, size: 18),
                label: const Text(
                  'Tetap Pesan Antar Sekarang',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
              ),
            ),
          )
        else
          ...List.generate(_drivers.length, (i) {
            final d = _drivers[i];
            final isSelected = i == _selectedDriverIndex;
            final distKm =
                MapRouteService.distanceInMeters(
                  _studentPos,
                  d['latLng'] as LatLng,
                ) /
                1000.0;
            final eta = math.max(1, ((distKm / 24.0) * 60.0).ceil());

            return GestureDetector(
              onTap: () => _selectDriver(i),
              child: _buildDriverCard(
                driver: d,
                distanceLabel: '${distKm.toStringAsFixed(1)} km',
                etaLabel: '~$eta mnt',
                isSelected: isSelected,
                tp: tp,
                ts: ts,
                cardBg: cardBg,
                border: border,
                isDark: isDark,
              ),
            );
          }),
      ],
    );
  }

  Widget _buildDriverCard({
    required Map<String, dynamic> driver,
    required String distanceLabel,
    required String etaLabel,
    required bool isSelected,
    required Color tp,
    required Color ts,
    required Color cardBg,
    required Color border,
    required bool isDark,
  }) {
    final Color badgeColor = driver['color'] as Color;

    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: isSelected
            ? kPrimary.withValues(alpha: isDark ? 0.14 : 0.18)
            : cardBg,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: isSelected ? kPrimary : border,
          width: isSelected ? 1.8 : 1.0,
        ),
      ),
      child: Row(
        children: [
          Stack(
            clipBehavior: Clip.none,
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: badgeColor.withValues(alpha: 0.18),
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: badgeColor.withValues(alpha: 0.5),
                    width: 1.5,
                  ),
                ),
                child: Icon(Icons.person_rounded, color: tp, size: 24),
              ),
              Positioned(
                right: 0,
                bottom: 0,
                child: Container(
                  width: 13,
                  height: 13,
                  decoration: BoxDecoration(
                    color: const Color(0xFF2ED573),
                    shape: BoxShape.circle,
                    border: Border.all(color: cardBg, width: 2),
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
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        driver['name'] as String,
                        style: TextStyle(
                          color: tp,
                          fontSize: 14,
                          fontWeight: FontWeight.bold,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: kPrimary.withValues(alpha: 0.25),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.star_rounded,
                            color: kPrimaryDeep,
                            size: 11,
                          ),
                          const SizedBox(width: 2),
                          Text(
                            driver['rating'] as String,
                            style: TextStyle(
                              color: tp,
                              fontSize: 10,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  driver['role'] as String,
                  style: TextStyle(
                    color: ts,
                    fontSize: 11,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '${driver['bike']} · ${driver['plat']}',
                  style: TextStyle(
                    color: tp.withValues(alpha: 0.8),
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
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
                distanceLabel,
                style: TextStyle(
                  color: tp,
                  fontSize: 13,
                  fontWeight: FontWeight.bold,
                ),
              ),
              Text(
                etaLabel,
                style: const TextStyle(
                  color: kPrimaryDeep,
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 6),
              InkWell(
                onTap: () {
                  Navigator.pop(context);
                  if (widget.onOrderWithDriver != null) {
                    widget.onOrderWithDriver!(driver);
                  }
                },
                borderRadius: BorderRadius.circular(99),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: kPrimary,
                    borderRadius: BorderRadius.circular(99),
                  ),
                  child: const Text(
                    'Pesan',
                    style: TextStyle(
                      color: kTextOnPrimary,
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
