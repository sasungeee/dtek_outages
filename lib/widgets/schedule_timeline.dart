import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../models/schedule.dart';

class ScheduleTimeline extends StatelessWidget {
  final DaySchedule day;

  const ScheduleTimeline({super.key, required this.day});

  static const Color _lightColor = Color(0xFF27884A);
  static const Color _outageColor = Color(0xFFCB3434);
  static const Color _possibleColor = Color(0xFFC18A22);
  static const Color _unknownColor = Color(0xFF68717D);

  Color _statusColor(SlotStatus status) {
    switch (status) {
      case SlotStatus.yes:
        return _lightColor;
      case SlotStatus.no:
        return _outageColor;
      case SlotStatus.maybe:
      case SlotStatus.mfirst:
      case SlotStatus.msecond:
        return _possibleColor;
      case SlotStatus.first:
      case SlotStatus.second:
        return _outageColor;
      case SlotStatus.unknown:
        // Unknown must never look like a real outage or disappear into
        // the dark app background.
        return _unknownColor;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dateLabel = DateFormat('dd.MM.yyyy (EEEE)', 'uk').format(day.date);
    final title = day.isToday
        ? 'Сьогодні · $dateLabel'
        : day.isTomorrow
            ? 'Завтра · $dateLabel'
            : dateLabel;

    return Card(
      elevation: 0,
      color: theme.colorScheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  day.isToday ? Icons.today : Icons.event,
                  size: 20,
                  color: theme.colorScheme.primary,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    title,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
            if (day.updatedAt != null) ...[
              const SizedBox(height: 4),
              Text(
                'Оновлено: ${day.updatedAt}',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
            const SizedBox(height: 12),
            if (!day.isAvailable)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: theme.colorScheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  day.emptyMessage ?? 'Графік відсутній',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              )
            else
              _buildGrid(context),
            if (day.isAvailable) ...[
              const SizedBox(height: 12),
              _buildLegend(context),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildGrid(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 4,
        mainAxisSpacing: 6,
        crossAxisSpacing: 6,
        childAspectRatio: 1.6,
      ),
      itemCount: day.slots.length,
      itemBuilder: (context, i) {
        final slot = day.slots[i];
        return Tooltip(
          // The enum name is intentionally included for troubleshooting:
          // first/second must be rendered as two different half-hour colors.
          message: '${slot.start}–${slot.end}\n${slot.status.label}'
              '\nСтатус API: ${slot.status.name}',
          child: ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: Stack(
              fit: StackFit.expand,
              children: [
                CustomPaint(
                  painter: _SlotBackgroundPainter(
                    status: slot.status,
                    lightColor: _lightColor,
                    outageColor: _outageColor,
                    possibleColor: _possibleColor,
                    unknownColor: _unknownColor,
                  ),
                ),
                Center(
                  child: Text(
                    slot.label,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                      shadows: [
                        Shadow(color: Color(0x99000000), blurRadius: 3),
                      ],
                    ),
                  ),
                ),
                DecoratedBox(
                  decoration: BoxDecoration(
                    border: Border.all(
                      color: scheme.outlineVariant.withValues(alpha: 0.4),
                    ),
                    borderRadius: BorderRadius.circular(6),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildLegend(BuildContext context) {
    final items = [
      (SlotStatus.yes, 'Світло є'),
      (SlotStatus.no, 'Світла немає'),
      (SlotStatus.maybe, 'Можливе відключення'),
    ];
    final scheme = Theme.of(context).colorScheme;
    return Wrap(
      spacing: 10,
      runSpacing: 6,
      children: items.map((item) {
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 14,
              height: 14,
              decoration: BoxDecoration(
                color: _statusColor(item.$1),
                borderRadius: BorderRadius.circular(3),
                border: Border.all(color: scheme.outlineVariant),
              ),
            ),
            const SizedBox(width: 4),
            Text(item.$2, style: Theme.of(context).textTheme.labelSmall),
          ],
        );
      }).toList(),
    );
  }
}

/// Paints each hour's background directly to the canvas. This avoids any
/// layout ambiguity from nested Rows/Expanded and makes FIRST/SECOND exactly
/// a 50/50 split of the 60-minute slot.
class _SlotBackgroundPainter extends CustomPainter {
  final SlotStatus status;
  final Color lightColor;
  final Color outageColor;
  final Color possibleColor;
  final Color unknownColor;

  const _SlotBackgroundPainter({
    required this.status,
    required this.lightColor,
    required this.outageColor,
    required this.possibleColor,
    required this.unknownColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final left = Rect.fromLTWH(0, 0, size.width / 2, size.height);
    final right = Rect.fromLTWH(
      size.width / 2,
      0,
      size.width - size.width / 2,
      size.height,
    );

    Color fullColor;
    Color? firstHalf;
    Color? secondHalf;

    switch (status) {
      case SlotStatus.yes:
        fullColor = lightColor;
        break;
      case SlotStatus.no:
        fullColor = outageColor;
        break;
      case SlotStatus.maybe:
        fullColor = possibleColor;
        break;
      case SlotStatus.first:
        firstHalf = outageColor;
        secondHalf = lightColor;
        fullColor = outageColor;
        break;
      case SlotStatus.second:
        firstHalf = lightColor;
        secondHalf = outageColor;
        fullColor = outageColor;
        break;
      case SlotStatus.mfirst:
        firstHalf = possibleColor;
        secondHalf = lightColor;
        fullColor = possibleColor;
        break;
      case SlotStatus.msecond:
        firstHalf = lightColor;
        secondHalf = possibleColor;
        fullColor = possibleColor;
        break;
      case SlotStatus.unknown:
        fullColor = unknownColor;
        break;
    }

    if (firstHalf != null && secondHalf != null) {
      canvas.drawRect(left, Paint()..color = firstHalf);
      canvas.drawRect(right, Paint()..color = secondHalf);
    } else {
      canvas.drawRect(Offset.zero & size, Paint()..color = fullColor);
    }
  }

  @override
  bool shouldRepaint(covariant _SlotBackgroundPainter oldDelegate) {
    return oldDelegate.status != status ||
        oldDelegate.lightColor != lightColor ||
        oldDelegate.outageColor != outageColor ||
        oldDelegate.possibleColor != possibleColor ||
        oldDelegate.unknownColor != unknownColor;
  }
}
