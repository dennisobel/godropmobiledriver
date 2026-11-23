import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/communication_log_model.dart';
import 'phone_call_service.dart';
import 'simple_communication_log_service.dart';

/// One place for "call / text / email / map / share" so screens never fake
/// these with a SnackBar. Each action reports failure to the user.
class ContactActions {
  static Future<void> call(
    BuildContext context,
    String phoneNumber, {
    String? contactName,
    String? studentName,
  }) async {
    final ok = await PhoneCallService.makePhoneCall(
      phoneNumber: phoneNumber,
      contactName: contactName,
      studentName: studentName,
    );
    if (!ok) {
      await _launchOr(context, Uri(scheme: 'tel', path: _digits(phoneNumber)),
          'Could not start a call to $phoneNumber');
    }
  }

  static Future<void> sms(
    BuildContext context,
    String phoneNumber, {
    String? body,
    String? contactName,
    String? studentName,
  }) async {
    final uri = Uri(
      scheme: 'sms',
      path: _digits(phoneNumber),
      queryParameters: body == null || body.isEmpty ? null : {'body': body},
    );
    final ok = await _launchOr(context, uri, 'Could not open messages for $phoneNumber');
    await SimpleCommunicationLogService.logCommunication(
      phoneNumber: phoneNumber,
      contactName: contactName ?? 'Unknown Contact',
      type: CommunicationType.sms,
      success: ok,
      message: body,
      studentName: studentName,
    );
  }

  static Future<void> email(BuildContext context, String address, {String? subject}) {
    final uri = Uri(
      scheme: 'mailto',
      path: address,
      queryParameters: subject == null ? null : {'subject': subject},
    );
    return _launchOr(context, uri, 'No email app found for $address');
  }

  static Future<void> openMap(
    BuildContext context,
    double latitude,
    double longitude, {
    String? label,
  }) {
    final query = label == null ? '$latitude,$longitude' : '$latitude,$longitude($label)';
    final uri = Uri.parse(
      'https://www.google.com/maps/search/?api=1&query=${Uri.encodeComponent(query)}',
    );
    return _launchOr(context, uri, 'Could not open maps');
  }

  static String mapsLink(double latitude, double longitude) =>
      'https://maps.google.com/?q=${latitude.toStringAsFixed(6)},${longitude.toStringAsFixed(6)}';

  static Future<void> share(BuildContext context, String text, {String? subject}) async {
    try {
      final box = context.findRenderObject() as RenderBox?;
      await SharePlus.instance.share(ShareParams(
        text: text,
        subject: subject,
        sharePositionOrigin:
            box == null ? null : box.localToGlobal(Offset.zero) & box.size,
      ));
    } catch (e) {
      if (context.mounted) _toast(context, 'Could not open the share sheet');
    }
  }

  static Future<bool> _launchOr(BuildContext context, Uri uri, String failure) async {
    try {
      // launchUrl directly: canLaunchUrl under-reports on Android 11+.
      if (await launchUrl(uri, mode: LaunchMode.externalApplication)) return true;
    } catch (_) {}
    if (context.mounted) _toast(context, failure);
    return false;
  }

  static String _digits(String phone) => phone.replaceAll(RegExp(r'[^\d+]'), '');

  static void _toast(BuildContext context, String message) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }
}
