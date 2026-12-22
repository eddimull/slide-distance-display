import 'package:flutter/material.dart';

import 'seventh.dart';

/// A row that opens something: a gold icon, a name, a line under it, and a
/// chevron. The tools on Play, the paths on Learn, the pages on Progress.
class SeventhEntry extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? sub;
  final VoidCallback? onTap;
  final Widget? trailing;

  const SeventhEntry({
    super.key,
    required this.icon,
    required this.title,
    this.sub,
    this.onTap,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) => Material(
    color: Seventh.card,
    borderRadius: BorderRadius.circular(Seventh.buttonRadius),
    child: InkWell(
      borderRadius: BorderRadius.circular(Seventh.buttonRadius),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(
          children: [
            Icon(icon, size: 28,
                color: onTap == null ? Seventh.faint : Seventh.accent),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title,
                      style: Seventh.heading.copyWith(
                          color: onTap == null ? Seventh.muted : Seventh.text)),
                  if (sub != null) ...[
                    const SizedBox(height: 3),
                    Text(sub!, style: Seventh.small.copyWith(fontSize: 13)),
                  ],
                ],
              ),
            ),
            ?trailing,
            const SizedBox(width: 6),
            const Icon(Icons.chevron_right, color: Seventh.muted),
          ],
        ),
      ),
    ),
  );
}

/// A tab's lead card: the teal wash with a thin edge.
class HeroCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  const HeroCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.fromLTRB(16, 12, 16, 16),
  });

  @override
  Widget build(BuildContext context) => Container(
    padding: padding,
    decoration: BoxDecoration(
      gradient: Seventh.heroGradient,
      border: Border.all(color: Seventh.heroLine),
      borderRadius: BorderRadius.circular(Seventh.cardRadius),
    ),
    child: child,
  );
}

/// A gold section label in capitals: "TOOLS".
class SectionLabel extends StatelessWidget {
  final String text;
  const SectionLabel(this.text, {super.key});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 6, 4, 2),
    child: Text(text.toUpperCase(), style: Seventh.label),
  );
}
