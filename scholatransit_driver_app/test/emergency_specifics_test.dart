import 'package:flutter_test/flutter_test.dart';
import 'package:go_drop/features/emergency/emergency_specifics.dart';

/// Every emergency type asks its own questions, and the rules that decide whether a report
/// can be sent. Keys must stay in sync with the backend (apps/emergency/specifics.py).
void main() {
  // The backend's EmergencyType values.
  const backendTypes = {
    'vehicle_breakdown',
    'accident',
    'weather_emergency',
    'medical_emergency',
    'security_threat',
    'route_blocked',
    'delay',
    'cancellation',
    'early_dismissal',
    'late_pickup',
    'missing_student',
    'mechanical_issue',
    'fuel_shortage',
    'driver_emergency',
    'other',
  };

  EmergencyKind kind(String type) => allEmergencyKinds.firstWhere((k) => k.type == type);

  test('every backend emergency type is offered, once', () {
    final types = allEmergencyKinds.map((k) => k.type).toList();
    expect(types.toSet(), backendTypes);
    expect(types.length, backendTypes.length);
  });

  test('every type asks its own questions, and each has a defining first question', () {
    for (final k in allEmergencyKinds) {
      expect(k.questions, isNotEmpty, reason: k.type);
      for (final q in k.questions) {
        expect(q.choices, isNotEmpty, reason: '${k.type}.${q.key}');
        expect({for (final c in q.choices) c.value}.length, q.choices.length,
            reason: 'duplicate choice values in ${k.type}.${q.key}');
      }
      expect({for (final q in k.questions) q.key}.length, k.questions.length,
          reason: 'duplicate question keys in ${k.type}');
    }
  });

  test('a report needs the defining first answer', () {
    final delay = kind('weather_emergency');
    expect(delay.isReady({}), isFalse);
    expect(delay.isReady({'bus_action': 'waiting'}), isFalse);
    expect(delay.isReady({'weather': 'fog'}), isTrue);
  });

  test('a delay cannot be sent without how long', () {
    final delay = kind('delay');
    expect(delay.isReady({'cause': 'traffic'}), isFalse);
    expect(delay.isReady({'cause': 'traffic'}, delayMinutes: 20), isTrue);
  });

  test('a missing-student report needs the student, a late pickup does not', () {
    final missing = kind('missing_student');
    expect(missing.isReady({'situation': 'not_at_stop'}), isFalse);
    expect(missing.isReady({'situation': 'not_at_stop'}, studentIds: [7]), isTrue);

    final late = kind('late_pickup');
    expect(late.isReady({'reason': 'bus_late'}), isTrue);
  });

  test('"something else" is the driver\'s own words', () {
    final other = kind('other');
    expect(other.isReady({'help': 'call_me'}), isFalse);
    expect(other.isReady({'help': 'call_me'}, note: '   '), isFalse);
    expect(other.isReady({'help': 'call_me'}, note: 'A bag was left on board'), isTrue);
  });

  test('the student picker follows the answers that make it relevant', () {
    final medical = kind('medical_emergency').studentPicker!;
    expect(medical.isVisible({'patient': 'student'}), isTrue);
    expect(medical.isVisible({'patient': 'driver'}), isFalse);

    final accident = kind('accident').studentPicker!;
    expect(accident.isVisible({'injuries': 'none'}), isFalse);
    expect(accident.isVisible({'injuries': 'minor'}), isTrue);
    expect(accident.isVisible({'injuries': 'serious'}), isTrue);

    // A required picker that is not showing does not block sending.
    expect(kind('medical_emergency').isReady({'condition': 'fainted', 'patient': 'driver'}), isTrue);
  });

  test('the sheet tells the driver who will hear of it', () {
    expect(kind('delay').audienceNote('low', pickedStudents: false),
        'Sent as LOW to the school and the parents of children on this bus.');
    expect(kind('fuel_shortage').audienceNote('medium', pickedStudents: false),
        'Sent as MEDIUM to the school only.');
    expect(kind('missing_student').audienceNote('critical', pickedStudents: true),
        'Sent as CRITICAL to the school and the parents of the student(s) you picked.');
    expect(kind('late_pickup').audienceNote('low', pickedStudents: false),
        'Sent as LOW to the school only. Pick a student to tell their parents.');
  });

  test('severity follows what the driver reports', () {
    expect(kind('medical_emergency').severityFor({'condition': 'breathing'}), 'critical');
    expect(kind('medical_emergency').severityFor({'condition': 'fainted'}), 'high');
    expect(kind('accident').severityFor({'accident_kind': 'minor', 'injuries': 'none'}), 'medium');
    expect(kind('accident').severityFor({'accident_kind': 'collision', 'students_status': 'some_hurt'}), 'critical');
    expect(kind('missing_student').severityFor({'situation': 'not_at_stop'}), 'critical');
    expect(kind('missing_student').severityFor({'situation': 'not_at_stop', 'search': 'found'}), 'high');
    expect(kind('driver_emergency').severityFor({'situation': 'unwell', 'can_continue': 'no'}), 'critical');
    expect(kind('delay').severityFor({'cause': 'traffic'}), 'low');
    expect(kind('fuel_shortage').severityFor({'fuel': 'empty'}), 'high');
    expect(kind('weather_emergency').severityFor({'weather': 'heavy_rain'}), 'medium');
    expect(kind('weather_emergency').severityFor({'weather': 'flooding'}), 'high');
  });

  test('older servers get a specific title and description that name no child', () {
    final delay = kind('delay');
    final answers = {'cause': 'traffic', 'impact': 'all_stops'};
    expect(delay.fallbackTitle(answers), 'Delay: Heavy traffic');
    expect(
      delay.fallbackDescription(answers, delayMinutes: 25),
      'Cause: Heavy traffic. Stops affected: All remaining stops. Expected delay: about 25 minutes.',
    );
  });

  test('the Emergency Center lists every type under a heading', () {
    expect(emergencyGroups, isNotEmpty);
    for (final group in emergencyGroups) {
      expect(group.title, isNotEmpty);
      expect(group.kinds, isNotEmpty);
    }
  });
}
