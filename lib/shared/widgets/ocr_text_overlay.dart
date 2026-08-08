import 'package:flutter/material.dart';
import '../../core/theme/app_theme.dart';

/// Displays the OCR-extracted text as a floating overlay on the camera preview.
/// Uses a semi-transparent card with high-contrast text for maximum legibility.
class OcrTextOverlay extends StatelessWidget {
  final String text;
  final bool isProcessing;

  const OcrTextOverlay({
    super.key,
    required this.text,
    required this.isProcessing,
  });

  @override
  Widget build(BuildContext context) {
    final hasText = text.trim().isNotEmpty;

    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 300),
      transitionBuilder: (child, animation) => FadeTransition(
        opacity: animation,
        child: SlideTransition(
          position: Tween<Offset>(
            begin: const Offset(0, 0.1),
            end: Offset.zero,
          ).animate(animation),
          child: child,
        ),
      ),
      child: hasText
          ? _TextCard(key: ValueKey(text), text: text)
          : _StatusCard(key: const ValueKey('status'), isProcessing: isProcessing),
    );
  }
}

class _TextCard extends StatelessWidget {
  final String text;
  const _TextCard({super.key, required this.text});

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppTheme.darkCard.withValues(alpha: 0.92),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppTheme.accent.withValues(alpha: 0.6), width: 1.5),
        boxShadow: [
          BoxShadow(
            color: AppTheme.accent.withValues(alpha: 0.15),
            blurRadius: 20,
            spreadRadius: 2,
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Icon(Icons.document_scanner_rounded,
                  color: AppTheme.accent, size: 18),
              const SizedBox(width: 8),
              Text(
                'Text Detected',
                style: AppTheme.labelLarge.copyWith(color: AppTheme.accent),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            text,
            style: AppTheme.bodyLarge,
            maxLines: 8,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }
}

class _StatusCard extends StatelessWidget {
  final bool isProcessing;
  const _StatusCard({super.key, required this.isProcessing});

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
      decoration: BoxDecoration(
        color: AppTheme.darkCard.withValues(alpha: 0.80),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppTheme.darkBorder, width: 1),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (isProcessing)
            const SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: AppTheme.primaryBlue,
              ),
            )
          else
            const Icon(Icons.camera_alt_outlined,
                color: AppTheme.textSecondary, size: 18),
          const SizedBox(width: 10),
          Text(
            isProcessing ? 'Analysing frame…' : 'Point camera at a label',
            style: AppTheme.bodyMedium,
          ),
        ],
      ),
    );
  }
}
