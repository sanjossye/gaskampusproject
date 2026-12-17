import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import '../services/map_route_service.dart';

const Color _kPrimary = Color(0xFFC0F637);
const Color _kPrimaryDeep = Color(0xFF7EB50F);
const Color _kBgDark = Color(0xFF0E1009);
const Color _kBgLight = Color(0xFFF5F7F0);

/// Hasil lokasi yang dipilih pengguna dari [LocationMapPickerScreen].
class PickedLocationResult {
  final LatLng position;
  final String address;

  const PickedLocationResult({
    required this.position,
    required this.address,
  });
}

/// Layar pemilih lokasi peta interaktif yang dipakai bersama di:
/// - **GasRide / GasCar (Antar)**
/// - **GasTitip** (Alamat Asal & Alamat Tujuan)
/// - **GasMakan** (Alamat Pengantaran & Warung/Kantin)
///
/// Fitur utama:
/// 1. **Pin hijau bulat di tengah peta yang dapat digeser bebas** dengan
///    menggeser/pan peta ke mana saja (atau cukup ketuk titik mana pun di peta).
/// 2. **Pencarian autocomplete nyata** (kamus Medan/USU termasuk singkatan
///    seperti "kopken" + Photon & Nominatim online).
class LocationMapPickerScreen extends StatefulWidget {
  final String title;
  final String searchHint;
  final String confirmLabel;
  final LatLng initialPosition;
  final String initialAddress;
  final LatLng deviceGpsPosition;

  const LocationMapPickerScreen({
    super.key,
    required this.title,
    this.searchHint = 'Cari tempat (mis. Kopken, Sun Plaza, Fasilkom)...',
    this.confirmLabel = 'Pilih Lokasi Ini',
    required this.initialPosition,
    required this.initialAddress,
    required this.deviceGpsPosition,
  });

  @override
  State<LocationMapPickerScreen> createState() =>
      _LocationMapPickerScreenState();
}

class _LocationMapPickerScreenState extends State<LocationMapPickerScreen> {
  final MapController _mapController = MapController();
  late final TextEditingController _searchController;
  final FocusNode _searchFocusNode = FocusNode();

  late LatLng _selectedPos;
  String _placeTitle = 'Memuat lokasi...';
  String _streetSubtitle = 'Geser peta atau ketuk titik untuk memilih lokasi';
  bool _isGeocoding = false;
  bool _isSearching = false;
  bool _isPanning = false;
  bool _showSuggestions = false;
  bool _isMapReady = false;
  bool _ignoreNextMoveEndGeocode = false;
  GasMapStyle _mapStyle = GasMapStyle.street;

  List<MapPlaceSuggestion> _suggestions = const [];
  Timer? _geocodeDebounce;
  Timer? _searchDebounce;
  int _searchRequestSeq = 0;

  @override
  void initState() {
    super.initState();
    _selectedPos = widget.initialPosition;
    _searchController = TextEditingController(text: widget.initialAddress);
    if (widget.initialAddress.trim().isNotEmpty) {
      _parseTitleAndSub(widget.initialAddress.trim());
    } else {
      _reverseGeocode(_selectedPos);
    }
    _loadInitialSuggestions();
  }

  Future<void> _loadInitialSuggestions() async {
    final items = await MapRouteService.searchPlaces(
      '',
      nearPos: _selectedPos,
    );
    if (!mounted) return;
    setState(() => _suggestions = items);
  }

  @override
  void dispose() {
    _geocodeDebounce?.cancel();
    _searchDebounce?.cancel();
    _searchController.dispose();
    _searchFocusNode.dispose();
    _mapController.dispose();
    super.dispose();
  }

  void _parseTitleAndSub(String fullAddress) {
    final parts = fullAddress.split(',');
    if (parts.length >= 2) {
      _placeTitle = parts.first.trim();
      _streetSubtitle = parts.sublist(1).join(',').trim();
    } else {
      _placeTitle = fullAddress;
      _streetSubtitle =
          '${_selectedPos.latitude.toStringAsFixed(5)}, ${_selectedPos.longitude.toStringAsFixed(5)} · Medan';
    }
  }

  Future<void> _reverseGeocode(LatLng pos) async {
    if (!mounted) return;
    setState(() => _isGeocoding = true);
    final addr = await MapRouteService.reverseGeocodePosition(pos);
    if (!mounted) return;
    setState(() {
      _isGeocoding = false;
      _parseTitleAndSub(addr);
      if (!_searchFocusNode.hasFocus) {
        _searchController.text = addr;
      }
    });
  }

  void _onSearchQueryChanged(String value) {
    setState(() {
      _showSuggestions = true;
      _isSearching = true;
    });
    _searchDebounce?.cancel();
    final seq = ++_searchRequestSeq;
    _searchDebounce = Timer(const Duration(milliseconds: 280), () async {
      final results = await MapRouteService.searchPlaces(
        value,
        nearPos: _selectedPos,
      );
      if (!mounted || seq != _searchRequestSeq) return;
      setState(() {
        _suggestions = results;
        _isSearching = false;
      });
    });
  }

  Future<void> _onSearchSubmitted(String query) async {
    final q = query.trim();
    if (q.isEmpty) return;
    setState(() {
      _isSearching = true;
      _showSuggestions = true;
    });
    final seq = ++_searchRequestSeq;
    final results = await MapRouteService.searchPlaces(
      q,
      nearPos: _selectedPos,
    );
    if (!mounted || seq != _searchRequestSeq) return;
    if (results.isNotEmpty) {
      setState(() {
        _suggestions = results;
        _isSearching = false;
      });
      _selectSuggestion(results.first);
    } else {
      final pos = await MapRouteService.searchOrResolveCoordinate(
        q,
        nearPos: _selectedPos,
      );
      if (!mounted) return;
      setState(() {
        _isSearching = false;
        _showSuggestions = false;
      });
      _moveCameraTo(pos, knownTitle: q, knownSub: 'Medan, Sumatera Utara');
    }
  }

  void _selectSuggestion(MapPlaceSuggestion item) {
    FocusScope.of(context).unfocus();
    _moveCameraTo(
      item.position,
      knownTitle: item.title,
      knownSub: item.subtitle,
    );
  }

  void _moveCameraTo(LatLng pos, {String? knownTitle, String? knownSub}) {
    _geocodeDebounce?.cancel();
    setState(() {
      _selectedPos = pos;
      _showSuggestions = false;
      _isPanning = false;
      if (knownTitle != null) {
        _placeTitle = knownTitle;
        _streetSubtitle = knownSub ?? 'Medan, Sumatera Utara';
        _searchController.text = knownTitle;
        _ignoreNextMoveEndGeocode = true;
      } else {
        _ignoreNextMoveEndGeocode = false;
      }
    });

    if (_isMapReady) {
      try {
        final targetZoom = math.max(_mapController.camera.zoom, 16.0);
        _mapController.move(pos, targetZoom);
      } catch (_) {}
    }

    if (knownTitle == null) {
      _geocodeDebounce = Timer(
        const Duration(milliseconds: 280),
        () => _reverseGeocode(pos),
      );
    }
  }

  Future<void> _useCurrentDeviceGps() async {
    FocusScope.of(context).unfocus();
    setState(() {
      _isGeocoding = true;
      _showSuggestions = false;
    });
    final gps = await MapRouteService.getCurrentDriverPosition(
      campusFallback: widget.deviceGpsPosition,
    );
    if (!mounted) return;
    _moveCameraTo(gps.position);
  }

  void _handleMapPositionChanged(MapCamera camera, bool hasGesture) {
    if (!hasGesture) return;
    _ignoreNextMoveEndGeocode = false;
    if (!_isPanning || _showSuggestions) {
      FocusScope.of(context).unfocus();
      setState(() {
        _isPanning = true;
        _showSuggestions = false;
        _selectedPos = camera.center;
      });
    } else {
      _selectedPos = camera.center;
    }
  }

  void _handleMapEvent(MapEvent event) {
    if (event is MapEventMoveStart) {
      if (event.source != MapEventSource.mapController) {
        _ignoreNextMoveEndGeocode = false;
        if (mounted && !_isPanning) {
          setState(() {
            _isPanning = true;
            _showSuggestions = false;
          });
        }
      }
    } else if (event is MapEventMoveEnd) {
      final center = event.camera.center;
      if (mounted) {
        setState(() {
          _isPanning = false;
          _selectedPos = center;
        });
      }
      if (_ignoreNextMoveEndGeocode) {
        _ignoreNextMoveEndGeocode = false;
        return;
      }
      _geocodeDebounce?.cancel();
      _geocodeDebounce = Timer(
        const Duration(milliseconds: 350),
        () => _reverseGeocode(center),
      );
    }
  }

  Future<void> _confirmSelection() async {
    final typed = _searchController.text.trim();
    if (typed.isNotEmpty &&
        typed != _placeTitle.trim() &&
        typed != widget.initialAddress.trim()) {
      final results = await MapRouteService.searchPlaces(
        typed,
        nearPos: _selectedPos,
      );
      if (!mounted) return;
      if (results.isNotEmpty) {
        _selectedPos = results.first.position;
        _placeTitle = results.first.title;
      } else {
        _selectedPos = await MapRouteService.searchOrResolveCoordinate(
          typed,
          nearPos: _selectedPos,
        );
        if (!mounted) return;
        _placeTitle = typed;
      }
    }
    final fullAddr = _placeTitle.trim().isNotEmpty
        ? _placeTitle.trim()
        : '${_selectedPos.latitude.toStringAsFixed(5)}, ${_selectedPos.longitude.toStringAsFixed(5)}';
    if (!mounted) return;
    Navigator.of(context).pop(
      PickedLocationResult(position: _selectedPos, address: fullAddr),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? _kBgDark : _kBgLight;
    final surface = isDark ? const Color(0xFF1C2414) : Colors.white;
    final border = isDark ? const Color(0xFF2A3518) : const Color(0xFFE2E8F0);
    final tp = isDark ? Colors.white : const Color(0xFF0F1A02);
    final ts = isDark ? const Color(0xFF8A9E70) : const Color(0xFF64748B);

    return Scaffold(
      backgroundColor: bg,
      body: Stack(
        children: [
          // 1. Peta Interaktif Penuh (geser peta untuk menggeser pin hijau bulat)
          Positioned.fill(
            child: GasKampusLiveMap(
              mapController: _mapController,
              mapStyle: _mapStyle,
              initialCenter: _selectedPos,
              initialZoom: 16.0,
              onMapReady: () => _isMapReady = true,
              onPositionChanged: _handleMapPositionChanged,
              onMapEvent: _handleMapEvent,
              onTap: (_, latLng) {
                FocusScope.of(context).unfocus();
                _moveCameraTo(latLng);
              },
            ),
          ),

          // 2. Pin Hijau Bulat di Tengah Layar (Terangkat mulus saat peta digeser)
          Positioned.fill(
            child: IgnorePointer(
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 70),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      AnimatedSlide(
                        duration: const Duration(milliseconds: 140),
                        curve: Curves.easeOut,
                        offset: _isPanning
                            ? const Offset(0, -0.22)
                            : Offset.zero,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 44,
                              height: 44,
                              decoration: BoxDecoration(
                                color: _kPrimary,
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: const Color(0xFF0A0F02),
                                  width: 2.5,
                                ),
                                boxShadow: [
                                  BoxShadow(
                                    color: Colors.black.withValues(
                                      alpha: _isPanning ? 0.32 : 0.22,
                                    ),
                                    blurRadius: _isPanning ? 14 : 8,
                                    offset: Offset(0, _isPanning ? 8 : 4),
                                  ),
                                ],
                              ),
                              child: const Center(
                                child: Icon(
                                  Icons.circle,
                                  color: Color(0xFF0A0F02),
                                  size: 11,
                                ),
                              ),
                            ),
                            Container(
                              width: 4,
                              height: 18,
                              decoration: BoxDecoration(
                                color: const Color(0xFF0A0F02),
                                borderRadius: BorderRadius.circular(2),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 2),
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 140),
                        width: _isPanning ? 14 : 10,
                        height: _isPanning ? 6 : 4,
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(
                            alpha: _isPanning ? 0.25 : 0.38,
                          ),
                          borderRadius: BorderRadius.circular(99),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),

          // 3. Top Search Bar + Daftar Rekomendasi Pencarian Nyata
          Positioned(
            top: MediaQuery.of(context).padding.top + 12,
            left: 16,
            right: 16,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  height: 52,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  decoration: BoxDecoration(
                    color: surface,
                    borderRadius: BorderRadius.circular(26),
                    border: Border.all(color: border),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.1),
                        blurRadius: 12,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: Row(
                    children: [
                      IconButton(
                        icon: Icon(
                          Icons.arrow_back_ios_new_rounded,
                          size: 18,
                          color: tp,
                        ),
                        onPressed: () => Navigator.of(context).pop(),
                      ),
                      Expanded(
                        child: TextField(
                          controller: _searchController,
                          focusNode: _searchFocusNode,
                          textInputAction: TextInputAction.search,
                          onTap: () => setState(() => _showSuggestions = true),
                          onChanged: _onSearchQueryChanged,
                          onSubmitted: _onSearchSubmitted,
                          style: TextStyle(
                            color: tp,
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                          decoration: InputDecoration(
                            hintText: widget.searchHint,
                            hintStyle: TextStyle(
                              color: ts,
                              fontSize: 13,
                              fontWeight: FontWeight.normal,
                            ),
                            border: InputBorder.none,
                            isDense: true,
                          ),
                        ),
                      ),
                      if (_isSearching)
                        const Padding(
                          padding: EdgeInsets.symmetric(horizontal: 10),
                          child: SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: _kPrimaryDeep,
                            ),
                          ),
                        )
                      else if (_searchController.text.isNotEmpty)
                        IconButton(
                          icon: Icon(Icons.close_rounded, size: 18, color: ts),
                          onPressed: () {
                            _searchController.clear();
                            _onSearchQueryChanged('');
                          },
                        ),
                    ],
                  ),
                ),

                if (_showSuggestions)
                  Container(
                    margin: const EdgeInsets.only(top: 8),
                    constraints: const BoxConstraints(maxHeight: 280),
                    decoration: BoxDecoration(
                      color: surface,
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: border),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.14),
                          blurRadius: 16,
                          offset: const Offset(0, 6),
                        ),
                      ],
                    ),
                    child: Material(
                      color: Colors.transparent,
                      borderRadius: BorderRadius.circular(20),
                      clipBehavior: Clip.antiAlias,
                      child: ListView(
                        shrinkWrap: true,
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        children: [
                          ListTile(
                            dense: true,
                            leading: Container(
                              padding: const EdgeInsets.all(7),
                              decoration: const BoxDecoration(
                                color: _kPrimary,
                                shape: BoxShape.circle,
                              ),
                              child: const Icon(
                                Icons.my_location_rounded,
                                size: 17,
                                color: Color(0xFF0A0F02),
                              ),
                            ),
                            title: Text(
                              'Gunakan Lokasi Saya Saat Ini (GPS)',
                              style: TextStyle(
                                color: tp,
                                fontSize: 13.5,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            subtitle: Text(
                              'Deteksi otomatis posisi perangkat saat ini',
                              style: TextStyle(color: ts, fontSize: 11.5),
                            ),
                            onTap: _useCurrentDeviceGps,
                          ),
                          Divider(height: 1, color: border),
                          if (_isSearching && _suggestions.isEmpty)
                            Padding(
                              padding: const EdgeInsets.all(18),
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  const SizedBox(
                                    width: 16,
                                    height: 16,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: _kPrimaryDeep,
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Text(
                                    'Mencari "${_searchController.text.trim()}"...',
                                    style: TextStyle(color: ts, fontSize: 12.5),
                                  ),
                                ],
                              ),
                            )
                          else if (_suggestions.isEmpty)
                            Padding(
                              padding: const EdgeInsets.all(16),
                              child: Text(
                                'Tempat tidak ditemukan. Tekan Enter untuk cari langsung atau geser pin hijau di peta.',
                                textAlign: TextAlign.center,
                                style: TextStyle(color: ts, fontSize: 12),
                              ),
                            )
                          else
                            ..._suggestions.map((item) {
                              final distKm =
                                  MapRouteService.distanceInMeters(
                                    widget.deviceGpsPosition,
                                    item.position,
                                  ) /
                                  1000.0;
                              return ListTile(
                                dense: true,
                                leading: Icon(
                                  item.isOnline
                                      ? Icons.place_rounded
                                      : Icons.location_on_rounded,
                                  color: _kPrimaryDeep,
                                  size: 20,
                                ),
                                title: Text(
                                  item.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: tp,
                                    fontSize: 13,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                subtitle: Text(
                                  item.subtitle,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(color: ts, fontSize: 11.5),
                                ),
                                trailing: Text(
                                  '${distKm.toStringAsFixed(1)} km',
                                  style: TextStyle(
                                    color: ts,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                onTap: () => _selectSuggestion(item),
                              );
                            }),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),

          // 4. Tombol Kontrol Kanan (GPS, Zoom, Gaya Peta)
          Positioned(
            right: 16,
            bottom: 220,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _roundBtn(
                  icon: Icons.my_location_rounded,
                  surface: surface,
                  border: border,
                  iconColor: _kPrimaryDeep,
                  onTap: _useCurrentDeviceGps,
                ),
                const SizedBox(height: 8),
                _roundBtn(
                  icon: _mapStyle.icon,
                  surface: surface,
                  border: border,
                  iconColor: tp,
                  onTap: () {
                    const styles = GasMapStyle.values;
                    final idx = (styles.indexOf(_mapStyle) + 1) % styles.length;
                    setState(() => _mapStyle = styles[idx]);
                  },
                ),
                const SizedBox(height: 8),
                _roundBtn(
                  icon: Icons.add_rounded,
                  surface: surface,
                  border: border,
                  iconColor: tp,
                  onTap: () {
                    if (!_isMapReady) return;
                    try {
                      _mapController.move(
                        _mapController.camera.center,
                        math.min(19.0, _mapController.camera.zoom + 1.0),
                      );
                    } catch (_) {}
                  },
                ),
                const SizedBox(height: 6),
                _roundBtn(
                  icon: Icons.remove_rounded,
                  surface: surface,
                  border: border,
                  iconColor: tp,
                  onTap: () {
                    if (!_isMapReady) return;
                    try {
                      _mapController.move(
                        _mapController.camera.center,
                        math.max(11.0, _mapController.camera.zoom - 1.0),
                      );
                    } catch (_) {}
                  },
                ),
              ],
            ),
          ),

          // 5. Kartu Bawah Konfirmasi Lokasi Terpilih
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: Container(
              padding: EdgeInsets.fromLTRB(
                20,
                14,
                20,
                MediaQuery.of(context).padding.bottom + 20,
              ),
              decoration: BoxDecoration(
                color: surface,
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(26),
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.14),
                    blurRadius: 20,
                    offset: const Offset(0, -4),
                  ),
                ],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      width: 42,
                      height: 4,
                      decoration: BoxDecoration(
                        color: border,
                        borderRadius: BorderRadius.circular(99),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 9,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: _kPrimary.withValues(alpha: 0.22),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          widget.title,
                          style: TextStyle(
                            color: isDark ? _kPrimary : const Color(0xFF0A0F02),
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          _isPanning
                              ? 'Lepaskan peta untuk menetapkan titik...'
                              : 'Geser peta atau ketuk untuk atur pin',
                          style: TextStyle(color: ts, fontSize: 11),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Padding(
                        padding: EdgeInsets.only(top: 2),
                        child: Icon(
                          Icons.location_on_rounded,
                          color: _kPrimaryDeep,
                          size: 22,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _isGeocoding || _isPanning
                                  ? 'Mendeteksi alamat...'
                                  : _placeTitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: tp,
                                fontSize: 15.5,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              _streetSubtitle,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: ts,
                                fontSize: 12,
                                height: 1.3,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  SizedBox(
                    width: double.infinity,
                    height: 50,
                    child: ElevatedButton(
                      onPressed: _isPanning ? null : _confirmSelection,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: _kPrimary,
                        foregroundColor: const Color(0xFF0A0F02),
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(99),
                        ),
                      ),
                      child: Text(
                        widget.confirmLabel,
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _roundBtn({
    required IconData icon,
    required Color surface,
    required Color border,
    required Color iconColor,
    required VoidCallback onTap,
  }) {
    return Material(
      color: surface,
      shape: CircleBorder(side: BorderSide(color: border)),
      elevation: 3,
      child: InkWell(
        onTap: onTap,
        customBorder: const CircleBorder(),
        child: SizedBox(
          width: 44,
          height: 44,
          child: Icon(icon, color: iconColor, size: 20),
        ),
      ),
    );
  }
}

