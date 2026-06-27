import 'package:flutter/material.dart';
import 'package:engine/engine.dart';
import 'stats_repository.dart';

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
    _statsFuture = StatsRepository().getStatsForAll();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new_rounded,
              color: Color(0xFF1A1A2E), size: 20),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: const Text(
          'Statistics',
          style: TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.w700,
            color: Color(0xFF1A1A2E),
          ),
        ),
        centerTitle: true,
      ),
      body: FutureBuilder<Map<(int, Difficulty), StatsRecord>>(
        future: _statsFuture,
        builder: (context, snapshot) {
          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final stats = snapshot.data!;
          return SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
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
        },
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
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w700,
            color: Color(0xFF555E70),
            letterSpacing: 1,
          ),
        ),
        const SizedBox(height: 10),
        Container(
          decoration: BoxDecoration(
            border: Border.all(color: const Color(0xFFD8E2F3), width: 1),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(
            children: [
              _TableHeader(),
              for (var i = 0; i < difficulties.length; i++) ...[
                if (i > 0)
                  const Divider(height: 1, color: Color(0xFFEDF1FB)),
                _TableRow(
                  difficulty: difficulties[i],
                  record: stats[(gridSize, difficulties[i])] ??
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
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: const BoxDecoration(
        color: Color(0xFFF0F4FF),
        borderRadius: BorderRadius.vertical(top: Radius.circular(11)),
      ),
      child: const Row(
        children: [
          Expanded(
            flex: 3,
            child: Text(
              'Difficulty',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: Color(0xFF555E70),
              ),
            ),
          ),
          _HeaderCell('Played'),
          _HeaderCell('Success'),
          _HeaderCell('Best Time'),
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
    return Expanded(
      flex: 2,
      child: Text(
        label,
        textAlign: TextAlign.center,
        style: const TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w700,
          color: Color(0xFF555E70),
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
    final hasActivity = record.gamesStarted > 0;
    final textColor = hasActivity ? const Color(0xFF1A1A2E) : const Color(0xFFBBC4D4);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
      child: Row(
        children: [
          Expanded(
            flex: 3,
            child: Text(
              _difficultyLabel,
              style: TextStyle(
                fontSize: 14,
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
              style: TextStyle(fontSize: 14, color: textColor),
            ),
          ),
          Expanded(
            flex: 2,
            child: Text(
              _successLabel,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 14, color: textColor),
            ),
          ),
          Expanded(
            flex: 2,
            child: Text(
              _bestTimeLabel,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 14,
                color: record.bestTimeSecs != null
                    ? const Color(0xFF1A6FC4)
                    : textColor,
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
