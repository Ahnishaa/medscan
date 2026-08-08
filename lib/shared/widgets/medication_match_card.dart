import 'package:flutter/material.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/string_matcher.dart';

/// A rich, accessible card that displays a confirmed medication match.
/// Designed for visually impaired users: large text, high contrast,
/// clear structure, and tactile affordances.
class MedicationMatchCard extends StatefulWidget {
  final MedicationMatch match;
  final VoidCallback onDismiss;

  const MedicationMatchCard({
    super.key,
    required this.match,
    required this.onDismiss,
  });

  @override
  State<MedicationMatchCard> createState() => _MedicationMatchCardState();
}

class _MedicationMatchCardState extends State<MedicationMatchCard>
    with SingleTickerProviderStateMixin {
  late final AnimationController _animCtrl;
  late final Animation<double> _scaleAnim;
  late final Animation<double> _fadeAnim;

  @override
  void initState() {
    super.initState();
    _animCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 500),
    );
    _scaleAnim = CurvedAnimation(
      parent: _animCtrl,
      curve: Curves.elasticOut,
    );
    _fadeAnim = CurvedAnimation(
      parent: _animCtrl,
      curve: Curves.easeIn,
    );
    _animCtrl.forward();
  }

  @override
  void dispose() {
    _animCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final med = widget.match.medication;
    final score = widget.match.score;

    return FadeTransition(
      opacity: _fadeAnim,
      child: ScaleTransition(
        scale: _scaleAnim,
        child: Container(
          decoration: BoxDecoration(
            color: AppTheme.darkCard,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: AppTheme.accent.withValues(alpha: 0.7),
              width: 1.5,
            ),
            boxShadow: [
              BoxShadow(
                color: AppTheme.accent.withValues(alpha: 0.2),
                blurRadius: 32,
                spreadRadius: 4,
                offset: Offset(0, 4),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // ── Header ──────────────────────────────────────────────────────
              _CardHeader(
                name: med.name,
                score: score,
                controlled: med.controlled,
                onDismiss: widget.onDismiss,
              ),

              const Divider(height: 1, color: AppTheme.darkBorder),

              Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // ── Drug details row ───────────────────────────────────────
                    _DetailsRow(
                      items: [
                        _DetailItem(
                          icon: Icons.science_outlined,
                          label: 'Active ingredient',
                          value: med.activeIngredient,
                        ),
                        _DetailItem(
                          icon: Icons.medication_liquid_outlined,
                          label: 'Form',
                          value: '${med.form} · ${med.dosage}',
                        ),
                      ],
                    ),

                    if (med.brandNames.isNotEmpty) ...[
                      const SizedBox(height: 14),
                      _InfoChips(
                        label: 'Also known as',
                        chips: med.brandNames,
                        chipColor: AppTheme.primaryBlue.withValues(alpha: 0.18),
                        textColor: AppTheme.primaryBlue,
                      ),
                    ],

                    const SizedBox(height: 18),
                    const _SectionLabel('Instructions'),
                    const SizedBox(height: 6),
                    Text(med.instructions, style: AppTheme.bodyLarge),

                    const SizedBox(height: 16),
                    const _SectionLabel('Side Effects'),
                    const SizedBox(height: 6),
                    Text(med.sideEffects,
                        style: AppTheme.bodyMedium.copyWith(
                            color: AppTheme.textSecondary)),

                    // ── Warning block ────────────────────────────────────────
                    if (med.warnings.isNotEmpty) ...[
                      const SizedBox(height: 18),
                      _WarningBlock(text: med.warnings),
                    ],

                    // ── Allergy flags ────────────────────────────────────────
                    if (med.allergyFlags.isNotEmpty) ...[
                      const SizedBox(height: 14),
                      _InfoChips(
                        label: 'Allergy alerts',
                        chips: med.allergyFlags,
                        chipColor: AppTheme.danger.withValues(alpha: 0.15),
                        textColor: AppTheme.danger,
                        icon: Icons.warning_amber_rounded,
                      ),
                    ],

                    const SizedBox(height: 20),
                    // ── Dismiss button ───────────────────────────────────────
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton.icon(
                        onPressed: widget.onDismiss,
                        icon: const Icon(Icons.camera_alt_outlined, size: 20),
                        label: const Text('Scan Again'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppTheme.primaryBlue,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 16),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ── Sub-widgets ──────────────────────────────────────────────────────────────

class _CardHeader extends StatelessWidget {
  final String name;
  final double score;
  final bool controlled;
  final VoidCallback onDismiss;

  const _CardHeader({
    required this.name,
    required this.score,
    required this.controlled,
    required this.onDismiss,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 18, 12, 18),
      decoration: BoxDecoration(
        color: AppTheme.darkSurface,
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Match confidence badge
          Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: LinearGradient(
                colors: [AppTheme.accent, AppTheme.primaryBlue],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
            ),
            child: Center(
              child: Text(
                '${(score * 100).round()}%',
                style: const TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  color: Colors.white,
                ),
              ),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.check_circle_rounded,
                        color: AppTheme.success, size: 16),
                    const SizedBox(width: 6),
                    Text('Match found',
                        style: AppTheme.labelLarge
                            .copyWith(color: AppTheme.success, fontSize: 12)),
                  ],
                ),
                const SizedBox(height: 4),
                Text(name,
                    style: AppTheme.headlineMedium.copyWith(fontSize: 20)),
                if (controlled) ...[
                  const SizedBox(height: 4),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: AppTheme.warning.withValues(alpha: 0.2),
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(
                          color: AppTheme.warning.withValues(alpha: 0.5)),
                    ),
                    child: Text('CONTROLLED SUBSTANCE',
                        style: AppTheme.labelLarge.copyWith(
                            fontSize: 10, color: AppTheme.warning)),
                  ),
                ],
              ],
            ),
          ),
          IconButton(
            icon: const Icon(Icons.close_rounded,
                color: AppTheme.textSecondary, size: 22),
            onPressed: onDismiss,
            tooltip: 'Dismiss and scan again',
          ),
        ],
      ),
    );
  }
}

class _DetailsRow extends StatelessWidget {
  final List<_DetailItem> items;
  const _DetailsRow({required this.items});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: items
          .map((item) => Expanded(
                child: _DetailCell(item: item),
              ))
          .toList(),
    );
  }
}

class _DetailItem {
  final IconData icon;
  final String label;
  final String value;

  const _DetailItem(
      {required this.icon, required this.label, required this.value});
}

class _DetailCell extends StatelessWidget {
  final _DetailItem item;
  const _DetailCell({required this.item});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      margin: const EdgeInsets.only(right: 8),
      decoration: BoxDecoration(
        color: AppTheme.darkSurface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppTheme.darkBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(item.icon, color: AppTheme.accent, size: 18),
          const SizedBox(height: 6),
          Text(item.label,
              style:
                  AppTheme.bodyMedium.copyWith(fontSize: 10)),
          const SizedBox(height: 2),
          Text(item.value,
              style: AppTheme.labelLarge.copyWith(fontSize: 13)),
        ],
      ),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  final String text;
  const _SectionLabel(this.text);

  @override
  Widget build(BuildContext context) {
    return Text(
      text.toUpperCase(),
      style: AppTheme.labelLarge.copyWith(
        fontSize: 10,
        letterSpacing: 1.2,
        color: AppTheme.textSecondary,
      ),
    );
  }
}

class _WarningBlock extends StatelessWidget {
  final String text;
  const _WarningBlock({required this.text});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppTheme.warning.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppTheme.warning.withValues(alpha: 0.4)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.warning_amber_rounded,
              color: AppTheme.warning, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: AppTheme.bodyMedium
                  .copyWith(color: AppTheme.warning.withValues(alpha: 0.9)),
            ),
          ),
        ],
      ),
    );
  }
}

class _InfoChips extends StatelessWidget {
  final String label;
  final List<String> chips;
  final Color chipColor;
  final Color textColor;
  final IconData? icon;

  const _InfoChips({
    required this.label,
    required this.chips,
    required this.chipColor,
    required this.textColor,
    this.icon,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _SectionLabel(label),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: chips.map((chip) {
            return Container(
              padding:
                  const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: chipColor,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: textColor.withValues(alpha: 0.3)),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (icon != null) ...[
                    Icon(icon, color: textColor, size: 13),
                    const SizedBox(width: 4),
                  ],
                  Text(chip,
                      style: AppTheme.labelLarge
                          .copyWith(fontSize: 12, color: textColor)),
                ],
              ),
            );
          }).toList(),
        ),
      ],
    );
  }
}
