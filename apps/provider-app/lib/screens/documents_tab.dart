import 'package:flutter/material.dart';
import 'package:manipur_core/manipur_core.dart';
import 'dashboard_tab.dart';

/// KYC & Vehicle Compliance checklist backed by `/api/v1/providers/onboarding/documents`.
class ProviderDocumentsTab extends StatelessWidget {
  final ManipurApiClient api;
  final Map<String, dynamic>? provider;
  final List<Map<String, dynamic>> documents;
  final bool loading;
  final String? error;
  final Future<void> Function() onRefresh;
  final VoidCallback onOpenSupport;

  const ProviderDocumentsTab({
    super.key,
    required this.api,
    required this.provider,
    required this.documents,
    required this.loading,
    this.error,
    required this.onRefresh,
    required this.onOpenSupport,
  });

  static const _requiredDocs = [
    ('DRIVING_LICENCE', 'Driving Licence', 'Valid commercial / transport DL', Icons.badge_outlined),
    ('RC', 'Registration Certificate (RC)', 'Vehicle ownership & plate record', Icons.directions_car_outlined),
    ('PERMIT', 'Contract Carriage Permit', 'Manipur transport department permit', Icons.assignment_outlined),
    ('INSURANCE', 'Vehicle Insurance', 'Active third-party or comprehensive', Icons.shield_outlined),
    ('PUCC', 'Pollution Certificate (PUCC)', 'Current emissions check', Icons.eco_outlined),
    ('FITNESS', 'Fitness Certificate', 'Periodic vehicle fitness check', Icons.fact_check_outlined),
    ('POLICE_CLEARANCE', 'Police Clearance', 'Background verification record', Icons.verified_user_outlined),
  ];

  Map<String, dynamic>? _latestFor(String docType) {
    for (final d in documents) {
      if ('${d['doc_type'] ?? ''}'.toUpperCase() == docType) return d;
    }
    return null;
  }

  Future<void> _submitDocDialog(BuildContext context, String docType, String label) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    final result = await showDialog<({String storageKey, String expiresAt})>(
      context: context,
      builder: (_) => _SubmitDocDialog(label: label),
    );
    if (result == null) return;
    try {
      await api.submitProviderDocument(
        docType: docType,
        storageKey: result.storageKey,
        expiresAt: result.expiresAt.isEmpty ? null : result.expiresAt,
      );
      await onRefresh();
      messenger?.showSnackBar(
        SnackBar(content: Text('$label submitted for review.')),
      );
    } catch (e) {
      messenger?.showSnackBar(SnackBar(content: Text('Could not submit $label: $e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final verStatus = '${provider?['verification_status'] ?? 'PENDING'}';
    final verStyle = providerVerificationStyle(verStatus);

    return RefreshIndicator(
      onRefresh: onRefresh,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
        children: [
          ManipurTheme.pageFrame(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'Documents',
                        style: TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w800,
                          color: ManipurTheme.ink,
                          letterSpacing: -0.3,
                        ),
                      ),
                    ),
                    StatusChip(label: verStyle.$3, foreground: verStyle.$1, background: verStyle.$2),
                  ],
                ),
                const SizedBox(height: 4),
                const Text(
                  'Keep your vehicle & KYC records up to date to stay online.',
                  style: TextStyle(fontSize: 13.5, color: ManipurTheme.muted),
                ),
                const SizedBox(height: 16),

                if (error != null) ...[
                  AppErrorState(message: error!, onRetry: () => onRefresh()),
                  const SizedBox(height: 14),
                ],

                if (loading && documents.isEmpty)
                  const SkeletonCardList(count: 4)
                else
                  Container(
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
                      child: Column(
                        children: List.generate(_requiredDocs.length, (i) {
                          final spec = _requiredDocs[i];
                          final latest = _latestFor(spec.$1);
                          final docStatus = latest != null ? '${latest['status'] ?? 'PENDING'}'.toUpperCase() : 'MISSING';
                          final isLast = i == _requiredDocs.length - 1;
                          final (fg, bg, label) = _docBadge(docStatus);
                          final expiry = latest?['expires_at'] as String?;

                          return Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              ListTile(
                                contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                                leading: Container(
                                  width: 42,
                                  height: 42,
                                  decoration: BoxDecoration(
                                    color: latest != null ? bg : ManipurTheme.moreBg,
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: Icon(spec.$4, color: latest != null ? fg : ManipurTheme.muted, size: 21),
                                ),
                                title: Text(
                                  spec.$2,
                                  style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: ManipurTheme.ink),
                                ),
                                subtitle: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(spec.$3, style: const TextStyle(fontSize: 12, color: ManipurTheme.muted)),
                                    if (expiry != null && expiry.isNotEmpty) ...[
                                      const SizedBox(height: 2),
                                      Text('Expires: $expiry', style: const TextStyle(fontSize: 11, color: ManipurTheme.inkSecondary)),
                                    ],
                                  ],
                                ),
                                trailing: StatusChip(label: label, foreground: fg, background: bg, dense: true),
                                onTap: () => _submitDocDialog(context, spec.$1, spec.$2),
                              ),
                              if (!isLast) const Divider(height: 1, indent: 68),
                            ],
                          );
                        }),
                      ),
                    ),
                  ),
                const SizedBox(height: 16),

                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: ManipurTheme.surfaceSoft,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: ManipurTheme.infoBorder),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.help_outline_rounded, color: ManipurTheme.primaryBlue, size: 22),
                      const SizedBox(width: 12),
                      const Expanded(
                        child: Text(
                          'Need help uploading documents? Visit a local onboarding camp or contact operations.',
                          style: TextStyle(fontSize: 12.5, color: ManipurTheme.inkSecondary, height: 1.35),
                        ),
                      ),
                      TextButton(
                        onPressed: onOpenSupport,
                        child: const Text('Help', style: TextStyle(fontWeight: FontWeight.w700)),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  (Color, Color, String) _docBadge(String status) {
    switch (status) {
      case 'APPROVED':
        return (ManipurTheme.okGreen, ManipurTheme.okBg, 'Approved');
      case 'REJECTED':
        return (ManipurTheme.danger, ManipurTheme.dangerBg, 'Rejected');
      case 'PENDING':
        return (ManipurTheme.amber, ManipurTheme.amberBg, 'Pending');
      default:
        return (ManipurTheme.muted, ManipurTheme.moreBg, 'Add');
    }
  }
}

/// Stateful dialog so TextEditingControllers are safely disposed after the
/// route exit animation finishes instead of racing with `Navigator.pop`.
class _SubmitDocDialog extends StatefulWidget {
  final String label;

  const _SubmitDocDialog({required this.label});

  @override
  State<_SubmitDocDialog> createState() => _SubmitDocDialogState();
}

class _SubmitDocDialogState extends State<_SubmitDocDialog> {
  final _keyCtrl = TextEditingController();
  final _expCtrl = TextEditingController();
  String? _validationError;

  @override
  void dispose() {
    _keyCtrl.dispose();
    _expCtrl.dispose();
    super.dispose();
  }

  void _submit() {
    final ref = _keyCtrl.text.trim();
    if (ref.isEmpty) {
      setState(() => _validationError = 'Enter a document ID or file key.');
      return;
    }
    Navigator.of(context).pop((storageKey: ref, expiresAt: _expCtrl.text.trim()));
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      title: Text('Submit ${widget.label}'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Enter your document reference or uploaded file key for admin review.',
            style: TextStyle(fontSize: 12.5, color: ManipurTheme.muted),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _keyCtrl,
            autofocus: true,
            textInputAction: TextInputAction.next,
            onChanged: (_) {
              if (_validationError != null) {
                setState(() => _validationError = null);
              }
            },
            decoration: InputDecoration(
              labelText: 'Document ID / File Key',
              hintText: 'e.g. MN01-DL-2026-0042',
              errorText: _validationError,
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _expCtrl,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _submit(),
            decoration: const InputDecoration(
              labelText: 'Expiry date (optional)',
              hintText: 'YYYY-MM-DD',
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        ElevatedButton(
          onPressed: _submit,
          child: const Text('Submit'),
        ),
      ],
    );
  }
}
