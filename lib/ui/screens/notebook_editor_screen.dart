import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';

import '../../data/repositories.dart';
import '../../models/notebook.dart';
import '../../state/app_state.dart';
import '../icons.dart';
import '../notebook/covers.dart';
import '../notebook/notebook_style.dart';
import '../notebook/notebook_visuals.dart';

/// Largest photo (bytes, before base64) kept as a cover. The picker already
/// shrinks to roughly this size; the check guards against odd files.
const _maxCoverBytes = 300 * 1024;

/// Creates a notebook, or edits [notebook]. Everything is shown in a live
/// preview and only saved when the user taps Save.
class NotebookEditorScreen extends StatefulWidget {
  const NotebookEditorScreen({super.key, this.notebook});

  final Notebook? notebook;

  @override
  State<NotebookEditorScreen> createState() => _NotebookEditorScreenState();
}

enum _CoverTab { none, library, photo, color }

class _NotebookEditorScreenState extends State<NotebookEditorScreen> {
  late final TextEditingController _name;
  late int _color;
  late NotebookTheme _theme;
  late NotebookTexture _texture;
  late CoverType _coverType;
  String? _coverRef;
  late _CoverTab _tab;

  String? _nameError;
  String? _photoError;
  bool _saving = false;

  bool get _editing => widget.notebook != null;

  @override
  void initState() {
    super.initState();
    final nb = widget.notebook;
    _name = TextEditingController(text: nb?.name ?? '');
    _color = nb?.color ?? paletteColors.first;
    _theme = nb?.theme ?? NotebookTheme.cleanLight;
    _texture = nb?.texture ?? NotebookTexture.plain;
    _coverType = nb?.coverType ?? CoverType.none;
    _coverRef = nb?.coverRef;
    _tab = switch (_coverType) {
      CoverType.library => _CoverTab.library,
      CoverType.device => _CoverTab.photo,
      CoverType.color => _CoverTab.color,
      CoverType.none => _CoverTab.none,
    };
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _selectTab(_CoverTab tab) {
    setState(() {
      _tab = tab;
      _photoError = null;
      switch (tab) {
        case _CoverTab.none:
          _coverType = CoverType.none;
          _coverRef = null;
        case _CoverTab.library:
          // Keep the current pick if it is already a library cover.
          if (_coverType != CoverType.library) {
            _coverType = CoverType.library;
            _coverRef = NotebookCovers.all.first.id;
          }
        case _CoverTab.photo:
          if (_coverType != CoverType.device) {
            _coverType = CoverType.none; // nothing chosen yet
            _coverRef = null;
          }
        case _CoverTab.color:
          if (_coverType != CoverType.color) {
            _coverType = CoverType.color;
            _coverRef = '$_color';
          }
      }
    });
  }

  Future<void> _pickPhoto() async {
    try {
      final file = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        maxWidth: 900,
        maxHeight: 600,
        imageQuality: 70,
      );
      if (file == null) return;
      final bytes = await file.readAsBytes();
      if (bytes.length > _maxCoverBytes) {
        setState(() => _photoError = 'That photo is too large even after shrinking. Choose a smaller one.');
        return;
      }
      setState(() {
        _coverType = CoverType.device;
        _coverRef = base64Encode(bytes);
        _photoError = null;
      });
    } catch (e) {
      setState(() => _photoError = 'Could not open the photo library.');
    }
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    if (name.isEmpty) {
      setState(() => _nameError = 'Give the notebook a name');
      return;
    }
    // A photo tab with no photo chosen saves as no cover.
    final type = (_tab == _CoverTab.photo && _coverType != CoverType.device) ? CoverType.none : _coverType;
    final ref = type == CoverType.none ? null : _coverRef;

    setState(() => _saving = true);
    final state = context.read<NotebooksState>();
    final navigator = Navigator.of(context);
    try {
      final existing = widget.notebook;
      if (existing == null) {
        await state.create(name, _color, theme: _theme, texture: _texture, coverType: type, coverRef: ref);
      } else {
        await state.update(existing.copyWith(
          name: name,
          color: _color,
          theme: _theme,
          texture: _texture,
          coverType: type,
          coverRef: ref,
          clearCover: type == CoverType.none,
        ));
      }
      navigator.pop(true);
    } on DuplicateNotebookException {
      if (mounted) setState(() => _nameError = 'A notebook called "$name" already exists');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(
        title: Text(_editing ? 'Edit notebook' : 'New notebook'),
        actions: [
          TextButton(onPressed: _saving ? null : _save, child: const Text('Save')),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          NotebookPreviewCard(
            name: _name.text,
            color: _color,
            theme: _theme,
            texture: _texture,
            coverType: _coverType,
            coverRef: _coverRef,
            subtitle: _editing ? '${widget.notebook!.noteCount} clips' : 'Preview',
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _name,
            maxLength: 40,
            decoration: InputDecoration(labelText: 'Name', hintText: 'e.g. Physics', errorText: _nameError),
            onChanged: (_) => setState(() => _nameError = null),
          ),
          const SizedBox(height: 8),
          Text('Accent color', style: text.titleSmall),
          const SizedBox(height: 8),
          Wrap(spacing: 8, runSpacing: 8, children: [for (final c in paletteColors) _swatch(c)]),
          const SizedBox(height: 20),
          Text('Theme', style: text.titleSmall),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final t in NotebookTheme.values)
                ChoiceChip(label: Text(t.label), selected: _theme == t, onSelected: (_) => setState(() => _theme = t)),
            ],
          ),
          const SizedBox(height: 20),
          Text('Texture', style: text.titleSmall),
          const SizedBox(height: 8),
          Row(
            children: [
              for (final t in NotebookTexture.values) Expanded(child: _textureTile(t)),
            ],
          ),
          const SizedBox(height: 20),
          Text('Cover', style: text.titleSmall),
          const SizedBox(height: 8),
          SegmentedButton<_CoverTab>(
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(value: _CoverTab.none, label: Text('None')),
              ButtonSegment(value: _CoverTab.library, label: Text('Library')),
              ButtonSegment(value: _CoverTab.photo, label: Text('Photo')),
              ButtonSegment(value: _CoverTab.color, label: Text('Color')),
            ],
            selected: {_tab},
            onSelectionChanged: (s) => _selectTab(s.first),
          ),
          const SizedBox(height: 12),
          _coverPicker(),
        ],
      ),
    );
  }

  Widget _swatch(int c) => InkWell(
        customBorder: const CircleBorder(),
        onTap: () => setState(() {
          _color = c;
          if (_coverType == CoverType.color) _coverRef = '$c';
        }),
        child: CircleAvatar(
          radius: 16,
          backgroundColor: Color(c),
          child: c == _color ? const Icon(Icons.check, size: 18, color: Colors.white) : null,
        ),
      );

  Widget _textureTile(NotebookTexture t) {
    final palette = NotebookPalette.of(_theme);
    final selected = _texture == t;
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => setState(() => _texture = t),
        child: Column(
          children: [
            Container(
              height: 56,
              decoration: BoxDecoration(
                color: palette.surface,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: selected ? Color(_color) : palette.ink, width: selected ? 2.5 : 1),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: CustomPaint(painter: TexturePainter(t, palette.ink), child: const SizedBox.expand()),
              ),
            ),
            const SizedBox(height: 4),
            Text(t.label, style: Theme.of(context).textTheme.labelSmall),
          ],
        ),
      ),
    );
  }

  Widget _coverPicker() {
    switch (_tab) {
      case _CoverTab.none:
        return Text('The cover uses the accent color.', style: Theme.of(context).textTheme.bodySmall);
      case _CoverTab.library:
        return GridView.count(
          crossAxisCount: 3,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 8,
          crossAxisSpacing: 8,
          childAspectRatio: 1.45,
          children: [
            for (final art in NotebookCovers.all)
              InkWell(
                borderRadius: BorderRadius.circular(10),
                onTap: () => setState(() {
                  _coverType = CoverType.library;
                  _coverRef = art.id;
                }),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    ClipRRect(borderRadius: BorderRadius.circular(10), child: CustomPaint(painter: CoverPainter(art))),
                    Positioned(
                      left: 6,
                      bottom: 4,
                      child: Text(art.label, style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w600, shadows: [Shadow(blurRadius: 3)])),
                    ),
                    if (_coverType == CoverType.library && _coverRef == art.id)
                      DecoratedBox(
                        decoration: BoxDecoration(borderRadius: BorderRadius.circular(10), border: Border.all(color: Colors.white, width: 3)),
                        child: const Align(alignment: Alignment.topRight, child: Padding(padding: EdgeInsets.all(4), child: Icon(Icons.check_circle, color: Colors.white, size: 18))),
                      ),
                  ],
                ),
              ),
          ],
        );
      case _CoverTab.photo:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                FilledButton.tonalIcon(
                  onPressed: _pickPhoto,
                  icon: const Icon(Icons.photo_library_outlined),
                  label: Text(_coverType == CoverType.device ? 'Choose another' : 'Choose from gallery'),
                ),
                if (_coverType == CoverType.device) ...[
                  const SizedBox(width: 8),
                  TextButton(onPressed: () => _selectTab(_CoverTab.none), child: const Text('Remove')),
                ],
              ],
            ),
            if (_photoError != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(_photoError!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
              ),
            const SizedBox(height: 4),
            Text('The photo is shrunk and kept on this device and in your account.', style: Theme.of(context).textTheme.bodySmall),
          ],
        );
      case _CoverTab.color:
        return Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final c in paletteColors)
              InkWell(
                customBorder: const CircleBorder(),
                onTap: () => setState(() => _coverRef = '$c'),
                child: CircleAvatar(
                  radius: 18,
                  backgroundColor: Color(c),
                  child: _coverRef == '$c' ? const Icon(Icons.check, color: Colors.white) : null,
                ),
              ),
          ],
        );
    }
  }
}
