import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:image_picker/image_picker.dart';
import 'package:google_sign_in/google_sign_in.dart';
import '../models/chat_user.dart';

class AuthService {
  final FirebaseAuth _auth = FirebaseAuth.instance;
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final FirebaseStorage _storage = FirebaseStorage.instance;
  final GoogleSignIn _googleSignIn = GoogleSignIn.instance;
  bool _googleInitialized = false;

  CollectionReference<Map<String, dynamic>> get _users =>
      _firestore.collection('users');

  Stream<User?> get authState => _auth.authStateChanges();

  User? get currentUser => _auth.currentUser;

  Future<ChatUser> signUp({
    required String email,
    required String password,
    required String displayName,
  }) async {
    final cred = await _auth.createUserWithEmailAndPassword(
      email: email,
      password: password,
    );

    await cred.user!.updateDisplayName(displayName);

    return _upsertUserProfile(
      user: cred.user!,
      fallbackEmail: email,
      fallbackDisplayName: displayName,
    );
  }

  Future<ChatUser> signIn({
    required String email,
    required String password,
  }) async {
    final cred = await _auth.signInWithEmailAndPassword(
      email: email,
      password: password,
    );

    return _upsertUserProfile(
      user: cred.user!,
      fallbackEmail: email,
    );
  }

  Future<ChatUser> signInWithGoogle() async {
    await _ensureGoogleInitialized();
    if (!_googleSignIn.supportsAuthenticate()) {
      throw FirebaseAuthException(
        code: 'google-sign-in-not-supported',
        message:
            'Google sign-in is not supported on this platform. Use Android, iOS, or Web.',
      );
    }

    try {
      final GoogleSignInAccount googleUser = await _googleSignIn.authenticate();
      final GoogleSignInAuthentication googleAuth = googleUser.authentication;

      if (googleAuth.idToken == null || googleAuth.idToken!.isEmpty) {
        throw FirebaseAuthException(
          code: 'missing-id-token',
          message:
              'Google sign-in did not provide an ID token. Check Firebase Google provider and app SHA settings.',
        );
      }

      final credential = GoogleAuthProvider.credential(
        idToken: googleAuth.idToken,
      );

      final userCredential = await _auth.signInWithCredential(credential);
      final user = userCredential.user;

      if (user == null) {
        throw FirebaseAuthException(
          code: 'google-sign-in-failed',
          message: 'Google sign-in did not return a valid user.',
        );
      }

      return _upsertUserProfile(user: user);
    } on GoogleSignInException catch (e) {
      throw FirebaseAuthException(
        code: e.code.name,
        message: e.description ?? 'Google sign-in failed.',
      );
    }
  }

  Future<void> signOut() async {
    // Google sign-out can fail for email/password users; don't block logout.
    if (_googleInitialized) {
      try {
        await _googleSignIn.signOut();
      } on GoogleSignInException {
        // Ignore and continue with Firebase sign out.
      }
    }
    final uid = _auth.currentUser?.uid;
    if (uid != null) {
      await _users.doc(uid).set({
        'isOnline': false,
        'lastSeen': FieldValue.serverTimestamp(),
        'typingTo': null,
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
    }
    await _auth.signOut();
  }

  Future<void> setPresenceOnline() async {
    final uid = _auth.currentUser?.uid;
    if (uid == null) return;

    await _users.doc(uid).set({
      'isOnline': true,
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  Future<void> setPresenceOffline() async {
    final uid = _auth.currentUser?.uid;
    if (uid == null) return;

    await _users.doc(uid).set({
      'isOnline': false,
      'lastSeen': FieldValue.serverTimestamp(),
      'typingTo': null,
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  Future<ChatUser?> getCurrentChatUser() async {
    final uid = _auth.currentUser?.uid;
    if (uid == null) return null;
    final doc = await _users.doc(uid).get();
    final data = doc.data();
    if (!doc.exists || data == null) return null;
    return ChatUser.fromMap(data, uid);
  }

  Future<bool> isProfileSetupComplete() async {
    final user = await getCurrentChatUser();
    return user?.profileSetupDone ?? false;
  }

  Future<void> completeProfileSetup({
    required String name,
    required String bio,
    required String phoneNumber,
    XFile? imageFile,
  }) async {
    final user = _auth.currentUser;
    if (user == null) {
      throw FirebaseAuthException(
        code: 'not-authenticated',
        message: 'Please log in again.',
      );
    }

    final trimmedName = name.trim();
    if (trimmedName.isEmpty) {
      throw FirebaseException(
        plugin: 'cloud_firestore',
        code: 'invalid-argument',
        message: 'Name is required.',
      );
    }

    String? photoUrl = user.photoURL;
    if (imageFile != null) {
      final bytes = await imageFile.readAsBytes();
      final ref = _storage.ref().child(
          'profile_photos/${user.uid}/${DateTime.now().millisecondsSinceEpoch}.jpg');
      await ref.putData(bytes);
      photoUrl = await ref.getDownloadURL();
    }

    await user.updateDisplayName(trimmedName);
    if (photoUrl != null && photoUrl.isNotEmpty) {
      await user.updatePhotoURL(photoUrl);
    }

    await _users.doc(user.uid).set({
      'uid': user.uid,
      'name': trimmedName,
      'email': user.email ?? '',
      'photoUrl': photoUrl,
      'bio': bio.trim(),
      'phoneNumber': phoneNumber.trim(),
      'isOnline': true,
      'lastSeen': FieldValue.serverTimestamp(),
      'typingTo': null,
      'profileSetupDone': true,
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  Future<ChatUser> _upsertUserProfile({
    required User user,
    String? fallbackEmail,
    String? fallbackDisplayName,
  }) async {
    final email = user.email ?? fallbackEmail ?? '';
    final displayName = user.displayName ?? fallbackDisplayName ?? 'User';
    final fallbackUser = ChatUser(
      uid: user.uid,
      name: displayName,
      email: email,
      photoUrl: user.photoURL,
      isOnline: true,
      lastSeen: DateTime.now(),
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
      profileSetupDone: false,
    );

    try {
      final docRef = _users.doc(user.uid);
      final existingDoc = await docRef.get();
      final existingData = existingDoc.data();
      final createdAt = existingData?['createdAt'] ?? DateTime.now();

      await docRef.set({
        'uid': user.uid,
        'name': displayName,
        'email': email,
        'photoUrl': user.photoURL,
        'bio': existingData?['bio'] ?? '',
        'phoneNumber': existingData?['phoneNumber'] ?? user.phoneNumber ?? '',
        'isOnline': true,
        'lastSeen': FieldValue.serverTimestamp(),
        'fcmToken': existingData?['fcmToken'] ?? '',
        'typingTo': null,
        'profileSetupDone': existingData?['profileSetupDone'] ?? false,
        'createdAt': createdAt,
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));

      final savedDoc = await docRef.get();
      if (savedDoc.exists && savedDoc.data() != null) {
        return ChatUser.fromMap(savedDoc.data()!, user.uid);
      }
    } on FirebaseException {
      // Do not block successful authentication when profile sync fails.
      return fallbackUser;
    }

    return fallbackUser;
  }

  Future<void> _ensureGoogleInitialized() async {
    if (_googleInitialized) return;
    await _googleSignIn.initialize();
    _googleInitialized = true;
  }
}
