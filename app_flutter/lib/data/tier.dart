// Which Kira this person has (kiraTier in app/kira-bubble.js), and what is
// left of this month's Kira AI+ when the vault holds the server's figure.
import 'js.dart';
import 'offered.dart';
import 'state.dart';

enum KiraTier {
  aiplus,
  proTaste,
  trial,
  free;

  bool get paid => this != KiraTier.free;
}

/// TRIAL_DAYS in app/pro.js.
const kTrialDays = 14;
const kTrialMs = kTrialDays * 24 * 60 * 60 * 1000;

/// aiSubIsActive (ai-cloud.js): active and not expired, or inside the
/// store's grace period.
bool aiSubIsActive(Object? sub, int nowMs) {
  if (sub is! Map || !jsTruthy(sub['active'])) return false;
  final exp = finiteOr0(sub['expiresAt']);
  final grace = finiteOr0(sub['graceUntil']);
  return exp > nowMs || grace > nowMs;
}

/// isTrialActive (pro.js): the opt-in 14-day trial is running.
bool isTrialActive(Json raw, int nowMs) {
  if (jsTruthy(raw['pro'])) return false;
  final started = finiteOr0(raw['proTrialStartedAt']);
  if (started == 0) return false;
  return nowMs - started < kTrialMs;
}

/// AI+ beats Pro, Pro beats the trial. Where AI+ isn't offered, someone who
/// pays for it elsewhere (a restored backup) has what it includes: Pro.
KiraTier kiraTier(Json raw, DateTime now) {
  final ms = now.millisecondsSinceEpoch;
  if (aiSubIsActive(raw['aiSub'], ms)) {
    return aiPlusOffered ? KiraTier.aiplus : KiraTier.proTaste;
  }
  if (jsTruthy(raw['pro'])) return KiraTier.proTaste;
  if (isTrialActive(raw, ms)) return KiraTier.trial;
  return KiraTier.free;
}

class KiraQuota {
  const KiraQuota({required this.left, required this.limit});
  final double left;
  final double limit;

  /// "Kira this month: {n} of {m} left", the numbers as String() writes them.
  String get meterText =>
      'Kira this month: ${jsNumStr(left)} of ${jsNumStr(limit)} left';
}

/// kiraQuota: only a real figure from the server for this month; unknown or
/// stale means no meter at all, never a guess.
KiraQuota? kiraQuota(Json raw, DateTime now) {
  if (!aiPlusOffered) return null;
  final tier = kiraTier(raw, now);
  if (tier == KiraTier.free) return null;
  final s = raw['aiSub'];
  if (s is! Map) return null;
  const tierNames = {KiraTier.proTaste: 'pro_taste', KiraTier.trial: 'trial'};
  if (tier != KiraTier.aiplus && s['tier'] != tierNames[tier]) return null;
  final text = s['text'];
  double pick(Object? nested, String key, String flat) {
    if (nested is Map && nested[key] is num) {
      return (nested[key] as num).toDouble();
    }
    final n = jsNumber(s[flat]);
    return n.isNaN ? 0 : n;
  }

  final limit = pick(text, 'limit', 'textLimit');
  if (limit == 0) return null;
  final utc = now.toUtc();
  String period(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}';
  final my = utc.add(const Duration(hours: 8));
  final key = s['periodKey'];
  if (jsTruthy(key) && key != period(utc) && key != period(my)) return null;
  if (!jsTruthy(key) && !jsTruthy(s['resetsAt']) && !jsTruthy(s['expiresAt'])) {
    return null;
  }
  final used = pick(text, 'used', 'textUsed');
  final left = (limit - (used < 0 ? 0 : used));
  return KiraQuota(left: left < 0 ? 0 : left, limit: limit);
}

extension DuitfulStateTier on DuitfulState {
  KiraTier tier(DateTime now) => kiraTier(raw, now);
  KiraQuota? quota(DateTime now) => kiraQuota(raw, now);
}

/// isPro() in app/pro.js: Lifetime Pro, an active trial or an active AI+
/// subscription. The free limits only apply without it.
bool isPro(Json raw, int nowMs) =>
    jsTruthy(raw['pro']) ||
    isTrialActive(raw, nowMs) ||
    aiSubIsActive(raw['aiSub'], nowMs);
