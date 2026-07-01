import 'package:flutter/material.dart';
import 'settings_repository.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key, this.onResetGame});

  // Non-null only when opened from GameScreen; drives "Reset current game" row.
  final VoidCallback? onResetGame;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  SettingsData? _settings;

  @override
  void initState() {
    super.initState();
    SettingsRepository().load().then((s) {
      if (mounted) setState(() => _settings = s);
    });
  }

  Future<void> _update(SettingsData updated) async {
    await SettingsRepository().save(updated);
    if (mounted) setState(() => _settings = updated);
  }

  void _confirmReset() {
    showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('Reset this puzzle?',
            style: TextStyle(fontWeight: FontWeight.w700)),
        content: const Text('Your progress will be lost.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            style: TextButton.styleFrom(
                foregroundColor: const Color(0xFFD32F2F)),
            child: const Text('Reset'),
          ),
        ],
      ),
    ).then((confirmed) {
      if (confirmed == true && mounted) {
        Navigator.of(context).pop();
        widget.onResetGame!();
      }
    });
  }

  void _stubDialog(String title, String body) {
    showDialog<void>(
      context: context,
      builder: (_) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
        content: Text(body),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('OK'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = _settings;
    if (s == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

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
          'Settings',
          style: TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.w700,
            color: Color(0xFF1A1A2E),
          ),
        ),
        centerTitle: true,
      ),
      body: ListView(
        padding: const EdgeInsets.symmetric(vertical: 8),
        children: [
          _SectionHeader('GAMEPLAY'),
          _SwitchTile(
            label: 'Error highlighting',
            subtitle: 'Show conflicting digits in red',
            value: s.showErrors,
            onChanged: (v) => _update(s.copyWith(showErrors: v)),
          ),
          _Divider(),
          _SwitchTile(
            label: 'Timer',
            subtitle: 'Show elapsed time during play',
            value: s.timerVisible,
            onChanged: (v) => _update(s.copyWith(timerVisible: v)),
          ),
          _Divider(),
          _SwitchTile(
            label: 'Same-number highlighting',
            subtitle: 'Tint matching digits when a cell is selected',
            value: s.sameNumberHighlight,
            onChanged: (v) => _update(s.copyWith(sameNumberHighlight: v)),
          ),
          _Divider(),
          _SwitchTile(
            label: 'Sound & vibration',
            subtitle: 'Haptic feedback on digit entry and win',
            value: s.soundEnabled,
            onChanged: (v) => _update(s.copyWith(soundEnabled: v)),
          ),
          if (widget.onResetGame != null) ...[
            const SizedBox(height: 24),
            _SectionHeader('CURRENT GAME'),
            _ActionTile(
              label: 'Reset current game',
              labelColor: const Color(0xFFD32F2F),
              onTap: _confirmReset,
            ),
          ],
          const SizedBox(height: 24),
          _SectionHeader('ACCOUNT'),
          _ActionTile(
            label: 'Remove Ads',
            onTap: () => _stubDialog(
                'Remove Ads', 'In-app purchase coming in a future update.'),
          ),
          _Divider(),
          _ActionTile(
            label: 'Restore Purchases',
            onTap: () => _stubDialog(
                'Restore Purchases', 'No purchases to restore yet.'),
          ),
          const SizedBox(height: 32),
        ],
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader(this.title);
  final String title;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 6),
      child: Text(
        title,
        style: const TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w700,
          color: Color(0xFF555E70),
          letterSpacing: 1,
        ),
      ),
    );
  }
}

class _SwitchTile extends StatelessWidget {
  const _SwitchTile({
    required this.label,
    this.subtitle,
    required this.value,
    required this.onChanged,
  });

  final String label;
  final String? subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w500,
                    color: Color(0xFF1A1A2E),
                  ),
                ),
                if (subtitle != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      subtitle!,
                      style: const TextStyle(
                        fontSize: 12,
                        color: Color(0xFF555E70),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          Switch(
            value: value,
            onChanged: onChanged,
            activeThumbColor: const Color(0xFF1A6FC4),
          ),
        ],
      ),
    );
  }
}

class _ActionTile extends StatelessWidget {
  const _ActionTile({
    required this.label,
    this.labelColor,
    required this.onTap,
  });

  final String label;
  final Color? labelColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Row(
          children: [
            Expanded(
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w500,
                  color: labelColor ?? const Color(0xFF1A1A2E),
                ),
              ),
            ),
            if (labelColor == null)
              const Icon(Icons.chevron_right_rounded,
                  color: Color(0xFFBBC4D4), size: 20),
          ],
        ),
      ),
    );
  }
}

class _Divider extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return const Divider(
      height: 1,
      indent: 16,
      endIndent: 16,
      color: Color(0xFFEDF1FB),
    );
  }
}
