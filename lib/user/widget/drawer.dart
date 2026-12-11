import 'package:e1547/client/client.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/lux/widget/streak_flame.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';

class UserDrawerHeader extends StatelessWidget {
  const UserDrawerHeader({super.key});

  @override
  Widget build(BuildContext context) {
    return Consumer<Client>(
      builder: (context, client, child) => DrawerHeader(
        // Lux1547 "Premium paw": deep-purple gradient header.
        decoration: BoxDecoration(gradient: Theme.of(context).barGradient),
        child: const Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CurrentIdentityTile(),
              SizedBox(height: 8),
              StreakFlame(),
            ],
          ),
        ),
      ),
    );
  }
}
