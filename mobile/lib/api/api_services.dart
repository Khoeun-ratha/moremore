import 'certificates_api.dart';
import 'courses_api.dart';
import 'feedback_api.dart';
import 'games_api.dart';
import 'lessons_api.dart';
import 'progress_api.dart';
import 'quizzes_api.dart';

/// Bundles every resource API. Each talks to Firestore directly as the
/// signed-in Firebase user; firebase/firestore.rules enforce access.
class ApiServices {
  ApiServices()
    : courses = CoursesApi(),
      lessons = LessonsApi(),
      quizzes = QuizzesApi(),
      progress = ProgressApi(),
      certificates = CertificatesApi(),
      feedback = FeedbackApi(),
      games = GamesApi();

  final CoursesApi courses;
  final LessonsApi lessons;
  final QuizzesApi quizzes;
  final ProgressApi progress;
  final CertificatesApi certificates;
  final FeedbackApi feedback;
  final GamesApi games;
}
