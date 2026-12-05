import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:go_router/go_router.dart';
import '../../../core/config/app_config.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/providers/auth_provider.dart';
import '../../../core/providers/school_contacts_provider.dart';
import '../../../core/services/api_service.dart';
import '../../../core/services/contact_actions.dart';
import '../../../core/services/whatsapp_service.dart';

class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  /// Server-side push preference (NotificationPreference.push_enabled);
  /// null until loaded.
  bool? _pushEnabled;
  bool _savingPush = false;

  @override
  void initState() {
    super.initState();
    _loadPushPreference();
  }

  Future<void> _loadPushPreference() async {
    final response = await ApiService.get<Map<String, dynamic>>(
      AppConfig.notificationPreferencesEndpoint,
    );
    if (!mounted) return;
    if (response.success && response.data != null) {
      setState(() => _pushEnabled = response.data!['push_enabled'] != false);
    }
  }

  Future<void> _setPushEnabled(bool value) async {
    final previous = _pushEnabled;
    setState(() {
      _pushEnabled = value;
      _savingPush = true;
    });
    final response = await ApiService.patch<Map<String, dynamic>>(
      AppConfig.notificationPreferencesEndpoint,
      data: {'push_enabled': value},
    );
    if (!mounted) return;
    setState(() => _savingPush = false);
    if (!response.success) {
      setState(() => _pushEnabled = previous);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(response.error ?? 'Could not save your notification setting')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final authState = ref.watch(authProvider);

    return Scaffold(
      backgroundColor: Colors.white,
      body: SafeArea(
        child: Column(
          children: [
            // Header with Title
            Padding(
              padding: EdgeInsets.fromLTRB(8.w, 12.h, 24.w, 0),
              child: Row(
                children: [
                  IconButton(
                    icon: const Icon(Icons.arrow_back),
                    onPressed: () =>
                        context.canPop() ? context.pop() : context.go('/profile'),
                  ),
                  Text(
                    'Settings',
                    style: GoogleFonts.poppins(
                      fontSize: 28.sp,
                      fontWeight: FontWeight.bold,
                      color: Colors.black,
                    ),
                  ),
                ],
              ),
            ),

            SizedBox(height: 24.h),

            // User Profile Section - tap to view full profile details
            Padding(
              padding: EdgeInsets.symmetric(horizontal: 24.w),
              child: Row(
                children: [
                  Expanded(
                    child: GestureDetector(
                      onTap: () => context.go('/profile'),
                      child: Row(
                        children: [
                          // Profile Picture
                          Container(
                            width: 60.w,
                            height: 60.w,
                            decoration: BoxDecoration(
                              color: Colors.grey[300],
                              shape: BoxShape.circle,
                            ),
                            child: Icon(
                              Icons.person,
                              color: Colors.grey[600],
                              size: 30.w,
                            ),
                          ),
                          SizedBox(width: 16.w),
                          // Welcome Message
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Welcome',
                                  style: GoogleFonts.poppins(
                                    fontSize: 14.sp,
                                    color: Colors.grey[600],
                                    fontWeight: FontWeight.w400,
                                  ),
                                ),
                                SizedBox(height: 2.h),
                                Text(
                                  authState.driver?.fullName ?? 'Driver',
                                  style: GoogleFonts.poppins(
                                    fontSize: 18.sp,
                                    fontWeight: FontWeight.w600,
                                    color: Colors.black,
                                  ),
                                ),
                                SizedBox(height: 2.h),
                                Text(
                                  'Tap to view full profile',
                                  style: GoogleFonts.poppins(
                                    fontSize: 12.sp,
                                    color: Colors.blue,
                                    fontWeight: FontWeight.w400,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),

                  // Logout Button
                  GestureDetector(
                    onTap: () {
                      _showLogoutDialog(context, ref);
                    },
                    child: Container(
                      width: 40.w,
                      height: 40.w,
                      decoration: BoxDecoration(
                        color: Colors.grey[100],
                        borderRadius: BorderRadius.circular(8.r),
                      ),
                      child: Icon(
                        Icons.logout,
                        color: Colors.grey[700],
                        size: 20.w,
                      ),
                    ),
                  ),
                ],
              ),
            ),

            SizedBox(height: 32.h),

            // Settings Menu
            Expanded(
              child: SingleChildScrollView(
                padding: EdgeInsets.symmetric(horizontal: 24.w),
                child: Column(
                  children: [
                    // User Profile
                    _SettingsMenuItem(
                      icon: Icons.person_outline,
                      title: 'User Profile',
                      onTap: () {
                        context.go('/profile');
                      },
                    ),

                    SizedBox(height: 16.h),

                    // Change Password
                    _SettingsMenuItem(
                      icon: Icons.lock_outline,
                      title: 'Change Password',
                      onTap: () => context.push('/settings/change-password'),
                    ),

                    SizedBox(height: 16.h),

                    // Contact the school's office / transport desk
                    _SettingsMenuItem(
                      icon: Icons.support_agent,
                      title: 'Contact Your School',
                      onTap: () => _showSchoolContacts(context),
                    ),

                    SizedBox(height: 16.h),

                    // Push Notification with Toggle
                    _SettingsMenuItemWithToggle(
                      icon: Icons.notifications_outlined,
                      title: 'Push Notification',
                      value: _pushEnabled ?? true,
                      onChanged: _pushEnabled == null || _savingPush
                          ? null
                          : _setPushEnabled,
                    ),

                    SizedBox(height: 16.h),

                    _SettingsMenuItem(
                      icon: Icons.info_outline,
                      title: 'About Go Drop',
                      onTap: () => _showAboutDialog(context),
                    ),
                  ],
                ),
              ),
            ),

            // Contact Information
            Padding(
              padding: EdgeInsets.fromLTRB(
                24.w,
                16.h,
                24.w,
                AppTheme.bottomNavClearance + 32.h,
              ),
              child: Container(
                padding: EdgeInsets.all(20.w),
                decoration: BoxDecoration(
                  color: Colors.grey[100],
                  borderRadius: BorderRadius.circular(12.r),
                ),
                child: Column(
                  children: [
                    Text(
                      'If you have any other query you can reach your school\'s transport office.',
                      style: GoogleFonts.poppins(
                        fontSize: 14.sp,
                        color: Colors.grey[700],
                        fontWeight: FontWeight.w400,
                      ),
                      textAlign: TextAlign.center,
                    ),
                    SizedBox(height: 12.h),
                    GestureDetector(
                      onTap: () => _showSchoolContacts(context),
                      child: Text(
                        'Contact your school',
                        style: GoogleFonts.poppins(
                          fontSize: 14.sp,
                          color: Colors.blue,
                          fontWeight: FontWeight.w500,
                          decoration: TextDecoration.underline,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// The school's office / transport-desk numbers, managed by the school in
  /// the backoffice (Emergency Alerts › Contacts).
  void _showSchoolContacts(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20.r)),
      ),
      builder: (sheetContext) => Consumer(
        builder: (context, ref, _) {
          final contactsAsync = ref.watch(schoolContactsProvider);
          final desk = (contactsAsync.valueOrNull ?? const <SchoolContact>[])
              .where((c) => c.isSchoolDesk)
              .toList();
          return SafeArea(
            child: Padding(
              padding: EdgeInsets.fromLTRB(20.w, 20.h, 20.w, 12.h),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Contact your school',
                    style: GoogleFonts.poppins(
                      fontSize: 18.sp,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  SizedBox(height: 12.h),
                  if (contactsAsync.isLoading)
                    const Center(child: CircularProgressIndicator())
                  else if (desk.isEmpty)
                    Text(
                      'Your school hasn\'t added an office or transport number yet. '
                      'Ask your transport coordinator to add one under Emergency Alerts › Contacts.',
                      style: GoogleFonts.poppins(fontSize: 14.sp, color: Colors.grey[700]),
                    )
                  else
                    ...desk.map(
                      (contact) => ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(contact.name, style: GoogleFonts.poppins(fontWeight: FontWeight.w500)),
                        subtitle: Text(
                          [contact.role, contact.phoneNumber, if (contact.availability != null) contact.availability!]
                              .where((s) => s.isNotEmpty)
                              .join(' · '),
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              tooltip: 'Call',
                              icon: const Icon(Icons.phone, color: Colors.green),
                              onPressed: () => ContactActions.call(
                                context,
                                contact.phoneNumber,
                                contactName: contact.name,
                              ),
                            ),
                            IconButton(
                              tooltip: 'WhatsApp',
                              icon: const Icon(Icons.chat, color: Color(0xFF25D366)),
                              onPressed: () async {
                                final ok = await WhatsAppService.launchWhatsApp(
                                  phoneNumber: contact.phoneNumber,
                                  contactName: contact.name,
                                );
                                if (!ok && context.mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    const SnackBar(content: Text('Could not open WhatsApp')),
                                  );
                                }
                              },
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  void _showLogoutDialog(BuildContext context, WidgetRef ref) {
    showDialog(
      context: context,
      builder: (BuildContext context) {
        return AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16.r),
          ),
          title: Text(
            'Logout',
            style: GoogleFonts.poppins(
              fontSize: 18.sp,
              fontWeight: FontWeight.w600,
            ),
          ),
          content: Text(
            'Are you sure you want to logout?',
            style: GoogleFonts.poppins(
              fontSize: 14.sp,
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: Text(
                'Cancel',
                style: GoogleFonts.poppins(
                  color: Colors.grey[600],
                ),
              ),
            ),
            TextButton(
              onPressed: () {
                Navigator.of(context).pop();
                ref.read(authProvider.notifier).logout();
                context.go('/login');
              },
              child: Text(
                'Logout',
                style: GoogleFonts.poppins(
                  color: Colors.red,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  void _showAboutDialog(BuildContext context) {
    showAboutDialog(
      context: context,
      applicationName: 'Go Drop',
      applicationVersion: AppConfig.appVersion,
      applicationIcon: Icon(
        Icons.directions_bus,
        size: 48.w,
        color: AppTheme.primaryColor,
      ),
      children: [
        const Text(
          'A comprehensive mobile application for school bus drivers to manage trips, track students, and handle transportation operations.',
        ),
      ],
    );
  }
}

// Modern Settings Menu Items

class _SettingsMenuItem extends StatelessWidget {
  final IconData icon;
  final String title;
  final VoidCallback? onTap;

  const _SettingsMenuItem({
    required this.icon,
    required this.title,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: EdgeInsets.symmetric(vertical: 16.h, horizontal: 20.w),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12.r),
          border: Border.all(color: Colors.grey[200]!),
        ),
        child: Row(
          children: [
            Icon(
              icon,
              color: Colors.grey[600],
              size: 24.w,
            ),
            SizedBox(width: 16.w),
            Expanded(
              child: Text(
                title,
                style: GoogleFonts.poppins(
                  fontSize: 16.sp,
                  fontWeight: FontWeight.w500,
                  color: Colors.black,
                ),
              ),
            ),
            Icon(
              Icons.chevron_right,
              color: Colors.grey[400],
              size: 20.w,
            ),
          ],
        ),
      ),
    );
  }
}

class _SettingsMenuItemWithToggle extends StatelessWidget {
  final IconData icon;
  final String title;
  final bool value;
  final ValueChanged<bool>? onChanged;

  const _SettingsMenuItemWithToggle({
    required this.icon,
    required this.title,
    required this.value,
    this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(vertical: 16.h, horizontal: 20.w),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12.r),
        border: Border.all(color: Colors.grey[200]!),
      ),
      child: Row(
        children: [
          Icon(
            icon,
            color: Colors.grey[600],
            size: 24.w,
          ),
          SizedBox(width: 16.w),
          Expanded(
            child: Text(
              title,
              style: GoogleFonts.poppins(
                fontSize: 16.sp,
                fontWeight: FontWeight.w500,
                color: Colors.black,
              ),
            ),
          ),
          Switch(
            value: value,
            onChanged: onChanged,
            activeThumbColor: Colors.green,
            activeTrackColor: Colors.green.withValues(alpha: 0.3),
            inactiveThumbColor: Colors.grey[300],
            inactiveTrackColor: Colors.grey[200],
          ),
        ],
      ),
    );
  }
}
