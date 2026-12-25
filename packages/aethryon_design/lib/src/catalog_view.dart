import 'package:flutter/material.dart';

import '../aethryon_design.dart';

class CatalogEntry {
  final String id;
  final String title;
  final String subtitle;
  final String badge;
  final Tone tone;
  final VoidCallback onTap;
  const CatalogEntry({
    required this.id,
    required this.title,
    this.subtitle = '',
    required this.badge,
    this.tone = Tone.neutral,
    required this.onTap,
  });
}

class CatalogSection {
  final String title;
  final String? caption;
  final List<CatalogEntry> entries;
  const CatalogSection({
    required this.title,
    this.caption,
    required this.entries,
  });
}

/// A reference list: every provider the app knows, grouped, each with an honest status badge.
/// Every row is tappable (ready ones start sign-in; others explain themselves).
class ProviderCatalogView extends StatelessWidget {
  final Widget? header;
  final List<CatalogSection> sections;
  const ProviderCatalogView({super.key, this.header, required this.sections});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: ListView(
          padding: const EdgeInsets.all(Space.l),
          children: [
            if (header != null) header!,
            for (final s in sections) ...[
              Padding(
                padding: const EdgeInsets.only(top: Space.l, bottom: Space.xs),
                child: Text(
                  s.title,
                  style: Theme.of(context).textTheme.titleSmall,
                ),
              ),
              if (s.caption != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: Space.s),
                  child: Text(
                    s.caption!,
                    style: TextStyle(color: cs.onSurfaceVariant),
                  ),
                ),
              for (final e in s.entries)
                Card(
                  margin: const EdgeInsets.only(bottom: Space.s),
                  child: ListTile(
                    key: Key('cat_${e.id}'),
                    title: Text(e.title),
                    subtitle: e.subtitle.isEmpty
                        ? null
                        : Text(
                            e.subtitle,
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                          ),
                    trailing: StatusBadge(e.badge, tone: e.tone),
                    onTap: e.onTap,
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }
}
