import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import '../../features/splash/screens/splash_screen.dart';
import '../../features/auth/screens/login_screen.dart';
import '../../features/auth/screens/register_screen.dart';
import '../../features/auth/screens/otp_screen.dart';
import '../../features/auth/screens/forgot_password_screen.dart';
import '../../features/auth/screens/reset_password_screen.dart';
import '../../features/auth/screens/change_password_prompt_screen.dart';
import '../../features/dashboard/screens/dashboard_screen.dart';
import '../../features/trips/screens/trips_screen.dart';
import '../../features/trips/screens/trip_details_screen.dart';
import '../../features/trips/screens/route_mapping_screen.dart';
import '../../features/students/screens/students_screen.dart';
import '../../features/students/screens/student_details_screen.dart';
import '../../features/students/screens/qr_scanner_screen.dart';
import '../../features/students/screens/simple_qr_scanner_screen.dart';
import '../../features/students/screens/student_checkin_hub_screen.dart';
import '../../features/checkin/screens/stop_checkin_screen.dart';
import '../../features/notifications/screens/notifications_screen.dart';
import '../../features/communication/screens/conversations_screen.dart';
import '../../features/communication/screens/chat_screen.dart';
import '../../features/profile/screens/driver_profile_screen.dart';
import '../../features/profile/screens/edit_profile_screen.dart';
import '../../features/settings/screens/settings_screen.dart';
import '../../features/emergency/screens/emergency_screen.dart';
import '../../features/map/screens/map_screen.dart';
import '../widgets/simple_bottom_navigation.dart';
import '../providers/auth_provider.dart';
import '../../features/communication/screens/whatsapp_redirect_screen.dart';

/// Listenable that notifies when auth changes - triggers GoRouter redirect re-evaluation
final _authRefreshNotifier = ValueNotifier<int>(0);

/// Paths that do NOT require driver auth (public)
bool _isPublicPath(String path) {
  return path == '/splash' ||
      path == '/login' ||
      path.startsWith('/register') ||
      path.startsWith('/otp') ||
      path.startsWith('/forgot-password') ||
      path.startsWith('/reset-password') ||
      path.startsWith('/change-password-prompt');
}

/// Driver app paths need auth - everything except public paths
bool _requiresDriverAuth(String path) {
  return !_isPublicPath(path);
}

final appRouterProvider = Provider<GoRouter>((ref) {
  ref.listen<AuthState>(authProvider, (previous, next) {
    if (previous?.isAuthenticated == true && !next.isAuthenticated) {
      _authRefreshNotifier.value++;
    }
    // Re-evaluate redirect when auth loads (to skip splash -> dashboard).
    // Riverpod's first listener callback can pass previous == null, so we must
    // refresh when session becomes valid or the splash timer may send users to
    // /login while still unauthenticated in memory, then redirect never runs.
    //
    // Also: when previous is non-null, refresh on transition to authenticated.
    if (previous != null && next.isAuthenticated && !previous.isAuthenticated) {
      _authRefreshNotifier.value++;
    }
    if (previous == null && next.isAuthenticated && next.driver != null) {
      _authRefreshNotifier.value++;
    }
  });
  return GoRouter(
    initialLocation: '/splash',
    refreshListenable: _authRefreshNotifier,
    redirect: (context, state) {
      final auth = ref.read(authProvider);
      final path = state.uri.path;
      // Skip splash when already authenticated - go straight to dashboard
      if (path == '/splash') {
        if (auth.isAuthenticated && auth.driver != null) return '/dashboard';
      }
      // Session restored or auth finished after splash sent user to login
      if (path == '/login') {
        if (auth.isAuthenticated && auth.driver != null) return '/dashboard';
      }
      if (_requiresDriverAuth(path) &&
          (!auth.isAuthenticated || auth.driver == null)) {
        return '/login';
      }
      return null;
    },
    routes: [
      // Splash route
      GoRoute(
        path: '/splash',
        name: 'splash',
        builder: (context, state) => const SplashScreen(),
      ),
      // Auth routes
      GoRoute(
        path: '/login',
        name: 'login',
        builder: (context, state) => const LoginScreen(),
      ),
      GoRoute(
        path: '/register',
        name: 'register',
        builder: (context, state) => const RegisterScreen(),
      ),
      GoRoute(
        path: '/otp',
        name: 'otp',
        builder: (context, state) => const OtpScreen(),
      ),
      GoRoute(
        path: '/forgot-password',
        name: 'forgot-password',
        builder: (context, state) => const ForgotPasswordScreen(),
      ),
      GoRoute(
        path: '/reset-password',
        name: 'reset-password',
        builder: (context, state) => const ResetPasswordScreen(),
      ),
      GoRoute(
        path: '/change-password-prompt',
        name: 'change-password-prompt',
        builder: (context, state) => const ChangePasswordPromptScreen(),
      ),

      // Stop check-in: face scanning + the stop's roster. Full screen (outside
      // the shell) so the camera gets the whole display.
      GoRoute(
        path: '/stop-check-in',
        name: 'stop-check-in',
        builder: (context, state) {
          final authState = ref.watch(authProvider);
          if (authState.isAuthenticated && authState.driver != null) {
            return StopCheckinScreen(
              sequence: int.tryParse(state.uri.queryParameters['sequence'] ?? ''),
            );
          }
          WidgetsBinding.instance.addPostFrameCallback((_) {
            context.go('/login');
          });
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        },
      ),

      // Main app routes
      ShellRoute(
        builder: (context, state, child) => MainShell(child: child),
        routes: [
          GoRoute(
            path: '/dashboard',
            name: 'dashboard',
            builder: (context, state) {
              final authState = ref.watch(authProvider);

              // Only allow drivers - block all other users
              if (authState.isAuthenticated && authState.driver != null) {
                return const DashboardScreen();
              }
              // Block non-drivers and redirect to login
              WidgetsBinding.instance.addPostFrameCallback((_) {
                context.go('/login');
              });
              return const Scaffold(
                body: Center(child: CircularProgressIndicator()),
              );
            },
          ),
          GoRoute(
            path: '/trips',
            name: 'trips',
            builder: (context, state) {
              final authState = ref.watch(authProvider);

              // Only allow drivers - block all other users
              if (authState.isAuthenticated && authState.driver != null) {
                return const TripsScreen();
              }
              // Block non-drivers and redirect to login
              WidgetsBinding.instance.addPostFrameCallback((_) {
                context.go('/login');
              });
              return const Scaffold(
                body: Center(child: CircularProgressIndicator()),
              );
            },
          ),
          GoRoute(
            path: '/trips/details/:tripId',
            name: 'trip-details',
            builder: (context, state) {
              final authState = ref.watch(authProvider);

              // Only allow drivers - block all other users
              if (!authState.isAuthenticated || authState.driver == null) {
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  context.go('/login');
                });
                return const Scaffold(
                  body: Center(child: CircularProgressIndicator()),
                );
              }

              final tripIdParam = state.pathParameters['tripId'];
              if (tripIdParam == null) {
                return const Scaffold(
                  body: Center(child: Text('Invalid trip ID')),
                );
              }
              final tripId = int.tryParse(tripIdParam);
              if (tripId == null) {
                return const Scaffold(
                  body: Center(child: Text('Invalid trip ID format')),
                );
              }
              return TripDetailsScreen(tripId: tripId);
            },
          ),
          GoRoute(
            path: '/trips/route-map/:tripId',
            name: 'route-map',
            builder: (context, state) {
              final authState = ref.watch(authProvider);

              // Only allow drivers - block all other users
              if (!authState.isAuthenticated || authState.driver == null) {
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  context.go('/login');
                });
                return const Scaffold(
                  body: Center(child: CircularProgressIndicator()),
                );
              }

              final tripIdParam = state.pathParameters['tripId'];
              if (tripIdParam == null) {
                return const Scaffold(
                  body: Center(child: Text('Invalid trip ID')),
                );
              }
              final tripId = int.tryParse(tripIdParam);
              if (tripId == null) {
                return const Scaffold(
                  body: Center(child: Text('Invalid trip ID format')),
                );
              }
              return RouteMappingScreen(tripId: tripId);
            },
          ),
          GoRoute(
            path: '/students',
            name: 'students',
            builder: (context, state) {
              final authState = ref.watch(authProvider);

              // Only allow drivers - block all other users
              if (authState.isAuthenticated && authState.driver != null) {
                return const StudentsScreen();
              }
              // Block non-drivers and redirect to login
              WidgetsBinding.instance.addPostFrameCallback((_) {
                context.go('/login');
              });
              return const Scaffold(
                body: Center(child: CircularProgressIndicator()),
              );
            },
          ),
          GoRoute(
            path: '/students/qr-scanner',
            name: 'qr-scanner',
            builder: (context, state) {
              final authState = ref.watch(authProvider);

              // Only allow drivers - block all other users
              if (authState.isAuthenticated && authState.driver != null) {
                return QRScannerScreen(
                  initialIsPickup: state.uri.queryParameters['mode'] != 'dropoff',
                );
              }
              // Block non-drivers and redirect to login
              WidgetsBinding.instance.addPostFrameCallback((_) {
                context.go('/login');
              });
              return const Scaffold(
                body: Center(child: CircularProgressIndicator()),
              );
            },
          ),
          GoRoute(
            path: '/students/simple-qr-scanner',
            name: 'simple-qr-scanner',
            builder: (context, state) {
              final authState = ref.watch(authProvider);

              // Only allow drivers - block all other users
              if (authState.isAuthenticated && authState.driver != null) {
                return SimpleQRScannerScreen(
                  initialIsPickup: state.uri.queryParameters['mode'] != 'dropoff',
                );
              }
              // Block non-drivers and redirect to login
              WidgetsBinding.instance.addPostFrameCallback((_) {
                context.go('/login');
              });
              return const Scaffold(
                body: Center(child: CircularProgressIndicator()),
              );
            },
          ),
          GoRoute(
            path: '/students/check-in',
            name: 'student-check-in-hub',
            builder: (context, state) {
              final authState = ref.watch(authProvider);
              if (authState.isAuthenticated && authState.driver != null) {
                return StudentCheckinHubScreen(
                  initialIsPickup: state.uri.queryParameters['mode'] != 'dropoff',
                  initialStudentId:
                      int.tryParse(state.uri.queryParameters['studentId'] ?? ''),
                );
              }
              WidgetsBinding.instance.addPostFrameCallback((_) {
                context.go('/login');
              });
              return const Scaffold(
                body: Center(child: CircularProgressIndicator()),
              );
            },
          ),
          GoRoute(
            path: '/students/:studentId',
            name: 'student-details',
            builder: (context, state) {
              final authState = ref.watch(authProvider);

              // Only allow drivers - block all other users
              if (!authState.isAuthenticated || authState.driver == null) {
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  context.go('/login');
                });
                return const Scaffold(
                  body: Center(child: CircularProgressIndicator()),
                );
              }

              final studentIdParam = state.pathParameters['studentId'];
              if (studentIdParam == null) {
                return const Scaffold(
                  body: Center(child: Text('Invalid student ID')),
                );
              }
              final studentId = int.tryParse(studentIdParam);
              if (studentId == null) {
                return const Scaffold(
                  body: Center(child: Text('Invalid student ID format')),
                );
              }
              return StudentDetailsScreen(studentId: studentId);
            },
          ),
          GoRoute(
            path: '/map',
            name: 'map',
            builder: (context, state) {
              final authState = ref.watch(authProvider);

              // Only allow drivers - block all other users
              if (authState.isAuthenticated && authState.driver != null) {
                return const MapScreen();
              }
              // Block non-drivers and redirect to login
              WidgetsBinding.instance.addPostFrameCallback((_) {
                context.go('/login');
              });
              return const Scaffold(
                body: Center(child: CircularProgressIndicator()),
              );
            },
          ),
          GoRoute(
            path: '/notifications',
            name: 'notifications',
            builder: (context, state) {
              final authState = ref.watch(authProvider);

              // Only allow drivers - block all other users
              if (authState.isAuthenticated && authState.driver != null) {
                return const NotificationsScreen();
              }
              // Block non-drivers and redirect to login
              WidgetsBinding.instance.addPostFrameCallback((_) {
                context.go('/login');
              });
              return const Scaffold(
                body: Center(child: CircularProgressIndicator()),
              );
            },
          ),
          GoRoute(
            path: '/conversations',
            name: 'conversations',
            builder: (context, state) {
              final authState = ref.watch(authProvider);

              // Only allow drivers - block all other users
              if (authState.isAuthenticated && authState.driver != null) {
                return const ConversationsScreen();
              }
              // Block non-drivers and redirect to login
              WidgetsBinding.instance.addPostFrameCallback((_) {
                context.go('/login');
              });
              return const Scaffold(
                body: Center(child: CircularProgressIndicator()),
              );
            },
          ),
          GoRoute(
            path: '/conversations/chat/:conversationId',
            name: 'chat',
            builder: (context, state) {
              final authState = ref.watch(authProvider);

              // Only allow drivers - block all other users
              if (!authState.isAuthenticated || authState.driver == null) {
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  context.go('/login');
                });
                return const Scaffold(
                  body: Center(child: CircularProgressIndicator()),
                );
              }

              final conversationData = state.extra as Map<String, dynamic>;
              return ChatScreen(conversation: conversationData['conversation']);
            },
          ),
          GoRoute(
            path: '/conversations/whatsapp-redirect',
            name: 'whatsapp-redirect',
            builder: (context, state) {
              final authState = ref.watch(authProvider);

              // Only allow drivers - block all other users
              if (!authState.isAuthenticated || authState.driver == null) {
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  context.go('/login');
                });
                return const Scaffold(
                  body: Center(child: CircularProgressIndicator()),
                );
              }

              final extra = state.extra as Map<String, dynamic>;
              return WhatsAppRedirectScreen(
                contactName: extra['contactName'] as String,
                contactType: extra['contactType'] as String,
                phoneNumber: extra['phoneNumber'] as String?,
              );
            },
          ),
          GoRoute(
            path: '/emergency',
            name: 'emergency',
            builder: (context, state) {
              final authState = ref.watch(authProvider);

              // Only allow drivers - block all other users
              if (authState.isAuthenticated && authState.driver != null) {
                return const EmergencyScreen();
              }
              // Block non-drivers and redirect to login
              WidgetsBinding.instance.addPostFrameCallback((_) {
                context.go('/login');
              });
              return const Scaffold(
                body: Center(child: CircularProgressIndicator()),
              );
            },
          ),
          GoRoute(
            path: '/profile',
            name: 'profile',
            builder: (context, state) {
              final authState = ref.watch(authProvider);

              // Only allow drivers - block all other users
              if (authState.isAuthenticated && authState.driver != null) {
                return const DriverProfileScreen();
              }
              // Block non-drivers and redirect to login
              WidgetsBinding.instance.addPostFrameCallback((_) {
                context.go('/login');
              });
              return const Scaffold(
                body: Center(child: CircularProgressIndicator()),
              );
            },
            routes: [
              GoRoute(
                path: 'edit',
                name: 'edit-profile',
                builder: (context, state) {
                  final authState = ref.watch(authProvider);
                  if (authState.isAuthenticated && authState.driver != null) {
                    return const EditProfileScreen();
                  }
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    context.go('/profile');
                  });
                  return const Scaffold(
                    body: Center(child: CircularProgressIndicator()),
                  );
                },
              ),
            ],
          ),
          GoRoute(
            path: '/settings',
            name: 'settings',
            builder: (context, state) {
              final authState = ref.watch(authProvider);

              // Only allow drivers - block all other users
              if (authState.isAuthenticated && authState.driver != null) {
                return const SettingsScreen();
              }
              // Block non-drivers and redirect to login
              WidgetsBinding.instance.addPostFrameCallback((_) {
                context.go('/login');
              });
              return const Scaffold(
                body: Center(child: CircularProgressIndicator()),
              );
            },
            routes: [
              GoRoute(
                path: 'change-password',
                name: 'settings-change-password',
                builder: (context, state) =>
                    const ChangePasswordPromptScreen(fromSettings: true),
              ),
            ],
          ),
        ],
      ),

    ],
  );
});

class MainShell extends ConsumerWidget {
  final Widget child;

  const MainShell({super.key, required this.child});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final authState = ref.watch(authProvider);

    // Only allow drivers - block all other users including parents
    if (!authState.isAuthenticated || authState.driver == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        context.go('/login');
      });
      return const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      );
    }

    return Scaffold(
      extendBody: true,
      body: child,
      bottomNavigationBar: SimpleBottomNavigation(
        currentIndex: _getCurrentIndex(context),
        onTap: (index) => _onTap(context, index),
      ),
      // Replaces the old "Map" tab: a persistent center-docked button,
      // raised half above the bar between Schedule and Students, open from
      // every tab — the common ride-hailing/delivery-app nav pattern.
      floatingActionButton: Transform.translate(
        // Nudges the button down further from centerDocked's default
        // straddle-the-bar position, so more of it sits inside the pill.
        offset: Offset(0, 14.h),
        child: Tooltip(
          message: 'Open map',
          child: Container(
            width: 48.w,
            height: 48.w,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFF0052CC).withValues(alpha: 0.3),
                  blurRadius: 20,
                  offset: const Offset(0, 8),
                ),
              ],
            ),
            child: FloatingActionButton(
              onPressed: () => context.go('/map'),
              backgroundColor: const Color(0xFF0052CC),
              shape: const CircleBorder(),
              child: Icon(Icons.location_on, color: Colors.white, size: 20.w),
            ),
          ),
        ),
      ),
      floatingActionButtonLocation: FloatingActionButtonLocation.centerDocked,
    );
  }

  int _getCurrentIndex(BuildContext context) {
    final location = GoRouterState.of(context).uri.path;
    if (location.startsWith('/dashboard')) return 0;
    if (location.startsWith('/trips')) return 1;
    if (location.startsWith('/students')) return 2;
    if (location.startsWith('/conversations')) return 3;
    return -1;
  }

  void _onTap(BuildContext context, int index) {
    switch (index) {
      case 0:
        context.go('/dashboard');
        break;
      case 1:
        context.go('/trips');
        break;
      case 2:
        context.go('/students');
        break;
      case 3:
        context.go('/conversations');
        break;
    }
  }
}

class AppRouter {
  static GoRouter router(WidgetRef ref) => ref.read(appRouterProvider);
}
