import 'dart:math';

import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';

/// Lux1547 v5.4: the column count a post grid gets for a given
/// width and Tile size setting. This is the stock TileLayout math
/// (lib/shared/widget/tiles.dart), factored out so the Lux grids —
/// which live on standalone routes with no TileLayout ancestor —
/// lay out exactly like the stock feeds.
int luxCrossAxisCount(double maxWidth, int tileSize) =>
    max(1, maxWidth / tileSize).round();

/// A post grid that follows the user's Tile size setting.
///
/// The stock feeds read their column count from a TileLayout
/// ancestor; the Lux pages (Hidden gems, Today's shelf, From Remi,
/// the rule34 grids) are standalone routes without one and used to
/// hardcode 2 columns — fine on a phone, unusable in a wide desktop
/// window, where two columns meant ~950px tiles. This grid reads
/// the setting itself and rebuilds when it changes.
class LuxTileGrid extends StatelessWidget {
  const LuxTileGrid({
    super.key,
    required this.itemCount,
    required this.itemBuilder,
    this.shrinkWrap = false,
    this.physics,
  });

  final int itemCount;
  final IndexedWidgetBuilder itemBuilder;
  final bool shrinkWrap;
  final ScrollPhysics? physics;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: context.watch<Settings>().tileSize,
      builder: (context, tileSize, child) => LayoutBuilder(
        builder: (context, constraints) => GridView.builder(
          shrinkWrap: shrinkWrap,
          physics: physics,
          padding: const EdgeInsets.all(4),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: luxCrossAxisCount(constraints.maxWidth, tileSize),
            mainAxisSpacing: 4,
            crossAxisSpacing: 4,
          ),
          itemCount: itemCount,
          itemBuilder: itemBuilder,
        ),
      ),
    );
  }
}
