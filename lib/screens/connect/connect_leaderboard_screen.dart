import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../games/connect/connect_models.dart';
import '../../services/connect_service.dart';
import '../../theme/app_theme.dart';
import 'connect_ui_shared.dart';

/// Time-based Global & Friends Leaderboards, Personal History, and 7-digit Friend Management.
class ConnectLeaderboardScreen extends StatefulWidget {
  final String uid;
  final String displayName;
  final String? dateKey;
  final String? spenteeId;
  final int initialTab;

  const ConnectLeaderboardScreen({
    super.key,
    required this.uid,
    required this.displayName,
    this.dateKey,
    this.spenteeId,
    this.initialTab = 0,
  });

  @override
  State<ConnectLeaderboardScreen> createState() =>
      _ConnectLeaderboardScreenState();
}

class _ConnectLeaderboardScreenState extends State<ConnectLeaderboardScreen> {
  late int _tabIndex; // 0 = Global, 1 = Friends, 2 = History
  bool _loading = true;
  String? _error;
  ConnectLeaderboardData? _boardData;
  List<ConnectFriendItem> _friends = const [];
  List<ConnectFriendRequestItem> _incoming = const [];
  final Set<String> _likingUids = <String>{};

  @override
  void initState() {
    super.initState();
    _tabIndex = widget.initialTab;
    _loadAll();
  }

  Future<void> _loadAll() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final results = await Future.wait<dynamic>([
        ConnectService.instance.getLeaderboards(
          uid: widget.uid,
          dateKey: widget.dateKey,
        ),
        ConnectService.instance.listFriendsAndRequests(),
      ]);
      final board = results[0] as ConnectLeaderboardData;
      final friendState = results[1] as ({
        List<ConnectFriendItem> friends,
        List<ConnectFriendRequestItem> incoming,
        List<ConnectFriendRequestItem> outgoing,
      });
      if (!mounted) return;
      setState(() {
        _boardData = board;
        _friends = friendState.friends;
        _incoming = friendState.incoming;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e is ConnectApiException
            ? e.message
            : 'Unable to load leaderboards.';
      });
    }
  }

  Future<void> _openAddFriendSheet() async {
    final sent = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _AddFriendBottomSheet(displayName: widget.displayName),
    );
    if (sent == true && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Friend request sent!'),
          backgroundColor: Color(0xFF072B27),
          behavior: SnackBarBehavior.floating,
        ),
      );
      _loadAll();
    }
  }

  Future<void> _toggleFriendLike(ConnectLeaderboardEntry entry) async {
    final board = _boardData;
    if (board == null || entry.isCurrentUser || entry.uid == widget.uid) return;
    if (_likingUids.contains(entry.uid)) return;

    final prevLiked = entry.likedByCurrentUser;
    final prevCount = entry.likeCount;
    final nextLiked = !prevLiked;
    final optimisticCount =
        nextLiked ? prevCount + 1 : (prevCount > 0 ? prevCount - 1 : 0);

    setState(() {
      _likingUids.add(entry.uid);
      _boardData = board.withUpdatedFriendLike(
        targetUid: entry.uid,
        likeCount: optimisticCount,
        likedByCurrentUser: nextLiked,
      );
    });

    try {
      final res = await ConnectService.instance.toggleFriendResultLike(
        uid: widget.uid,
        targetUid: entry.uid,
        dateKey: board.dateKey,
        liked: nextLiked,
        resultId: entry.resultId.isNotEmpty ? entry.resultId : null,
      );
      if (!mounted) return;
      setState(() {
        _likingUids.remove(entry.uid);
        _boardData = _boardData?.withUpdatedFriendLike(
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
          _boardData = _boardData?.withUpdatedFriendLike(
            targetUid: entry.uid,
            likeCount: prevCount > 0 ? prevCount : 1,
            likedByCurrentUser: true,
          );
        });
        _loadAll();
        return;
      }
      setState(() {
        _likingUids.remove(entry.uid);
        _boardData = _boardData?.withUpdatedFriendLike(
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

  Future<void> _respondRequest(String requestId, bool accept) async {
    try {
      await ConnectService.instance.respondFriendRequest(
        requestId: requestId,
        accept: accept,
      );
      await _loadAll();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            e is ConnectApiException ? e.message : 'Action failed.',
          ),
          backgroundColor: AppTheme.accentPink,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final myId = widget.spenteeId ?? '';

    return Scaffold(
      backgroundColor: AppTheme.bgDark,
      body: ConnectBackground(
        child: SafeArea(
          child: Column(
            children: [
              // Header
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
                        'Leaderboard',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 22,
                          fontWeight: FontWeight.w900,
                          letterSpacing: -0.3,
                        ),
                      ),
                    ),
                    ConnectSquareIconButton(
                      icon: Icons.person_add_alt_1_rounded,
                      iconColor: AppTheme.primaryMint,
                      tooltip: 'Add Friend',
                      onTap: _openAddFriendSheet,
                    ),
                  ],
                ),
              ),

              if (myId.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        'Your Spentee ID: $myId',
                        style: const TextStyle(
                          color: AppTheme.textGrey,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(width: 6),
                      InkWell(
                        onTap: () {
                          Clipboard.setData(ClipboardData(text: myId));
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text('Copied Spentee ID $myId'),
                              behavior: SnackBarBehavior.floating,
                            ),
                          );
                        },
                        child: const Icon(
                          Icons.copy_rounded,
                          color: AppTheme.primaryMint,
                          size: 15,
                        ),
                      ),
                    ],
                  ),
                ),

              const SizedBox(height: 12),

              // Segmented Toggle: Global | Friends | History
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 18),
                child: Container(
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    color: const Color(0xFF071A26),
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: const Color(0xFF143C4E)),
                  ),
                  child: Row(
                    children: [
                      _SegmentPill(
                        label: 'Global',
                        selected: _tabIndex == 0,
                        onTap: () => setState(() => _tabIndex = 0),
                      ),
                      _SegmentPill(
                        label: _incoming.isNotEmpty
                            ? 'Friends (${_incoming.length})'
                            : 'Friends',
                        selected: _tabIndex == 1,
                        onTap: () => setState(() => _tabIndex = 1),
                      ),
                      _SegmentPill(
                        label: 'History',
                        selected: _tabIndex == 2,
                        onTap: () => setState(() => _tabIndex = 2),
                      ),
                    ],
                  ),
                ),
              ),

              const SizedBox(height: 14),

              if (_boardData?.isLocalPreview == true)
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
                                  onPressed: _loadAll,
                                  child: const Text('Retry'),
                                ),
                              ],
                            ),
                          )
                        : RefreshIndicator(
                            color: AppTheme.primaryMint,
                            onRefresh: _loadAll,
                            child: _buildActiveTabBody(),
                          ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildActiveTabBody() {
    final board = _boardData;
    if (board == null) return const SizedBox.shrink();

    if (_tabIndex == 0) {
      return _buildRankingList(
        entries: board.globalEntries,
        currentUserEntry: board.currentUserGlobalEntry,
        emptyText: 'No official completions yet today. Be the first!',
      );
    }

    if (_tabIndex == 1) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(
          parent: BouncingScrollPhysics(),
        ),
        padding: const EdgeInsets.fromLTRB(18, 0, 18, 24),
        children: [
          if (_incoming.isNotEmpty) ...[
            const Text(
              'Friend Requests',
              style: TextStyle(
                color: Colors.white,
                fontSize: 15,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 8),
            ..._incoming.map(
              (req) => Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFF072130),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: AppTheme.primaryMint.withValues(alpha: 0.45),
                  ),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            req.fromDisplayName,
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Text(
                            'ID: ${req.fromSpenteeId}',
                            style: const TextStyle(
                              color: AppTheme.textGrey,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      key: ValueKey('accept_${req.requestId}'),
                      icon: const Icon(
                        Icons.check_circle_rounded,
                        color: AppTheme.primaryMint,
                      ),
                      onPressed: () => _respondRequest(req.requestId, true),
                    ),
                    IconButton(
                      key: ValueKey('reject_${req.requestId}'),
                      icon: const Icon(
                        Icons.cancel_rounded,
                        color: AppTheme.accentPink,
                      ),
                      onPressed: () => _respondRequest(req.requestId, false),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
          ],
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                'Friends Today (Global Rank)',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                ),
              ),
              TextButton.icon(
                onPressed: _openAddFriendSheet,
                icon: const Icon(Icons.person_add_alt_1_rounded, size: 17),
                label: const Text('Add Friend'),
              ),
            ],
          ),
          const SizedBox(height: 6),
          if (board.friendEntries.isEmpty)
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: const Color(0xFF071A26),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: const Color(0xFF13394A)),
              ),
              child: Text(
                _friends.isEmpty
                    ? 'Add friends with their 7-digit Spentee ID to compare daily times!'
                    : 'None of your friends have finished today’s challenge yet.',
                textAlign: TextAlign.center,
                style: const TextStyle(color: AppTheme.textGrey, fontSize: 13.5),
              ),
            )
          else
            ...board.friendEntries.map(
              (entry) => _LeaderboardRowTile(
                entry: entry,
                showLike: true,
                likeBusy: _likingUids.contains(entry.uid),
                onToggleLike: () => _toggleFriendLike(entry),
              ),
            ),
        ],
      );
    }

    // History Tab
    final history = board.personalHistory;
    if (history.isEmpty) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(24),
        children: const [
          SizedBox(height: 40),
          Center(
            child: Text(
              'Complete today’s Connect puzzle to start building your history.',
              textAlign: TextAlign.center,
              style: TextStyle(color: AppTheme.textGrey, fontSize: 14),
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
      itemCount: history.length,
      itemBuilder: (_, idx) {
        final h = history[idx];
        return Container(
          margin: const EdgeInsets.only(bottom: 10),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          decoration: BoxDecoration(
            color: const Color(0xFF071A26),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: const Color(0xFF133A4B)),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      ConnectSchedule.formatShortDateLabel(h.dateKey),
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${h.difficulty.label} • ${h.gridSize}×${h.gridSize}'
                      '${h.globalRank != null ? ' • Global #${h.globalRank}' : ''}',
                      style: const TextStyle(
                        color: AppTheme.textGrey,
                        fontSize: 12.5,
                      ),
                    ),
                  ],
                ),
              ),
              Text(
                ConnectSchedule.formatDurationClock(h.completionTimeMs),
                style: const TextStyle(
                  color: AppTheme.primaryMint,
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildRankingList({
    required List<ConnectLeaderboardEntry> entries,
    required ConnectLeaderboardEntry? currentUserEntry,
    required String emptyText,
  }) {
    if (entries.isEmpty) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(28),
        children: [
          const SizedBox(height: 36),
          Center(
            child: Text(
              emptyText,
              textAlign: TextAlign.center,
              style: const TextStyle(color: AppTheme.textGrey, fontSize: 14),
            ),
          ),
        ],
      );
    }

    final userAlreadyInList = entries.any((e) => e.isCurrentUser);
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(
        parent: BouncingScrollPhysics(),
      ),
      padding: const EdgeInsets.fromLTRB(18, 0, 18, 24),
      children: [
        ...entries.map((entry) => _LeaderboardRowTile(entry: entry)),
        if (!userAlreadyInList && currentUserEntry != null) ...[
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 6),
            child: Center(
              child: Text(
                '• • •',
                style: TextStyle(color: AppTheme.textGrey, fontSize: 16),
              ),
            ),
          ),
          _LeaderboardRowTile(entry: currentUserEntry),
        ],
      ],
    );
  }
}

class _SegmentPill extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _SegmentPill({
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
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: selected ? AppTheme.bgDark : const Color(0xFF9FB4C2),
              fontSize: 13.5,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
      ),
    );
  }
}

class _LeaderboardRowTile extends StatelessWidget {
  final ConnectLeaderboardEntry entry;
  final bool showLike;
  final bool likeBusy;
  final VoidCallback? onToggleLike;

  const _LeaderboardRowTile({
    required this.entry,
    this.showLike = false,
    this.likeBusy = false,
    this.onToggleLike,
  });

  @override
  Widget build(BuildContext context) {
    final rank = entry.globalRank;
    Widget rankWidget;
    if (rank == 1) {
      rankWidget = const Icon(
        Icons.emoji_events_rounded,
        color: AppTheme.accentYellow,
        size: 20,
      );
    } else if (rank == 2) {
      rankWidget = const Icon(
        Icons.emoji_events_rounded,
        color: Color(0xFFCBD5E1),
        size: 20,
      );
    } else if (rank == 3) {
      rankWidget = const Icon(
        Icons.emoji_events_rounded,
        color: Color(0xFFFB923C),
        size: 20,
      );
    } else {
      rankWidget = Text(
        '$rank',
        style: TextStyle(
          color: entry.isCurrentUser ? AppTheme.primaryMint : AppTheme.textGrey,
          fontSize: 14,
          fontWeight: FontWeight.w800,
        ),
      );
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: entry.isCurrentUser
            ? const Color(0xFF06342D)
            : const Color(0xFF071A26),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: entry.isCurrentUser
              ? AppTheme.primaryMint.withValues(alpha: 0.7)
              : const Color(0xFF133849),
          width: entry.isCurrentUser ? 1.4 : 1.0,
        ),
      ),
      child: Row(
        children: [
          SizedBox(width: 28, child: Center(child: rankWidget)),
          const SizedBox(width: 10),
          CircleAvatar(
            radius: 17,
            backgroundColor: entry.isCurrentUser
                ? AppTheme.primaryMint.withValues(alpha: 0.25)
                : const Color(0xFF0D2B3E),
            child: Text(
              entry.avatarInitial,
              style: TextStyle(
                color: entry.isCurrentUser ? AppTheme.primaryMint : Colors.white,
                fontWeight: FontWeight.w800,
                fontSize: 13.5,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              entry.isCurrentUser ? '${entry.displayName} (You)' : entry.displayName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: entry.isCurrentUser ? AppTheme.primaryMint : Colors.white,
                fontSize: 14.5,
                fontWeight:
                    entry.isCurrentUser ? FontWeight.w800 : FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Text(
            ConnectSchedule.formatDurationClock(entry.completionTimeMs),
            style: TextStyle(
              color: entry.isCurrentUser
                  ? AppTheme.primaryMint
                  : const Color(0xFFE2ECF3),
              fontSize: 14.5,
              fontWeight: FontWeight.w800,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          if (showLike) ...[
            if (!entry.isCurrentUser || entry.likeCount > 0)
              const SizedBox(width: 8),
            FriendResultLikeButton(
              targetUid: entry.uid,
              likeCount: entry.likeCount,
              liked: entry.likedByCurrentUser,
              isCurrentUser: entry.isCurrentUser,
              busy: likeBusy,
              onTap: onToggleLike,
            ),
          ],
        ],
      ),
    );
  }
}

class _AddFriendBottomSheet extends StatefulWidget {
  final String displayName;

  const _AddFriendBottomSheet({required this.displayName});

  @override
  State<_AddFriendBottomSheet> createState() => _AddFriendBottomSheetState();
}

class _AddFriendBottomSheetState extends State<_AddFriendBottomSheet> {
  final TextEditingController _idController = TextEditingController();
  Map<String, dynamic>? _lookupResult;
  String? _lookupError;
  bool _busy = false;

  @override
  void dispose() {
    _idController.dispose();
    super.dispose();
  }

  Future<void> _doLookup() async {
    final raw = _idController.text.trim();
    if (!RegExp(r'^\d{7}$').hasMatch(raw)) {
      setState(() {
        _lookupError = 'Enter a valid 7-digit Spentee ID.';
        _lookupResult = null;
      });
      return;
    }
    setState(() {
      _busy = true;
      _lookupError = null;
    });
    try {
      final res = await ConnectService.instance.lookupSpenteeId(
        spenteeId: raw,
      );
      if (!mounted) return;
      setState(() {
        _busy = false;
        _lookupResult = res;
        if (res['found'] != true) {
          _lookupError = 'No player found with ID $raw.';
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _lookupError = e is ConnectApiException ? e.message : 'Lookup failed.';
      });
    }
  }

  Future<void> _doSend() async {
    final raw = _idController.text.trim();
    setState(() => _busy = true);
    try {
      await ConnectService.instance.sendFriendRequest(
        displayName: widget.displayName,
        spenteeId: raw,
      );
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _lookupError =
            e is ConnectApiException ? e.message : 'Could not send request.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    return Container(
      padding: EdgeInsets.fromLTRB(20, 14, 20, 20 + bottomInset),
      decoration: const BoxDecoration(
        color: Color(0xFF061622),
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        border: Border(
          top: BorderSide(color: Color(0xFF14524A), width: 1.2),
        ),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Add Friend by 7-Digit ID',
              style: TextStyle(
                color: Colors.white,
                fontSize: 18,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 6),
            const Text(
              'Only nickname, avatar & Connect times are shared — never financial data.',
              style: TextStyle(color: AppTheme.textGrey, fontSize: 12),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    key: const ValueKey('friend_id_input'),
                    controller: _idController,
                    keyboardType: TextInputType.number,
                    maxLength: 7,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 2,
                    ),
                    decoration: InputDecoration(
                      counterText: '',
                      hintText: 'e.g. 4829103',
                      hintStyle: const TextStyle(
                        color: AppTheme.textDim,
                        letterSpacing: 1,
                      ),
                      filled: true,
                      fillColor: const Color(0xFF0B2232),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: const BorderSide(color: Color(0xFF18485C)),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: const BorderSide(color: Color(0xFF18485C)),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                SizedBox(
                  height: 52,
                  child: ElevatedButton(
                    key: const ValueKey('friend_lookup_btn'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppTheme.primaryMint,
                      foregroundColor: AppTheme.bgDark,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    onPressed: _busy ? null : _doLookup,
                    child: const Text(
                      'Find',
                      style: TextStyle(fontWeight: FontWeight.w800),
                    ),
                  ),
                ),
              ],
            ),
            if (_lookupError != null) ...[
              const SizedBox(height: 10),
              Text(
                _lookupError!,
                style: const TextStyle(color: AppTheme.accentPink, fontSize: 13),
              ),
            ],
            if (_lookupResult != null && _lookupResult!['found'] == true) ...[
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: const Color(0xFF092332),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: AppTheme.primaryMint.withValues(alpha: 0.4),
                  ),
                ),
                child: Row(
                  children: [
                    CircleAvatar(
                      backgroundColor:
                          AppTheme.primaryMint.withValues(alpha: 0.2),
                      child: Text(
                        (_lookupResult!['avatarInitial'] ?? 'S').toString(),
                        style: const TextStyle(
                          color: AppTheme.primaryMint,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            (_lookupResult!['displayName'] ?? 'Player')
                                .toString(),
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Text(
                            'ID: ${_lookupResult!['spenteeId']}',
                            style: const TextStyle(
                              color: AppTheme.textGrey,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (_lookupResult!['isSelf'] == true)
                      const Text(
                        'You',
                        style: TextStyle(color: AppTheme.textGrey),
                      )
                    else if (_lookupResult!['isAlreadyFriend'] == true)
                      const Text(
                        'Friends ✓',
                        style: TextStyle(
                          color: AppTheme.primaryMint,
                          fontWeight: FontWeight.w700,
                        ),
                      )
                    else
                      ElevatedButton(
                        key: const ValueKey('send_friend_request_btn'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppTheme.primaryMint,
                          foregroundColor: AppTheme.bgDark,
                        ),
                        onPressed: _busy ? null : _doSend,
                        child: const Text(
                          'Add',
                          style: TextStyle(fontWeight: FontWeight.w800),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
