import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import '../../models/user_model.dart';
import '../../services/rating_service.dart';

const Color kPrimary = Color(0xFFC0F637);
const Color kPrimaryDeep = Color(0xFF8DBF1A);
const Color kCardDark = Color(0xFF1E293B);
const Color kBgDark = Color(0xFF0F172A);

TextStyle _body(Color c, double sz, FontWeight w, {double? ls, double? h}) =>
    TextStyle(
      color: c,
      fontSize: sz,
      fontWeight: w,
      letterSpacing: ls,
      height: h,
    );

/// Menampilkan daftar driver terverifikasi nyata dari Firestore, diurutkan
/// berdasarkan rating tertinggi (tanpa data dummy, hemat kuota dengan `.get()` + refresh).
class FavoriteDriversScreen extends StatefulWidget {
  const FavoriteDriversScreen({super.key});

  @override
  State<FavoriteDriversScreen> createState() => _FavoriteDriversScreenState();
}

class _FavoriteDriversScreenState extends State<FavoriteDriversScreen> {
  late Future<QuerySnapshot<Map<String, dynamic>>> _driversFuture;

  @override
  void initState() {
    super.initState();
    _driversFuture = _fetchDrivers();
  }

  Future<QuerySnapshot<Map<String, dynamic>>> _fetchDrivers() {
    return FirebaseFirestore.instance
        .collection('users')
        .where('role', whereIn: ['driver_kampus', 'driver_umum'])
        .limit(60)
        .get();
  }

  Future<void> _refresh() async {
    final next = _fetchDrivers();
    setState(() => _driversFuture = next);
    await next;
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final tp = isDark ? Colors.white : const Color(0xFF0F172A);
    final ts = isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B);
    final bg = isDark ? kBgDark : Colors.white;
    final card = isDark ? kCardDark : const Color(0xFFF8FAFC);
    final border = isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0);

    return Scaffold(
      backgroundColor: bg,
      appBar: AppBar(
        backgroundColor: bg,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1.0),
          child: Container(color: border, height: 1.0),
        ),
        leading: IconButton(
          icon: Icon(Icons.arrow_back_rounded, color: tp),
          onPressed: () => Navigator.pop(context),
        ),
        title: Text(
          'Driver Terbaik & Favorit',
          style: _body(tp, 18, FontWeight.bold),
        ),
        centerTitle: true,
        actions: [
          IconButton(
            tooltip: 'Perbarui daftar',
            icon: Icon(Icons.refresh_rounded, color: tp),
            onPressed: _refresh,
          ),
        ],
      ),
      body: FutureBuilder<QuerySnapshot<Map<String, dynamic>>>(
        future: _driversFuture,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting &&
              !snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final docs = (snapshot.data?.docs ?? [])
              .where((doc) => UserModel.canDriverTakeOrders(doc.data()))
              .toList();

          docs.sort((a, b) {
            final ra = (a.data()['rating'] as num?)?.toDouble() ?? 0.0;
            final rb = (b.data()['rating'] as num?)?.toDouble() ?? 0.0;
            final cmp = rb.compareTo(ra);
            if (cmp != 0) return cmp;
            final ta = (a.data()['totalTrips'] as num?)?.toInt() ?? 0;
            final tb = (b.data()['totalTrips'] as num?)?.toInt() ?? 0;
            return tb.compareTo(ta);
          });

          if (docs.isEmpty) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(28),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.two_wheeler_rounded,
                      size: 56,
                      color: ts.withValues(alpha: 0.45),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'Belum Ada Driver Terdaftar',
                      style: _body(tp, 16, FontWeight.bold),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Daftar driver aktif yang sudah terverifikasi Admin akan muncul di sini beserta rating nyata dari penumpang.',
                      textAlign: TextAlign.center,
                      style: _body(ts, 12.5, FontWeight.w500, h: 1.4),
                    ),
                  ],
                ),
              ),
            );
          }

          return RefreshIndicator(
            onRefresh: _refresh,
            color: kPrimaryDeep,
            child: ListView.separated(
              padding: const EdgeInsets.all(20),
              physics: const AlwaysScrollableScrollPhysics(
                parent: BouncingScrollPhysics(),
              ),
              itemCount: docs.length,
            separatorBuilder: (_, _) => const SizedBox(height: 12),
            itemBuilder: (context, index) {
              final data = docs[index].data();
              final profile =
                  (data['driverProfile'] as Map<String, dynamic>?) ?? {};
              final name = (data['name'] ?? 'Driver GasKampus').toString();
              final plat =
                  (data['vehiclePlate'] ?? profile['vehiclePlate'] ?? '-')
                      .toString();
              final vehicle =
                  (data['vehicleBrand'] ?? profile['vehicleBrand'] ?? 'Motor')
                      .toString();
              final ratingVal = (data['rating'] as num?)?.toDouble() ?? 0.0;
              final ratingCount = (data['ratingCount'] as num?)?.toInt() ?? 0;
              final trips = (data['totalTrips'] as num?)?.toInt() ?? 0;
              final isOnline = data['isOnline'] == true;
              final roleLabel = (data['role'] ?? '') == 'driver_kampus'
                  ? 'Driver Mahasiswa'
                  : 'Driver Umum';

              return Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: card,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: border),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 50,
                      height: 50,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: kPrimary.withValues(alpha: 0.2),
                        border: Border.all(
                          color: isOnline ? const Color(0xFF16A34A) : border,
                          width: isOnline ? 2 : 1,
                        ),
                      ),
                      child: Center(
                        child: Text(
                          name.isNotEmpty ? name[0].toUpperCase() : 'D',
                          style: _body(tp, 18, FontWeight.bold),
                        ),
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            name,
                            style: _body(tp, 15.5, FontWeight.bold),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '$roleLabel · $vehicle',
                            style: _body(ts, 11.5, FontWeight.w500),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          const SizedBox(height: 6),
                          Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: kPrimary.withValues(alpha: 0.22),
                                  borderRadius: BorderRadius.circular(4),
                                ),
                                child: Text(
                                  plat,
                                  style: _body(ts, 10.5, FontWeight.w700, ls: 0.8),
                                ),
                              ),
                              const SizedBox(width: 8),
                              const Icon(
                                Icons.star_rounded,
                                color: Colors.amber,
                                size: 15,
                              ),
                              const SizedBox(width: 3),
                              Text(
                                ratingVal > 0
                                    ? '${RatingService.formatDisplay(ratingVal)}${ratingCount > 0 ? ' ($ratingCount)' : ''}'
                                    : 'Baru',
                                style: _body(tp, 12, FontWeight.w700),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                '· $trips trip',
                                style: _body(ts, 11, FontWeight.w500),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: isOnline
                            ? const Color(0xFF16A34A).withValues(alpha: 0.14)
                            : ts.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(99),
                      ),
                      child: Text(
                        isOnline ? 'Online' : 'Offline',
                        style: TextStyle(
                          color: isOnline ? const Color(0xFF16A34A) : ts,
                          fontSize: 10.5,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
          );
        },
      ),
    );
  }
}
