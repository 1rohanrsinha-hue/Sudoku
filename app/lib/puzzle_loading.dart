import 'dart:async';
import 'dart:math';

import 'package:engine/engine.dart';
import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/material.dart';

import 'app_background.dart';

// --- background isolate ------------------------------------------------------

class _GenerationRequest {
  const _GenerationRequest(this.config, this.target, this.seed);
  final GridConfig config;
  final Difficulty target;
  final int seed;
}

// Top-level function required by compute(): a tear-off reference to a
// top-level/static function is sendable across the isolate boundary (unlike
// a closure capturing state). PuzzleService and Random are constructed fresh
// here, inside the isolate — never shared with the calling isolate.
DifficultyResult _generatePuzzleIsolate(_GenerationRequest request) {
  return PuzzleService().generateForDifficulty(
    request.config,
    request.target,
    rng: Random(request.seed),
  );
}

/// Runs [PuzzleService.generateForDifficulty] on a background isolate via
/// [compute], so the structural wall-time tail on Medium/Expert (proven not
/// sweep-fixable — see engine/lib/src/puzzle_service.dart) never blocks the
/// UI thread.
Future<DifficultyResult> generatePuzzleInBackground(
  GridConfig config,
  Difficulty target,
  int seed,
) => compute(_generatePuzzleIsolate, _GenerationRequest(config, target, seed));

// --- loading screen -----------------------------------------------------------

/// Shown only when generation exceeds the delayed-appearance threshold in the
/// caller's race (see SelectionScreen._onPlay) — never on the fast path, so
/// there's no spinner flicker on the common (Easy/Hard-typical) case.
class GameLoadingScreen extends StatefulWidget {
  const GameLoadingScreen({
    super.key,
    required this.initialFuture,
    required this.config,
    required this.targetDifficulty,
    required this.onResult,
  });

  /// The already-in-flight generation Future from the caller's race — reused
  /// here rather than started fresh, so no work is wasted.
  final Future<DifficultyResult> initialFuture;
  final GridConfig config;
  final Difficulty targetDifficulty;

  /// Invoked once generation succeeds, with this widget's own BuildContext
  /// (so the caller can pushReplacement against the right Navigator) and the
  /// result. The caller owns navigation — this widget does not construct or
  /// push GameScreen itself — so every fresh-game path into GameScreen (pool
  /// hit, fast generation, slow generation via this loading screen) funnels
  /// through one shared navigation tail in the caller (see
  /// SelectionScreen._navigateToGame).
  ///
  /// ⚠️ That tail is NOT the interstitial seam — this doc used to say it was.
  /// Note where this callback runs: INSIDE this widget, with the spinner still
  /// on screen. A fullscreen ad there would stack on the loading screen. The
  /// interstitial hooks the completion/abandon breakpoint instead; the full
  /// reasoning is at _navigateToGame.
  final void Function(BuildContext context, DifficultyResult result) onResult;

  @override
  State<GameLoadingScreen> createState() => _GameLoadingScreenState();
}

class _GameLoadingScreenState extends State<GameLoadingScreen> {
  late Future<DifficultyResult> _future;
  bool _failed = false;

  // Reused across retries — mirrors the app's existing "one Random field per
  // class, never a fresh Random() per call" convention (see PuzzleService's
  // generation-RNG fix and SelectionScreen._seedRng).
  final Random _retryRng = Random();

  @override
  void initState() {
    super.initState();
    _future = widget.initialFuture;
    _awaitResult();
  }

  Future<void> _awaitResult() async {
    try {
      // A Future's cached result (value or error) is delivered to every
      // listener, however many times it's awaited — re-awaiting
      // widget.initialFuture here after it may have already been raced
      // against a timer in the caller is well-defined, not a re-use bug.
      final result = await _future;
      if (!mounted) return;
      widget.onResult(context, result);
    } catch (_) {
      if (!mounted) return;
      setState(() => _failed = true);
    }
  }

  void _retry() {
    setState(() {
      _failed = false;
      _future = generatePuzzleInBackground(
        widget.config,
        widget.targetDifficulty,
        _retryRng.nextInt(0xFFFFFF),
      );
    });
    _awaitResult();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      body: AppBackground(
        child: SafeArea(
          child: Center(
            child: _failed
                ? _RetryPanel(onRetry: _retry)
                : Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const CircularProgressIndicator(),
                      const SizedBox(height: 16),
                      Text(
                        'Generating puzzle…',
                        style: TextStyle(fontSize: 16, color: cs.onSurface),
                      ),
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}

class _RetryPanel extends StatelessWidget {
  const _RetryPanel({required this.onRetry});
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.error_outline_rounded, size: 40, color: cs.error),
        const SizedBox(height: 12),
        Text(
          "Couldn't generate puzzle",
          style: TextStyle(fontSize: 16, color: cs.onSurface),
        ),
        const SizedBox(height: 16),
        FilledButton(onPressed: onRetry, child: const Text('Retry')),
      ],
    );
  }
}
