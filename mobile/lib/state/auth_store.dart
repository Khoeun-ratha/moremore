import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:dio/dio.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';

import '../api/firebase_db.dart';
import '../config.dart';
import '../models/user.dart';

/// Thrown by [AuthStore.register] when the account was created successfully
/// but loading it right afterwards failed — a distinct case from
/// registration itself failing, since the account genuinely exists.
class RegisteredButLoginFailedException implements Exception {
  const RegisteredButLoginFailedException();
}

/// Holds the current session and drives auth calls through Firebase
/// Authentication; the profile lives in Firestore at `users/{uid}` and
/// `phones/{phone}` maps a phone number to its account (unique, and what
/// lets people sign in with a phone number). Mirrors admin/src/stores/auth.ts.
class AuthStore extends ChangeNotifier {
  AppUser? user;
  bool _restoring = true;

  bool get isAuthenticated => firebaseAuth.currentUser != null && user != null;
  bool get isRestoring => _restoring;

  DocumentReference<Map<String, dynamic>> _profileRef(String uid) =>
      db.collection('users').doc(uid);

  static AppUser _toUser(Map<String, dynamic> data) => AppUser.fromJson({
    'id': data['id'],
    'email': data['email'] ?? '',
    'phone': data['phone'],
    'full_name': data['full_name'] ?? '',
    'gender': data['gender'],
    'avatar_url': data['avatar_url'],
    'role': data['role'] ?? 'user',
    'is_active': data['is_active'] != false,
    'created_at': iso(data['created_at']),
  });

  /// Email for a sign-in [identifier] that may be an email or a phone number.
  /// Null when no account uses that phone number.
  Future<String?> _emailFor(String identifier) async {
    final id = identifier.trim();
    if (id.contains('@')) return id;
    if (id.isEmpty || id.contains('/')) return null;
    final phone = await db.collection('phones').doc(id).get();
    return phone.data()?['email'] as String?;
  }

  /// [identifier] may be either the account's email address or phone number.
  Future<void> login(String identifier, String password) async {
    final email = await _emailFor(identifier);
    if (email == null) {
      throw const AppException(
        'Incorrect email/phone or password',
        key: 'invalidCredentials',
      );
    }
    await firebaseAuth.signInWithEmailAndPassword(
      email: email,
      password: password,
    );
    await _loadProfileOrSignOut();
  }

  /// Loads the signed-in account's profile; signs out (and says why) when
  /// it is missing or deactivated, since the rules would deny everything.
  Future<void> _loadProfileOrSignOut() async {
    await fetchCurrentUser();
    final profile = user;
    if (profile == null) {
      await logout();
      throw const AppException('This account no longer exists');
    }
    if (!profile.isActive) {
      await logout();
      throw const AppException(
        'Account is disabled',
        key: 'accountDisabled',
      );
    }
    await _syncEmail();
  }

  /// After a confirmed email change (see [updateProfile]) the sign-in email
  /// differs from the profile's copy; bring the profile in line.
  Future<void> _syncEmail() async {
    final authEmail = firebaseAuth.currentUser?.email;
    final profile = user;
    if (authEmail == null || profile == null || authEmail == profile.email) {
      return;
    }
    try {
      await _profileRef(profile.id).update({'email': authEmail});
      await fetchCurrentUser();
    } catch (_) {
      // Not critical: retried on the next sign-in.
    }
  }

  Future<void> register(
    String email,
    String phone,
    String password,
    String fullName,
  ) async {
    phone = phone.trim();
    if ((await db.collection('phones').doc(phone).get()).exists) {
      throw const AppException(
        'Phone number already registered',
        key: 'phoneAlreadyRegistered',
      );
    }
    final credential = await firebaseAuth.createUserWithEmailAndPassword(
      email: email.trim(),
      password: password,
    );
    final account = credential.user!;
    try {
      // One batch, so the phone is claimed exactly when the profile exists
      // (the rules check both together).
      final batch = db.batch()
        ..set(db.collection('phones').doc(phone), {
          'uid': account.uid,
          'email': account.email,
        })
        ..set(_profileRef(account.uid), {
          'id': account.uid,
          'email': account.email,
          'phone': phone,
          'full_name': fullName.trim(),
          'role': 'user',
          'is_active': true,
          'gender': null,
          'avatar_url': null,
          'created_at': FieldValue.serverTimestamp(),
        });
      await batch.commit();
    } catch (e) {
      // Don't leave a sign-in with no profile behind (it could never be
      // used, and would block this email from registering again).
      try {
        await account.delete();
      } catch (_) {}
      await firebaseAuth.signOut();
      rethrow;
    }
    try {
      await fetchCurrentUser();
      if (user == null) throw StateError('Profile not readable yet');
    } catch (_) {
      throw const RegisteredButLoginFailedException();
    }
  }

  Future<void> fetchCurrentUser() async {
    final uid = firebaseAuth.currentUser?.uid;
    if (uid == null) {
      user = null;
    } else {
      final snap = await _profileRef(uid).get();
      final data = snap.data();
      user = data == null ? null : _toUser(data);
    }
    notifyListeners();
  }

  /// Saves the profile. Changing the email doesn't happen right away: Firebase
  /// emails a confirmation link to the new address and the change applies
  /// once it is clicked. Returns true when such a link was sent.
  Future<bool> updateProfile({
    required String fullName,
    required String email,
    String? phone,
    Gender? gender,
  }) async {
    final profile = user;
    final account = firebaseAuth.currentUser;
    if (profile == null || account == null) {
      throw const AppException('Not signed in');
    }
    final newPhone = phone?.trim() ?? '';
    final batch = db.batch();
    final updates = <String, Object?>{
      'full_name': fullName.trim(),
      'gender': gender == null ? null : genderToJson(gender),
    };
    if (newPhone.isNotEmpty && newPhone != profile.phone) {
      final taken = await db.collection('phones').doc(newPhone).get();
      if (taken.exists && taken.data()?['uid'] != profile.id) {
        throw const AppException(
          'Phone number already registered',
          key: 'phoneAlreadyRegistered',
        );
      }
      batch.set(db.collection('phones').doc(newPhone), {
        'uid': profile.id,
        'email': account.email,
      });
      final oldPhone = profile.phone;
      if (oldPhone != null && oldPhone.isNotEmpty) {
        batch.delete(db.collection('phones').doc(oldPhone));
      }
      updates['phone'] = newPhone;
    }
    batch.update(_profileRef(profile.id), updates);
    await batch.commit();

    var verificationSent = false;
    final newEmail = email.trim();
    if (newEmail.isNotEmpty &&
        newEmail.toLowerCase() != (account.email ?? '').toLowerCase()) {
      await account.verifyBeforeUpdateEmail(newEmail);
      verificationSent = true;
    }
    await fetchCurrentUser();
    return verificationSent;
  }

  /// Firebase Storage needs the paid plan, so photos go to Cloudinary's free
  /// tier with an unsigned upload preset (same as the admin panel), when the
  /// app was built with CLOUDINARY_CLOUD_NAME / CLOUDINARY_UPLOAD_PRESET.
  Future<void> updateAvatar(String filePath) async {
    final profile = user;
    if (profile == null) throw const AppException('Not signed in');
    if (!AppConfig.cloudinaryConfigured) {
      throw const AppException(
        'Photo upload is not available yet',
        key: 'avatarUploadUnavailable',
      );
    }
    final response = await Dio().post<Map<String, dynamic>>(
      'https://api.cloudinary.com/v1_1/${AppConfig.cloudinaryCloudName}/image/upload',
      data: FormData.fromMap({
        'file': await MultipartFile.fromFile(
          filePath,
          filename: filePath.split(RegExp(r'[\\/]')).last,
        ),
        'upload_preset': AppConfig.cloudinaryUploadPreset,
        'folder': 'moremore/avatars',
      }),
    );
    final url = response.data?['secure_url'] as String?;
    if (url == null) throw const AppException('Upload failed');
    await _profileRef(profile.id).update({'avatar_url': url});
    await fetchCurrentUser();
  }

  Future<void> changePassword(
    String currentPassword,
    String newPassword,
  ) async {
    final account = firebaseAuth.currentUser;
    final email = account?.email;
    if (account == null || email == null) {
      throw const AppException('Not signed in');
    }
    try {
      await account.reauthenticateWithCredential(
        EmailAuthProvider.credential(email: email, password: currentPassword),
      );
    } on FirebaseAuthException catch (e) {
      if (const [
        'wrong-password',
        'invalid-credential',
        'invalid-login-credentials',
      ].contains(e.code)) {
        throw const AppException(
          'Current password is incorrect',
          key: 'currentPasswordIncorrect',
        );
      }
      rethrow;
    }
    await account.updatePassword(newPassword);
  }

  /// Emails a password-reset link to the account behind [identifier] (email
  /// or phone). Succeeds silently for unknown accounts, so it can't be used
  /// to find out who is registered.
  Future<void> sendPasswordReset(String identifier) async {
    final email = await _emailFor(identifier);
    if (email == null) return;
    try {
      await firebaseAuth.sendPasswordResetEmail(email: email);
    } on FirebaseAuthException catch (e) {
      if (e.code == 'user-not-found') return;
      rethrow;
    }
  }

  Future<void> logout() async {
    user = null;
    await firebaseAuth.signOut();
    notifyListeners();
  }

  /// Restores the session Firebase kept from the last launch.
  Future<void> restoreSession() async {
    try {
      final account = await firebaseAuth.authStateChanges().first;
      if (account != null) {
        try {
          await _loadProfileOrSignOut();
        } on AppException {
          // Missing or deactivated: already signed out.
        } catch (e) {
          debugPrint('[auth] restore failed: $e');
          // Offline: show the login screen for now but keep the Firebase
          // session, so the next launch can still restore it.
          user = null;
        }
      }
    } finally {
      _restoring = false;
      notifyListeners();
    }
  }
}
