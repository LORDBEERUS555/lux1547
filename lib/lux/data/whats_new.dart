// What's New: the in-app changelog behind the once-per-update
// dialog (see widget/whats_new.dart). One entry per app
// version, newest first, written in plain words. Future
// versions just add an entry at the top. The credits name the
// real people and projects Lux1547 stands on — taken from the
// upstream repository (github.com/clynamic/e1547) and the
// model/engine projects this build uses; never invented.

/// One version's What's New entry.
class WhatsNewEntry {
  const WhatsNewEntry({
    required this.version,
    required this.title,
    required this.points,
  });

  /// The pubspec version this entry belongs to, e.g. '21.3.7'.
  final String version;

  /// Short headline, e.g. "Arstar can try a new brain".
  final String title;

  /// Plain-words bullet points.
  final List<String> points;
}

/// The changelog, newest first.
const List<WhatsNewEntry> whatsNewChangelog = [
  WhatsNewEntry(
    version: '21.3.7',
    title: 'Arstar can try a new brain',
    points: [
      'Arstar can now try a new brain: Qwen3-VL, an AI that runs entirely on your device and does not flinch at adult art. Gemma is still the default — to try the new brain, open Arstar, then the menu in the corner, then "Engine & model", and flip the trial on. It is one download of about 3.0 GB, with no token and no licence to accept, and Arstar\'s memories carry over untouched.',
      'The new brain works on PC too: the Windows build runs the same model through a small local runner program. Nothing you ask Arstar ever leaves your machine.',
      'Arstar\'s chat bubbles hug their words now — no more big empty bubbles with the text stranded at the top, on phone and PC alike.',
      'Arstar is under new honesty orders: if she cannot do something — like browsing the web or searching for posts — she says so plainly instead of pretending she did it.',
      'This window is new too: after each update it pops up once to say what changed, then leaves you alone.',
    ],
  ),
];

/// Credits for the open source Lux1547 stands on. Upstream
/// names are from the e1547 repository itself: the Clynamic
/// team, with binaryfloof as the developer named in the app.
const List<String> whatsNewCredits = [
  'Lux1547 is a rebrand of e1547, the open-source e621 client by the Clynamic team (lead developer: binaryfloof), GPL-3.0. Most of this app is their work.',
  'Qwen3-VL is by the Qwen team at Alibaba. The filter-free trial weights are by huihui-ai, converted to GGUF by mradermacher.',
  'The trial brain runs on llama.cpp by Georgi Gerganov and contributors — through llama_cpp_dart by netdur on Android, and through llama.cpp\'s own llama-server on PC.',
  'The default brain, Gemma 3n, is by Google.',
];

/// Whether the What's New dialog should appear: only when the
/// app was updated — a recorded last-seen version that differs
/// from the running one. A fresh install records nothing yet,
/// so its very first run never sees the dialog.
bool shouldShowWhatsNew(String lastSeenVersion, String currentVersion) =>
    lastSeenVersion.isNotEmpty && lastSeenVersion != currentVersion;

/// The changelog entries to show someone upgrading from
/// [lastSeenVersion]: every entry newer than it, newest first.
/// An unknown old version shows just the newest entry.
List<WhatsNewEntry> whatsNewEntriesSince(String lastSeenVersion) {
  final entries = <WhatsNewEntry>[];
  for (final entry in whatsNewChangelog) {
    if (entry.version == lastSeenVersion) break;
    entries.add(entry);
    if (entries.length == 1 && lastSeenVersion.isNotEmpty) {
      // Someone jumping several versions gets the newest entry
      // only when their version is not in the list at all; the
      // loop already handles listed versions exactly.
      final known = whatsNewChangelog.any((e) => e.version == lastSeenVersion);
      if (!known) break;
    }
  }
  return entries;
}
