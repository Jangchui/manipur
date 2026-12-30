import 'package:flutter/material.dart';
import 'package:manipur_core/manipur_core.dart';

/// Earnings, Cash Owed Limit gauge, and transparent fee breakdown tab.
class ProviderEarningsTab extends StatelessWidget {
  final Map<String, dynamic>? earnings;
  final Future<void> Function() onRefresh;
  final VoidCallback onOpenSupport;

  const ProviderEarningsTab({
    super.key,
    required this.earnings,
    required this.onRefresh,
    required this.onOpenSupport,
  });

  @override
  Widget build(BuildContext context) {
    final e = earnings;
    return RefreshIndicator(
      onRefresh: onRefresh,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
        children: [
          ManipurTheme.pageFrame(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'Earnings',
                  style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
                    color: ManipurTheme.ink,
                    letterSpacing: -0.3,
                  ),
                ),
                const SizedBox(height: 4),
                const Text(
                  'Your net ride earnings and platform cash settlement status.',
                  style: TextStyle(fontSize: 13.5, color: ManipurTheme.muted),
                ),
                const SizedBox(height: 16),

                if (e == null)
                  const SkeletonCardList(count: 3)
                else ...[
                  _buildContent(e),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildContent(Map<String, dynamic> e) {
    final todayNet = (e['netEarningsTodayPaise'] as num?)?.toInt() ?? 0;
    final totalNet = (e['netEarningsTotalPaise'] as num?)?.toInt() ?? 0;
    final tripsToday = (e['completedTripsToday'] as num?)?.toInt() ?? 0;
    final tripsTotal = (e['completedTripsTotal'] as num?)?.toInt() ?? 0;
    final ratingAvg = e['ratingAvg'] ?? '-';
    final owed = (e['cashOwedPaise'] as num?)?.toInt() ?? 0;
    final limit = (e['cashLimitPaise'] as num?)?.toInt() ?? 100000;
    final paused = e['cashLimitPaused'] == true;
    final ratio = limit > 0 ? (owed / limit).clamp(0.0, 1.0) : 0.0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Hero earnings card
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            gradient: ManipurTheme.headerGradient,
            borderRadius: BorderRadius.circular(22),
            boxShadow: ManipurTheme.softShadow(),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                "Today's net earnings",
                style: TextStyle(color: Colors.white.withValues(alpha: 0.82), fontSize: 13, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 6),
              Text(
                formatInr(todayNet),
                style: const TextStyle(color: Colors.white, fontSize: 32, fontWeight: FontWeight.w900, letterSpacing: -0.5),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: _heroSubStat('Today trips', '$tripsToday'),
                  ),
                  Container(width: 1, height: 28, color: Colors.white.withValues(alpha: 0.22)),
                  const SizedBox(width: 14),
                  Expanded(
                    child: _heroSubStat('All-time trips', '$tripsTotal'),
                  ),
                  Container(width: 1, height: 28, color: Colors.white.withValues(alpha: 0.22)),
                  const SizedBox(width: 14),
                  Expanded(
                    child: _heroSubStat('Rating', '★ $ratingAvg'),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),

        // Lifetime total card
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: ManipurTheme.border),
            boxShadow: ManipurTheme.softShadow(),
          ),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: ManipurTheme.okBg,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(Icons.account_balance_wallet_rounded, color: ManipurTheme.okGreen, size: 22),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Total earned (all time)', style: TextStyle(fontSize: 12.5, color: ManipurTheme.muted)),
                    const SizedBox(height: 2),
                    Text(
                      formatInr(totalNet),
                      style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: ManipurTheme.ink),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),

        const SectionHeader(title: 'Cash settlement status'),
        const SizedBox(height: 8),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: paused ? ManipurTheme.danger.withValues(alpha: 0.45) : ManipurTheme.border,
            ),
            boxShadow: ManipurTheme.softShadow(),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    'Commission owed from cash trips',
                    style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: ManipurTheme.ink),
                  ),
                  StatusChip(
                    label: paused ? 'LIMIT REACHED' : (ratio >= 0.8 ? 'NEAR LIMIT' : 'ACTIVE'),
                    foreground: paused
                        ? ManipurTheme.danger
                        : (ratio >= 0.8 ? ManipurTheme.amber : ManipurTheme.okGreen),
                    background: paused
                        ? ManipurTheme.dangerBg
                        : (ratio >= 0.8 ? ManipurTheme.amberBg : ManipurTheme.okBg),
                    dense: true,
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    formatInr(owed),
                    style: TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w900,
                      color: paused ? ManipurTheme.danger : ManipurTheme.ink,
                    ),
                  ),
                  Text(
                    'Limit ${formatInrCompact(limit)}',
                    style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: ManipurTheme.muted),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              ClipRRect(
                borderRadius: BorderRadius.circular(999),
                child: LinearProgressIndicator(
                  value: ratio,
                  minHeight: 8,
                  backgroundColor: ManipurTheme.moreBg,
                  color: paused
                      ? ManipurTheme.danger
                      : (ratio >= 0.8 ? ManipurTheme.amber : ManipurTheme.primaryBlue),
                ),
              ),
              const SizedBox(height: 10),
              const Text(
                'Cash offers pause automatically at the limit until settled with operations. Online UPI commission settlement activates after payment gateway onboarding.',
                style: TextStyle(fontSize: 12, color: ManipurTheme.muted, height: 1.38),
              ),
              if (paused) ...[
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: onOpenSupport,
                  icon: const Icon(Icons.support_agent_rounded, size: 17),
                  label: const Text('Contact ops to settle'),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 16),

        const SectionHeader(title: 'How fares work'),
        const SizedBox(height: 8),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: ManipurTheme.border),
          ),
          child: const Column(
            children: [
              _InfoRow(Icons.percent_rounded, 'Platform commission', 'Standard 15% cap on completed fare'),
              Divider(height: 18),
              _InfoRow(Icons.receipt_long_outlined, 'GST (Section 9(5))', '5% deemed-supplier tax included in customer quote'),
              Divider(height: 18),
              _InfoRow(Icons.verified_user_outlined, 'Fair surge protection', 'Multiplier bounded within 0.5× – 2.0× MVAG 2025 limits'),
            ],
          ),
        ),
      ],
    );
  }

  Widget _heroSubStat(String label, String value) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(value, style: const TextStyle(color: Colors.white, fontSize: 15.5, fontWeight: FontWeight.w800)),
          const SizedBox(height: 1),
          Text(label, style: TextStyle(color: Colors.white.withValues(alpha: 0.78), fontSize: 11)),
        ],
      );
}

class _InfoRow extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;

  const _InfoRow(this.icon, this.title, this.subtitle);

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 18, color: ManipurTheme.primaryBlue),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: ManipurTheme.ink)),
              Text(subtitle, style: const TextStyle(fontSize: 12, color: ManipurTheme.muted)),
            ],
          ),
        ),
      ],
    );
  }
}
