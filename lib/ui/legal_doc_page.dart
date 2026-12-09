import 'package:flutter/material.dart';

import '../legal/legal_content.dart';

enum LegalDocKind { terms, privacy }

class LegalDocPage extends StatelessWidget {
  const LegalDocPage({super.key, required this.kind});

  final LegalDocKind kind;

  @override
  Widget build(BuildContext context) {
    final isTerms = kind == LegalDocKind.terms;
    final title = isTerms ? LegalContent.termsTitle : LegalContent.privacyTitle;
    final sections =
        isTerms ? LegalContent.termsSections : LegalContent.privacySections;
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 40),
        children: [
          Text(
            title,
            style: theme.textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            '醍醐 App / Web',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          for (final s in sections) ...[
            const SizedBox(height: 20),
            Text(
              s.heading,
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              s.body,
              style: theme.textTheme.bodyMedium?.copyWith(height: 1.65),
            ),
          ],
        ],
      ),
    );
  }
}
