import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../core/dynamic_translator.dart';

class CustomerNavDestination {
  final IconData activeIcon;
  final IconData inactiveIcon;
  final String label;
  const CustomerNavDestination(this.activeIcon, this.inactiveIcon, this.label);
}

class CustomerBottomNavBar extends StatelessWidget {
  final int selectedIndex;
  final ValueChanged<int> onSelect;
  final Color activeColor;
  final Color inactiveColor;
  final Color backgroundColor;

  const CustomerBottomNavBar({
    super.key,
    required this.selectedIndex,
    required this.onSelect,
    required this.activeColor,
    required this.inactiveColor,
    required this.backgroundColor,
  });

  static const destinations = <CustomerNavDestination>[
    CustomerNavDestination(Icons.home_rounded, Icons.home_outlined, 'Home'),
    CustomerNavDestination(Icons.receipt_long_rounded, Icons.receipt_long_outlined, 'Orders'),
    CustomerNavDestination(Icons.two_wheeler_rounded, Icons.two_wheeler_outlined, 'Personal Services'),
    CustomerNavDestination(Icons.person_rounded, Icons.person_outline_rounded, 'Profile'),
  ];

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 80,
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      padding: const EdgeInsets.symmetric(horizontal: 6),
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(36),
        boxShadow: [
          BoxShadow(
            color: activeColor.withValues(alpha: 0.14),
            blurRadius: 30,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: MediaQuery.withClampedTextScaling(
        maxScaleFactor: 1.15,
        child: Row(
          children: [
            for (var i = 0; i < destinations.length; i++)
              Expanded(child: _item(i, destinations[i])),
          ],
        ),
      ),
    );
  }

  Widget _item(int index, CustomerNavDestination d) {
    final sel = selectedIndex == index;
    final color = sel ? activeColor : inactiveColor;
    return Semantics(
      button: true,
      selected: sel,
      label: '${d.label} tab',
      excludeSemantics: true,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: BorderRadius.circular(24),
          onTap: () {
            HapticFeedback.lightImpact();
            onSelect(index);
          },
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 300),
                curve: Curves.easeOutCubic,
                width: 52,
                height: 32,
                decoration: BoxDecoration(
                  color: sel ? activeColor.withValues(alpha: 0.12) : Colors.transparent,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Icon(sel ? d.activeIcon : d.inactiveIcon, color: color, size: 24),
              ),
              const SizedBox(height: 3),
              SizedBox(
                height: 28,
                child: Text(
                  d.label.trd,
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: color,
                    fontSize: 11.5,
                    height: 1.15,
                    fontWeight: sel ? FontWeight.w800 : FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
