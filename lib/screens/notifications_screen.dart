import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import '../services/notification_service.dart';

const Color kPrimary = Color(0xFFC0F637);
const Color kPrimaryDeep = Color(0xFF65A30D);

/// Halaman Notifikasi Nyata — membaca langsung dari Cloud Firestore `users/{uid}/notifications`.
/// Tidak lagi menggunakan data dummy.
class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({super.key});

  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  String _selectedMonth = 'Semua Bulan';
  Stream<List<AppNotificationRecord>>? _notificationsStream;

  @override
  void initState() {
    super.initState();
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid != null) {
      _notificationsStream =
          NotificationService.streamNotifications(uid).asBroadcastStream();
    }
  }

  String _getMonthName(int monthIndex) {
    const months = [
      '',
      'Januari',
      'Februari',
      'Maret',
      'April',
      'Mei',
      'Juni',
      'Juli',
      'Agustus',
      'September',
      'Oktober',
      'November',
      'Desember',
    ];
    if (monthIndex < 1 || monthIndex > 12) return '';
    return months[monthIndex];
  }

  List<String> get _availableMonths {
    final result = <String>['Semua Bulan'];
    final now = DateTime.now();
    for (int i = 0; i < 4; i++) {
      int month = now.month - i;
      if (month <= 0) month += 12;
      result.add(_getMonthName(month));
    }
    return result;
  }

  String _formatDateTime(DateTime dt) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final itemDay = DateTime(dt.year, dt.month, dt.day);
    final hh = dt.hour.toString().padLeft(2, '0');
    final mm = dt.minute.toString().padLeft(2, '0');
    if (itemDay == today) return 'Hari ini, $hh:$mm';
    if (itemDay == today.subtract(const Duration(days: 1))) {
      return 'Kemarin, $hh:$mm';
    }
    return '${dt.day} ${_getMonthName(dt.month).substring(0, 3)} ${dt.year}, $hh:$mm';
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bgColor = isDark ? const Color(0xFF1D2210) : Colors.white;
    final textColor = isDark ? const Color(0xFFF1F5F9) : const Color(0xFF0F172A);
    final textMutedColor =
        isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B);
    final borderColor =
        isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0);
    final uid = FirebaseAuth.instance.currentUser?.uid;

    return Scaffold(
      backgroundColor: bgColor,
      appBar: AppBar(
        backgroundColor: bgColor,
        elevation: 0,
        leading: IconButton(
          icon: Icon(Icons.arrow_back, color: textColor),
          onPressed: () => Navigator.pop(context),
        ),
        title: Text(
          'Notifikasi',
          style: TextStyle(
            color: textColor,
            fontSize: 18,
            fontWeight: FontWeight.bold,
          ),
        ),
        centerTitle: true,
        actions: [
          if (uid != null)
            PopupMenuButton<String>(
              icon: Icon(Icons.more_vert, color: textColor),
              onSelected: (value) async {
                if (value == 'mark_all') {
                  await NotificationService.markAllAsRead(uid);
                } else if (value == 'delete_read') {
                  await NotificationService.deleteReadNotifications(uid);
                } else if (value == 'delete_all') {
                  await NotificationService.deleteAllNotifications(uid);
                }
              },
              itemBuilder: (context) => const [
                PopupMenuItem(
                  value: 'mark_all',
                  child: Text('Tandai semua dibaca'),
                ),
                PopupMenuItem(
                  value: 'delete_read',
                  child: Text('Hapus yang sudah dibaca'),
                ),
                PopupMenuItem(
                  value: 'delete_all',
                  child: Text('Hapus semua'),
                ),
              ],
            ),
        ],
      ),
      body: Column(
        children: [
          // Month Filter Row
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 8, 16, 14),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  children: [
                    Icon(
                      Icons.calendar_month_outlined,
                      size: 16,
                      color: isDark ? kPrimary : kPrimaryDeep,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      _selectedMonth,
                      style: TextStyle(
                        color: textColor,
                        fontWeight: FontWeight.bold,
                        fontSize: 14,
                      ),
                    ),
                  ],
                ),
                PopupMenuButton<String>(
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    decoration: BoxDecoration(
                      color: kPrimary.withValues(alpha: isDark ? 0.16 : 0.28),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Row(
                      children: [
                        Text(
                          'Pilih Bulan',
                          style: TextStyle(
                            color: isDark ? kPrimary : const Color(0xFF0F172A),
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(width: 4),
                        Icon(
                          Icons.keyboard_arrow_down,
                          size: 16,
                          color: isDark ? kPrimary : const Color(0xFF0F172A),
                        ),
                      ],
                    ),
                  ),
                  onSelected: (value) {
                    setState(() => _selectedMonth = value);
                  },
                  itemBuilder: (context) => _availableMonths
                      .map((m) => PopupMenuItem(value: m, child: Text(m)))
                      .toList(),
                ),
              ],
            ),
          ),
          Divider(color: borderColor, height: 1),
          Expanded(
            child: uid == null
                ? Center(
                    child: Text(
                      'Silakan login untuk melihat notifikasi Anda.',
                      style: TextStyle(color: textMutedColor),
                    ),
                  )
                : StreamBuilder<List<AppNotificationRecord>>(
                    stream: _notificationsStream ?? const Stream.empty(),
                    builder: (context, snapshot) {
                      if (snapshot.connectionState == ConnectionState.waiting &&
                          !snapshot.hasData) {
                        return const Center(
                          child: CircularProgressIndicator(color: kPrimary),
                        );
                      }

                      final allItems = snapshot.data ?? [];
                      final filtered = _selectedMonth == 'Semua Bulan'
                          ? allItems
                          : allItems
                              .where(
                                (n) =>
                                    _getMonthName(n.createdAt.month) ==
                                    _selectedMonth,
                              )
                              .toList();

                      if (filtered.isEmpty) {
                        return Center(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 32),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(
                                  Icons.notifications_none_rounded,
                                  size: 64,
                                  color: textMutedColor.withValues(alpha: 0.5),
                                ),
                                const SizedBox(height: 16),
                                Text(
                                  _selectedMonth == 'Semua Bulan'
                                      ? 'Belum ada notifikasi'
                                      : 'Tidak ada notifikasi di $_selectedMonth',
                                  style: TextStyle(
                                    color: textColor,
                                    fontSize: 15,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  'Riwayat notifikasi seperti penarikan dana, top-up GasPay, dan penyelesaian perjalanan akan muncul otomatis di sini.',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    color: textMutedColor,
                                    fontSize: 12.5,
                                    height: 1.4,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      }

                      return ListView.separated(
                        physics: const BouncingScrollPhysics(),
                        itemCount: filtered.length,
                        separatorBuilder: (_, _) =>
                            Divider(color: borderColor, height: 1),
                        itemBuilder: (context, index) {
                          final item = filtered[index];
                          return Dismissible(
                            key: Key(item.id),
                            direction: DismissDirection.endToStart,
                            background: Container(
                              alignment: Alignment.centerRight,
                              padding: const EdgeInsets.only(right: 20),
                              color: Colors.red,
                              child: const Icon(
                                Icons.delete_outline,
                                color: Colors.white,
                              ),
                            ),
                            onDismissed: (_) =>
                                NotificationService.deleteNotification(
                              uid,
                              item.id,
                            ),
                            child: _buildNotificationItem(
                              uid: uid,
                              item: item,
                              isDark: isDark,
                              textColor: textColor,
                              textMutedColor: textMutedColor,
                            ),
                          );
                        },
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildNotificationItem({
    required String uid,
    required AppNotificationRecord item,
    required bool isDark,
    required Color textColor,
    required Color textMutedColor,
  }) {
    return InkWell(
      onTap: () {
        if (!item.isRead) {
          NotificationService.markAsRead(uid, item.id);
        }
      },
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
        decoration: BoxDecoration(
          color: item.isRead
              ? Colors.transparent
              : kPrimary.withValues(alpha: isDark ? 0.08 : 0.10),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Stack(
              children: [
                Container(
                  width: 46,
                  height: 46,
                  decoration: BoxDecoration(
                    color: item.color.withValues(alpha: 0.14),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(item.icon, color: item.color, size: 22),
                ),
                if (!item.isRead)
                  Positioned(
                    right: 0,
                    top: 0,
                    child: Container(
                      width: 11,
                      height: 11,
                      decoration: BoxDecoration(
                        color: kPrimary,
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: isDark ? const Color(0xFF1D2210) : Colors.white,
                          width: 2,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Text(
                          item.title,
                          style: TextStyle(
                            color: textColor,
                            fontSize: 14,
                            fontWeight:
                                item.isRead ? FontWeight.w600 : FontWeight.bold,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        _formatDateTime(item.createdAt),
                        style: TextStyle(color: textMutedColor, fontSize: 10.5),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Text(
                          item.body,
                          style: TextStyle(
                            color: item.isRead
                                ? textMutedColor
                                : textColor.withValues(alpha: 0.85),
                            fontSize: 12.5,
                            height: 1.4,
                          ),
                        ),
                      ),
                      IconButton(
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(
                          minWidth: 28,
                          minHeight: 28,
                        ),
                        icon: Icon(
                          Icons.close,
                          size: 15,
                          color: textMutedColor,
                        ),
                        onPressed: () => NotificationService.deleteNotification(
                          uid,
                          item.id,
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
    );
  }
}
