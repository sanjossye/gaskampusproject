import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:typed_data';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import '../models/merchant_model.dart';
import 'notification_service.dart';
import 'wallet_service.dart';

/// Kategori toko makanan yang tersedia saat registrasi dan pengelolaan toko.
const List<String> kMerchantCategories = [
  'Ayam & Nasi',
  'Mie & Bakso',
  'Kopi & Minuman',
  'Snack & Bakery',
  'Aneka Masakan',
];

/// Kategori item menu makanan.
const List<String> kMenuCategories = [
  'Makanan Berat',
  'Paket Hemat',
  'Minuman',
  'Snack & Cemilan',
];

/// Pilihan tema warna banner bawaan untuk toko makanan.
class MerchantBannerThemeStyle {
  final String key;
  final String label;
  final List<Color> gradient;
  final Color textColor;
  final Color badgeBg;
  final Color badgeText;
  final IconData watermarkIcon;

  const MerchantBannerThemeStyle({
    required this.key,
    required this.label,
    required this.gradient,
    required this.textColor,
    required this.badgeBg,
    required this.badgeText,
    required this.watermarkIcon,
  });
}

const List<MerchantBannerThemeStyle> kMerchantBannerThemes = [
  MerchantBannerThemeStyle(
    key: 'lime',
    label: 'Lime Kampus',
    gradient: [Color(0xFFC0F637), Color(0xFF9EE01E)],
    textColor: Color(0xFF0A0F02),
    badgeBg: Color(0xFF0A0F02),
    badgeText: Color(0xFFC0F637),
    watermarkIcon: Icons.restaurant_rounded,
  ),
  MerchantBannerThemeStyle(
    key: 'orange',
    label: 'Hangat Kuliner',
    gradient: [Color(0xFFFF9F43), Color(0xFFFF6B35)],
    textColor: Colors.white,
    badgeBg: Colors.white,
    badgeText: Color(0xFF9A3412),
    watermarkIcon: Icons.local_dining_rounded,
  ),
  MerchantBannerThemeStyle(
    key: 'emerald',
    label: 'Hijau Segar',
    gradient: [Color(0xFF16A34A), Color(0xFF0D7A3B)],
    textColor: Colors.white,
    badgeBg: Color(0xFFC0F637),
    badgeText: Color(0xFF0A0F02),
    watermarkIcon: Icons.eco_rounded,
  ),
  MerchantBannerThemeStyle(
    key: 'berry',
    label: 'Kopi & Dessert',
    gradient: [Color(0xFF8B5CF6), Color(0xFF6366F1)],
    textColor: Colors.white,
    badgeBg: Colors.white,
    badgeText: Color(0xFF4C1D95),
    watermarkIcon: Icons.local_cafe_rounded,
  ),
  MerchantBannerThemeStyle(
    key: 'dark',
    label: 'Elegan Gelap',
    gradient: [Color(0xFF1D2210), Color(0xFF2D3917)],
    textColor: Colors.white,
    badgeBg: Color(0xFFC0F637),
    badgeText: Color(0xFF0A0F02),
    watermarkIcon: Icons.storefront_rounded,
  ),
];

MerchantBannerThemeStyle merchantBannerThemeFor(String key) {
  for (final theme in kMerchantBannerThemes) {
    if (theme.key == key) return theme;
  }
  return kMerchantBannerThemes.first;
}

/// Service pengelolaan data Merchant Toko Makanan & Menu (`merchants/{uid}` di Firestore).
class MerchantService {
  final FirebaseFirestore _db = FirebaseFirestore.instance;

  CollectionReference<Map<String, dynamic>> get _merchants =>
      _db.collection('merchants');

  CollectionReference<Map<String, dynamic>> get _orders =>
      _db.collection('orders');

  /// Cache lokal sesi bila offline / Firebase belum diisi.
  static final List<MerchantModel> sessionMerchants = [];

  /// Contoh merchant bawaan kampus USU yang ditampilkan sebagai fallback bila koleksi
  /// `merchants` di Firestore masih kosong (sebelum merchant asli mendaftar atau di-seed).
  static List<MerchantModel> get fallbackDemoMerchants {
    final now = DateTime.now();
    return [
      MerchantModel(
        id: 'demo_merchant_bunda',
        ownerUid: 'demo_merchant_bunda',
        name: 'Warung Geprek Bunda USU',
        ownerName: 'Ibu Sari',
        phone: '081200008801',
        category: 'Ayam & Nasi',
        address: 'Kantin Pusat USU Lt. 1, Jl. Universitas No. 9, Medan',
        latitude: 3.5628,
        longitude: 98.6578,
        bannerHeadline: 'Gratis Es Teh setiap pembelian Paket Komplit!',
        bannerTheme: 'orange',
        isOpen: true,
        rating: 0.0,
        ratingCount: 0,
        totalOrders: 0,
        createdAt: now,
        updatedAt: now,
        menus: const [
          MerchantMenuItem(
            id: 'm1',
            name: 'Paket Ayam Geprek Komplit',
            description: 'Nasi putih, ayam geprek sambal bawang, tahu & lalapan',
            price: 15000,
            category: 'Paket Hemat',
          ),
          MerchantMenuItem(
            id: 'm2',
            name: 'Ayam Bakar Madu + Nasi',
            description: 'Bumbu madu bakar khas dengan sambal kecap terasi',
            price: 18000,
            category: 'Makanan Berat',
          ),
          MerchantMenuItem(
            id: 'm3',
            name: 'Indomie Goreng Telur Kornet',
            description: 'Topping telur mata sapi + sawi + bawang goreng',
            price: 12000,
            category: 'Makanan Berat',
          ),
          MerchantMenuItem(
            id: 'm4',
            name: 'Es Teh Manis Jumbo',
            description: 'Segar dingin manis pas untuk menemani makan siang',
            price: 5000,
            category: 'Minuman',
          ),
        ],
      ),
      MerchantModel(
        id: 'demo_merchant_kopi',
        ownerUid: 'demo_merchant_kopi',
        name: 'Kedai Kopi & Mie Fasilkom',
        ownerName: 'Bang Rizky',
        phone: '081200008802',
        category: 'Kopi & Minuman',
        address: 'Jl. Dr. T. Mansyur Pintu 1 USU, Padang Bulan, Medan',
        latitude: 3.5648,
        longitude: 98.6562,
        bannerHeadline: 'Kopi Susu Gula Aren mulai Rp 10.000 khusus Mahasiswa!',
        bannerTheme: 'lime',
        isOpen: true,
        rating: 0.0,
        ratingCount: 0,
        totalOrders: 0,
        createdAt: now,
        updatedAt: now,
        menus: const [
          MerchantMenuItem(
            id: 'k1',
            name: 'Es Kopi Susu Gula Aren',
            description: 'Espresso robusta Medan + susu segar + gula aren asli',
            price: 12000,
            category: 'Minuman',
          ),
          MerchantMenuItem(
            id: 'k2',
            name: 'Matcha Latte Creamy',
            description: 'Pure matcha Jepang dengan susu full cream dingin',
            price: 15000,
            category: 'Minuman',
          ),
          MerchantMenuItem(
            id: 'k3',
            name: 'Mie Ayam Jamur Spesial',
            description: 'Mie kenyal dengan topping ayam kecap & pangsit renyah',
            price: 16000,
            category: 'Makanan Berat',
          ),
          MerchantMenuItem(
            id: 'k4',
            name: 'Roti Bakar Coklat Keju',
            description: 'Roti tebal panggang mentega isi coklat lumer & keju parut',
            price: 10000,
            category: 'Snack & Cemilan',
          ),
        ],
      ),
    ];
  }

  /// Stream seluruh toko makanan dari Firestore (diurutkan buka terlebih dulu).
  Stream<List<MerchantModel>> streamMerchants() {
    return _merchants.snapshots().map((snap) {
      final list = snap.docs
          .map((doc) => MerchantModel.fromMap(doc.data(), doc.id))
          .toList();
      for (final local in sessionMerchants) {
        if (!list.any((m) => m.id == local.id)) {
          list.add(local);
        }
      }
      list.sort((a, b) {
        if (a.isOpen != b.isOpen) return a.isOpen ? -1 : 1;
        return b.updatedAt.compareTo(a.updatedAt);
      });
      return list;
    });
  }

  /// Stream profil satu merchant milik user yang sedang login.
  Stream<MerchantModel?> streamMerchantById(String merchantId) {
    return _merchants.doc(merchantId).snapshots().map((doc) {
      if (!doc.exists || doc.data() == null) return null;
      return MerchantModel.fromMap(doc.data()!, doc.id);
    });
  }

  /// Simpan atau perbarui data toko makanan (termasuk alamat, banner, kategori).
  Future<void> upsertMerchant(MerchantModel merchant) async {
    final idx = sessionMerchants.indexWhere((m) => m.id == merchant.id);
    if (idx >= 0) {
      sessionMerchants[idx] = merchant;
    } else {
      sessionMerchants.insert(0, merchant);
    }
    await _merchants
        .doc(merchant.id)
        .set(merchant.toMap(), SetOptions(merge: true));
  }

  /// Perbarui daftar menu makanan pada toko.
  Future<void> updateMenus(
    String merchantId,
    List<MerchantMenuItem> menus,
  ) async {
    final idx = sessionMerchants.indexWhere((m) => m.id == merchantId);
    if (idx >= 0) {
      sessionMerchants[idx] = sessionMerchants[idx].copyWith(
        menus: menus,
        updatedAt: DateTime.now(),
      );
    }
    await _merchants.doc(merchantId).set({
      'menus': menus.map((m) => m.toMap()).toList(),
      'updatedAt': DateTime.now().toIso8601String(),
    }, SetOptions(merge: true));
  }

  /// Ubah status buka / tutup toko makanan.
  Future<void> setStoreOpen(String merchantId, bool isOpen) async {
    await _merchants.doc(merchantId).set({
      'isOpen': isOpen,
      'updatedAt': DateTime.now().toIso8601String(),
    }, SetOptions(merge: true));
  }

  /// Stream pesanan makanan masuk khusus merchant tertentu.
  Stream<QuerySnapshot<Map<String, dynamic>>> streamMerchantOrders(
    String merchantId,
  ) {
    return _orders
        .where('merchantId', isEqualTo: merchantId)
        .snapshots();
  }

  /// Stream pesanan makanan aktif untuk Driver (Driver Mahasiswa & Driver Umum).
  /// Menggunakan single-field `whereIn` pada `status` agar tidak membaca riwayat lama.
  Stream<QuerySnapshot<Map<String, dynamic>>> streamActiveFoodOrders() {
    return _orders
        .where(
          'status',
          whereIn: const [
            'pending',
            'accepted',
            'preparing',
            'going_to_merchant',
            'picked_up',
            'onTrip',
          ],
        )
        .limit(30)
        .snapshots();
  }

  /// Stream satu pesanan secara real-time untuk pelacakan status oleh mahasiswa.
  Stream<DocumentSnapshot<Map<String, dynamic>>> streamOrderById(
    String orderId,
  ) {
    return _orders.doc(orderId).snapshots();
  }

  /// Driver mengambil tugas untuk menuju toko merchant.
  Future<void> acceptFoodOrderToMerchant({
    required String orderId,
    required String driverId,
    required String driverName,
  }) async {
    await _orders.doc(orderId).update({
      'status': 'going_to_merchant',
      'driverId': driverId,
      'driverName': driverName,
      'goingToMerchantAt': DateTime.now().toIso8601String(),
      'updatedAt': DateTime.now().toIso8601String(),
    });
  }

  /// Merchant menandai bahwa makanan telah diambil oleh driver.
  Future<void> markFoodPickedUpByDriver(String orderId) async {
    await _orders.doc(orderId).update({
      'status': 'picked_up',
      'pickedUpAt': DateTime.now().toIso8601String(),
      'updatedAt': DateTime.now().toIso8601String(),
    });
  }

  /// Driver mulai mengantar pesanan makanan menuju lokasi mahasiswa.
  Future<void> startFoodDeliveryToCustomer(String orderId) async {
    await _orders.doc(orderId).update({
      'status': 'onTrip',
      'onTripAt': DateTime.now().toIso8601String(),
      'updatedAt': DateTime.now().toIso8601String(),
    });
  }

  /// Driver mencentang "Saya Sudah Sampai" saat pesanan makanan tiba di lokasi pemesan.
  /// Sekaligus mengkreditkan ongkir bersih (`deliveryFare`) ke dompet driver secara atomik & idempoten.
  Future<void> confirmFoodArrivedByDriver(String orderId) async {
    final now = DateTime.now();
    final nowIso = now.toIso8601String();
    final todayKey = WalletService.todayDateKey(now);
    final orderRef = _orders.doc(orderId);

    String driverId = '';
    String passengerId = '';
    String merchantId = '';
    String merchantName = 'GasMakan';
    DriverSettlement? settled;

    await _db.runTransaction<void>((tx) async {
      final orderSnap = await tx.get(orderRef);
      if (!orderSnap.exists) return;
      final data = orderSnap.data() ?? {};

      final bool alreadySettled = data['walletSettled'] == true;
      driverId = (data['driverId'] ?? '').toString().trim();
      passengerId = (data['passengerId'] ?? '').toString().trim();
      merchantId = (data['merchantId'] ?? '').toString().trim();
      merchantName =
          (data['merchantName'] ?? data['originName'] ?? 'GasMakan').toString();
      final int deliveryFare =
          (data['deliveryFare'] as num?)?.toInt() ??
          (data['fareAmount'] as num?)?.toInt() ??
          0;
      final String payMethod = (data['paymentMethod'] ?? 'GasPay').toString();

      DocumentReference<Map<String, dynamic>>? driverRef;
      DocumentReference<Map<String, dynamic>>? driverWalletRef;
      Map<String, dynamic> driverData = const {};
      int curDriverBal = 0;

      if (!alreadySettled && driverId.isNotEmpty) {
        driverRef = _db.collection('users').doc(driverId);
        driverWalletRef = _db.collection('wallets').doc(driverId);
        final dSnap = await tx.get(driverRef);
        driverData = dSnap.data() ?? const {};
        final wSnap = await tx.get(driverWalletRef);
        curDriverBal = (wSnap.data()?['balance'] as num?)?.toInt() ?? 0;
      }

      final String driverRole =
          (driverData['role'] ?? 'driver_umum').toString();
      final calc = WalletService.calculateDriverSettlement(
        fareAmount: deliveryFare,
        driverRole: driverRole,
        paymentMethod: payMethod,
      );

      tx.set(
        orderRef,
        {
          'status': 'completed',
          'paymentStatus': 'paid',
          'walletSettled': true,
          'arrivedCheckedByDriver': true,
          'commissionAmount': calc.commission,
          'netEarnings': calc.netEarnings,
          'completedAt': nowIso,
          'updatedAt': nowIso,
        },
        SetOptions(merge: true),
      );

      if (!alreadySettled && merchantId.isNotEmpty) {
        tx.set(
          _merchants.doc(merchantId),
          {
            'totalOrders': FieldValue.increment(1),
            'updatedAt': nowIso,
          },
          SetOptions(merge: true),
        );
      }

      if (!alreadySettled &&
          driverId.isNotEmpty &&
          driverRef != null &&
          driverWalletRef != null) {
        settled = calc;
        final prevDate = (driverData['todayEarningsDate'] ?? '').toString();
        final prevToday = prevDate == todayKey
            ? ((driverData['todayEarnings'] as num?)?.toInt() ?? 0)
            : 0;

        tx.set(
          driverRef,
          {
            'totalTrips': FieldValue.increment(1),
            'todayEarnings': prevToday + calc.netEarnings,
            'todayEarningsDate': todayKey,
            'updatedAt': nowIso,
          },
          SetOptions(merge: true),
        );

        tx.set(
          driverWalletRef,
          {
            'userId': driverId,
            'balance': curDriverBal + calc.driverWalletDelta,
            'updatedAt': nowIso,
          },
          SetOptions(merge: true),
        );

        if (deliveryFare > 0) {
          final pct = (calc.commissionRate * 100).round();
          final txRef = driverWalletRef.collection('transactions').doc();
          if (calc.isCash) {
            tx.set(txRef, {
              'transactionId': txRef.id,
              'walletId': driverId,
              'type': 'commission',
              'amount': calc.commission,
              'description':
                  'Komisi platform $pct% antar GasMakan ($merchantName)',
              'relatedOrderId': orderId,
              'createdAt': nowIso,
            });
          } else {
            tx.set(txRef, {
              'transactionId': txRef.id,
              'walletId': driverId,
              'type': 'earning',
              'amount': calc.netEarnings,
              'description':
                  'Pendapatan bersih antar GasMakan ($merchantName)',
              'relatedOrderId': orderId,
              'createdAt': nowIso,
            });
          }
        }
      }
    });

    if (settled != null && driverId.isNotEmpty) {
      await NotificationService.addNotification(
        uid: driverId,
        title: settled!.isCash
            ? 'Pengantaran GasMakan Selesai'
            : 'Ongkir GasMakan Masuk!',
        body: settled!.isCash
            ? 'Pesanan dari $merchantName selesai diantar. Komisi Rp ${WalletService.formatRupiah(settled!.commission)} dipotong dari saldo GasPay.'
            : 'Pesanan dari $merchantName selesai diantar. Pendapatan bersih Rp ${WalletService.formatRupiah(settled!.netEarnings)} masuk ke saldo GasPay Anda.',
        type: 'earning',
        amount: settled!.netEarnings,
        relatedId: orderId,
      );
    }
    if (passengerId.isNotEmpty) {
      await NotificationService.addNotification(
        uid: passengerId,
        title: 'Pesanan Makanan Tiba!',
        body: 'Pesanan Anda dari $merchantName telah diantar driver. Selamat menikmati!',
        type: 'order',
        relatedId: orderId,
      );
    }
  }

  /// Perbarui status pesanan makanan oleh merchant (`accepted`, `preparing`, `going_to_merchant`, `picked_up`, `onTrip`, `completed`, `cancelled`).
  Future<void> updateOrderStatus(
    String orderId,
    String status, {
    String? cancelReason,
  }) async {
    final now = DateTime.now().toIso8601String();
    final orderRef = _orders.doc(orderId);
    if (status == 'completed') {
      await _db.runTransaction<void>((tx) async {
        final snap = await tx.get(orderRef);
        final data = snap.data() ?? {};
        final prevStatus = (data['status'] ?? '').toString();
        final merchantId = (data['merchantId'] ?? '').toString().trim();
        tx.set(
          orderRef,
          {
            'status': 'completed',
            'paymentStatus': 'paid',
            'completedAt': data['completedAt'] ?? now,
            'updatedAt': now,
          },
          SetOptions(merge: true),
        );
        if (prevStatus != 'completed' && merchantId.isNotEmpty) {
          tx.set(
            _merchants.doc(merchantId),
            {
              'totalOrders': FieldValue.increment(1),
              'updatedAt': now,
            },
            SetOptions(merge: true),
          );
        }
      });
      return;
    }

    if (status == 'cancelled') {
      // Jika pesanan dibayar GasPay dan belum direfund, kembalikan dana ke penumpang
      String passengerId = '';
      int refundAmount = 0;
      String merchantName = 'GasMakan';
      await _db.runTransaction<void>((tx) async {
        final snap = await tx.get(orderRef);
        final data = snap.data() ?? {};
        final alreadyRefunded = data['walletRefunded'] == true;
        final charged = data['walletCharged'] == true;
        final method = (data['paymentMethod'] ?? '').toString().toLowerCase();
        passengerId = (data['passengerId'] ?? '').toString().trim();
        merchantName = (data['merchantName'] ?? 'Merchant').toString();
        final fare = (data['fareAmount'] as num?)?.toInt() ?? 0;

        final shouldRefund =
            !alreadyRefunded &&
            charged &&
            method.contains('gaspay') &&
            passengerId.isNotEmpty &&
            fare > 0;

        DocumentReference<Map<String, dynamic>>? pWalletRef;
        int curBal = 0;
        if (shouldRefund) {
          pWalletRef = _db.collection('wallets').doc(passengerId);
          final wSnap = await tx.get(pWalletRef);
          curBal = (wSnap.data()?['balance'] as num?)?.toInt() ?? 0;
        }

        tx.set(
          orderRef,
          {
            'status': 'cancelled',
            'cancelReason':
                (cancelReason ?? 'Dibatalkan').trim().isNotEmpty
                    ? (cancelReason ?? 'Dibatalkan').trim()
                    : 'Dibatalkan',
            'cancelledAt': now,
            'updatedAt': now,
            if (shouldRefund) 'walletRefunded': true,
            if (shouldRefund) 'paymentStatus': 'refunded',
          },
          SetOptions(merge: true),
        );

        if (shouldRefund && pWalletRef != null) {
          refundAmount = fare;
          tx.set(
            pWalletRef,
            {
              'userId': passengerId,
              'balance': curBal + fare,
              'updatedAt': now,
            },
            SetOptions(merge: true),
          );
          final txRef = pWalletRef.collection('transactions').doc();
          tx.set(txRef, {
            'transactionId': txRef.id,
            'walletId': passengerId,
            'type': 'refund',
            'amount': fare,
            'description':
                'Pengembalian dana pembatalan GasMakan ($merchantName)',
            'relatedOrderId': orderId,
            'createdAt': now,
          });
        }
      });

      if (refundAmount > 0 && passengerId.isNotEmpty) {
        try {
          await NotificationService.addNotification(
            uid: passengerId,
            title: 'Dana GasMakan Dikembalikan',
            body:
                'Pesanan dari $merchantName dibatalkan. Saldo Rp ${WalletService.formatRupiah(refundAmount)} telah dikembalikan ke GasPay Anda.',
            type: 'topup',
            amount: refundAmount,
            relatedId: orderId,
          );
        } catch (_) {}
      }
      return;
    }

    await orderRef.update({
      'status': status,
      'updatedAt': now,
    });
  }

  /// Ubah bytes gambar yang dipilih dari galeri menjadi data URI base64 untuk disimpan di Firestore.
  static String bytesToDataUri(Uint8List bytes, String fileName) {
    final lower = fileName.toLowerCase();
    final mime = lower.endsWith('.png')
        ? 'image/png'
        : (lower.endsWith('.webp') ? 'image/webp' : 'image/jpeg');
    return 'data:$mime;base64,${base64Encode(bytes)}';
  }

  static String formatRupiah(int value) {
    final s = value.toString();
    final buf = StringBuffer();
    var count = 0;
    for (var i = s.length - 1; i >= 0; i--) {
      if (count > 0 && count % 3 == 0) buf.write('.');
      buf.write(s[i]);
      count++;
    }
    return 'Rp ${buf.toString().split('').reversed.join()}';
  }
}

/// Widget gambar serbaguna (mendukung `data:image;base64`, URL network, atau fallback).
class MerchantImageRenderer extends StatelessWidget {
  final String imageData;
  final Widget fallback;
  final BoxFit fit;

  /// Cache LRU terbatas (maks 48 gambar) agar `base64Decode` TIDAK dijalankan ulang
  /// setiap kali layar scroll / rebuild — hemat RAM dan CPU secara signifikan.
  static final LinkedHashMap<String, Uint8List> _decodedCache =
      LinkedHashMap<String, Uint8List>();
  static const int _maxCacheEntries = 48;

  static Uint8List? _decodeCached(String rawDataUri) {
    final cached = _decodedCache.remove(rawDataUri);
    if (cached != null) {
      _decodedCache[rawDataUri] = cached;
      return cached;
    }
    final commaIdx = rawDataUri.indexOf(',');
    if (commaIdx <= 0 || commaIdx >= rawDataUri.length - 1) return null;
    try {
      final bytes = base64Decode(rawDataUri.substring(commaIdx + 1));
      _decodedCache[rawDataUri] = bytes;
      while (_decodedCache.length > _maxCacheEntries) {
        _decodedCache.remove(_decodedCache.keys.first);
      }
      return bytes;
    } catch (_) {
      return null;
    }
  }

  const MerchantImageRenderer({
    super.key,
    required this.imageData,
    required this.fallback,
    this.fit = BoxFit.cover,
  });

  @override
  Widget build(BuildContext context) {
    final trimmed = imageData.trim();
    if (trimmed.isEmpty) return fallback;

    if (trimmed.startsWith('data:image')) {
      final bytes = _decodeCached(trimmed);
      if (bytes != null) {
        return Image.memory(
          bytes,
          fit: fit,
          width: double.infinity,
          height: double.infinity,
          gaplessPlayback: true,
          cacheWidth: 480,
          errorBuilder: (_, _, _) => fallback,
        );
      }
      return fallback;
    }

    if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
      return Image.network(
        trimmed,
        fit: fit,
        width: double.infinity,
        height: double.infinity,
        cacheWidth: 480,
        errorBuilder: (_, _, _) => fallback,
      );
    }

    return fallback;
  }
}

/// Banner toko makanan yang tampil baik di sisi Mahasiswa maupun Preview di Merchant.
class MerchantBannerView extends StatelessWidget {
  final MerchantModel merchant;
  final double height;
  final BorderRadius? borderRadius;
  final bool showStoreTextOverlay;

  const MerchantBannerView({
    super.key,
    required this.merchant,
    this.height = 148,
    this.borderRadius,
    this.showStoreTextOverlay = true,
  });

  @override
  Widget build(BuildContext context) {
    final style = merchantBannerThemeFor(merchant.bannerTheme);
    final hasCustomImage = merchant.bannerData.trim().isNotEmpty;

    final Widget themedBackground = Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: style.gradient,
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      child: Stack(
        children: [
          Positioned(
            right: -14,
            bottom: -18,
            child: Icon(
              style.watermarkIcon,
              size: 120,
              color: style.textColor.withValues(alpha: 0.12),
            ),
          ),
          if (showStoreTextOverlay)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: style.badgeBg,
                      borderRadius: BorderRadius.circular(99),
                    ),
                    child: Text(
                      merchant.category.toUpperCase(),
                      style: TextStyle(
                        color: style.badgeText,
                        fontSize: 9.5,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.6,
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    merchant.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: style.textColor,
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  if (merchant.bannerHeadline.trim().isNotEmpty) ...[
                    const SizedBox(height: 3),
                    Text(
                      merchant.bannerHeadline,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: style.textColor.withValues(alpha: 0.88),
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ],
              ),
            ),
        ],
      ),
    );

    return ClipRRect(
      borderRadius: borderRadius ?? BorderRadius.zero,
      child: SizedBox(
        height: height,
        width: double.infinity,
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (hasCustomImage)
              MerchantImageRenderer(
                imageData: merchant.bannerData,
                fallback: themedBackground,
              )
            else
              themedBackground,
            if (hasCustomImage &&
                showStoreTextOverlay &&
                merchant.bannerHeadline.trim().isNotEmpty)
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: Container(
                  padding: const EdgeInsets.fromLTRB(14, 22, 14, 10),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Colors.transparent,
                        Colors.black.withValues(alpha: 0.72),
                      ],
                    ),
                  ),
                  child: Text(
                    merchant.bannerHeadline,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ),
            Positioned(
              top: 10,
              right: 10,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                decoration: BoxDecoration(
                  color: merchant.isOpen
                      ? const Color(0xFF16A34A)
                      : Colors.black87,
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Text(
                  merchant.isOpen ? 'BUKA' : 'TUTUP',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.5,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
