import 'package:flutter/material.dart';
import '../../games/connect/connect_models.dart';
import '../../games/memora/memora_models.dart';
import '../../services/connect_service.dart';
import '../../services/memora_service.dart';
import '../../theme/app_theme.dart';
import '../connect/connect_ui_shared.dart';

class MemoraLeaderboardScreen extends StatefulWidget {
  final String uid;
  final String displayName;
  final String? dateKey;
  final String? spenteeId;

  const MemoraLeaderboardScreen({
    super.key,
    required this.uid,
    required this.displayName,
    this.dateKey,
    this.spenteeId,
  });

  @override
  State<MemoraLeaderboardScreen> createState() =>
      _MemoraLeaderboardScreenState();
}

class _MemoraLeaderboardScreenState extends State<MemoraLeaderboardScreen> {
  int _tabIndex = 0; // 0 Global, 1 Friends, 2 History
  bool _loading = true;
  String? _error;
  MemoraLeaderboardData? _board;
  final Set<String> _likingUids = <String>{};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final board = await MemoraService.instance.getLeaderboards(
        uid: widget.uid,
        dateKey: widget.dateKey,
      );
      if (!mounted) return;
      setState(() {
        _board = board;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e is ConnectApiException
            ? e.message
            : 'Unable to load Memora leaderboard.';
      });
    }
  }

  Future<void> _toggleFriendLike(MemoraLeaderboardEntry entry) async {
    final board = _board;
    if (board == null || entry.isCurrentUser || entry.uid == widget.uid) return;
    if (_likingUids.contains(entry.uid)) return;

    final prevLiked = entry.likedByCurrentUser;
    final prevCount = entry.likeCount;
    final nextLiked = !prevLiked;
    final optimisticCount =
        nextLiked ? prevCount + 1 : (prevCount > 0 ? prevCount - 1 : 0);

    setState(() {
      _likingUids.add(entry.uid);
      _board = board.withUpdatedFriendLike(
        targetUid: entry.uid,
        likeCount: optimisticCount,
        likedByCurrentUser: nextLiked,
      );
    });

    try {
      final res = await MemoraService.instance.toggleFriendResultLike(
        uid: widget.uid,
        targetUid: entry.uid,
        dateKey: board.dateKey,
        liked: nextLiked,
        resultId: entry.resultId.isNotEmpty ? entry.resultId : null,
      );
      if (!mounted) return;
      setState(() {
        _likingUids.remove(entry.uid);
        _board = _board?.withUpdatedFriendLike(
          targetUid: entry.uid,
          likeCount: res.likeCount,
          likedByCurrentUser: res.likedByCurrentUser,
          resultId: res.resultId,
        );
      });
    } catch (e) {
      if (!mounted) return;
      if (e is ConnectApiException && e.code == 'already_liked') {
        setState(() {
          _likingUids.remove(entry.uid);
          _board = _board?.withUpdatedFriendLike(
            targetUid: entry.uid,
            likeCount: prevCount > 0 ? prevCount : 1,
            likedByCurrentUser: true,
          );
        });
        _load();
        return;
      }
      setState(() {
        _likingUids.remove(entry.uid);
        _board = _board?.withUpdatedFriendLike(
          targetUid: entry.uid,
          likeCount: prevCount,
          likedByCurrentUser: prevLiked,
        );
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            e is ConnectApiException ? e.message : 'Unable to update like.',
          ),
          backgroundColor: AppTheme.accentPink,
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.bgDark,
      body: ConnectBackground(
        child: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                child: Row(
                  children: [
                    ConnectSquareIconButton(
                      icon: Icons.arrow_back_ios_new_rounded,
                      onTap: () => Navigator.of(context).pop(),
                    ),
                    const Expanded(
                      child: Text(
                        'Memora Leaderboard',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 20,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                    const SizedBox(width: 40),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 18),
                child: Container(
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    color: const Color(0xFF0B1326),
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: const Color(0xFF232B4D)),
                  ),
                  child: Row(
                    children: [
                      _TabBtn(
                        label: 'Global',
                        selected: _tabIndex == 0,
                        onTap: () => setState(() => _tabIndex = 0),
                      ),
                      _TabBtn(
                        label: 'Friends',
                        selected: _tabIndex == 1,
                        onTap: () => setState(() => _tabIndex = 1),
                      ),
                      _TabBtn(
                        label: 'History',
                        selected: _tabIndex == 2,
                        onTap: () => setState(() => _tabIndex = 2),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              if (_board?.isLocalPreview == true)
                Container(
                  margin: const EdgeInsets.fromLTRB(18, 0, 18, 12),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFF221A08),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: AppTheme.accentAmber),
                  ),
                  child: const Row(
                    children: [
                      Icon(
                        Icons.science_rounded,
                        color: AppTheme.accentAmber,
                        size: 16,
                      ),
                      SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Local Dev Preview — Local test result only (not live Firebase)',
                          style: TextStyle(
                            color: Color(0xFFFFE082),
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              Expanded(
                child: _loading
                    ? const Center(
                        child: CircularProgressIndicator(
                          color: AppTheme.primaryMint,
                        ),
                      )
                    : _error != null
                        ? Center(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  _error!,
                                  style: const TextStyle(
                                    color: AppTheme.textGrey,
                                  ),
                                ),
                                const SizedBox(height: 12),
                                ElevatedButton(
                                  onPressed: _load,
                                  child: const Text('Retry'),
                                ),
                              ],
                            ),
                          )
                        : RefreshIndicator(
                          color: AppTheme.primaryMint,
                          onRefresh: _load,
                          child: _buildTabContent(),
                        ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTabContent() {
    final board = _board;
    if (board == null) return const SizedBox.shrink();

    if (_tabIndex == 0 || _tabIndex == 1) {
      final list = _tabIndex == 0 ? board.globalEntries : board.friendEntries;
      final isFriendsTab = _tabIndex == 1;
      if (list.isEmpty) {
        return ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(24),
          children: [
            const SizedBox(height: 60),
            Center(
              child: Text(
                _tabIndex == 0
                    ? 'No Memora completions recorded yet today.'
                    : 'None of your friends have completed today’s Memora yet.',
                textAlign: TextAlign.center,
                style: const TextStyle(color: AppTheme.textGrey, fontSize: 14),
              ),
            ),
          ],
        );
      }
      return ListView.builder(
        physics: const AlwaysScrollableScrollPhysics(
          parent: BouncingScrollPhysics(),
        ),
        padding: const EdgeInsets.fromLTRB(18, 0, 18, 24),
        itemCount: list.length,
        itemBuilder: (_, idx) {
          final e = list[idx];
          return Container(
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              color: e.isCurrentUser
                  ? const Color(0xFF06342D)
                  : const Color(0xFF0A1426),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: e.isCurrentUser
                    ? AppTheme.primaryMint.withValues(alpha: 0.7)
                    : const Color(0xFF202A4B),
              ),
            ),
            child: Row(
              children: [
                SizedBox(
                  width: 30,
                  child: Text(
                    '#${e.globalRank}',
                    style: TextStyle(
                      color: e.isCurrentUser
                          ? AppTheme.primaryMint
                          : AppTheme.textGrey,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                CircleAvatar(
                  radius: 16,
                  backgroundColor: const Color(0xFF171238),
                  child: Text(
                    e.avatarInitial,
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w800,
                      fontSize: 13,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        e.isCurrentUser ? 'You (${e.displayName})' : e.displayName,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      if (e.spenteeId.isNotEmpty)
                        Text(
                          'ID: ${e.spenteeId}',
                          style: const TextStyle(
                            color: AppTheme.textGrey,
                            fontSize: 11,
                          ),
                        ),
                    ],
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      ConnectSchedule.formatDurationClock(e.completionTimeMs),
                      style: TextStyle(
                        color: e.isCurrentUser
                            ? AppTheme.primaryMint
                            : Colors.white,
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                      '${e.movesCount} moves',
                      style: const TextStyle(
                        color: AppTheme.textGrey,
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
                if (isFriendsTab) ...[
                  if (!e.isCurrentUser || e.likeCount > 0)
                    const SizedBox(width: 8),
                  FriendResultLikeButton(
                    targetUid: e.uid,
                    likeCount: e.likeCount,
                    liked: e.likedByCurrentUser,
                    isCurrentUser: e.isCurrentUser,
                    busy: _likingUids.contains(e.uid),
                    onTap: () => _toggleFriendLike(e),
                  ),
                ],
              ],
            ),
          );
        },
      );
    }

    // History tab
    final history = board.personalHistory;
    if (history.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            'Complete a Memora challenge to build your history.',
            textAlign: TextAlign.center,
            style: TextStyle(color: AppTheme.textGrey, fontSize: 14),
          ),
        ),
      );
    }
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(18, 0, 18, 24),
      itemCount: history.length,
      itemBuilder: (_, idx) {
        final item = history[idx];
        return Container(
          margin: const EdgeInsets.only(bottom: 10),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: const Color(0xFF0A1426),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: const Color(0xFF202A4B)),
          ),
          child: Row(
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    ConnectSchedule.formatShortDateLabel(item.dateKey),
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 14,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${item.difficulty.label} • ${item.gridLabel} • ${item.movesCount} moves',
                    style: const TextStyle(
                      color: AppTheme.textGrey,
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
              const Spacer(),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    ConnectSchedule.formatDurationClock(item.completionTimeMs),
                    style: const TextStyle(
                      color: AppTheme.primaryMint,
                      fontSize: 14,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  if (item.globalRank != null)
                    Text(
                      'Rank #${item.globalRank}',
                      style: const TextStyle(
                        color: AppTheme.textGrey,
                        fontSize: 11.5,
                      ),
                    ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}

class _TabBtn extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _TabBtn({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(
            color: selected ? AppTheme.primaryMint : Colors.transparent,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Text(
            label,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: selected ? AppTheme.bgDark : AppTheme.textGrey,
              fontSize: 13,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
      ),
    );
  }
}
