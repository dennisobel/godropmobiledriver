import 'dart:async';

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../../../core/models/trip_stop_model.dart';
import '../../../core/providers/trip_stops_provider.dart';
import '../../../core/theme/app_theme.dart';
import '../models/face_capture.dart';
import '../providers/stop_checkin_provider.dart';
import '../services/face_capture_pipeline.dart';
import '../widgets/capture_tray.dart';
import '../widgets/face_scanner_view.dart';
import '../widgets/stop_roster.dart';
import '../widgets/student_avatar.dart';

/// Check students in or out at one stop.
///
/// Face scanning is the default: the driver (or a chaperone holding the
/// driver's phone) points the camera at children as they step on or off, and
/// each face is captured and identified in the background while the next child
/// is already in view. The List tab is the manual fallback: this stop's
/// remaining students, A–Z and searchable.
class StopCheckinScreen extends ConsumerStatefulWidget {
  const StopCheckinScreen({super.key, this.sequence});

  /// Trip stop sequence to check in at; defaults to the trip's next stop.
  final int? sequence;

  @override
  ConsumerState<StopCheckinScreen> createState() => _StopCheckinScreenState();
}

class _StopCheckinScreenState extends ConsumerState<StopCheckinScreen>
    with WidgetsBindingObserver, SingleTickerProviderStateMixin {
  static final bool _scannerSupported =
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  late final TabController _tabs =
      TabController(length: 2, vsync: this, initialIndex: _scannerSupported ? 0 : 1);

  FaceCapturePipeline? _pipeline;
  List<CameraDescription> _cameras = const [];
  int? _cameraIndex;
  bool _starting = false;
  bool _torch = false;
  String? _cameraProblem;
  bool _openSettingsForCamera = false;
  int? _tripStopId;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
    WakelockPlus.enable();
    _tabs.addListener(_onTabChanged);
    if (_scannerSupported) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _startCamera());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _tabs.removeListener(_onTabChanged);
    _tabs.dispose();
    unawaited(_pipeline?.dispose());
    WakelockPlus.disable();
    SystemChrome.setPreferredOrientations([]);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!_scannerSupported) return;
    if (state == AppLifecycleState.inactive || state == AppLifecycleState.paused) {
      _stopCamera();
    } else if (state == AppLifecycleState.resumed && _tabs.index == 0) {
      _startCamera();
    }
  }

  void _onTabChanged() {
    if (_tabs.indexIsChanging) return;
    // The camera keeps its preview but stops analysing while on the list.
    _pipeline?.paused = _tabs.index != 0;
    if (_tabs.index == 0 && _pipeline == null && _scannerSupported) _startCamera();
    setState(() {});
  }

  Future<void> _startCamera() async {
    if (_starting || _pipeline != null || !mounted) return;
    _starting = true;
    try {
      final permission = await Permission.camera.request();
      if (!mounted) return;
      if (!permission.isGranted) {
        setState(() {
          _cameraProblem = 'Allow camera access to scan faces.';
          _openSettingsForCamera = permission.isPermanentlyDenied;
        });
        return;
      }
      if (_cameras.isEmpty) _cameras = await availableCameras();
      if (_cameras.isEmpty) {
        setState(() => _cameraProblem = 'No camera found on this phone.');
        return;
      }
      _cameraIndex ??= () {
        final back = _cameras.indexWhere((c) => c.lensDirection == CameraLensDirection.back);
        return back >= 0 ? back : 0;
      }();
      final pipeline = FaceCapturePipeline(onCapture: _onCapture);
      await pipeline.start(_cameras[_cameraIndex!]);
      if (!mounted) {
        await pipeline.dispose();
        return;
      }
      pipeline.paused = _tabs.index != 0;
      setState(() {
        _pipeline = pipeline;
        _cameraProblem = null;
      });
    } on CameraException catch (e) {
      if (mounted) setState(() => _cameraProblem = 'The camera could not start (${e.code}).');
    } finally {
      _starting = false;
    }
  }

  Future<void> _stopCamera() async {
    final pipeline = _pipeline;
    _pipeline = null;
    _torch = false;
    if (mounted) setState(() {});
    await pipeline?.dispose();
  }

  Future<void> _switchCamera() async {
    if (_cameras.length < 2) return;
    _cameraIndex = ((_cameraIndex ?? 0) + 1) % _cameras.length;
    await _stopCamera();
    await _startCamera();
  }

  Future<void> _toggleTorch() async {
    final pipeline = _pipeline;
    if (pipeline == null) return;
    setState(() => _torch = !_torch);
    await pipeline.setTorch(_torch);
  }

  void _onCapture(FaceCaptureEvent event) {
    final id = _tripStopId;
    if (id == null || !mounted) return;
    ref.read(stopCheckinProvider(id).notifier).addCapture(event);
  }

  void _onResult(FaceCapture capture) {
    switch (capture.status) {
      case CaptureStatus.matched:
        HapticFeedback.mediumImpact();
        SystemSound.play(SystemSoundType.click);
      case CaptureStatus.already:
        HapticFeedback.selectionClick();
      case CaptureStatus.ambiguous:
        HapticFeedback.heavyImpact();
      case CaptureStatus.unknown:
      case CaptureStatus.noFace:
        // They may face the camera properly in a moment: allow one more try.
        _pipeline?.allowRetry(capture.trackingId);
      default:
        break;
    }
  }

  // ---------------------------------------------------------------- actions

  StopCheckinNotifier get _notifier => ref.read(stopCheckinProvider(_tripStopId!).notifier);

  String _verb(bool pickup) => pickup ? 'in' : 'out';

  void _toast(String message, {SnackBarAction? action}) {
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(SnackBar(content: Text(message), action: action, duration: const Duration(seconds: 4)));
  }

  Future<void> _checkInManually(TripStopStudent student) async {
    final result = await _notifier.checkInManually(student);
    if (!mounted) return;
    final first = student.name.split(' ').first;
    if (!result.ok) {
      _toast(result.error!);
      return;
    }
    HapticFeedback.mediumImpact();
    if (result.alreadyRecorded) {
      _toast('$first was already checked ${_verb(student.isPickup)}');
      return;
    }
    final sessionId = result.sessionId;
    _toast(
      '$first checked ${_verb(student.isPickup)}',
      action: sessionId == null
          ? null
          : SnackBarAction(
              label: 'Undo',
              onPressed: () async {
                final error = await _notifier.undoManual(student, sessionId);
                if (error != null && mounted) _toast(error);
              },
            ),
    );
  }

  Future<void> _confirmManual(TripStopStudent student) async {
    final confirmed = await showModalBottomSheet<bool>(
      context: context,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20.r))),
      builder: (context) => Padding(
        padding: EdgeInsets.fromLTRB(20.w, 20.h, 20.w, 28.h),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            StudentAvatar(
              studentId: student.id,
              name: student.name,
              showPhoto: student.faceEnrolled,
              size: 96.w,
            ),
            SizedBox(height: 12.h),
            Text(student.name, style: GoogleFonts.poppins(fontSize: 18.sp, fontWeight: FontWeight.w700)),
            Text(
              'Check ${_verb(student.isPickup)} without a face scan?',
              style: GoogleFonts.poppins(fontSize: 13.sp, color: AppTheme.textSecondary),
            ),
            SizedBox(height: 16.h),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: Text('Check ${_verb(student.isPickup)}'),
              ),
            ),
          ],
        ),
      ),
    );
    if (confirmed == true) await _checkInManually(student);
  }

  Future<void> _onCaptureTap(
    FaceCapture capture,
    List<TripStopStudent> atStop,
    List<TripStopStudent> onTrip,
  ) async {
    final student = capture.student;
    if (capture.status == CaptureStatus.matched || capture.status == CaptureStatus.already) {
      final choice = await _matchedSheet(capture);
      if (choice == 'undo') {
        final error = await _notifier.undo(capture.id);
        if (error != null && mounted) _toast(error);
      } else if (choice == 'reassign' && mounted) {
        await _pickAndAssign(capture, atStop, onTrip, title: 'Not ${student?.firstName}? Who is it?');
      }
      return;
    }
    if (capture.status == CaptureStatus.ambiguous && capture.candidates.isNotEmpty) {
      final picked = await _candidatesSheet(capture, atStop, onTrip);
      if (picked != null) await _assign(capture, picked);
      return;
    }
    await _pickAndAssign(capture, atStop, onTrip, title: 'Who is this?');
  }

  Future<void> _pickAndAssign(
    FaceCapture capture,
    List<TripStopStudent> atStop,
    List<TripStopStudent> onTrip, {
    required String title,
  }) async {
    final picked = await showStudentPicker(context, title: title, atStop: atStop, onTrip: onTrip);
    if (picked != null) await _assign(capture, picked);
  }

  Future<void> _assign(FaceCapture capture, TripStopStudent student) async {
    final error = await _notifier.assign(capture.id, student);
    if (!mounted) return;
    if (error != null) {
      _toast(error);
    } else {
      HapticFeedback.mediumImpact();
    }
  }

  Future<String?> _matchedSheet(FaceCapture capture) {
    final student = capture.student;
    final pickup = capture.checkinType != 'dropoff';
    return showModalBottomSheet<String>(
      context: context,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20.r))),
      builder: (context) => Padding(
        padding: EdgeInsets.fromLTRB(20.w, 20.h, 20.w, 28.h),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(16.r),
              child: Image.memory(capture.jpeg, width: 120.w, height: 120.w, fit: BoxFit.cover),
            ),
            SizedBox(height: 12.h),
            Text(
              student?.name ?? 'Student',
              style: GoogleFonts.poppins(fontSize: 18.sp, fontWeight: FontWeight.w700),
            ),
            Text(
              capture.status == CaptureStatus.already
                  ? 'Was already checked ${_verb(pickup)}'
                  : 'Checked ${_verb(pickup)} by face scan',
              style: GoogleFonts.poppins(fontSize: 13.sp, color: AppTheme.textSecondary),
            ),
            SizedBox(height: 16.h),
            if (capture.status == CaptureStatus.matched)
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: () => Navigator.pop(context, 'undo'),
                  icon: const Icon(Icons.undo),
                  label: const Text('Undo'),
                  style: OutlinedButton.styleFrom(foregroundColor: AppTheme.errorColor),
                ),
              ),
            SizedBox(
              width: double.infinity,
              child: TextButton(
                onPressed: () => Navigator.pop(context, 'reassign'),
                child: Text('Not ${student?.firstName ?? 'them'}? Choose the right child'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<TripStopStudent?> _candidatesSheet(
    FaceCapture capture,
    List<TripStopStudent> atStop,
    List<TripStopStudent> onTrip,
  ) {
    final everyone = {for (final s in [...onTrip, ...atStop]) s.id: s};
    final stops = ref.read(tripStopsProvider).stops;
    TripStopStudent studentFor(CaptureStudent c) {
      final known = everyone[c.id];
      if (known != null) return known;
      for (final stop in stops) {
        for (final s in stop.students) {
          if (s.id == c.id) return s;
        }
      }
      return TripStopStudent(id: c.id, name: c.name);
    }

    return showModalBottomSheet<TripStopStudent>(
      context: context,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20.r))),
      builder: (context) => Padding(
        padding: EdgeInsets.fromLTRB(20.w, 20.h, 20.w, 28.h),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(16.r),
                child: Image.memory(capture.jpeg, width: 110.w, height: 110.w, fit: BoxFit.cover),
              ),
            ),
            SizedBox(height: 12.h),
            Text(
              'Who is this?',
              textAlign: TextAlign.center,
              style: GoogleFonts.poppins(fontSize: 18.sp, fontWeight: FontWeight.w700),
            ),
            SizedBox(height: 12.h),
            for (final c in capture.candidates)
              Padding(
                padding: EdgeInsets.only(bottom: 8.h),
                child: StudentRow(
                  student: studentFor(c),
                  onTap: () => Navigator.pop(context, studentFor(c)),
                ),
              ),
            TextButton(
              onPressed: () async {
                final picked = await showStudentPicker(
                  context,
                  title: 'Who is this?',
                  atStop: atStop,
                  onTrip: onTrip,
                );
                if (context.mounted) Navigator.pop(context, picked);
              },
              child: const Text('Someone else'),
            ),
          ],
        ),
      ),
    );
  }

  // ------------------------------------------------------------------- build

  TripStop? _resolveStop(TripStopsState stops) {
    if (widget.sequence != null) {
      for (final s in stops.stops) {
        if (s.sequence == widget.sequence) return s;
      }
    }
    return stops.nextStop;
  }

  @override
  Widget build(BuildContext context) {
    final stopsState = ref.watch(tripStopsProvider);
    final stop = _resolveStop(stopsState);
    if (stop == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Check in')),
        body: Center(
          child: Padding(
            padding: EdgeInsets.all(32.w),
            child: Text(
              stopsState.isLoading ? 'Loading stops…' : 'No stop to check in at. Start a trip first.',
              textAlign: TextAlign.center,
              style: GoogleFonts.poppins(fontSize: 14.sp, color: AppTheme.textSecondary),
            ),
          ),
        ),
      );
    }

    _tripStopId = stop.tripStopId;
    final state = ref.watch(stopCheckinProvider(stop.tripStopId));
    ref.read(stopCheckinProvider(stop.tripStopId).notifier).onResult = _onResult;

    final pickup = stop.isPickupPhase;
    final mode = pickup ? 'pickup' : 'dropoff';
    final atStop = remainingAtStop(stop, state);
    final onTrip = remainingOnTrip(stopsState.stops, mode, state);
    final total = stop.students.length;
    final done = total - atStop.length;

    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        titleSpacing: 0,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              stop.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.poppins(fontSize: 16.sp, fontWeight: FontWeight.w700),
            ),
            Text(
              '${pickup ? 'Boarding' : 'Getting off'} · $done of $total checked ${_verb(pickup)}',
              style: GoogleFonts.poppins(fontSize: 12.sp, color: Colors.white70),
            ),
          ],
        ),
        actions: [
          PopupMenuButton<String>(
            onSelected: (_) => context.push('/students/check-in?mode=$mode'),
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'qr', child: Text('Use QR or PIN instead')),
            ],
          ),
        ],
        bottom: TabBar(
          controller: _tabs,
          labelColor: Colors.white,
          unselectedLabelColor: Colors.white60,
          indicatorColor: Colors.white,
          labelStyle: GoogleFonts.poppins(fontWeight: FontWeight.w600),
          tabs: [
            const Tab(icon: Icon(Icons.face), text: 'Scan faces'),
            Tab(icon: const Icon(Icons.list_alt), text: 'List (${atStop.length})'),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabs,
        // No swiping: a hand holding the phone up shouldn't change tabs.
        physics: const NeverScrollableScrollPhysics(),
        children: [
          _scanTab(state, atStop, onTrip, pickup),
          StopRosterList(
            atStop: atStop,
            onTrip: onTrip,
            stopName: stop.name,
            onCheckIn: _checkInManually,
          ),
        ],
      ),
    );
  }

  Widget _scanTab(
    StopCheckinState state,
    List<TripStopStudent> atStop,
    List<TripStopStudent> onTrip,
    bool pickup,
  ) {
    final notifier = ref.read(stopCheckinProvider(_tripStopId!).notifier);
    final pipeline = _pipeline;
    return ColoredBox(
      color: Colors.black,
      child: Column(
        children: [
          Expanded(
            child: Stack(
              children: [
                Positioned.fill(
                  child: pipeline != null
                      ? FaceScannerView(
                          pipeline: pipeline,
                          badgeForTrack: (id) => badgeFor(notifier.latestForTrack(id)),
                        )
                      : _cameraPlaceholder(),
                ),
                if (state.serviceDown)
                  Positioned(
                    left: 12.w,
                    right: 12.w,
                    top: 12.h,
                    child: _banner(
                      'Face recognition is offline. Tap a captured face to choose the child, or use the List tab.',
                      AppTheme.errorColor,
                    ),
                  ),
                if (pipeline != null)
                  Positioned(
                    right: 12.w,
                    bottom: 12.h,
                    child: Column(
                      children: [
                        _roundButton(
                          icon: _torch ? Icons.flashlight_on : Icons.flashlight_off,
                          tooltip: 'Torch',
                          onTap: _toggleTorch,
                        ),
                        if (_cameras.length > 1) ...[
                          SizedBox(height: 10.h),
                          _roundButton(
                            icon: Icons.cameraswitch,
                            tooltip: 'Switch camera',
                            onTap: _switchCamera,
                          ),
                        ],
                      ],
                    ),
                  ),
              ],
            ),
          ),
          SizedBox(
            height: 104.h,
            child: CaptureTray(
              captures: state.captures,
              onTap: (c) => _onCaptureTap(c, atStop, onTrip),
            ),
          ),
          _expectedStrip(atStop, pickup),
        ],
      ),
    );
  }

  Widget _expectedStrip(List<TripStopStudent> atStop, bool pickup) {
    return Container(
      width: double.infinity,
      color: const Color(0xFF111827),
      padding: EdgeInsets.fromLTRB(12.w, 10.h, 12.w, 10.h + MediaQuery.paddingOf(context).bottom),
      child: atStop.isEmpty
          ? Row(
              children: [
                const Icon(Icons.task_alt, color: Color(0xFF16A34A)),
                SizedBox(width: 8.w),
                Expanded(
                  child: Text(
                    'Everyone here is checked ${_verb(pickup)}.',
                    style: GoogleFonts.poppins(color: Colors.white, fontWeight: FontWeight.w600),
                  ),
                ),
                FilledButton(
                  onPressed: () => context.pop(),
                  child: const Text('Done'),
                ),
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Still expected (${atStop.length}). Tap to check ${_verb(pickup)} by hand',
                  style: GoogleFonts.poppins(fontSize: 11.sp, color: Colors.white70),
                ),
                SizedBox(height: 6.h),
                SizedBox(
                  height: 40.h,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: atStop.length,
                    separatorBuilder: (_, _) => SizedBox(width: 8.w),
                    itemBuilder: (context, i) {
                      final s = atStop[i];
                      return ActionChip(
                        avatar: StudentAvatar(
                          studentId: s.id,
                          name: s.name,
                          showPhoto: s.faceEnrolled,
                          size: 24.w,
                        ),
                        label: Text(s.name.split(' ').first),
                        onPressed: () => _confirmManual(s),
                      );
                    },
                  ),
                ),
              ],
            ),
    );
  }

  Widget _cameraPlaceholder() {
    if (!_scannerSupported) {
      return _cameraMessage('Face scanning is available on Android phones. Use the List tab.');
    }
    final problem = _cameraProblem;
    if (problem == null) {
      return const Center(child: CircularProgressIndicator(color: Colors.white));
    }
    return _cameraMessage(
      problem,
      action: _openSettingsForCamera
          ? TextButton(onPressed: openAppSettings, child: const Text('Open settings'))
          : TextButton(onPressed: _startCamera, child: const Text('Try again')),
    );
  }

  Widget _cameraMessage(String text, {Widget? action}) {
    return Center(
      child: Padding(
        padding: EdgeInsets.all(28.w),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.no_photography, color: Colors.white54, size: 44.w),
            SizedBox(height: 12.h),
            Text(
              text,
              textAlign: TextAlign.center,
              style: GoogleFonts.poppins(color: Colors.white, fontSize: 14.sp),
            ),
            ?action,
            TextButton(onPressed: () => _tabs.animateTo(1), child: const Text('Use the list')),
          ],
        ),
      ),
    );
  }

  Widget _banner(String text, Color color) {
    return Container(
      padding: EdgeInsets.all(10.w),
      decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(10.r)),
      child: Text(
        text,
        style: GoogleFonts.poppins(color: Colors.white, fontSize: 12.sp, fontWeight: FontWeight.w600),
      ),
    );
  }

  Widget _roundButton({required IconData icon, required String tooltip, required VoidCallback onTap}) {
    return Material(
      color: Colors.black54,
      shape: const CircleBorder(),
      child: IconButton(
        tooltip: tooltip,
        onPressed: onTap,
        icon: Icon(icon, color: Colors.white),
      ),
    );
  }
}
