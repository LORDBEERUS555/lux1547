import 'package:e1547/lux/lux.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';

/// Lux1547 v5: Arstar's pencil. It mirrors the About to Cum
/// button's spot on the OPPOSITE side from the user's preferred
/// hand (the user is left-handed, so the pencil lives on the
/// right): the main controls stay under the strong hand, and the
/// "describe it in your own words" button sits across from them.
/// Tap it, say what you want in plain words, and Arstar searches
/// everything and answers.
class ArstarButton extends StatelessWidget {
  const ArstarButton({super.key});

  @override
  Widget build(BuildContext context) {
    final handedness = Handedness.of(context);
    return Positioned(
      bottom: 92,
      // Opposite side from the preferred hand — the mirror of
      // CumButton's placement.
      left: handedness == Handedness.right ? 16 : null,
      right: handedness == Handedness.left ? 16 : null,
      child: Tooltip(
        message: 'Ask Arstar',
        child: Material(
          shape: const CircleBorder(),
          elevation: 6,
          child: Ink(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: Theme.of(context).accentGradient,
            ),
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (context) => const ArstarPage()),
              ),
              child: const SizedBox(
                width: 56,
                height: 56,
                child: Icon(Icons.edit, color: Colors.white, size: 28),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
