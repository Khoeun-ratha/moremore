import 'package:cloud_firestore/cloud_firestore.dart';

import '../models/feedback.dart';
import 'firebase_db.dart';

class FeedbackApi {
  Future<FeedbackItem> submit({
    required FeedbackType type,
    required String subject,
    required String message,
  }) async {
    final data = {
      'user_id': currentUid,
      'type': feedbackTypeToJson(type),
      'subject': subject,
      'message': message,
      'status': 'new',
      'created_at': FieldValue.serverTimestamp(),
    };
    final ref = await db.collection('feedback').add(data);
    return FeedbackItem.fromJson({
      ...data,
      'id': ref.id,
      'created_at': DateTime.now().toUtc().toIso8601String(),
    });
  }

  Future<List<FeedbackItem>> mine() async {
    final snap = await db
        .collection('feedback')
        .where('user_id', isEqualTo: currentUid)
        .get();
    return [
      for (final d in snap.docs)
        FeedbackItem.fromJson({
          'id': d.id,
          'type': d.data()['type'] ?? 'feedback',
          'subject': d.data()['subject'] ?? '',
          'message': d.data()['message'] ?? '',
          'status': d.data()['status'] ?? 'new',
          'created_at': iso(d.data()['created_at']),
        }),
    ]..sort((a, b) => b.createdAt.compareTo(a.createdAt));
  }
}
