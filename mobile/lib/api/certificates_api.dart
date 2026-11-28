import '../models/certificate.dart';
import 'firebase_db.dart';

class CertificatesApi {
  /// The signed-in learner's certificates, newest first.
  Future<List<Certificate>> me() async {
    final certs = await db
        .collection('certificates')
        .where('user_id', isEqualTo: currentUid)
        .get();
    final courses = await db.collection('courses').get();
    final titles = {
      for (final c in courses.docs) asInt(c.data()['id']): c.data()['title'],
    };
    return [
      for (final d in certs.docs)
        if (titles.containsKey(asInt(d.data()['course_id'])))
          Certificate.fromJson({
            'id': d.id,
            'course_id': asInt(d.data()['course_id']),
            'course_title': titles[asInt(d.data()['course_id'])] ?? '',
            'certificate_number': d.data()['certificate_number'] ?? '',
            'issued_at': iso(d.data()['issued_at']),
          }),
    ]..sort((a, b) => b.issuedAt.compareTo(a.issuedAt));
  }
}
