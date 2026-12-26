import 'package:material_ui/material_ui.dart';

import '../tokens.g.dart';

enum MmButtonVariant { primary, secondary, text, danger }

/// Bouton du Design System : états normal, pressé, désactivé, chargement.
class MmButton extends StatelessWidget {
  const MmButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.variant = MmButtonVariant.primary,
    this.loading = false,
    this.icon,
    this.expand = true,
  });

  final String label;
  final VoidCallback? onPressed;
  final MmButtonVariant variant;
  final bool loading;
  final IconData? icon;
  final bool expand;

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null && !loading;
    final (background, foreground, border) = switch (variant) {
      MmButtonVariant.primary => (MmColors.primary, MmColors.onPrimary, MmColors.primary),
      MmButtonVariant.secondary => (MmColors.surface, MmColors.primary, MmColors.primary),
      MmButtonVariant.text => (Colors.transparent, MmColors.ink, Colors.transparent),
      MmButtonVariant.danger => (MmColors.surface, MmColors.error, MmColors.error),
    };

    final child = loading
        ? Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2, color: foreground)),
              const SizedBox(width: MmSpace.s3),
              const Text('Chargement…'),
            ],
          )
        : Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[Icon(icon, size: 20), const SizedBox(width: MmSpace.s2)],
              Flexible(
                child: FittedBox(fit: BoxFit.scaleDown, child: Text(label, maxLines: 1)),
              ),
            ],
          );

    final button = TextButton(
      onPressed: enabled ? onPressed : null,
      style: ButtonStyle(
        minimumSize: const WidgetStatePropertyAll(Size(MmSizes.touchTarget, MmSizes.buttonHeight)),
        padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: MmSpace.s6)),
        textStyle: const WidgetStatePropertyAll(
          TextStyle(fontFamily: MmFonts.heading, fontSize: MmFontSizes.button, fontWeight: FontWeight.w600),
        ),
        shape: WidgetStatePropertyAll(
          RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(MmRadius.md),
            side: BorderSide(color: enabled ? border : MmColors.border),
          ),
        ),
        backgroundColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.disabled)) {
            return variant == MmButtonVariant.primary ? MmColors.border : background;
          }
          if (states.contains(WidgetState.pressed) && variant == MmButtonVariant.primary) {
            return Color.lerp(MmColors.primary, MmColors.surface, 0.35);
          }
          return background;
        }),
        foregroundColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.disabled) ? MmColors.disabled : foreground,
        ),
        animationDuration: MmMotion.micro,
      ),
      child: child,
    );

    return Semantics(
      button: true,
      enabled: enabled,
      label: loading ? 'Chargement' : label,
      excludeSemantics: true,
      child: expand ? SizedBox(width: double.infinity, child: button) : button,
    );
  }
}
