import 'package:go_router/go_router.dart';

/// Service for handling navigation from anywhere in the app
/// Useful for navigation from notification handlers, background services, etc.
class NavigationService {
  static GoRouter? _router;

  /// Set the router instance (called from main.dart)
  static void setRouter(GoRouter router) {
    _router = router;
  }

  /// Navigate to a route using GoRouter
  static void go(String location, {Object? extra}) {
    if (_router != null) {
      try {
        // GoRouter's go method on the instance
        _router!.go(location, extra: extra);
        print('✅ NavigationService: Navigated to $location');
      } catch (e) {
        print('❌ NavigationService: Failed to navigate to $location: $e');
      }
    } else {
      print('⚠️ NavigationService: Router not available for navigation to $location');
    }
  }

  /// Push a route on top of the current screen, so Back returns to it.
  static void push(String location, {Object? extra}) {
    final router = _router;
    if (router == null) {
      print('⚠️ NavigationService: Router not available for navigation to $location');
      return;
    }
    try {
      router.push(location, extra: extra);
    } catch (e) {
      print('❌ NavigationService: Failed to push $location: $e');
    }
  }
}
