import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../api/api_error.dart';
import '../../api/api_services.dart';
import '../../l10n/l10n_extension.dart';
import '../../models/course.dart';
import '../../theme/app_theme.dart';
import '../../widgets/course_card.dart';
import '../../widgets/error_view.dart';
import '../../widgets/skeleton.dart';

class CourseListScreen extends StatefulWidget {
  const CourseListScreen({super.key});

  @override
  State<CourseListScreen> createState() => _CourseListScreenState();
}

class _CourseListScreenState extends State<CourseListScreen> {
  final _searchController = TextEditingController();
  final _courses = <Course>[];
  List<String> _categories = const [];
  String? _category;
  int _page = 1;
  bool _hasMore = false;
  bool _loading = true;
  bool _loadingMore = false;
  bool _loadMoreFailed = false;
  int _requestId = 0;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
    _loadCategories();
  }

  /// The API has no categories endpoint, so the filter chips are derived from
  /// one large page of the catalog. Best-effort: without it the list still
  /// works, just unfiltered.
  Future<void> _loadCategories() async {
    try {
      final result = await context.read<ApiServices>().courses.list(
        pageSize: 100,
      );
      final categories =
          result.items
              .map((c) => c.category.trim())
              .where((c) => c.isNotEmpty)
              .toSet()
              .toList()
            ..sort();
      if (mounted) setState(() => _categories = categories);
    } catch (_) {}
  }

  void _selectCategory(String? category) {
    if (category == _category) return;
    setState(() => _category = category);
    _load();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _load({bool reset = true}) async {
    // Only the newest request may write results: a slow earlier search
    // finishing last must not replace the results of the latest one.
    final requestId = ++_requestId;
    setState(() {
      _loadMoreFailed = false;
      if (reset) {
        _loading = true;
        _page = 1;
      } else {
        _loadingMore = true;
      }
      _error = null;
    });
    try {
      final api = context.read<ApiServices>().courses;
      final result = await api.list(
        q: _searchController.text.trim(),
        category: _category,
        page: _page,
      );
      if (!mounted || requestId != _requestId) return;
      setState(() {
        if (reset) {
          _courses
            ..clear()
            ..addAll(result.items);
        } else {
          _courses.addAll(result.items);
        }
        _hasMore = result.hasMore;
      });
    } catch (e) {
      if (!mounted || requestId != _requestId) return;
      if (reset) {
        setState(() => _error = extractErrorMessage(context, e));
      } else {
        // Keep what's already listed; offer a retry row instead of
        // replacing the whole list with an error page.
        _page -= 1;
        setState(() => _loadMoreFailed = true);
      }
    } finally {
      if (mounted && requestId == _requestId) {
        setState(() {
          _loading = false;
          _loadingMore = false;
        });
      }
    }
  }

  Future<void> _loadMore() async {
    if (_loadingMore) return;
    _page += 1;
    await _load(reset: false);
  }

  @override
  Widget build(BuildContext context) {
    final tr = context.tr;
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('coursesTitle')),
        bottom: PreferredSize(
          preferredSize: Size.fromHeight(_categories.isEmpty ? 60 : 108),
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                child: ValueListenableBuilder<TextEditingValue>(
                  valueListenable: _searchController,
                  builder: (context, value, _) => TextField(
                    controller: _searchController,
                    decoration: InputDecoration(
                      hintText: tr('searchCourses'),
                      prefixIcon: const Icon(Icons.search),
                      suffixIcon: value.text.isEmpty
                          ? null
                          : IconButton(
                              icon: const Icon(Icons.close_rounded),
                              onPressed: () {
                                _searchController.clear();
                                _load();
                              },
                            ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(24),
                      ),
                      isDense: true,
                      filled: true,
                    ),
                    textInputAction: TextInputAction.search,
                    onSubmitted: (_) => _load(),
                  ),
                ),
              ),
              if (_categories.isNotEmpty) _buildCategoryChips(),
            ],
          ),
        ),
      ),
      body: AnimatedSwitcher(
        duration: AppMotion.fast,
        switchInCurve: AppMotion.curve,
        switchOutCurve: AppMotion.curve,
        child: _buildBody(),
      ),
    );
  }

  Widget _buildCategoryChips() {
    final options = <String?>[null, ..._categories];
    return SizedBox(
      height: 48,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        itemCount: options.length,
        separatorBuilder: (context, index) => const SizedBox(width: 8),
        itemBuilder: (context, index) {
          final category = options[index];
          final selected = category == _category;
          return ChoiceChip(
            label: Text(category ?? context.tr('allCategories')),
            selected: selected,
            showCheckmark: false,
            onSelected: (_) => _selectCategory(category),
            labelStyle: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: selected ? Colors.white : AppColors.textSecondary,
            ),
            selectedColor: AppColors.primary,
            backgroundColor: AppColors.surface.withValues(alpha: 0.85),
            side: BorderSide(
              color: selected ? AppColors.primary : AppColors.border,
            ),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 6),
          );
        },
      ),
    );
  }

  Widget _buildBody() {
    if (_loading) {
      return const SkeletonList(
        children: [
          CourseCardSkeleton(),
          CourseCardSkeleton(),
          CourseCardSkeleton(),
          CourseCardSkeleton(),
          CourseCardSkeleton(),
        ],
      );
    }
    if (_error != null) return ErrorView(message: _error!, onRetry: _load);
    if (_courses.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.search_off_rounded,
              size: 44,
              color: AppColors.textMuted,
            ),
            const SizedBox(height: 12),
            Text(
              context.tr('noCoursesFound'),
              style: const TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: AppColors.textSecondary,
              ),
            ),
          ],
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: _load,
      child: ListView.separated(
        padding: const EdgeInsets.all(16),
        itemCount: _courses.length + (_hasMore ? 1 : 0),
        separatorBuilder: (context, index) => const SizedBox(height: 10),
        itemBuilder: (context, index) {
          if (index >= _courses.length) {
            if (_loadMoreFailed) {
              return TextButton.icon(
                onPressed: _loadMore,
                icon: const Icon(Icons.refresh),
                label: Text(context.tr('couldNotLoadMore')),
              );
            }
            if (!_loadingMore) {
              WidgetsBinding.instance.addPostFrameCallback((_) => _loadMore());
            }
            return const Padding(
              padding: EdgeInsets.symmetric(vertical: 16),
              child: Center(child: CircularProgressIndicator()),
            );
          }
          final course = _courses[index];
          return CourseCard(
            course: course,
            onTap: () => context.push('/courses/${course.id}'),
          );
        },
      ),
    );
  }
}
