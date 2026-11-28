import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../api/api_error.dart';
import '../../api/api_services.dart';
import '../../l10n/l10n_extension.dart';
import '../../models/game.dart';
import '../../state/auth_store.dart';
import '../../theme/app_theme.dart';
import '../../widgets/error_view.dart';
import '../../widgets/skeleton.dart';
import 'game_home_screen.dart' show LeaderboardRow;

/// Every player's best round, ranked by points: all time, or just today's
/// Daily Challenge.
class LeaderboardScreen extends StatelessWidget {
  const LeaderboardScreen({super.key, this.showToday = false});

  /// Open on the "Today" tab.
  final bool showToday;

  @override
  Widget build(BuildContext context) {
    final tr = context.tr;
    return DefaultTabController(
      length: 2,
      initialIndex: showToday ? 1 : 0,
      child: Scaffold(
        appBar: AppBar(
          title: Text(tr('leaderboardTitle')),
          bottom: TabBar(
            labelColor: AppColors.primaryHigh,
            unselectedLabelColor: AppColors.textSecondary,
            indicatorColor: AppColors.primary,
            dividerColor: AppColors.border,
            tabs: [
              Tab(text: tr('allTimeTab')),
              Tab(text: tr('todayTab')),
            ],
          ),
        ),
        body: const SafeArea(
          child: TabBarView(
            children: [_Board(daily: false), _Board(daily: true)],
          ),
        ),
      ),
    );
  }
}

class _Board extends StatefulWidget {
  const _Board({required this.daily});

  final bool daily;

  @override
  State<_Board> createState() => _BoardState();
}

class _BoardState extends State<_Board> with AutomaticKeepAliveClientMixin {
  List<LeaderboardEntry>? _entries;
  bool _loading = true;
  String? _error;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = _entries == null;
      _error = null;
    });
    try {
      final entries = await context.read<ApiServices>().games.leaderboard(
        limit: 50,
        daily: widget.daily,
      );
      if (mounted) setState(() => _entries = entries);
    } catch (e) {
      if (mounted) setState(() => _error = extractErrorMessage(context, e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final tr = context.tr;
    if (_loading) {
      return const SkeletonList(
        children: [
          SkeletonCard(height: 60, child: SizedBox.expand()),
          SizedBox(height: 8),
          SkeletonCard(height: 60, child: SizedBox.expand()),
          SizedBox(height: 8),
          SkeletonCard(height: 60, child: SizedBox.expand()),
        ],
      );
    }
    if (_error != null) return ErrorView(message: _error!, onRetry: _load);
    final entries = _entries!;
    final myUserId = context.watch<AuthStore>().user?.id;
    return RefreshIndicator(
      onRefresh: _load,
      child: entries.isEmpty
          ? ListView(
              padding: const EdgeInsets.all(32),
              children: [
                Icon(
                  widget.daily
                      ? Icons.today_rounded
                      : Icons.emoji_events_outlined,
                  size: 48,
                  color: AppColors.textMuted,
                ),
                const SizedBox(height: 12),
                Text(
                  widget.daily
                      ? tr('noDailyEntries')
                      : tr('noLeaderboardEntries'),
                  textAlign: TextAlign.center,
                  style: TextStyle(color: AppColors.textSecondary),
                ),
              ],
            )
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
              children: [
                for (final entry in entries)
                  LeaderboardRow(entry: entry, isMe: entry.userId == myUserId),
              ],
            ),
    );
  }
}
