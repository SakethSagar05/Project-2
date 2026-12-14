// Loads a planner scenario from the JSON format in test/planner_scenarios/.
import 'planner.dart';

int _minutes(String hhmm) {
  final p = hhmm.split(':');
  return int.parse(p[0]) * 60 + int.parse(p[1]);
}

class Scenario {
  final String name;
  final String description;
  final PlannerInput input;
  const Scenario(this.name, this.description, this.input);

  factory Scenario.fromJson(Map<String, dynamic> j) {
    final tasks = (j['tasks'] as List).map((t) {
      final m = t as Map<String, dynamic>;
      return PlanTask(
        id: m['id'] as String,
        title: m['title'] as String,
        course: m['course'] as String,
        deadline: DateTime.parse(m['deadline'] as String),
        estHours: (m['estHours'] as num?)?.toDouble(),
        priority: (m['priority'] as num?)?.toInt() ?? 2,
      );
    }).toList();
    final availability = (j['availability'] as List).map((b) {
      final m = b as Map<String, dynamic>;
      return WeeklyBlock((m['weekday'] as num).toInt(), _minutes(m['start'] as String),
          _minutes(m['end'] as String));
    }).toList();
    final busy = ((j['busy'] as List?) ?? const []).map((b) {
      final m = b as Map<String, dynamic>;
      return TimeRange(DateTime.parse(m['start'] as String),
          DateTime.parse(m['end'] as String),
          label: (m['label'] as String?) ?? '');
    }).toList();
    return Scenario(
      j['name'] as String,
      (j['description'] as String?) ?? '',
      PlannerInput(
        now: DateTime.parse(j['now'] as String),
        tasks: tasks,
        availability: availability,
        busy: busy,
        horizonDays: (j['horizonDays'] as num?)?.toInt() ?? 7,
        maxHoursPerDay: (j['maxHoursPerDay'] as num?)?.toDouble() ?? 6,
      ),
    );
  }
}
