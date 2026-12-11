import 'dart:async';

import 'package:e1547/lux/lux.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';

/// Lux1547 v4: the Theme Studio. Every part of the app — panels,
/// background, bars, icons, buttons, accent — gets its own colour,
/// flat or as a two-colour gradient. Creations are saved as named
/// custom themes; the stock themes stay untouched underneath.
class ThemeStudioPage extends StatelessWidget {
  const ThemeStudioPage({super.key});

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<Settings>();
    return Scaffold(
      appBar: AppBar(title: const Text('Theme studio')),
      body: ValueListenableBuilder<String>(
        valueListenable: settings.customThemes,
        builder: (context, raw, child) {
          final themes = decodeCustomThemes(raw);
          return ValueListenableBuilder<String>(
            valueListenable: settings.activeCustomTheme,
            builder: (context, active, child) => ListView(
              children: [
                const ListTile(
                  subtitle: Text(
                    'Pick a part, give it a colour — flat, or a '
                    'gradient of two. Saved themes apply instantly.',
                  ),
                ),
                ListTile(
                  leading: const Icon(Icons.restart_alt),
                  title: const Text('Stock themes'),
                  subtitle: const Text('No custom theme on top'),
                  trailing: active.isEmpty
                      ? const Icon(Icons.check_circle)
                      : null,
                  onTap: () => settings.activeCustomTheme.value = '',
                ),
                for (final theme in themes)
                  ListTile(
                    leading: _Preview(theme: theme),
                    title: Text(theme.name),
                    subtitle: Text(
                      active == theme.name ? 'Active' : 'Tap to edit',
                    ),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (active == theme.name)
                          const Icon(Icons.check_circle),
                        IconButton(
                          icon: const Icon(Icons.delete_outline),
                          onPressed: () {
                            settings.customThemes.value = encodeCustomThemes(
                              themes
                                  .where((e) => e.name != theme.name)
                                  .toList(),
                            );
                            if (active == theme.name) {
                              settings.activeCustomTheme.value = '';
                            }
                          },
                        ),
                      ],
                    ),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (context) =>
                            ThemeStudioEditor(themeName: theme.name),
                      ),
                    ),
                  ),
                ListTile(
                  leading: const Icon(Icons.add),
                  title: const Text('New theme'),
                  onTap: () => _create(context, themes),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Future<void> _create(
    BuildContext context,
    List<LuxCustomTheme> existing,
  ) async {
    final controller = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Name the theme'),
        content: TextField(controller: controller, autofocus: true),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(controller.text.trim()),
            child: const Text('Create'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (name == null || name.isEmpty || !context.mounted) return;
    final settings = context.read<Settings>();
    final seed = LuxCustomTheme.fromTheme(name, Theme.of(context));
    final themes = [...existing.where((e) => e.name != name), seed];
    settings.customThemes.value = encodeCustomThemes(themes);
    settings.activeCustomTheme.value = name;
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) => ThemeStudioEditor(themeName: name),
      ),
    );
  }
}

class _Preview extends StatelessWidget {
  const _Preview({required this.theme});

  final LuxCustomTheme theme;

  @override
  Widget build(BuildContext context) {
    final accent = theme[ThemePart.accent];
    final bars = theme[ThemePart.bars];
    return Container(
      width: 40,
      height: 40,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(8),
        gradient: LinearGradient(colors: [bars.color, accent.color]),
      ),
    );
  }
}

/// Edits one custom theme, part by part.
class ThemeStudioEditor extends StatefulWidget {
  const ThemeStudioEditor({super.key, required this.themeName});

  final String themeName;

  @override
  State<ThemeStudioEditor> createState() => _ThemeStudioEditorState();
}

class _ThemeStudioEditorState extends State<ThemeStudioEditor> {
  LuxCustomTheme? _theme;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_theme == null) {
      final settings = context.read<Settings>();
      _theme = customThemeNamed(
        decodeCustomThemes(settings.customThemes.value),
        widget.themeName,
      );
    }
  }

  void _save() {
    final theme = _theme;
    if (theme == null) return;
    final settings = context.read<Settings>();
    final themes = decodeCustomThemes(settings.customThemes.value);
    settings.customThemes.value = encodeCustomThemes([
      for (final existing in themes)
        if (existing.name == theme.name) theme else existing,
    ]);
    if (settings.activeCustomTheme.value != theme.name) {
      settings.activeCustomTheme.value = theme.name;
    }
  }

  Future<void> _pickColor(ThemePart part, {required bool end}) async {
    final theme = _theme!;
    final style = theme[part];
    final picked = await showDialog<Color>(
      context: context,
      builder: (context) =>
          ColourPickerDialog(initial: end ? style.end : style.color),
    );
    if (picked == null) return;
    setState(() {
      _theme = theme.withPart(
        part,
        end
            ? style.copyWith(gradientEnd: picked)
            : style.copyWith(color: picked),
      );
    });
    _save();
  }

  @override
  Widget build(BuildContext context) {
    final theme = _theme;
    if (theme == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Theme studio')),
        body: const Center(child: Text('That theme is gone.')),
      );
    }
    return Scaffold(
      appBar: AppBar(title: Text(theme.name)),
      body: ListView(
        children: [
          for (final part in ThemePart.values)
            _PartTile(
              part: part,
              style: theme[part],
              onColor: () => unawaited(_pickColor(part, end: false)),
              onEndColor: () => unawaited(_pickColor(part, end: true)),
              onGradient: (value) {
                setState(() {
                  _theme = theme.withPart(
                    part,
                    theme[part].copyWith(gradient: value),
                  );
                });
                _save();
              },
            ),
        ],
      ),
    );
  }
}

class _PartTile extends StatelessWidget {
  const _PartTile({
    required this.part,
    required this.style,
    required this.onColor,
    required this.onEndColor,
    required this.onGradient,
  });

  final ThemePart part;
  final ThemePartStyle style;
  final VoidCallback onColor;
  final VoidCallback onEndColor;
  final ValueChanged<bool> onGradient;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        ListTile(
          leading: Icon(part.icon),
          title: Text(part.title),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _chip(style.color, onColor),
              if (style.gradient) ...[
                const SizedBox(width: 8),
                const Icon(Icons.arrow_right_alt, size: 18),
                const SizedBox(width: 8),
                _chip(style.end, onEndColor),
              ],
            ],
          ),
        ),
        SwitchListTile(
          dense: true,
          title: const Text('Gradient'),
          value: style.gradient,
          onChanged: onGradient,
        ),
        const Divider(height: 1),
      ],
    );
  }

  Widget _chip(Color color, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      customBorder: const CircleBorder(),
      child: Container(
        width: 36,
        height: 36,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: color,
          border: Border.all(color: Colors.white24),
        ),
        child: const Icon(Icons.colorize, size: 16, color: Colors.white70),
      ),
    );
  }
}
