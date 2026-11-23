import 'package:flutter/material.dart';

/// What the driver is asked when raising an emergency alert.
///
/// Every emergency type has its own tap-to-answer questions (what is wrong, who is safe,
/// what help is wanted) instead of a generic "Emergency alert triggered by driver". The
/// answers go to the backend as `details`, and the server writes a specific message for
/// each audience: the parents of the child involved, the other parents on the bus, and
/// school staff.
///
/// Keep keys and values in sync with the backend
/// (`schooltransit_backend/apps/emergency/specifics.py`).
class EmergencyChoice {
  final String value;
  final String label;

  const EmergencyChoice(this.value, this.label);
}

class EmergencyQuestion {
  final String key;
  final String prompt;

  /// Short name for this answer in the fallback description ("Ambulance").
  final String label;
  final List<EmergencyChoice> choices;

  const EmergencyQuestion({
    required this.key,
    required this.prompt,
    required this.label,
    required this.choices,
  });

  String? labelFor(String? value) {
    for (final choice in choices) {
      if (choice.value == value) return choice.label;
    }
    return null;
  }
}

/// Who hears about an alert by default (a school's own template can change it).
enum ParentAudience {
  /// Every parent whose child is on the bus.
  all,

  /// Only the parents of the students the alert is about.
  involved,

  /// School staff only; parents are not messaged and do not see it.
  school,
}

/// "Which student?" for a report that is about particular students.
class StudentPicker {
  const StudentPicker({
    required this.prompt,
    required this.hint,
    this.required = false,
    this.visibleWhen,
    this.afterQuestion,
  });

  final String prompt;
  final String hint;

  /// The report can't be sent without at least one student.
  final bool required;

  /// Only asked when this is true for the answers so far (e.g. when a student is the patient).
  final bool Function(Map<String, String> answers)? visibleWhen;

  /// The question after which the picker appears. Defaults to the first one.
  final String? afterQuestion;

  bool isVisible(Map<String, String> answers) => visibleWhen?.call(answers) ?? true;
}

class EmergencyKind {
  /// Backend `EmergencyType` value.
  final String type;
  final String label;
  final String description;
  final IconData icon;
  final List<Color> gradient;

  /// The first question is the defining one: it must be answered before the
  /// alert can be sent. The rest can be skipped in a hurry.
  final List<EmergencyQuestion> questions;
  final String Function(Map<String, String> answers) severityFor;
  final ParentAudience audience;

  /// Ask which student(s) this is about.
  final StudentPicker? studentPicker;

  /// Show the expected-delay chips, and whether one has to be picked.
  final bool asksForDelay;
  final bool requiresDelay;

  /// The driver's own words are the report (the "something else" type).
  final bool requiresNote;

  const EmergencyKind({
    required this.type,
    required this.label,
    required this.description,
    required this.icon,
    required this.gradient,
    required this.questions,
    required this.severityFor,
    this.audience = ParentAudience.all,
    this.studentPicker,
    this.asksForDelay = false,
    this.requiresDelay = false,
    this.requiresNote = false,
  });

  EmergencyQuestion get primaryQuestion => questions.first;

  bool isReady(
    Map<String, String> answers, {
    int? delayMinutes,
    Iterable<int> studentIds = const [],
    String note = '',
  }) {
    if (!(answers[primaryQuestion.key]?.isNotEmpty ?? false)) return false;
    if (requiresDelay && delayMinutes == null) return false;
    if (requiresNote && note.trim().isEmpty) return false;
    final picker = studentPicker;
    if (picker != null && picker.required && picker.isVisible(answers) && studentIds.isEmpty) {
      return false;
    }
    return true;
  }

  /// Title for servers that don't write their own. Names no child.
  String fallbackTitle(Map<String, String> answers) {
    final primary = primaryQuestion.labelFor(answers[primaryQuestion.key]);
    return primary == null ? label : '$label: $primary';
  }

  /// Description for servers that don't write their own. Names no child.
  String fallbackDescription(Map<String, String> answers, {int? delayMinutes}) {
    final parts = <String>[];
    for (final question in questions) {
      final answer = question.labelFor(answers[question.key]);
      if (answer != null) parts.add('${question.label}: $answer.');
    }
    if (delayMinutes != null) parts.add('Expected delay: about $delayMinutes minutes.');
    return parts.isEmpty ? '$label reported from the bus.' : parts.join(' ');
  }

  /// What the sheet tells the driver about who will hear of this.
  String audienceNote(String severity, {required bool pickedStudents}) {
    final level = severity.toUpperCase();
    switch (audience) {
      case ParentAudience.all:
        return 'Sent as $level to the school and the parents of children on this bus.';
      case ParentAudience.involved:
        return pickedStudents
            ? 'Sent as $level to the school and the parents of the student(s) you picked.'
            : 'Sent as $level to the school only. Pick a student to tell their parents.';
      case ParentAudience.school:
        return 'Sent as $level to the school only.';
    }
  }
}

List<EmergencyChoice> _choices(Map<String, String> choices) =>
    [for (final e in choices.entries) EmergencyChoice(e.key, e.value)];

final _police = EmergencyQuestion(
  key: 'police',
  prompt: 'Police?',
  label: 'Police',
  choices: _choices({'notified': 'Notified', 'not_notified': 'Not yet'}),
);

/// "Where are the students?", asked by every type where the bus is disrupted.
final _studentsStatus = EmergencyQuestion(
  key: 'students_status',
  prompt: 'Where are the students?',
  label: 'Students',
  choices: _choices({
    'on_board': 'All safe on the bus',
    'moved_safe': 'Moved off the bus to a safe place',
    'another_bus': 'Moved to another vehicle',
    'some_hurt': 'Some need medical attention',
  }),
);

final _schoolHelp = EmergencyQuestion(
  key: 'school_help',
  prompt: 'What do you need from the school?',
  label: 'Help from the school',
  choices: _choices({
    'call_me': 'Please call me',
    'send_staff': 'Send a staff member',
    'send_bus': 'Send a replacement bus',
    'inform_parents': 'Please tell parents',
    'none': 'Nothing needed',
  }),
);

// ---------------------------------------------------------------- emergencies

final medicalEmergency = EmergencyKind(
  type: 'medical_emergency',
  label: 'Medical Emergency',
  description: 'Someone on the bus needs medical help',
  icon: Icons.medical_services,
  gradient: const [Color(0xFFEF4444), Color(0xFFDC2626)],
  severityFor: _medicalSeverity,
  studentPicker: StudentPicker(
    prompt: 'Which student?',
    hint: "Their parents get a direct message. Other parents are told it isn't their child.",
    afterQuestion: 'patient',
    visibleWhen: (a) => a['patient'] == 'student',
  ),
  questions: [
    EmergencyQuestion(
      key: 'condition',
      prompt: "What's wrong?",
      label: 'Condition',
      choices: _choices({
        'unresponsive': 'Unconscious / not responding',
        'breathing': 'Difficulty breathing',
        'seizure': 'Seizure',
        'bleeding': 'Bleeding or injury',
        'allergic_reaction': 'Allergic reaction',
        'asthma': 'Asthma attack',
        'fainted': 'Fainted or dizzy',
        'unwell': 'Vomiting / unwell',
        'other': 'Something else',
      }),
    ),
    EmergencyQuestion(
      key: 'patient',
      prompt: 'Who needs help?',
      label: 'Who needs help',
      choices: _choices({
        'student': 'A student',
        'driver': 'Me, the driver',
        'chaperone': 'A chaperone',
        'other': 'Someone else',
      }),
    ),
    EmergencyQuestion(
      key: 'ambulance',
      prompt: 'Ambulance?',
      label: 'Ambulance',
      choices: _choices({
        'called': 'Already called',
        'needed': 'Needed, not called',
        'not_needed': 'Not needed',
      }),
    ),
  ],
);

final accidentEmergency = EmergencyKind(
  type: 'accident',
  label: 'Accident',
  description: 'The bus was in a collision or crash',
  icon: Icons.car_crash,
  gradient: const [Color(0xFFDC2626), Color(0xFF991B1B)],
  severityFor: _accidentSeverity,
  studentPicker: StudentPicker(
    prompt: 'Which students were hurt?',
    hint: 'Their parents are told directly. Other parents are not told who.',
    afterQuestion: 'injuries',
    visibleWhen: (a) => a['injuries'] == 'minor' || a['injuries'] == 'serious',
  ),
  questions: [
    EmergencyQuestion(
      key: 'accident_kind',
      prompt: 'What happened?',
      label: 'What happened',
      choices: _choices({
        'collision': 'Hit another vehicle',
        'pedestrian': 'Hit a pedestrian',
        'object': 'Hit an object',
        'left_road': 'Left the road / overturned',
        'minor': 'Minor bump',
      }),
    ),
    EmergencyQuestion(
      key: 'injuries',
      prompt: 'Is anyone hurt?',
      label: 'Injuries',
      choices: _choices({
        'none': 'No one hurt',
        'minor': 'Minor injuries',
        'serious': 'Serious injuries',
        'unknown': 'Not sure yet',
      }),
    ),
    EmergencyQuestion(
      key: 'can_continue',
      prompt: 'Can the bus continue the trip?',
      label: 'Bus can continue',
      choices: _choices({'yes': 'Yes', 'no': 'No'}),
    ),
    _police,
    _studentsStatus,
  ],
);

final securityEmergency = EmergencyKind(
  type: 'security_threat',
  label: 'Security Threat',
  description: 'A threat to the bus or the students',
  icon: Icons.security,
  gradient: const [Color(0xFF6B7280), Color(0xFF374151)],
  severityFor: _securitySeverity,
  questions: [
    EmergencyQuestion(
      key: 'threat',
      prompt: "What's happening?",
      label: 'Threat',
      choices: _choices({
        'followed': 'Being followed',
        'boarding': 'Someone trying to board',
        'robbery': 'Robbery',
        'violence': 'Fighting / violence on board',
        'unrest': 'Protest / unrest on the route',
        'other': 'Something else',
      }),
    ),
    EmergencyQuestion(
      key: 'students_safe',
      prompt: 'Are the students safe?',
      label: 'Students',
      choices: _choices({
        'safe': 'All safe on board',
        'at_risk': 'May be at risk',
        'unknown': 'Not sure yet',
      }),
    ),
    _police,
  ],
);

final missingStudentEmergency = EmergencyKind(
  type: 'missing_student',
  label: 'Missing Student',
  description: 'A student is missing, left behind or unaccounted for',
  icon: Icons.person_search,
  gradient: const [Color(0xFFB91C1C), Color(0xFF7F1D1D)],
  audience: ParentAudience.involved,
  severityFor: _missingSeverity,
  studentPicker: const StudentPicker(
    prompt: 'Which student?',
    hint: "Only this student's parents are told.",
    required: true,
  ),
  questions: [
    EmergencyQuestion(
      key: 'situation',
      prompt: 'What happened?',
      label: 'Situation',
      choices: _choices({
        'not_at_stop': "Wasn't at the stop",
        'left_on_bus': 'Was left on the bus',
        'wrong_stop': 'Got off at the wrong stop',
        'lost_on_trip': "Can't be found on the bus",
        'unattended': 'Was found alone at a stop',
        'other': 'Whereabouts unknown',
      }),
    ),
    EmergencyQuestion(
      key: 'search',
      prompt: 'Search status?',
      label: 'Search',
      choices: _choices({
        'searching': 'Searching now',
        'found': 'Found, and safe',
        'not_found': 'Not found yet',
      }),
    ),
    EmergencyQuestion(
      key: 'parent_reached',
      prompt: 'Have you reached the parent or guardian?',
      label: 'Parent or guardian',
      choices: _choices({'reached': 'Reached by phone', 'not_reached': 'Not reached yet'}),
    ),
  ],
);

final driverEmergency = EmergencyKind(
  type: 'driver_emergency',
  label: 'Driver Emergency',
  description: 'The driver needs help or cannot continue',
  icon: Icons.health_and_safety,
  gradient: const [Color(0xFFE11D48), Color(0xFF9F1239)],
  audience: ParentAudience.school,
  severityFor: _driverSeverity,
  questions: [
    EmergencyQuestion(
      key: 'situation',
      prompt: "What's happening to you?",
      label: 'Situation',
      choices: _choices({
        'unwell': 'I feel unwell',
        'injured': 'I am injured',
        'threatened': 'I am being threatened',
        'documents': 'Licence or document problem',
        'personal': 'Urgent personal emergency',
        'other': 'Something else',
      }),
    ),
    EmergencyQuestion(
      key: 'can_continue',
      prompt: 'Can you keep driving?',
      label: 'Driver can continue',
      choices: _choices({'yes': 'Yes', 'no': 'No, I need a replacement driver'}),
    ),
    _studentsStatus,
  ],
);

// ---------------------------------------------------------------- the bus

final breakdownEmergency = EmergencyKind(
  type: 'vehicle_breakdown',
  label: 'Vehicle Breakdown',
  description: 'The bus has broken down or cannot continue',
  icon: Icons.car_repair,
  gradient: const [Color(0xFFF59E0B), Color(0xFFD97706)],
  asksForDelay: true,
  severityFor: _breakdownSeverity,
  questions: [
    EmergencyQuestion(
      key: 'issue',
      prompt: "What's the problem?",
      label: 'Problem',
      choices: _choices({
        'flat_tyre': 'Flat tyre',
        'engine': "Engine stalled / won't start",
        'overheating': 'Overheating',
        'brakes': 'Brakes',
        'electrical': 'Battery / electrical',
        'fuel': 'Out of fuel',
        'other': 'Something else',
      }),
    ),
    EmergencyQuestion(
      key: 'bus_position',
      prompt: 'Where is the bus?',
      label: 'Where the bus is',
      choices: _choices({
        'safe': 'Parked safely off the road',
        'roadside': 'At the roadside',
        'blocking': 'Stuck in the road',
      }),
    ),
    EmergencyQuestion(
      key: 'help_needed',
      prompt: 'What do you need?',
      label: 'Help needed',
      choices: _choices({
        'replacement_bus': 'Replacement bus',
        'mechanic': 'Mechanic',
        'tow': 'Tow truck',
        'none': 'Nothing, I can fix it',
      }),
    ),
    _studentsStatus,
  ],
);

final mechanicalEmergency = EmergencyKind(
  type: 'mechanical_issue',
  label: 'Mechanical Issue',
  description: 'A fault on the bus that is not a breakdown yet',
  icon: Icons.build,
  gradient: const [Color(0xFFD97706), Color(0xFF92400E)],
  audience: ParentAudience.school,
  severityFor: _mechanicalSeverity,
  questions: [
    EmergencyQuestion(
      key: 'system',
      prompt: "What's affected?",
      label: 'Affected',
      choices: _choices({
        'engine': 'Engine',
        'brakes': 'Brakes',
        'steering': 'Steering',
        'tyres': 'Tyres or wheels',
        'doors': 'Doors or emergency exit',
        'lights': 'Lights or indicators',
        'cooling': 'Cooling or heating',
        'warning_light': 'A warning light',
        'other': 'Something else',
      }),
    ),
    EmergencyQuestion(
      key: 'drivable',
      prompt: 'Can the bus be driven?',
      label: 'Bus can be driven',
      choices: _choices({
        'yes': 'Yes, normally',
        'carefully': 'Yes, carefully to a garage',
        'no': 'No, it has to stop',
      }),
    ),
    _studentsStatus,
  ],
);

final fuelEmergency = EmergencyKind(
  type: 'fuel_shortage',
  label: 'Fuel Shortage',
  description: 'The bus is low on fuel or has run out',
  icon: Icons.local_gas_station,
  gradient: const [Color(0xFFCA8A04), Color(0xFF854D0E)],
  audience: ParentAudience.school,
  asksForDelay: true,
  severityFor: _fuelSeverity,
  questions: [
    EmergencyQuestion(
      key: 'fuel',
      prompt: 'How low is the fuel?',
      label: 'Fuel',
      choices: _choices({
        'low_light': 'Low-fuel light is on',
        'nearly_empty': 'Nearly empty',
        'empty': 'Ran out of fuel',
      }),
    ),
    EmergencyQuestion(
      key: 'station',
      prompt: 'Is there a fuel station close by?',
      label: 'Fuel station',
      choices: _choices({'nearby': 'One is nearby', 'far': 'None nearby', 'unknown': 'Not sure'}),
    ),
    _schoolHelp,
  ],
);

// ---------------------------------------------------------------- the road

final weatherEmergency = EmergencyKind(
  type: 'weather_emergency',
  label: 'Weather Emergency',
  description: 'Bad weather is affecting the trip',
  icon: Icons.thunderstorm,
  gradient: const [Color(0xFF0EA5E9), Color(0xFF0369A1)],
  asksForDelay: true,
  severityFor: _weatherSeverity,
  questions: [
    EmergencyQuestion(
      key: 'weather',
      prompt: "What's the weather doing?",
      label: 'Weather',
      choices: _choices({
        'heavy_rain': 'Heavy rain',
        'flooding': 'Flooded road',
        'fog': 'Fog or poor visibility',
        'strong_wind': 'Strong wind or storm',
        'hail': 'Hail',
        'other': 'Other bad weather',
      }),
    ),
    EmergencyQuestion(
      key: 'bus_action',
      prompt: 'What is the bus doing?',
      label: 'Bus',
      choices: _choices({
        'slowly': 'Continuing slowly and carefully',
        'waiting': 'Stopped until it eases',
        'rerouting': 'Taking another road',
        'cannot_continue': 'Cannot continue',
      }),
    ),
    _studentsStatus,
  ],
);

final routeBlockedEmergency = EmergencyKind(
  type: 'route_blocked',
  label: 'Route Blocked',
  description: 'The road ahead is blocked',
  icon: Icons.block,
  gradient: const [Color(0xFF7C3AED), Color(0xFF5B21B6)],
  asksForDelay: true,
  severityFor: _routeBlockedSeverity,
  questions: [
    EmergencyQuestion(
      key: 'reason',
      prompt: "What's blocking the road?",
      label: 'Blocked by',
      choices: _choices({
        'accident_ahead': 'An accident ahead',
        'roadworks': 'Road works',
        'protest': 'A protest or unrest',
        'flooding': 'Flooding',
        'police': 'A police roadblock',
        'fallen_tree': 'A fallen tree or debris',
        'other': 'Something else',
      }),
    ),
    EmergencyQuestion(
      key: 'way_round',
      prompt: 'Is there a way round?',
      label: 'Way round',
      choices: _choices({
        'detour': 'Taking a detour',
        'waiting': 'Waiting for it to clear',
        'unknown': 'Not sure yet',
      }),
    ),
    _studentsStatus,
  ],
);

// ---------------------------------------------------------------- delays and changes

final delayEmergency = EmergencyKind(
  type: 'delay',
  label: 'Delay',
  description: 'The bus is running late',
  icon: Icons.schedule,
  gradient: const [Color(0xFF2563EB), Color(0xFF1D4ED8)],
  asksForDelay: true,
  requiresDelay: true,
  severityFor: _delaySeverity,
  questions: [
    EmergencyQuestion(
      key: 'cause',
      prompt: 'Why is the bus late?',
      label: 'Cause',
      choices: _choices({
        'traffic': 'Heavy traffic',
        'road_conditions': 'Bad roads or weather',
        'boarding': 'Loading took longer',
        'vehicle': 'Vehicle problem',
        'late_start': 'Started late',
        'other': 'Something else',
      }),
    ),
    EmergencyQuestion(
      key: 'impact',
      prompt: 'Which stops are affected?',
      label: 'Stops affected',
      choices: _choices({
        'all_stops': 'All remaining stops',
        'some_stops': 'A few stops',
        'arrival_only': 'Only the arrival at school',
      }),
    ),
  ],
);

final latePickupEmergency = EmergencyKind(
  type: 'late_pickup',
  label: 'Late Pickup',
  description: 'A pickup is running late',
  icon: Icons.access_time,
  gradient: const [Color(0xFF3B82F6), Color(0xFF1E40AF)],
  audience: ParentAudience.involved,
  asksForDelay: true,
  severityFor: _lowSeverity,
  studentPicker: const StudentPicker(
    prompt: 'Which student?',
    hint: 'Only their parents are told. Leave empty to tell just the school.',
  ),
  questions: [
    EmergencyQuestion(
      key: 'reason',
      prompt: 'What happened?',
      label: 'Reason',
      choices: _choices({
        'bus_late': 'The bus is late reaching the stop',
        'not_ready': 'The student was not ready',
        'parent_late': 'The parent was late to collect',
        'other': 'Something else',
      }),
    ),
  ],
);

final cancellationEmergency = EmergencyKind(
  type: 'cancellation',
  label: 'Cancellation',
  description: 'The trip cannot run',
  icon: Icons.cancel,
  gradient: const [Color(0xFF475569), Color(0xFF1E293B)],
  severityFor: _mediumSeverity,
  questions: [
    EmergencyQuestion(
      key: 'reason',
      prompt: 'Why is the trip cancelled?',
      label: 'Reason',
      choices: _choices({
        'vehicle': 'Vehicle not available',
        'driver': 'Driver not available',
        'weather': 'Weather',
        'road_closed': 'Road closed',
        'school': 'School instruction',
        'other': 'Something else',
      }),
    ),
    EmergencyQuestion(
      key: 'scope',
      prompt: 'Which trips?',
      label: 'Which trips',
      choices: _choices({
        'this_trip': 'This trip only',
        'rest_of_day': 'All remaining trips today',
        'unknown': 'Not sure yet',
      }),
    ),
    EmergencyQuestion(
      key: 'alternative',
      prompt: 'Is there an alternative?',
      label: 'Alternative',
      choices: _choices({
        'another_bus': 'Another bus is coming',
        'parents_collect': 'Parents need to collect their children',
        'none': 'None arranged yet',
      }),
    ),
  ],
);

final earlyDismissalEmergency = EmergencyKind(
  type: 'early_dismissal',
  label: 'Early Dismissal',
  description: 'Students are leaving school early',
  icon: Icons.directions_run,
  gradient: const [Color(0xFF0D9488), Color(0xFF115E59)],
  severityFor: _earlyDismissalSeverity,
  questions: [
    EmergencyQuestion(
      key: 'reason',
      prompt: 'Why are students leaving early?',
      label: 'Reason',
      choices: _choices({
        'school': 'The school asked for it',
        'weather': 'Weather',
        'security': 'Security concern',
        'emergency': 'Emergency at school',
        'other': 'Something else',
      }),
    ),
    EmergencyQuestion(
      key: 'bus_status',
      prompt: 'Where is the bus?',
      label: 'Bus',
      choices: _choices({
        'at_school': 'At school, loading now',
        'on_the_way': 'On the way to school',
        'cannot_come': 'Cannot come early',
      }),
    ),
  ],
);

final otherEmergency = EmergencyKind(
  type: 'other',
  label: 'Something Else',
  description: 'Anything not covered above',
  icon: Icons.help_outline,
  gradient: const [Color(0xFF64748B), Color(0xFF334155)],
  audience: ParentAudience.school,
  requiresNote: true,
  severityFor: _mediumSeverity,
  questions: [
    EmergencyQuestion(
      key: 'help',
      prompt: 'What do you need the school to do?',
      label: 'Driver asks the school to',
      choices: _choices({
        'call_me': 'Call the driver back',
        'send_staff': 'Send a staff member',
        'send_bus': 'Send a replacement bus',
        'inform_parents': 'Tell the parents',
        'info_only': 'Nothing, just letting you know',
      }),
    ),
  ],
);

/// A section of the Emergency Center.
class EmergencyGroup {
  final String title;
  final String hint;
  final List<EmergencyKind> kinds;

  const EmergencyGroup(this.title, this.hint, this.kinds);
}

/// Every emergency type, grouped for the Emergency Center.
final emergencyGroups = <EmergencyGroup>[
  EmergencyGroup('Emergencies', 'Someone is hurt, in danger or missing', [
    medicalEmergency,
    accidentEmergency,
    securityEmergency,
    missingStudentEmergency,
    driverEmergency,
  ]),
  EmergencyGroup('The bus', 'Something is wrong with the vehicle', [
    breakdownEmergency,
    mechanicalEmergency,
    fuelEmergency,
  ]),
  EmergencyGroup('The road', 'Weather or road conditions', [
    weatherEmergency,
    routeBlockedEmergency,
  ]),
  EmergencyGroup('Delays and changes', 'The trip is not running as planned', [
    delayEmergency,
    latePickupEmergency,
    cancellationEmergency,
    earlyDismissalEmergency,
  ]),
  EmergencyGroup('Something else', 'Anything not listed', [otherEmergency]),
];

/// Every kind, in Emergency Center order.
final allEmergencyKinds = [for (final group in emergencyGroups) ...group.kinds];

/// Expected-delay chips, in minutes.
const delayOptionsMinutes = [10, 15, 30, 45, 60, 90];

// ---------------------------------------------------------------- severity

String _lowSeverity(Map<String, String> a) => 'low';

String _mediumSeverity(Map<String, String> a) => 'medium';

String _medicalSeverity(Map<String, String> a) {
  const lifeThreatening = {'unresponsive', 'breathing', 'seizure', 'bleeding'};
  if (lifeThreatening.contains(a['condition']) || a['ambulance'] == 'needed') {
    return 'critical';
  }
  return 'high';
}

String _accidentSeverity(Map<String, String> a) {
  if (a['injuries'] == 'serious' ||
      a['injuries'] == 'unknown' ||
      a['accident_kind'] == 'pedestrian' ||
      a['accident_kind'] == 'left_road' ||
      a['students_status'] == 'some_hurt') {
    return 'critical';
  }
  if (a['accident_kind'] == 'minor' && a['injuries'] == 'none') return 'medium';
  return 'high';
}

String _breakdownSeverity(Map<String, String> a) {
  if (a['students_status'] == 'some_hurt') return 'critical';
  return a['bus_position'] == 'blocking' ? 'high' : 'medium';
}

String _securitySeverity(Map<String, String> a) {
  const violent = {'boarding', 'robbery', 'violence'};
  if (violent.contains(a['threat']) || a['students_safe'] == 'at_risk') {
    return 'critical';
  }
  return 'high';
}

String _missingSeverity(Map<String, String> a) => a['search'] == 'found' ? 'high' : 'critical';

String _driverSeverity(Map<String, String> a) {
  const serious = {'unwell', 'injured', 'threatened'};
  if (serious.contains(a['situation']) && a['can_continue'] == 'no') return 'critical';
  return a['students_status'] == 'some_hurt' ? 'critical' : 'high';
}

String _mechanicalSeverity(Map<String, String> a) {
  if (a['students_status'] == 'some_hurt') return 'critical';
  return a['drivable'] == 'no' ? 'high' : 'medium';
}

String _fuelSeverity(Map<String, String> a) => a['fuel'] == 'empty' ? 'high' : 'medium';

String _weatherSeverity(Map<String, String> a) {
  if (a['students_status'] == 'some_hurt') return 'critical';
  const severe = {'flooding', 'strong_wind'};
  return severe.contains(a['weather']) || a['bus_action'] == 'cannot_continue' ? 'high' : 'medium';
}

String _routeBlockedSeverity(Map<String, String> a) {
  if (a['students_status'] == 'some_hurt') return 'critical';
  const risky = {'accident_ahead', 'protest'};
  return risky.contains(a['reason']) ? 'high' : 'medium';
}

String _delaySeverity(Map<String, String> a) => 'low';

String _earlyDismissalSeverity(Map<String, String> a) {
  const urgent = {'security', 'emergency'};
  return urgent.contains(a['reason']) ? 'high' : 'medium';
}
