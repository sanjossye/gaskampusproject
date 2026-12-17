import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import '../../models/voucher_model.dart';
import '../../services/voucher_service.dart';
import '../../services/wallet_service.dart';
import '../../widgets/app_popup_dialog.dart';
import 'food_merchants_screen.dart';
import 'service_order_screen.dart';
import 'topup_modal.dart';

// ── Palette (Disamakan dengan home_screen) ──────────────────────────────────
const Color kPrimary       = Color(0xFFC0F637);
const Color kPrimaryDeep   = Color(0xFF8DBF1A);
const Color kBgDark        = Color(0xFF0E1009);
const Color kBgLight       = Color(0xFFF5F7F0);
const Color kCardDark      = Color(0xFF1C2414);
const Color kCardLight     = Color(0xFFFFFFFF);
const Color kBorderDark    = Color(0xFF2A3518);
const Color kBorderLight   = Color(0xFFE8EDE0);
const Color kTextOnPrimary = Color(0xFF0A0F02);

TextStyle _body(Color c, double sz, FontWeight w, {double? ls, double? h}) =>
    TextStyle(color: c, fontSize: sz, fontWeight: w, letterSpacing: ls, height: h);

class PromoScreen extends StatefulWidget {
  /// Dipanggil saat mahasiswa menekan tombol "Pakai" pada voucher di Tab "Voucher Saya"
  /// agar langsung diarahkan ke layanan yang sesuai kategori voucher.
  final ValueChanged<VoucherModel>? onUseVoucher;

  const PromoScreen({super.key, this.onUseVoucher});

  @override
  State<PromoScreen> createState() => _PromoScreenState();
}

class _PromoScreenState extends State<PromoScreen> {
  int _selectedTab = 0; // 0: Voucher Saya, 1: Promo Menarik, 2: Riwayat
  String _promoFilter = 'Semua';

  bool _isLoading = true;
  List<VoucherModel> _allActiveVouchers = [];
  Map<String, String> _claimStatuses = {};
  List<VoucherUsageRecord> _usageHistory = [];

  /// Menyimpan ID voucher yang BARU saja diklaim pada kunjungan halaman ini:
  /// selama user belum pindah tab / belum meninggalkan halaman, kartu voucher
  /// tetap tampil berwarna abu-abu ("Sudah Diklaim"). Begitu pindah tab atau
  /// kembali lagi ke halaman ini, set ini kosong sehingga voucher hilang dari
  /// daftar Promo Menarik dan sudah berada di "Voucher Saya".
  final Set<String> _justClaimedInThisVisit = {};
  final Set<String> _claimingIds = {};

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  Future<void> _loadData({bool forceRefresh = true}) async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    try {
      var active = await VoucherService.fetchActiveVouchersOnce(
        forceRefresh: forceRefresh,
      );
      if (uid != null &&
          (!active.any((v) => v.id == 'default_maba_50') ||
              !active.any((v) => v.id == 'default_5'))) {
        await VoucherService.ensureStudentDefaultVoucher();
        active = await VoucherService.fetchActiveVouchersOnce(
          forceRefresh: true,
        );
      }
      Map<String, String> claims = {};
      List<VoucherUsageRecord> usages = [];
      if (uid != null) {
        final userResults = await Future.wait([
          VoucherService.fetchUserClaimStatuses(uid),
          VoucherService.fetchUserUsageHistory(uid),
        ]);
        claims = userResults[0] as Map<String, String>;
        usages = userResults[1] as List<VoucherUsageRecord>;
      }
      if (!mounted) return;
      setState(() {
        _allActiveVouchers = active;
        _claimStatuses = claims;
        _usageHistory = usages;
        _isLoading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _refreshAll() async {
    _justClaimedInThisVisit.clear();
    await _loadData(forceRefresh: true);
  }

  void _switchTab(int index) {
    if (_selectedTab == index) return;
    setState(() {
      // Begitu pindah tab/halaman, voucher yang baru diklaim hilang dari Promo Menarik
      _justClaimedInThisVisit.clear();
      _selectedTab = index;
    });
  }

  Future<void> _handleClaimVoucher(VoucherModel v) async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) {
      await AppPopupDialog.showInfo(
        context,
        title: 'Perlu Login',
        message: 'Silakan masuk terlebih dahulu untuk mengklaim voucher ini.',
        icon: Icons.lock_outline_rounded,
        accentColor: Colors.redAccent,
      );
      return;
    }
    if (_claimingIds.contains(v.id)) return;
    setState(() => _claimingIds.add(v.id));

    try {
      await VoucherService.claimVoucher(uid: uid, voucher: v);
      if (!mounted) return;
      setState(() {
        _claimStatuses[v.id] = 'claimed';
        _justClaimedInThisVisit.add(v.id);
      });
      await AppPopupDialog.showInfo(
        context,
        title: 'Voucher Berhasil Diklaim!',
        message:
            'Voucher "${v.title}" (${v.code}) telah masuk ke tab Voucher Saya dan siap digunakan pada layanan ${ _categoryDisplayName(v.category) }.',
        icon: Icons.confirmation_number_rounded,
        accentColor: const Color(0xFF16A34A),
      );
    } catch (e) {
      if (!mounted) return;
      await AppPopupDialog.showInfo(
        context,
        title: 'Gagal Mengklaim Voucher',
        message: e.toString().replaceFirst('Exception: ', ''),
        icon: Icons.error_outline_rounded,
        accentColor: Colors.redAccent,
      );
    } finally {
      if (mounted) setState(() => _claimingIds.remove(v.id));
    }
  }

  Future<void> _handleUseVoucher(VoucherModel v) async {
    if (!VoucherService.isVoucherUsable(v)) {
      await AppPopupDialog.showInfo(
        context,
        title: 'Voucher Tidak Tersedia',
        message:
            'Voucher ini sudah kedaluwarsa, dinonaktifkan Admin, atau kuotanya telah habis.',
        icon: Icons.info_outline_rounded,
        accentColor: Colors.orange,
      );
      await _refreshAll();
      return;
    }

    if (widget.onUseVoucher != null) {
      widget.onUseVoucher!(v);
      return;
    }

    // Fallback navigasi langsung jika PromoScreen dibuka secara mandiri
    final cat = v.category.toUpperCase();
    if (cat == 'MAKAN') {
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => FoodMerchantsScreen(initialVoucher: v),
        ),
      );
    } else if (cat == 'TITIP') {
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) =>
              ServiceOrderScreen(serviceType: 'titip', initialVoucher: v),
        ),
      );
    } else if (cat == 'DOMPET') {
      await showTopUpModal(context);
    } else {
      await AppPopupDialog.showInfo(
        context,
        title: 'Gunakan di Layanan Antar',
        message:
            'Buka tab Pesanan (GasRide), ketuk "Lainnya" → "Gunakan Voucher", lalu pilih voucher "${v.title}" (${v.code}).',
        icon: Icons.two_wheeler_rounded,
      );
    }
    if (mounted) await _refreshAll();
  }

  List<VoucherModel> get _myClaimedVouchers {
    return _allActiveVouchers
        .where((v) => _claimStatuses[v.id] == 'claimed')
        .toList();
  }

  List<VoucherModel> get _claimablePromoVouchers {
    return _allActiveVouchers.where((v) {
      final st = _claimStatuses[v.id];
      final isUnclaimed = st == null;
      final isJustClaimedHere = _justClaimedInThisVisit.contains(v.id);
      if (!isUnclaimed && !isJustClaimedHere) return false;
      if (_promoFilter == 'Semua') return true;
      return v.category.toUpperCase() == _promoFilter.toUpperCase();
    }).toList();
  }

  int get _totalRealSavings =>
      _usageHistory.fold<int>(0, (acc, u) => acc + u.savedAmount);

  String _categoryDisplayName(String cat) {
    return switch (cat.toUpperCase()) {
      'ANTAR' => 'GasRide (Antar)',
      'MAKAN' => 'GasMakan',
      'TITIP' => 'GasTitip',
      'DOMPET' => 'Top Up GasPay',
      'EVENT' => 'Semua Layanan Kampus',
      _ => cat,
    };
  }

  IconData _getVoucherCategoryIcon(String cat) {
    switch (cat.toUpperCase()) {
      case 'ANTAR':
        return Icons.two_wheeler_rounded;
      case 'MAKAN':
        return Icons.restaurant_rounded;
      case 'DOMPET':
        return Icons.account_balance_wallet_rounded;
      case 'TITIP':
        return Icons.shopping_bag_rounded;
      default:
        return Icons.discount_rounded;
    }
  }

  Color _getCategoryColor(String cat) {
    return switch (cat.toUpperCase()) {
      'ANTAR' => const Color(0xFF2563EB),
      'MAKAN' => const Color(0xFFFF6B35),
      'TITIP' => const Color(0xFF9333EA),
      'DOMPET' => const Color(0xFF16A34A),
      _ => kPrimaryDeep,
    };
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final tp     = isDark ? Colors.white : const Color(0xFF0F1A02);
    final ts     = isDark ? const Color(0xFF8A9E70) : const Color(0xFF6B7A5A);
    final border = isDark ? kBorderDark : kBorderLight;
    final card   = isDark ? kCardDark : kCardLight;

    return RefreshIndicator(
      onRefresh: _refreshAll,
      color: kPrimaryDeep,
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(
          parent: BouncingScrollPhysics(),
        ),
        slivers: [
          SliverToBoxAdapter(child: _buildHeader(tp, ts, border, card, isDark)),
          SliverToBoxAdapter(child: _buildTabs(tp, ts, border)),

          if (_isLoading)
            const SliverFillRemaining(
              hasScrollBody: false,
              child: Center(
                child: CircularProgressIndicator(color: kPrimaryDeep),
              ),
            )
          else if (_selectedTab == 0) ...[
            SliverToBoxAdapter(child: _buildHeroBanner()),
            SliverToBoxAdapter(
              child: _buildMyVouchersSection(tp, ts, card, border, isDark),
            ),
          ] else if (_selectedTab == 1) ...[
            SliverToBoxAdapter(
              child: _buildPromoFilterPills(tp, ts, card, border),
            ),
            SliverToBoxAdapter(
              child: _buildPromoMenarikContent(tp, ts, card, border, isDark),
            ),
          ] else ...[
            SliverToBoxAdapter(
              child: _buildSavingsSummaryCard(card, border, isDark, tp),
            ),
            SliverToBoxAdapter(
              child: _buildSectionHead(
                'Riwayat Pemakaian',
                '${_usageHistory.length} Catatan',
                tp,
              ),
            ),
            SliverToBoxAdapter(
              child: _buildRiwayatList(tp, ts, card, border, isDark),
            ),
          ],

          const SliverToBoxAdapter(child: SizedBox(height: 36)),
        ],
      ),
    );
  }

  Widget _buildHeader(
    Color tp,
    Color ts,
    Color border,
    Color card,
    bool isDark,
  ) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Promo & Voucher',
                  style: _body(tp, 22, FontWeight.w800, ls: -0.5),
                ),
                const SizedBox(height: 2),
                Text(
                  'Klaim voucher resmi dari Admin lalu pakai saat transaksi',
                  style: _body(ts, 12, FontWeight.w500),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Perbarui voucher',
            onPressed: _refreshAll,
            icon: Icon(Icons.refresh_rounded, color: tp),
          ),
        ],
      ),
    );
  }

  Widget _buildTabs(Color tp, Color ts, Color border) {
    final labels = [
      'Voucher Saya (${_myClaimedVouchers.length})',
      'Promo Menarik',
      'Riwayat',
    ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 4),
      child: Container(
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(
          color: kPrimary.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: border),
        ),
        child: Row(
          children: List.generate(labels.length, (i) {
            final isSel = _selectedTab == i;
            return Expanded(
              child: GestureDetector(
                onTap: () => _switchTab(i),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  decoration: BoxDecoration(
                    color: isSel ? kPrimary : Colors.transparent,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    labels[i],
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: isSel ? kTextOnPrimary : ts,
                      fontSize: 11.5,
                      fontWeight: isSel ? FontWeight.w800 : FontWeight.w600,
                    ),
                  ),
                ),
              ),
            );
          }),
        ),
      ),
    );
  }

  Widget _buildHeroBanner() {
    final claimableCount = _allActiveVouchers
        .where((v) => _claimStatuses[v.id] == null)
        .length;

    return Container(
      margin: const EdgeInsets.fromLTRB(20, 14, 20, 8),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: const Color(0xFF1A1A1A),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: kPrimary.withValues(alpha: 0.35)),
      ),
      child: Row(
        children: [
          Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              color: kPrimary.withValues(alpha: 0.18),
              borderRadius: BorderRadius.circular(14),
            ),
            child: const Icon(
              Icons.local_offer_rounded,
              color: kPrimary,
              size: 26,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  claimableCount > 0
                      ? '$claimableCount Promo Baru Siap Diklaim!'
                      : 'Semua Promo Aktif Sudah Kamu Cek',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 3),
                const Text(
                  'Klaim di tab Promo Menarik, lalu tekan Pakai untuk langsung ke layanannya.',
                  style: TextStyle(
                    color: Color(0xFF94A3B8),
                    fontSize: 11.5,
                    height: 1.35,
                  ),
                ),
              ],
            ),
          ),
          if (claimableCount > 0) ...[
            const SizedBox(width: 8),
            ElevatedButton(
              onPressed: () => _switchTab(1),
              style: ElevatedButton.styleFrom(
                backgroundColor: kPrimary,
                foregroundColor: kTextOnPrimary,
                elevation: 0,
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              child: const Text(
                'Klaim',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildSectionHead(String title, String trailing, Color tp) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 10),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(title, style: _body(tp, 15, FontWeight.w800)),
          Text(trailing, style: _body(kPrimaryDeep, 12, FontWeight.bold)),
        ],
      ),
    );
  }

  // ── TAB 0: Voucher Saya (Hanya yang sudah diklaim user & aktif di Admin) ───
  Widget _buildMyVouchersSection(
    Color tp,
    Color ts,
    Color card,
    Color border,
    bool isDark,
  ) {
    final claimed = _myClaimedVouchers;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildSectionHead(
          'Voucher Saya',
          '${claimed.length} Siap Pakai',
          tp,
        ),
        if (claimed.isEmpty)
          Container(
            margin: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              color: card,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: border),
            ),
            child: Column(
              children: [
                Icon(
                  Icons.confirmation_number_outlined,
                  size: 46,
                  color: ts.withValues(alpha: 0.5),
                ),
                const SizedBox(height: 10),
                Text(
                  'Belum Ada Voucher Diklaim',
                  style: _body(tp, 15, FontWeight.bold),
                ),
                const SizedBox(height: 6),
                Text(
                  'Klaim voucher diskon atau gratis ongkir terlebih dahulu di tab Promo Menarik agar masuk ke sini.',
                  textAlign: TextAlign.center,
                  style: _body(ts, 12, FontWeight.normal, h: 1.4),
                ),
                const SizedBox(height: 14),
                ElevatedButton.icon(
                  onPressed: () => _switchTab(1),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: kPrimary,
                    foregroundColor: kTextOnPrimary,
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  icon: const Icon(Icons.local_offer_rounded, size: 17),
                  label: const Text(
                    'Buka Promo Menarik',
                    style: TextStyle(fontWeight: FontWeight.w800),
                  ),
                ),
              ],
            ),
          )
        else
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Column(
              children: claimed.map((v) {
                final accent = _getCategoryColor(v.category);
                final benefit = VoucherService.formatBenefitSummary(v);
                final minOrderTxt = v.minOrder > 0
                    ? 'Min. transaksi Rp ${WalletService.formatRupiah(v.minOrder)}'
                    : 'Tanpa minimal transaksi';

                return Container(
                  margin: const EdgeInsets.only(bottom: 12),
                  padding: const EdgeInsets.all(15),
                  decoration: BoxDecoration(
                    color: card,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: border),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            width: 44,
                            height: 44,
                            decoration: BoxDecoration(
                              color: accent.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Icon(
                              _getVoucherCategoryIcon(v.category),
                              color: accent,
                              size: 22,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 7,
                                        vertical: 2,
                                      ),
                                      decoration: BoxDecoration(
                                        color: accent.withValues(alpha: 0.14),
                                        borderRadius: BorderRadius.circular(6),
                                      ),
                                      child: Text(
                                        _categoryDisplayName(v.category),
                                        style: TextStyle(
                                          color: accent,
                                          fontSize: 10,
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    Text(
                                      v.code,
                                      style: TextStyle(
                                        color: ts,
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.w700,
                                        fontFamily: 'monospace',
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  v.title,
                                  style: _body(tp, 14, FontWeight.w800),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Text(
                        '$benefit • $minOrderTxt',
                        style: _body(kPrimaryDeep, 12, FontWeight.w700),
                      ),
                      if (v.description.trim().isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          v.description,
                          style: _body(ts, 11.5, FontWeight.normal, h: 1.35),
                        ),
                      ],
                      const SizedBox(height: 12),
                      Divider(height: 1, color: border),
                      const SizedBox(height: 10),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Row(
                            children: [
                              Icon(
                                Icons.schedule_rounded,
                                size: 13,
                                color: ts,
                              ),
                              const SizedBox(width: 4),
                              Text(
                                v.validUntilText,
                                style: _body(ts, 11, FontWeight.w500),
                              ),
                            ],
                          ),
                          ElevatedButton.icon(
                            onPressed: () => _handleUseVoucher(v),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: kPrimary,
                              foregroundColor: kTextOnPrimary,
                              elevation: 0,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 8,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                            ),
                            icon: const Icon(
                              Icons.arrow_forward_rounded,
                              size: 15,
                            ),
                            label: const Text(
                              'Pakai',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                );
              }).toList(),
            ),
          ),
      ],
    );
  }

  // ── TAB 1: Promo Menarik (Klaim dari Voucher Admin -> Abu-abu -> Hilang) ──
  Widget _buildPromoFilterPills(
    Color tp,
    Color ts,
    Color card,
    Color border,
  ) {
    const filters = ['Semua', 'ANTAR', 'MAKAN', 'TITIP', 'DOMPET', 'EVENT'];
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 6),
      child: Row(
        children: filters.map((f) {
          final sel = _promoFilter == f;
          return GestureDetector(
            onTap: () => setState(() => _promoFilter = f),
            child: Container(
              margin: const EdgeInsets.only(right: 8),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              decoration: BoxDecoration(
                color: sel ? kPrimary : card,
                borderRadius: BorderRadius.circular(99),
                border: Border.all(color: sel ? kPrimary : border),
              ),
              child: Text(
                f == 'Semua' ? 'Semua Promo' : f,
                style: TextStyle(
                  color: sel ? kTextOnPrimary : ts,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }

  Widget _buildPromoMenarikContent(
    Color tp,
    Color ts,
    Color card,
    Color border,
    bool isDark,
  ) {
    final promos = _claimablePromoVouchers;
    if (promos.isEmpty) {
      return Container(
        margin: const EdgeInsets.all(20),
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          color: card,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: border),
        ),
        child: Column(
          children: [
            Icon(
              Icons.check_circle_outline_rounded,
              size: 46,
              color: ts.withValues(alpha: 0.5),
            ),
            const SizedBox(height: 10),
            Text(
              'Tidak Ada Promo Baru',
              style: _body(tp, 15, FontWeight.bold),
            ),
            const SizedBox(height: 6),
            Text(
              'Semua voucher aktif untuk kategori ini sudah kamu klaim atau belum tersedia dari Admin. Cek tab Voucher Saya untuk menggunakannya.',
              textAlign: TextAlign.center,
              style: _body(ts, 12, FontWeight.normal, h: 1.4),
            ),
          ],
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
      child: Column(
        children: promos.map((v) {
          final isClaimedJustNow = _justClaimedInThisVisit.contains(v.id);
          final isBusy = _claimingIds.contains(v.id);
          final accent = isClaimedJustNow
              ? Colors.grey
              : _getCategoryColor(v.category);
          final benefit = VoucherService.formatBenefitSummary(v);
          final remainingQuota = v.quota > 0
              ? (v.quota - v.usedCount).clamp(0, v.quota)
              : null;

          return AnimatedOpacity(
            duration: const Duration(milliseconds: 220),
            opacity: isClaimedJustNow ? 0.55 : 1.0,
            child: Container(
              margin: const EdgeInsets.only(bottom: 14),
              decoration: BoxDecoration(
                color: isClaimedJustNow
                    ? (isDark
                          ? const Color(0xFF1F2421)
                          : const Color(0xFFF1F5F9))
                    : card,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(
                  color: isClaimedJustNow
                      ? Colors.grey.withValues(alpha: 0.35)
                      : border,
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: accent.withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            '${v.category} · ${v.code}',
                            style: TextStyle(
                              color: isClaimedJustNow ? Colors.grey : accent,
                              fontSize: 10.5,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        Row(
                          children: [
                            Icon(
                              Icons.access_time_rounded,
                              size: 12,
                              color: ts,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              v.validUntilText,
                              style: _body(ts, 11, FontWeight.w500),
                            ),
                          ],
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          width: 46,
                          height: 46,
                          decoration: BoxDecoration(
                            color: accent.withValues(alpha: 0.15),
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            _getVoucherCategoryIcon(v.category),
                            color: isClaimedJustNow ? Colors.grey : accent,
                            size: 24,
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                v.title,
                                style: _body(
                                  isClaimedJustNow ? Colors.grey : tp,
                                  14,
                                  FontWeight.bold,
                                ),
                              ),
                              const SizedBox(height: 3),
                              Text(
                                benefit,
                                style: _body(
                                  isClaimedJustNow ? Colors.grey : kPrimaryDeep,
                                  12.5,
                                  FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                v.description.isNotEmpty
                                    ? v.description
                                    : 'Berlaku untuk ${_categoryDisplayName(v.category)}',
                                style: _body(ts, 11.5, FontWeight.w400, h: 1.35),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Divider(color: border, height: 1),
                    const SizedBox(height: 10),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Text(
                            '${v.minOrder > 0 ? 'Min. Rp ${WalletService.formatRupiah(v.minOrder)}' : 'Tanpa minimal'}${remainingQuota != null ? ' • Sisa kuota $remainingQuota' : ''}',
                            style: _body(ts, 10.5, FontWeight.w500),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const SizedBox(width: 8),
                        ElevatedButton(
                          onPressed: (isClaimedJustNow || isBusy)
                              ? null
                              : () => _handleClaimVoucher(v),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: isClaimedJustNow
                                ? Colors.grey.shade400
                                : kPrimary,
                            disabledBackgroundColor: Colors.grey.withValues(
                              alpha: 0.3,
                            ),
                            foregroundColor: kTextOnPrimary,
                            disabledForegroundColor: Colors.grey.shade600,
                            elevation: 0,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 8,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                          child: isBusy
                              ? const SizedBox(
                                  width: 14,
                                  height: 14,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.black,
                                  ),
                                )
                              : Text(
                                  isClaimedJustNow
                                      ? 'Sudah Diklaim'
                                      : 'Klaim Voucher',
                                  style: const TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }

  // ── TAB 2: Riwayat & Total Penghematan Kampus 100% Nyata Firestore ────────
  Widget _buildSavingsSummaryCard(
    Color card,
    Color border,
    bool isDark,
    Color tp,
  ) {
    final totalSaved = _totalRealSavings;
    final usedCount = _usageHistory.length;

    return Container(
      margin: const EdgeInsets.fromLTRB(20, 18, 20, 8),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: card,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: border),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: isDark
              ? [const Color(0xFF1C2712), const Color(0xFF141C0A)]
              : [const Color(0xFFF2F8E8), const Color(0xFFFFFFFF)],
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Total Penghematan Kampus',
                style: _body(kPrimaryDeep, 12, FontWeight.bold),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: kPrimary.withValues(alpha: 0.2),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: const Text(
                  'Data Nyata',
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.bold,
                    color: kPrimaryDeep,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            'Rp ${WalletService.formatRupiah(totalSaved)}',
            style: TextStyle(
              color: tp,
              fontSize: 28,
              fontWeight: FontWeight.w900,
              letterSpacing: -0.5,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            usedCount > 0
                ? 'Kamu berhasil menghemat biaya dari $usedCount kali pemakaian voucher nyata.'
                : 'Belum ada pemakaian voucher. Klaim & gunakan voucher untuk mulai berhemat!',
            style: const TextStyle(fontSize: 12, color: Colors.grey),
          ),
        ],
      ),
    );
  }

  Widget _buildRiwayatList(
    Color tp,
    Color ts,
    Color card,
    Color border,
    bool isDark,
  ) {
    if (_usageHistory.isEmpty) {
      return Container(
        margin: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          color: card,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: border),
        ),
        child: Center(
          child: Text(
            'Belum ada riwayat pemakaian voucher.',
            style: _body(ts, 12.5, FontWeight.w500),
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Column(
        children: _usageHistory.map((h) {
          final isUsed = h.status.toLowerCase() == 'terpakai';
          const months = [
            '',
            'Jan',
            'Feb',
            'Mar',
            'Apr',
            'Mei',
            'Jun',
            'Jul',
            'Agu',
            'Sep',
            'Okt',
            'Nov',
            'Des',
          ];
          final dt = h.usedAt;
          final dateLabel =
              '${dt.day} ${months[dt.month]} ${dt.year}, ${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')} WIB';

          return Container(
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: card,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Row(
                      children: [
                        Icon(
                          isUsed
                              ? Icons.check_circle_rounded
                              : Icons.schedule_rounded,
                          size: 16,
                          color: isUsed
                              ? const Color(0xFF2ED573)
                              : Colors.grey,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          '${h.serviceLabel} · ${h.code}',
                          style: _body(ts, 11, FontWeight.w600),
                        ),
                      ],
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: isUsed
                            ? const Color(0xFF2ED573).withValues(alpha: 0.15)
                            : Colors.grey.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        h.status,
                        style: TextStyle(
                          color: isUsed ? const Color(0xFF2ED573) : Colors.grey,
                          fontSize: 10,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(h.title, style: _body(tp, 13, FontWeight.bold)),
                          const SizedBox(height: 2),
                          Text(
                            h.note.isNotEmpty ? h.note : dateLabel,
                            style: _body(ts, 11, FontWeight.w400),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            dateLabel,
                            style: _body(
                              ts.withValues(alpha: 0.75),
                              10,
                              FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      '-Rp ${WalletService.formatRupiah(h.savedAmount)}',
                      style: TextStyle(
                        color: isUsed ? kPrimaryDeep : Colors.grey,
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          );
        }).toList(),
      ),
    );
  }
}
