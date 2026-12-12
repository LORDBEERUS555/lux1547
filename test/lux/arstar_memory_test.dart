import 'package:e1547/lux/data/arstar.dart';
import 'package:e1547/lux/data/arstar_memory.dart';
import 'package:flutter_test/flutter_test.dart';

/// Lux1547 v5.1: Arstar's memory layer — persistent thread,
/// long-term memory lines, rolling summary, brief assembly and
/// the post-id grounding rules. All pure Dart on purpose.
void main() {
  ArstarChatMessage msg(bool user, String text, [int at = 0]) =>
      ArstarChatMessage(
        fromUser: user,
        text: text,
        at: DateTime.fromMillisecondsSinceEpoch(at),
      );

  group('ArstarThread persistence', () {
    test('encode/decode round-trips summary and messages', () {
      final thread = ArstarThread(
        summary: 'We talked about foxes.',
        messages: [msg(true, 'hi', 1000), msg(false, 'hello', 2000)],
      );
      final back = ArstarThread.decode(thread.encode());
      expect(back.summary, 'We talked about foxes.');
      expect(back.messages, hasLength(2));
      expect(back.messages.first.fromUser, isTrue);
      expect(back.messages.last.text, 'hello');
    });

    test('corrupt or empty storage decodes to an empty thread', () {
      expect(ArstarThread.decode('').isEmpty, isTrue);
      expect(ArstarThread.decode('{nope').isEmpty, isTrue);
      expect(ArstarThread.decode('[]').isEmpty, isTrue);
    });

    test('stored messages are capped, oldest dropped', () {
      var thread = const ArstarThread();
      for (int i = 0; i < arstarMaxStoredMessages + 5; i++) {
        thread = thread.append(msg(true, 'm$i', i));
      }
      expect(thread.messages, hasLength(arstarMaxStoredMessages));
      expect(thread.messages.first.text, 'm5');
    });
  });

  group('rolling summary', () {
    ArstarThread longThread() {
      var thread = const ArstarThread();
      for (int i = 0; i < 30; i++) {
        thread = thread.append(msg(i.isEven, 'message $i', i));
      }
      return thread;
    }

    test('a short thread never needs a summary', () {
      var thread = const ArstarThread();
      for (int i = 0; i < arstarSummaryKeepMessages; i++) {
        thread = thread.append(msg(true, 'm$i', i));
      }
      expect(thread.needsSummary, isFalse);
      expect(thread.summarySplit(), isNull);
    });

    test('the split keeps the newest window verbatim', () {
      final thread = longThread();
      expect(thread.needsSummary, isTrue);
      final split = thread.summarySplit()!;
      expect(split.recent, hasLength(arstarSummaryKeepMessages));
      expect(split.older, hasLength(30 - arstarSummaryKeepMessages));
      expect(split.recent.first.text, 'message 18');
    });

    test('applySummary replaces the older part', () {
      final thread = longThread().applySummary('  the gist  ');
      expect(thread.summary, 'the gist');
      expect(thread.messages, hasLength(arstarSummaryKeepMessages));
      expect(thread.needsSummary, isFalse);
    });

    test('the summary prompt carries the old summary and transcript', () {
      final prompt = arstarSummaryPrompt(
        existingSummary: 'earlier gist',
        older: [msg(true, 'a question'), msg(false, 'an answer')],
      );
      expect(prompt, contains('earlier gist'));
      expect(prompt, contains('Me: a question'));
      expect(prompt, contains('Arstar: an answer'));
      expect(prompt, contains('only the summary'));
    });
  });

  group('ArstarMemories', () {
    test('add, dedupe and remove', () {
      final at = DateTime(2026, 12, 11);
      var memories = const ArstarMemories();
      final (next, added) = memories.add('Likes foxes', at);
      memories = next;
      expect(added, isNotNull);
      expect(memories.lines.single.text, 'Likes foxes');
      // Same fact, different case/space: not added twice.
      final (next2, added2) = memories.add('  likes FOXES ', at);
      expect(added2, isNull);
      expect(next2.lines, hasLength(1));
      // Blank: not added.
      expect(memories.add('   ', at).$2, isNull);
      memories = memories.remove(added!.id);
      expect(memories.isEmpty, isTrue);
    });

    test('the store is capped', () {
      var memories = const ArstarMemories();
      for (int i = 0; i < arstarMaxMemoryLines; i++) {
        final (next, added) = memories.add(
          'fact $i',
          DateTime.fromMicrosecondsSinceEpoch(i + 1),
        );
        expect(added, isNotNull);
        memories = next;
      }
      final (_, overflow) = memories.add(
        'one too many',
        DateTime.fromMicrosecondsSinceEpoch(999999),
      );
      expect(overflow, isNull);
      expect(memories.lines, hasLength(arstarMaxMemoryLines));
    });

    test('ids stay unique for same-timestamp adds', () {
      final at = DateTime(2026, 12, 11);
      var memories = const ArstarMemories();
      for (int i = 0; i < 5; i++) {
        final (next, added) = memories.add('fact $i', at);
        expect(added, isNotNull);
        memories = next;
      }
      expect(memories.lines.map((l) => l.id).toSet(), hasLength(5));
    });

    test('update edits text and pins learned lines', () {
      final at = DateTime(2026, 12, 11);
      var memories = const ArstarMemories();
      final (next, learned) = memories.add(
        'learned words',
        at,
        source: ArstarMemorySource.learned,
        key: 'k1',
      );
      memories = next;
      memories = memories.update(learned!.id, 'my own words');
      expect(memories.lines.single.text, 'my own words');
      expect(memories.lines.single.edited, isTrue);
      expect(memories.lines.single.key, 'k1');
      // Blank edits are refused.
      memories = memories.update(learned.id, '  ');
      expect(memories.lines.single.text, 'my own words');
    });

    test('encode/decode round-trips source and key', () {
      final at = DateTime(2026, 12, 11);
      var memories = const ArstarMemories();
      final (next, _) = memories.add(
        'auto fact',
        at,
        source: ArstarMemorySource.learned,
        key: 'taste_summary',
      );
      memories = next;
      final back = ArstarMemories.decode(memories.encode());
      expect(back.lines.single.source, ArstarMemorySource.learned);
      expect(back.lines.single.key, 'taste_summary');
      expect(back.lines.single.isLearned, isTrue);
    });

    test('old-format lines (no source) decode as the user\'s own', () {
      final back = ArstarMemories.decode(
        '[{"id":"m1","text":"old fact","at":"2026-01-01"}]',
      );
      expect(back.lines.single.source, ArstarMemorySource.user);
      expect(back.lines.single.key, isNull);
    });
  });

  group('ArstarArchives', () {
    test('push, cap and removeAt', () {
      var archives = const ArstarArchives();
      final thread = ArstarThread(messages: [msg(true, 'hi')]);
      for (int i = 0; i < arstarMaxArchives + 2; i++) {
        archives = archives.push(
          thread,
          DateTime.fromMillisecondsSinceEpoch(i),
        );
      }
      expect(archives.items, hasLength(arstarMaxArchives));
      archives = archives.removeAt(0);
      expect(archives.items, hasLength(arstarMaxArchives - 1));
      // Empty threads are not archived.
      final before = archives.items.length;
      archives = archives.push(const ArstarThread(), DateTime(2026));
      expect(archives.items, hasLength(before));
      // Round-trip.
      final back = ArstarArchives.decode(archives.encode());
      expect(back.items, hasLength(before));
      expect(back.items.first.messages.single.text, 'hi');
    });
  });

  group('buildArstarBrief', () {
    test('carries facts, memories, summary, recent and the new message', () {
      final at = DateTime(2026, 12, 11);
      var memories = const ArstarMemories();
      final (next, _) = memories.add('My favourite artist is alpha', at);
      memories = next;
      final thread = ArstarThread(
        summary: 'We planned a fox hunt.',
        messages: [msg(true, 'earlier question'), msg(false, 'earlier answer')],
      );
      final brief = buildArstarBrief(
        memories: memories,
        thread: thread,
        newMessage: 'what was that plan?',
      );
      expect(brief, contains('ABOUT THIS APP'));
      expect(brief, contains('Lux1547'));
      expect(brief, contains('WHAT YOU REMEMBER ABOUT ME'));
      expect(brief, contains('My favourite artist is alpha'));
      expect(brief, contains('SUMMARY OF OUR EARLIER CONVERSATION'));
      expect(brief, contains('We planned a fox hunt.'));
      expect(brief, contains('Me: earlier question'));
      expect(brief, contains('Arstar: earlier answer'));
      expect(brief, contains('MY NEW MESSAGE'));
      expect(brief, contains('what was that plan?'));
      expect(brief, contains('Remember:'));
      expect(brief, contains('Never make up a post id'));
    });

    test('the budget drops the oldest messages first', () {
      var thread = const ArstarThread();
      for (int i = 0; i < 60; i++) {
        thread = thread.append(
          msg(i.isEven, 'unique-marker-$i ${'x' * 200}', i),
        );
      }
      final brief = buildArstarBrief(
        memories: const ArstarMemories(),
        thread: thread,
        newMessage: 'hello',
      );
      expect(brief, contains('unique-marker-59'));
      expect(brief, isNot(contains('unique-marker-0')));
      expect(brief.length, lessThan(arstarBriefBudgetChars + 1500));
    });

    test('a picture shrinks the brief', () {
      var thread = const ArstarThread();
      for (int i = 0; i < 60; i++) {
        thread = thread.append(msg(i.isEven, 'marker-$i ${'x' * 200}', i));
      }
      final withImage = buildArstarBrief(
        memories: const ArstarMemories(),
        thread: thread,
        newMessage: 'look',
        hasImage: true,
      );
      final without = buildArstarBrief(
        memories: const ArstarMemories(),
        thread: thread,
        newMessage: 'look',
      );
      expect(withImage.length, lessThan(without.length));
    });

    test('the app facts answer the learning question about THIS app', () {
      expect(arstarAppFacts, contains('Subscriptions'));
      expect(arstarAppFacts, contains('Favourites Live'));
      expect(arstarAppFacts, contains('Battles'));
      expect(arstarAppFacts, contains('Today\'s Shelf'));
      expect(arstarAppFacts, contains('Art Tips'));
      expect(arstarAppFacts, contains('Download Doctor'));
      expect(arstarAppFacts, contains('Offline Packs'));
      expect(arstarAppFacts, contains('Toy Link'));
      expect(arstarAppFacts, contains('weather disguise'));
      expect(arstarAppFacts, contains('rule34'));
      expect(arstarAppFacts, contains('how long it takes to learn'));
    });
  });

  group('extractMemoryCandidates', () {
    test('pulls Remember lines out of the reply', () {
      final result = extractMemoryCandidates(
        'Sure thing!\nRemember: his favourite artist is alpha\n'
        'Anything else?',
      );
      expect(result.text, 'Sure thing!\nAnything else?');
      expect(result.candidates, ['his favourite artist is alpha']);
    });

    test('dedupes, caps at three, ignores a bare marker', () {
      final result = extractMemoryCandidates(
        'Remember: one\nremember: ONE\nRemember:\n'
        'Remember: two\nRemember: three\nRemember: four\nDone.',
      );
      expect(result.candidates, ['one', 'two', 'three']);
      expect(result.text, 'Done.');
    });

    test('a reply without markers is untouched', () {
      final result = extractMemoryCandidates('Just an answer.');
      expect(result.text, 'Just an answer.');
      expect(result.candidates, isEmpty);
    });
  });

  group('memory candidate sanity filter (v5.2)', () {
    test('the brief forbids Remember lines about Arstar itself', () {
      expect(arstarMemoryInstruction, contains('must be about me'));
      expect(arstarMemoryInstruction, contains('Never write a'));
      expect(arstarMemoryInstruction, contains('about yourself'));
      expect(arstarMemoryInstruction, contains('greetings'));
    });

    test('drops the v5.1 live junk line and its kin', () {
      // The exact first memory v5.1 stored: Arstar's own greeting.
      expect(isDurableMemoryCandidate("I'm here to help you"), isFalse);
      expect(
        isDurableMemoryCandidate("I'm here to help you with your art"),
        isFalse,
      );
      expect(
        isDurableMemoryCandidate('I am Arstar, your friendly art helper'),
        isFalse,
      );
      expect(isDurableMemoryCandidate("I'll help you find art"), isFalse);
      expect(isDurableMemoryCandidate('I can help with that'), isFalse);
    });

    test('drops greetings and pleasantries', () {
      expect(
        isDurableMemoryCandidate('Hello there, nice to meet you'),
        isFalse,
      );
      expect(isDurableMemoryCandidate("You're welcome, anytime"), isFalse);
      expect(isDurableMemoryCandidate('Thanks for chatting with me'), isFalse);
      expect(isDurableMemoryCandidate('Happy to help, as always'), isFalse);
    });

    test('drops lines with no substance', () {
      expect(isDurableMemoryCandidate('foxes'), isFalse);
      expect(isDurableMemoryCandidate('likes foxes'), isFalse);
      expect(isDurableMemoryCandidate(''), isFalse);
    });

    test('keeps durable facts about the user', () {
      expect(
        isDurableMemoryCandidate('His favourite artist is trashbadger'),
        isTrue,
      );
      expect(
        isDurableMemoryCandidate('Loves Ralsei and indigo park art'),
        isTrue,
      );
      expect(
        isDurableMemoryCandidate('Prefers explicit art, mostly raccoons'),
        isTrue,
      );
      expect(
        isDurableMemoryCandidate('Collects plushies and sleeps with one'),
        isTrue,
      );
    });

    test('keeps first-person facts that are the user\'s own taste', () {
      expect(isDurableMemoryCandidate("I'm really into foxes"), isTrue);
      expect(isDurableMemoryCandidate('I collect Rambley merch'), isTrue);
    });

    test('keeps preferences about Arstar\'s behaviour', () {
      expect(
        isDurableMemoryCandidate('Wants Arstar to rank subscriptions weekly'),
        isTrue,
      );
    });

    test('filterMemoryCandidates keeps only the facts', () {
      expect(
        filterMemoryCandidates([
          "I'm here to help you",
          'His favourite artist is trashbadger',
          'Hello there',
          'Prefers safe art only on weekdays',
        ]),
        [
          'His favourite artist is trashbadger',
          'Prefers safe art only on weekdays',
        ],
      );
    });
  });

  group('post-id grounding', () {
    test('candidatePostIds finds id-shaped tokens only', () {
      expect(candidatePostIds('see #1234567 and 7654321, not 2026 or 42'), [
        1234567,
        7654321,
      ]);
      expect(candidatePostIds('no ids here'), isEmpty);
    });

    test('groundPostReferences drops unverified ids, keeps real ones', () {
      final grounded = groundPostReferences(
        'Try #1234567, or maybe 9999999, or 5555555!',
        {1234567},
      );
      expect(
        grounded,
        'Try #1234567, or maybe (no such post), '
        'or (no such post)!',
      );
    });

    test('groundPostReferences normalises verified ids to #id form', () {
      expect(
        groundPostReferences('post 1234567 is great', {1234567}),
        'post #1234567 is great',
      );
    });

    test('sanitiseReason strips id-shaped tokens', () {
      expect(sanitiseReason('like #7654321 a lot'), 'like a lot');
      expect(sanitiseReason('foxes at night'), 'foxes at night');
    });
  });

  group('parseRankedPosts', () {
    TastePost post(int id, {List<String> artists = const []}) =>
        TastePost(id: id, artists: artists, createdAt: DateTime(2026));

    test('lines are built from the shortlist, never from raw model ids', () {
      final shortlist = [
        post(111, artists: ['alpha']),
        post(222, artists: ['beta']),
        post(333),
      ];
      final ranked = parseRankedPosts(
        '222 — lovely lines\n'
        '999999 — totally made up\n'
        '111 — great fox energy',
        shortlist,
      );
      // The invented id is gone entirely; the forgotten candidate
      // keeps its shortlist place at the end.
      expect(ranked.map((r) => r.post.id), [222, 111, 333]);
      expect(ranked.first.line, '#222 by beta — lovely lines');
      expect(ranked.last.line, '#333 by unknown artist');
    });

    test('a fake id inside a reason is stripped', () {
      final shortlist = [
        post(111, artists: ['alpha']),
      ];
      final ranked = parseRankedPosts(
        '111 — reminds me of #8888888 honestly',
        shortlist,
      );
      expect(ranked.single.reason, 'reminds me of honestly');
      expect(ranked.single.line, isNot(contains('8888888')));
    });
  });
}
