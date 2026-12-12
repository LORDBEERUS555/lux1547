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
  _ChatEntry({required this.fromUser, this.text = ''});

  final bool fromUser;
  String text;

  /// Extra controls under the message (post chips, save buttons).
  Widget? actions;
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

  @override
  void initState() {
    super.initState();
    _service = ArstarService(settings: context.read<Settings>());
    _tokenInput.text = context.read<Settings>().arstarToken.value;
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

  Future<void> _check() async {
    try {
      final installed = await _service.isInstalled();
      if (!mounted) return;
      setState(() => _phase = installed ? _Phase.ready : _Phase.setup);
      if (installed) _maybeAskInitial();
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _phase = _Phase.setup;
        _error = 'Arstar could not start: $e';
      });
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
    context.read<Settings>().arstarToken.value = _tokenInput.text.trim();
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

  Future<void> _send() async {
    final text = _input.text.trim();
    if (_busy || (text.isEmpty && _attachedImage == null)) return;
    final image = _attachedImage;
    final prompt = text.isEmpty ? describePicturePrompt : text;
    setState(() {
      _entries.add(
        _ChatEntry(fromUser: true, text: text.isEmpty ? '(picture)' : text),
      );
      _input.clear();
      _attachedImage = null;
      _busy = true;
    });
    _scrollDown();
    await _streamAnswer((service) => service.ask(prompt, imageBytes: image));
  }

  /// Runs a streaming model call into a fresh Arstar entry.
  Future<void> _streamAnswer(
    Stream<String> Function(ArstarService) call,
  ) async {
    final entry = _ChatEntry(fromUser: false);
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
      entry.text = 'Arstar ran into a problem: $e';
    } finally {
      if (mounted) setState(() => _busy = false);
      _scrollDown();
    }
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
      entry.text = 'That duty hit a problem: $e';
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
    final ranked = parseRanking(
      answer,
      shortlist.map((post) => post.id).toList(),
    );
    entry.text = answer;
    entry.actions = Wrap(
      spacing: 8,
      children: [
        for (final id in ranked.take(10))
          ActionChip(
            label: Text('#$id'),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (context) =>
                    PostsPage(params: PostParams(tags: 'id:$id')),
              ),
            ),
          ),
      ],
    );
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
    entry.text = await _service.askOnce(
      quietArtistsPrompt(quiet, DateTime.now()),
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
    entry.text = await _service.askOnce(blacklistPrompt(candidates));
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
    entry.text = answer;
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
              icon: const Icon(Icons.refresh),
              tooltip: 'New chat',
              onPressed: _busy
                  ? null
                  : () async {
                      await _service.newChat();
                      if (mounted) setState(_entries.clear);
                    },
            ),
            PopupMenuButton<String>(
              onSelected: (value) async {
                if (value == 'setup') {
                  setState(() => _phase = _Phase.setup);
                } else if (value == 'delete') {
                  await _service.deleteModel();
                  if (mounted) setState(() => _phase = _Phase.setup);
                }
              },
              itemBuilder: (context) => const [
                PopupMenuItem(value: 'setup', child: Text('Model & token')),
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
        const SizedBox(height: 12),
        const Text(
          'Arstar is a real AI helper — Google\'s Gemma 3n E2B — '
          'that runs entirely on this device. No cloud, no account '
          'with any AI service, nothing you ask it ever leaves the '
          'phone. It ranks your subscriptions by your taste, watches '
          'for artists who go quiet, suggests blacklist tags, builds '
          'tag bundles, sorts downloads, and can look at pictures '
          'and describe them.',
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
    );
  }

  Widget _chatView() {
    return Column(
      children: [
        Expanded(
          child: ListView.builder(
            controller: _scroll,
            padding: const EdgeInsets.all(12),
            itemCount: _entries.length,
            itemBuilder: (context, index) {
              final entry = _entries[index];
              return Align(
                alignment: entry.fromUser
                    ? Alignment.centerRight
                    : Alignment.centerLeft,
                child: Container(
                  margin: const EdgeInsets.symmetric(vertical: 4),
                  padding: const EdgeInsets.all(12),
                  constraints: BoxConstraints(
                    maxWidth: MediaQuery.of(context).size.width * 0.85,
                  ),
                  decoration: BoxDecoration(
                    color: entry.fromUser
                        ? Theme.of(context).colorScheme.primaryContainer
                        : Theme.of(context).colorScheme.surfaceContainerHigh,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SelectableText(entry.text),
                      if (entry.actions != null) ...[
                        const SizedBox(height: 8),
                        entry.actions!,
                      ],
                    ],
                  ),
                ),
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
                      await _streamAnswer(
                        (service) => service.ask(
                          describePicturePrompt,
                          imageBytes: image,
                        ),
                      );
                    },
            ),
          ),
        ],
      ),
    );
  }
}
