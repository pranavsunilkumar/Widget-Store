import '../data/repositories.dart';
import '../models/notebook.dart';
import '../models/study_session.dart';

/// Outcome of trying to save one clip in Study Mode.
class ClipResult {
  const ClipResult.saved(this.note, this.docBlock) : skipReason = null;
  const ClipResult.skipped(this.skipReason)
      : note = null,
        docBlock = null;

  final Note? note;

  /// What was appended to the notebook's Notes page (needed to undo it).
  final String? docBlock;
  final String? skipReason;

  bool get saved => note != null;
}

/// The rules for clips captured in Study Mode. Used by both the "direct" and
/// the "ask each time" paths so they can never disagree.
class StudyCapture {
  StudyCapture(this._notebooks);

  final NotebookRepository _notebooks;

  /// A clip saved this recently with identical text counts as a duplicate.
  static const duplicateWindow = Duration(minutes: 10);

  /// Why a clip must not be saved, or null if it is fine. Clips that look
  /// like secrets are refused because nothing asks the user in direct mode.
  static String? skipReason(String text) {
    final t = text.trim();
    if (t.length < 3) return 'Too short to be a note';
    if (RegExp(r'^\d{4,8}$').hasMatch(t)) return 'Looks like a one-time code';
    final digits = t.replaceAll(RegExp(r'[\s-]'), '');
    if (RegExp(r'^\d{13,19}$').hasMatch(digits) && _luhn(digits)) return 'Looks like a card number';
    if (RegExp(r'^[A-Za-z0-9_\-+/=]{32,}$').hasMatch(t)) return 'Looks like a key or token';
    return null;
  }

  static bool _luhn(String digits) {
    var sum = 0;
    var alt = false;
    for (var i = digits.length - 1; i >= 0; i--) {
      var d = digits.codeUnitAt(i) - 48;
      if (alt) {
        d *= 2;
        if (d > 9) d -= 9;
      }
      sum += d;
      alt = !alt;
    }
    return sum % 10 == 0;
  }

  /// Stable 64-bit FNV-1a of the text ignoring case and spacing (String.hashCode
  /// is not stable between runs, so it cannot be stored).
  static String hash(String text) {
    final normalized = text.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
    var h = 0xcbf29ce484222325;
    for (final c in normalized.codeUnits) {
      h = (h ^ c) * 0x100000001b3;
    }
    return h.toUnsigned(64).toRadixString(16);
  }

  static String _title(String text) {
    final first = text.trim().split(RegExp(r'[\n.!?]')).first.trim();
    final words = first.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).take(8).join(' ');
    return words.isEmpty ? 'Captured note' : words;
  }

  static String _stamp(DateTime t) {
    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    String two(int n) => n.toString().padLeft(2, '0');
    return '${t.day} ${months[t.month - 1]} ${two(t.hour)}:${two(t.minute)}';
  }

  /// What gets appended to the notebook's Notes page for a clip.
  static String docBlock(String text, String? source, DateTime at) =>
      '${text.trim()}\n\n*— ${source == null || source.isEmpty ? 'clip' : source} · ${_stamp(at)}*';

  /// Saves a clip into the session's notebook: the raw text is stored at once
  /// (the summary is added later by [SummaryWorker]) and the clip is also
  /// appended to the notebook's editable Notes page.
  Future<ClipResult> save(
    StudySession session,
    String text, {
    String? sourceApp,
    CaptureVia via = CaptureVia.study,
  }) async {
    final reason = skipReason(text);
    if (reason != null) return ClipResult.skipped(reason);

    final hash = StudyCapture.hash(text);
    final since = DateTime.now().subtract(duplicateWindow);
    if (await _notebooks.hasRecentDuplicate(session.notebookId, hash, since)) {
      return const ClipResult.skipped('Already saved a moment ago');
    }

    final now = DateTime.now();
    final note = await _notebooks.addNote(
      notebookId: session.notebookId,
      title: _title(text),
      content: text.trim(),
      rawText: text.trim(),
      sourceApp: sourceApp,
      capturedVia: via,
      sessionId: session.id,
      contentHash: hash,
      summaryStatus: 'pending',
      copiedAt: now,
    );
    final block = docBlock(text, sourceApp, now);
    await _notebooks.appendToDoc(session.notebookId, block);
    return ClipResult.saved(note, block);
  }

  /// Removes a clip saved by [save], including its line on the Notes page.
  Future<void> undo(ClipResult result) async {
    final note = result.note;
    if (note == null) return;
    await _notebooks.deleteNote(note.id);
    if (result.docBlock != null) await _notebooks.removeFromDocTail(note.notebookId, result.docBlock!);
  }
}
