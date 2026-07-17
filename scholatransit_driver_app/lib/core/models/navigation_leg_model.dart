/// Backend-computed driver → next-stop road geometry.
///
/// Returned inline on every GPS POST to `/tracking/trips/location/` (see
/// `refresh_navigation_leg`/`leg_payload` in the backend's
/// `apps/tracking/navigation.py`) — the same source the backoffice's live map
/// draws its "bus → next stop" line from. `polyline` is version-gated: the
/// backend only includes it when the geometry actually changed since the
/// last GPS post, to keep the payload small, so a leg with a null polyline
/// but the same `version` means "nothing changed, keep what you drew."
class NavigationLeg {
  final int version;
  final int? targetSequence;
  final int? targetStopId;
  final double? distanceM;
  final int? durationS;
  final String? provider;
  final DateTime? computedAt;
  final String? polyline;

  const NavigationLeg({
    required this.version,
    this.targetSequence,
    this.targetStopId,
    this.distanceM,
    this.durationS,
    this.provider,
    this.computedAt,
    this.polyline,
  });

  factory NavigationLeg.fromJson(Map<String, dynamic> json) {
    return NavigationLeg(
      version: (json['version'] as num?)?.toInt() ?? 0,
      targetSequence: (json['target_sequence'] as num?)?.toInt(),
      targetStopId: (json['target_stop_id'] as num?)?.toInt(),
      distanceM: (json['distance_m'] as num?)?.toDouble(),
      durationS: (json['duration_s'] as num?)?.toInt(),
      provider: json['provider'] as String?,
      computedAt: json['computed_at'] != null
          ? DateTime.tryParse(json['computed_at'] as String)
          : null,
      polyline: json['polyline'] as String?,
    );
  }

  /// Merges a freshly-received leg with the previously-held one: when the
  /// backend omits `polyline` (unchanged geometry), keep drawing the last
  /// one we actually received rather than dropping the line.
  NavigationLeg mergeWithPrevious(NavigationLeg? previous) {
    if (polyline != null) return this;
    if (previous != null && previous.version == version) {
      return NavigationLeg(
        version: version,
        targetSequence: targetSequence,
        targetStopId: targetStopId,
        distanceM: distanceM,
        durationS: durationS,
        provider: provider,
        computedAt: computedAt,
        polyline: previous.polyline,
      );
    }
    return this;
  }
}
