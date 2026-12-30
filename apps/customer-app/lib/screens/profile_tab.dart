import 'package:flutter/material.dart';
import 'package:manipur_core/manipur_core.dart';

/// Profile, Settings, Support, and DPDP Privacy Center tab.
class ProfileTab extends StatelessWidget {
  final ManipurApiClient api;
  final ManipurStrings strings;
  final UserProfileModel? profile;
  final String helpline;
  final bool offline;
  final VoidCallback onToggleLocale;
  final VoidCallback onOpenSupport;
  final VoidCallback onProfileUpdated;
  final VoidCallback onLogout;

  const ProfileTab({
    super.key,
    required this.api,
    required this.strings,
    required this.profile,
    required this.helpline,
    required this.offline,
    required this.onToggleLocale,
    required this.onOpenSupport,
    required this.onProfileUpdated,
    required this.onLogout,
  });

  Future<void> _editName(BuildContext context) async {
    final ctrl = TextEditingController(text: profile?.fullName ?? '');
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text('Edit display name'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'Full name'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () async {
              final next = ctrl.text.trim();
              if (next.isEmpty) return;
              try {
                await api.updateMe(fullName: next);
                if (ctx.mounted) Navigator.pop(ctx, true);
              } catch (e) {
                if (ctx.mounted) {
                  ScaffoldMessenger.of(ctx).showSnackBar(SnackBar(content: Text('$e')));
                }
              }
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (saved == true) onProfileUpdated();
  }

  Future<void> _openPrivacyRequest(BuildContext context) async {
    String type = 'ACCESS';
    final detailsCtrl = TextEditingController();
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: const Text('DPDP Privacy Request'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Exercise your data rights under India DPDP Act 2023.',
                style: TextStyle(fontSize: 12.5, color: ManipurTheme.muted),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                value: type,
                decoration: const InputDecoration(labelText: 'Request type'),
                items: const [
                  DropdownMenuItem(value: 'ACCESS', child: Text('Export / Access my data')),
                  DropdownMenuItem(value: 'CORRECT', child: Text('Correct my profile data')),
                  DropdownMenuItem(value: 'GRIEVANCE', child: Text('Raise a privacy grievance')),
                  DropdownMenuItem(value: 'DELETE', child: Text('Delete my account & data')),
                ],
                onChanged: (v) => setD(() => type = v ?? 'ACCESS'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: detailsCtrl,
                maxLines: 3,
                decoration: const InputDecoration(labelText: 'Details (optional)'),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            ElevatedButton(
              onPressed: () async {
                Navigator.pop(ctx);
                try {
                  await api.createDataRequest(
                    requestType: type,
                    details: detailsCtrl.text.trim(),
                  );
                  onProfileUpdated();
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text('Privacy request ($type) submitted.')),
                    );
                  }
                } catch (e) {
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
                  }
                }
              },
              child: const Text('Submit'),
            ),
          ],
        ),
      ),
    );
    detailsCtrl.dispose();
  }

  Future<void> _confirmLogout(BuildContext context) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text('Sign out?'),
        content: const Text('You will need to sign in again to book rides.'),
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
    final name = profile?.displayName ?? 'Rider';
    final phone = profile?.phoneE164 ?? '';

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
      children: [
        ManipurTheme.pageFrame(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Profile header card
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
                          name.isNotEmpty ? name[0].toUpperCase() : 'R',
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
                            Text(phone, style: const TextStyle(fontSize: 13, color: ManipurTheme.muted)),
                          ],
                          const SizedBox(height: 6),
                          StatusChip(
                            label: offline ? 'Offline cache' : 'Connected',
                            foreground: offline ? ManipurTheme.amber : ManipurTheme.okGreen,
                            background: offline ? ManipurTheme.amberBg : ManipurTheme.okBg,
                            icon: offline ? Icons.wifi_off_rounded : Icons.check_circle_rounded,
                            dense: true,
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed: () => _editName(context),
                      tooltip: 'Edit name',
                      icon: const Icon(Icons.edit_outlined, color: ManipurTheme.primaryBlue),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),

              const SectionHeader(title: 'Preferences'),
              const SizedBox(height: 8),
              _settingsCard([
                _settingsTile(
                  icon: Icons.language_rounded,
                  title: s.chooseLanguage,
                  subtitle: s.isMeitei ? 'ꯃꯩꯇꯩꯂꯣꯟ (Meitei Mayek)' : 'English',
                  trailing: Text(
                    s.isMeitei ? 'Switch to EN' : 'ꯃꯩꯇꯩ',
                    style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: ManipurTheme.primaryBlue),
                  ),
                  onTap: onToggleLocale,
                ),
                const Divider(height: 1, indent: 56),
                _settingsTile(
                  icon: Icons.edit_note_rounded,
                  title: 'Display name',
                  subtitle: name,
                  onTap: () => _editName(context),
                ),
              ]),
              const SizedBox(height: 18),

              const SectionHeader(title: 'Help & Privacy'),
              const SizedBox(height: 8),
              _settingsCard([
                _settingsTile(
                  icon: Icons.support_agent_rounded,
                  title: 'Customer support',
                  subtitle: helpline.isNotEmpty
                      ? 'Helpline: $helpline • Open a ticket'
                      : 'Open a support ticket',
                  onTap: onOpenSupport,
                ),
                const Divider(height: 1, indent: 56),
                _settingsTile(
                  icon: Icons.privacy_tip_outlined,
                  title: 'DPDP Privacy Center',
                  subtitle: 'Export, correct, or delete your data',
                  onTap: () => _openPrivacyRequest(context),
                ),
                const Divider(height: 1, indent: 56),
                _settingsTile(
                  icon: Icons.emergency_outlined,
                  title: 'Emergency assistance',
                  subtitle: 'Call ${AppConfig.emergencyNumber} for immediate help',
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
              const SizedBox(height: 16),
              Center(
                child: Text(
                  '${s.appTitle} • Manipur Mobility Platform',
                  style: const TextStyle(fontSize: 11.5, color: ManipurTheme.muted),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _settingsCard(List<Widget> children) => Container(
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

  Widget _settingsTile({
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
