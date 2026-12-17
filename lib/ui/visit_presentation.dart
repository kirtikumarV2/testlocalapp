import 'package:flutter/material.dart';

import '../models/visit.dart';
import '../sync/sync_gateway.dart';

/// UI helpers mapping domain enums and timestamps into field-friendly visuals.
extension VisitOutcomePresentation on VisitOutcome {
  IconData get icon {
    return switch (this) {
      VisitOutcome.orderPlaced => Icons.shopping_bag_outlined,
      VisitOutcome.followUp => Icons.schedule_outlined,
      VisitOutcome.shopClosed => Icons.store_mall_directory_outlined,
      VisitOutcome.noInterest => Icons.block_outlined,
    };
  }

  Color color(ColorScheme scheme) {
    return switch (this) {
      VisitOutcome.orderPlaced => const Color(0xFF157F4D),
      VisitOutcome.followUp => scheme.primary,
      VisitOutcome.shopClosed => const Color(0xFFB45309),
      VisitOutcome.noInterest => scheme.outline,
    };
  }
}

extension NetworkModePresentation on NetworkMode {
  IconData get icon {
    return switch (this) {
      NetworkMode.auto => Icons.wifi_tethering,
      NetworkMode.flaky => Icons.network_check,
      NetworkMode.offline => Icons.cloud_off,
    };
  }

  String get shortLabel {
    return switch (this) {
      NetworkMode.auto => 'Live',
      NetworkMode.flaky => 'Flaky',
      NetworkMode.offline => 'Offline',
    };
  }
}

const List<String> _weekdays = [
  'Mon',
  'Tue',
  'Wed',
  'Thu',
  'Fri',
  'Sat',
  'Sun',
];

const List<String> _months = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

String formatDayHeader(DateTime date) {
  final weekday = _weekdays[date.weekday - 1];
  final month = _months[date.month - 1];
  return '$weekday, $month ${date.day}';
}

String formatTime(DateTime date) {
  final hour = date.hour.toString().padLeft(2, '0');
  final minute = date.minute.toString().padLeft(2, '0');
  return '$hour:$minute';
}

