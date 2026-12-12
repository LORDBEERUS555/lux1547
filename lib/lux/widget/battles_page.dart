import 'dart:async';
import 'dart:math';

import 'package:e1547/client/client.dart';
import 'package:e1547/lux/lux.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';

/// Lux1547 v4: This-or-That battles, with a tournament bracket
/// over the battle pool and an all-time top 10. Wins and losses
/// are tracked locally per post.
///
/// Lux1547 v4.1: casual duels no longer draw only from
/// favourites — the duel pool is the favourites PLUS the wider
/// feed (top-scored and newest), and it follows the mood dial:
/// only posts inside the dial's current rating mix can be dealt,
/// and the duel header wears the same mood face as the dial.
///
/// Lux1547 v5: the tournament draws from that same wider pool
/// too (the user's ruling — it used to be a favourites-only
/// championship), mood filter and all, sized to the largest
/// power-of-two field the pool supports.
class BattlesPage extends StatefulWidget {
  const BattlesPage({super.key});

  @override
  State<BattlesPage> createState() => _BattlesPageState();
}

class _BattlesPageState extends State<BattlesPage>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(length: 3, vsync: this);
  List<Post> _favourites = const [];

  /// Duel candidates: favourites merged with the wider feed,
  /// deduplicated by post id. Since v5 the tournament seeds from
  /// this same pool (see [_duelPool]).
  List<Post> _pool = const [];
  bool _loading = true;

  // Casual duel state.
  (Post, Post)? _duel;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final client = context.read<Client>();
    try {
      final posts = <Post>[];
      for (int page = 1; page <= 3; page++) {
        final batch = await client.posts.favorites(page: page, limit: 75);
        posts.addAll(batch);
        if (batch.isEmpty) break;
      }
      final merged = <int, Post>{for (final post in posts) post.id: post};
      // The wider feed joins the pool: a page of top-scored posts
      // and a page of the newest, so duels are not limited to
      // what has already been favourited. A feed failure only
      // costs the extra candidates, never the favourites.
      try {
        for (final tags in ['order:score', '']) {
          final batch = await client.posts.page(
            query: PostParams(tags: tags).toQuery(),
            limit: 50,
          );
          for (final post in batch) {
            merged[post.id] = post;
          }
        }
      } on Object {
        // Pool stays favourites-only this time.
      }
      if (!mounted) return;
      setState(() {
        _favourites = posts;
        _pool = merged.values.toList();
        _loading = false;
      });
      _nextDuel();
    } on Object {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// The pool battles are dealt from right now: posts that can
  /// show a still image (v5: no videos — they hit a loading
  /// wall), filtered to the mood dial's rating mix. If either cut
  /// would leave fewer than two posts, the wider set is used —
  /// the game never strands on an empty table. Casual duels deal
  /// from here, and since v5 the tournament seeds its bracket
  /// from here too.
  List<Post> _duelPool() {
    final eligible = _pool
        .where(
          (post) => isBattleEligible(
            ext: post.ext,
            sample: post.sample,
            preview: post.preview,
            file: post.file,
          ),
        )
        .toList();
    final mood = context.read<Settings>().moodDial.value;
    final filtered = eligible
        .where((post) => MoodDial.allows(mood, post.rating))
        .toList();
    return filtered.length >= 2 ? filtered : eligible;
  }

  BattleBook get _book => BattleBook.decode(
    battlesForIdentity(
      context.read<Settings>().battles.value,
      context.read<Client>().identity.id,
    ),
  );

  void _saveBook(BattleBook book) {
    final settings = context.read<Settings>();
    settings.battles.value = storeBattlesForIdentity(
      settings.battles.value,
      context.read<Client>().identity.id,
      book,
    );
  }

  Tournament? get _tournament {
    final settings = context.read<Settings>();
    final raw = tournamentsForIdentity(
      settings.tournaments.value,
      context.read<Client>().identity.id,
    );
    return raw == null ? null : Tournament.decode(raw);
  }

  void _saveTournament(Tournament? tournament) {
    final settings = context.read<Settings>();
    settings.tournaments.value = storeTournamentsForIdentity(
      settings.tournaments.value,
      context.read<Client>().identity.id,
      tournament?.encode(),
    );
  }

  void _nextDuel() {
    final pool = _duelPool();
    if (pool.length < 2) return;
    final random = Random();
    Post a = pool[random.nextInt(pool.length)];
    Post b = a;
    while (b.id == a.id) {
      b = pool[random.nextInt(pool.length)];
    }
    setState(() => _duel = (a, b));
  }

  Post? _byId(int id) {
    for (final post in _pool) {
      if (post.id == id) return post;
    }
    for (final post in _favourites) {
      if (post.id == id) return post;
    }
    return null;
  }

  Widget _duelSide(Post post, VoidCallback onWin) {
    return Expanded(
      child: GestureDetector(
        onTap: onWin,
        child: Card(
          clipBehavior: Clip.antiAlias,
          child: Stack(
            fit: StackFit.expand,
            children: [
              // Lux1547 v5 fix: the card is a tall portrait slot, so
              // the old cover fit centre-cropped most posts into an
              // unrecognisable zoom. The whole post now fits inside
              // the card (contain) over a plain dark backdrop, so a
              // battle is always between two recognisable posts.
              const ColoredBox(color: Colors.black),
              // (PostImageWidget's own default fit is contain —
              // deliberately NOT overridden to cover here.)
              PostImageWidget(post: post, size: PostImageSize.sample),
              const Positioned(
                bottom: 8,
                left: 0,
                right: 0,
                child: Icon(Icons.touch_app, color: Colors.white70),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _duelView() {
    final duel = _duel;
    if (_duelPool().length < 2) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text('Not enough posts loaded to battle yet.'),
        ),
      );
    }
    if (duel == null) return const SizedBox();
    final (a, b) = duel;
    return Padding(
      padding: const EdgeInsets.all(8),
      child: Column(
        children: [
          // Lux1547 v4.1: the battles wear the mood too — the
          // same face as the dial, live with its value.
          ValueListenableBuilder<double>(
            valueListenable: context.read<Settings>().moodDial,
            builder: (context, mood, child) => Padding(
              padding: const EdgeInsets.all(8),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  MoodFace(value: mood, size: 28),
                  const SizedBox(width: 8),
                  Text('Tap the winner · ${MoodDial.labelFor(mood)} mood'),
                ],
              ),
            ),
          ),
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _duelSide(a, () {
                  _saveBook(_book.recordDuel(winner: a.id, loser: b.id));
                  _nextDuel();
                }),
                const SizedBox(width: 8),
                _duelSide(b, () {
                  _saveBook(_book.recordDuel(winner: b.id, loser: a.id));
                  _nextDuel();
                }),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _tournamentView() {
    final tournament = _tournament;
    if (tournament == null || tournament.rounds.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'A bracket from your favourites and the wider feed, '
                'duelled down to one champion. The field is the '
                'largest even bracket the pool supports.',
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: _duelPool().length < 2
                    ? null
                    : () {
                        _saveTournament(
                          Tournament.start(
                            _duelPool().map((post) => post.id).toList(),
                          ),
                        );
                        setState(() {});
                      },
                child: const Text('Start tournament'),
              ),
            ],
          ),
        ),
      );
    }
    if (tournament.isComplete) {
      final champion = tournament.champion;
      final post = champion == null ? null : _byId(champion);
      return ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const ListTile(
            leading: Icon(Icons.emoji_events, color: Colors.amber),
            title: Text('Champion'),
          ),
          if (post != null)
            Card(
              clipBehavior: Clip.antiAlias,
              child: PostImageWidget(post: post, size: PostImageSize.sample),
            ),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: () {
              _saveTournament(null);
              setState(() {});
            },
            child: const Text('New tournament'),
          ),
        ],
      );
    }
    final match = tournament.currentMatch!;
    final a = _byId(match.a);
    final b = _byId(match.b);
    return Padding(
      padding: const EdgeInsets.all(8),
      child: Column(
        children: [
          ListTile(
            title: Text(
              'Round ${tournament.roundNumber} — '
              'match ${tournament.cursor + 1} of ${tournament.matchesInRound}',
            ),
            trailing: TextButton(
              onPressed: () {
                _saveTournament(null);
                setState(() {});
              },
              child: const Text('Abandon'),
            ),
          ),
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (a != null)
                  _duelSide(a, () => _advanceTournament(tournament, a.id, b)),
                const SizedBox(width: 8),
                if (b != null)
                  _duelSide(b, () => _advanceTournament(tournament, b.id, a)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  void _advanceTournament(Tournament tournament, int winner, Post? loser) {
    if (loser != null) {
      _saveBook(_book.recordDuel(winner: winner, loser: loser.id));
    }
    _saveTournament(tournament.advance(winner));
    setState(() {});
  }

  Widget _topView() {
    final book = _book;
    final top = book.top();
    if (top.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text('No duels yet. Winners will land here.'),
        ),
      );
    }
    return ListView.builder(
      itemCount: top.length,
      itemBuilder: (context, index) {
        final entry = top[index];
        final post = _byId(entry.key);
        final record = entry.value;
        return ListTile(
          leading: CircleAvatar(child: Text('${index + 1}')),
          title: Text(
            post == null ? 'Post #${entry.key}' : 'Post #${entry.key}',
          ),
          subtitle: Text(
            '${record.wins} wins · ${record.losses} losses · '
            '${((record.winRate ?? 0) * 100).round()}% win rate',
          ),
          trailing: post == null
              ? null
              : SizedBox(
                  width: 56,
                  height: 56,
                  child: PostImageWidget(
                    post: post,
                    size: PostImageSize.preview,
                    fit: BoxFit.cover,
                  ),
                ),
          onTap: post == null
              ? null
              : () => defaultPushPostDetail(context, post),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      // Lux1547 v4.1: drawer attached, like every stock page.
      drawer: const RouterDrawer(),
      appBar: AppBar(
        title: const Text('Battles'),
        bottom: TabBar(
          controller: _tabs,
          tabs: const [
            Tab(text: 'This or that'),
            Tab(text: 'Tournament'),
            Tab(text: 'Top 10'),
          ],
        ),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : TabBarView(
              controller: _tabs,
              children: [_duelView(), _tournamentView(), _topView()],
            ),
    );
  }
}
