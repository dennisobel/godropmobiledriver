import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../../../core/models/student_model.dart';
import '../../../core/theme/app_theme.dart';
import '../emergency_specifics.dart';

/// What the driver tapped Send with.
class EmergencyReport {
  final EmergencyKind kind;
  final Map<String, String> answers;

  /// The students the alert is about (e.g. the one who is unwell or missing).
  final List<int> studentIds;
  final int? delayMinutes;

  /// For school staff only; never shown to parents.
  final String note;

  const EmergencyReport({
    required this.kind,
    required this.answers,
    required this.studentIds,
    required this.delayMinutes,
    required this.note,
  });

  String get severity => kind.severityFor(answers);
}

/// Asks the emergency type's questions, then sends. Stays open with the
/// answers kept if sending fails, so the driver doesn't have to start over.
class EmergencyDetailsSheet extends StatefulWidget {
  final EmergencyKind kind;

  /// Today's roster, for "which student?".
  final List<Student> students;

  /// Sends the report; returns an error message, or null on success.
  final Future<String?> Function(EmergencyReport report) onSend;

  const EmergencyDetailsSheet({
    super.key,
    required this.kind,
    required this.students,
    required this.onSend,
  });

  @override
  State<EmergencyDetailsSheet> createState() => _EmergencyDetailsSheetState();
}

class _EmergencyDetailsSheetState extends State<EmergencyDetailsSheet> {
  final Map<String, String> _answers = {};
  final Set<int> _studentIds = {};
  final _noteController = TextEditingController();
  int? _delayMinutes;
  bool _sending = false;
  String? _error;

  EmergencyKind get _kind => widget.kind;
  StudentPicker? get _picker => _kind.studentPicker;

  /// The picker applies to the answers so far (e.g. only when a student is the patient).
  bool get _pickerVisible => _picker?.isVisible(_answers) ?? false;

  @override
  void initState() {
    super.initState();
    // The Send button depends on the note when the note is the report.
    _noteController.addListener(() {
      if (_kind.requiresNote && mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _noteController.dispose();
    super.dispose();
  }

  void _answer(String key, String value) {
    setState(() {
      // Tapping the selected answer again clears it.
      if (_answers[key] == value) {
        _answers.remove(key);
      } else {
        _answers[key] = value;
      }
      if (!_pickerVisible) _studentIds.clear();
      _error = null;
    });
  }

  bool get _ready => _kind.isReady(
        _answers,
        delayMinutes: _delayMinutes,
        studentIds: _studentIds,
        note: _noteController.text,
      );

  Future<void> _send() async {
    setState(() {
      _sending = true;
      _error = null;
    });
    final error = await widget.onSend(
      EmergencyReport(
        kind: _kind,
        answers: Map.of(_answers),
        studentIds: _pickerVisible ? _studentIds.toList() : const [],
        delayMinutes: _kind.asksForDelay ? _delayMinutes : null,
        note: _noteController.text.trim(),
      ),
    );
    if (!mounted) return;
    if (error == null) {
      Navigator.of(context).pop();
    } else {
      setState(() {
        _sending = false;
        _error = error;
      });
    }
  }

  Color _severityColor(String severity) {
    switch (severity) {
      case 'critical':
        return const Color(0xFFDC2626);
      case 'high':
        return const Color(0xFFEA580C);
      default:
        return const Color(0xFFD97706);
    }
  }

  Widget _heading(String text, {String? hint}) {
    return Padding(
      padding: EdgeInsets.only(top: 18.h, bottom: 8.h),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            text,
            style: TextStyle(
              fontSize: 15.sp,
              fontWeight: FontWeight.w600,
              color: AppTheme.textPrimary,
            ),
          ),
          if (hint != null) ...[
            SizedBox(height: 2.h),
            Text(hint, style: TextStyle(fontSize: 12.sp, color: AppTheme.textSecondary)),
          ],
        ],
      ),
    );
  }

  Widget _chips<T>({
    required List<T> values,
    required String Function(T) label,
    required bool Function(T) isSelected,
    required void Function(T) onTap,
  }) {
    final color = _kind.gradient.first;
    return Wrap(
      spacing: 8.w,
      runSpacing: 8.h,
      children: values.map((value) {
        final selected = isSelected(value);
        return ChoiceChip(
          label: Text(label(value)),
          selected: selected,
          onSelected: _sending ? null : (_) => onTap(value),
          selectedColor: color.withValues(alpha: 0.15),
          side: BorderSide(color: selected ? color : const Color(0xFFE5E7EB)),
          labelStyle: TextStyle(
            fontSize: 13.sp,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
            color: selected ? color : AppTheme.textPrimary,
          ),
          showCheckmark: false,
        );
      }).toList(),
    );
  }

  /// "Which student?", right after the question it depends on.
  List<Widget> _studentPicker(StudentPicker picker) {
    final marker = picker.required ? ' *' : '';
    if (widget.students.isEmpty) {
      return [
        _heading('${picker.prompt}$marker'),
        Text(
          picker.required
              ? 'There is no student list on this phone yet. Start a trip, then report this.'
              : 'No student list on this phone, so only the school will be told.',
          style: TextStyle(fontSize: 13.sp, color: AppTheme.errorColor),
        ),
      ];
    }
    return [
      _heading('${picker.prompt}$marker', hint: picker.hint),
      _chips<Student>(
        values: widget.students,
        label: (s) => '${s.firstName} ${s.lastName}'.trim(),
        isSelected: (s) => _studentIds.contains(s.id),
        onTap: (s) => setState(() {
          if (!_studentIds.remove(s.id)) _studentIds.add(s.id);
          _error = null;
        }),
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final severity = _kind.severityFor(_answers);
    final picker = _picker;
    final pickerAfter = picker?.afterQuestion ?? _kind.primaryQuestion.key;
    final hasExtraRequirements = _kind.requiresDelay ||
        _kind.requiresNote ||
        (picker?.required ?? false);

    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(24.r)),
      ),
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SafeArea(
        top: false,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.9),
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(20.w, 12.h, 20.w, 20.h),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 40.w,
                    height: 4.h,
                    decoration: BoxDecoration(
                      color: const Color(0xFFE5E7EB),
                      borderRadius: BorderRadius.circular(2.r),
                    ),
                  ),
                ),
                SizedBox(height: 16.h),
                Row(
                  children: [
                    Container(
                      padding: EdgeInsets.all(10.w),
                      decoration: BoxDecoration(
                        gradient: LinearGradient(colors: _kind.gradient),
                        borderRadius: BorderRadius.circular(12.r),
                      ),
                      child: Icon(_kind.icon, color: Colors.white, size: 24.w),
                    ),
                    SizedBox(width: 12.w),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _kind.label,
                            style: TextStyle(
                              fontSize: 18.sp,
                              fontWeight: FontWeight.bold,
                              color: AppTheme.textPrimary,
                            ),
                          ),
                          Text(
                            hasExtraRequirements
                                ? 'Tap what applies. Questions marked * are required.'
                                : 'Tap what applies. Only the first question is required.',
                            style: TextStyle(fontSize: 12.sp, color: AppTheme.textSecondary),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),

                for (final question in _kind.questions) ...[
                  _heading(
                    question == _kind.primaryQuestion ? '${question.prompt} *' : question.prompt,
                  ),
                  _chips<EmergencyChoice>(
                    values: question.choices,
                    label: (c) => c.label,
                    isSelected: (c) => _answers[question.key] == c.value,
                    onTap: (c) => _answer(question.key, c.value),
                  ),
                  if (picker != null && question.key == pickerAfter && _pickerVisible)
                    ..._studentPicker(picker),
                ],

                if (_kind.asksForDelay) ...[
                  _heading(_kind.requiresDelay ? 'Expected delay *' : 'Expected delay'),
                  _chips<int>(
                    values: delayOptionsMinutes,
                    label: (m) => m >= 90 ? '$m+ min' : '$m min',
                    isSelected: (m) => _delayMinutes == m,
                    onTap: (m) => setState(() => _delayMinutes = _delayMinutes == m ? null : m),
                  ),
                ],

                _heading(
                  _kind.requiresNote ? 'Describe what is happening *' : 'Note for the school',
                  hint: _kind.requiresNote
                      ? 'Required. Only school staff see this note.'
                      : 'Optional. Only school staff see this note.',
                ),
                TextField(
                  controller: _noteController,
                  enabled: !_sending,
                  maxLines: 3,
                  maxLength: 500,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: InputDecoration(
                    hintText: _kind.requiresNote
                        ? 'What should the school know?'
                        : 'Anything else the school should know',
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12.r)),
                  ),
                ),

                SizedBox(height: 8.h),
                Row(
                  children: [
                    Container(
                      width: 10.w,
                      height: 10.w,
                      decoration: BoxDecoration(
                        color: _severityColor(severity),
                        shape: BoxShape.circle,
                      ),
                    ),
                    SizedBox(width: 8.w),
                    Expanded(
                      child: Text(
                        _kind.audienceNote(severity, pickedStudents: _studentIds.isNotEmpty),
                        style: TextStyle(fontSize: 12.sp, color: AppTheme.textSecondary),
                      ),
                    ),
                  ],
                ),

                if (_error != null) ...[
                  SizedBox(height: 12.h),
                  Text(
                    _error!,
                    style: TextStyle(fontSize: 13.sp, color: AppTheme.errorColor),
                  ),
                ],

                SizedBox(height: 16.h),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: _sending ? null : () => Navigator.of(context).pop(),
                        style: OutlinedButton.styleFrom(
                          padding: EdgeInsets.symmetric(vertical: 14.h),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12.r),
                          ),
                        ),
                        child: const Text('Cancel'),
                      ),
                    ),
                    SizedBox(width: 12.w),
                    Expanded(
                      flex: 2,
                      child: ElevatedButton.icon(
                        onPressed: _ready && !_sending ? _send : null,
                        icon: _sending
                            ? SizedBox(
                                width: 18.w,
                                height: 18.w,
                                child: const CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : const Icon(Icons.send),
                        label: Text(_sending ? 'Sending…' : 'Send alert'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppTheme.errorColor,
                          foregroundColor: Colors.white,
                          padding: EdgeInsets.symmetric(vertical: 14.h),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12.r),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
