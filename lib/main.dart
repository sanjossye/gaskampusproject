import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'screens/admin_pages/admin_home_screen.dart';
import 'screens/driver_pages/home/driver_home_screen.dart';
import 'screens/driver_umum_pages/driver_umum_home_screen.dart';
import 'screens/main_pages/home_screen.dart';
import 'screens/main_pages/jadwal_kuliah_screen.dart';
import 'screens/main_pages/service_order_screen.dart';
import 'screens/merchant_pages/merchant_home_screen.dart';
import 'screens/onboarding_screen.dart';
import 'services/fare_pricing_service.dart';
import 'services/form_draft_store.dart';
import 'services/seed_services.dart';
import 'services/zone_service.dart';
import 'firebase_options.dart';

// Ubah ke false setelah selesai tes Firestore
const bool kTestFirestore = false;

// Notifier global untuk kontrol Dark Mode dan Light Mode di seluruh aplikasi
final ValueNotifier<ThemeMode> themeNotifier =
ValueNotifier<ThemeMode>(ThemeMode.system);

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(
    options: DefaultFirebaseOptions.currentPlatform,
  );
  if (kIsWeb) {
    // Simpan sesi login lokal di browser agar user tidak perlu login ulang saat reload/buka ulang.
    try {
      await FirebaseAuth.instance.setPersistence(Persistence.LOCAL);
    } catch (_) {}
    // Hindari hang/timeout WebChannel Firestore pada Chrome Windows
    // (yang memicu TimeoutException 30 detik saat daftar/login/transaksi).
    FirebaseFirestore.instance.settings = const Settings(
      persistenceEnabled: false,
      webExperimentalForceLongPolling: true,
    );
  }
  FarePricingService.init();
  // Pre-warm zona kampus & aturan dispatch agar pemesanan pertama langsung akurat
  ZoneService.loadZones();
  ZoneService.loadDispatchConfig();
  runApp(const GasKampusApp());
}

class GasKampusApp extends StatelessWidget {
  const GasKampusApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: themeNotifier,
      builder: (context, currentMode, _) {
        return MaterialApp(
          title: 'GasKampus',
          debugShowCheckedModeBanner: false,
          theme: ThemeData(
            brightness: Brightness.light,
            textTheme: GoogleFonts.interTextTheme(),
            colorScheme: ColorScheme.fromSeed(
              seedColor: const Color(0xFFC0F637),
              brightness: Brightness.light,
            ),
            scaffoldBackgroundColor: const Color(0xFFF7F8F5),
            useMaterial3: true,
          ),
          darkTheme: ThemeData(
            brightness: Brightness.dark,
            textTheme: GoogleFonts.interTextTheme(ThemeData.dark().textTheme),
            colorScheme: ColorScheme.fromSeed(
              seedColor: const Color(0xFFC0F637),
              brightness: Brightness.dark,
            ),
            scaffoldBackgroundColor: const Color(0xFF0F172A),
            useMaterial3: true,
          ),
          themeMode: currentMode,
          home: kTestFirestore
              ? const FirestoreTestPage()
              : const _AuthSessionGate(),
        );
      },
    );
  }
}

/// Gerbang sesi login otomatis: jika user sudah login sebelumnya di perangkat ini,
/// langsung arahkan ke beranda sesuai role tanpa perlu login ulang.
class _AuthSessionGate extends StatefulWidget {
  const _AuthSessionGate();

  @override
  State<_AuthSessionGate> createState() => _AuthSessionGateState();
}

class _AuthSessionGateState extends State<_AuthSessionGate> {
  Widget? _resolvedHome;

  @override
  void initState() {
    super.initState();
    _restoreSession();
  }

  Future<void> _restoreSession() async {
    try {
      User? user = FirebaseAuth.instance.currentUser;
      user ??= await FirebaseAuth.instance
          .authStateChanges()
          .first
          .timeout(const Duration(seconds: 3), onTimeout: () => null);

      if (user == null) {
        // Seeding otomatis saat aplikasi pertama kali berjalan:
        // isi zona, voucher Mahasiswa Baru (MABAGAS), driver 1 zona (driverm3),
        // dan jadwal kuliah hari ini (waktu saat ini + 20 menit) untuk NIM 241402011.
        try {
          await SeedService()
              .ensureStartupDemoSeed()
              .timeout(const Duration(seconds: 12));
        } catch (_) {}
        if (mounted) setState(() => _resolvedHome = const OnboardingWrapper());
        return;
      }

      StudentScheduleStore.ensureOwner(user.uid);
      SessionOrderStore.ensureOwner(user.uid);
      FormDraftStore.ensureOwner(user.uid);

      // Sinkronkan jadwal hari ini (NIM 241402011 + driver 1 zona) & voucher default tanpa logout
      try {
        await SeedService()
            .ensureStartupDemoSeed()
            .timeout(const Duration(seconds: 6));
      } catch (_) {}

      final snap = await FirebaseFirestore.instance
          .collection('users')
          .doc(user.uid)
          .get()
          .timeout(const Duration(seconds: 6));

      if (!snap.exists) {
        if (mounted) setState(() => _resolvedHome = const OnboardingWrapper());
        return;
      }

      final role = (snap.data()?['role'] ?? 'mahasiswa').toString();
      final Widget target = switch (role) {
        'driver_kampus' => const DriverHomeScreen(),
        'driver_umum' => const DriverUmumHomeScreen(),
        'merchant' => const MerchantHomeScreen(),
        'admin' => const AdminHomeScreen(),
        _ => const HomeScreen(),
      };
      if (mounted) setState(() => _resolvedHome = target);
    } catch (_) {
      if (mounted) setState(() => _resolvedHome = const OnboardingWrapper());
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_resolvedHome != null) return _resolvedHome!;
    return const Scaffold(
      backgroundColor: Color(0xFF1D2210),
      body: Center(
        child: CircularProgressIndicator(
          color: Color(0xFFC0F637),
          strokeWidth: 2.6,
        ),
      ),
    );
  }
}

// Halaman sementara untuk tes koneksi Firestore (hapus setelah selesai tes)
class FirestoreTestPage extends StatefulWidget {
  const FirestoreTestPage({super.key});

  @override
  State<FirestoreTestPage> createState() => _FirestoreTestPageState();
}

class _FirestoreTestPageState extends State<FirestoreTestPage> {
  String _status = 'Belum ada tes';
  bool _loading = false;

  Future<void> _tesFirestore() async {
    setState(() {
      _loading = true;
      _status = 'Mengirim...';
    });
    try {
      await FirebaseFirestore.instance.collection('test').add({
        'pesan': 'halo firebase',
        'waktu': DateTime.now().toIso8601String(),
      });
      setState(() => _status = 'Berhasil! Cek di Firebase Console.');
    } catch (e) {
      setState(() => _status = 'Gagal: $e');
    } finally {
      setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Tes Firestore')),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ElevatedButton(
                onPressed: _loading ? null : _tesFirestore,
                child: const Text('Tes Firestore'),
              ),
              const SizedBox(height: 16),
              Text(_status, textAlign: TextAlign.center),
            ],
          ),
        ),
      ),
    );
  }
}