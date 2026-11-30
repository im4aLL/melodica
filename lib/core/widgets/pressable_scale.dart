import 'package:flutter/material.dart';

import '../../app/theme/melodica_motion.dart';

/// Tactile press wrapper that replaces Material ink ripples with subtle
/// scale and opacity feedback.
class PressableScale extends StatefulWidget {
  /// Creates a pressable wrapper around [child].
  const PressableScale({
    required this.child,
    super.key,
    this.onTap,
    this.onLongPress,
    this.semanticLabel,
    this.pressedScale = MelodicaMotion.pressScale,
    this.pressedOpacity = MelodicaMotion.pressOpacity,
  });

  /// Child widget rendered inside the pressable area.
  final Widget child;

  /// Callback invoked when tapped. If null, press feedback is disabled.
  final VoidCallback? onTap;

  /// Optional callback invoked on long press.
  final VoidCallback? onLongPress;

  /// Optional accessibility label for screen readers.
  final String? semanticLabel;

  /// Scale applied while pressed down.
  final double pressedScale;

  /// Opacity applied while pressed down.
  final double pressedOpacity;

  @override
  State<PressableScale> createState() => _PressableScaleState();
}

/// Manages the active pressed animation state for [PressableScale].
class _PressableScaleState extends State<PressableScale> {
  bool _isPressed = false;

  /// Whether either a tap or long-press handler is attached.
  bool get _isInteractive => widget.onTap != null || widget.onLongPress != null;

  @override
  void didUpdateWidget(covariant PressableScale oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (!_isInteractive && _isPressed) {
      _isPressed = false;
    }
  }

  /// Updates [_isPressed] when the widget is interactive and the state changes.
  void _setPressed(bool value) {
    if (!_isInteractive || _isPressed == value) {
      return;
    }

    setState(() {
      _isPressed = value;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: _isInteractive,
      enabled: _isInteractive,
      label: widget.semanticLabel,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        onLongPress: widget.onLongPress,
        onTapDown: _isInteractive ? (_) => _setPressed(true) : null,
        onTapUp: _isInteractive ? (_) => _setPressed(false) : null,
        onTapCancel: _isInteractive ? () => _setPressed(false) : null,
        child: AnimatedScale(
          scale: _isPressed ? widget.pressedScale : 1.0,
          duration: MelodicaMotion.instant,
          curve: MelodicaMotion.standard,
          child: AnimatedOpacity(
            opacity: _isPressed ? widget.pressedOpacity : 1.0,
            duration: MelodicaMotion.instant,
            curve: MelodicaMotion.standard,
            child: widget.child,
          ),
        ),
      ),
    );
  }
}
