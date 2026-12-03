import 'package:flutter/material.dart';

import '../core/owner_l10n.dart';
import '../core/owner_state.dart';
import '../core/owner_theme.dart';

class OwnerPosItemPrintTime extends StatelessWidget {
  const OwnerPosItemPrintTime(this.timestamp, {super.key});

  final Object? timestamp;
  static final _posTimestamp = RegExp(
    r'^([1-9]\d{3})-(\d{2})-(\d{2})T(\d{2}:\d{2})',
  );

  @override
  Widget build(BuildContext context) {
    final raw = timestamp is String ? timestamp as String : '';
    final posTime = _posTimestamp.firstMatch(raw);
    // Keep the register's displayed date and time when the phone is elsewhere.
    final display = posTime == null || DateTime.tryParse(raw) == null
        ? '—'
        : '${posTime[3]}.${posTime[2]}.${posTime[1]} ${posTime[4]}';
    final language = OwnerScope.of(context).language;
    return Text(
      '${OwnerL10n.tr(language, 'Пробито')} · $display',
      style: TextStyle(color: OwnerPalette.muted(context), fontSize: 12),
    );
  }
}
