import 'package:flutter/material.dart';

class WindowCaptionButton extends StatelessWidget {
  const WindowCaptionButton({
    super.key,
    required this.width,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.isClose = false,
  });

  final double width;
  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;
  final bool isClose;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      waitDuration: const Duration(milliseconds: 500),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: onPressed,
          hoverColor:
              isClose ? const Color(0xFFC42B1C) : const Color(0xFF2A2E37),
          child: SizedBox(
            width: width,
            height: 36,
            child: Icon(
              icon,
              size: 14,
              color: onPressed == null
                  ? Theme.of(context).disabledColor
                  : Colors.grey.shade300,
            ),
          ),
        ),
      ),
    );
  }
}
