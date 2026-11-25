import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:geolocator/geolocator.dart';
import 'package:firebase_messaging/firebase_messaging.dart';

import 'core/theme/app_theme.dart';
import 'core/router/app_router.dart';
import 'core/config/app_config.dart';
import 'core/providers/auth_provider.dart';
import 'core/providers/trip_provider.dart';
import 'core/services/storage_service.dart';
import 'core/services/api_service.dart';
import 'core/services/app_startup.dart';
import 'core/app_guard.dart';
import 'core/services/firebase_notification_service.dart';
import 'core/services/navigation_service.dart';
import 'core/services/vehicle_movement_simulator.dart';
import 'core/services/background_location_service.dart';
import 'core/services/location_service_resolver.dart';
import 'core/widgets/system_back_button_handler.dart';

void main() => runGuarded(() async {
  final sinceMain = Stopwatch()..start();
  WidgetsFlutterBinding.ensureInitialized();

  // Registered before Firebase starts; it only runs when a message arrives in the background.
  FirebaseMessaging.onBackgroundMessage(firebaseMessagingBackgroundHandler);

  // Only what the first screen needs: storage (the session is restored from it) and the HTTP
  // client. Firebase, FCM (with its push-token request), a second push SDK, background-location
  // setup and the permission dialogs used to run here, so a slow network or an open dialog meant
  // a blank screen; they now start after the first frame (see AppStartup).
  await Hive.initFlutter();
  await StorageService.init();
  await ApiService.init();

  runApp(const ProviderScope(child: GoDropApp()));
  AppStartup.begin(sinceMain);
});

class GoDropApp extends ConsumerStatefulWidget {
  const GoDropApp({super.key});

  @override
  ConsumerState<GoDropApp> createState() => _GoDropAppState();
}

class _GoDropAppState extends ConsumerState<GoDropApp>
    with WidgetsBindingObserver {
  Timer? _statusCheckTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _startStatusCheckIfAuthenticated();
    _registerSuspensionCallback();
    // A restored session is already signed in, so the sign-in listener won't fire for it.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && ref.read(authProvider).isAuthenticated) {
        unawaited(AppStartup.askForLocation());
      }
    });
    if (AppConfig.useSimulatedVehicleMotion) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        VehicleMovementSimulator.attach(ref);
      });
    }
  }

  void _registerSuspensionCallback() {
    ApiService.setSuspensionCallback((message) {
      if (!mounted) return;
      ref.read(authProvider.notifier).logout(suspensionError: message);
    });
    // The server refusing the refresh token is the one other way a session ends
    // on its own (revoked or expired). Network trouble never gets here.
    ApiService.setSessionRejectedCallback(() {
      if (!mounted) return;
      ref.read(authProvider.notifier).onSessionRejected();
    });
  }

  @override
  void dispose() {
    VehicleMovementSimulator.detach();
    _statusCheckTimer?.cancel();
    _statusCheckTimer = null;
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  void _startStatusCheckIfAuthenticated() {
    _statusCheckTimer?.cancel();
    final authState = ref.read(authProvider);
    if (authState.isAuthenticated && authState.driver != null) {
      // One-time background check on start - no periodic timer to avoid app refresh
      // Suspension is also detected by API interceptor on 401/403
      ref.read(authProvider.notifier).refreshDriverProfileInBackground();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);
    BackgroundLocationService.handleAppLifecycleChange(state.name);
    if (state == AppLifecycleState.resumed) {
      // Returning after a long background stint: renew the access token before
      // anything below tries to use it, so the driver never sees a failed load.
      unawaited(ApiService.ensureFreshSession());
      _startStatusCheckIfAuthenticated();
      final tripState = ref.read(tripProvider);
      if (tripState.currentTrip != null) {
        unawaited(BackgroundLocationService.stopBackgroundTracking());
        ref.read(tripProvider.notifier).resumeForegroundLiveLocation();
      }
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached ||
        state == AppLifecycleState.hidden) {
      _statusCheckTimer?.cancel();
      _statusCheckTimer = null;
      final tripState = ref.read(tripProvider);
      if (tripState.currentTrip != null) {
        ref.read(tripProvider.notifier).pauseForegroundLiveLocation();
        unawaited(
          BackgroundLocationService.startBackgroundTracking(
            onLocationUpdate: (Position position) {
              final activeTrip = ref.read(tripProvider).currentTrip;
              if (activeTrip?.isActive == true) {
                unawaited(
                  ref.read(tripProvider.notifier).postLiveLocationIfDue(
                    position,
                  ),
                );
              }
              unawaited(LocationServiceResolver.injectSimulatedGps(position));
            },
            onLocationError:
                (error) => print('❌ Background location lifecycle error: $error'),
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<AuthState>(authProvider, (previous, next) {
      if (!next.isAuthenticated) {
        _statusCheckTimer?.cancel();
        _statusCheckTimer = null;
        // Redirect to login only when transitioning from authenticated (suspension/logout)
        if (previous?.isAuthenticated == true) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!context.mounted) return;
            ref.read(appRouterProvider).go('/login');
          });
        }
      } else if (next.isAuthenticated &&
          next.driver != null &&
          previous?.isAuthenticated != true) {
        unawaited(AppStartup.askForLocation());
        // The token is also registered when FCM starts, but that is usually before sign-in,
        // when the server refuses it. Register again now that the driver is signed in.
        unawaited(FirebaseNotificationService.registerCurrentToken());
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          if (AppConfig.seedTestActiveTrip) {
            unawaited(
              ref.read(tripProvider.notifier).seedTestActiveTripIfEnabled(),
            );
          } else {
            unawaited(ref.read(tripProvider.notifier).clearMockTestData());
          }
        });
      }
    });
    return ScreenUtilInit(
      designSize: const Size(375, 812), // iPhone X design size
      minTextAdapt: true,
      splitScreenMode: true,
      builder: (context, child) {
        final router = ref.watch(appRouterProvider);
        // Store router reference for navigation service
        NavigationService.setRouter(router);
        
        return MaterialApp.router(
          title: 'ScholaTransit Driver',
          debugShowCheckedModeBanner: false,
          theme: AppTheme.lightTheme,
          darkTheme: AppTheme.darkTheme,
          themeMode: ThemeMode.system,
          routerConfig: router,
          builder: (context, child) {
            return SystemBackButtonHandler(
              child: MediaQuery(
                data: MediaQuery.of(context).copyWith(
                  textScaler: TextScaler.linear(1.0), // Disable text scaling
                ),
                child: child!,
              ),
            );
          },
        );
      },
    );
  }
}
