import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/app_config.dart';
import '../services/api_service.dart';

/// An emergency / support number managed by the school in the backoffice
/// (Emergency Alerts › Contacts), or a platform-wide one.
class SchoolContact {
  final String name;
  final String phoneNumber;
  final String? email;
  final String contactType;
  final String role;
  final String? availability;
  final int priority;

  const SchoolContact({
    required this.name,
    required this.phoneNumber,
    required this.contactType,
    required this.role,
    this.email,
    this.availability,
    this.priority = 1,
  });

  factory SchoolContact.fromJson(Map<String, dynamic> json) => SchoolContact(
        name: (json['name'] ?? '').toString(),
        phoneNumber: (json['phone_number'] ?? '').toString(),
        email: json['email']?.toString(),
        contactType: (json['contact_type'] ?? 'other').toString(),
        role: (json['role'] ?? '').toString(),
        availability: json['is_available_24_7'] == true
            ? '24/7'
            : json['availability_hours']?.toString(),
        priority: int.tryParse('${json['priority']}') ?? 99,
      );

  /// School office / transport desk: who a driver calls for help that isn't an emergency.
  bool get isSchoolDesk => contactType == 'school' || contactType == 'transport';

  String get digits => phoneNumber.replaceAll(RegExp(r'[^\d]'), '');
}

/// Kenya's national emergency numbers, always offered even if the school
/// hasn't set anything up (or the request fails offline).
const nationalEmergencyContacts = [
  SchoolContact(name: 'Emergency services', phoneNumber: '999', contactType: 'police',
      role: 'Police, fire, ambulance', availability: '24/7', priority: 1000),
  SchoolContact(name: 'Emergency (112)', phoneNumber: '112', contactType: 'medical',
      role: 'Works from any network', availability: '24/7', priority: 1001),
];

/// School contacts first (by priority), national numbers appended when not
/// already listed. Never throws: a failed fetch still yields the national numbers.
final schoolContactsProvider = FutureProvider.autoDispose<List<SchoolContact>>((ref) async {
  var contacts = <SchoolContact>[];
  try {
    final response = await ApiService.get<dynamic>(AppConfig.emergencyContactsEndpoint);
    final data = response.data;
    final rows = data is List
        ? data
        : (data is Map && data['results'] is List ? data['results'] as List : const []);
    contacts = rows
        .whereType<Map>()
        .map((row) => SchoolContact.fromJson(Map<String, dynamic>.from(row)))
        .where((c) => c.digits.isNotEmpty)
        .toList()
      ..sort((a, b) => a.priority.compareTo(b.priority));
  } catch (_) {
    // Offline or server error: fall through to the national numbers.
  }
  final listed = contacts.map((c) => c.digits).toSet();
  return [
    ...contacts,
    ...nationalEmergencyContacts.where((c) => !listed.contains(c.digits)),
  ];
});
