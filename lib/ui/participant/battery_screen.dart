import 'package:flutter/material.dart';
import '../../app/app_controller.dart';
import '../../study/study_models.dart';
import '../../study/task_schedule.dart';
import 'cbi_s_screen.dart';
import 'ema_screen.dart';
import 'flanker_screen.dart';
import 'pvt_screen.dart';

final class BatteryScreen extends StatefulWidget {
  const BatteryScreen({
    required this.controller,
    required this.period,
    super.key,
  });
  final AppController controller;
  final EmaPeriod period;
  @override
  State<BatteryScreen> createState() => _BatteryScreenState();
}

final class _BatteryScreenState extends State<BatteryScreen> {
  @override
  Widget build(BuildContext context) {
    final plan = widget.controller.currentBatteryPlan(widget.period);
    final progress = widget.controller.currentBatteryProgress(widget.period);
    return Scaffold(
      appBar: AppBar(
        title: Text(
          '${widget.period == EmaPeriod.morning ? 'Morning' : 'Evening'} tasks',
        ),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: <Widget>[
            Text(
              'Complete in order',
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            const SizedBox(height: 8),
            const Text('Your progress is saved securely after each task.'),
            const SizedBox(height: 20),
            for (var index = 0; index < progress.tasks.length; index++)
              ListTile(
                leading: CircleAvatar(
                  child:
                      progress.tasks[index].state == BatteryTaskState.completed
                      ? const Icon(Icons.check)
                      : Text('${index + 1}'),
                ),
                title: Text(_label(progress.tasks[index].kind)),
                subtitle: Text(_state(progress.tasks[index].state)),
              ),
            const SizedBox(height: 24),
            FilledButton(
              onPressed: progress.nextTask == null
                  ? null
                  : () => _open(progress.nextTask!, plan),
              child: Text(
                progress.tasks.any(
                      (task) => task.state != BatteryTaskState.pending,
                    )
                    ? 'Continue'
                    : 'Start',
              ),
            ),
            if (progress.isComplete)
              const Center(child: Text('All tasks completed')),
          ],
        ),
      ),
    );
  }

  Future<void> _open(TaskKind kind, BatteryPlan plan) async {
    final page = switch (kind) {
      TaskKind.ema => EmaScreen(
        controller: widget.controller,
        period: plan.period,
      ),
      TaskKind.pvt => PvtScreen(
        controller: widget.controller,
        period: plan.period,
      ),
      TaskKind.flanker => FlankerScreen(
        controller: widget.controller,
        seed: _seed(plan),
      ),
      TaskKind.cbiS => CbiSScreen(controller: widget.controller),
    };
    await Navigator.of(
      context,
    ).push<void>(MaterialPageRoute<void>(builder: (_) => page));
    if (mounted) setState(() {});
  }

  int _seed(BatteryPlan plan) =>
      '${widget.controller.enrollment!.deploymentId}:${plan.id}'.codeUnits.fold(
        17,
        (value, unit) => (value * 31 + unit) & 0x7fffffff,
      );
  String _label(TaskKind kind) => switch (kind) {
    TaskKind.ema => 'EMA check-in',
    TaskKind.pvt => 'Reaction-time task (PVT)',
    TaskKind.flanker => 'Arrow matching (Flanker)',
    TaskKind.cbiS => 'Student well-being (CBI-S)',
  };
  String _state(BatteryTaskState state) => switch (state) {
    BatteryTaskState.pending => 'Upcoming',
    BatteryTaskState.interrupted => 'Restart from practice',
    BatteryTaskState.completed => 'Completed',
  };
}
