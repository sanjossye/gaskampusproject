
import 'dart:convert';
import 'dart:math' as math;
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:latlong2/latlong.dart';

// ── Data model ──────────────────────────────────────────────────────────────

/// Zona kampus. Sumber kebenaran: Firestore `zones/{id}`.
class CampusZone {
  final String id;       // "A", "B", ..., "F"
  final String name;     // "Zona A"
  final List<LatLng> polygon;
  final List<String> places;

  const CampusZone({
    required this.id,
    required this.name,
    required this.polygon,
    required this.places,
  });

  factory CampusZone.fromMap(Map<String, dynamic> m, String docId) {
    final rawPoly = m['polygon'];
    final poly = <LatLng>[];
    if (rawPoly is List) {
      for (final p in rawPoly) {
        if (p is Map) {
          final lat = p['lat'];
          final lng = p['lng'];
          if (lat is num && lng is num) {
            poly.add(LatLng(lat.toDouble(), lng.toDouble()));
          }
        }
      }
    }

    final rawPlaces = m['places'];
    final places = <String>[];
    if (rawPlaces is List) {
      for (final item in rawPlaces) {
        if (item != null) places.add(item.toString());
      }
    }

    final rawName = m['name'];
    return CampusZone(
      id: docId,
      name: (rawName is String && rawName.trim().isNotEmpty) ? rawName : 'Zona $docId',
      polygon: poly,
      places: places,
    );
  }

  Map<String, dynamic> toMap() => {
        'id': id,
        'name': name,
        'polygon': polygon.map((p) => {'lat': p.latitude, 'lng': p.longitude}).toList(),
        'places': places,
      };
}

// ── Default config constants ────────────────────────────────────────────────

/// Tier-1 promo multiplier (0.70 = 30% diskon).
const double kDefaultTier1Multiplier = 0.70;

/// Maks selisih menit antara estimasi tiba dan jam mulai kelas driver.
const int kDefaultMaxScheduleGapMinutes = 30;

/// Maks toleransi tambahan jarak / detour (km) agar lolos tier 1.
const double kDefaultMaxDetourKm = 1.5;

// ── Kode Fakultas & Jurusan Tetap ───────────────────────────────────────────

/// Nama lengkap resmi per kode fakultas (untuk ditampilkan di UI).
const Map<String, String> kFacultyNames = {
  'FK': 'Fakultas Kedokteran',
  'FKG': 'Fakultas Kedokteran Gigi',
  'FASILKOMTI': 'Fakultas Ilmu Komputer dan Teknologi Informasi',
  'FIB': 'Fakultas Ilmu Budaya',
  'FKM': 'Fakultas Kesehatan Masyarakat',
  'FKEP': 'Fakultas Keperawatan',
  'FT': 'Fakultas Teknik',
  'PSIKOLOGI': 'Fakultas Psikologi',
  'FMIPA': 'Fakultas Matematika dan Ilmu Pengetahuan Alam',
  'FF': 'Fakultas Farmasi',
  'VOKASI': 'Fakultas Vokasi',
  'FP': 'Fakultas Pertanian',
  'FISIP': 'Fakultas Ilmu Sosial dan Ilmu Politik',
  'FEB': 'Fakultas Ekonomi dan Bisnis',
  'FH': 'Fakultas Hukum',
  'FHUT': 'Fakultas Kehutanan',
  'MKN': 'Magister Kenotariatan',
  'MM': 'Magister Manajemen',
  'POLMED': 'Politeknik Negeri Medan',
};

/// Nama lengkap jurusan Fakultas Teknik per kode jurusan.
const Map<String, String> kTeknikMajorNames = {
  'ARSITEKTUR': 'Teknik Arsitektur',
  'SIPIL': 'Teknik Sipil',
  'KIMIA': 'Teknik Kimia',
  'LINGKUNGAN': 'Teknik Lingkungan',
  'ELEKTRO': 'Teknik Elektro',
  'MESIN': 'Teknik Mesin',
  'INDUSTRI': 'Teknik Industri',
};

/// Pemetaan kode fakultas (non-FT) ke ID Zona (A–F).
/// Catatan: FHUT (Fakultas Kehutanan) sengaja tidak dipetakan ke zona kampus Padang Bulan (return null).
const Map<String, String> _facultyCodeToZone = {
  // Zona A
  'FK': 'A',
  'FKG': 'A',
  'FASILKOMTI': 'A',
  'FIB': 'A',
  'FKM': 'A',
  'FKEP': 'A',
  // Zona B
  'PSIKOLOGI': 'B',
  'MKN': 'B',
  'MM': 'B',
  // Zona C
  'POLMED': 'C',
  // Zona D
  'FMIPA': 'D',
  'FF': 'D',
  // Zona E
  'VOKASI': 'E',
  'FP': 'E',
  // Zona F
  'FISIP': 'F',
  'FEB': 'F',
  'FH': 'F',
};

/// Pemetaan kode jurusan Teknik (FT) ke ID Zona (B atau D).
const Map<String, String> _teknikMajorCodeToZone = {
  // Zona B
  'ARSITEKTUR': 'B',
  'SIPIL': 'B',
  'KIMIA': 'B',
  'LINGKUNGAN': 'B',
  // Zona D
  'ELEKTRO': 'D',
  'MESIN': 'D',
  'INDUSTRI': 'D',
};

/// Tabel alias EXACT (lowercase) → kode fakultas tetap.
const Map<String, String> _facultyAliases = {
  // FK
  'fk': 'FK',
  'fakultas kedokteran': 'FK',
  'fakultas kedokteran (fk)': 'FK',
  'kedokteran': 'FK',
  // FKG
  'fkg': 'FKG',
  'fakultas kedokteran gigi': 'FKG',
  'fakultas kedokteran gigi (fkg)': 'FKG',
  'kedokteran gigi': 'FKG',
  // FASILKOMTI
  'fasilkomti': 'FASILKOMTI',
  'fasilkom-ti': 'FASILKOMTI',
  'fasilkom ti': 'FASILKOMTI',
  'fasilkom': 'FASILKOMTI',
  'fasilkom-ti usu': 'FASILKOMTI',
  'ilmu komputer': 'FASILKOMTI',
  'teknologi informasi': 'FASILKOMTI',
  'fakultas ilmu komputer': 'FASILKOMTI',
  'fakultas ilmu komputer dan teknologi informasi': 'FASILKOMTI',
  'fakultas ilmu komputer dan teknologi informasi (fasilkom-ti)': 'FASILKOMTI',
  // FIB
  'fib': 'FIB',
  'fakultas ilmu budaya': 'FIB',
  'fakultas ilmu budaya (fib)': 'FIB',
  'ilmu budaya': 'FIB',
  // FT
  'ft': 'FT',
  'fakultas teknik': 'FT',
  'fakultas teknik (ft)': 'FT',
  'teknik': 'FT',
  // PSIKOLOGI
  'psikologi': 'PSIKOLOGI',
  'fpsi': 'PSIKOLOGI',
  'fakultas psikologi': 'PSIKOLOGI',
  'fakultas psikologi (fpsi)': 'PSIKOLOGI',
  // FMIPA
  'fmipa': 'FMIPA',
  'mipa': 'FMIPA',
  'fakultas mipa': 'FMIPA',
  'fakultas matematika dan ilmu pengetahuan alam': 'FMIPA',
  'fakultas matematika dan ilmu pengetahuan alam (fmipa)': 'FMIPA',
  // VOKASI
  'vokasi': 'VOKASI',
  'fv': 'VOKASI',
  'fakultas vokasi': 'VOKASI',
  'fakultas vokasi (fv)': 'VOKASI',
  // FP
  'fp': 'FP',
  'pertanian': 'FP',
  'fakultas pertanian': 'FP',
  'fakultas pertanian (fp)': 'FP',
  // FISIP
  'fisip': 'FISIP',
  'fakultas ilmu sosial dan ilmu politik': 'FISIP',
  'fakultas ilmu sosial dan ilmu politik (fisip)': 'FISIP',
  'ilmu sosial dan ilmu politik': 'FISIP',
  // FEB
  'feb': 'FEB',
  'fe': 'FEB',
  'fakultas ekonomi': 'FEB',
  'fakultas ekonomi dan bisnis': 'FEB',
  'fakultas ekonomi dan bisnis (feb)': 'FEB',
  'ekonomi dan bisnis': 'FEB',
  // FH
  'fh': 'FH',
  'fakultas hukum': 'FH',
  'fakultas hukum (fh)': 'FH',
  'hukum': 'FH',
  // FF
  'ff': 'FF',
  'fakultas farmasi': 'FF',
  'fakultas farmasi (ff)': 'FF',
  'farmasi': 'FF',
  // FKM
  'fkm': 'FKM',
  'fakultas kesehatan masyarakat': 'FKM',
  'fakultas kesehatan masyarakat (fkm)': 'FKM',
  'kesehatan masyarakat': 'FKM',
  // FKEP
  'fkep': 'FKEP',
  'fakultas keperawatan': 'FKEP',
  'fakultas keperawatan (fkep)': 'FKEP',
  'keperawatan': 'FKEP',
  // FHUT (Kampus terpisah -> zoneOfUser return null)
  'fhut': 'FHUT',
  'fakultas kehutanan': 'FHUT',
  'fakultas kehutanan (fhut)': 'FHUT',
  'kehutanan': 'FHUT',
  // MKN
  'mkn': 'MKN',
  'magister kenotariatan': 'MKN',
  // MM
  'mm': 'MM',
  'magister manajemen': 'MM',
  // POLMED
  'polmed': 'POLMED',
  'politeknik negeri medan': 'POLMED',
};

/// Tabel alias EXACT (lowercase) → kode jurusan Teknik tetap.
const Map<String, String> _teknikMajorAliases = {
  'arsitektur': 'ARSITEKTUR',
  'teknik arsitektur': 'ARSITEKTUR',
  'sipil': 'SIPIL',
  'teknik sipil': 'SIPIL',
  'kimia': 'KIMIA',
  'teknik kimia': 'KIMIA',
  'lingkungan': 'LINGKUNGAN',
  'teknik lingkungan': 'LINGKUNGAN',
  'elektro': 'ELEKTRO',
  'teknik elektro': 'ELEKTRO',
  'mesin': 'MESIN',
  'teknik mesin': 'MESIN',
  'industri': 'INDUSTRI',
  'teknik industri': 'INDUSTRI',
};

/// Normalisasi input fakultas (kode, singkatan, atau nama lengkap) ke kode tetap.
/// Pencocokan EXACT setelah trim & lowercase (TIDAK memakai contains).
String? normalizeFaculty(String? raw) {
  if (raw == null) return null;
  final key = raw.trim().toLowerCase();
  if (key.isEmpty) return null;
  return _facultyAliases[key];
}

/// Normalisasi input jurusan Fakultas Teknik ke kode jurusan tetap.
/// Pencocokan EXACT setelah trim & lowercase (TIDAK memakai contains).
String? normalizeTeknikMajor(String? raw) {
  if (raw == null) return null;
  final key = raw.trim().toLowerCase();
  if (key.isEmpty) return null;
  return _teknikMajorAliases[key];
}

/// Konversi kode/teks fakultas dari Firestore menjadi nama lengkap untuk tampilan UI.
String facultyDisplayName(String? raw, {String? fallback}) {
  if (raw == null || raw.trim().isEmpty) return fallback ?? 'Fakultas';
  final code = normalizeFaculty(raw);
  if (code != null && kFacultyNames.containsKey(code)) {
    return kFacultyNames[code]!;
  }
  return raw.trim();
}

// ── Places → Zona mapping (untuk field `places` di Firestore `zones/{id}`) ─

const Map<String, String> _placeToZone = {
  // A
  'Fakultas Kedokteran': 'A',
  'Sekretariat BEM': 'A',
  'Gelanggang Mahasiswa': 'A',
  'Fakultas Ilmu Komputer dan Teknologi Informasi': 'A',
  'Fakultas Ilmu Budaya': 'A',
  'Fakultas Kedokteran Gigi': 'A',
  'Gedung Pancasila': 'A',
  'Fakultas Kesehatan Masyarakat': 'A',
  'Fakultas Keperawatan': 'A',
  // B
  'Teknik Arsitektur': 'B',
  'Teknik Sipil': 'B',
  'Aula Teknik': 'B',
  'Teknik Kimia': 'B',
  'Teknik Lingkungan': 'B',
  'Perpustakaan USU': 'B',
  'Fakultas Psikologi': 'B',
  'Magister Kenotariatan': 'B',
  'Magister Manajemen': 'B',
  // C
  'Politeknik Negeri Medan': 'C',
  // D
  'Teknik Elektro': 'D',
  'Teknik Mesin': 'D',
  'Teknik Industri': 'D',
  'FMIPA': 'D',
  'Fakultas Farmasi': 'D',
  // E
  'Fakultas Vokasi': 'E',
  'Fakultas Pertanian': 'E',
  // F
  'FISIP': 'F',
  'Fakultas Ekonomi dan Bisnis': 'F',
  'FEB': 'F',
  'Fakultas Hukum': 'F',
};

/// Places list per zona, untuk disimpan ke Firestore.
Map<String, List<String>> get placesPerZone {
  final result = <String, List<String>>{};
  for (final e in _placeToZone.entries) {
    result.putIfAbsent(e.value, () => []).add(e.key);
  }
  return result;
}

// ── Pure functions ──────────────────────────────────────────────────────────

/// Area jangkauan layanan GasKampus (Medan & sekitarnya) sesuai GeoJSON resmi.
const List<LatLng> kServiceAreaPolygon = [
  LatLng(3.723676082516775, 98.58497093286928),
  LatLng(3.723676082516775, 98.79414134441095),
  LatLng(3.4604966374907207, 98.79414134441095),
  LatLng(3.4604966374907207, 98.58497093286928),
  LatLng(3.723676082516775, 98.58497093286928),
];

/// Batas koordinat area Kampus USU (parameter One-Way berangkat vs pulang).
const List<LatLng> kCampusBoundaryPolygon = [
  LatLng(3.5675574415402593, 98.65318751088353),
  LatLng(3.5675574415402593, 98.66046800964239),
  LatLng(3.556173360038798, 98.66046800964239),
  LatLng(3.556173360038798, 98.65318751088353),
  LatLng(3.5675574415402593, 98.65318751088353),
];

/// Cek apakah titik berada di dalam area jangkauan layanan GasKampus.
bool isWithinServiceArea(LatLng point) {
  return _pointInPolygon(point, kServiceAreaPolygon);
}

/// Cek apakah titik berada di dalam polygon Kampus USU.
bool isInsideCampusArea(LatLng point) {
  return _pointInPolygon(point, kCampusBoundaryPolygon);
}

/// Generate nomor resi unik acak per orderan (format: `GK-XXXXXXXX`).
String generateReceiptNumber({math.Random? random}) {
  final rng = random ?? math.Random.secure();
  final digits = List.generate(8, (_) => rng.nextInt(10)).join();
  return 'GK-$digits';
}

/// Validasi transisi status perjalanan driver (urutan wajib berurutan + radius lokasi <= 500 m).
/// Return `null` jika valid, atau pesan alasan penolakan jika tidak valid.
String? validateDriverStatusTransition({
  required String currentStatus,
  required String targetStatus,
  required double distanceToTargetMeters,
  double maxDistanceMeters = 500.0,
}) {
  const allowedNext = <String, String>{
    'onPickup': 'arrived',
    'arrived': 'onTrip',
    'onTrip': 'completed',
  };

  if (currentStatus == 'completed') {
    return 'Perjalanan sudah selesai.';
  }
  if (currentStatus == targetStatus) {
    return 'Status sudah berada pada tahap ini.';
  }

  final expectedNext = allowedNext[currentStatus];
  if (expectedNext != targetStatus) {
    final expectedLabel = switch (expectedNext) {
      'arrived' => 'Tiba di Titik Jemput',
      'onTrip' => 'Mulai Antar ke Tujuan',
      'completed' => 'Selesai / Sampai Tujuan',
      _ => 'tahap berikutnya',
    };
    return 'Urutan status tidak valid. Lanjutkan ke "$expectedLabel" terlebih dahulu.';
  }

  if (distanceToTargetMeters > maxDistanceMeters) {
    final metersText = distanceToTargetMeters.round();
    final targetLabel = (targetStatus == 'completed')
        ? 'lokasi tujuan'
        : 'titik jemput';
    return 'Anda masih berjarak $metersText m dari $targetLabel (maks. ${maxDistanceMeters.round()} m). Dekati $targetLabel terlebih dahulu.';
  }

  return null;
}

/// Point-in-polygon via ray casting. Murni, tanpa I/O.
bool _pointInPolygon(LatLng point, List<LatLng> polygon) {
  if (polygon.length < 3) return false;
  bool inside = false;
  final n = polygon.length;
  for (int i = 0, j = n - 1; i < n; j = i++) {
    final yi = polygon[i].latitude;
    final xi = polygon[i].longitude;
    final yj = polygon[j].latitude;
    final xj = polygon[j].longitude;
    if (((yi > point.latitude) != (yj > point.latitude)) &&
        (point.longitude < (xj - xi) * (point.latitude - yi) / (yj - yi) + xi)) {
      inside = !inside;
    }
  }
  return inside;
}

/// Jarak haversine dalam km.
double haversineKm(LatLng a, LatLng b) {
  const r = 6371.0;
  final dLat = _rad(b.latitude - a.latitude);
  final dLon = _rad(b.longitude - a.longitude);
  final x = math.sin(dLat / 2) * math.sin(dLat / 2) +
      math.cos(_rad(a.latitude)) *
          math.cos(_rad(b.latitude)) *
          math.sin(dLon / 2) *
          math.sin(dLon / 2);
  final clamped = x.clamp(0.0, 1.0);
  return r * 2 * math.atan2(math.sqrt(clamped), math.sqrt(1 - clamped));
}

double _rad(double deg) => deg * math.pi / 180.0;

/// Jarak minimum dari titik ke sisi polygon (meter).
double _minDistToPolygonEdgeMeters(LatLng point, List<LatLng> polygon) {
  double minDist = double.infinity;
  for (int i = 0, j = polygon.length - 1; i < polygon.length; j = i++) {
    final d = _pointToSegmentDistKm(point, polygon[j], polygon[i]);
    if (d < minDist) minDist = d;
  }
  return minDist * 1000.0;
}

double _pointToSegmentDistKm(LatLng p, LatLng a, LatLng b) {
  final ap = haversineKm(a, p);
  final ab = haversineKm(a, b);
  final bp = haversineKm(b, p);
  if (ab < 0.0001) return ap;
  // Proyeksi skalar
  final t = ((ap * ap) + (ab * ab) - (bp * bp)) / (2 * ab);
  if (t <= 0) return ap;
  if (t >= ab) return bp;
  // Jarak tegak lurus (aproksimasi)
  final h2 = (ap * ap) - (t * t);
  return h2 > 0 ? math.sqrt(h2) : 0;
}

/// Tentukan zona dari koordinat. Return null jika di luar kampus.
/// Urutan pengecekan: A → F. Jika di perbatasan, ambil pertama yang cocok.
/// Jika tidak masuk zona mana pun tapi ≤ 30 m dari tepi, pakai zona itu.
String? zoneOfPoint(LatLng point, List<CampusZone> zones) {
  // Exact match
  for (final z in zones) {
    if (_pointInPolygon(point, z.polygon)) return z.id;
  }
  // Toleransi 30 meter
  String? nearest;
  double nearestDist = double.infinity;
  for (final z in zones) {
    if (z.polygon.length < 3) continue;
    final d = _minDistToPolygonEdgeMeters(point, z.polygon);
    if (d < nearestDist) {
      nearestDist = d;
      nearest = z.id;
    }
  }
  if (nearestDist <= 30.0 && nearest != null) return nearest;
  return null;
}

/// Tentukan zona dari profil user (fakultas + jurusan opsional) berbasis kode tetap.
/// Jika kode fakultas == 'FT', zona ditentukan dari kode jurusan Teknik (wajib ada).
String? zoneOfUser(String? fakultas, String? jurusan) {
  final code = normalizeFaculty(fakultas);
  if (code == null) return null;

  if (code == 'FT') {
    final majorCode = normalizeTeknikMajor(jurusan);
    if (majorCode == null) return null;
    return _teknikMajorCodeToZone[majorCode];
  }

  return _facultyCodeToZone[code];
}

/// Data dispatch config — dibaca dari Firestore `config/dispatch`.
class DispatchConfig {
  final int maxScheduleGapMinutes;
  final int minScheduleBufferMinutes;
  final double maxDetourKm;

  const DispatchConfig({
    this.maxScheduleGapMinutes = kDefaultMaxScheduleGapMinutes,
    this.minScheduleBufferMinutes = 3,
    this.maxDetourKm = kDefaultMaxDetourKm,
  });

  factory DispatchConfig.fromMap(Map<String, dynamic> m) => DispatchConfig(
        maxScheduleGapMinutes: (m['maxScheduleGapMinutes'] as num?)?.toInt() ?? kDefaultMaxScheduleGapMinutes,
        minScheduleBufferMinutes: (m['minScheduleBufferMinutes'] as num?)?.toInt() ?? 3,
        maxDetourKm: (m['maxDetourKm'] as num?)?.toDouble() ?? kDefaultMaxDetourKm,
      );
}

/// Hitung jarak terpendek (km) dari sebuah titik [point] ke polyline rute jalan [routePoints].
/// Jika titik berada tepat di jalur rute terpendek driver, hasilnya ~0.0 km.
double pointToPolylineMinDistanceKm(LatLng point, List<LatLng> routePoints) {
  if (routePoints.isEmpty) return double.infinity;
  if (routePoints.length == 1) return haversineKm(point, routePoints.first);

  double minKm = double.infinity;
  for (int i = 0; i < routePoints.length - 1; i++) {
    final a = routePoints[i];
    final b = routePoints[i + 1];
    final d = _pointToSegmentDistanceKm(point, a, b);
    if (d < minKm) minKm = d;
  }
  return minKm;
}

double _pointToSegmentDistanceKm(LatLng p, LatLng a, LatLng b) {
  final dx = b.longitude - a.longitude;
  final dy = b.latitude - a.latitude;
  if (dx == 0 && dy == 0) return haversineKm(p, a);
  final t = (((p.longitude - a.longitude) * dx) +
          ((p.latitude - a.latitude) * dy)) /
      (dx * dx + dy * dy);
  final clamped = t.clamp(0.0, 1.0);
  final proj = LatLng(
    a.latitude + clamped * dy,
    a.longitude + clamped * dx,
  );
  return haversineKm(p, proj);
}

/// Hasil evaluasi tier lengkap beserta alasan diagnostik & jarak detour aktual.
class TierEvaluationResult {
  final int tier;
  final double detourKm;
  final String reason;

  const TierEvaluationResult({
    required this.tier,
    required this.detourKm,
    required this.reason,
  });
}

/// Data jadwal sederhana yang dibutuhkan evaluateTier (supaya fungsi murni).
class ScheduleInfo {
  final int startHour;
  final int startMinute;
  final int? endHour;
  final int? endMinute;

  const ScheduleInfo({
    required this.startHour,
    required this.startMinute,
    this.endHour,
    this.endMinute,
  });
}

/// Tentukan tier order. Fungsi MURNI — tanpa Firestore.
///
/// Return 1 (promo One-Way searah), 2 (driver kampus biasa), atau 3 (driver umum).
///
/// **Mode A — One-Way Berangkat ke Kampus:**
///   1. `driverRole == 'driver_kampus' && driverIsOnline && serviceType == 'GasRide'`
///   2. Driver berada di LUAR polygon kampus (`!isInsideCampusArea(driverPosition)`)
///   3. Tujuan masuk zona kampus & sama dengan zona fakultas driver
///   4. Detour searah <= `config.maxDetourKm` (1 km)
///   5. Ada jadwal kuliah hari ini yang belum mulai:
///      - Jam aktivitas (>= 06:00): kapan pun sebelum kelas mulai asal tiba >= buffer aman (3 menit) sebelum kelas.
///      - Dini hari (< 06:00): masuk jendela <= `config.maxScheduleGapMinutes` (30 menit) & tiba >= buffer aman.
///
/// **Mode B — One-Way Pulang dari Kampus:**
///   1. `driverRole == 'driver_kampus' && driverIsOnline && serviceType == 'GasRide'`
///   2. Driver berada di DALAM polygon kampus (`isInsideCampusArea(driverPosition)`)
///   3. Penumpang jemput di dalam kampus & tujuan di luar kampus
///   4. Jarak driver ke titik jemput <= `config.maxDetourKm` (1 km)
///   5. Ada jadwal kuliah driver hari ini yang sudah selesai (`now >= classEnd`, gap waktu bebas)
int evaluateTier({
  required String driverRole,
  required bool driverIsOnline,
  required String? driverFacultas,
  required String? driverJurusan,
  required List<ScheduleInfo> driverSchedulesToday,
  required LatLng pickup,
  required LatLng destination,
  required LatLng driverPosition,
  required DateTime now,
  required List<CampusZone> zones,
  String serviceType = 'GasRide',
  DispatchConfig config = const DispatchConfig(),
  double? roadDetourKmOverride,
  List<LatLng>? driverDirectRoutePoints,
}) {
  return evaluateTierDetail(
    driverRole: driverRole,
    driverIsOnline: driverIsOnline,
    driverFacultas: driverFacultas,
    driverJurusan: driverJurusan,
    driverSchedulesToday: driverSchedulesToday,
    pickup: pickup,
    destination: destination,
    driverPosition: driverPosition,
    now: now,
    zones: zones,
    serviceType: serviceType,
    config: config,
    roadDetourKmOverride: roadDetourKmOverride,
    driverDirectRoutePoints: driverDirectRoutePoints,
  ).tier;
}

/// Sama seperti [evaluateTier], tetapi mengembalikan [TierEvaluationResult] berisi
/// tier, jarak detour (km), dan alasan kenapa lolos/gagal One-Way.
TierEvaluationResult evaluateTierDetail({
  required String driverRole,
  required bool driverIsOnline,
  required String? driverFacultas,
  required String? driverJurusan,
  required List<ScheduleInfo> driverSchedulesToday,
  required LatLng pickup,
  required LatLng destination,
  required LatLng driverPosition,
  required DateTime now,
  required List<CampusZone> zones,
  String serviceType = 'GasRide',
  DispatchConfig config = const DispatchConfig(),
  double? roadDetourKmOverride,
  List<LatLng>? driverDirectRoutePoints,
}) {
  // Driver umum selalu tier 3
  if (driverRole != 'driver_kampus') {
    return const TierEvaluationResult(
      tier: 3,
      detourKm: 0,
      reason: 'Driver Umum (Tier 3)',
    );
  }
  if (!driverIsOnline) {
    return const TierEvaluationResult(
      tier: 2,
      detourKm: 0,
      reason: 'Driver mahasiswa tidak online',
    );
  }

  // Tier 1 hanya berlaku untuk GasRide (motor); GasCar/lainnya tidak boleh tier 1
  if (serviceType.trim().toLowerCase() != 'gasride') {
    return const TierEvaluationResult(
      tier: 2,
      detourKm: 0,
      reason: 'One-Way hanya berlaku untuk GasRide',
    );
  }
  if (driverSchedulesToday.isEmpty) {
    return const TierEvaluationResult(
      tier: 2,
      detourKm: 0,
      reason: 'Driver tidak memiliki jadwal kuliah hari ini',
    );
  }

  final driverInCampus = isInsideCampusArea(driverPosition);
  final pickupInCampus =
      isInsideCampusArea(pickup) || zoneOfPoint(pickup, zones) != null;
  final destZone = zoneOfPoint(destination, zones);
  final destInCampus = isInsideCampusArea(destination) || destZone != null;
  final driverZone = zoneOfUser(driverFacultas, driverJurusan);

  final driverToPickup = haversineKm(driverPosition, pickup);
  final pickupToDest = haversineKm(pickup, destination);
  final driverToDest = haversineKm(driverPosition, destination);
  final haversineDetour =
      math.max(0.0, (driverToPickup + pickupToDest) - driverToDest);

  // Bandingkan pickup terhadap polyline rute jalan terpendek driver (jika tersedia):
  // - 0 km jika mahasiswa tepat di jalur tercepat driver (tahan gangguan putar balik OSRM 1 arah)
  // - tetap memblokir pickup jauh/berlawanan arah karena haversineDetour ikut dicek.
  double computeEffectiveDetour() {
    if (roadDetourKmOverride != null) {
      if (driverDirectRoutePoints != null && driverDirectRoutePoints.length >= 2) {
        final distToRoute =
            pointToPolylineMinDistanceKm(pickup, driverDirectRoutePoints);
        final polylineBound = math.max(distToRoute, haversineDetour);
        return math.min(roadDetourKmOverride, polylineBound);
      }
      return roadDetourKmOverride;
    }
    if (driverDirectRoutePoints != null && driverDirectRoutePoints.length >= 2) {
      final distToRoute =
          pointToPolylineMinDistanceKm(pickup, driverDirectRoutePoints);
      return math.max(distToRoute, haversineDetour);
    }
    return haversineDetour;
  }

  // ── Mode A: One-Way BERANGKAT ke Kampus ────────────────────────────────────
  if (!driverInCampus && destZone != null && driverZone == destZone) {
    final detour = computeEffectiveDetour();
    if (detour > config.maxDetourKm) {
      return TierEvaluationResult(
        tier: 2,
        detourKm: detour,
        reason:
            'Tambahan jarak ${detour.toStringAsFixed(2)} km melebihi toleransi ${config.maxDetourKm} km',
      );
    }
    final totalDistKm = driverToPickup + pickupToDest;
    final etaMinutes = (totalDistKm / 25.0 * 60.0).ceil();
    final etaTime = now.add(Duration(minutes: etaMinutes));

    for (final s in driverSchedulesToday) {
      final classStart = DateTime(
        now.year,
        now.month,
        now.day,
        s.startHour,
        s.startMinute,
      );
      final minutesUntilClass = classStart.difference(now).inMinutes;
      if (minutesUntilClass < config.minScheduleBufferMinutes) continue;

      // Sebelum jam 06:00 pagi (bukan jam aktivitas normal), hanya aktif dalam jendela <= 30 menit
      if (now.hour < 6 && minutesUntilClass > config.maxScheduleGapMinutes) {
        continue;
      }

      // Estimasi tiba tidak boleh bikin telat (minimal sisa >= buffer aman sebelum kelas)
      final gapMinutes = classStart.difference(etaTime).inMinutes;
      if (gapMinutes < config.minScheduleBufferMinutes) continue;
      if (etaTime.isAfter(classStart)) continue;

      return TierEvaluationResult(
        tier: 1,
        detourKm: detour,
        reason:
            'One-Way Berangkat Zona $destZone (tambahan jarak ${detour.toStringAsFixed(2)} km)',
      );
    }
    return TierEvaluationResult(
      tier: 2,
      detourKm: detour,
      reason: now.hour < 6
          ? 'Di luar jam aktivitas (< 06:00) dan tidak ada kelas dalam 30 menit ke depan'
          : 'Tidak ada jadwal kelas yang belum dimulai hari ini (atau waktu terlalu mepet < 3 menit)',
    );
  }

  // ── Mode B: One-Way PULANG dari Kampus ─────────────────────────────────────
  final pulangDetour = roadDetourKmOverride ?? driverToPickup;
  if (driverInCampus && pickupInCampus && !destInCampus) {
    if (pulangDetour > config.maxDetourKm) {
      return TierEvaluationResult(
        tier: 2,
        detourKm: pulangDetour,
        reason:
            'Jarak jemput pulang ${pulangDetour.toStringAsFixed(2)} km melebihi toleransi ${config.maxDetourKm} km',
      );
    }
    for (final s in driverSchedulesToday) {
      final classStart = DateTime(
        now.year,
        now.month,
        now.day,
        s.startHour,
        s.startMinute,
      );
      final classEnd = (s.endHour != null && s.endMinute != null)
          ? DateTime(now.year, now.month, now.day, s.endHour!, s.endMinute!)
          : classStart.add(const Duration(minutes: 100));

      // Setelah kelas selesai (walau ada gap waktu tetap dianggap pulang dari kampus)
      if (!now.isBefore(classEnd)) {
        return TierEvaluationResult(
          tier: 1,
          detourKm: pulangDetour,
          reason:
              'One-Way Pulang dari Kampus (jarak jemput ${pulangDetour.toStringAsFixed(2)} km)',
        );
      }
    }
    return TierEvaluationResult(
      tier: 2,
      detourKm: pulangDetour,
      reason: 'Kelas driver hari ini belum selesai untuk One-Way Pulang',
    );
  }

  return TierEvaluationResult(
    tier: 2,
    detourKm: haversineDetour,
    reason: driverInCampus
        ? 'Driver sudah di dalam kampus (hanya berlaku One-Way Pulang ke luar kampus)'
        : 'Tujuan (${destZone ?? 'luar kampus'}) tidak sama dengan zona fakultas driver (${driverZone ?? '-'})',
  );
}

/// Konversi array koordinat GeoJSON `[[lng, lat], ...]` ke `List<LatLng>` (`LatLng(lat, lng)`).
/// Fungsi murni (tanpa rootBundle) agar bisa diuji langsung di unit test.
List<LatLng> parseCoordinates(List<dynamic> raw) {
  return raw.map<LatLng>((c) {
    final pair = c as List<dynamic>;
    // GeoJSON = [lng, lat] → LatLng(lat, lng)
    return LatLng((pair[1] as num).toDouble(), (pair[0] as num).toDouble());
  }).toList();
}

// ── I/O layer ───────────────────────────────────────────────────────────────

class ZoneService {
  static List<CampusZone>? _cache;
  static DispatchConfig _dispatchConfig = const DispatchConfig();

  static DispatchConfig get dispatchConfig => _dispatchConfig;

  /// Baca zona dari Firestore, cache di memori. Panggil sekali per sesi.
  static Future<List<CampusZone>> loadZones() async {
    if (_cache != null) return _cache!;
    try {
      final snap = await FirebaseFirestore.instance.collection('zones').get();
      if (snap.docs.isNotEmpty) {
        final loaded = snap.docs
            .map((d) => CampusZone.fromMap(d.data(), d.id))
            .where((z) => z.polygon.length >= 3)
            .toList();
        if (loaded.isNotEmpty) {
          // Urutkan A → F
          loaded.sort((a, b) => a.id.compareTo(b.id));
          _cache = loaded;
          return _cache!;
        }
      }
    } catch (_) {}
    // Fallback ke asset GeoJSON lokal jika koleksi Firestore `zones` belum di-seed
    try {
      final assetZones = await parseGeoJsonAsset();
      if (assetZones.isNotEmpty) {
        _cache = assetZones;
        return _cache!;
      }
    } catch (_) {}
    return [];
  }

  /// Load dispatch config dari Firestore (opsional).
  static Future<void> loadDispatchConfig() async {
    try {
      final doc = await FirebaseFirestore.instance.collection('config').doc('dispatch').get();
      if (doc.exists && doc.data() != null) {
        _dispatchConfig = DispatchConfig.fromMap(doc.data()!);
      }
    } catch (_) {}
  }

  /// Parse GeoJSON asset ke list CampusZone (untuk seed).
  static Future<List<CampusZone>> parseGeoJsonAsset() async {
    final raw = await rootBundle.loadString('assets/zones/usu_zones.geojson');
    final geojson = jsonDecode(raw) as Map<String, dynamic>;
    final features = geojson['features'] as List<dynamic>;
    final places = placesPerZone;
    final zones = <CampusZone>[];

    for (final f in features) {
      final props = f['properties'] as Map<String, dynamic>;
      // Ambil ID huruf dari key: "Zona A" → "A"
      final key = props.keys.first; // e.g. "Zona A"
      final id = key.replaceFirst('Zona ', '');

      final coords = (f['geometry']['coordinates'] as List).first as List;
      final polygon = parseCoordinates(coords);

      zones.add(CampusZone(
        id: id,
        name: 'Zona $id',
        polygon: polygon,
        places: places[id] ?? [],
      ));
    }

    zones.sort((a, b) => a.id.compareTo(b.id));
    return zones;
  }

  /// Reset cache (untuk testing).
  static void clearCache() => _cache = null;
}
