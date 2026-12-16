import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

/// Model notifikasi nyata yang disimpan di Firestore `users/{uid}/notifications/{id}`.
class AppNotificationRecord {
  final String id;
  final String title;
  final String body;
  /// 'withdrawal' | 'topup' | 'earning' | 'order' | 'payment' | 'system'
  final String type;
  final int? amount;
  final String? relatedId;
  final bool isRead;
  final DateTime createdAt;

  const AppNotificationRecord({
    required this.id,
    required this.title,
    required this.body,
    required this.type,
    this.amount,
    this.relatedId,
    this.isRead = false,
    required this.createdAt,
  });

  factory AppNotificationRecord.fromMap(Map<String, dynamic> data, String docId) {
    DateTime parseDate(dynamic raw) {
      if (raw is Timestamp) return raw.toDate();
      if (raw is DateTime) return raw;
      return DateTime.tryParse(raw?.toString() ?? '') ?? DateTime.now();
    }

    return AppNotificationRecord(
      id: docId,
      title: (data['title'] ?? 'Notifikasi').toString(),
      body: (data['body'] ?? data['desc'] ?? data['message'] ?? '').toString(),
      type: (data['type'] ?? 'system').toString(),
      amount: (data['amount'] as num?)?.toInt(),
      relatedId: data['relatedId']?.toString(),
      isRead: data['isRead'] == true,
      createdAt: parseDate(data['createdAt']),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'title': title,
      'body': body,
      'type': type,
      if (amount != null) 'amount': amount,
      if (relatedId != null) 'relatedId': relatedId,
      'isRead': isRead,
      'createdAt': createdAt.toIso8601String(),
    };
  }

  IconData get icon {
    switch (type) {
      case 'withdrawal':
        return Icons.account_balance_wallet_rounded;
      case 'topup':
        return Icons.add_card_rounded;
      case 'earning':
        return Icons.payments_rounded;
      case 'order':
        return Icons.two_wheeler_rounded;
      case 'payment':
        return Icons.receipt_long_rounded;
      default:
        return Icons.notifications_active_rounded;
    }
  }

  Color get color {
    switch (type) {
      case 'withdrawal':
        return const Color(0xFF65A30D);
      case 'topup':
        return const Color(0xFF10B981);
      case 'earning':
        return const Color(0xFF84CC16);
      case 'order':
        return const Color(0xFF3B82F6);
      case 'payment':
        return const Color(0xFFF59E0B);
      default:
        return const Color(0xFF8B5CF6);
    }
  }
}

/// Service notifikasi real-time berbasis Cloud Firestore (`users/{uid}/notifications`).
class NotificationService {
  static final FirebaseFirestore _db = FirebaseFirestore.instance;

  static CollectionReference<Map<String, dynamic>> _col(String uid) =>
      _db.collection('users').doc(uid).collection('notifications');

  /// Stream daftar notifikasi user secara real-time (terbaru di atas).
  static Stream<List<AppNotificationRecord>> streamNotifications(
    String uid, {
    int limit = 100,
  }) {
    return _col(uid).limit(limit).snapshots().map((snap) {
      final items = snap.docs
          .map((d) => AppNotificationRecord.fromMap(d.data(), d.id))
          .toList();
      items.sort((a, b) => b.createdAt.compareTo(a.createdAt));
      return items;
    });
  }

  /// Stream jumlah notifikasi belum dibaca untuk badge lonceng.
  static Stream<int> streamUnreadCount(String uid) {
    return streamNotifications(uid).map(
      (list) => list.where((n) => !n.isRead).length,
    );
  }

  /// Simpan notifikasi baru ke Firestore (aman, tidak melempar error agar tidak mengganggu alur utama).
  static Future<void> addNotification({
    required String uid,
    required String title,
    required String body,
    required String type,
    int? amount,
    String? relatedId,
  }) async {
    if (uid.trim().isEmpty) return;
    try {
      final now = DateTime.now();
      final record = AppNotificationRecord(
        id: '',
        title: title,
        body: body,
        type: type,
        amount: amount,
        relatedId: relatedId,
        isRead: false,
        createdAt: now,
      );
      await _col(uid).add(record.toMap());
    } catch (_) {}
  }

  static Future<void> markAsRead(String uid, String notifId) async {
    try {
      await _col(uid).doc(notifId).set({'isRead': true}, SetOptions(merge: true));
    } catch (_) {}
  }

  static Future<void> markAllAsRead(String uid) async {
    try {
      final snap = await _col(uid).get();
      final batch = _db.batch();
      int count = 0;
      for (final doc in snap.docs) {
        if (doc.data()['isRead'] != true) {
          batch.set(doc.reference, {'isRead': true}, SetOptions(merge: true));
          count++;
        }
      }
      if (count > 0) await batch.commit();
    } catch (_) {}
  }

  static Future<void> deleteNotification(String uid, String notifId) async {
    try {
      await _col(uid).doc(notifId).delete();
    } catch (_) {}
  }

  static Future<void> deleteReadNotifications(String uid) async {
    try {
      final snap = await _col(uid).get();
      final batch = _db.batch();
      int count = 0;
      for (final doc in snap.docs) {
        if (doc.data()['isRead'] == true) {
          batch.delete(doc.reference);
          count++;
        }
      }
      if (count > 0) await batch.commit();
    } catch (_) {}
  }

  static Future<void> deleteAllNotifications(String uid) async {
    try {
      final snap = await _col(uid).get();
      if (snap.docs.isEmpty) return;
      final batch = _db.batch();
      for (final doc in snap.docs) {
        batch.delete(doc.reference);
      }
      await batch.commit();
    } catch (_) {}
  }
}

