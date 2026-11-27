class CourseProgress {
  final int courseId;
  final String courseTitle;
  final int totalLessons;
  final int completedLessons;
  final double percentage;

  CourseProgress({
    required this.courseId,
    required this.courseTitle,
    required this.totalLessons,
    required this.completedLessons,
    required this.percentage,
  });

  factory CourseProgress.fromJson(Map<String, dynamic> json) => CourseProgress(
    courseId: json['course_id'] as int,
    courseTitle: json['course_title'] as String,
    totalLessons: json['total_lessons'] as int,
    completedLessons: json['completed_lessons'] as int,
    percentage: (json['percentage'] as num).toDouble(),
  );
}

class OverallProgress {
  final List<CourseProgress> courses;
  final double overallPercentage;

  OverallProgress({required this.courses, required this.overallPercentage});

  /// Completion across only the courses the learner has started — what
  /// "my progress" means to a learner. [overallPercentage] instead spans the
  /// whole catalog, so one finished course out of 30 would read as ~3%.
  double get enrolledPercentage {
    final started = courses.where((c) => c.completedLessons > 0);
    final total = started.fold<int>(0, (sum, c) => sum + c.totalLessons);
    if (total == 0) return 0;
    final done = started.fold<int>(0, (sum, c) => sum + c.completedLessons);
    return done / total * 100;
  }

  factory OverallProgress.fromJson(Map<String, dynamic> json) =>
      OverallProgress(
        courses: (json['courses'] as List)
            .map((e) => CourseProgress.fromJson(e as Map<String, dynamic>))
            .toList(),
        overallPercentage: (json['overall_percentage'] as num).toDouble(),
      );
}
