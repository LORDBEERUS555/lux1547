import 'package:e1547/lux/lux.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';

/// Lux1547 v4.1: the mood dial's face — the same line-drawn smiley
/// the mood row has always shown, except its expression is a
/// continuous function of the dial position. No emoji and no
/// snapping between stages: the eyes open, the cheeks warm, the
/// mouth opens wider and the tongue slides out gradually, until
/// at the wild end it is panting. Drawn in the app's icon style.
class MoodFace extends StatelessWidget {
  const MoodFace({super.key, required this.value, this.size = 34});

  /// Dial position, 0 (soft) to 1 (wild).
  final double value;
  final double size;

  @override
  Widget build(BuildContext context) {
    final Color color =
        IconTheme.of(context).color ??
        Theme.of(context).iconTheme.color ??
        Colors.black;
    return CustomPaint(
      size: Size.square(size),
      painter: _MoodFacePainter(
        value: value.clamp(0, 1).toDouble(),
        color: color,
      ),
    );
  }
}

double _moodSmooth(double t, double start, double end) {
  final double x = ((t - start) / (end - start)).clamp(0, 1).toDouble();
  return x * x * (3 - 2 * x);
}

class _MoodFacePainter extends CustomPainter {
  const _MoodFacePainter({required this.value, required this.color});

  final double value;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final double s = size.width;
    final double t = value;
    final Paint line = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = s * 0.055
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    // Heat: cheeks warm up across the upper half of the dial.
    final double heat = _moodSmooth(t, 0.35, 1);
    if (heat > 0) {
      final Paint blush = Paint()
        ..color = const Color(0xFFE53935).withValues(alpha: heat * 0.45)
        ..style = PaintingStyle.fill;
      for (final double cx in [0.27, 0.73]) {
        canvas.drawOval(
          Rect.fromCenter(
            center: Offset(cx * s, 0.60 * s),
            width: 0.17 * s,
            height: 0.10 * s,
          ),
          blush,
        );
      }
    }

    // Head.
    canvas.drawCircle(Offset(0.5 * s, 0.5 * s), 0.44 * s, line);

    // Eyes: closed content lines at the soft end, opening
    // gradually into round eyes as the dial climbs.
    final double open = _moodSmooth(t, 0.10, 0.55);
    final Paint eyePaint = Paint()
      ..color = color
      ..style = PaintingStyle.fill;
    for (final double cx in [0.36, 0.64]) {
      final double eyeHeight = (0.015 + 0.095 * open) * s;
      final double eyeWidth = (0.085 - 0.015 * open) * s;
      canvas.drawOval(
        Rect.fromCenter(
          center: Offset(cx * s, 0.42 * s),
          width: eyeWidth,
          height: eyeHeight,
        ),
        eyePaint,
      );
    }

    // Brows: rise in as it heats up.
    final double brow = _moodSmooth(t, 0.45, 1);
    if (brow > 0) {
      final Paint browPaint = Paint()
        ..color = color.withValues(alpha: brow)
        ..style = PaintingStyle.stroke
        ..strokeWidth = s * 0.05
        ..strokeCap = StrokeCap.round;
      final double browY = (0.335 - 0.035 * brow) * s;
      for (final double cx in [0.36, 0.64]) {
        canvas.drawLine(
          Offset((cx - 0.055) * s, browY + 0.012 * s),
          Offset((cx + 0.055) * s, browY - 0.012 * s),
          browPaint,
        );
      }
    }

    // Mouth: a closed smile that opens progressively. The open
    // mouth is a filled shape whose bottom drops as it opens.
    final double mouthWidth = (0.26 + 0.18 * t) * s;
    final double mouthTop = 0.615 * s;
    final double openMouth = _moodSmooth(t, 0.30, 0.82);
    final double mouthBottom = mouthTop + (0.045 + 0.125 * openMouth) * s;
    final Path mouth = Path()
      ..moveTo(0.5 * s - mouthWidth / 2, mouthTop)
      ..quadraticBezierTo(
        0.5 * s,
        mouthTop + (mouthBottom - mouthTop) * 2,
        0.5 * s + mouthWidth / 2,
        mouthTop,
      );
    if (openMouth > 0.05) {
      mouth.close();
      canvas.drawPath(
        mouth,
        Paint()
          ..color = color
          ..style = PaintingStyle.fill,
      );
    } else {
      canvas.drawPath(mouth, line);
    }

    // Tongue: slides out over the last stretch of the dial —
    // by the wild end the face is panting.
    final double pant = _moodSmooth(t, 0.60, 1);
    if (pant > 0) {
      final double tongueLength = pant * 0.115 * s;
      final double tongueWidth = 0.15 * s;
      final Rect tongueRect = Rect.fromLTWH(
        0.5 * s - tongueWidth / 2,
        mouthBottom - 0.02 * s,
        tongueWidth,
        tongueLength + 0.02 * s,
      );
      canvas.drawRRect(
        RRect.fromRectAndCorners(
          tongueRect,
          bottomLeft: Radius.circular(tongueWidth / 2),
          bottomRight: Radius.circular(tongueWidth / 2),
        ),
        Paint()
          ..color = const Color(
            0xFFE56B7E,
          ).withValues(alpha: 0.35 + 0.65 * pant)
          ..style = PaintingStyle.fill,
      );
      // The tongue's centre crease.
      canvas.drawLine(
        Offset(0.5 * s, mouthBottom + 0.015 * s),
        Offset(0.5 * s, mouthBottom + tongueLength - 0.015 * s),
        Paint()
          ..color = const Color(0xFFB03A4B).withValues(alpha: pant * 0.7)
          ..strokeWidth = s * 0.03
          ..strokeCap = StrokeCap.round,
      );
    }
  }

  @override
  bool shouldRepaint(_MoodFacePainter oldDelegate) =>
      oldDelegate.value != value || oldDelegate.color != color;
}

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
            leading: MoodFace(value: value),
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
