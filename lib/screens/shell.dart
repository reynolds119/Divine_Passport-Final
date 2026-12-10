import 'package:flutter/material.dart';

import '../theme.dart';
import 'give_screen.dart';
import 'home_screen.dart';
import 'profile_screen.dart';
import 'saved_screen.dart';

/// Adaptive navigation for the four member areas.
class MemberShell extends StatefulWidget {
  const MemberShell({super.key});

  @override
  State<MemberShell> createState() => _MemberShellState();
}

class _MemberShellState extends State<MemberShell> {
  int _index = 0;
  final _saved = GlobalKey<SavedScreenState>();

  @override
  Widget build(BuildContext context) {
    final c = context.dp;
    return LayoutBuilder(builder: (context, constraints) {
      final wideLayout = constraints.maxWidth >= 800;
      final screens = IndexedStack(index: _index, children: [
        HomeScreen(
          active: _index == 0,
          onNavigate: _navigateTo,
        ),
        SavedScreen(key: _saved, onBack: () => _navigateTo(0)),
        GiveScreen(onBack: () => _navigateTo(0)),
        ProfileScreen(onBack: () => _navigateTo(0)),
      ]);
      final app = Scaffold(
        body: wideLayout
            ? Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  NavigationRail(
                    backgroundColor: c.surface,
                    selectedIndex: _index,
                    onDestinationSelected: _navigateTo,
                    labelType: NavigationRailLabelType.all,
                    destinations: const [
                      NavigationRailDestination(
                        icon: Icon(Icons.home_outlined),
                        selectedIcon: Icon(Icons.home_rounded),
                        label: Text('Today'),
                      ),
                      NavigationRailDestination(
                        icon: Icon(Icons.star_border_rounded),
                        selectedIcon: Icon(Icons.star_rounded),
                        label: Text('Saved'),
                      ),
                      NavigationRailDestination(
                        icon: Icon(Icons.favorite_border_rounded),
                        selectedIcon: Icon(Icons.favorite_rounded),
                        label: Text('Give'),
                      ),
                      NavigationRailDestination(
                        icon: Icon(Icons.person_outline_rounded),
                        selectedIcon: Icon(Icons.person_rounded),
                        label: Text('Profile'),
                      ),
                    ],
                  ),
                  VerticalDivider(width: 1, color: c.border),
                  Expanded(child: screens),
                ],
              )
            : screens,
        bottomNavigationBar: wideLayout
            ? null
            : NavigationBar(
                selectedIndex: _index,
                onDestinationSelected: _navigateTo,
                destinations: const [
                  NavigationDestination(
                      icon: Icon(Icons.home_outlined),
                      selectedIcon: Icon(Icons.home_rounded),
                      label: 'Today'),
                  NavigationDestination(
                      icon: Icon(Icons.star_border_rounded),
                      selectedIcon: Icon(Icons.star_rounded),
                      label: 'Saved'),
                  NavigationDestination(
                      icon: Icon(Icons.favorite_border_rounded),
                      selectedIcon: Icon(Icons.favorite_rounded),
                      label: 'Give'),
                  NavigationDestination(
                      icon: Icon(Icons.person_outline_rounded),
                      selectedIcon: Icon(Icons.person_rounded),
                      label: 'Profile'),
                ],
              ),
      );
      return ColoredBox(
        color: c.bg,
        child: Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: wideLayout ? 1280 : 640),
            child: app,
          ),
        ),
      );
    });
  }

  void _navigateTo(int index) {
    setState(() => _index = index);
    if (index == 1) _saved.currentState?.load();
  }
}
