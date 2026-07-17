import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import '../theme/app_theme.dart';
import '../services/realtime_update_service.dart';
import '../services/communication_service.dart';

class SimpleBottomNavigation extends StatefulWidget {
  final int currentIndex;
  final Function(int) onTap;

  const SimpleBottomNavigation({
    super.key,
    required this.currentIndex,
    required this.onTap,
  });

  @override
  State<SimpleBottomNavigation> createState() => _SimpleBottomNavigationState();
}

class _SimpleBottomNavigationState extends State<SimpleBottomNavigation> {
  int _unreadCount = 0;

  @override
  void initState() {
    super.initState();
    _loadUnreadCount();
    _startListeningToUpdates();
  }

  void _loadUnreadCount() async {
    try {
      final response = await CommunicationService.getUnreadCount();
      if (response.success && response.data != null) {
        final data = response.data as Map<String, dynamic>;
        final count = data['unread_count'] as int? ?? 0;
        print('📊 BottomNav: Loaded unread count: $count');
        if (mounted) {
          setState(() {
            _unreadCount = count;
          });
        }
      } else {
        print('⚠️ BottomNav: Failed to load unread count: ${response.error}');
        // Try to calculate from chat list as fallback
        _calculateUnreadFromChatList();
      }
    } catch (e) {
      print('❌ BottomNav: Error loading unread count: $e');
      // Try to calculate from chat list as fallback
      _calculateUnreadFromChatList();
    }
  }

  void _calculateUnreadFromChatList() async {
    try {
      final response = await CommunicationService.listChats();
      if (response.success && response.data != null) {
        List<dynamic> chatsData;
        if (response.data is List) {
          chatsData = response.data as List;
        } else if (response.data is Map<String, dynamic>) {
          final data = response.data as Map<String, dynamic>;
          if (data.containsKey('results')) {
            chatsData = data['results'] as List? ?? [];
          } else if (data.containsKey('data')) {
            chatsData = data['data'] as List? ?? [];
          } else {
            chatsData = [];
          }
        } else {
          chatsData = [];
        }

        int totalUnread = 0;
        for (var chatJson in chatsData) {
          if (chatJson is Map<String, dynamic>) {
            final unreadCount = chatJson['unread_count'] as int? ?? 0;
            totalUnread += unreadCount;
          }
        }

        print('📊 BottomNav: Calculated unread count from chat list: $totalUnread');
        if (mounted) {
          setState(() {
            _unreadCount = totalUnread;
          });
        }
      }
    } catch (e) {
      print('❌ BottomNav: Error calculating unread from chat list: $e');
    }
  }

  void _startListeningToUpdates() {
    // Listen to real-time unread count updates
    RealtimeUpdateService.startPolling(
      onUnreadCountUpdated: (unreadCount) {
        print('📊 BottomNav: Unread count updated: $unreadCount');
        if (mounted) {
          setState(() {
            _unreadCount = unreadCount;
          });
        }
      },
      onChatListUpdated: (updatedChats) {
        // Calculate unread count from chat list as backup
        int totalUnread = 0;
        for (var chat in updatedChats) {
          totalUnread += chat.unreadCount;
        }
        print('📊 BottomNav: Calculated unread from chat list update: $totalUnread');
        if (mounted) {
          setState(() {
            _unreadCount = totalUnread;
          });
        }
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    // Floating rounded pill, inset from the screen edges — NOT a flush
    // full-width bar — so the center FAB (added by MainShell via
    // centerDocked) visibly overlaps its top edge instead of just sitting on
    // top of a flat rectangle. No top margin/padding here: the pill's own
    // top edge must be this widget's top edge for centerDocked's alignment
    // math to land in the right place.
    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.fromLTRB(24.w, 0, 24.w, 12.h),
        child: Container(
          height: 64.h,
          padding: EdgeInsets.symmetric(horizontal: 12.w),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(32.r),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.12),
                blurRadius: 20,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              _buildNavItem(icon: Icons.home_outlined, activeIcon: Icons.home_rounded, index: 0),
              _buildNavItem(icon: Icons.calendar_month_outlined, activeIcon: Icons.calendar_month_rounded, index: 1),
              // Reserves room for the center FAB (added by MainShell) so it
              // doesn't overlap the Schedule/Students tap targets.
              SizedBox(width: 56.w),
              _buildNavItem(icon: Icons.school_outlined, activeIcon: Icons.school_rounded, index: 2),
              _buildNavItem(
                icon: Icons.chat_bubble_outline,
                activeIcon: Icons.chat_bubble,
                index: 3,
                showBadge: _unreadCount > 0,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildNavItem({
    required IconData icon,
    required IconData activeIcon,
    required int index,
    bool showBadge = false,
  }) {
    final isActive = widget.currentIndex == index;

    return GestureDetector(
      onTap: () => widget.onTap(index),
      behavior: HitTestBehavior.opaque,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          SizedBox(
            width: 24.w,
            height: 24.w,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Center(
                  child: Icon(
                    isActive ? activeIcon : icon,
                    size: 22.w,
                    color: isActive ? AppTheme.primaryColor : AppTheme.textTertiary,
                  ),
                ),
                // Red badge indicator for unread messages
                if (showBadge)
                  Positioned(
                    right: -2.w,
                    top: -2.h,
                    child: Container(
                      width: 12.w,
                      height: 12.w,
                      decoration: BoxDecoration(
                        color: Colors.red,
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.white, width: 1.5),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          SizedBox(height: 5.h),
          // Small active-tab dot instead of a text label
          Container(
            width: 4.w,
            height: 4.w,
            decoration: BoxDecoration(
              color: isActive ? AppTheme.primaryColor : Colors.transparent,
              shape: BoxShape.circle,
            ),
          ),
        ],
      ),
    );
  }
}
