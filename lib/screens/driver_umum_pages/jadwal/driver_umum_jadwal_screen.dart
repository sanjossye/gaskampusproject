import 'dart:async';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import '../../../services/driver_shift_service.dart';

const Color kPrimary = Color(0xFFC0F637);
const Color kPrimaryDeep = Color(0xFF65A30D);
const Color kBackgroundLight = Color(0xFFF7F8F5);
const Color kBackgroundDark = Color(0xFF1D2210);

/// Halaman Shift & Jadwal Operasional Driver Umum — 100% dinamis & tersimpan di Firestore.
/// - Kalender mengikuti tanggal & bulan hari ini (dengan navigasi bulan).
/// - Status shift (Selesai / Aktif Narik / Mendatang) otomatis mengikuti jam sekarang.
/// - Jam online mingguan & target jam kerja tersimpan di `users/{uid}/driver_schedule/config`.
class DriverUmumJadwalScreen extends StatefulWidget {
  final VoidCallback onBack;

  const DriverUmumJadwalScreen({super.key, required this.onBack});

  @override
  State<DriverUmumJadwalScreen> createState() => _DriverUmumJadwalScreenState();
}

class _DriverUmumJadwalScreenState extends State<DriverUmumJadwalScreen> {
  late DateTime _selectedDate;
  late int _viewMonth;
  late int _viewYear;
  bool _isCalendarExpanded = false;
  Timer? _clockTimer;
  Stream<DriverScheduleState>? _shiftStream;

  static const List<String> _monthNames = [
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

  static const List<String> _dayHeaders = [
    'Min',
    'Sen',
    'Sel',
    'Rab',
    'Kam',
    'Jum',
    'Sab',
  ];

  static const List<String> _shortWeekdays = [
    '',
    'Sen',
    'Sel',
    'Rab',
    'Kam',
    'Jum',
    'Sab',
    'Min',
  ];

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _selectedDate = DateTime(now.year, now.month, now.day);
    _viewMonth = now.month;
    _viewYear = now.year;

    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid != null) {
      DriverShiftService.ensureInitialized(uid);
      _shiftStream = DriverShiftService.streamSchedule(uid).asBroadcastStream();
    }

    // Refresh otomatis setiap 30 detik agar status shift & jam online live mengikuti jam sekarang
    _clockTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _clockTimer?.cancel();
    super.dispose();
  }

  int _getFirstDayOfMonth(int year, int month) =>
      DateTime(year, month, 1).weekday % 7;

  int _getDaysInMonth(int year, int month) => DateTime(year, month + 1, 0).day;

  bool _isSameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  void _changeMonth(int delta) {
    final next = DateTime(_viewYear, _viewMonth + delta, 1);
    setState(() {
      _viewYear = next.year;
      _viewMonth = next.month;
    });
  }

  void _jumpToToday() {
    final now = DateTime.now();
    setState(() {
      _selectedDate = DateTime(now.year, now.month, now.day);
      _viewYear = now.year;
      _viewMonth = now.month;
    });
  }

  Future<void> _showTargetHoursModal(
    BuildContext context,
    String uid,
    int currentTarget,
    bool isDark,
  ) async {
    int selectedTarget = currentTarget.clamp(10, 80);
    final bgCard = isDark ? const Color(0xFF1E293B) : Colors.white;
    final textColor = isDark ? Colors.white : const Color(0xFF0F172A);

    await showModalBottomSheet(
      context: context,
      backgroundColor: bgCard,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (sheetCtx, setSheet) {
            return SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(24, 20, 24, 24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Atur Target Jam Kerja Mingguan',
                      style: TextStyle(
                        color: textColor,
                        fontSize: 17,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Target tersimpan di Firestore dan otomatis mereset progres setiap hari Senin.',
                      style: TextStyle(
                        color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
                        fontSize: 12,
                      ),
                    ),
                    const SizedBox(height: 20),
                    Center(
                      child: Text(
                        '$selectedTarget Jam / Minggu',
                        style: TextStyle(
                          color: isDark ? kPrimary : kPrimaryDeep,
                          fontSize: 28,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                    Slider(
                      value: selectedTarget.toDouble(),
                      min: 10,
                      max: 80,
                      divisions: 14,
                      activeColor: kPrimary,
                      label: '$selectedTarget Jam',
                      onChanged: (v) => setSheet(() => selectedTarget = v.round()),
                    ),
                    const SizedBox(height: 16),
                    SizedBox(
                      width: double.infinity,
                      height: 48,
                      child: ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: kPrimary,
                          foregroundColor: const Color(0xFF0F172A),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        onPressed: () async {
                          final messenger = ScaffoldMessenger.of(context);
                          Navigator.pop(ctx);
                          try {
                            await DriverShiftService.setWeeklyTargetHours(
                              uid,
                              selectedTarget,
                            );
                            messenger.showSnackBar(
                              SnackBar(
                                content: Text(
                                  'Target mingguan diperbarui menjadi $selectedTarget jam.',
                                ),
                                backgroundColor: kPrimaryDeep,
                              ),
                            );
                          } catch (e) {
                            messenger.showSnackBar(
                              SnackBar(
                                content: Text('Gagal menyimpan target: $e'),
                                backgroundColor: Colors.red,
                              ),
                            );
                          }
                        },
                        child: const Text(
                          'Simpan Target',
                          style: TextStyle(fontWeight: FontWeight.bold),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  Future<void> _showAddShiftModal(
    BuildContext context,
    String uid,
    List<DriverShiftSlot> currentShifts,
    bool isDark,
  ) async {
    final titleCtrl = TextEditingController();
    final zoneCtrl = TextEditingController(text: 'Area Kampus USU Medan');
    TimeOfDay startTime = const TimeOfDay(hour: 8, minute: 0);
    TimeOfDay endTime = const TimeOfDay(hour: 12, minute: 0);

    final bgCard = isDark ? const Color(0xFF1E293B) : Colors.white;
    final textColor = isDark ? Colors.white : const Color(0xFF0F172A);

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: bgCard,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (sheetCtx, setSheet) {
            String fmt(TimeOfDay t) =>
                '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

            return Padding(
              padding: EdgeInsets.only(
                left: 24,
                right: 24,
                top: 20,
                bottom: MediaQuery.of(ctx).viewInsets.bottom + 24,
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Tambah Shift Operasional',
                      style: TextStyle(
                        color: textColor,
                        fontSize: 17,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 16),
                    TextField(
                      controller: titleCtrl,
                      decoration: InputDecoration(
                        labelText: 'Nama Shift*',
                        hintText: 'Misal: Shift Pagi Pintu 1 USU',
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: zoneCtrl,
                      decoration: InputDecoration(
                        labelText: 'Zona / Lokasi Target*',
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () async {
                              final picked = await showTimePicker(
                                context: sheetCtx,
                                initialTime: startTime,
                              );
                              if (picked != null) {
                                setSheet(() => startTime = picked);
                              }
                            },
                            icon: const Icon(Icons.play_arrow_rounded, size: 18),
                            label: Text('Mulai: ${fmt(startTime)}'),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () async {
                              final picked = await showTimePicker(
                                context: sheetCtx,
                                initialTime: endTime,
                              );
                              if (picked != null) {
                                setSheet(() => endTime = picked);
                              }
                            },
                            icon: const Icon(Icons.stop_rounded, size: 18),
                            label: Text('Selesai: ${fmt(endTime)}'),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 20),
                    SizedBox(
                      width: double.infinity,
                      height: 48,
                      child: ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: kPrimary,
                          foregroundColor: const Color(0xFF0F172A),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        onPressed: () async {
                          final title = titleCtrl.text.trim();
                          final zone = zoneCtrl.text.trim();
                          final startMins = startTime.hour * 60 + startTime.minute;
                          final endMins = endTime.hour * 60 + endTime.minute;
                          if (title.isEmpty || zone.isEmpty) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text('Nama shift dan zona wajib diisi.'),
                                backgroundColor: Colors.red,
                              ),
                            );
                            return;
                          }
                          if (endMins <= startMins) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text('Jam selesai harus setelah jam mulai.'),
                                backgroundColor: Colors.red,
                              ),
                            );
                            return;
                          }
                          final updated = List<DriverShiftSlot>.from(currentShifts)
                            ..add(
                              DriverShiftSlot(
                                id: 'shift_${DateTime.now().millisecondsSinceEpoch}',
                                title: title,
                                startHour: startTime.hour,
                                startMinute: startTime.minute,
                                endHour: endTime.hour,
                                endMinute: endTime.minute,
                                zone: zone,
                                isEnabled: true,
                              ),
                            )
                            ..sort(
                              (a, b) => a.startTotalMinutes.compareTo(b.startTotalMinutes),
                            );
                          Navigator.pop(ctx);
                          await DriverShiftService.saveShifts(uid, updated);
                        },
                        child: const Text(
                          'Simpan Shift ke Firestore',
                          style: TextStyle(fontWeight: FontWeight.bold),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bgColor = isDark ? kBackgroundDark : kBackgroundLight;
    final textColor = isDark ? const Color(0xFFF1F5F9) : const Color(0xFF0F172A);
    final textMutedColor =
        isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B);
    final cardBg = isDark ? const Color(0xFF1E293B) : Colors.white;
    final borderColor =
        isDark ? const Color(0xFF334110) : const Color(0xFFE2E8F0);
    final accentColor = isDark ? kPrimary : kPrimaryDeep;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final uid = FirebaseAuth.instance.currentUser?.uid;

    return Container(
      color: bgColor,
      child: SafeArea(
        child: StreamBuilder<DriverScheduleState>(
          stream: _shiftStream ?? Stream.value(DriverScheduleState.defaults(now)),
          builder: (context, snapshot) {
            final state = snapshot.data ?? DriverScheduleState.defaults(now);
            final onlineText = state.formattedOnlineDuration(now);
            final progress = state.progressRatio(now);
            final isTrackingLive = state.activeOnlineSince != null;
            final sortedShifts = List<DriverShiftSlot>.from(state.shifts)
              ..sort((a, b) => a.startTotalMinutes.compareTo(b.startTotalMinutes));

            return Column(
              children: [
                // Header
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  child: Row(
                    children: [
                      InkWell(
                        onTap: widget.onBack,
                        borderRadius: BorderRadius.circular(20),
                        child: Container(
                          width: 40,
                          height: 40,
                          alignment: Alignment.center,
                          child: Icon(Icons.arrow_back, color: textColor),
                        ),
                      ),
                      Expanded(
                        child: Text(
                          'Shift & Jadwal Operasional',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: textColor,
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      if (uid != null)
                        IconButton(
                          tooltip: 'Tambah Shift',
                          icon: Icon(Icons.add_circle_outline, color: accentColor),
                          onPressed: () =>
                              _showAddShiftModal(context, uid, sortedShifts, isDark),
                        )
                      else
                        const SizedBox(width: 40),
                    ],
                  ),
                ),

                // Content
                Expanded(
                  child: SingleChildScrollView(
                    physics: const BouncingScrollPhysics(),
                    padding: const EdgeInsets.only(bottom: 120),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Calendar Card (Dinamis mengikuti tanggal hari ini)
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 20,
                            vertical: 8,
                          ),
                          child: Container(
                            padding: const EdgeInsets.all(18),
                            decoration: BoxDecoration(
                              color: cardBg,
                              borderRadius: BorderRadius.circular(24),
                              border: Border.all(color: borderColor),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withValues(alpha: 0.04),
                                  blurRadius: 10,
                                  offset: const Offset(0, 4),
                                ),
                              ],
                            ),
                            child: Column(
                              children: [
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                  children: [
                                    Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          '${_monthNames[_viewMonth]} $_viewYear',
                                          style: TextStyle(
                                            color: textColor,
                                            fontSize: 18,
                                            fontWeight: FontWeight.bold,
                                          ),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          'Target: ${state.weeklyTargetHours} Jam Kerja / Minggu',
                                          style: TextStyle(
                                            color: textMutedColor,
                                            fontSize: 12,
                                          ),
                                        ),
                                      ],
                                    ),
                                    Row(
                                      children: [
                                        if (!_isSameDay(_selectedDate, today))
                                          TextButton(
                                            onPressed: _jumpToToday,
                                            style: TextButton.styleFrom(
                                              padding: const EdgeInsets.symmetric(
                                                horizontal: 8,
                                                vertical: 4,
                                              ),
                                              minimumSize: Size.zero,
                                            ),
                                            child: Text(
                                              'Hari Ini',
                                              style: TextStyle(
                                                color: accentColor,
                                                fontSize: 11,
                                                fontWeight: FontWeight.bold,
                                              ),
                                            ),
                                          ),
                                        IconButton(
                                          visualDensity: VisualDensity.compact,
                                          icon: Icon(
                                            Icons.chevron_left,
                                            color: textColor,
                                            size: 20,
                                          ),
                                          onPressed: () => _changeMonth(-1),
                                        ),
                                        IconButton(
                                          visualDensity: VisualDensity.compact,
                                          icon: Icon(
                                            Icons.chevron_right,
                                            color: textColor,
                                            size: 20,
                                          ),
                                          onPressed: () => _changeMonth(1),
                                        ),
                                        IconButton(
                                          visualDensity: VisualDensity.compact,
                                          icon: Icon(
                                            _isCalendarExpanded
                                                ? Icons.calendar_view_week
                                                : Icons.calendar_month,
                                            color: accentColor,
                                          ),
                                          onPressed: () {
                                            setState(() {
                                              _isCalendarExpanded =
                                                  !_isCalendarExpanded;
                                            });
                                          },
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 14),
                                if (_isCalendarExpanded)
                                  _buildFullCalendarGrid(isDark, textColor, today)
                                else
                                  _buildCompactWeek(textColor, today),
                              ],
                            ),
                          ),
                        ),

                        // Target Jam Kerja & Jam Online Card (Real Firestore)
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 20,
                            vertical: 8,
                          ),
                          child: Container(
                            padding: const EdgeInsets.all(16),
                            decoration: BoxDecoration(
                              color: cardBg,
                              borderRadius: BorderRadius.circular(18),
                              border: Border.all(color: borderColor),
                            ),
                            child: Column(
                              children: [
                                Row(
                                  children: [
                                    Container(
                                      width: 44,
                                      height: 44,
                                      decoration: BoxDecoration(
                                        color: const Color(0xFF1A1A1A),
                                        borderRadius: BorderRadius.circular(12),
                                      ),
                                      child: const Icon(
                                        Icons.timer_outlined,
                                        color: kPrimary,
                                      ),
                                    ),
                                    const SizedBox(width: 14),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Row(
                                            mainAxisAlignment:
                                                MainAxisAlignment.spaceBetween,
                                            children: [
                                              Text(
                                                'Jam Online Minggu Ini',
                                                style: TextStyle(
                                                  color: textColor,
                                                  fontSize: 13,
                                                  fontWeight: FontWeight.bold,
                                                ),
                                              ),
                                              Text(
                                                '$onlineText / ${state.weeklyTargetHours} Jam',
                                                style: TextStyle(
                                                  color: accentColor,
                                                  fontSize: 13,
                                                  fontWeight: FontWeight.w900,
                                                ),
                                              ),
                                            ],
                                          ),
                                          const SizedBox(height: 8),
                                          ClipRRect(
                                            borderRadius: BorderRadius.circular(6),
                                            child: LinearProgressIndicator(
                                              value: progress,
                                              backgroundColor: isDark
                                                  ? Colors.grey[800]
                                                  : Colors.grey[200],
                                              color: kPrimary,
                                              minHeight: 7,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 10),
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                  children: [
                                    Row(
                                      children: [
                                        Icon(
                                          Icons.circle,
                                          size: 8,
                                          color: isTrackingLive
                                              ? kPrimary
                                              : Colors.grey,
                                        ),
                                        const SizedBox(width: 6),
                                        Text(
                                          isTrackingLive
                                              ? 'Online aktif · menghitung otomatis'
                                              : 'Aktifkan status Online untuk menghitung jam',
                                          style: TextStyle(
                                            color: textMutedColor,
                                            fontSize: 11,
                                          ),
                                        ),
                                      ],
                                    ),
                                    if (uid != null)
                                      InkWell(
                                        onTap: () => _showTargetHoursModal(
                                          context,
                                          uid,
                                          state.weeklyTargetHours,
                                          isDark,
                                        ),
                                        child: Text(
                                          'Atur Target',
                                          style: TextStyle(
                                            color: accentColor,
                                            fontSize: 11.5,
                                            fontWeight: FontWeight.bold,
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ),

                        // Shift Section Header
                        Padding(
                          padding: const EdgeInsets.fromLTRB(20, 16, 20, 10),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Row(
                                children: [
                                  Icon(
                                    Icons.access_time_filled,
                                    color: accentColor,
                                    size: 20,
                                  ),
                                  const SizedBox(width: 8),
                                  Text(
                                    _isSameDay(_selectedDate, today)
                                        ? 'Shift Operasional Hari Ini'
                                        : 'Shift ${_selectedDate.day} ${_monthNames[_selectedDate.month]} ${_selectedDate.year}',
                                    style: TextStyle(
                                      color: textColor,
                                      fontSize: 15.5,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ],
                              ),
                              Text(
                                '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')} WIB',
                                style: TextStyle(
                                  color: textMutedColor,
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        ),

                        // Dynamic Shift List
                        ...sortedShifts.map((shift) {
                          final status = DriverShiftService.computeShiftStatus(
                            selectedDate: _selectedDate,
                            now: now,
                            shift: shift,
                          );
                          Color statusColor;
                          if (status == 'Aktif Narik') {
                            statusColor = accentColor;
                          } else if (status == 'Mendatang') {
                            statusColor = Colors.blueAccent;
                          } else {
                            statusColor = Colors.grey;
                          }

                          IconData icon;
                          if (shift.startHour < 11) {
                            icon = Icons.wb_sunny_outlined;
                          } else if (shift.startHour < 16) {
                            icon = Icons.electric_bike;
                          } else {
                            icon = Icons.nightlight_round;
                          }

                          return _buildShiftCard(
                            isDark: isDark,
                            shift: shift,
                            status: status,
                            statusColor: statusColor,
                            icon: icon,
                            textColor: textColor,
                            textMutedColor: textMutedColor,
                            cardBg: cardBg,
                            borderColor: borderColor,
                            onToggleEnabled: uid == null
                                ? null
                                : (val) async {
                                    final updated = sortedShifts
                                        .map(
                                          (s) => s.id == shift.id
                                              ? s.copyWith(isEnabled: val)
                                              : s,
                                        )
                                        .toList();
                                    await DriverShiftService.saveShifts(uid, updated);
                                  },
                            onDelete: uid == null || sortedShifts.length <= 1
                                ? null
                                : () async {
                                    final updated = sortedShifts
                                        .where((s) => s.id != shift.id)
                                        .toList();
                                    await DriverShiftService.saveShifts(uid, updated);
                                  },
                          );
                        }),
                      ],
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildCompactWeek(Color textColor, DateTime today) {
    // Tampilkan 7 hari (Sen–Min) dari minggu yang memuat _selectedDate
    final monday =
        _selectedDate.subtract(Duration(days: _selectedDate.weekday - 1));
    final weekDays = List.generate(7, (i) => monday.add(Duration(days: i)));

    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: weekDays.map((date) {
        final isActive = _isSameDay(date, _selectedDate);
        final isToday = _isSameDay(date, today);
        return GestureDetector(
          onTap: () {
            setState(() {
              _selectedDate = date;
              _viewMonth = date.month;
              _viewYear = date.year;
            });
          },
          child: Container(
            width: 42,
            padding: const EdgeInsets.symmetric(vertical: 10),
            decoration: BoxDecoration(
              color: isActive ? kPrimary : Colors.transparent,
              borderRadius: BorderRadius.circular(14),
              border: !isActive && isToday
                  ? Border.all(color: kPrimary, width: 1.5)
                  : null,
            ),
            child: Column(
              children: [
                Text(
                  _shortWeekdays[date.weekday],
                  style: TextStyle(
                    color: isActive ? Colors.black : Colors.grey,
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  '${date.day}',
                  style: TextStyle(
                    color: isActive ? Colors.black : textColor,
                    fontSize: 15,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
          ),
        );
      }).toList(),
    );
  }

  Widget _buildFullCalendarGrid(bool isDark, Color textColor, DateTime today) {
    final int firstDay = _getFirstDayOfMonth(_viewYear, _viewMonth);
    final int daysInMonth = _getDaysInMonth(_viewYear, _viewMonth);
    final int totalCells = ((firstDay + daysInMonth + 6) ~/ 7) * 7;

    return Column(
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: _dayHeaders
              .map(
                (h) => Expanded(
                  child: Center(
                    child: Text(
                      h,
                      style: const TextStyle(
                        color: Colors.grey,
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ),
              )
              .toList(),
        ),
        const SizedBox(height: 10),
        GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 7,
            mainAxisSpacing: 6,
            crossAxisSpacing: 4,
            childAspectRatio: 1.1,
          ),
          itemCount: totalCells,
          itemBuilder: (context, index) {
            final int dayNum = index - firstDay + 1;
            if (dayNum < 1 || dayNum > daysInMonth) {
              return const SizedBox.shrink();
            }
            final cellDate = DateTime(_viewYear, _viewMonth, dayNum);
            final bool isSelected = _isSameDay(cellDate, _selectedDate);
            final bool isToday = _isSameDay(cellDate, today);

            return GestureDetector(
              onTap: () => setState(() => _selectedDate = cellDate),
              child: Container(
                decoration: BoxDecoration(
                  color: isSelected ? kPrimary : Colors.transparent,
                  borderRadius: BorderRadius.circular(10),
                  border: !isSelected && isToday
                      ? Border.all(color: kPrimary, width: 1.5)
                      : null,
                ),
                alignment: Alignment.center,
                child: Text(
                  '$dayNum',
                  style: TextStyle(
                    color: isSelected ? Colors.black : textColor,
                    fontSize: 13,
                    fontWeight:
                        isSelected || isToday ? FontWeight.bold : FontWeight.normal,
                  ),
                ),
              ),
            );
          },
        ),
      ],
    );
  }

  Widget _buildShiftCard({
    required bool isDark,
    required DriverShiftSlot shift,
    required String status,
    required Color statusColor,
    required IconData icon,
    required Color textColor,
    required Color textMutedColor,
    required Color cardBg,
    required Color borderColor,
    ValueChanged<bool>? onToggleEnabled,
    VoidCallback? onDelete,
  }) {
    final isActive = status == 'Aktif Narik';

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
      child: Opacity(
        opacity: shift.isEnabled ? 1.0 : 0.55,
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: cardBg,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: isActive ? kPrimary : borderColor,
              width: isActive ? 1.6 : 1,
            ),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.all(11),
                decoration: BoxDecoration(
                  color: isActive
                      ? const Color(0xFF1A1A1A)
                      : statusColor.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(
                  icon,
                  color: isActive ? kPrimary : statusColor,
                  size: 22,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            shift.title,
                            style: TextStyle(
                              color: textColor,
                              fontSize: 13.5,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: isActive
                                ? kPrimary
                                : statusColor.withValues(alpha: 0.15),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            status.toUpperCase(),
                            style: TextStyle(
                              color: isActive
                                  ? const Color(0xFF0F172A)
                                  : statusColor,
                              fontSize: 9.5,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        const Icon(Icons.schedule, size: 13, color: Colors.grey),
                        const SizedBox(width: 4),
                        Text(
                          '${shift.timeRangeLabel} WIB',
                          style: TextStyle(
                            color: textColor,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        const Icon(Icons.location_on, size: 13, color: Colors.grey),
                        const SizedBox(width: 4),
                        Expanded(
                          child: Text(
                            shift.zone,
                            style: TextStyle(color: textMutedColor, fontSize: 11.5),
                          ),
                        ),
                      ],
                    ),
                    if (onToggleEnabled != null || onDelete != null) ...[
                      const SizedBox(height: 8),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          if (onToggleEnabled != null)
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  shift.isEnabled ? 'Aktif' : 'Nonaktif',
                                  style: TextStyle(
                                    color: textMutedColor,
                                    fontSize: 10.5,
                                  ),
                                ),
                                Transform.scale(
                                  scale: 0.72,
                                  child: Switch(
                                    value: shift.isEnabled,
                                    activeColor: kPrimary,
                                    onChanged: onToggleEnabled,
                                  ),
                                ),
                              ],
                            ),
                          if (onDelete != null)
                            IconButton(
                              padding: EdgeInsets.zero,
                              constraints: const BoxConstraints(
                                minWidth: 28,
                                minHeight: 28,
                              ),
                              tooltip: 'Hapus Shift',
                              icon: const Icon(
                                Icons.delete_outline,
                                size: 17,
                                color: Colors.redAccent,
                              ),
                              onPressed: onDelete,
                            ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
