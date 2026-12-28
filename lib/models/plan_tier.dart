/// One paid tier as stored in the server-side `subscription_plans` table.
/// The app shows these in gating dialogs so prices and limits come from the
/// same source the payment function uses, not from copies in the client.
class PlanTier {
  final String id;
  final String name;
  final int priceBdt;
  final int? durationDays;
  final int? subjectLimit;
  final bool noWatermark;
  final bool aiAssistant;
  final int aiDailyLimit;
  final bool omrScanner;

  const PlanTier({
    required this.id,
    required this.name,
    required this.priceBdt,
    this.durationDays,
    this.subjectLimit,
    this.noWatermark = false,
    this.aiAssistant = false,
    this.aiDailyLimit = 0,
    this.omrScanner = false,
  });

  factory PlanTier.fromJson(Map<String, dynamic> json) => PlanTier(
        id: json['id'] as String,
        name: (json['name'] as String?) ?? json['id'] as String,
        priceBdt: (json['price_bdt'] as num?)?.toInt() ?? 0,
        durationDays: (json['duration_days'] as num?)?.toInt(),
        subjectLimit: (json['subject_limit'] as num?)?.toInt(),
        noWatermark: json['no_watermark'] == true,
        aiAssistant: json['ai_assistant'] == true,
        aiDailyLimit: (json['ai_daily_limit'] as num?)?.toInt() ?? 0,
        omrScanner: json['omr_scanner'] == true,
      );

  /// One line for a dialog: price, subjects, and the main feature flags.
  String get summary => [
        '$priceBdt BDT${durationDays == null ? '' : ' / $durationDays days'}',
        subjectLimit == null ? 'All subjects' : '$subjectLimit subjects',
        if (aiAssistant) 'AI $aiDailyLimit/day',
        if (noWatermark) 'No watermark',
        if (omrScanner) 'OMR scanner',
      ].join(' · ');
}
