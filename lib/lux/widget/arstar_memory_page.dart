import 'package:e1547/lux/lux.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';

/// Lux1547 v5.1: "What Arstar remembers" — the user's own page
/// for Arstar's long-term memory. He teaches Arstar himself here:
/// add a memory line, edit one, delete one. Arstar's own
/// suggestions land in the same list and are just as removable.
/// Archived conversations (kept when he started a new thread and
/// chose "archive") live at the bottom, viewable and deletable.
class ArstarMemoryPage extends StatefulWidget {
  const ArstarMemoryPage({super.key});

  @override
  State<ArstarMemoryPage> createState() => _ArstarMemoryPageState();
}

class _ArstarMemoryPageState extends State<ArstarMemoryPage> {
  late ArstarMemories _memories;
  late ArstarArchives _archives;
  final TextEditingController _newMemory = TextEditingController();

  Settings get _settings => context.read<Settings>();

  @override
  void initState() {
    super.initState();
    _memories = ArstarMemories.decode(_settings.arstarMemories.value);
    _archives = ArstarArchives.decode(_settings.arstarArchives.value);
  }

  @override
  void dispose() {
    _newMemory.dispose();
    super.dispose();
  }

  void _saveMemories() => _settings.arstarMemories.value = _memories.encode();

  /// Deletes a line. Deleting an auto-learned line also records
  /// its key in the suppression store, so the learning pass
  /// never silently re-learns a fact the user threw away.
  void _deleteMemory(ArstarMemoryLine line) {
    setState(() => _memories = _memories.remove(line.id));
    _saveMemories();
    final key = line.key;
    if (line.isLearned && key != null) {
      final suppressed = decodeSuppressedKeys(
        _settings.arstarSuppressedLearned.value,
      );
      suppressed.add(key);
      _settings.arstarSuppressedLearned.value = encodeSuppressedKeys(
        suppressed,
      );
    }
  }

  void _saveArchives() => _settings.arstarArchives.value = _archives.encode();

  void _addMemory() {
    final (next, added) = _memories.add(_newMemory.text, DateTime.now());
    if (added == null) {
      final full = _memories.lines.length >= arstarMaxMemoryLines;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            full
                ? 'Arstar\'s memory is full ($arstarMaxMemoryLines '
                      'lines). Delete one first.'
                : 'Already remembered, or nothing to remember.',
          ),
        ),
      );
      return;
    }
    setState(() {
      _memories = next;
      _newMemory.clear();
    });
    _saveMemories();
  }

  Future<void> _editMemory(ArstarMemoryLine line) async {
    final controller = TextEditingController(text: line.text);
    final saved = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Edit memory'),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLines: 3,
          decoration: const InputDecoration(
            hintText: 'What should Arstar remember?',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (saved != true || !mounted) return;
    setState(() => _memories = _memories.update(line.id, controller.text));
    _saveMemories();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('What Arstar remembers')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text(
            'Arstar carries these lines into every conversation. '
            'Add your own, fix Arstar\'s, delete anything that '
            'should not be kept. Lines marked "Learned" were '
            'distilled by the app from your own favourites and '
            'browsing — delete one and it stays deleted.',
          ),
          const SizedBox(height: 16),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: TextField(
                  controller: _newMemory,
                  maxLines: 2,
                  decoration: const InputDecoration(
                    labelText: 'Teach Arstar something',
                    hintText: 'e.g. My favourite artist is …',
                    border: OutlineInputBorder(),
                  ),
                  onSubmitted: (_) => _addMemory(),
                ),
              ),
              const SizedBox(width: 8),
              FilledButton.icon(
                icon: const Icon(Icons.add),
                label: const Text('Save'),
                onPressed: _addMemory,
              ),
            ],
          ),
          const SizedBox(height: 16),
          if (_memories.isEmpty)
            const Text('Nothing remembered yet.')
          else
            for (final line in _memories.lines)
              Card(
                child: ListTile(
                  leading: Icon(switch (line.source) {
                    ArstarMemorySource.learned => Icons.insights,
                    ArstarMemorySource.arstar => Icons.auto_awesome,
                    _ => Icons.person,
                  }),
                  title: Text(line.text),
                  subtitle: Text(
                    '${switch (line.source) {
                      ArstarMemorySource.learned => 'Learned from your activity',
                      ArstarMemorySource.arstar => 'Suggested by Arstar',
                      _ => 'Added by you',
                    }} · ${_dateLabel(line.at)}',
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        icon: const Icon(Icons.edit),
                        tooltip: 'Edit',
                        onPressed: () => _editMemory(line),
                      ),
                      IconButton(
                        icon: const Icon(Icons.delete),
                        tooltip: 'Forget this',
                        onPressed: () => _deleteMemory(line),
                      ),
                    ],
                  ),
                ),
              ),
          if (_archives.items.isNotEmpty) ...[
            const SizedBox(height: 24),
            Text(
              'Past conversations',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            for (int i = 0; i < _archives.items.length; i++)
              Card(
                child: ListTile(
                  title: Text(
                    'Conversation from ${_dateLabel(_archives.items[i].endedAt)}',
                  ),
                  subtitle: Text(
                    '${_archives.items[i].messages.length} messages',
                  ),
                  trailing: IconButton(
                    icon: const Icon(Icons.delete),
                    tooltip: 'Delete this conversation',
                    onPressed: () {
                      setState(() => _archives = _archives.removeAt(i));
                      _saveArchives();
                    },
                  ),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (context) =>
                          _ArchiveViewPage(archive: _archives.items[i]),
                    ),
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }
}

String _dateLabel(DateTime at) =>
    '${at.year}-${at.month.toString().padLeft(2, '0')}-'
    '${at.day.toString().padLeft(2, '0')}';

/// A read-only look at one archived conversation.
class _ArchiveViewPage extends StatelessWidget {
  const _ArchiveViewPage({required this.archive});

  final ArstarArchive archive;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Past conversation')),
      body: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          if (archive.summary.isNotEmpty) ...[
            const Text(
              'Summary of the earlier part:',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 4),
            Text(archive.summary),
            const SizedBox(height: 16),
          ],
          for (final message in archive.messages)
            Align(
              alignment: message.fromUser
                  ? Alignment.centerRight
                  : Alignment.centerLeft,
              child: Container(
                margin: const EdgeInsets.symmetric(vertical: 4),
                padding: const EdgeInsets.all(12),
                constraints: BoxConstraints(
                  maxWidth: MediaQuery.of(context).size.width * 0.85,
                ),
                decoration: BoxDecoration(
                  color: message.fromUser
                      ? Theme.of(context).colorScheme.primaryContainer
                      : Theme.of(context).colorScheme.surfaceContainerHigh,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: SelectableText(message.text),
              ),
            ),
        ],
      ),
    );
  }
}
