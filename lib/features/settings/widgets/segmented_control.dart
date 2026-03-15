import 'package:flutter/material.dart';

class SegmentedControl extends StatelessWidget {
  final String? label;
  final int selectedIndex;
  final ValueChanged<int> onSelected;
  final List<String> options;

  const SegmentedControl({
    super.key,
    this.label,
    required this.selectedIndex,
    required this.onSelected,
    required this.options,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (label != null) ...[
          Text(
            label!,
            style: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              color: Color(0xFF2d2d2d),
            ),
          ),
          const SizedBox(height: 8),
        ],
        LayoutBuilder(
          builder: (context, constraints) {
            final itemWidth = (constraints.maxWidth - 12) / options.length;
            final colorScheme = Theme.of(context).colorScheme;
            return DecoratedBox(
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: Colors.black12),
              ),
              child: ToggleButtons(
                isSelected: List<bool>.generate(
                  options.length,
                  (index) => index == selectedIndex,
                ),
                onPressed: onSelected,
                borderRadius: BorderRadius.circular(16),
                constraints: BoxConstraints(
                  minWidth: itemWidth,
                  minHeight: 44,
                ),
                selectedColor: colorScheme.primary,
                color: Colors.black45,
                fillColor: colorScheme.primary.withValues(alpha: 0.12),
                borderColor: Colors.transparent,
                selectedBorderColor: Colors.transparent,
                children: options
                    .map((text) => Text(
                          text,
                          style: const TextStyle(
                            fontWeight: FontWeight.w600,
                            fontSize: 13,
                            letterSpacing: 0.3,
                          ),
                        ))
                    .toList(),
              ),
            );
          },
        ),
      ],
    );
  }
}
