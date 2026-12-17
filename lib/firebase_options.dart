// File generated for Firebase project sadsad-6bd95.
// ignore_for_file: type=lint
import 'package:firebase_core/firebase_core.dart' show FirebaseOptions;
import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, kIsWeb, TargetPlatform;

/// Default [FirebaseOptions] for use with your Firebase apps (`sadsad-6bd95`).
class DefaultFirebaseOptions {
  static FirebaseOptions get currentPlatform {
    if (kIsWeb) {
      return web;
    }
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        return android;
      case TargetPlatform.iOS:
        return ios;
      case TargetPlatform.macOS:
        return macos;
      case TargetPlatform.windows:
        return windows;
      case TargetPlatform.linux:
        throw UnsupportedError(
          'DefaultFirebaseOptions have not been configured for linux - '
          'you can reconfigure this by running the FlutterFire CLI again.',
        );
      default:
        throw UnsupportedError(
          'DefaultFirebaseOptions are not supported for this platform.',
        );
    }
  }

  static const FirebaseOptions web = FirebaseOptions(
    apiKey: 'AIzaSyBN32XbH-8J234woXm3fz_9EpZ6_IpgSEI',
    appId: '1:705519591142:web:e4222a833b56ef118e2527',
    messagingSenderId: '705519591142',
    projectId: 'sadsad-6bd95',
    authDomain: 'sadsad-6bd95.firebaseapp.com',
    storageBucket: 'sadsad-6bd95.firebasestorage.app',
    measurementId: 'G-CNPBVTTZS7',
  );

  static const FirebaseOptions android = FirebaseOptions(
    apiKey: 'AIzaSyBN32XbH-8J234woXm3fz_9EpZ6_IpgSEI',
    appId: '1:705519591142:web:e4222a833b56ef118e2527',
    messagingSenderId: '705519591142',
    projectId: 'sadsad-6bd95',
    storageBucket: 'sadsad-6bd95.firebasestorage.app',
  );

  static const FirebaseOptions ios = FirebaseOptions(
    apiKey: 'AIzaSyBN32XbH-8J234woXm3fz_9EpZ6_IpgSEI',
    appId: '1:705519591142:web:e4222a833b56ef118e2527',
    messagingSenderId: '705519591142',
    projectId: 'sadsad-6bd95',
    storageBucket: 'sadsad-6bd95.firebasestorage.app',
    iosBundleId: 'com.example.gasKampusapp',
  );

  static const FirebaseOptions macos = FirebaseOptions(
    apiKey: 'AIzaSyBN32XbH-8J234woXm3fz_9EpZ6_IpgSEI',
    appId: '1:705519591142:web:e4222a833b56ef118e2527',
    messagingSenderId: '705519591142',
    projectId: 'sadsad-6bd95',
    storageBucket: 'sadsad-6bd95.firebasestorage.app',
    iosBundleId: 'com.example.gasKampusapp',
  );

  static const FirebaseOptions windows = FirebaseOptions(
    apiKey: 'AIzaSyBN32XbH-8J234woXm3fz_9EpZ6_IpgSEI',
    appId: '1:705519591142:web:e4222a833b56ef118e2527',
    messagingSenderId: '705519591142',
    projectId: 'sadsad-6bd95',
    authDomain: 'sadsad-6bd95.firebaseapp.com',
    storageBucket: 'sadsad-6bd95.firebasestorage.app',
    measurementId: 'G-CNPBVTTZS7',
  );
}
