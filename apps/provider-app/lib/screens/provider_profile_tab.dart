import 'package:flutter/material.dart';
import 'package:manipur_core/manipur_core.dart';
import 'dashboard_tab.dart';

/// Partner Profile, Vehicle details, GPS tools, Support, and Logout tab.
class ProviderProfileTab extends StatelessWidget {
  final ManipurApiClient api;
  final ManipurStrings strings;
  final Map<String, dynamic>? provider;
  final bool offline;
  final double? driverLat;
  final double? driverLng;
  final VoidCallback onToggleLocale;
  final VoidCallback onOpenCoordsDialog;
  final VoidCallback onOpenDocs;
  final VoidCallback onOpenSupport;
  final VoidCallback onLogout;

  const ProviderProfileTab({
    super.key,
    required this.api,
    required this.strings,
    required this.provider,
    required this.offline,
    required this.driverLat,
    required this.driverLng,
    required this.onToggleLocale,
    required this.onOpenCoordsDialog,
    required this.onOpenDocs,
    required this.onOpenSupport,
    required this.onLogout,
  });

  Future<void> _confirmLogout(BuildContext context) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text('Sign out?'),
        content: const Text('You will stop syncing offers on this device until you sign in again.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: ManipurTheme.danger),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Sign out'),
          ),
        ],
      ),
    );
    if (yes == true) onLogout();
  }

  @override
  Widget build(BuildContext context) {
    final s = strings;
    final name = '${provider?['full_name'] ?? 'Partner'}'.trim();
    final phone = '${provider?['phone_e164'] ?? ''}'.trim();
    final plate = '${provider?['plate_number'] ?? '-'}'.trim();
    final model = '${provider?['vehicle_model'] ?? '-'}'.trim();
    final vcat = '${provider?['vehicle_category'] ?? 'AUTO'}'.replaceAll('_', ' ');
    final verStyle = providerVerificationStyle('${provider?['verification_status'] ?? 'PENDING'}');

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
      children: [
        ManipurTheme.pageFrame(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Partner identity card
              Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: ManipurTheme.border),
                  boxShadow: ManipurTheme.softShadow(),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 58,
                      height: 58,
                      decoration: const BoxDecoration(
                        gradient: ManipurTheme.headerGradient,
                        shape: BoxShape.circle,
                      ),
                      child: Center(
                        child: Text(
                          name.isNotEmpty ? name[0].toUpperCase() : 'P',
                          style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w800),
                        ),
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: ManipurTheme.ink),
                          ),
                          if (phone.isNotEmpty) ...[
                            const SizedBox(height: 2),
                            Text(phone, style: const TextStyle(fontSize: 12.5, color: ManipurTheme.muted)),
                          ],
                          const SizedBox(height: 6),
                          Wrap(
                            spacing: 6,
                            runSpacing: 4,
                            children: [
                              StatusChip(label: verStyle.$3, foreground: verStyle.$1, background: verStyle.$2, dense: true),
                              StatusChip(
                                label: offline ? 'Offline cache' : 'Connected',
                                foreground: offline ? ManipurTheme.amber : ManipurTheme.okGreen,
                                background: offline ? ManipurTheme.amberBg : ManipurTheme.okBg,
                                dense: true,
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),

              const SectionHeader(title: 'Vehicle'),
              const SizedBox(height: 8),
              _card([
                _tile(
                  icon: Icons.directions_car_rounded,
                  title: '$vcat • $plate',
                  subtitle: 'Model: $model',
                  onTap: onOpenDocs,
                ),
                const Divider(height: 1, indent: 56),
                _tile(
                  icon: Icons.my_location_rounded,
                  title: 'Update GPS coordinates',
                  subtitle: (driverLat != null && driverLng != null)
                      ? '${driverLat!.toStringAsFixed(5)}, ${driverLng!.toStringAsFixed(5)}'
                      : 'Tap to set your manual location pin',
                  iconColor: ManipurTheme.transitColor,
                  iconBg: ManipurTheme.transitBg,
                  onTap: onOpenCoordsDialog,
                ),
              ]),
              const SizedBox(height: 18),

              const SectionHeader(title: 'Preferences & Help'),
              const SizedBox(height: 8),
              _card([
                _tile(
                  icon: Icons.language_rounded,
                  title: s.chooseLanguage,
                  subtitle: s.isMeitei ? 'ꯃꯩꯇꯩꯂꯣꯟ (Meitei Mayek)' : 'English',
                  trailing: Text(
                    s.isMeitei ? 'EN' : 'ꯃꯩꯇꯩ',
                    style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: ManipurTheme.primaryBlue),
                  ),
                  onTap: onToggleLocale,
                ),
                const Divider(height: 1, indent: 56),
                _tile(
                  icon: Icons.folder_outlined,
                  title: 'KYC & vehicle documents',
                  subtitle: 'Check approval status or add references',
                  onTap: onOpenDocs,
                ),
                const Divider(height: 1, indent: 56),
                _tile(
                  icon: Icons.support_agent_rounded,
                  title: 'Operations support',
                  subtitle: 'Report an issue or request settlement help',
                  onTap: onOpenSupport,
                ),
                const Divider(height: 1, indent: 56),
                _tile(
                  icon: Icons.emergency_outlined,
                  title: 'Emergency assistance',
                  subtitle: 'Call ${AppConfig.emergencyNumber} immediately in an emergency',
                  iconColor: ManipurTheme.danger,
                  iconBg: ManipurTheme.dangerBg,
                  onTap: onOpenSupport,
                ),
              ]),
              const SizedBox(height: 20),

              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: ManipurTheme.danger,
                  side: const BorderSide(color: ManipurTheme.dangerBorder),
                ),
                onPressed: () => _confirmLogout(context),
                icon: const Icon(Icons.logout_rounded, size: 19),
                label: const Text('Sign out'),
              ),
              const SizedBox(height: 14),
              Center(
                child: Text(
                  '${s.driverAppTitle} • ${api.baseUrl}',
                  style: const TextStyle(fontSize: 11, color: ManipurTheme.muted),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _card(List<Widget> children) => Container(
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: ManipurTheme.border),
          boxShadow: ManipurTheme.softShadow(),
        ),
        child: Material(
          type: MaterialType.transparency,
          borderRadius: BorderRadius.circular(18),
          clipBehavior: Clip.antiAlias,
          child: Column(children: children),
        ),
      );

  Widget _tile({
    required IconData icon,
    required String title,
    required String subtitle,
    Widget? trailing,
    Color iconColor = ManipurTheme.primaryBlue,
    Color iconBg = ManipurTheme.rideBg,
    required VoidCallback onTap,
  }) =>
      ListTile(
        leading: Container(
          width: 38,
          height: 38,
          decoration: BoxDecoration(color: iconBg, borderRadius: BorderRadius.circular(11)),
          child: Icon(icon, color: iconColor, size: 20),
        ),
        title: Text(title, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: ManipurTheme.ink)),
        subtitle: Text(subtitle, style: const TextStyle(fontSize: 12, color: ManipurTheme.muted)),
        trailing: trailing ?? const Icon(Icons.chevron_right_rounded, color: ManipurTheme.muted, size: 20),
        onTap: onTap,
      );
}
