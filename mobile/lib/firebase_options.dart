import 'package:firebase_core/firebase_core.dart';

/// Firebase project "more-more-a4ee3", Android app "MoreMore Mobile" (shown to users as Rean+)
/// (com.learningplatform.mobile). Regenerate with
/// `firebase apps:sdkconfig ANDROID 1:322698202485:android:fd42d81a2fabe4bc21573c`.
/// API keys for Firebase clients are identifiers, not secrets: access is
/// enforced by firebase/firestore.rules.
class DefaultFirebaseOptions {
  DefaultFirebaseOptions._();

  static const android = FirebaseOptions(
    apiKey: 'AIzaSyDiWzWwHp_DwmVdpsT2GCBcwZPzIym2CUw',
    appId: '1:322698202485:android:fd42d81a2fabe4bc21573c',
    messagingSenderId: '322698202485',
    projectId: 'more-more-a4ee3',
    storageBucket: 'more-more-a4ee3.firebasestorage.app',
  );

  static FirebaseOptions get currentPlatform => android;
}
