import 'dart:async';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:e1547/client/client.dart';
import 'package:e1547/lux/lux.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/task/task.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as path;
import 'package:saf_stream/saf_stream.dart';
import 'package:saf_util/saf_util.dart';

/// Lux1547 v4: the Download Doctor. Scans the download folder
/// against the app's download records and lists duplicates and
/// broken files. Nothing is ever deleted without being listed
/// here first, with a per-item action.
class DownloadDoctorPage extends StatefulWidget {
  const DownloadDoctorPage({super.key});

  @override
  State<DownloadDoctorPage> createState() => _DownloadDoctorPageState();
}

class _DownloadDoctorPageState extends State<DownloadDoctorPage> {
  List<DoctorIssue> _issues = const [];
  Map<String, String> _uris = const {};
  bool _scanning = true;
  String? _note;

  TaskRepository get _repository =>
      TaskRepository(database: context.read<Client>().storage.sqlite);

  int get _identity => context.read<Client>().identity.id;

  @override
  void initState() {
    super.initState();
    unawaited(_scan());
  }

  Future<void> _scan() async {
    final settings = context.read<Settings>();
    final directory = settings.downloadPath.value ?? '';
    setState(() {
      _scanning = true;
      _note = null;
    });
    try {
      final files = <DoctorFile>[];
      final uris = <String, String>{};
      if (Platform.isAndroid) {
        final documents = await SafUtil().list(directory);
        for (final document in documents) {
          if (document.isDir) continue;
          uris[document.name] = document.uri;
          files.add(
            DoctorFile(
              name: document.name,
              size: document.length,
              modified: DateTime.fromMillisecondsSinceEpoch(
                document.lastModified,
              ),
            ),
          );
        }
        await _hashDuplicates(files, (file) async {
          final bytes = await SafStream().readFileBytes(uris[file.name]!);
          return md5.convert(bytes).toString();
        });
      } else {
        final dir = Directory(directory);
        if (dir.existsSync()) {
          await for (final entity in dir.list()) {
            if (entity is! File) continue;
            final stat = entity.statSync();
            files.add(
              DoctorFile(
                name: path.basename(entity.path),
                size: stat.size,
                modified: stat.modified,
              ),
            );
            uris[path.basename(entity.path)] = entity.path;
          }
        }
        await _hashDuplicates(files, (file) async {
          final bytes = await File(uris[file.name]!).readAsBytes();
          return md5.convert(bytes).toString();
        });
      }
      final records = await _repository.allDownloads(identity: _identity);
      if (!mounted) return;
      setState(() {
        _issues = analyseDownloads(files: files, records: records);
        _uris = uris;
        _scanning = false;
        _note = files.isEmpty ? 'No files found in the download folder.' : null;
      });
    } on Object {
      if (mounted) {
        setState(() {
          _scanning = false;
          _note = 'The download folder could not be read.';
        });
      }
    }
  }

  /// Hashes only files that share a size with another file — the
  /// only ones that can be byte-identical duplicates.
  Future<void> _hashDuplicates(
    List<DoctorFile> files,
    Future<String> Function(DoctorFile file) hashOf,
  ) async {
    final bySize = <int, List<int>>{};
    for (int i = 0; i < files.length; i++) {
      if (files[i].size > 0) {
        bySize.putIfAbsent(files[i].size, () => []).add(i);
      }
    }
    for (final group in bySize.values) {
      if (group.length < 2) continue;
      for (final index in group) {
        try {
          final hash = await hashOf(files[index]);
          files[index] = files[index].copyWith(hash: hash);
        } on Object {
          // An unreadable file simply stays unhashed.
        }
      }
    }
  }

  Future<void> _deleteFile(DoctorFile file) async {
    final uri = _uris[file.name];
    if (uri == null) return;
    if (Platform.isAndroid) {
      await SafUtil().delete(uri, false);
    } else {
      File(uri).deleteSync();
    }
  }

  Future<void> _fix(DoctorIssue issue) async {
    if (issue.kind == DoctorIssueKind.missingFile) {
      final postId = issue.postId;
      if (postId != null) {
        await _repository.forgetDownload(postId, identity: _identity);
      }
    } else if (issue.file != null) {
      await _deleteFile(issue.file!);
    }
    if (mounted) await _scan();
  }

  Future<void> _fixAll() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Clean everything listed?'),
        content: Text(
          '${_issues.length} items: duplicate and broken files are '
          'deleted, and records for missing files are forgotten. '
          'Nothing else is touched.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Keep everything'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Clean all'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    for (final issue in List.of(_issues)) {
      if (issue.kind == DoctorIssueKind.missingFile) {
        final postId = issue.postId;
        if (postId != null) {
          await _repository.forgetDownload(postId, identity: _identity);
        }
      } else if (issue.file != null) {
        await _deleteFile(issue.file!);
      }
    }
    if (mounted) await _scan();
  }

  IconData _icon(DoctorIssueKind kind) => switch (kind) {
    DoctorIssueKind.broken => Icons.broken_image,
    DoctorIssueKind.duplicatePost => Icons.copy_all,
    DoctorIssueKind.duplicateContent => Icons.file_copy,
    DoctorIssueKind.missingFile => Icons.link_off,
  };

  String _title(DoctorIssue issue) => switch (issue.kind) {
    DoctorIssueKind.broken => 'Broken file',
    DoctorIssueKind.duplicatePost => 'Same post, twice',
    DoctorIssueKind.duplicateContent => 'Identical file',
    DoctorIssueKind.missingFile => 'Record without a file',
  };

  String _subtitle(DoctorIssue issue) {
    final file = issue.file;
    return switch (issue.kind) {
      DoctorIssueKind.broken => '${file?.name} is empty (0 bytes)',
      DoctorIssueKind.duplicatePost =>
        '${file?.name} — post #${issue.postId} is saved more than once',
      DoctorIssueKind.duplicateContent =>
        '${file?.name} is byte-identical to another download',
      DoctorIssueKind.missingFile =>
        'Post #${issue.postId} was recorded as saved, but the file is gone',
    };
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      // Lux1547 v4.1: drawer attached, like every stock page.
      drawer: const RouterDrawer(),
      appBar: AppBar(
        title: const Text('Download doctor'),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: 'Scan again',
            onPressed: _scanning ? null : () => unawaited(_scan()),
          ),
        ],
      ),
      body: _scanning
          ? const Center(child: CircularProgressIndicator())
          : _issues.isEmpty
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  _note ?? 'All clean. No duplicates, nothing broken.',
                  textAlign: TextAlign.center,
                ),
              ),
            )
          : ListView.builder(
              itemCount: _issues.length + 1,
              itemBuilder: (context, index) {
                if (index == _issues.length) {
                  return Padding(
                    padding: const EdgeInsets.all(16),
                    child: FilledButton.icon(
                      icon: const Icon(Icons.cleaning_services),
                      label: const Text('Clean all'),
                      onPressed: () => unawaited(_fixAll()),
                    ),
                  );
                }
                final issue = _issues[index];
                return ListTile(
                  leading: Icon(_icon(issue.kind)),
                  title: Text(_title(issue)),
                  subtitle: Text(_subtitle(issue)),
                  trailing: TextButton(
                    onPressed: () => unawaited(_fix(issue)),
                    child: Text(
                      issue.kind == DoctorIssueKind.missingFile
                          ? 'Forget'
                          : 'Delete',
                    ),
                  ),
                );
              },
            ),
    );
  }
}
