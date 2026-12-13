/// Lux1547 v5.6: the in-app changelog behind the "What's New"
/// dialog. One entry per version, newest first, in plain words.
/// Future versions add their entry at the top of this list —
/// nothing else about the dialog needs to change.

class WhatsNewEntry {
  const WhatsNewEntry({
    required this.version,
    required this.title,
    required this.points,
  });

  /// The app version this entry belongs to (matches
  /// `AppInfo.version`, e.g. `21.3.7`).
  final String version;
  final String title;
  final List<String> points;
}

const List<WhatsNewEntry> whatsNewChangelog = [
  WhatsNewEntry(
    version: '21.3.7',
    title: "What's new in Lux1547 21.3.7",
    points: [
      'Arstar can now try a new brain: Qwen3-VL, an AI that '
          'runs entirely on your device and does not flinch at '
          'adult art. Gemma is still the default — to try the '
          'new brain, open Arstar, then the menu in the corner, '
          'then "Engine & model", and flip the trial on. It is '
          'one download of about 3.0 GB, with no token and no '
          'licence to accept, and Arstar\'s memories carry '
          'over untouched.',
      'The new brain works on PC too: the Windows build runs '
          'the same model through a small local runner program. '
          'Nothing you ask Arstar ever leaves your machine.',
      'Arstar\'s chat bubbles hug their words now — no more '
          'big empty bubbles with the text stranded at the '
          'top, on phone and PC alike.',
      'Arstar is under new orders to be honest about what she '
          'cannot do. If she cannot browse or fetch something, '
          'she will say so plainly instead of pretending.',
      'This window is new too. It shows up once after each '
          'update, tells you what changed, and then leaves you '
          'alone.',
    ],
  ),
];

/// The credits shown at the bottom of the dialog: the people
/// and projects this app stands on. Names come from the
/// upstream repo and the model cards — never invented.
const List<String> whatsNewCredits = [
  'e1547 — the app Lux1547 is built on, by the Clynamic team '
      '(lead developer binaryfloof) and its contributors, '
      'licensed GPL-3.0 just like this fork.',
  'Arstar\'s new trial brain: Qwen3-VL, by the Qwen team at '
      'Alibaba, with the filter removed by huihui-ai and the '
      'ready-to-run files packed by mradermacher.',
  'llama.cpp, by Georgi Gerganov and its contributors, runs '
      'the new brain — on phones through the llama_cpp_dart '
      'binding by netdur, and on PC through llama.cpp\'s own '
      'llama-server.',
  'Arstar\'s original brain: Gemma 3n, by Google — still '
      'here as the fallback engine.',
];

/// Whether the dialog should appear: only when this device has
/// seen a *different, older* version before. A fresh install
/// (nothing seen yet) records the current version silently —
/// the dialog is for updates, not first runs.
bool shouldShowWhatsNew(String lastSeenVersion, String currentVersion) {
  return lastSeenVersion.isNotEmpty && lastSeenVersion != currentVersion;
}

/// The entries to show a user upgrading from [lastSeenVersion]:
/// every entry newer than theirs, newest first. If their
/// version is not in the list at all (a big jump), just the
/// newest entry — no archaeology.
List<WhatsNewEntry> whatsNewEntriesSince(String lastSeenVersion) {
  final entries = <WhatsNewEntry>[];
  for (final entry in whatsNewChangelog) {
    if (entry.version == lastSeenVersion) break;
    entries.add(entry);
  }
  if (entries.length == whatsNewChangelog.length &&
      whatsNewChangelog.isNotEmpty) {
    return [whatsNewChangelog.first];
  }
  return entries;
}
