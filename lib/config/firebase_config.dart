import 'package:firebase_core/firebase_core.dart';

class FirebaseConfig {
  static Future<FirebaseApp> initialize() async {
    return Firebase.initializeApp(
      options: const FirebaseOptions(
        apiKey: 'AIzaSyBtpqFG2GBJkLC5MvzK2oGqwFF7KRgNUpQ',
        appId: '1:619230438011:android:b37377d95bf6442c1cb8de',
        messagingSenderId: '619230438011',
        projectId: 'flutter-chat-app-94f2a',
        storageBucket: 'flutter-chat-app-94f2a.firebasestorage.app',
        authDomain: 'flutter-chat-app-94f2a.firebaseapp.com',
      ),
    );
  }
}
