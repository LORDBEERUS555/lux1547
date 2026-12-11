import 'package:e1547/lux/lux.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';

/// Lux1547 v4: carries the colour filter's state into the post
/// list, which re-sorts loaded pages by thumbnail colour while the
/// scope is present. Pages without the scope are untouched.
class ColourSortScope extends InheritedWidget {
  const ColourSortScope({
    super.key,
    required this.service,
    required this.target,
    required super.child,
  });

  final PostColourService service;
  final int target;

  static ColourSortScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ColourSortScope>();

  @override
  bool updateShouldNotify(ColourSortScope oldWidget) =>
      service != oldWidget.service || target != oldWidget.target;
}

/// Wraps a post list with the colour sort whenever the colour
/// filter is enabled in settings.
class ColourSortGate extends StatefulWidget {
  const ColourSortGate({super.key, required this.child});

  final Widget child;

  @override
  State<ColourSortGate> createState() => _ColourSortGateState();
}

class _ColourSortGateState extends State<ColourSortGate> {
  late final PostColourService _service;

  @override
  void initState() {
    super.initState();
    final settings = context.read<Settings>();
    _service = PostColourService(
      readCache: () => settings.postColourCache.value,
      writeCache: (value) => settings.postColourCache.value = value,
    );
  }

  @override
  void dispose() {
    _service.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<Settings>();
    return ValueListenableBuilder<bool>(
      valueListenable: settings.colourFilterEnabled,
      builder: (context, enabled, child) {
        if (!enabled) return widget.child;
        return ValueListenableBuilder<int>(
          valueListenable: settings.colourFilterValue,
          builder: (context, target, child) => ColourSortScope(
            service: _service,
            target: target,
            child: widget.child,
          ),
        );
      },
    );
  }
}
