import 'package:dio/dio.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/widgets.dart';

import '../l10n/l10n_extension.dart';
import 'firebase_db.dart';

/// Firebase Authentication error codes -> translation keys.
const _authErrors = <String, String>{
  'invalid-credential': 'invalidCredentials',
  'invalid-login-credentials': 'invalidCredentials',
  'wrong-password': 'invalidCredentials',
  'user-not-found': 'invalidCredentials',
  'invalid-email': 'emailInvalid',
  'user-disabled': 'accountDisabled',
  'email-already-in-use': 'emailAlreadyRegistered',
  'weak-password': 'passwordMinLength',
  'too-many-requests': 'tooManyAttempts',
  'requires-recent-login': 'reLoginRequired',
  'network-request-failed': 'couldNotReachServer',
};

/// Turns any error from the data layer into text for the user, in their
/// language where a translation exists.
///
/// Always called from catch blocks — after an `await`, outside any build
/// phase — so this must use `context.trRead`, never `context.tr`
/// (`context.watch` throws when called outside build).
String extractErrorMessage(BuildContext context, Object error) {
  if (error is AppException) {
    final key = error.key;
    return key != null ? context.trRead(key) : error.message;
  }
  if (error is FirebaseAuthException) {
    final key = _authErrors[error.code];
    return context.trRead(key ?? 'somethingWentWrong');
  }
  if (error is FirebaseException) {
    if (error.code == 'unavailable' || error.code == 'deadline-exceeded') {
      return context.trRead('couldNotReachServer');
    }
    if (error.code == 'permission-denied') {
      return context.trRead('permissionDenied');
    }
    return context.trRead('somethingWentWrong');
  }
  if (error is DioException) {
    // Only photo uploads (Cloudinary) still go over plain HTTP.
    if (error.type == DioExceptionType.connectionTimeout ||
        error.type == DioExceptionType.receiveTimeout ||
        error.type == DioExceptionType.sendTimeout ||
        error.type == DioExceptionType.connectionError) {
      return context.trRead('couldNotReachServer');
    }
    final data = error.response?.data;
    if (data is Map && data['error'] is Map) {
      final message = (data['error'] as Map)['message'];
      if (message is String) return message;
    }
    return context.trRead('somethingWentWrong');
  }
  return context.trRead('somethingWentWrong');
}
