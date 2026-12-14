import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:parishrecord/models/user.dart';

class AuthService {
  static const Duration _timeout = Duration(seconds: 12);

  final FirebaseAuth _auth = FirebaseAuth.instance;
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  // Get current user
  User? get currentUser => _auth.currentUser;

  // Auth state changes
  Stream<User?> get authStateChanges => _auth.authStateChanges();

  // Sign in with email and password
  Future<UserCredential> signInWithEmailAndPassword(
    String email,
    String password,
  ) async {
    try {
      UserCredential userCredential = await _auth.signInWithEmailAndPassword(
        email: email,
        password: password,
      );
      return userCredential;
    } catch (e) {
      rethrow;
    }
  }

  // Register with email and password
  Future<UserCredential> registerWithEmailAndPassword(
    String email,
    String password,
    String displayName,
    String barangay,
  ) async {
    try {
      UserCredential userCredential = await _auth
          .createUserWithEmailAndPassword(email: email, password: password);

      // Update user display name
      await userCredential.user?.updateDisplayName(displayName);

      // Note: Email verification is now handled via EmailJS in the UI layer
      // The register screen generates a code and calls VerificationService

      // Create user document in Firestore
      await _createUserDocument(userCredential.user!, displayName, barangay);

      return userCredential;
    } catch (e) {
      rethrow;
    }
  }

  // Google Sign-In not used in this app

  // Create user document in Firestore
  Future<void> _createUserDocument(
    User user,
    String displayName,
    String barangay,
  ) async {
    await _firestore.collection('users').doc(user.uid).set({
      'uid': user.uid,
      'email': user.email,
      'displayName': displayName,
      'photoURL': user.photoURL,
      'createdAt': FieldValue.serverTimestamp(),
      'lastLogin': FieldValue.serverTimestamp(),
      'emailVerified':
          false, // Will be set to true after EmailJS code verification
      'role': 'parishioner', // Default role for self-registered users
      'barangay': barangay,
    }, SetOptions(merge: true));
  }

  // Check if email is verified (using Firestore field set by EmailJS verification)
  Future<bool> isEmailVerified(String uid) async {
    final doc = await _firestore.collection('users').doc(uid).get();
    return doc.data()?['verificationCodeVerified'] ?? false;
  }

  // Note: Email verification is now handled via EmailJS through VerificationService
  // This method is kept for backward compatibility but does nothing
  @Deprecated('Use VerificationService instead')
  Future<void> sendEmailVerification() async {
    // Email verification is now done via EmailJS backend
    // See VerificationService.sendVerificationEmail()
  }

  // Reload user to get latest emailVerified status
  Future<void> reloadUser() async {
    await _auth.currentUser?.reload();
  }

  // Sign out
  Future<void> signOut() async {
    await _auth.signOut();
  }

  // Get user data
  Future<AppUser?> getUserData(String uid) async {
    try {
      DocumentSnapshot doc = await _firestore
          .collection('users')
          .doc(uid)
          .get()
          .timeout(
            _timeout,
            onTimeout: () => throw Exception('User profile lookup timed out'),
          );
      if (doc.exists) {
        return AppUser.fromMap(doc.data() as Map<String, dynamic>);
      }
      return null;
    } catch (e) {
      rethrow;
    }
  }

  // Update user profile
  Future<void> updateProfile({
    required String uid,
    String? displayName,
    String? photoURL,
  }) async {
    try {
      Map<String, dynamic> data = {};
      if (displayName != null) data['displayName'] = displayName;
      if (photoURL != null) data['photoURL'] = photoURL;

      await _firestore.collection('users').doc(uid).update(data);

      // Update auth user profile
      await _auth.currentUser?.updateDisplayName(displayName);
      if (photoURL != null) {
        await _auth.currentUser?.updatePhotoURL(photoURL);
      }
    } catch (e) {
      rethrow;
    }
  }

  // Send password reset email
  Future<void> sendPasswordResetEmail(String email) async {
    try {
      await _auth.sendPasswordResetEmail(email: email);
    } catch (e) {
      rethrow;
    }
  }

  // Delete account
  Future<void> deleteAccount() async {
    try {
      await _firestore.collection('users').doc(_auth.currentUser?.uid).delete();
      await _auth.currentUser?.delete();
    } catch (e) {
      rethrow;
    }
  }
}
