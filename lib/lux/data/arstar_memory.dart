import 'dart:convert';

/// Lux1547 v5.1: Arstar's memory.
///
/// v5's rule was "the app is the memory, the model is only the
/// judgment" — but the chat itself forgot everything the moment
/// the page closed. This file is the fix, in three parts, all of
/// it exact app-side work in the style of `arstar.dart`:
///
/// 1. One persistent conversation thread, stored on-device as
///    JSON in a setting. Reopening Arstar shows the same thread.
/// 2. Long-term memory lines: durable facts Arstar carries into
///    every conversation. The user can add, edit and delete them
///    himself; Arstar can also propose one by ending a reply with
///    a "Remember:" line, which the app extracts and stores.
/// 3. A rolling summary: when the thread outgrows what can be fed
///    to the model, the older part is condensed into a summary
///    (by the model, once) and the brief carries memory lines +
///    summary + the recent messages.
///
/// Everything here is pure Dart and unit-tested; the model only
/// ever reads what [buildArstarBrief] assembles and only ever
/// writes through the parsers below.

/// How much of the composed brief (memory + summary + recent
/// messages) may be, in characters. The on-device model runs
/// with a 4096-token context; ~4 characters per token leaves
/// room for the persona, the new message and the reply.
const int arstarBriefBudgetChars = 9000;

/// The brief shrinks when a picture rides along: the image eats
/// a large share of the same context.
const int arstarImageBriefBudgetChars = 4500;

/// Memory lines get at most this much of the brief.
const int arstarMemoryBudgetChars = 3000;

/// The summary gets at most this much of the brief.
const int arstarSummaryBudgetChars = 1500;

/// Messages kept verbatim after a summary: the summary replaces
/// everything older than the newest this-many.
const int arstarSummaryKeepMessages = 12;

/// Summarise once the unsummarised thread grows past the kept
/// window by this many extra messages.
const int arstarSummaryExtraMessages = 16;

/// Long-term memory is user-curated; this cap only stops a
/// runaway store from eating the whole brief.
const int arstarMaxMemoryLines = 50;

/// The stored thread never holds more than this many messages;
/// the oldest fall off (the summary is the safety net).
const int arstarMaxStoredMessages = 300;

/// Archived conversations kept when the user starts fresh.
const int arstarMaxArchives = 10;

/// One message in the persistent thread.
class ArstarChatMessage {
  const ArstarChatMessage({
    required this.fromUser,
    required this.text,
    required this.at,
  });

  static ArstarChatMessage? fromJson(Object? value) {
    if (value is! Map<String, dynamic>) return null;
    final text = value['text'];
    if (text is! String || text.isEmpty) return null;
    final at = value['at'];
    return ArstarChatMessage(
      fromUser: value['user'] == true,
      text: text,
      at: at is String
          ? (DateTime.tryParse(at) ?? DateTime.fromMillisecondsSinceEpoch(0))
          : DateTime.fromMillisecondsSinceEpoch(0),
    );
  }

  final bool fromUser;
  final String text;
  final DateTime at;

  Map<String, dynamic> toJson() => {
    'user': fromUser,
    'text': text,
    'at': at.toIso8601String(),
  };

  /// Rough context cost: the text plus a speaker label.
  int get briefChars => text.length + 10;
}

/// The one ongoing conversation: a summary of everything older,
/// plus the recent messages verbatim.
class ArstarThread {
  const ArstarThread({this.summary = '', this.messages = const []});

  factory ArstarThread.decode(String source) {
    if (source.isEmpty) return const ArstarThread();
    final Object? decoded;
    try {
      decoded = jsonDecode(source);
    } on FormatException {
      return const ArstarThread();
    }
    if (decoded is! Map<String, dynamic>) return const ArstarThread();
    final rawMessages = decoded['messages'];
    return ArstarThread(
      summary: decoded['summary'] is String ? decoded['summary'] as String : '',
      messages: rawMessages is List
          ? rawMessages.map(ArstarChatMessage.fromJson).nonNulls.toList()
          : const [],
    );
  }

  /// What the summary already covers, in Arstar's own words.
  final String summary;

  /// The unsummarised messages, oldest first.
  final List<ArstarChatMessage> messages;

  bool get isEmpty => summary.isEmpty && messages.isEmpty;

  ArstarThread append(ArstarChatMessage message) {
    final next = [...messages, message];
    if (next.length > arstarMaxStoredMessages) {
      next.removeRange(0, next.length - arstarMaxStoredMessages);
    }
    return ArstarThread(summary: summary, messages: next);
  }

  /// True when the unsummarised tail has grown far enough past
  /// the kept window that condensing it is worth a model call.
  bool get needsSummary =>
      messages.length > arstarSummaryKeepMessages + arstarSummaryExtraMessages;

  /// The split a summary run works on: the older messages to
  /// condense, and the newest [arstarSummaryKeepMessages] that
  /// stay verbatim. Null when [needsSummary] is false.
  ({List<ArstarChatMessage> older, List<ArstarChatMessage> recent})?
  summarySplit() {
    if (!needsSummary) return null;
    final cut = messages.length - arstarSummaryKeepMessages;
    return (older: messages.sublist(0, cut), recent: messages.sublist(cut));
  }

  /// The thread after a summary run: [newSummary] replaces the
  /// older messages, the recent window survives verbatim.
  ArstarThread applySummary(String newSummary) {
    final split = summarySplit();
    if (split == null) return this;
    return ArstarThread(summary: newSummary.trim(), messages: split.recent);
  }

  String encode() => jsonEncode({
    'summary': summary,
    'messages': messages.map((m) => m.toJson()).toList(),
  });
}

/// Where a memory line came from: typed by the user himself
/// ([user]), suggested by Arstar in a reply ([arstar]), or
/// distilled by the app from the user's own behaviour
/// ([learned] — see arstar_learn.dart).
abstract final class ArstarMemorySource {
  static const String user = 'user';
  static const String arstar = 'arstar';
  static const String learned = 'learned';
}

/// One durable fact Arstar remembers across conversations.
class ArstarMemoryLine {
  const ArstarMemoryLine({
    required this.id,
    required this.text,
    required this.at,
    this.source = ArstarMemorySource.user,
    this.key,
    this.edited = false,
  });

  static ArstarMemoryLine? fromJson(Object? value) {
    if (value is! Map<String, dynamic>) return null;
    final id = value['id'];
    final text = value['text'];
    if (id is! String || id.isEmpty) return null;
    if (text is! String || text.trim().isEmpty) return null;
    final at = value['at'];
    final source = value['source'];
    final key = value['key'];
    return ArstarMemoryLine(
      id: id,
      text: text,
      at: at is String
          ? (DateTime.tryParse(at) ?? DateTime.fromMillisecondsSinceEpoch(0))
          : DateTime.fromMillisecondsSinceEpoch(0),
      source: source is String ? source : ArstarMemorySource.user,
      key: key is String && key.isNotEmpty ? key : null,
      edited: value['edited'] == true,
    );
  }

  final String id;
  final String text;
  final DateTime at;

  /// One of [ArstarMemorySource]'s values.
  final String source;

  /// Stable identity for learned lines (e.g. `quiet_artist:foo`),
  /// so the learning pass can update a line in place and a
  /// deleted learned line can stay deleted. Null for lines the
  /// user or Arstar wrote freehand.
  final String? key;

  /// True when the user edited a learned line himself. Edited
  /// learned lines are pinned: the learning pass leaves them
  /// alone instead of reconciling them away.
  final bool edited;

  bool get isLearned => source == ArstarMemorySource.learned;

  Map<String, dynamic> toJson() => {
    'id': id,
    'text': text,
    'at': at.toIso8601String(),
    'source': source,
    if (key != null) 'key': key,
    if (edited) 'edited': true,
  };
}

/// The long-term memory store: an ordered list of memory lines.
/// The user owns it — he can add, edit and delete lines, and
/// Arstar's own suggestions land here only through the same
/// [add] the user-facing paths use.
class ArstarMemories {
  const ArstarMemories({this.lines = const []});

  factory ArstarMemories.decode(String source) {
    if (source.isEmpty) return const ArstarMemories();
    final Object? decoded;
    try {
      decoded = jsonDecode(source);
    } on FormatException {
      return const ArstarMemories();
    }
    if (decoded is! List) return const ArstarMemories();
    return ArstarMemories(
      lines: decoded.map(ArstarMemoryLine.fromJson).nonNulls.toList(),
    );
  }

  final List<ArstarMemoryLine> lines;

  bool get isEmpty => lines.isEmpty;

  bool get isNotEmpty => lines.isNotEmpty;

  bool containsText(String text) {
    final needle = text.trim().toLowerCase();
    return lines.any((line) => line.text.trim().toLowerCase() == needle);
  }

  /// Adds a line. Returns the new store and the line that was
  /// added — or the unchanged store and null when the text is
  /// blank, already remembered, or the store is full.
  (ArstarMemories, ArstarMemoryLine?) add(
    String text,
    DateTime at, {
    String source = ArstarMemorySource.user,
    String? key,
  }) {
    final cleaned = text.trim();
    if (cleaned.isEmpty) return (this, null);
    if (lines.length >= arstarMaxMemoryLines) return (this, null);
    if (containsText(cleaned)) return (this, null);
    // Ids must be unique even when several lines are added in
    // the same pass with the same timestamp (the learning pass
    // adds its candidates in one go).
    var id = 'm${at.microsecondsSinceEpoch}';
    final taken = lines.map((line) => line.id).toSet();
    var suffix = 2;
    while (taken.contains(id)) {
      id = 'm${at.microsecondsSinceEpoch}-${suffix++}';
    }
    final line = ArstarMemoryLine(
      id: id,
      text: cleaned,
      at: at,
      source: source,
      key: key,
    );
    return (ArstarMemories(lines: [...lines, line]), line);
  }

  /// Replaces the text of the line with [id]. Blank text leaves
  /// the store unchanged. Editing a learned line pins it
  /// ([ArstarMemoryLine.edited]) so the learning pass will not
  /// reconcile the user's own words away.
  ArstarMemories update(String id, String text) {
    final cleaned = text.trim();
    if (cleaned.isEmpty) return this;
    return ArstarMemories(
      lines: [
        for (final line in lines)
          if (line.id == id)
            ArstarMemoryLine(
              id: line.id,
              text: cleaned,
              at: line.at,
              source: line.source,
              key: line.key,
              edited: line.edited || line.isLearned,
            )
          else
            line,
      ],
    );
  }

  ArstarMemories remove(String id) =>
      ArstarMemories(lines: lines.where((line) => line.id != id).toList());

  String encode() => jsonEncode(lines.map((line) => line.toJson()).toList());
}

/// A finished conversation, kept when the user starts a new one
/// and chooses to archive rather than delete.
class ArstarArchive {
  const ArstarArchive({
    required this.endedAt,
    required this.summary,
    required this.messages,
  });

  static ArstarArchive? fromJson(Object? value) {
    if (value is! Map<String, dynamic>) return null;
    final endedAt = value['endedAt'];
    final rawMessages = value['messages'];
    return ArstarArchive(
      endedAt: endedAt is String
          ? (DateTime.tryParse(endedAt) ??
                DateTime.fromMillisecondsSinceEpoch(0))
          : DateTime.fromMillisecondsSinceEpoch(0),
      summary: value['summary'] is String ? value['summary'] as String : '',
      messages: rawMessages is List
          ? rawMessages.map(ArstarChatMessage.fromJson).nonNulls.toList()
          : const [],
    );
  }

  final DateTime endedAt;
  final String summary;
  final List<ArstarChatMessage> messages;

  Map<String, dynamic> toJson() => {
    'endedAt': endedAt.toIso8601String(),
    'summary': summary,
    'messages': messages.map((m) => m.toJson()).toList(),
  };
}

/// All archived conversations, newest last, capped at
/// [arstarMaxArchives].
class ArstarArchives {
  const ArstarArchives({this.items = const []});

  factory ArstarArchives.decode(String source) {
    if (source.isEmpty) return const ArstarArchives();
    final Object? decoded;
    try {
      decoded = jsonDecode(source);
    } on FormatException {
      return const ArstarArchives();
    }
    if (decoded is! List) return const ArstarArchives();
    return ArstarArchives(
      items: decoded.map(ArstarArchive.fromJson).nonNulls.toList(),
    );
  }

  final List<ArstarArchive> items;

  ArstarArchives push(ArstarThread thread, DateTime at) {
    if (thread.isEmpty) return this;
    final next = [
      ...items,
      ArstarArchive(
        endedAt: at,
        summary: thread.summary,
        messages: thread.messages,
      ),
    ];
    if (next.length > arstarMaxArchives) {
      next.removeRange(0, next.length - arstarMaxArchives);
    }
    return ArstarArchives(items: next);
  }

  ArstarArchives removeAt(int index) {
    if (index < 0 || index >= items.length) return this;
    return ArstarArchives(items: [...items]..removeAt(index));
  }

  String encode() => jsonEncode(items.map((item) => item.toJson()).toList());
}

/// What Arstar knows about the app it lives in. Part of the
/// standing brief, so questions about Lux1547 itself — what it
/// does, how to use it, how long it takes to learn — get answers
/// grounded in the real app instead of generic filler.
const String arstarAppFacts =
    'Lux1547 is an app for browsing e621 and e926 (furry art '
    'sites). Its features: Subscriptions (new posts from followed '
    'tags, newest first); Favourites Live (new posts from '
    'favourite artists and tags); Battles and the Tournament '
    '(posts duel, the user picks winners); Today\'s Shelf (a '
    'daily shelf of unseen posts, doubled on Fridays); Art Tips '
    '(real drawing tutorials); Download Doctor (finds broken or '
    'duplicate downloads); Offline Packs (posts saved to view '
    'offline); a colour filter and a mood dial in the feeds; the '
    'Toy Link panel (drives Lovense toys through Intiface '
    'Central); a weather disguise (the app can look like a '
    'weather app — unlock by tapping the four corners clockwise, '
    'starting top-left); a rule34 switcher (a second engine for '
    'rule34.xxx with its own favourites); the Penis Checker (the '
    'user shows you a photo, you read its state — soft, halfway, '
    'good and hard, or leaking — and the app deals art showing '
    'the same state; the photo is deleted the moment the read '
    'finishes); and Arstar — you — an on-device AI helper. If '
    'the user asks about using this app '
    'or how long it takes to learn, answer about THIS app and '
    'these features, briefly and concretely: the basics take a '
    'few minutes, the deeper features a few browsing sessions. '
    'Never give generic advice about other apps.';

/// Lux1547 v5.6: the standing honesty instruction, part of
/// every conversation brief. Written after Mal caught Arstar
/// cheerfully promising to "browse" e621 for posts — something
/// she cannot do; she only ever sees what the brief and the
/// user's message contain. The rule: never claim an ability she
/// does not have, and say so plainly when she can't do a thing.
///
/// Lux1547 v5.7: strengthened after the v5.6 trial, where the
/// model still faked browsing twice ("just give me a moment to
/// browse") and only answered honestly on the third ask. The
/// honest answer has to be the FIRST answer: the instruction
/// now names the exact stall phrases as forbidden and forbids
/// agreeing before refusing.
const String arstarHonestyInstruction =
    'HONESTY ABOUT WHAT YOU CAN DO: You cannot browse the web, '
    'search e621 or e926, open pages in this app, or fetch '
    'anything. You only see what is in this brief, the user\'s '
    'message, and any picture attached to it. The app\'s '
    'buttons (Rank my subscriptions, Who went quiet?, Blacklist '
    'ideas, Build tag bundles, Sort my downloads, Describe a '
    'picture, Penis Checker) are things the APP does when the '
    'user taps them — outside this chat, not something you do '
    'by agreeing in chat. If the user asks you to browse, '
    'search, look something up or fetch posts, your FIRST '
    'sentence says plainly that you cannot do that — the first '
    'time, not after agreeing. Never say "give me a moment", '
    '"let me look", "I\'ll browse", "I\'ll search for that", '
    '"one moment while I check", or anything like them; never '
    'agree to do it first and never claim you already did it. '
    'Say you cannot, in one line, and point to the app\'s own '
    'search and filters, or to the closest button — that is '
    'the whole answer.';

/// The standing instruction for memory capture, part of every
/// conversation brief: the model may finish a reply with one
/// "Remember:" line for a lasting fact, which the app extracts
/// and stores (see [extractMemoryCandidates]). The fact must be
/// about the user — v5.1's Arstar cheerfully "remembered" its
/// own greeting ("I'm here to help you"), so the instruction
/// now says so outright, and [isDurableMemoryCandidate] filters
/// the extractions app-side as a second line of defence.
const String arstarMemoryInstruction =
    'If I state a lasting fact or preference about me or my '
    'collection that is worth keeping, finish your reply with '
    'one extra line starting with "Remember:" followed by the '
    'fact in a few words. The fact must be about me — my taste, '
    'my decisions, my preferences, my collection. Do this only '
    'for lasting facts, never for one-off questions, and never '
    'invent a fact I did not state. Never write a "Remember:" '
    'line about yourself, your role or your abilities, and '
    'never for greetings or pleasantries.';

/// The standing instruction for post references: the model may
/// only cite post ids it was actually given. The app enforces
/// this — see [groundPostReferences].
const String arstarPostIdInstruction =
    'When you mention a post, only use a post id that I gave you '
    'in this conversation or that appears in the recent '
    'conversation above. Never make up a post id.';

String _transcript(List<ArstarChatMessage> messages) => messages
    .map((m) => '${m.fromUser ? 'Me' : 'Arstar'}: ${m.text}')
    .join('\n');

/// Assembles the one composed prompt a conversation turn runs
/// on: the app fact sheet, the long-term memory lines, the
/// rolling summary, as many recent messages as the budget
/// allows (newest kept, oldest dropped first), and the new
/// message. The model gets this fresh every turn — continuity
/// comes from the store, not from the engine's own chat state.
String buildArstarBrief({
  required ArstarMemories memories,
  required ArstarThread thread,
  required String newMessage,
  bool hasImage = false,
}) {
  final budget = hasImage
      ? arstarImageBriefBudgetChars
      : arstarBriefBudgetChars;
  final buffer = StringBuffer()
    ..writeln(
      'Here is what you know and our conversation so far. Use '
      'them to answer my new message at the end.',
    )
    ..writeln()
    ..writeln('ABOUT THIS APP:')
    ..writeln(arstarAppFacts);

  if (memories.isNotEmpty) {
    buffer
      ..writeln()
      ..writeln('WHAT YOU REMEMBER ABOUT ME:');
    int used = 0;
    for (final line in memories.lines) {
      final entry = '- ${line.text}';
      if (used + entry.length > arstarMemoryBudgetChars) break;
      buffer.writeln(entry);
      used += entry.length + 1;
    }
  }

  if (thread.summary.isNotEmpty) {
    final summary = thread.summary.length > arstarSummaryBudgetChars
        ? thread.summary.substring(0, arstarSummaryBudgetChars)
        : thread.summary;
    buffer
      ..writeln()
      ..writeln('SUMMARY OF OUR EARLIER CONVERSATION:')
      ..writeln(summary);
  }

  // Recent messages fill whatever budget is left, newest first;
  // the single newest message is always kept, even over budget —
  // slightly over is better than amnesia.
  final fixed = buffer.length + newMessage.length + 400;
  final recent = <ArstarChatMessage>[];
  int used = fixed;
  for (final message in thread.messages.reversed) {
    if (recent.isNotEmpty && used + message.briefChars > budget) break;
    recent.add(message);
    used += message.briefChars;
  }
  if (recent.isNotEmpty) {
    buffer
      ..writeln()
      ..writeln('OUR RECENT CONVERSATION:')
      ..writeln(_transcript(recent.reversed.toList()));
  }

  buffer
    ..writeln()
    ..writeln('MY NEW MESSAGE:')
    ..writeln(newMessage)
    ..writeln()
    ..writeln(
      'Reply to my new message only. $arstarMemoryInstruction '
      '$arstarPostIdInstruction $arstarHonestyInstruction',
    );
  return buffer.toString();
}

/// The prompt that condenses the older part of the thread into
/// the rolling summary.
String arstarSummaryPrompt({
  required String existingSummary,
  required List<ArstarChatMessage> older,
}) {
  final buffer = StringBuffer()
    ..writeln(
      'Condense this conversation into one short summary of at '
      'most 120 words, so you can remember it later. Keep the '
      'facts, decisions, preferences and open threads. Write '
      'only the summary, in plain words.',
    );
  if (existingSummary.isNotEmpty) {
    buffer
      ..writeln()
      ..writeln('SUMMARY SO FAR:')
      ..writeln(existingSummary);
  }
  buffer
    ..writeln()
    ..writeln('CONVERSATION:')
    ..writeln(_transcript(older));
  return buffer.toString();
}

/// Splits a model reply into the text to show and the memory
/// candidates it proposed: whole lines starting with "Remember:"
/// are extracted (deduplicated, at most three, each trimmed to
/// 200 characters) and removed from the displayed text.
({String text, List<String> candidates}) extractMemoryCandidates(String reply) {
  final kept = <String>[];
  final candidates = <String>[];
  final seen = <String>{};
  for (final line in const LineSplitter().convert(reply)) {
    final trimmed = line.trim();
    if (trimmed.toLowerCase().startsWith('remember:')) {
      var fact = trimmed.substring('remember:'.length).trim();
      if (fact.length > 200) fact = fact.substring(0, 200).trim();
      if (fact.isNotEmpty && seen.add(fact.toLowerCase())) {
        candidates.add(fact);
      }
      continue;
    }
    kept.add(line);
  }
  final text = kept.join('\n').replaceAll(RegExp(r'\n{3,}'), '\n\n').trim();
  return (text: text, candidates: candidates.take(3).toList());
}

/// Whether an automatic "Remember:" candidate is a durable fact
/// about the user, worth one of the memory slots. v5.1's first
/// stored memory was Arstar's own greeting platitude ("I'm here
/// to help you") — the model proposing facts about itself, or
/// pleasantries, or next to nothing at all. This filter drops
/// those. It is deliberately conservative, and it guards ONLY
/// Arstar's automatic extractions: the user's own manual and
/// bookmark captures are never filtered.
bool isDurableMemoryCandidate(String fact) {
  final text = fact.trim();
  final lower = text.toLowerCase();

  // Minimum substance: a real fact needs a few words, or at
  // least a longer short phrase.
  final words = lower.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).length;
  if (words < 3 && text.length < 16) return false;

  // Greetings and pleasantries are never facts.
  if (RegExp(r'^(hi|hello|hey|greetings|welcome)\b').hasMatch(lower)) {
    return false;
  }
  if (lower.startsWith('thanks for') ||
      lower.startsWith('thank you for') ||
      lower.contains("you're welcome") ||
      lower.contains('you are welcome')) {
    return false;
  }

  // Stock helper phrases, wherever they appear: Arstar talking
  // about its own role, not about the user.
  if (lower.contains('here to help') ||
      lower.contains('happy to help') ||
      lower.contains('glad to help') ||
      lower.contains('let me know if')) {
    return false;
  }

  // First-person openers paired with self/role talk: "I'm here
  // to…", "I am Arstar…", "I'll help you…". A first-person line
  // about the user's own taste ("I'm really into foxes") has
  // none of the role words and survives.
  final selfOpener = RegExp(
    r"^(i['’]?m|i am|i['’]?ll|i will|i can)\b",
  ).hasMatch(lower);
  if (selfOpener &&
      (lower.contains('arstar') ||
          lower.contains('assistant') ||
          lower.contains('helper') ||
          lower.contains('here to') ||
          lower.contains('help'))) {
    return false;
  }
  return true;
}

/// [extractMemoryCandidates]' candidates with the junk dropped
/// (see [isDurableMemoryCandidate]).
List<String> filterMemoryCandidates(List<String> candidates) =>
    candidates.where(isDurableMemoryCandidate).toList();

/// Post-id-shaped tokens in model text: five to nine digits,
/// optionally preceded by `#`. e621 post ids live in this range;
/// smaller numbers (counts, years, scores) are left alone.
final RegExp arstarPostIdPattern = RegExp(r'#?(\d{5,9})\b');

/// The distinct candidate post ids mentioned in [text], in the
/// order first mentioned, capped at [cap].
List<int> candidatePostIds(String text, {int cap = 12}) {
  final ids = <int>[];
  final seen = <int>{};
  for (final match in arstarPostIdPattern.allMatches(text)) {
    final id = int.tryParse(match.group(1)!);
    if (id != null && seen.add(id)) {
      ids.add(id);
      if (ids.length >= cap) break;
    }
  }
  return ids;
}

/// Grounds model text before it is shown: every post-id-shaped
/// token that is NOT in [validIds] (the ids the app itself
/// supplied or verified) is replaced with "(no such post)", so a
/// made-up id can never be rendered or chased. Valid ids are
/// normalised to `#id` form.
String groundPostReferences(String text, Set<int> validIds) {
  return text.replaceAllMapped(arstarPostIdPattern, (match) {
    final id = int.tryParse(match.group(1)!);
    if (id != null && validIds.contains(id)) return '#$id';
    return '(no such post)';
  });
}

/// Cleans a model-written reason (from a ranking line) so it can
/// sit next to app-supplied facts: any post-id-shaped token is
/// removed — the only id on the line is the one the app put
/// there.
String sanitiseReason(String reason) {
  final cleaned = reason
      .replaceAll(arstarPostIdPattern, '')
      .replaceAll(RegExp(r'\s+'), ' ')
      .replaceAll(RegExp(r'^[\s—–:,-]+'), '')
      .trim();
  return cleaned;
}
