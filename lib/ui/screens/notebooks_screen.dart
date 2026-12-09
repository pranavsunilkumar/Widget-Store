import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/notebook.dart';
import '../../state/app_state.dart';
import '../icons.dart';
import '../../state/study_state.dart';
import '../notebook/notebook_visuals.dart';
import '../study/study_widgets.dart';
import 'ai_settings_screen.dart';
import 'note_screen.dart';
import 'notebook_editor_screen.dart';

class NotebooksScreen extends StatelessWidget {
  const NotebooksScreen({super.key});

  Future<void> _create(BuildContext context) =>
      Navigator.of(context).push(MaterialPageRoute<bool>(builder: (_) => const NotebookEditorScreen()));

  @override
  Widget build(BuildContext context) {
    final state = context.watch<NotebooksState>();
    return Scaffold(
      floatingActionButton: FloatingActionButton(
        tooltip: 'New notebook',
        onPressed: () => _create(context),
        child: const Icon(Icons.add),
      ),
      body: CustomScrollView(
        slivers: [
          SliverAppBar.large(
            title: const Text('Notebooks'),
            actions: [
              IconButton(
                tooltip: 'Study Mode',
                icon: Icon(context.watch<StudyState>().running ? Icons.school : Icons.school_outlined),
                onPressed: () => showStudyStartSheet(context),
              ),
              IconButton(
                tooltip: 'AI settings',
                icon: const Icon(Icons.auto_awesome_outlined),
                onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const AiSettingsScreen())),
              ),
            ],
          ),
          if (state.loading)
            const SliverFillRemaining(child: Center(child: CircularProgressIndicator()))
          else
            SliverList.builder(
              itemCount: state.notebooks.length,
              itemBuilder: (context, i) {
                final nb = state.notebooks[i];
                return ListTile(
                  leading: ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: SizedBox(
                      width: 56,
                      height: 44,
                      child: NotebookCoverView(
                        coverType: nb.coverType,
                        coverRef: nb.coverRef,
                        color: nb.color,
                        child: nb.coverType == CoverType.none
                            ? Icon(iconFor(nb.iconKey), color: Colors.white)
                            : null,
                      ),
                    ),
                  ),
                  title: Text(nb.name),
                  subtitle: Text('${nb.noteCount} note${nb.noteCount == 1 ? '' : 's'}'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => NotebookDetailScreen(notebook: nb)),
                  ),
                );
              },
            ),
        ],
      ),
    );
  }
}

class NotebookDetailScreen extends StatelessWidget {
  const NotebookDetailScreen({super.key, required this.notebook});

  final Notebook notebook;

  Future<void> _delete(BuildContext context) async {
    final state = context.read<NotebooksState>();
    final navigator = Navigator.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Delete "${notebook.name}"?'),
        content: Text('This also deletes its ${notebook.noteCount} note(s).'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Delete')),
        ],
      ),
    );
    if (ok == true) {
      await state.remove(notebook.id);
      navigator.pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<NotebooksState>();
    // Pick up edits made in the editor; fall back if the notebook was removed.
    final current = state.byId(notebook.id) ?? notebook;
    return Scaffold(
      appBar: AppBar(
        title: Text(current.name),
        actions: [
          IconButton(
            tooltip: 'Study this notebook',
            icon: const Icon(Icons.school_outlined),
            onPressed: () => showStudyStartSheet(context, notebookId: current.id),
          ),
          IconButton(
            tooltip: 'Edit notebook',
            icon: const Icon(Icons.palette_outlined),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<bool>(builder: (_) => NotebookEditorScreen(notebook: current)),
            ),
          ),
          IconButton(tooltip: 'Delete notebook', icon: const Icon(Icons.delete_outline), onPressed: () => _delete(context)),
        ],
      ),
      body: FutureBuilder<List<Note>>(
        future: state.notesFor(notebook.id),
        builder: (context, snap) {
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          final notes = snap.data!;
          if (notes.isEmpty) {
            return const Center(
              child: Padding(
                padding: EdgeInsets.all(32),
                child: Text(
                  'No notes yet.\nSelect text in any app and tap "Send to Notebook".',
                  textAlign: TextAlign.center,
                ),
              ),
            );
          }
          return ListView.builder(
            itemCount: notes.length,
            itemBuilder: (context, i) => ListTile(
              leading: const Icon(Icons.description_outlined),
              title: Text(notes[i].title),
              subtitle: Text(notes[i].summary ?? notes[i].rawText, maxLines: 2, overflow: TextOverflow.ellipsis),
              onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => NoteScreen(note: notes[i]))),
            ),
          );
        },
      ),
    );
  }
}
