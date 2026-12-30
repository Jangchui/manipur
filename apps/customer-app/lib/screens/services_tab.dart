import 'package:flutter/material.dart';
import 'package:manipur_core/manipur_core.dart';

/// Services hub displaying only live services enabled by backend feature flags.
class ServicesTab extends StatelessWidget {
  final ManipurStrings strings;
  final bool foodEnabled;
  final bool parcelEnabled;
  final int nearbyVehicleCount;
  final VoidCallback onOpenRideBooking;
  final VoidCallback onOpenFood;
  final VoidCallback onOpenParcel;
  final VoidCallback onOpenSupport;

  const ServicesTab({
    super.key,
    required this.strings,
    required this.foodEnabled,
    required this.parcelEnabled,
    required this.nearbyVehicleCount,
    required this.onOpenRideBooking,
    required this.onOpenFood,
    required this.onOpenParcel,
    required this.onOpenSupport,
  });

  @override
  Widget build(BuildContext context) {
    final s = strings;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
      children: [
        ManipurTheme.pageFrame(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Services',
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  color: ManipurTheme.ink,
                  letterSpacing: -0.3,
                ),
              ),
              const SizedBox(height: 4),
              const Text(
                'Available services in your area right now.',
                style: TextStyle(fontSize: 13.5, color: ManipurTheme.muted),
              ),
              const SizedBox(height: 18),

              const SectionHeader(title: 'Travel & Mobility'),
              const SizedBox(height: 10),
              _ServiceDetailCard(
                icon: Icons.directions_car_rounded,
                title: s.rideBooking,
                description: nearbyVehicleCount > 0
                    ? '$nearbyVehicleCount vehicles online now. Book autos, e-rickshaws, and cabs with upfront ₹ fares.'
                    : 'Book autos, e-rickshaws, and cabs with map pin selection and upfront ₹ fares.',
                accentColor: ManipurTheme.rideColor,
                accentBg: ManipurTheme.rideBg,
                badgeLabel: 'LIVE',
                badgeFg: ManipurTheme.okGreen,
                badgeBg: ManipurTheme.okBg,
                onTap: onOpenRideBooking,
              ),

              if (foodEnabled || parcelEnabled) ...[
                const SizedBox(height: 20),
                const SectionHeader(title: 'Delivery & Logistics'),
                const SizedBox(height: 10),
                if (foodEnabled)
                  _ServiceDetailCard(
                    icon: Icons.restaurant_rounded,
                    title: s.foodDelivery,
                    description: 'Discover local restaurants, browse menus, and order food.',
                    accentColor: ManipurTheme.foodColor,
                    accentBg: ManipurTheme.foodBg,
                    badgeLabel: 'LIVE',
                    badgeFg: ManipurTheme.okGreen,
                    badgeBg: ManipurTheme.okBg,
                    onTap: onOpenFood,
                  ),
                if (foodEnabled && parcelEnabled) const SizedBox(height: 12),
                if (parcelEnabled)
                  _ServiceDetailCard(
                    icon: Icons.local_shipping_rounded,
                    title: s.parcelDelivery,
                    description: 'Send documents and packages across Imphal.',
                    accentColor: ManipurTheme.parcelColor,
                    accentBg: ManipurTheme.parcelBg,
                    badgeLabel: 'LIVE',
                    badgeFg: ManipurTheme.okGreen,
                    badgeBg: ManipurTheme.okBg,
                    onTap: onOpenParcel,
                  ),
              ],

              const SizedBox(height: 20),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: ManipurTheme.border),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.support_agent_rounded, color: ManipurTheme.primaryBlue, size: 22),
                    const SizedBox(width: 12),
                    const Expanded(
                      child: Text(
                        'Need help or want to request a new service?',
                        style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: ManipurTheme.ink),
                      ),
                    ),
                    TextButton(
                      onPressed: onOpenSupport,
                      child: const Text('Contact', style: TextStyle(fontWeight: FontWeight.w700)),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _ServiceDetailCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String description;
  final Color accentColor;
  final Color accentBg;
  final String badgeLabel;
  final Color badgeFg;
  final Color badgeBg;
  final VoidCallback onTap;

  const _ServiceDetailCard({
    required this.icon,
    required this.title,
    required this.description,
    required this.accentColor,
    required this.accentBg,
    required this.badgeLabel,
    required this.badgeFg,
    required this.badgeBg,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: ManipurTheme.border),
            boxShadow: ManipurTheme.softShadow(),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: accentBg,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(icon, color: accentColor, size: 24),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            title,
                            style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: ManipurTheme.ink),
                          ),
                        ),
                        StatusChip(label: badgeLabel, foreground: badgeFg, background: badgeBg, dense: true),
                      ],
                    ),
                    const SizedBox(height: 5),
                    Text(
                      description,
                      style: const TextStyle(fontSize: 12.5, color: ManipurTheme.muted, height: 1.38),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
