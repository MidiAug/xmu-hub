import 'package:flutter/material.dart';
import 'package:xmu_hub/app/chrome.dart';

class ScheduleStatusChip extends StatelessWidget {
  const ScheduleStatusChip({super.key});

  @override
  Widget build(BuildContext context) =>
      const AppStatusBadge('待完善', tone: AppStatusTone.warning);
}
