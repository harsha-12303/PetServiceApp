import 'package:flutter/material.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/errors/app_exception.dart';

class ProfileDialog extends StatefulWidget {
  const ProfileDialog({super.key, required this.load, this.onLogout});

  final Future<Object?> Function() load;
  final Future<void> Function()? onLogout;

  @override
  State<ProfileDialog> createState() => _ProfileDialogState();
}

class _ProfileDialogState extends State<ProfileDialog> {
  static const _fields = {
    'Name': 'name',
    'Email': 'email',
    'Phone': 'phone',
    'Role': 'profileCode',
    'Location': 'locationCode',
  };

  late Future<Map<String, dynamic>> _profile = _load();
  bool _loggingOut = false;

  Future<Map<String, dynamic>> _load() async {
    final response = await widget.load();
    if (response is Map && _fields.values.any(response.containsKey)) {
      return Map<String, dynamic>.from(response);
    }
    throw const AppException('The server returned an invalid profile.');
  }

  Future<void> _logout() async {
    setState(() => _loggingOut = true);
    await widget.onLogout!();
  }

  @override
  Widget build(BuildContext context) => Dialog(
        alignment: AlignmentDirectional.topEnd,
        insetPadding: const EdgeInsets.fromLTRB(12, kToolbarHeight + 4, 12, 12),
        backgroundColor: AppColors.background,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        clipBehavior: Clip.antiAlias,
        child: SizedBox(
          width: 370,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                FutureBuilder<Map<String, dynamic>>(
                  future: _profile,
                  builder: (context, snapshot) {
                    if (snapshot.connectionState != ConnectionState.done) {
                      return const Padding(
                        padding: EdgeInsets.all(24),
                        child: Center(
                          child: CircularProgressIndicator(
                              semanticsLabel: 'Loading profile'),
                        ),
                      );
                    }
                    if (snapshot.hasError) {
                      return Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(children: [
                          Text(
                            switch (snapshot.error) {
                              AppException(:final message) => message,
                              _ => 'Could not load the profile.',
                            },
                            textAlign: TextAlign.center,
                          ),
                          TextButton(
                            onPressed: () => setState(() {
                              _profile = _load();
                            }),
                            child: const Text('Try again'),
                          ),
                        ]),
                      );
                    }
                    final profile = snapshot.requireData;
                    return Padding(
                      padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: 12,
                        children: [
                          for (final field in _fields.entries)
                            _ProfileField(
                              label: field.key,
                              value: profile[field.value]?.toString().trim(),
                            ),
                        ],
                      ),
                    );
                  },
                ),
                if (widget.onLogout != null) ...[
                  const Divider(height: 1),
                  ListTile(
                    leading: const Icon(Icons.logout),
                    title: const Text('Logout'),
                    iconColor: const Color(0xFFD32F2F),
                    textColor: const Color(0xFFD32F2F),
                    onTap: _loggingOut ? null : _logout,
                  ),
                ],
              ],
            ),
          ),
        ),
      );
}

class _ProfileField extends StatelessWidget {
  const _ProfileField({required this.label, required this.value});

  final String label;
  final String? value;

  @override
  Widget build(BuildContext context) {
    final display = value;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label,
            style: const TextStyle(fontSize: 15, color: Color(0xFF657385))),
        Text(display == null || display.isEmpty ? '—' : display,
            style: const TextStyle(fontSize: 19, color: Color(0xFF111418))),
      ],
    );
  }
}
