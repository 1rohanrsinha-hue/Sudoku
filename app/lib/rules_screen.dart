import 'package:flutter/material.dart';
import 'app_background.dart';

// Static reference content. No state, no persistence, no network — it reads
// nothing from the game and writes nothing back.
//
// The copy here is USER-FACING and was reviewed line by line. Two claims in it
// are load-bearing and were checked against the code, not assumed. Do not
// "tidy" them without re-reading the source:
//
//   1. Red = a duplicate against a peer (same row / column / box), per
//      Board.isValidPlacement. It is NOT a check against the solution. The
//      mistake COUNTER is the solution check (_onDigit). The two genuinely
//      diverge, so the copy must never equate them. See CLAUDE.md.
//   2. A force-quit from the app switcher can lose the elapsed time since the
//      last move (iOS may not fire the lifecycle callback). The board itself is
//      safe — _saveGame runs on every mutation. The copy says exactly that,
//      because promising more would be a promise the code does not keep.
class RulesScreen extends StatelessWidget {
  const RulesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final wallpaperActive = appWallpaperNotifier.value != AppWallpaper.none;
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        // REQUIRED, not cosmetic. Scaffold paints the app bar above the body,
        // so this AnnotatedRegion beats AppBackground's — and without an
        // explicit style, AppBar derives one from its TRANSPARENT background,
        // which estimates as dark and asks for light glyphs on a white screen.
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
          'How to play',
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
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
              child: _Sections(wallpaperActive: wallpaperActive),
            ),
          ),
        ),
      ),
    );
  }
}

class _Sections extends StatelessWidget {
  const _Sections({required this.wallpaperActive});

  final bool wallpaperActive;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    const content = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _Heading('The goal'),
        _Body(
          'Fill every empty cell so that each row, each column, and each box '
          'contains every digit exactly once, with no repeats.',
        ),
        _Body(
          'A 9×9 grid uses the digits 1–9 and nine 3×3 boxes. A 6×6 grid uses '
          '1–6 and six 2×3 boxes.',
        ),
        _Body(
          "The digits printed in bold when the puzzle starts are givens. They "
          "can't be changed. Every puzzle has exactly one solution, and you "
          'never need to guess to find it.',
        ),
        _Gap(),
        _Heading('Playing a game'),
        _Body(
          'Entering digits — Tap a cell to select it, then tap a number. Tap a '
          'different number to replace it; tapping the number already in the '
          'cell does nothing. A digit greys out on the number pad once you have '
          'placed it as many times as it can appear — nine 7s on a 9×9 board. '
          'It stays tappable; the grey is just a reminder that you are out of '
          'them.',
        ),
        _Body(
          'Notes — Turn on Notes to pencil in candidates. A cell can hold as '
          "many notes as you like. Entering a real digit clears that cell's "
          'notes automatically.',
        ),
        _Body(
          'Erase — Clears the selected cell. In Notes mode it clears that '
          "cell's notes instead.",
        ),
        _Body(
          'Undo / Redo — Unlimited, all the way back to the start of the game.',
        ),
        _Body(
          'Pause — Hides the board and stops the clock. Your game is saved as '
          'you play and resumes where you left off, even if you close the app. '
          'One caveat: if you force-quit from the app switcher, the board is '
          'still saved, but the clock may lose the seconds since your last '
          'move.',
        ),
        _Gap(),
        _Heading('Red digits'),
        _Body(
          'A digit turns red when it repeats another digit in the same row, '
          'column, or box.',
        ),
        _Body(
          'Red means those two digits contradict each other — it does not mean '
          'the app is checking your answer against the solution. A digit can be '
          'wrong without turning red, and a correct digit can turn red because '
          'it clashes with a wrong one you entered earlier.',
        ),
        _Body(
          'You can switch this off with Error highlighting in Settings. Givens '
          'are never marked red.',
        ),
        _Gap(),
        _Heading('Mistakes'),
        _Body(
          "Every digit you place that doesn't match the solution counts as a "
          'mistake. Run out of mistakes and the game ends.',
        ),
        _Body(
          'You start with 3, adjustable from 3 to 6 in Settings before a game '
          'begins.',
        ),
        _Gap(),
        _Heading('Hints'),
        _Body(
          'A hint fills in the correct digit for one cell — the cell you have '
          "selected, or the first empty one if you haven't picked any.",
        ),
        _Body(
          'You get 3 per game by default, adjustable from 3 to 6 in Settings. '
          'Hints count against your budget, not against your time: a solve '
          'still sets a best time even if you used them.',
        ),
        _Gap(),
        _Heading('Your stats'),
        _Body(
          'Best times and success rates are tracked separately for each '
          'difficulty and each grid size, so a 6×6 Hard time is never compared '
          'against a 9×9 Hard one.',
        ),
        _Body(
          'A game counts as started the moment you enter your first digit — '
          "opening a puzzle and backing out doesn't count against you. A game "
          'counts as a success when you complete it correctly.',
        ),
        _Gap(),
        _Heading('Making it yours'),
        _Body(
          'Wallpaper — Settings offers photo backgrounds, or a plain light or '
          'dark theme.',
        ),
        _Body(
          'Also in Settings: hide the timer, turn off same-number highlighting, '
          'and mute sound and vibration.',
        ),
      ],
    );
    // Long-form prose over a photo is the worst case for legibility in this app
    // — worse than the Statistics table, which is short strings on a grid. The
    // body copy gets an opaque panel in wallpaper mode for the same reason the
    // dialogs do; light and dark already sit on a legible surface.
    if (!wallpaperActive) return content;
    return FrostedPanel(
      tint: cs.surface,
      borderRadius: 16,
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
      child: content,
    );
  }
}

class _Heading extends StatelessWidget {
  const _Heading(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(top: 4, bottom: 10),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 18,
          fontWeight: FontWeight.w700,
          color: cs.onSurface,
        ),
      ),
    );
  }
}

class _Body extends StatelessWidget {
  const _Body(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 15,
          height: 1.45,
          color: cs.onSurfaceVariant,
        ),
      ),
    );
  }
}

class _Gap extends StatelessWidget {
  const _Gap();

  @override
  Widget build(BuildContext context) => const SizedBox(height: 16);
}
