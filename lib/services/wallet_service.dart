import 'dart:math' as math;
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'notification_service.dart';

/// Exception khusus ketika saldo GasPay tidak mencukupi untuk pembayaran order.
class InsufficientBalanceException implements Exception {
  final int currentBalance;
  final int requiredAmount;

  const InsufficientBalanceException({
    required this.currentBalance,
    required this.requiredAmount,
  });

  @override
  String toString() =>
      'Saldo GasPay tidak mencukupi (tersedia Rp ${WalletService.formatRupiah(currentBalance)}, butuh Rp ${WalletService.formatRupiah(requiredAmount)}).';
}

/// Rincian penyelesaian keuangan perjalanan untuk driver & penumpang.
class DriverSettlement {
  final int fareAmount;
  final double commissionRate;
  final int commission;
  final int netEarnings;
  final bool isCash;
  final bool isGasPay;

  const DriverSettlement({
    required this.fareAmount,
    required this.commissionRate,
    required this.commission,
    required this.netEarnings,
    required this.isCash,
    required this.isGasPay,
  });

  /// Perubahan saldo dompet driver:
  /// - Non-tunai (GasPay/QRIS): +netEarnings
  /// - Tunai/Cash: -commission (karena 100% tunai diterima langsung oleh driver)
  int get driverWalletDelta => isCash ? -commission : netEarnings;
}

/// Service untuk mengelola saldo dompet GasPay dan mutasi transaksi di Cloud Firestore.
/// Semua operasi penambahan (+) dan pengurangan (-) dana dieksekusi langsung ke database:
/// - `wallets/{uid}`
/// - `wallets/{uid}/transactions/{txId}`
class WalletService {
  final FirebaseFirestore _db = FirebaseFirestore.instance;
  final FirebaseAuth _auth = FirebaseAuth.instance;

  String? get currentUid => _auth.currentUser?.uid;

  /// Stream dokumen dompet user secara real-time
  Stream<DocumentSnapshot<Map<String, dynamic>>> streamWallet(String uid) {
    return _db.collection('wallets').doc(uid).snapshots();
  }

  /// Stream riwayat transaksi dompet user secara real-time (terbaru di atas)
  Stream<QuerySnapshot<Map<String, dynamic>>> streamTransactions(String uid, {int limit = 30}) {
    return _db
        .collection('wallets')
        .doc(uid)
        .collection('transactions')
        .orderBy('createdAt', descending: true)
        .limit(limit)
        .snapshots();
  }

  /// Top Up Saldo (+) ke Firestore secara atomik
  Future<int> topUp({
    required String uid,
    required int amount,
    required String method,
  }) async {
    if (amount <= 0) {
      throw Exception('Nominal top up harus lebih dari Rp 0.');
    }

    final now = DateTime.now().toIso8601String();
    final walletRef = _db.collection('wallets').doc(uid);
    final txRef = walletRef.collection('transactions').doc();

    int newBalance;
    try {
      newBalance = await _db.runTransaction<int>((transaction) async {
        final snap = await transaction.get(walletRef);
        final int currentBalance = (snap.data()?['balance'] as num?)?.toInt() ?? 0;
        final int updated = currentBalance + amount;

        transaction.set(
          walletRef,
          {
            'userId': uid,
            'balance': updated,
            'updatedAt': now,
          },
          SetOptions(merge: true),
        );

        transaction.set(txRef, {
          'transactionId': txRef.id,
          'walletId': uid,
          'type': 'topup',
          'amount': amount,
          'description': 'Top Up Saldo via $method',
          'relatedOrderId': null,
          'createdAt': now,
        });

        return updated;
      });
    } catch (_) {
      // Fallback atomik bila transaksi web mengalami contention
      await walletRef.set({
        'userId': uid,
        'balance': FieldValue.increment(amount),
        'updatedAt': now,
      }, SetOptions(merge: true));
      await txRef.set({
        'transactionId': txRef.id,
        'walletId': uid,
        'type': 'topup',
        'amount': amount,
        'description': 'Top Up Saldo via $method',
        'relatedOrderId': null,
        'createdAt': now,
      });
      final latestSnap = await walletRef.get();
      newBalance = (latestSnap.data()?['balance'] as num?)?.toInt() ?? amount;
    }

    try {
      await NotificationService.addNotification(
        uid: uid,
        title: 'Top Up Saldo Berhasil',
        body:
            'Top Up sebesar Rp ${formatRupiah(amount)} via $method berhasil ditambahkan. Saldo GasPay Anda sekarang Rp ${formatRupiah(newBalance)}.',
        type: 'topup',
        amount: amount,
        relatedId: txRef.id,
      );
    } catch (_) {}

    return newBalance;
  }

  /// Tarik Saldo / Withdraw (-) dari Firestore secara atomik (validasi anti minus)
  Future<int> withdraw({
    required String uid,
    required int amount,
    required String method,
    required String accountNumber,
  }) async {
    if (amount <= 0) {
      throw Exception('Nominal penarikan harus lebih dari Rp 0.');
    }

    final now = DateTime.now().toIso8601String();
    final walletRef = _db.collection('wallets').doc(uid);
    final txRef = walletRef.collection('transactions').doc();

    final newBalance = await _db.runTransaction<int>((transaction) async {
      final snap = await transaction.get(walletRef);
      final int currentBalance = (snap.data()?['balance'] as num?)?.toInt() ?? 0;

      if (amount > currentBalance) {
        throw Exception('Saldo tidak mencukupi (tersedia Rp ${formatRupiah(currentBalance)}).');
      }

      final int newBalance = currentBalance - amount;

      transaction.set(
        walletRef,
        {
          'userId': uid,
          'balance': newBalance,
          'updatedAt': now,
        },
        SetOptions(merge: true),
      );

      transaction.set(txRef, {
        'transactionId': txRef.id,
        'walletId': uid,
        'type': 'withdrawal',
        'amount': amount,
        'description': 'Tarik Saldo ke $method ($accountNumber)',
        'relatedOrderId': null,
        'createdAt': now,
      });

      return newBalance;
    });

    await NotificationService.addNotification(
      uid: uid,
      title: 'Penarikan Dana Berhasil',
      body:
          'Penarikan saldo sebesar Rp ${formatRupiah(amount)} ke $method ($accountNumber) telah berhasil diproses. Sisa saldo GasPay Anda Rp ${formatRupiah(newBalance)}.',
      type: 'withdrawal',
      amount: amount,
      relatedId: txRef.id,
    );

    return newBalance;
  }

  /// Pembayaran pesanan menggunakan saldo GasPay (-) secara atomik di Firestore.
  /// Melempar [InsufficientBalanceException] jika saldo kurang.
  Future<int> payOrder({
    required String uid,
    required int amount,
    required String description,
    String? relatedOrderId,
  }) async {
    if (amount <= 0) {
      final snap = await _db.collection('wallets').doc(uid).get();
      return (snap.data()?['balance'] as num?)?.toInt() ?? 0;
    }

    final now = DateTime.now().toIso8601String();
    final walletRef = _db.collection('wallets').doc(uid);
    final txRef = walletRef.collection('transactions').doc();

    final newBalance = await _db.runTransaction<int>((transaction) async {
      final snap = await transaction.get(walletRef);
      final int currentBalance = (snap.data()?['balance'] as num?)?.toInt() ?? 0;

      if (currentBalance < amount) {
        throw InsufficientBalanceException(
          currentBalance: currentBalance,
          requiredAmount: amount,
        );
      }

      final int updated = currentBalance - amount;
      transaction.set(
        walletRef,
        {
          'userId': uid,
          'balance': updated,
          'updatedAt': now,
        },
        SetOptions(merge: true),
      );
      transaction.set(txRef, {
        'transactionId': txRef.id,
        'walletId': uid,
        'type': 'payment',
        'amount': amount,
        'description': description,
        'relatedOrderId': relatedOrderId,
        'createdAt': now,
      });

      return updated;
    });

    await NotificationService.addNotification(
      uid: uid,
      title: 'Pembayaran GasPay Berhasil',
      body:
          '$description sebesar Rp ${formatRupiah(amount)} terpotong dari GasPay. Sisa saldo: Rp ${formatRupiah(newBalance)}.',
      type: 'payment',
      amount: amount,
      relatedId: relatedOrderId ?? txRef.id,
    );

    return newBalance;
  }

  /// Pengembalian dana (refund) ke saldo GasPay (+) jika pesanan dibatalkan.
  Future<int> refundOrder({
    required String uid,
    required int amount,
    required String description,
    String? relatedOrderId,
  }) async {
    if (amount <= 0) {
      final snap = await _db.collection('wallets').doc(uid).get();
      return (snap.data()?['balance'] as num?)?.toInt() ?? 0;
    }

    final now = DateTime.now().toIso8601String();
    final walletRef = _db.collection('wallets').doc(uid);
    final txRef = walletRef.collection('transactions').doc();

    final newBalance = await _db.runTransaction<int>((transaction) async {
      final snap = await transaction.get(walletRef);
      final int currentBalance = (snap.data()?['balance'] as num?)?.toInt() ?? 0;
      final int updated = currentBalance + amount;

      transaction.set(
        walletRef,
        {
          'userId': uid,
          'balance': updated,
          'updatedAt': now,
        },
        SetOptions(merge: true),
      );
      transaction.set(txRef, {
        'transactionId': txRef.id,
        'walletId': uid,
        'type': 'refund',
        'amount': amount,
        'description': description,
        'relatedOrderId': relatedOrderId,
        'createdAt': now,
      });

      return updated;
    });

    await NotificationService.addNotification(
      uid: uid,
      title: 'Dana GasPay Dikembalikan',
      body:
          '$description sebesar Rp ${formatRupiah(amount)} telah dikembalikan ke saldo GasPay. Saldo sekarang: Rp ${formatRupiah(newBalance)}.',
      type: 'topup',
      amount: amount,
      relatedId: relatedOrderId ?? txRef.id,
    );

    return newBalance;
  }

  /// Kalkulasi bagi hasil komisi platform & pendapatan bersih driver secara konsisten.
  /// - Driver Umum (`driver_umum`): komisi 15% → pendapatan bersih 85%
  /// - Driver Mahasiswa (`driver_kampus`): komisi 10% → pendapatan bersih 90%
  static DriverSettlement calculateDriverSettlement({
    required int fareAmount,
    required String driverRole,
    required String paymentMethod,
  }) {
    final safeFare = math.max(0, fareAmount);
    final lower = paymentMethod.trim().toLowerCase();
    final isCash = lower == 'tunai' ||
        lower == 'cash' ||
        lower.contains('tunai') ||
        lower.contains('cod');
    final isGasPay = lower == 'gaspay' ||
        lower == 'wallet' ||
        lower.contains('gaspay');
    final double rate = driverRole == 'driver_umum' ? 0.15 : 0.10;
    final int commission = (safeFare * rate).round();
    final int netEarnings = math.max(0, safeFare - commission);

    return DriverSettlement(
      fareAmount: safeFare,
      commissionRate: rate,
      commission: commission,
      netEarnings: netEarnings,
      isCash: isCash,
      isGasPay: isGasPay,
    );
  }

  /// Kunci tanggal lokal (`YYYY-MM-DD`) untuk mereset penghasilan harian otomatis.
  static String todayDateKey([DateTime? now]) {
    final d = now ?? DateTime.now();
    final m = d.month.toString().padLeft(2, '0');
    final day = d.day.toString().padLeft(2, '0');
    return '${d.year}-$m-$day';
  }

  /// Format angka ke Rupiah tanpa awalan "Rp" (contoh: 250000 -> "250.000", -2775 -> "-2.775")
  static String formatRupiah(int value) {
    final bool isNegative = value < 0;
    final String str = value.abs().toString();
    final StringBuffer result = StringBuffer();
    int count = 0;
    for (int i = str.length - 1; i >= 0; i--) {
      if (count > 0 && count % 3 == 0) result.write('.');
      result.write(str[i]);
      count++;
    }
    final formatted = result.toString().split('').reversed.join();
    return isNegative ? '-$formatted' : formatted;
  }
}
