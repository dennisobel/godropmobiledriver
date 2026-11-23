import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/providers/emergency_provider.dart';
import '../../../core/providers/notification_provider.dart';
import '../../../core/providers/auth_provider.dart';
import '../../../core/providers/trip_provider.dart';
import '../../../core/providers/location_provider.dart';
import '../../../core/providers/route_provider.dart';
import '../../../core/providers/school_contacts_provider.dart';
import '../../../core/services/contact_actions.dart';
import '../emergency_specifics.dart';
import '../widgets/emergency_details_sheet.dart';

class EmergencyScreen extends ConsumerStatefulWidget {
  const EmergencyScreen({super.key});

  @override
  ConsumerState<EmergencyScreen> createState() => _EmergencyScreenState();
}

class _EmergencyScreenState extends ConsumerState<EmergencyScreen>
    with TickerProviderStateMixin {
  late AnimationController _pulseController;
  late AnimationController _slideController;
  late Animation<double> _pulseAnimation;
  late Animation<Offset> _slideAnimation;

  @override
  void initState() {
    super.initState();
    _pulseController = AnimationController(
      duration: const Duration(seconds: 2),
      vsync: this,
    )..repeat(reverse: true);

    _slideController = AnimationController(
      duration: const Duration(milliseconds: 800),
      vsync: this,
    );

    _pulseAnimation = Tween<double>(begin: 1.0, end: 1.1).animate(
      CurvedAnimation(parent: _pulseController, curve: Curves.easeInOut),
    );

    _slideAnimation =
        Tween<Offset>(begin: const Offset(0, 0.3), end: Offset.zero).animate(
          CurvedAnimation(parent: _slideController, curve: Curves.easeOutCubic),
        );

    _slideController.forward();

    // Load emergency alerts when screen initializes
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(emergencyProvider.notifier).loadEmergencyAlerts();
    });
  }

  @override
  void dispose() {
    _pulseController.dispose();
    _slideController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final emergencyState = ref.watch(emergencyProvider);
    final tripState = ref.watch(tripProvider);

    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      body: CustomScrollView(
        slivers: [
          // Enhanced Hero Section
          SliverAppBar(
            expandedHeight: 280.h,
            floating: false,
            pinned: true,
            backgroundColor: Colors.transparent,
            flexibleSpace: FlexibleSpaceBar(
              background: Container(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      const Color(0xFFEF4444),
                      const Color(0xFFDC2626),
                      const Color(0xFFB91C1C),
                    ],
                    stops: const [0.0, 0.6, 1.0],
                  ),
                ),
                child: SafeArea(
                  child: Padding(
                    padding: EdgeInsets.all(24.w),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        // Status indicator
                        Container(
                          padding: EdgeInsets.symmetric(
                            horizontal: 12.w,
                            vertical: 6.h,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.2),
                            borderRadius: BorderRadius.circular(20.r),
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.3),
                              width: 1,
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                width: 8.w,
                                height: 8.h,
                                decoration: const BoxDecoration(
                                  color: Colors.white,
                                  shape: BoxShape.circle,
                                ),
                              ),
                              SizedBox(width: 8.w),
                              Text(
                                'Emergency System Active',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 12.sp,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        ),
                        SizedBox(height: 20.h),

                        Row(
                          children: [
                            // Animated emergency icon
                            AnimatedBuilder(
                              animation: _pulseAnimation,
                              builder: (context, child) {
                                return Transform.scale(
                                  scale: _pulseAnimation.value,
                                  child: Container(
                                    padding: EdgeInsets.all(16.w),
                                    decoration: BoxDecoration(
                                      color: Colors.white.withValues(alpha: 0.2),
                                      borderRadius: BorderRadius.circular(20.r),
                                      border: Border.all(
                                        color: Colors.white.withValues(alpha: 0.3),
                                        width: 2,
                                      ),
                                      boxShadow: [
                                        BoxShadow(
                                          color: Colors.white.withValues(alpha: 0.1),
                                          blurRadius: 20,
                                          spreadRadius: 5,
                                        ),
                                      ],
                                    ),
                                    child: Icon(
                                      Icons.emergency,
                                      color: Colors.white,
                                      size: 32.w,
                                    ),
                                  ),
                                );
                              },
                            ),
                            SizedBox(width: 20.w),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Emergency Center',
                                    style: TextStyle(
                                      color: Colors.white,
                                      fontSize: 28.sp,
                                      fontWeight: FontWeight.bold,
                                      letterSpacing: -0.5,
                                    ),
                                  ),
                                  SizedBox(height: 8.h),
                                  Text(
                                    'Quick access to emergency services and alerts',
                                    style: TextStyle(
                                      color: Colors.white.withValues(alpha: 0.9),
                                      fontSize: 16.sp,
                                      height: 1.4,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),

          // Enhanced Content with animations
          SliverPadding(
            padding: EdgeInsets.fromLTRB(
              24.w,
              24.w,
              24.w,
              AppTheme.bottomNavClearance + 24.w,
            ),
            sliver: SliverList(
              delegate: SliverChildListDelegate([
                // Emergency Status Card
                SlideTransition(
                  position: _slideAnimation,
                  child: _buildEmergencyStatusCard(emergencyState, tripState),
                ),

                SizedBox(height: 24.h),

                // Quick Emergency Actions
                SlideTransition(
                  position: _slideAnimation,
                  child: _buildQuickActionsSection(context, ref),
                ),

                SizedBox(height: 32.h),

                // Emergency Actions Grid
                SlideTransition(
                  position: _slideAnimation,
                  child: _buildEmergencyActionsGrid(context, ref),
                ),

                SizedBox(height: 32.h),

                // Emergency Contacts
                SlideTransition(
                  position: _slideAnimation,
                  child: _buildEmergencyContacts(context),
                ),

                SizedBox(height: 32.h),

                // Emergency History (if any)
                SlideTransition(
                  position: _slideAnimation,
                  child: _buildEmergencyHistory(emergencyState),
                ),
              ]),
            ),
          ),
        ],
      ),
    );
  }

  // Enhanced Emergency Status Card
  Widget _buildEmergencyStatusCard(
    EmergencyState emergencyState,
    TripState tripState,
  ) {
    final hasActiveTrip = tripState.currentTrip != null;
    final activeAlerts = emergencyState.alerts
        .where((alert) => alert.status == 'active' || alert.status == 'pending')
        .length;

    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Colors.white, const Color(0xFFFEF2F2)],
        ),
        borderRadius: BorderRadius.circular(24.r),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.08),
            blurRadius: 20,
            offset: const Offset(0, 8),
          ),
        ],
        border: Border.all(color: const Color(0xFFFEE2E2), width: 1),
      ),
      child: Padding(
        padding: EdgeInsets.all(24.w),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: EdgeInsets.all(12.w),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFEE2E2),
                    borderRadius: BorderRadius.circular(12.r),
                  ),
                  child: Icon(
                    Icons.security,
                    color: const Color(0xFFDC2626),
                    size: 24.w,
                  ),
                ),
                SizedBox(width: 16.w),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'System Status',
                        style: TextStyle(
                          fontSize: 18.sp,
                          fontWeight: FontWeight.bold,
                          color: AppTheme.textPrimary,
                        ),
                      ),
                      Text(
                        'All systems operational',
                        style: TextStyle(
                          fontSize: 14.sp,
                          color: AppTheme.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                Container(
                  padding: EdgeInsets.symmetric(
                    horizontal: 12.w,
                    vertical: 6.h,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFF10B981),
                    borderRadius: BorderRadius.circular(20.r),
                  ),
                  child: Text(
                    'ACTIVE',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 12.sp,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ),
            SizedBox(height: 20.h),
            Row(
              children: [
                Expanded(
                  child: _buildStatusItem(
                    icon: Icons.directions_bus,
                    label: 'Current Trip',
                    value: hasActiveTrip ? 'Active' : 'None',
                    color: hasActiveTrip
                        ? AppTheme.successColor
                        : AppTheme.textSecondary,
                  ),
                ),
                SizedBox(width: 16.w),
                Expanded(
                  child: _buildStatusItem(
                    icon: Icons.warning,
                    label: 'Active Alerts',
                    value: activeAlerts.toString(),
                    color: activeAlerts > 0
                        ? AppTheme.errorColor
                        : AppTheme.successColor,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStatusItem({
    required IconData icon,
    required String label,
    required String value,
    required Color color,
  }) {
    return Container(
      padding: EdgeInsets.all(16.w),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(12.r),
        border: Border.all(color: color.withValues(alpha: 0.2), width: 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: color, size: 20.w),
          SizedBox(height: 8.h),
          Text(
            label,
            style: TextStyle(
              fontSize: 12.sp,
              color: AppTheme.textSecondary,
              fontWeight: FontWeight.w500,
            ),
          ),
          SizedBox(height: 4.h),
          Text(
            value,
            style: TextStyle(
              fontSize: 16.sp,
              color: color,
              fontWeight: FontWeight.bold,
            ),
          ),
        ],
      ),
    );
  }

  // Quick Actions Section
  Widget _buildQuickActionsSection(BuildContext context, WidgetRef ref) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20.r),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.05),
            blurRadius: 15,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      child: Padding(
        padding: EdgeInsets.all(20.w),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.flash_on, color: AppTheme.primaryColor, size: 24.w),
                SizedBox(width: 12.w),
                Text(
                  'Quick Actions',
                  style: TextStyle(
                    fontSize: 18.sp,
                    fontWeight: FontWeight.bold,
                    color: AppTheme.textPrimary,
                  ),
                ),
              ],
            ),
            SizedBox(height: 16.h),
            Row(
              children: [
                Expanded(
                  child: _buildQuickActionButton(
                    icon: Icons.phone,
                    label: 'Call 999',
                    color: const Color(0xFFEF4444),
                    onTap: () => ContactActions.call(
                      context,
                      '999',
                      contactName: 'Emergency services',
                    ),
                  ),
                ),
                SizedBox(width: 12.w),
                Expanded(
                  child: _buildQuickActionButton(
                    icon: Icons.location_on,
                    label: 'Share Location',
                    color: const Color(0xFF3B82F6),
                    onTap: () => _shareLocation(context, ref),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildQuickActionButton({
    required IconData icon,
    required String label,
    required Color color,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: EdgeInsets.all(16.w),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(16.r),
          border: Border.all(color: color.withValues(alpha: 0.2), width: 1),
        ),
        child: Column(
          children: [
            Icon(icon, color: color, size: 24.w),
            SizedBox(height: 8.h),
            Text(
              label,
              style: TextStyle(
                fontSize: 12.sp,
                fontWeight: FontWeight.w600,
                color: color,
              ),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEmergencyActionsGrid(BuildContext context, WidgetRef ref) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20.r),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.05),
            blurRadius: 15,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      child: Padding(
        padding: EdgeInsets.all(20.w),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.emergency, color: AppTheme.primaryColor, size: 24.w),
                SizedBox(width: 12.w),
                Text(
                  'Report an Emergency',
                  style: TextStyle(
                    fontSize: 18.sp,
                    fontWeight: FontWeight.bold,
                    color: AppTheme.textPrimary,
                  ),
                ),
              ],
            ),
            SizedBox(height: 6.h),
            Text(
              "Pick what happened, then answer a few quick taps so the school and parents know exactly what's going on.",
              style: TextStyle(fontSize: 13.sp, color: AppTheme.textSecondary),
            ),
            for (final group in emergencyGroups) ...[
              SizedBox(height: 22.h),
              Text(
                group.title,
                style: TextStyle(
                  fontSize: 15.sp,
                  fontWeight: FontWeight.w700,
                  color: AppTheme.textPrimary,
                ),
              ),
              SizedBox(height: 2.h),
              Text(
                group.hint,
                style: TextStyle(fontSize: 12.sp, color: AppTheme.textSecondary),
              ),
              SizedBox(height: 10.h),
              for (final kind in group.kinds) ...[
                _buildListActionCard(context: context, kind: kind),
                SizedBox(height: 12.h),
              ],
            ],
          ],
        ),
      ),
    );
  }

  // List-style action card for vertical layout
  Widget _buildListActionCard({
    required BuildContext context,
    required EmergencyKind kind,
  }) {
    final gradient = kind.gradient;
    return GestureDetector(
      onTap: () => _openEmergencySheet(context, kind),
      child: Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: gradient,
            begin: Alignment.centerLeft,
            end: Alignment.centerRight,
          ),
          borderRadius: BorderRadius.circular(16.r),
          boxShadow: [
            BoxShadow(
              color: gradient[0].withValues(alpha: 0.2),
              blurRadius: 10,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(16.r),
            onTap: () => _openEmergencySheet(context, kind),
            child: Padding(
              padding: EdgeInsets.all(20.w),
              child: Row(
                children: [
                  // Icon container
                  Container(
                    padding: EdgeInsets.all(12.w),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.2),
                      borderRadius: BorderRadius.circular(12.r),
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.3),
                        width: 1,
                      ),
                    ),
                    child: Icon(kind.icon, color: Colors.white, size: 24.w),
                  ),

                  SizedBox(width: 16.w),

                  // Content
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Title
                        Text(
                          kind.label,
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 16.sp,
                            fontWeight: FontWeight.bold,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),

                        SizedBox(height: 4.h),

                        // Description
                        Text(
                          kind.description,
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.9),
                            fontSize: 14.sp,
                            height: 1.3,
                          ),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),

                  // Arrow icon
                  Container(
                    padding: EdgeInsets.all(8.w),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.2),
                      borderRadius: BorderRadius.circular(8.r),
                    ),
                    child: Icon(
                      Icons.arrow_forward_ios,
                      color: Colors.white,
                      size: 16.w,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildEmergencyContacts(BuildContext context) {
    final contactsAsync = ref.watch(schoolContactsProvider);
    final contacts = contactsAsync.valueOrNull ?? nationalEmergencyContacts;

    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20.r),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.05),
            blurRadius: 15,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      child: Padding(
        padding: EdgeInsets.all(20.w),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.contacts, color: AppTheme.primaryColor, size: 24.w),
                SizedBox(width: 12.w),
                Text(
                  'Emergency Contacts',
                  style: TextStyle(
                    fontSize: 18.sp,
                    fontWeight: FontWeight.bold,
                    color: AppTheme.textPrimary,
                  ),
                ),
              ],
            ),
            SizedBox(height: 20.h),
            if (contactsAsync.isLoading)
              Padding(
                padding: EdgeInsets.only(bottom: 12.h),
                child: const LinearProgressIndicator(minHeight: 2),
              ),
            ...contacts.map(
              (contact) => _buildEnhancedContactItem(
                icon: _contactIcon(contact.contactType),
                label: contact.name,
                number: contact.phoneNumber,
                color: _contactColor(contact.contactType),
                description: [
                  if (contact.role.isNotEmpty) contact.role,
                  if (contact.availability != null && contact.availability!.isNotEmpty)
                    contact.availability!,
                ].join(' · '),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEnhancedContactItem({
    required IconData icon,
    required String label,
    required String number,
    required Color color,
    required String description,
  }) {
    return Container(
      margin: EdgeInsets.only(bottom: 16.h),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(16.r),
          onTap: () => ContactActions.call(context, number, contactName: label),
          child: Container(
            padding: EdgeInsets.all(20.w),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.05),
              borderRadius: BorderRadius.circular(16.r),
              border: Border.all(color: color.withValues(alpha: 0.2), width: 1),
            ),
            child: Row(
              children: [
                Container(
                  padding: EdgeInsets.all(12.w),
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(12.r),
                  ),
                  child: Icon(icon, color: color, size: 24.w),
                ),
                SizedBox(width: 16.w),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        label,
                        style: TextStyle(
                          fontSize: 16.sp,
                          fontWeight: FontWeight.bold,
                          color: AppTheme.textPrimary,
                        ),
                      ),
                      SizedBox(height: 4.h),
                      Text(
                        description,
                        style: TextStyle(
                          fontSize: 12.sp,
                          color: AppTheme.textSecondary,
                        ),
                      ),
                      SizedBox(height: 8.h),
                      Text(
                        number,
                        style: TextStyle(
                          fontSize: 14.sp,
                          fontWeight: FontWeight.w600,
                          color: color,
                        ),
                      ),
                    ],
                  ),
                ),
                Container(
                  padding: EdgeInsets.all(8.w),
                  decoration: BoxDecoration(
                    color: color,
                    borderRadius: BorderRadius.circular(8.r),
                  ),
                  child: Icon(Icons.phone, color: Colors.white, size: 20.w),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // Emergency History Section
  Widget _buildEmergencyHistory(EmergencyState emergencyState) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20.r),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.05),
            blurRadius: 15,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      child: Padding(
        padding: EdgeInsets.all(20.w),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.history, color: AppTheme.primaryColor, size: 24.w),
                SizedBox(width: 12.w),
                Text(
                  'Recent Alerts',
                  style: TextStyle(
                    fontSize: 18.sp,
                    fontWeight: FontWeight.bold,
                    color: AppTheme.textPrimary,
                  ),
                ),
                const Spacer(),
                IconButton(
                  onPressed: () {
                    ref.read(emergencyProvider.notifier).loadEmergencyAlerts();
                  },
                  icon: Icon(
                    Icons.refresh,
                    color: AppTheme.primaryColor,
                    size: 20.w,
                  ),
                  tooltip: 'Refresh alerts',
                ),
              ],
            ),
            SizedBox(height: 16.h),
            if (emergencyState.isLoading)
              Center(
                child: Padding(
                  padding: EdgeInsets.all(20.w),
                  child: CircularProgressIndicator(
                    color: AppTheme.primaryColor,
                    strokeWidth: 2,
                  ),
                ),
              )
            else if (emergencyState.alerts.isEmpty)
              Container(
                padding: EdgeInsets.all(20.w),
                decoration: BoxDecoration(
                  color: const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(12.r),
                  border: Border.all(color: const Color(0xFFE5E7EB), width: 1),
                ),
                child: Column(
                  children: [
                    Icon(
                      Icons.inbox,
                      color: AppTheme.textSecondary,
                      size: 48.w,
                    ),
                    SizedBox(height: 12.h),
                    Text(
                      'No alerts found',
                      style: TextStyle(
                        fontSize: 16.sp,
                        fontWeight: FontWeight.w600,
                        color: AppTheme.textPrimary,
                      ),
                    ),
                    SizedBox(height: 8.h),
                    Text(
                      'No emergency alerts have been reported yet',
                      style: TextStyle(
                        fontSize: 14.sp,
                        color: AppTheme.textSecondary,
                      ),
                      textAlign: TextAlign.center,
                    ),
                  ],
                ),
              )
            else
              ...emergencyState.alerts
                  .take(3)
                  .map((alert) => _buildAlertHistoryItem(alert)),
          ],
        ),
      ),
    );
  }

  Widget _buildAlertHistoryItem(dynamic alert) {
    return Container(
      margin: EdgeInsets.only(bottom: 12.h),
      padding: EdgeInsets.all(16.w),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(12.r),
        border: Border.all(color: const Color(0xFFE5E7EB), width: 1),
      ),
      child: Row(
        children: [
          Container(
            padding: EdgeInsets.all(8.w),
            decoration: BoxDecoration(
              color: AppTheme.primaryColor.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(8.r),
            ),
            child: Icon(
              Icons.warning,
              color: AppTheme.primaryColor,
              size: 20.w,
            ),
          ),
          SizedBox(width: 12.w),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  alert.title ?? 'Emergency Alert',
                  style: TextStyle(
                    fontSize: 14.sp,
                    fontWeight: FontWeight.w600,
                    color: AppTheme.textPrimary,
                  ),
                ),
                SizedBox(height: 4.h),
                Text(
                  alert.description ?? 'No description',
                  style: TextStyle(
                    fontSize: 12.sp,
                    color: AppTheme.textSecondary,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          Text(
            alert.status ?? 'Unknown',
            style: TextStyle(
              fontSize: 12.sp,
              fontWeight: FontWeight.w600,
              color: _getStatusColor(alert.status),
            ),
          ),
        ],
      ),
    );
  }

  Color _getStatusColor(String? status) {
    switch (status?.toLowerCase()) {
      case 'active':
        return AppTheme.errorColor;
      case 'resolved':
        return AppTheme.successColor;
      case 'pending':
        return AppTheme.warningColor;
      default:
        return AppTheme.textSecondary;
    }
  }

  IconData _contactIcon(String type) {
    switch (type) {
      case 'school':
        return Icons.school;
      case 'transport':
        return Icons.directions_bus;
      case 'police':
        return Icons.local_police;
      case 'medical':
        return Icons.local_hospital;
      case 'fire':
        return Icons.local_fire_department;
      default:
        return Icons.phone;
    }
  }

  Color _contactColor(String type) {
    switch (type) {
      case 'school':
      case 'transport':
        return const Color(0xFF3B82F6);
      case 'police':
        return const Color(0xFF6B7280);
      default:
        return const Color(0xFFEF4444);
    }
  }

  /// Gets a fresh GPS fix and opens the share sheet (WhatsApp, SMS, ...) with a
  /// maps link plus the bus and route, so the driver can send it to anyone.
  Future<void> _shareLocation(BuildContext context, WidgetRef ref) async {
    final messenger = ScaffoldMessenger.of(context);
    messenger.showSnackBar(
      const SnackBar(content: Text('Getting your location...'), duration: Duration(seconds: 2)),
    );
    final position = await ref.read(locationProvider.notifier).getCurrentPosition() ??
        ref.read(locationProvider).currentPosition;
    if (!context.mounted) return;
    messenger.hideCurrentSnackBar();
    if (position == null) {
      messenger.showSnackBar(const SnackBar(
        content: Text('Location unavailable. Turn on location and try again.'),
      ));
      return;
    }

    final driver = ref.read(authProvider).driver;
    final trip = ref.read(tripProvider).currentTrip;
    final lines = <String>[
      'GoDrop: ${driver != null ? driver.fullName : 'School bus driver'} needs help.',
      if (trip?.vehicleName != null) 'Bus: ${trip!.vehicleName}',
      if (trip?.routeName != null) 'Route: ${trip!.routeName}',
      'Location: ${ContactActions.mapsLink(position.latitude, position.longitude)}',
    ];
    await ContactActions.share(context, lines.join('\n'), subject: 'Bus location');
  }

  void _openEmergencySheet(BuildContext context, EmergencyKind kind) {
    final students =
        ref.read(tripProvider).students.where((s) => s.id > 0).toList();
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => EmergencyDetailsSheet(
        kind: kind,
        students: students,
        onSend: _sendQuickAlert,
      ),
    );
  }

  /// Sends the driver's answers; returns an error message, or null when sent.
  Future<String?> _sendQuickAlert(EmergencyReport report) async {
    final authState = ref.read(authProvider);
    final tripState = ref.read(tripProvider);
    final locationState = ref.read(locationProvider);
    final routeState = ref.read(routeProvider);

    if (authState.driver == null) {
      return 'Driver information not available. Please sign in again.';
    }

    final trip = tripState.currentTrip;
    final vehicleId = resolveEmergencyVehicleId(
      tripVehicleId: trip?.vehicleId,
      assignmentVehicleIds: routeState.assignments.map((a) => a.vehicleId),
      listedVehicleIds: routeState.vehicles
          .map((v) => v['id'])
          .whereType<int>(),
    );
    final routeId = resolveEmergencyRouteId(
      tripRouteId: trip?.routeId,
      assignmentRouteIds: routeState.assignments.map((a) => a.routeId),
      listedRouteIds: routeState.routes.map((r) => r.id),
    );
    final studentIds = tripState.students
        .map((s) => s.id)
        .where((id) => id > 0)
        .toList();
    final position = locationState.currentPosition;
    final address = locationState.currentAddress;

    final success = await ref
        .read(emergencyProvider.notifier)
        .createEmergencyAlert(
          emergencyType: report.kind.type,
          severity: report.severity,
          // Newer servers write their own specific title and description
          // from `details`; these are for older ones.
          title: report.kind.fallbackTitle(report.answers),
          description: report.kind.fallbackDescription(
            report.answers,
            delayMinutes: report.delayMinutes,
          ),
          vehicle: vehicleId,
          route: routeId,
          studentIds: studentIds.isNotEmpty ? studentIds : null,
          subjectStudentIds: report.studentIds,
          details: {
            ...report.answers,
            if (report.note.isNotEmpty) 'note': report.note,
          },
          location: position != null
              ? '${position.latitude},${position.longitude}'
              : null,
          address: address,
          affectedStudentsCount: tripState.students.length,
          estimatedDelayMinutes: report.delayMinutes,
          metadata: {
            'triggered_by': 'driver_app',
            'driver_id': authState.driver!.id,
            'trip_id': trip?.id,
          },
        );

    if (!success) {
      final error = ref.read(emergencyProvider).error;
      return 'Could not send the alert: ${error ?? 'unknown error'}. Check your connection and try again.';
    }

    try {
      await ref
          .read(notificationProvider.notifier)
          .showEmergencyNotification(
            title: '${report.kind.label} alert sent',
            body: 'The school and the parents on this trip are being notified.',
          );
    } catch (_) {
      // The alert is sent; a missing local notification is not worth failing over.
    }
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '${report.kind.label} alert sent. The school and the parents on this trip are being notified.',
          ),
          backgroundColor: AppTheme.successColor,
        ),
      );
      ref.read(emergencyProvider.notifier).loadEmergencyAlerts();
    }
    return null;
  }
}
