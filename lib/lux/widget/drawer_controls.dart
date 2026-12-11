import 'package:e1547/lux/lux.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';

/// Lux1547 v4: the mood dial, as it appears in the feed drawers of
/// Home and search. Sliding it re-filters the feed's rating mix
/// live; the position is persisted.
class DrawerMoodDial extends StatelessWidget {
  const DrawerMoodDial({super.key});

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<Settings>();
    return ValueListenableBuilder<double>(
      valueListenable: settings.moodDial,
      builder: (context, value, child) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ListTile(
            leading: const Icon(Icons.mood),
            title: const Text('Mood'),
            subtitle: Text(MoodDial.labelFor(value)),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                const Icon(Icons.sentiment_satisfied, size: 18),
                Expanded(
                  child: Slider(
                    value: value,
                    onChanged: (next) => settings.moodDial.value = next,
                  ),
                ),
                const Icon(Icons.local_fire_department, size: 18),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Lux1547 v4: the colour filter control for feed drawers. When
/// enabled, the feed re-sorts so posts whose dominant thumbnail
/// colour is closest to the picked colour come first. The default
/// colour is black.
class DrawerColourFilter extends StatelessWidget {
  const DrawerColourFilter({super.key});

  static const List<int> _swatches = [
    0xFF000000,
    0xFFFFFFFF,
    0xFFE53935,
    0xFFFB8C00,
    0xFFFDD835,
    0xFF43A047,
    0xFF1E88E5,
    0xFF8E24AA,
    0xFFD81B60,
    0xFF6D4C41,
    0xFF757575,
    0xFF00ACC1,
  ];

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<Settings>();
    return ValueListenableBuilder<bool>(
      valueListenable: settings.colourFilterEnabled,
      builder: (context, enabled, child) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SwitchListTile(
            secondary: const Icon(Icons.palette),
            title: const Text('Colour filter'),
            subtitle: Text(
              enabled ? 'closest colour first' : 'feed order unchanged',
            ),
            value: enabled,
            onChanged: (value) => settings.colourFilterEnabled.value = value,
          ),
          if (enabled)
            ValueListenableBuilder<int>(
              valueListenable: settings.colourFilterValue,
              builder: (context, value, child) => Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final swatch in _swatches)
                      _Swatch(
                        color: Color(swatch),
                        selected: value == swatch,
                        onTap: () => settings.colourFilterValue.value = swatch,
                      ),
                    _Swatch(
                      color: Color(value),
                      selected: !_swatches.contains(value),
                      custom: true,
                      onTap: () => _pickCustom(context, settings),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _pickCustom(BuildContext context, Settings settings) async {
    final picked = await showDialog<Color>(
      context: context,
      builder: (context) =>
          _ColourPickerDialog(initial: Color(settings.colourFilterValue.value)),
    );
    if (picked != null) {
      settings.colourFilterValue.value = picked.toARGB32();
    }
  }
}

class _Swatch extends StatelessWidget {
  const _Swatch({
    required this.color,
    required this.selected,
    required this.onTap,
    this.custom = false,
  });

  final Color color;
  final bool selected;
  final VoidCallback onTap;
  final bool custom;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      customBorder: const CircleBorder(),
      child: Container(
        width: 32,
        height: 32,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: color,
          border: Border.all(
            color: selected
                ? Theme.of(context).colorScheme.primary
                : Theme.of(context).dividerColor,
            width: selected ? 3 : 1,
          ),
        ),
        child: custom
            ? Icon(
                Icons.colorize,
                size: 16,
                color: color.computeLuminance() > 0.5
                    ? Colors.black
                    : Colors.white,
              )
            : null,
      ),
    );
  }
}

/// A small RGB colour picker: preset-free, with sliders and a hex
/// field. Shared by the colour filter and the theme studio.
class ColourPickerDialog extends StatelessWidget {
  const ColourPickerDialog({super.key, required this.initial});

  final Color initial;

  @override
  Widget build(BuildContext context) => _ColourPickerDialog(initial: initial);
}

class _ColourPickerDialog extends StatefulWidget {
  const _ColourPickerDialog({required this.initial});

  final Color initial;

  @override
  State<_ColourPickerDialog> createState() => _ColourPickerDialogState();
}

class _ColourPickerDialogState extends State<_ColourPickerDialog> {
  late int _red;
  late int _green;
  late int _blue;
  late final TextEditingController _hex;

  Color get _color => Color.fromARGB(255, _red, _green, _blue);

  @override
  void initState() {
    super.initState();
    _red = (widget.initial.r * 255).round();
    _green = (widget.initial.g * 255).round();
    _blue = (widget.initial.b * 255).round();
    _hex = TextEditingController(text: _toHex());
  }

  @override
  void dispose() {
    _hex.dispose();
    super.dispose();
  }

  String _toHex() {
    String part(int value) =>
        value.toRadixString(16).padLeft(2, '0').toUpperCase();
    return '${part(_red)}${part(_green)}${part(_blue)}';
  }

  void _syncHex() => _hex.text = _toHex();

  Widget _slider(String label, int value, ValueChanged<int> onChanged) {
    return Row(
      children: [
        SizedBox(width: 24, child: Text(label)),
        Expanded(
          child: Slider(
            value: value.toDouble(),
            max: 255,
            onChanged: (next) => setState(() {
              onChanged(next.round());
              _syncHex();
            }),
          ),
        ),
        SizedBox(width: 36, child: Text('$value')),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Pick a colour'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            height: 48,
            decoration: BoxDecoration(
              color: _color,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: Theme.of(context).dividerColor),
            ),
          ),
          const SizedBox(height: 12),
          _slider('R', _red, (value) => _red = value),
          _slider('G', _green, (value) => _green = value),
          _slider('B', _blue, (value) => _blue = value),
          TextField(
            controller: _hex,
            decoration: const InputDecoration(
              labelText: 'Hex',
              prefixText: '#',
            ),
            maxLength: 6,
            onChanged: (value) {
              final parsed = int.tryParse(value, radix: 16);
              if (parsed != null && value.length == 6) {
                setState(() {
                  _red = (parsed >> 16) & 0xFF;
                  _green = (parsed >> 8) & 0xFF;
                  _blue = parsed & 0xFF;
                });
              }
            },
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(_color),
          child: const Text('Use colour'),
        ),
      ],
    );
  }
}
