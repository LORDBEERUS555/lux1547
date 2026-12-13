import 'dart:async';
import 'dart:typed_data';

import 'package:e1547/client/client.dart';
import 'package:e1547/lux/lux.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

/// Lux1547 v5: Arstar — the on-device AI helper's home. Arstar is
/// a real small model (Gemma 3n E2B) running entirely on the
/// device; this page is where it is set up (one-time model
/// download), where the user talks to it in plain words, and where
/// its duties live as one-tap actions.
///
/// Lux1547 v5.1: the conversation is persistent — one ongoing
/// thread stored on-device (see arstar_memory.dart), with
/// long-term memory lines and a rolling summary, so reopening
/// Arstar continues where the user left off instead of starting
/// a new chat. Every post id Arstar mentions is grounded against
/// the app's own data before it is shown (see
/// groundPostReferences): made-up ids are dropped, never
/// rendered, and ranked results render as real post tiles.
class ArstarPage extends StatefulWidget {
  const ArstarPage({super.key, this.initialImage, this.initialPrompt});

  /// A picture to start the chat with (from a post's
  /// "Ask Arstar" action).
  final Uint8List? initialImage;

  /// A first question to go with [initialImage].
  final String? initialPrompt;

  @override
  State<ArstarPage> createState() => _ArstarPageState();
}

enum _Phase { checking, setup, downloading, ready }

class _ChatEntry {
  _ChatEntry({required this.fromUser, this.text = '', this.persisted = false});

  final bool fromUser;
  String text;

  /// True when this entry is part of the stored thread (free
  /// chat). Duty exchanges are session-only: they are not stored
  /// and never fed back to the model.
  final bool persisted;

  /// Set when the model call behind this entry failed; failed
  /// entries are shown but not stored.
  bool failed = false;

  /// Extra controls under the message (post chips, save buttons).
  Widget? actions;

  /// Small chips under the message: verified post links and
  /// "Remembered:" confirmations.
  final List<Widget> chips = [];
}

class _ArstarPageState extends State<ArstarPage> {
  late final ArstarService _service;
  final List<_ChatEntry> _entries = [];
  final TextEditingController _input = TextEditingController();
  final TextEditingController _tokenInput = TextEditingController();
  final ScrollController _scroll = ScrollController();

  _Phase _phase = _Phase.checking;
  int _downloadPercent = 0;
  String? _error;
  bool _busy = false;
  Uint8List? _attachedImage;
  bool _askedInitial = false;

  /// The persistent conversation and the long-term memory,
  /// decoded from settings at startup and saved back on change.
  late ArstarThread _thread;
  late ArstarMemories _memories;
  bool _threadLoaded = false;
  bool _summarizing = false;

  Settings get _settings => context.read<Settings>();

  @override
  void initState() {
    super.initState();
    final settings = context.read<Settings>();
    _service = ArstarService(settings: settings);
    _tokenInput.text = settings.arstarToken.value;
    _thread = ArstarThread.decode(settings.arstarThread.value);
    _memories = ArstarMemories.decode(settings.arstarMemories.value);
    _attachedImage = widget.initialImage;
    unawaited(_check());
  }

  @override
  void dispose() {
    _input.dispose();
    _tokenInput.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _saveThread() => _settings.arstarThread.value = _thread.encode();

  void _saveMemories() => _settings.arstarMemories.value = _memories.encode();

  Future<void> _check() async {
    try {
      final installed = await _service.isInstalled();
      if (!mounted) return;
      setState(() => _phase = installed ? _Phase.ready : _Phase.setup);
      if (installed) {
        _loadThreadEntries();
        _maybeAskInitial();
        unawaited(_learnInBackground());
      }
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _phase = _Phase.setup;
        _error = 'Arstar could not start: $e';
      });
    }
  }

  /// Shows the stored thread, once, when the page first becomes
  /// ready — the conversation continues, it does not restart.
  void _loadThreadEntries() {
    if (_threadLoaded) return;
    _threadLoaded = true;
    if (_thread.isEmpty) return;
    setState(() {
      for (final message in _thread.messages) {
        _entries.add(
          _ChatEntry(
            fromUser: message.fromUser,
            text: message.text,
            persisted: true,
          ),
        );
      }
    });
    _scrollDown();
  }

  /// One behavioural learning pass (arstar_learn.dart) so the
  /// auto-learned memory lines are fresh for this session.
  Future<void> _learnInBackground() async {
    try {
      final settings = _settings;
      if (await runArstarLearning(context.read<Client>(), settings)) {
        _memories = ArstarMemories.decode(settings.arstarMemories.value);
      }
    } on Object {
      // Learning is a bonus; the chat works without it.
    }
  }

  void _maybeAskInitial() {
    if (_askedInitial || widget.initialPrompt == null) return;
    _askedInitial = true;
    _input.text = widget.initialPrompt!;
    unawaited(_send());
  }

  void _scrollDown() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.jumpTo(_scroll.position.maxScrollExtent);
      }
    });
  }

  Future<void> _download() async {
    if (!_service.qwenSelected) {
      context.read<Settings>().arstarToken.value = _tokenInput.text.trim();
    }
    setState(() {
      _phase = _Phase.downloading;
      _downloadPercent = 0;
      _error = null;
    });
    try {
      await _service.download(
        onProgress: (percent) {
          if (mounted) setState(() => _downloadPercent = percent);
        },
      );
      if (!mounted) return;
      setState(() => _phase = _Phase.ready);
      _loadThreadEntries();
      _maybeAskInitial();
    } on ArstarException catch (e) {
      if (!mounted) return;
      setState(() {
        _phase = _Phase.setup;
        _error = e.message;
      });
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _phase = _Phase.setup;
        _error = 'The download failed: $e';
      });
    }
  }

  /// Sends one conversation turn: the brief (memory lines +
  /// summary + recent thread + the new message) is assembled
  /// app-side, the model answers it in a fresh engine chat, and
  /// the exchange is stored. The model's reply is processed
  /// before it is stored or settled: "Remember:" lines become
  /// memory lines, and every post id is grounded.
  Future<void> _send() async {
    final text = _input.text.trim();
    if (_busy || (text.isEmpty && _attachedImage == null)) return;
    final image = _attachedImage;
    final prompt = text.isEmpty ? describePicturePrompt : text;
    final displayText = text.isEmpty ? '(picture)' : text;
    final brief = buildArstarBrief(
      memories: _memories,
      thread: _thread,
      newMessage: prompt,
      hasImage: image != null,
    );
    setState(() {
      _entries.add(
        _ChatEntry(fromUser: true, text: displayText, persisted: true),
      );
      _input.clear();
      _attachedImage = null;
      _busy = true;
    });
    _thread = _thread.append(
      ArstarChatMessage(fromUser: true, text: displayText, at: DateTime.now()),
    );
    _saveThread();
    _scrollDown();
    final entry = await _streamAnswer(
      (service) => service.askConversation(brief, imageBytes: image),
      persisted: true,
    );
    if (!entry.failed) {
      await _finishTurn(entry);
      await _maybeSummarize();
    }
    if (mounted) setState(() => _busy = false);
    _scrollDown();
  }

  /// Post-processes a finished conversation reply: extracts the
  /// model's "Remember:" lines into the memory store, grounds
  /// its post ids, then stores the cleaned reply in the thread.
  Future<void> _finishTurn(_ChatEntry entry) async {
    final extracted = extractMemoryCandidates(entry.text);
    entry.text = extracted.text;
    await _groundEntry(entry);
    // Only Arstar's automatic extractions pass the sanity
    // filter — the user's own bookmark/manual captures never do.
    for (final candidate in filterMemoryCandidates(extracted.candidates)) {
      final (next, added) = _memories.add(
        candidate,
        DateTime.now(),
        source: ArstarMemorySource.arstar,
      );
      if (added == null) continue;
      _memories = next;
      _saveMemories();
      late final Chip chip;
      chip = Chip(
        label: Text('Remembered: ${added.text}'),
        onDeleted: () {
          setState(() {
            _memories = _memories.remove(added.id);
            entry.chips.remove(chip);
          });
          _saveMemories();
        },
      );
      entry.chips.add(chip);
    }
    _thread = _thread.append(
      ArstarChatMessage(fromUser: false, text: entry.text, at: DateTime.now()),
    );
    _saveThread();
    if (mounted) setState(() {});
  }

  /// When the thread outgrows the brief's recent window, asks
  /// the model once to condense the older part into the rolling
  /// summary. Best-effort: any failure leaves the thread as-is —
  /// the brief still caps by budget, so the worst case is older
  /// messages falling out of the window, never a broken chat.
  Future<void> _maybeSummarize() async {
    if (_summarizing || !_thread.needsSummary) return;
    final split = _thread.summarySplit();
    if (split == null) return;
    _summarizing = true;
    try {
      final summary = await _service.askOnce(
        arstarSummaryPrompt(
          existingSummary: _thread.summary,
          older: split.older,
        ),
      );
      if (summary.isNotEmpty) {
        _thread = _thread.applySummary(summary);
        _saveThread();
      }
    } on Object {
      // Left unsummarised on purpose; see the doc comment.
    } finally {
      _summarizing = false;
    }
  }

  /// Verifies post ids against the app's own data. Ids the
  /// lookup cannot confirm come back unverified — and unverified
  /// means dropped (see [groundPostReferences]).
  Future<Set<int>> _verifyPostIds(List<int> ids) async {
    try {
      final posts = await context.read<Client>().posts.byIds(ids: ids);
      return posts.map((post) => post.id).toSet();
    } on Object {
      return {};
    }
  }

  Future<String> _groundText(String text) async {
    final ids = candidatePostIds(text);
    if (ids.isEmpty) return text;
    return groundPostReferences(text, await _verifyPostIds(ids));
  }

  /// Grounds an entry's text and hangs a tappable chip under it
  /// for every verified post — the chips are built from the app's
  /// own data, never from the model's raw text.
  Future<void> _groundEntry(_ChatEntry entry) async {
    final ids = candidatePostIds(entry.text);
    if (ids.isEmpty) return;
    final valid = await _verifyPostIds(ids);
    entry.text = groundPostReferences(entry.text, valid);
    for (final id in ids.where(valid.contains)) {
      entry.chips.add(
        ActionChip(label: Text('#$id'), onPressed: () => _openPost(id)),
      );
    }
    if (mounted) setState(() {});
  }

  void _openPost(int id) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) => PostsPage(params: PostParams(tags: 'id:$id')),
      ),
    );
  }

  /// "Remember this": the user teaches Arstar from a message in
  /// the thread, with one tap.
  void _rememberEntry(_ChatEntry entry) {
    final (next, added) = _memories.add(entry.text, DateTime.now());
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          added == null
              ? 'Already in Arstar\'s memory (or memory is full).'
              : 'Arstar will remember that.',
        ),
      ),
    );
    if (added == null) return;
    _memories = next;
    _saveMemories();
  }

  /// Starting fresh is the user's choice, never forced: archive
  /// the old thread (kept, read-only, on the memory page) or
  /// delete it. Long-term memories survive either way.
  Future<void> _newConversation() async {
    final choice = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Start a new conversation?'),
        content: const Text(
          'Arstar keeps its long-term memories either way — those '
          'live under "What Arstar remembers". This conversation '
          'can be archived (kept, read-only) or deleted for good.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Keep talking'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop('delete'),
            child: const Text('Delete it'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop('archive'),
            child: const Text('Archive it'),
          ),
        ],
      ),
    );
    if (choice == null || !mounted) return;
    if (choice == 'archive') {
      final settings = _settings;
      settings.arstarArchives.value = ArstarArchives.decode(
        settings.arstarArchives.value,
      ).push(_thread, DateTime.now()).encode();
    }
    _thread = const ArstarThread();
    _saveThread();
    await _service.newChat();
    if (mounted) setState(_entries.clear);
  }

  Future<void> _openMemoryPage() async {
    await Navigator.of(
      context,
    ).push(MaterialPageRoute(builder: (context) => const ArstarMemoryPage()));
    // Memory lines may have been added, edited or deleted there;
    // the next brief must use the current store.
    if (mounted) {
      _memories = ArstarMemories.decode(_settings.arstarMemories.value);
    }
  }

  /// Runs a streaming model call into a fresh Arstar entry and
  /// returns the entry once the stream settles.
  Future<_ChatEntry> _streamAnswer(
    Stream<String> Function(ArstarService) call, {
    bool persisted = false,
  }) async {
    final entry = _ChatEntry(fromUser: false, persisted: persisted);
    setState(() => _entries.add(entry));
    _scrollDown();
    try {
      await for (final token in call(_service)) {
        entry.text += token;
        if (mounted) setState(() {});
      }
      if (entry.text.trim().isEmpty) {
        entry.text = 'Arstar had nothing to say to that.';
      }
    } on Object catch (e) {
      entry.failed = true;
      entry.text = 'Arstar ran into a problem: $e';
    }
    _scrollDown();
    return entry;
  }

  /// Runs a duty: app-side data gathering, then (usually) one model
  /// call, then an entry with the answer and any action controls.
  Future<void> _runDuty(
    Future<void> Function(_ChatEntry entry) duty, {
    required String label,
  }) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _entries.add(_ChatEntry(fromUser: true, text: label));
    });
    _scrollDown();
    final entry = _ChatEntry(fromUser: false, text: 'Working on it…');
    setState(() => _entries.add(entry));
    try {
      await duty(entry);
    } on Object catch (e) {
      // The raw exception goes to the debug log only — the chat
      // gets one human sentence (arstar_errors.dart) plus a way
      // to run the same duty again.
      debugPrint('Arstar duty "$label" failed: $e');
      entry.failed = true;
      entry.text = arstarDutyErrorMessage(e);
      entry.actions = ActionChip(
        avatar: const Icon(Icons.refresh, size: 16),
        label: const Text('Try again'),
        onPressed: () {
          if (_busy) return;
          unawaited(_runDuty(duty, label: label));
        },
      );
    } finally {
      if (mounted) setState(() => _busy = false);
      _scrollDown();
    }
  }

  Future<void> _dutyRank(_ChatEntry entry) async {
    final client = context.read<Client>();
    final profile = await fetchTasteProfile(client);
    if (profile.isEmpty) {
      entry.text =
          'You have no favourites yet, so Arstar has no taste to '
          'rank by. Favourite some posts first.';
      return;
    }
    final candidates = await fetchSubscriptionCandidates(client);
    final shortlist = shortlistByTaste(candidates, profile);
    if (shortlist.isEmpty) {
      entry.text = 'Nothing new in your subscriptions right now.';
      return;
    }
    entry.text = 'Ranking ${shortlist.length} new posts by your taste…';
    if (mounted) setState(() {});
    final answer = await _service.askOnce(rankingPrompt(profile, shortlist));
    // The fake-id fix: the list is rendered from the app's own
    // shortlist data (ids, artists), with the model's words kept
    // only as cleaned reasons — its raw text is never shown. The
    // results render as real post tiles fetched by the app.
    final ranked = parseRankedPosts(answer, shortlist);
    entry.text =
        'Ranked by your taste, best first:\n'
        '${ranked.map((r) => r.line).join('\n')}';
    try {
      final posts = await client.posts.byIds(
        ids: ranked.take(10).map((r) => r.post.id).toList(),
      );
      if (posts.isNotEmpty) {
        entry.actions = Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final post in posts)
              SizedBox(width: 104, height: 104, child: PostTile(post: post)),
          ],
        );
      }
    } on Object {
      // The tiles are a bonus; the grounded list above stands.
    }
    if (mounted) setState(() {});
  }

  Future<void> _dutyQuiet(_ChatEntry entry) async {
    final client = context.read<Client>();
    final profile = await fetchTasteProfile(client);
    if (profile.isEmpty) {
      entry.text = 'No favourites yet — nobody to miss.';
      return;
    }
    final quiet = await fetchQuietArtists(client, profile);
    if (quiet.isEmpty) {
      entry.text = 'None of your favourite artists have gone quiet.';
      return;
    }
    entry.text = await _groundText(
      await _service.askOnce(quietArtistsPrompt(quiet, DateTime.now())),
    );
    if (mounted) setState(() {});
  }

  Future<void> _dutyBlacklist(_ChatEntry entry) async {
    final client = context.read<Client>();
    final profile = await fetchTasteProfile(client);
    final candidates = await fetchBlacklistCandidates(client, profile);
    if (candidates.isEmpty) {
      entry.text =
          'No blacklist ideas — nothing you keep looking at without '
          'ever favouriting it.';
      return;
    }
    entry.text = await _groundText(
      await _service.askOnce(blacklistPrompt(candidates)),
    );
    final added = <String>{};
    entry.actions = StatefulBuilder(
      builder: (context, setLocal) => Wrap(
        spacing: 8,
        children: [
          for (final tag in candidates)
            ActionChip(
              label: Text(added.contains(tag) ? 'Blocked: $tag' : 'Block $tag'),
              onPressed: added.contains(tag)
                  ? null
                  : () async {
                      final traits = client.traits.value;
                      await client.accounts.push(
                        traits: traits.copyWith(
                          denylist: [...traits.denylist, tag],
                        ),
                      );
                      setLocal(() => added.add(tag));
                    },
            ),
        ],
      ),
    );
    if (mounted) setState(() {});
  }

  Future<void> _dutyBundles(_ChatEntry entry) async {
    final client = context.read<Client>();
    final settings = context.read<Settings>();
    final favourites = await fetchFavouriteFacts(client);
    final seeds = bundleSeeds(favourites);
    if (seeds.isEmpty) {
      entry.text = 'Not enough favourites yet to build bundles from.';
      return;
    }
    final answer = await _service.askOnce(bundlePrompt(seeds));
    final names = parseBundleNames(answer, seeds);
    entry.text = await _groundText(answer);
    final saved = <String>{};
    entry.actions = StatefulBuilder(
      builder: (context, setLocal) => Wrap(
        spacing: 8,
        children: [
          for (final seed in seeds)
            ActionChip(
              label: Text(
                saved.contains(seed.artist)
                    ? 'Saved: ${names[seed.artist]}'
                    : 'Save "${names[seed.artist]}"',
              ),
              onPressed: saved.contains(seed.artist)
                  ? null
                  : () {
                      final identity = client.identity.id;
                      final current = bundlesForIdentity(
                        settings.tagBundles.value,
                        identity,
                      );
                      settings.tagBundles.value = storeBundlesForIdentity(
                        settings.tagBundles.value,
                        identity,
                        current.add(
                          TagBundle(
                            name: names[seed.artist]!,
                            tags: seed.query,
                          ),
                        ),
                      );
                      setLocal(() => saved.add(seed.artist));
                    },
            ),
        ],
      ),
    );
    if (mounted) setState(() {});
  }

  Future<void> _dutySortDownloads(_ChatEntry entry) async {
    final client = context.read<Client>();
    final settings = context.read<Settings>();
    if ((settings.downloadPath.value ?? '').isEmpty) {
      entry.text =
          'No download folder is set, so there is nothing to sort. '
          'Set one in Settings first.';
      return;
    }
    final result = await sortDownloadsByArtist(client, settings);
    entry.text = result.moved == 0
        ? 'Nothing to sort — no downloads with a known artist were '
              'found loose in the download folder.'
        : 'Sorted ${result.moved} downloads into artist folders. '
              '${result.skipped} files were left where they were.';
    if (mounted) setState(() {});
  }

  Future<void> _pickImage() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.image,
      withData: true,
    );
    final bytes = result?.files.single.bytes;
    if (bytes != null && mounted) {
      setState(() => _attachedImage = bytes);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      // Lux1547 v4.1 rule: top-level pages carry the drawer.
      drawer: const RouterDrawer(),
      appBar: AppBar(
        title: const Text('Arstar'),
        actions: [
          if (_phase == _Phase.ready) ...[
            IconButton(
              icon: const Icon(Icons.add_comment_outlined),
              tooltip: 'New conversation',
              onPressed: _busy ? null : () => unawaited(_newConversation()),
            ),
            PopupMenuButton<String>(
              onSelected: (value) async {
                if (value == 'memory') {
                  await _openMemoryPage();
                } else if (value == 'setup') {
                  setState(() => _phase = _Phase.setup);
                } else if (value == 'delete') {
                  await _service.deleteModel();
                  if (mounted) setState(() => _phase = _Phase.setup);
                }
              },
              itemBuilder: (context) => const [
                PopupMenuItem(
                  value: 'memory',
                  child: Text('What Arstar remembers'),
                ),
                PopupMenuItem(value: 'setup', child: Text('Engine & model')),
                PopupMenuItem(value: 'delete', child: Text('Delete model')),
              ],
            ),
          ],
        ],
      ),
      body: switch (_phase) {
        _Phase.checking => const Center(child: CircularProgressIndicator()),
        _Phase.downloading => _downloadingView(),
        _Phase.setup => _setupView(),
        _Phase.ready => _chatView(),
      },
    );
  }

  Widget _downloadingView() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.auto_awesome, size: 48),
            const SizedBox(height: 16),
            Text(
              'Downloading Arstar — $_downloadPercent%',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 16),
            LinearProgressIndicator(value: _downloadPercent / 100),
            const SizedBox(height: 12),
            const Text(
              'This is the big one-time download. Keep the app open; '
              'after this, Arstar works fully offline.',
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }

  Widget _setupView() {
    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        const Icon(Icons.auto_awesome, size: 48),
        const SizedBox(height: 16),
        Text(
          'Meet Arstar',
          style: Theme.of(context).textTheme.headlineSmall,
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 16),
        _enginePicker(),
        const SizedBox(height: 16),
        if (_service.qwenSelected)
          ..._qwenSetupChildren()
        else ...[
          const Text(
            'Arstar is a real AI helper — Google\'s Gemma 3n E2B — '
            'that runs entirely on this device. No cloud, no account '
            'with any AI service, nothing you ask it ever leaves the '
            'phone. It ranks your subscriptions by your taste, watches '
            'for artists who go quiet, suggests blacklist tags, builds '
            'tag bundles, sorts downloads, and can look at pictures '
            'and describe them. It also remembers: your conversation '
            'continues where you left it, and it keeps long-term '
            'memories you can see and edit under "What Arstar '
            'remembers".',
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 16),
          const Text(
            'The model is a one-time 3.1 GB download from Google\'s '
            'own Hugging Face page. Google gates it behind its Gemma '
            'licence, so the download needs a free Hugging Face read '
            'token that belongs to you:',
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 16),
          OutlinedButton.icon(
            icon: const Icon(Icons.open_in_new),
            label: const Text('1. Accept the Gemma licence'),
            onPressed: () => launchUrl(
              Uri.parse(ArstarModel.licenceUrl),
              mode: LaunchMode.externalApplication,
            ),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            icon: const Icon(Icons.open_in_new),
            label: const Text('2. Create a free read token'),
            onPressed: () => launchUrl(
              Uri.parse(ArstarModel.tokenUrl),
              mode: LaunchMode.externalApplication,
            ),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _tokenInput,
            obscureText: true,
            autocorrect: false,
            enableSuggestions: false,
            decoration: const InputDecoration(
              labelText: 'Hugging Face read token',
              hintText: 'hf_…',
              border: OutlineInputBorder(),
            ),
          ),
          if (_error != null) ...[
            const SizedBox(height: 12),
            Text(
              _error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
              textAlign: TextAlign.center,
            ),
          ],
          const SizedBox(height: 16),
          FilledButton.icon(
            icon: const Icon(Icons.download),
            label: const Text('Download Arstar (3.1 GB)'),
            onPressed: _download,
          ),
          const SizedBox(height: 8),
          const Text(
            'Wi-Fi recommended. The token is stored only on this '
            'device and is used only for this download.',
            textAlign: TextAlign.center,
          ),
        ],
      ],
    );
  }

  /// Lux1547 v5.6: setup for the trial brain. No token, no
  /// licence — the repo is ungated; the app verifies the files
  /// against a known-good fingerprint after downloading.
  List<Widget> _qwenSetupChildren() {
    final supported = QwenArstarEngine.isSupportedPlatform;
    return [
      const Text(
        'The trial brain is Qwen3-VL 4B — a different AI that '
        'runs entirely on this device, like Gemma, but without '
        'Gemma\'s habit of refusing adult art. It ranks your '
        'subscriptions, watches for quiet artists, and looks at '
        'pictures exactly the way Gemma did: Arstar\'s memories '
        'and your conversation live in the app, not the brain, '
        'and carry over untouched.',
        textAlign: TextAlign.center,
      ),
      const SizedBox(height: 16),
      const Text(
        'The download is about 3.0 GB from Hugging Face — no '
        'token and no licence to accept this time. On Windows '
        'it also fetches a small runner program (llama-server) '
        'that the app starts on this PC only; nothing you ask '
        'Arstar ever leaves the machine.',
        textAlign: TextAlign.center,
      ),
      if (!supported) ...[
        const SizedBox(height: 16),
        const Text(
          'The trial brain runs on Android and Windows in this '
          'build, so it cannot be downloaded here.',
          textAlign: TextAlign.center,
        ),
      ],
      if (_error != null) ...[
        const SizedBox(height: 12),
        Text(
          _error!,
          style: TextStyle(color: Theme.of(context).colorScheme.error),
          textAlign: TextAlign.center,
        ),
      ],
      const SizedBox(height: 16),
      FilledButton.icon(
        icon: const Icon(Icons.download),
        label: const Text('Download the Qwen brain (3.0 GB)'),
        onPressed: supported ? _download : null,
      ),
      const SizedBox(height: 8),
      const Text(
        'Wi-Fi recommended. Gemma stays installed either way — '
        'flip back any time.',
        textAlign: TextAlign.center,
      ),
    ];
  }

  /// Lux1547 v5.6: flips Arstar's brain. Gemma stays the
  /// default; picking Qwen arms the trial (its model still
  /// needs its one-time download, offered in the setup view).
  Future<void> _setEngine(String? value) async {
    if (value == null || value == _settings.arstarEngine.value) return;
    setState(() => _settings.arstarEngine.value = value);
    if (value == 'gemma') await _service.shutdownQwen();
    if (mounted) await _check();
  }

  Widget _enginePicker() {
    return Card(
      child: RadioGroup<String>(
        groupValue: _settings.arstarEngine.value,
        onChanged: (value) => unawaited(_setEngine(value)),
        child: const Column(
          children: [
            RadioListTile<String>(
              value: 'gemma',
              title: Text('Gemma 3n E2B — default'),
              subtitle: Text(
                'Arstar\'s original brain, by Google. Fast, '
                'but it refuses or hedges around adult art.',
              ),
            ),
            RadioListTile<String>(
              value: 'qwen',
              title: Text('Qwen3-VL 4B — trial'),
              subtitle: Text(
                'The new brain: describes adult art plainly. '
                'Runs on Android and Windows; may be slower — '
                'the speed line in chat keeps score.',
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _chatView() {
    return Column(
      children: [
        ValueListenableBuilder<String>(
          valueListenable: _settings.arstarLastSpeed,
          builder: (context, raw, child) {
            final speed = ArstarSpeed.decode(raw);
            if (speed == null) return const SizedBox.shrink();
            return Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
              child: Text(
                speed.describe(),
                style: Theme.of(context).textTheme.bodySmall,
                textAlign: TextAlign.center,
              ),
            );
          },
        ),
        Expanded(
          child: ListView.builder(
            controller: _scroll,
            padding: const EdgeInsets.all(12),
            itemCount: _entries.length,
            itemBuilder: (context, index) {
              final entry = _entries[index];
              return ArstarBubble(
                fromUser: entry.fromUser,
                text: entry.text,
                maxWidth: arstarBubbleMaxWidth(
                  MediaQuery.of(context).size.width,
                ),
                actions: entry.actions,
                chips: entry.chips,
                onRemember:
                    entry.persisted &&
                        entry.text.isNotEmpty &&
                        entry.text != '(picture)'
                    ? () => _rememberEntry(entry)
                    : null,
              );
            },
          ),
        ),
        _dutyChips(),
        if (_attachedImage != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 0),
            child: Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: Image.memory(
                    _attachedImage!,
                    width: 48,
                    height: 48,
                    fit: BoxFit.cover,
                  ),
                ),
                const SizedBox(width: 8),
                const Text('Picture attached'),
                IconButton(
                  icon: const Icon(Icons.close),
                  onPressed: () => setState(() => _attachedImage = null),
                ),
              ],
            ),
          ),
        SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
            child: Row(
              children: [
                IconButton(
                  icon: const Icon(Icons.image),
                  tooltip: 'Attach a picture',
                  onPressed: _busy ? null : _pickImage,
                ),
                Expanded(
                  child: TextField(
                    controller: _input,
                    minLines: 1,
                    maxLines: 4,
                    decoration: const InputDecoration(
                      hintText: 'Ask Arstar…',
                      border: OutlineInputBorder(),
                    ),
                    onSubmitted: (_) => unawaited(_send()),
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.send),
                  tooltip: 'Send',
                  onPressed: _busy ? null : () => unawaited(_send()),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _dutyChips() {
    final chips = <(String, Future<void> Function(_ChatEntry))>[
      ('Rank my subscriptions', _dutyRank),
      ('Who went quiet?', _dutyQuiet),
      ('Blacklist ideas', _dutyBlacklist),
      ('Build tag bundles', _dutyBundles),
      ('Sort my downloads', _dutySortDownloads),
    ];
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Row(
        children: [
          for (final (label, duty) in chips)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: ActionChip(
                avatar: const Icon(Icons.auto_awesome, size: 16),
                label: Text(label),
                onPressed: _busy
                    ? null
                    : () => unawaited(_runDuty(duty, label: label)),
              ),
            ),
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: ActionChip(
              avatar: const Icon(Icons.image_search, size: 16),
              label: const Text('Describe a picture'),
              onPressed: _busy
                  ? null
                  : () async {
                      if (_attachedImage == null) await _pickImage();
                      if (_attachedImage == null || !mounted) return;
                      final image = _attachedImage!;
                      setState(() {
                        _attachedImage = null;
                        _busy = true;
                        _entries.add(
                          _ChatEntry(fromUser: true, text: '(picture)'),
                        );
                      });
                      final entry = await _streamAnswer(
                        (service) => service.ask(
                          describePicturePrompt,
                          imageBytes: image,
                        ),
                      );
                      if (!entry.failed) await _groundEntry(entry);
                      if (mounted) setState(() => _busy = false);
                    },
            ),
          ),
        ],
      ),
    );
  }
}
