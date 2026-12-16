import 'dart:async';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import '../../../services/student_driver_schedule_service.dart';
import '../../main_pages/jadwal_kuliah_screen.dart';

const Color kPrimary = Color(0xFFC0F637);
const Color kPrimaryDeep = Color(0xFF65A30D);

/// Halaman Jadwal Kuliah & Rekomendasi Jam Narik (One-Way Pick-Up) khusus Driver Mahasiswa.
/// 100% dinamis mengikuti tanggal hari ini & data nyata Firestore (`users/{uid}/schedules`),
/// tanpa tanggal/kelas dummy.
class DriverJadwalScreen extends StatefulWidget {
  final VoidCallback onBack;

  const DriverJadwalScreen({super.key, required this.onBack});

  @override
  State<DriverJadwalScreen> createState() => _DriverJadwalScreenState();
}

class _DriverJadwalScreenState extends State<DriverJadwalScreen> {
  late DateTime _selectedDate;
  late int _displayMonth;
  late int _displayYear;
  bool _isCalendarExpanded = false;
  bool _showSearch = false;
  final TextEditingController _searchCtrl = TextEditingController();
  Timer? _clockTimer;
  Stream<List<CourseScheduleItem>>? _schedulesStream;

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

  static const List<String> _weekdayFull = [
    '',
    'Senin',
    'Selasa',
    'Rabu',
    'Kamis',
    'Jumat',
    'Sabtu',
    'Minggu',
  ];

  static const List<String> _weekdayShort = [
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
    _displayMonth = now.month;
    _displayYear = now.year;

    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid != null) {
      _schedulesStream = StudentDriverScheduleService.streamUserSchedules(uid)
          .asBroadcastStream();
    }

    // Perbarui status kelas & rekomendasi jam narik otomatis setiap 30 detik
    _clockTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _clockTimer?.cancel();
    _searchCtrl.dispose();
    super.dispose();
  }

  bool _isSameDate(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  int _getFirstDayOfMonth(int year, int month) =>
      DateTime(year, month, 1).weekday % 7; // Minggu=0

  int _getDaysInMonth(int year, int month) => DateTime(year, month + 1, 0).day;

  Future<void> _openAddScheduleDialog() async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return;
    final defaultDay = _selectedDate.weekday.clamp(1, 5);
    final result = await showDialog<CourseScheduleItem>(
      context: context,
      builder: (_) => AddStudentScheduleDialog(initialDay: defaultDay),
    );
    if (result == null || !mounted) return;
    try {
      await StudentDriverScheduleService.addSchedule(uid, result);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Kelas "${result.courseName}" (${result.dayName}, ${result.startTime}–${result.endTime}) ditambahkan.',
          ),
          backgroundColor: const Color(0xFF16A34A),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Gagal menyimpan jadwal: $e'),
          backgroundColor: Colors.redAccent,
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  Future<void> _confirmDeleteSchedule(CourseScheduleItem item) async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text('Hapus Jadwal Kelas?'),
        content: Text(
          'Hapus "${item.courseName}" (${item.dayName}, ${item.startTime}–${item.endTime}) dari jadwal kuliah Anda?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Batal'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.redAccent,
              foregroundColor: Colors.white,
              elevation: 0,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Hapus'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      await StudentDriverScheduleService.deleteSchedule(uid, item.id);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Kelas "${item.courseName}" dihapus.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Gagal menghapus jadwal: $e'),
          backgroundColor: Colors.redAccent,
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  Widget _buildCompactWeek(Color textColor, Set<int> activeWeekdays) {
    // Senin pada minggu dari `_selectedDate`
    final monday = _selectedDate.subtract(
      Duration(days: _selectedDate.weekday - 1),
    );
    final today = DateTime.now();

    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: List.generate(7, (i) {
        final dt = monday.add(Duration(days: i));
        final isSelected = _isSameDate(dt, _selectedDate);
        final isToday = _isSameDate(dt, today);
        final hasClass = activeWeekdays.contains(dt.weekday);

        return GestureDetector(
          onTap: () {
            setState(() {
              _selectedDate = dt;
              _displayMonth = dt.month;
              _displayYear = dt.year;
            });
          },
          child: Column(
            children: [
              Text(
                _weekdayShort[dt.weekday].toUpperCase(),
                style: TextStyle(
                  color: isSelected
                      ? kPrimaryDeep
                      : (dt.weekday == 7
                            ? Colors.redAccent
                            : Colors.grey[500]),
                  fontSize: 10,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 6),
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: isSelected
                      ? kPrimary
                      : (isToday
                            ? kPrimary.withValues(alpha: 0.18)
                            : Colors.transparent),
                  shape: BoxShape.circle,
                  boxShadow: isSelected
                      ? [
                          BoxShadow(
                            color: kPrimary.withValues(alpha: 0.35),
                            blurRadius: 8,
                            offset: const Offset(0, 3),
                          ),
                        ]
                      : null,
                ),
                alignment: Alignment.center,
                child: Text(
                  '${dt.day}',
                  style: TextStyle(
                    color: isSelected
                        ? Colors.black
                        : (dt.weekday == 7 ? Colors.redAccent : textColor),
                    fontSize: 13.5,
                    fontWeight: isSelected || isToday
                        ? FontWeight.bold
                        : FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(height: 4),
              Container(
                width: 5,
                height: 5,
                decoration: BoxDecoration(
                  color: hasClass ? kPrimary : Colors.transparent,
                  shape: BoxShape.circle,
                ),
              ),
            ],
          ),
        );
      }),
    );
  }

  Widget _buildFullCalendarGrid(
    bool isDark,
    Color textColor,
    Set<int> activeWeekdays,
  ) {
    final firstDay = _getFirstDayOfMonth(_displayYear, _displayMonth);
    final daysInMonth = _getDaysInMonth(_displayYear, _displayMonth);
    final today = DateTime.now();

    return Column(
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            TextButton.icon(
              onPressed: () {
                setState(() {
                  _selectedDate = DateTime(today.year, today.month, today.day);
                  _displayMonth = today.month;
                  _displayYear = today.year;
                });
              },
              style: TextButton.styleFrom(
                foregroundColor: isDark ? kPrimary : kPrimaryDeep,
                visualDensity: VisualDensity.compact,
              ),
              icon: const Icon(Icons.today_rounded, size: 16),
              label: const Text(
                'Hari Ini',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
              ),
            ),
            Row(
              children: [
                _buildNavButton(
                  icon: Icons.chevron_left,
                  isDark: isDark,
                  textColor: textColor,
                  onTap: () {
                    setState(() {
                      if (_displayMonth == 1) {
                        _displayMonth = 12;
                        _displayYear--;
                      } else {
                        _displayMonth--;
                      }
                    });
                  },
                ),
                const SizedBox(width: 12),
                _buildNavButton(
                  icon: Icons.chevron_right,
                  isDark: isDark,
                  textColor: textColor,
                  onTap: () {
                    setState(() {
                      if (_displayMonth == 12) {
                        _displayMonth = 1;
                        _displayYear++;
                      } else {
                        _displayMonth++;
                      }
                    });
                  },
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          children: _dayHeaders.map((day) {
            return Expanded(
              child: Center(
                child: Text(
                  day,
                  style: TextStyle(
                    color: day == 'Min'
                        ? Colors.redAccent
                        : (isDark ? const Color(0xFF94A3B8) : Colors.grey[500]),
                    fontSize: 11.5,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            );
          }).toList(),
        ),
        const SizedBox(height: 10),
        GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 7,
            childAspectRatio: 1.0,
            mainAxisSpacing: 6,
          ),
          itemCount: firstDay + daysInMonth,
          itemBuilder: (context, index) {
            if (index < firstDay) return const SizedBox.shrink();
            final day = index - firstDay + 1;
            final cellDate = DateTime(_displayYear, _displayMonth, day);
            final isSelected = _isSameDate(cellDate, _selectedDate);
            final isToday = _isSameDate(cellDate, today);
            final hasSchedule = activeWeekdays.contains(cellDate.weekday);
            final isSunday = cellDate.weekday == 7;

            return GestureDetector(
              onTap: () => setState(() => _selectedDate = cellDate),
              child: Container(
                margin: const EdgeInsets.all(2),
                decoration: BoxDecoration(
                  color: isSelected
                      ? kPrimary
                      : (isToday
                            ? kPrimary.withValues(alpha: 0.16)
                            : Colors.transparent),
                  shape: BoxShape.circle,
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      '$day',
                      style: TextStyle(
                        color: isSelected
                            ? Colors.black
                            : (isSunday ? Colors.redAccent : textColor),
                        fontSize: 12.5,
                        fontWeight: isSelected || isToday
                            ? FontWeight.bold
                            : FontWeight.w500,
                      ),
                    ),
                    if (hasSchedule)
                      Container(
                        width: 4,
                        height: 4,
                        margin: const EdgeInsets.only(top: 2),
                        decoration: BoxDecoration(
                          color: isSelected ? Colors.black54 : kPrimary,
                          shape: BoxShape.circle,
                        ),
                      ),
                  ],
                ),
              ),
            );
          },
        ),
        const SizedBox(height: 12),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 7,
              height: 7,
              decoration: const BoxDecoration(
                color: kPrimary,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 6),
            Text(
              'Ada jadwal kuliah (otomatis dari Firestore)',
              style: TextStyle(
                color: isDark ? const Color(0xFF94A3B8) : Colors.grey[600],
                fontSize: 11.5,
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildNavButton({
    required IconData icon,
    required bool isDark,
    required Color textColor,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 34,
        height: 34,
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF1E293B) : const Color(0xFFF1F5F9),
          shape: BoxShape.circle,
        ),
        alignment: Alignment.center,
        child: Icon(icon, color: textColor, size: 20),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bgColor = isDark ? const Color(0xFF0F172A) : Colors.white;
    final textColor = isDark
        ? const Color(0xFFF1F5F9)
        : const Color(0xFF0F172A);
    final textMuted = isDark
        ? const Color(0xFF94A3B8)
        : const Color(0xFF64748B);
    final borderColor = isDark
        ? const Color(0xFF1E293B)
        : const Color(0xFFE2E8F0);
    final cardBg = isDark ? const Color(0xFF1E293B) : Colors.white;
    final mutedBg = isDark
        ? const Color(0xFF1E293B).withValues(alpha: 0.7)
        : const Color(0xFFF8FAFC);

    final today = DateTime.now();
    final isSelectedToday = _isSameDate(_selectedDate, today);
    final selectedDayName = _weekdayFull[_selectedDate.weekday];
    final searchQ = _searchCtrl.text.trim().toLowerCase();

    return Container(
      color: bgColor,
      child: SafeArea(
        child: StreamBuilder<List<CourseScheduleItem>>(
          stream: _schedulesStream ?? const Stream.empty(),
          builder: (context, snapshot) {
            final allSchedules = snapshot.data ?? StudentScheduleStore.items;
            final activeWeekdays = allSchedules.map((e) => e.dayOfWeek).toSet();

            final dayClassesRaw = allSchedules
                .where((c) => c.dayOfWeek == _selectedDate.weekday)
                .toList()
              ..sort(
                (a, b) => StudentDriverScheduleService.parseMinutes(a.startTime)
                    .compareTo(
                      StudentDriverScheduleService.parseMinutes(b.startTime),
                    ),
              );

            final dayClasses = searchQ.isEmpty
                ? dayClassesRaw
                : dayClassesRaw.where((c) {
                    return c.courseName.toLowerCase().contains(searchQ) ||
                        c.locationLabel.toLowerCase().contains(searchQ);
                  }).toList();

            final rideWindows = StudentDriverScheduleService.computeRideWindows(
              dayClassesRaw,
              selectedWeekday: _selectedDate.weekday,
            );

            return Column(
              children: [
                // Header
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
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
                          'Jadwal & Jam Narik',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: textColor,
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Cari mata kuliah',
                        onPressed: () {
                          setState(() {
                            _showSearch = !_showSearch;
                            if (!_showSearch) _searchCtrl.clear();
                          });
                        },
                        icon: Icon(
                          _showSearch ? Icons.close_rounded : Icons.search,
                          color: textColor,
                        ),
                      ),
                      IconButton(
                        tooltip: 'Tambah kelas',
                        onPressed: _openAddScheduleDialog,
                        icon: Container(
                          padding: const EdgeInsets.all(6),
                          decoration: const BoxDecoration(
                            color: kPrimary,
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(
                            Icons.add_rounded,
                            color: Colors.black,
                            size: 18,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

                if (_showSearch)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                    child: TextField(
                      controller: _searchCtrl,
                      autofocus: true,
                      style: TextStyle(color: textColor, fontSize: 14),
                      onChanged: (_) => setState(() {}),
                      decoration: InputDecoration(
                        hintText: 'Cari nama mata kuliah atau ruangan...',
                        hintStyle: TextStyle(color: textMuted, fontSize: 13),
                        prefixIcon: Icon(Icons.search, color: textMuted, size: 19),
                        filled: true,
                        fillColor: mutedBg,
                        isDense: true,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                          borderSide: BorderSide(color: borderColor),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                          borderSide: BorderSide(color: borderColor),
                        ),
                      ),
                    ),
                  ),

                Expanded(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.symmetric(horizontal: 16)
                        .copyWith(bottom: 120),
                    physics: const BouncingScrollPhysics(),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // ── 1. Kalender Dinamis Real-Time ──
                        Container(
                          padding: const EdgeInsets.all(18),
                          decoration: BoxDecoration(
                            color: mutedBg,
                            borderRadius: BorderRadius.circular(24),
                            border: Border.all(color: borderColor),
                          ),
                          child: Column(
                            children: [
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  GestureDetector(
                                    onTap: () => setState(
                                      () => _isCalendarExpanded =
                                          !_isCalendarExpanded,
                                    ),
                                    child: Row(
                                      children: [
                                        Text(
                                          '${_monthNames[_displayMonth]} $_displayYear',
                                          style: TextStyle(
                                            color: textColor,
                                            fontSize: 17,
                                            fontWeight: FontWeight.bold,
                                          ),
                                        ),
                                        const SizedBox(width: 4),
                                        AnimatedRotation(
                                          turns: _isCalendarExpanded ? 0.5 : 0.0,
                                          duration: const Duration(
                                            milliseconds: 250,
                                          ),
                                          child: Icon(
                                            Icons.expand_more,
                                            color: textMuted,
                                            size: 22,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  Text(
                                    '${allSchedules.length} Kelas/Minggu',
                                    style: TextStyle(
                                      color: isDark ? kPrimary : kPrimaryDeep,
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 16),
                              AnimatedCrossFade(
                                duration: const Duration(milliseconds: 250),
                                firstChild: _buildCompactWeek(
                                  textColor,
                                  activeWeekdays,
                                ),
                                secondChild: _buildFullCalendarGrid(
                                  isDark,
                                  textColor,
                                  activeWeekdays,
                                ),
                                crossFadeState: _isCalendarExpanded
                                    ? CrossFadeState.showSecond
                                    : CrossFadeState.showFirst,
                              ),
                            ],
                          ),
                        ),

                        const SizedBox(height: 22),

                        // ── 2. Rekomendasi Jam Narik Otomatis (Ciri Khas Driver Mahasiswa) ──
                        Row(
                          children: [
                            const Icon(
                              Icons.bolt_rounded,
                              color: kPrimaryDeep,
                              size: 20,
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                'Rekomendasi Jam Narik ($selectedDayName)',
                                style: TextStyle(
                                  color: textColor,
                                  fontSize: 16,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Dihitung otomatis dari sela jadwal kuliah Anda agar kuliah tetap prioritas & bisa ambil One-Way Pick-Up.',
                          style: TextStyle(
                            color: textMuted,
                            fontSize: 11.5,
                            height: 1.4,
                          ),
                        ),
                        const SizedBox(height: 12),
                        ...rideWindows.map(
                          (w) => _buildRideWindowCard(
                            window: w,
                            isDark: isDark,
                            textColor: textColor,
                            textMuted: textMuted,
                            borderColor: borderColor,
                          ),
                        ),

                        const SizedBox(height: 22),

                        // ── 3. Kelas Pada Hari Terpilih (Real-Time Firestore) ──
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              isSelectedToday
                                  ? 'Kelas Hari Ini ($selectedDayName)'
                                  : 'Kelas Hari $selectedDayName',
                              style: TextStyle(
                                color: textColor,
                                fontSize: 17,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            TextButton(
                              onPressed: () {
                                Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (_) => const JadwalKuliahScreen(),
                                  ),
                                );
                              },
                              child: Text(
                                'Semua Hari',
                                style: TextStyle(
                                  color: isDark ? kPrimary : kPrimaryDeep,
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),

                        if (dayClasses.isEmpty)
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(20),
                            decoration: BoxDecoration(
                              color: cardBg,
                              borderRadius: BorderRadius.circular(20),
                              border: Border.all(color: borderColor),
                            ),
                            child: Column(
                              children: [
                                Icon(
                                  _selectedDate.weekday >= 6
                                      ? Icons.weekend_rounded
                                      : Icons.event_available_rounded,
                                  size: 38,
                                  color: kPrimaryDeep,
                                ),
                                const SizedBox(height: 10),
                                Text(
                                  searchQ.isNotEmpty
                                      ? 'Tidak ada kelas yang cocok dengan "$searchQ"'
                                      : 'Tidak ada jadwal kuliah di hari $selectedDayName',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    color: textColor,
                                    fontSize: 14,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  _selectedDate.weekday >= 6
                                      ? 'Hari libur kuliah! Waktu ideal untuk narik penumpang kampus.'
                                      : 'Anda bebas narik kapan saja, atau tambahkan mata kuliah jika ada jadwal.',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    color: textMuted,
                                    fontSize: 12,
                                    height: 1.4,
                                  ),
                                ),
                                if (_selectedDate.weekday <= 5 &&
                                    searchQ.isEmpty) ...[
                                  const SizedBox(height: 14),
                                  ElevatedButton.icon(
                                    onPressed: _openAddScheduleDialog,
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: kPrimary,
                                      foregroundColor: Colors.black,
                                      elevation: 0,
                                      shape: const StadiumBorder(),
                                    ),
                                    icon: const Icon(Icons.add_rounded, size: 18),
                                    label: const Text(
                                      'Tambah Kelas',
                                      style: TextStyle(
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          )
                        else
                          ...dayClasses.map((item) {
                            final status =
                                StudentDriverScheduleService.evaluateClassStatus(
                                  item,
                                  selectedWeekday: _selectedDate.weekday,
                                );
                            return Padding(
                              padding: const EdgeInsets.only(bottom: 12),
                              child: _buildClassCard(
                                item: item,
                                status: status,
                                isDark: isDark,
                                cardBg: cardBg,
                                borderColor: borderColor,
                                textColor: textColor,
                                textMuted: textMuted,
                              ),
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

  Widget _buildRideWindowCard({
    required RecommendedRideWindow window,
    required bool isDark,
    required Color textColor,
    required Color textMuted,
    required Color borderColor,
  }) {
    final bool highlight = window.isActiveNow || window.isOneWay;
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
        color: window.isActiveNow
            ? const Color(0xFF1A1A1A)
            : (isDark ? const Color(0xFF1E293B) : Colors.white),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: window.isActiveNow
              ? kPrimary
              : (window.isOneWay
                    ? kPrimary.withValues(alpha: 0.55)
                    : borderColor),
          width: window.isActiveNow ? 1.5 : 1,
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: window.isActiveNow
                  ? kPrimary
                  : kPrimary.withValues(alpha: isDark ? 0.16 : 0.22),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(
              children: [
                Text(
                  window.startTime,
                  style: TextStyle(
                    color: window.isActiveNow
                        ? Colors.black
                        : (isDark ? kPrimary : const Color(0xFF1A2E05)),
                    fontSize: 13,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                Text(
                  window.endTime,
                  style: TextStyle(
                    color: window.isActiveNow
                        ? Colors.black87
                        : (isDark ? Colors.white70 : const Color(0xFF3F6212)),
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        window.title,
                        style: TextStyle(
                          color: window.isActiveNow ? Colors.white : textColor,
                          fontSize: 13.5,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    if (window.isActiveNow)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: kPrimary,
                          borderRadius: BorderRadius.circular(99),
                        ),
                        child: const Text(
                          'AKTIF',
                          style: TextStyle(
                            color: Colors.black,
                            fontSize: 9,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      )
                    else if (highlight)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: kPrimary.withValues(alpha: 0.2),
                          borderRadius: BorderRadius.circular(99),
                        ),
                        child: Text(
                          'ONE-WAY',
                          style: TextStyle(
                            color: isDark ? kPrimary : const Color(0xFF3F6212),
                            fontSize: 9,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  window.subtitle,
                  style: TextStyle(
                    color: window.isActiveNow
                        ? const Color(0xFFCBD5E1)
                        : textMuted,
                    fontSize: 11.5,
                    height: 1.35,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildClassCard({
    required CourseScheduleItem item,
    required ClassTimeStatus status,
    required bool isDark,
    required Color cardBg,
    required Color borderColor,
    required Color textColor,
    required Color textMuted,
  }) {
    final (String statusText, Color badgeBg, Color badgeFg) = switch (status) {
      ClassTimeStatus.ongoing => (
        'SEDANG KULIAH',
        kPrimary.withValues(alpha: 0.22),
        isDark ? kPrimary : const Color(0xFF15803D),
      ),
      ClassTimeStatus.upcomingSoon => (
        'SEGERA DIMULAI',
        Colors.orange.withValues(alpha: 0.16),
        Colors.orange.shade800,
      ),
      ClassTimeStatus.finished => (
        'SELESAI',
        isDark ? const Color(0xFF334155) : const Color(0xFFF1F5F9),
        textMuted,
      ),
      ClassTimeStatus.upcoming => (
        'TERJADWAL',
        isDark ? const Color(0xFF334155) : const Color(0xFFF1F5F9),
        textMuted,
      ),
    };

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: status == ClassTimeStatus.ongoing ? kPrimary : borderColor,
          width: status == ClassTimeStatus.ongoing ? 1.5 : 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  item.courseName,
                  style: TextStyle(
                    color: textColor,
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    height: 1.25,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 9,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: badgeBg,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  statusText,
                  style: TextStyle(
                    color: badgeFg,
                    fontSize: 9.5,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.6,
                  ),
                ),
              ),
              IconButton(
                padding: const EdgeInsets.only(left: 6),
                constraints: const BoxConstraints(),
                tooltip: 'Hapus kelas',
                onPressed: () => _confirmDeleteSchedule(item),
                icon: Icon(
                  Icons.delete_outline_rounded,
                  size: 19,
                  color: textMuted,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Icon(Icons.schedule_rounded, size: 16, color: textMuted),
              const SizedBox(width: 6),
              Text(
                '${item.startTime} – ${item.endTime}',
                style: TextStyle(
                  color: textMuted,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(width: 16),
              Icon(Icons.location_on_outlined, size: 16, color: textMuted),
              const SizedBox(width: 4),
              Expanded(
                child: Text(
                  item.locationLabel,
                  style: TextStyle(
                    color: textMuted,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
