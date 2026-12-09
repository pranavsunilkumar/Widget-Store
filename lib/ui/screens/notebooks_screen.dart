import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/notebook.dart';
import '../../state/app_state.dart';
import '../icons.dart';
import '../../state/study_state.dart';
import '../notebook/notebook_visuals.dart';
import '../study/study_widgets.dart';
import 'ai_settings_screen.dart';
import 'notebook_editor_screen.dart';
import 'notebook_workspace_screen.dart';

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
                    MaterialPageRoute(builder: (_) => NotebookWorkspaceScreen(notebookId: nb.id)),
                  ),
                );
              },
            ),
        ],
      ),
    );
  }
}

