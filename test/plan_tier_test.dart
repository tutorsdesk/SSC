import 'package:flutter_test/flutter_test.dart';
import 'package:tutors_desk/models/plan_tier.dart';

void main() {
  test('parses a subscription_plans row and summarises it', () {
    final tier = PlanTier.fromJson({
      'id': 'pro',
      'name': 'Pro',
      'price_bdt': 200,
      'duration_days': 30,
      'subject_limit': 5,
      'no_watermark': true,
      'ai_assistant': true,
      'ai_daily_limit': 20,
      'omr_scanner': false,
    });
    expect(tier.priceBdt, 200);
    expect(tier.summary,
        '200 BDT / 30 days · 5 subjects · AI 20/day · No watermark');
  });

  test('unlimited subjects and missing numbers fall back safely', () {
    final tier = PlanTier.fromJson({
      'id': 'professional',
      'name': 'Professional',
      'price_bdt': null,
      'subject_limit': null,
      'omr_scanner': true,
    });
    expect(tier.priceBdt, 0);
    expect(tier.summary, '0 BDT · All subjects · OMR scanner');
  });
}
