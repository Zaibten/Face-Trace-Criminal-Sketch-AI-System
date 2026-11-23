// ignore_for_file: prefer_const_literals_to_create_immutables

import 'package:flutter/material.dart';
import '../features/CustomModel/AI.dart';
import '../features/RecordSketches/records_screen.dart';
import '../features/SaveSkecthes/saved_sketches_screen.dart';
import '../features/art/screens/saved_arts_screen.dart';
import '../features/home/screens/home_screen.dart';
// ↓ the new screens (put them in the same folder as home_screen.dart,
//   or change these paths to wherever you saved them)
import '../features/setting/setting.dart';

class BottomBar extends StatefulWidget {
  static const String routeName = 'actual-home';
  const BottomBar({Key? key}) : super(key: key);

  @override
  State<BottomBar> createState() => _BottomBarState();
}

class _BottomBarState extends State<BottomBar> with TickerProviderStateMixin {
  int _selectedIndex = 0;
  late AnimationController _animationController;
  late Animation<double> _fadeAnimation;

  // Bumped every time you switch TO Records / Sketches so they reload fresh data
  // (IndexedStack would otherwise keep showing the data from app start).
  int _recordsTick = 0;
  int _sketchesTick = 0;

  // Tab order: 0 Home, 1 Saved, 2 Records, 3 Sketches, 4 AI, 5 Settings
  List<Widget> get _screens => [
        const HomeScreen(),
        const ArtsScreen(),
        KeyedSubtree(
          key: ValueKey('records-$_recordsTick'),
          child: const RecordsScreen(embedded: true),
        ),
        KeyedSubtree(
          key: ValueKey('sketches-$_sketchesTick'),
          child: const SavedSketchesScreen(embedded: true),
        ),
        const AIScreen(),
        const SettingsScreen(),
      ];

  @override
  void initState() {
    super.initState();
    _animationController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 300),
    );
    _fadeAnimation = CurvedAnimation(
      parent: _animationController,
      curve: Curves.easeInOut,
    );
    _animationController.forward();
  }

  @override
  void dispose() {
    _animationController.dispose();
    super.dispose();
  }

  void _onTabTap(int index) {
    setState(() {
      if (index != _selectedIndex) {
        if (index == 2) _recordsTick++;
        if (index == 3) _sketchesTick++;
      }
      _selectedIndex = index;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(
        index: _selectedIndex,
        children: _screens,
      ),
      bottomNavigationBar: FadeTransition(
        opacity: _fadeAnimation,
        child: Container(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                const Color(0xFF0A1628).withOpacity(0.95),
                const Color(0xFF080C12),
              ],
            ),
            boxShadow: [
              BoxShadow(
                blurRadius: 30,
                color: const Color(0xFF4D9FFF).withOpacity(0.1),
                offset: const Offset(0, -5),
              ),
            ],
            border: Border(
              top: BorderSide(
                color: const Color(0xFF4D9FFF).withOpacity(0.2),
                width: 0.5,
              ),
            ),
          ),
          child: SafeArea(
            child: Padding(
              // slightly tighter than before so 6 tabs fit on small phones
              padding: const EdgeInsets.symmetric(horizontal: 8.0, vertical: 12),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children: [
                  _buildNavItem(
                    index: 0,
                    icon: Icons.home_rounded,
                    label: 'Home',
                    activeIcon: Icons.home_rounded,
                  ),
                  _buildNavItem(
                    index: 1,
                    icon: Icons.folder_outlined,
                    label: 'Saved',
                    activeIcon: Icons.folder_rounded,
                  ),
                  _buildNavItem(
                    index: 2,
                    icon: Icons.folder_shared_outlined,
                    label: 'Records',
                    activeIcon: Icons.folder_shared_rounded,
                  ),
                  _buildNavItem(
                    index: 3,
                    icon: Icons.history_rounded,
                    label: 'Sketches',
                    activeIcon: Icons.history_rounded,
                  ),
                  _buildNavItem(
                    index: 4,
                    icon: Icons.auto_awesome_outlined,
                    label: 'AI',
                    activeIcon: Icons.auto_awesome_rounded,
                  ),
                  _buildNavItem(
                    index: 5,
                    icon: Icons.settings_outlined,
                    label: 'Settings',
                    activeIcon: Icons.settings_rounded,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildNavItem({
    required int index,
    required IconData icon,
    required IconData activeIcon,
    required String label,
  }) {
    final isSelected = _selectedIndex == index;

    return GestureDetector(
      onTap: () => _onTabTap(index),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeInOutCubic,
        padding: EdgeInsets.symmetric(
          horizontal: isSelected ? 12 : 8,
          vertical: 10,
        ),
        decoration: BoxDecoration(
          gradient: isSelected
              ? LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    const Color(0xFF4D9FFF).withOpacity(0.2),
                    const Color(0xFF4D9FFF).withOpacity(0.05),
                  ],
                )
              : null,
          borderRadius: BorderRadius.circular(30),
          border: Border.all(
            color: isSelected
                ? const Color(0xFF4D9FFF).withOpacity(0.5)
                : Colors.transparent,
            width: 1,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Stack(
              alignment: Alignment.center,
              children: [
                if (isSelected)
                  Positioned(
                    child: AnimatedBuilder(
                      animation: _animationController,
                      builder: (context, child) {
                        return Container(
                          width: 30,
                          height: 30,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            gradient: RadialGradient(
                              colors: [
                                const Color(0xFF4D9FFF).withOpacity(0.3),
                                Colors.transparent,
                              ],
                              radius: 0.8,
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                Icon(
                  isSelected ? activeIcon : icon,
                  color: isSelected
                      ? const Color(0xFF4D9FFF)
                      : Colors.grey[500],
                  size: 22,
                ),
              ],
            ),
            if (isSelected) ...[
              const SizedBox(width: 6),
              TweenAnimationBuilder(
                duration: const Duration(milliseconds: 300),
                tween: Tween<double>(begin: 0, end: 1),
                curve: Curves.easeOutCubic,
                builder: (context, value, child) {
                  return Opacity(
                    opacity: value,
                    child: Transform.translate(
                      offset: Offset(10 * (1 - value), 0),
                      child: Text(
                        label,
                        style: const TextStyle(
                          color: Color(0xFF4D9FFF),
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 0.3,
                        ),
                      ),
                    ),
                  );
                },
              ),
            ],
          ],
        ),
      ),
    );
  }
}