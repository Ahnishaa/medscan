import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';
import '../../../core/services/hive_service.dart';
import '../../../core/services/tts_service.dart';
import '../../../core/theme/app_theme.dart';
import '../../reminders/presentation/reminders_screen.dart';
import '../../scanner/presentation/scanner_screen.dart';
import '../../settings/presentation/settings_screen.dart';

/// Scan History Dashboard — the home screen shown after successful authentication.
///
/// Displays all past scans retrieved from the local Hive database,
/// sorted newest-first. Provides a prominent "Start Scanning" button to launch
/// [ScannerScreen]. All data is strictly on-device — no network calls.
class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key});

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen>
    with SingleTickerProviderStateMixin {
  List<Map> _history = [];
  bool _loading = true;

  late final AnimationController _fabCtrl;
  late final Animation<double> _fabAnim;

  @override
  void initState() {
    super.initState();

    _fabCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    );
    _fabAnim = CurvedAnimation(parent: _fabCtrl, curve: Curves.elasticOut);

    _loadHistory();
  }

  @override
  void dispose() {
    _fabCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadHistory() async {
    final history = HiveService.instance.getScanHistory();
    if (mounted) {
      setState(() {
        _history = history;
        _loading = false;
      });
      // Delay FAB entrance for a polished stagger effect.
      await Future.delayed(const Duration(milliseconds: 200));
      if (mounted) _fabCtrl.forward();
    }
  }

  Future<void> _clearHistory() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppTheme.darkCard,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('Clear History', style: TextStyle(color: AppTheme.textPrimary)),
        content: const Text(
          'This will permanently delete all scan records. Continue?',
          style: TextStyle(color: AppTheme.textSecondary),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel', style: TextStyle(color: AppTheme.textSecondary)),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Clear', style: TextStyle(color: AppTheme.danger)),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      await HiveService.instance.clearScanHistory();
      if (mounted) setState(() => _history = []);
    }
  }

  /// Generates a formatted scan history report and triggers the native share sheet.
  Future<void> _exportHistory() async {
    HapticFeedback.mediumImpact();
    final text = HiveService.instance.generateExportText();
    await Share.share(
      text,
      subject: 'MedScan — Medication History Report',
    );
  }

  void _openScanner() {
    HapticFeedback.mediumImpact();
    Navigator.push(
      context,
      PageRouteBuilder(
        pageBuilder: (_, anim, _) => const ScannerScreen(),
        transitionsBuilder: (_, anim, _, child) => FadeTransition(
          opacity: anim,
          child: SlideTransition(
            position: Tween<Offset>(
              begin: const Offset(0, 0.06),
              end: Offset.zero,
            ).animate(CurvedAnimation(parent: anim, curve: Curves.easeOutCubic)),
            child: child,
          ),
        ),
        transitionDuration: const Duration(milliseconds: 400),
      ),
    ).then((_) {
      // Refresh history when returning from the scanner.
      _loadHistory();
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.darkBackground,
      body: Stack(
        children: [
          // ── Ambient top glow ──────────────────────────────────────────────
          Positioned(
            top: -60,
            right: -40,
            child: Container(
              width: 260,
              height: 260,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(
                  colors: [
                    AppTheme.accent.withValues(alpha: 0.10),
                    Colors.transparent,
                  ],
                ),
              ),
            ),
          ),

          // ── Main content ──────────────────────────────────────────────────
          SafeArea(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildHeader(),

                Expanded(
                  child: _loading
                      ? const Center(
                          child: CircularProgressIndicator(
                            color: AppTheme.primaryBlue,
                          ),
                        )
                      : _history.isEmpty
                          ? _EmptyState(onScan: _openScanner)
                          : _HistoryList(
                              history: _history,
                              onClear: _clearHistory,
                            ),
                ),
              ],
            ),
          ),

          // ── Floating "Start Scan" button ──────────────────────────────────
          if (!_loading)
            Positioned(
              bottom: 28,
              left: 24,
              right: 24,
              child: ScaleTransition(
                scale: _fabAnim,
                child: _ScanButton(onTap: _openScanner),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildHeader() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
      child: Row(
        children: [
          // App logo
          Container(
            width: 40,
            height: 40,
            decoration: const BoxDecoration(
              shape: BoxShape.circle,
              gradient: LinearGradient(
                colors: [AppTheme.primaryBlue, AppTheme.accent],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
            ),
            child: const Icon(Icons.medication_rounded,
                color: Colors.white, size: 22),
          ),
          const SizedBox(width: 12),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('MedScan', style: AppTheme.headlineMedium.copyWith(fontSize: 20)),
              Text(
                'Scan History',
                style: AppTheme.bodyMedium.copyWith(fontSize: 12),
              ),
            ],
          ),
          const Spacer(),
          if (_history.isNotEmpty)
            IconButton(
              icon: const Icon(Icons.delete_sweep_outlined,
                  color: AppTheme.textSecondary, size: 22),
              tooltip: 'Clear all history',
              onPressed: _clearHistory,
            ),
          IconButton(
            icon: const Icon(Icons.volume_up_outlined,
                color: AppTheme.textSecondary, size: 22),
            tooltip: 'Read history aloud',
            onPressed: _history.isEmpty
                ? null
                : () {
                    final count = _history.length;
                    final firstName = _history.first['matchedMedicationName']
                        as String? ?? 'Unknown';
                    TtsService.instance.speak(
                      'You have $count scan${count == 1 ? '' : 's'} in your history. '
                      'Most recent: $firstName.',
                    );
                  },
          ),
          // ── Export History button ──────────────────────────────────────────
          IconButton(
            icon: const Icon(Icons.ios_share_rounded,
                color: AppTheme.textSecondary, size: 22),
            tooltip: 'Export History',
            onPressed: _exportHistory,
          ),
          // ── Reminders button ──────────────────────────────────────────────
          IconButton(
            icon: const Icon(Icons.alarm_rounded,
                color: AppTheme.textSecondary, size: 22),
            tooltip: 'Medication Reminders',
            onPressed: () {
              HapticFeedback.selectionClick();
              Navigator.push(
                context,
                PageRouteBuilder(
                  pageBuilder: (_, anim, _) => const RemindersScreen(),
                  transitionsBuilder: (_, anim, _, child) => SlideTransition(
                    position: Tween<Offset>(
                      begin: const Offset(0, 1),
                      end: Offset.zero,
                    ).animate(CurvedAnimation(
                        parent: anim, curve: Curves.easeOutCubic)),
                    child: child,
                  ),
                  transitionDuration: const Duration(milliseconds: 380),
                ),
              );
            },
          ),
          IconButton(
            icon: const Icon(Icons.settings_rounded,
                color: AppTheme.textSecondary, size: 22),
            tooltip: 'Settings',
            onPressed: () {
              HapticFeedback.selectionClick();
              Navigator.push(
                context,
                PageRouteBuilder(
                  pageBuilder: (_, anim, _) => const SettingsScreen(),
                  transitionsBuilder: (_, anim, _, child) => SlideTransition(
                    position: Tween<Offset>(
                      begin: const Offset(0, 1),
                      end: Offset.zero,
                    ).animate(CurvedAnimation(
                        parent: anim, curve: Curves.easeOutCubic)),
                    child: child,
                  ),
                  transitionDuration: const Duration(milliseconds: 380),
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}


// ── Scan button ───────────────────────────────────────────────────────────────

class _ScanButton extends StatefulWidget {
  final VoidCallback onTap;
  const _ScanButton({required this.onTap});

  @override
  State<_ScanButton> createState() => _ScanButtonState();
}

class _ScanButtonState extends State<_ScanButton> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTapDown: (_) => setState(() => _pressed = true),
      onTapUp: (_) {
        setState(() => _pressed = false);
        widget.onTap();
      },
      onTapCancel: () => setState(() => _pressed = false),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 120),
        height: 64,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(20),
          gradient: LinearGradient(
            colors: _pressed
                ? [AppTheme.primaryBlueDark, AppTheme.accent]
                : [AppTheme.primaryBlue, AppTheme.accent],
            begin: Alignment.centerLeft,
            end: Alignment.centerRight,
          ),
          boxShadow: [
            BoxShadow(
              color: AppTheme.primaryBlue.withValues(alpha: _pressed ? 0.2 : 0.45),
              blurRadius: _pressed ? 8 : 24,
              spreadRadius: _pressed ? 0 : 2,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.qr_code_scanner_rounded,
                color: Colors.white, size: 26),
            const SizedBox(width: 12),
            Text(
              'Start Scanning',
              style: AppTheme.labelLarge.copyWith(
                fontSize: 18,
                color: Colors.white,
                letterSpacing: 0.3,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ── Empty state ───────────────────────────────────────────────────────────────

class _EmptyState extends StatelessWidget {
  final VoidCallback onScan;
  const _EmptyState({required this.onScan});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 40),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 80,
              height: 80,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: AppTheme.darkCard,
                border: Border.all(color: AppTheme.darkBorder, width: 1.5),
              ),
              child: const Icon(Icons.history_rounded,
                  color: AppTheme.textDisabled, size: 38),
            ),
            const SizedBox(height: 20),
            Text(
              'No Scans Yet',
              style: AppTheme.headlineMedium.copyWith(fontSize: 18),
            ),
            const SizedBox(height: 8),
            Text(
              'Point your camera at a medication label and MedScan will identify it instantly.',
              style: AppTheme.bodyMedium,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 100),
            // Space for the FAB
          ],
        ),
      ),
    );
  }
}

// ── History list ──────────────────────────────────────────────────────────────

class _HistoryList extends StatelessWidget {
  final List<Map> history;
  final VoidCallback onClear;

  const _HistoryList({required this.history, required this.onClear});

  @override
  Widget build(BuildContext context) {
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 100),
      itemCount: history.length,
      itemBuilder: (_, index) {
        final record = history[index];
        return _HistoryCard(record: record, index: index);
      },
    );
  }
}

// ── History card ──────────────────────────────────────────────────────────────

class _HistoryCard extends StatefulWidget {
  final Map record;
  final int index;
  const _HistoryCard({required this.record, required this.index});

  @override
  State<_HistoryCard> createState() => _HistoryCardState();
}

class _HistoryCardState extends State<_HistoryCard>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  late final Animation<double> _fadeAnim;
  late final Animation<Offset> _slideAnim;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 400),
    );
    _fadeAnim = CurvedAnimation(parent: _ctrl, curve: Curves.easeOut);
    _slideAnim = Tween<Offset>(
      begin: const Offset(0, 0.15),
      end: Offset.zero,
    ).animate(CurvedAnimation(parent: _ctrl, curve: Curves.easeOutCubic));

    // Stagger each card entrance by index.
    Future.delayed(Duration(milliseconds: 60 * widget.index), () {
      if (mounted) _ctrl.forward();
    });
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final record = widget.record;
    final name = record['matchedMedicationName'] as String? ?? 'Unknown';
    final rawText = record['rawText'] as String? ?? '';
    final scannedAt =
        DateTime.tryParse(record['scannedAt'] as String? ?? '') ??
            DateTime.now();
    final wasSuccessful = record['wasSuccessful'] as bool? ?? false;

    final timeAgo = _formatTimeAgo(scannedAt);

    return FadeTransition(
      opacity: _fadeAnim,
      child: SlideTransition(
        position: _slideAnim,
        child: Container(
          margin: const EdgeInsets.only(bottom: 12),
          decoration: BoxDecoration(
            color: AppTheme.darkCard,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: wasSuccessful
                  ? AppTheme.accent.withValues(alpha: 0.25)
                  : AppTheme.darkBorder,
              width: 1,
            ),
          ),
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap: () {
                HapticFeedback.selectionClick();
                TtsService.instance.speak('$name. Scanned $timeAgo.');
              },
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Row(
                  children: [
                    // ── Status icon ────────────────────────────────────────
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: wasSuccessful
                            ? AppTheme.accent.withValues(alpha: 0.12)
                            : AppTheme.darkSurface,
                        border: Border.all(
                          color: wasSuccessful
                              ? AppTheme.accent.withValues(alpha: 0.4)
                              : AppTheme.darkBorder,
                        ),
                      ),
                      child: Icon(
                        wasSuccessful
                            ? Icons.medication_rounded
                            : Icons.search_off_rounded,
                        color: wasSuccessful
                            ? AppTheme.accent
                            : AppTheme.textDisabled,
                        size: 22,
                      ),
                    ),
                    const SizedBox(width: 14),

                    // ── Text info ──────────────────────────────────────────
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            name,
                            style: AppTheme.labelLarge.copyWith(fontSize: 15),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          const SizedBox(height: 3),
                          Text(
                            rawText.isEmpty
                                ? 'No OCR text captured'
                                : rawText.length > 60
                                    ? '${rawText.substring(0, 60)}…'
                                    : rawText,
                            style: AppTheme.bodyMedium.copyWith(fontSize: 12),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),

                    // ── Timestamp ──────────────────────────────────────────
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Icon(
                          Icons.volume_up_outlined,
                          color: AppTheme.textDisabled,
                          size: 16,
                        ),
                        const SizedBox(height: 4),
                        Text(
                          timeAgo,
                          style: AppTheme.bodyMedium.copyWith(fontSize: 11),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  String _formatTimeAgo(DateTime dt) {
    final diff = DateTime.now().difference(dt);
    if (diff.inSeconds < 60) return 'Just now';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
    if (diff.inHours < 24) return '${diff.inHours}h ago';
    if (diff.inDays < 7) return '${diff.inDays}d ago';
    return '${dt.day}/${dt.month}/${dt.year}';
  }
}
