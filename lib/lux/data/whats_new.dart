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
    version: '21.3.12',
    title: 'The bird brought friends',
    points: [
      'The little bird on the Weather screen was too easy to spot doing its job, so now it has company: a whole flock perches around the scene — one at every corner and a couple more in the sky. They all sit still and breathe, except one. The bird at the next corner of your unlock sequence is the restless one: it hops and pecks every few seconds while the others stay quiet, and after each correct tap the fidget moves on to the next corner\'s bird. To anyone glancing at your phone, it is just birds.',
    ],
  ),
  WhatsNewEntry(
    version: '21.3.11',
    title: 'The weather comes alive — and keeps your secret better',
    points: [
      'The Weather disguise now shows the real Fort St. James sky, alive: clouds drift (faster when the real wind picks up), rain falls only when it is really raining, snow when it is really snowing, and the sun or moon follows the actual time of day. It quietly re-checks the weather every ten minutes, so it never sits frozen on yesterday\'s sky.',
      'A small bird now rests in one corner of the weather screen. To anyone else it is just scenery. To you, it marks the next corner of your unlock sequence — after each correct tap it flutters along to the next corner, and if you wander off mid-sequence it forgives the attempt and drifts back to the start.',
      'Coming in through the Weather gate, the PIN pad floats over the sky itself, and every digit you enter adds a little piece of the real weather — a sun, a cloud, a star, a raindrop or a snowflake — instead of plain PIN dots. The keys are bigger frosted-glass targets with a bright flash when a press lands.',
      'Every PIN press now answers with a light tick you can feel, on the ordinary pad too — no more guessing whether a digit registered.',
    ],
  ),
  WhatsNewEntry(
    version: '21.3.10',
    title: 'Checker: photos read the gentle way on PC',
    points: [
      'On PC, showing Arstar a photo could still stop her brain mid-answer — her picture reader was leaning too hard on the graphics card. She reads pictures the gentle way now: the moment a photo read falters, the picture reader moves to the main processor, which is slower but steady.',
      'If her brain does stop during a check or one of her duties, the app restarts it and does the whole read again from the top, instead of leaving you with half an answer.',
      'Photos are shrunk a little smaller before she sees them, and the app now keeps a log of what her brain said last — so if it ever stops again, the reason is written down.',
    ],
  ),
  WhatsNewEntry(
    version: '21.3.9',
    title: 'Checker fixes: every photo works now',
    points: [
      'The Penis Checker\'s photo picker only showed PNG files, so the JPEG photos every phone camera makes were invisible. Fixed: the picker now offers JPEG, PNG, WebP and the other common photo types — in the Checker, and in Arstar\'s chat too.',
      'A full-size photo could knock Arstar\'s brain over on PC, mid-answer. Photos are now shrunk to a size she can handle before she ever sees them, and if her brain does stop, the app restarts it fresh and tells you in plain words instead of dumping a raw error.',
    ],
  ),
  WhatsNewEntry(
    version: '21.3.8',
    title: 'One brain, and the Penis Checker is here',
    points: [
      'Arstar has one brain now: Qwen3-VL, the one from the trial. It won — fast and plain-spoken — so it is simply Arstar now, no flipping. Gemma is removed entirely: its engine, its licence-and-token download, all of it. If the old Gemma model file was still on this device, the app deletes it and you get that space (about 3 GB) back. Arstar\'s memories and your conversation never lived in either brain, and they carry over untouched.',
      'New: the Penis Checker, in Arstar\'s buttons. Show her a photo and she reads your state — soft, halfway, good and hard, or leaking — then the app deals you a library of art in the same state: your favourites first, topped up with fresh finds, picked for your taste. Grid, tap-to-open, and a slideshow. The photo is deleted the moment the read finishes, and your check history stays on this device only — it never syncs.',
      'Arstar\'s honesty orders got sharper: if she cannot do something — browsing, searching, fetching posts — the honest answer is now her first answer, not something she arrives at after pretending.',
    ],
  ),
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
  'Qwen3-VL is by the Qwen team at Alibaba. The filter-free weights Arstar runs are by huihui-ai, converted to GGUF by mradermacher.',
  'Arstar runs on llama.cpp by Georgi Gerganov and contributors — through llama_cpp_dart by netdur on Android, and through llama.cpp\'s own llama-server on PC.',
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
