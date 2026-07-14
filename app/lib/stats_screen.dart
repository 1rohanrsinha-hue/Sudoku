import 'package:flutter/material.dart';
import 'package:engine/engine.dart';
import 'app_background.dart';
import 'stats_repository.dart';
import 'user_scope.dart';

class StatisticsScreen extends StatefulWidget {
  const StatisticsScreen({super.key});

  @override
  State<StatisticsScreen> createState() => _StatisticsScreenState();
}

class _StatisticsScreenState extends State<StatisticsScreen> {
  late final Future<Map<(int, Difficulty), StatsRecord>> _statsFuture;

  @override
  void initState() {
    super.initState();
    _statsFuture = StatsRepository(currentUserScope()).getStatsForAll();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        // See rules_screen.dart — an AppBar with no explicit style derives one
        // from its transparent background and gets it backwards. This region
        // paints above AppBackground's, so it is the one that decides.
        systemOverlayStyle: appOverlayStyle(
          darkBackground: darkBackgroundFor(context, appWallpaperNotifier.value),
        ),
        elevation: 0,
        scrolledUnderElevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 20),
          color: cs.onSurface,
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: Text(
          'Statistics',
          style: TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.w700,
            color: cs.onSurface,
          ),
        ),
        centerTitle: true,
      ),
      body: AppBackground(
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.only(top: kToolbarHeight),
            child: FutureBuilder<Map<(int, Difficulty), StatsRecord>>(
              future: _statsFuture,
              builder: (context, snapshot) {
                if (!snapshot.hasData) {
                  return const Center(child: CircularProgressIndicator());
                }
                final stats = snapshot.data!;
                final scroll = SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 8,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _GridSection(
                        label: '9×9',
                        difficulties: const [
                          Difficulty.beginner,
                          Difficulty.easy,
                          Difficulty.medium,
                          Difficulty.hard,
                          Difficulty.expert,
                        ],
                        gridSize: 9,
                        stats: stats,
                      ),
                      const SizedBox(height: 28),
                      _GridSection(
                        label: '6×6',
                        difficulties: const [
                          Difficulty.beginner,
                          Difficulty.easy,
                          Difficulty.medium,
                          Difficulty.hard,
                        ],
                        gridSize: 6,
                        stats: stats,
                      ),
                    ],
                  ),
                );
                return scroll;
              },
            ),
          ),
        ),
      ),
    );
  }
}

class _GridSection extends StatelessWidget {
  const _GridSection({
    required this.label,
    required this.difficulties,
    required this.gridSize,
    required this.stats,
  });

  final String label;
  final List<Difficulty> difficulties;
  final int gridSize;
  final Map<(int, Difficulty), StatsRecord> stats;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w700,
            color: cs.onSurfaceVariant,
            letterSpacing: 1,
          ),
        ),
        const SizedBox(height: 10),
        Container(
          decoration: BoxDecoration(
            border: Border.all(color: cs.outline, width: 1),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(
            children: [
              _TableHeader(),
              for (var i = 0; i < difficulties.length; i++) ...[
                if (i > 0) Divider(height: 1, color: cs.surfaceContainerHigh),
                _TableRow(
                  difficulty: difficulties[i],
                  record:
                      stats[(gridSize, difficulties[i])] ??
                      const StatsRecord(gamesStarted: 0, gamesCompleted: 0),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _TableHeader extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: BoxDecoration(
        color: cs.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(11)),
      ),
      child: Row(
        children: [
          Expanded(
            flex: 3,
            child: Text(
              'Difficulty',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: cs.onSurfaceVariant,
              ),
            ),
          ),
          const _HeaderCell('Played'),
          const _HeaderCell('Success'),
          const _HeaderCell('Best Time'),
        ],
      ),
    );
  }
}

class _HeaderCell extends StatelessWidget {
  const _HeaderCell(this.label);
  final String label;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Expanded(
      flex: 2,
      child: Text(
        label,
        textAlign: TextAlign.center,
        style: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w700,
          color: cs.onSurfaceVariant,
        ),
      ),
    );
  }
}

class _TableRow extends StatelessWidget {
  const _TableRow({required this.difficulty, required this.record});

  final Difficulty difficulty;
  final StatsRecord record;

  String get _difficultyLabel {
    final n = difficulty.name;
    return n[0].toUpperCase() + n.substring(1);
  }

  String get _successLabel {
    final pct = record.successPercent;
    if (pct == null) return '—';
    return '${pct.round()}%';
  }

  String get _bestTimeLabel {
    final secs = record.bestTimeSecs;
    if (secs == null) return '—';
    final m = secs ~/ 60;
    final s = secs % 60;
    return '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final hasActivity = record.gamesStarted > 0;
    final textColor = hasActivity ? cs.onSurface : cs.outline;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
      child: Row(
        children: [
          Expanded(
            flex: 3,
            child: Text(
              _difficultyLabel,
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: textColor,
              ),
            ),
          ),
          Expanded(
            flex: 2,
            child: Text(
              hasActivity ? '${record.gamesStarted}' : '—',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 15, color: textColor),
            ),
          ),
          Expanded(
            flex: 2,
            child: Text(
              _successLabel,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 15, color: textColor),
            ),
          ),
          Expanded(
            flex: 2,
            child: Text(
              _bestTimeLabel,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 15,
                color: record.bestTimeSecs != null ? cs.primary : textColor,
                fontWeight: record.bestTimeSecs != null
                    ? FontWeight.w600
                    : FontWeight.w400,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
