import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/errors/app_exception.dart';

/// Public sign-up: `POST /users/api/CustomerRegister` with name, email,
/// phone and password. Pops with the email on success, so the sign-in form
/// can fill it in.
class RegisterScreen extends StatefulWidget {
  const RegisterScreen({super.key, required this.register});

  final Future<void> Function({
    required String name,
    required String email,
    required String phone,
    required String password,
  }) register;

  @override
  State<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends State<RegisterScreen> {
  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _phone = TextEditingController();
  final _password = TextEditingController();
  bool _obscure = true;
  bool _saving = false;
  String? _error;

  static final _emailPattern = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _phone.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_saving || _formKey.currentState?.validate() != true) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.register(
        name: _name.text.trim(),
        email: _email.text.trim(),
        phone: _phone.text.trim(),
        password: _password.text,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Account created. Sign in to continue.')));
      Navigator.of(context).pop(_email.text.trim());
    } on Exception catch (error) {
      if (!mounted) return;
      setState(() => _error = error is AppException
          ? error.message
          : 'Could not create the account. Check your connection.');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  InputDecoration _decoration(String label, IconData icon) => InputDecoration(
        labelText: '$label *',
        floatingLabelBehavior: FloatingLabelBehavior.always,
        prefixIcon: Icon(icon, size: 20),
      );

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: !_saving,
        child: Scaffold(
          appBar: AppBar(title: const Text('Create account')),
          body: SafeArea(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(20),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 460),
                  child: Form(
                    key: _formKey,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        TextFormField(
                          controller: _name,
                          enabled: !_saving,
                          textCapitalization: TextCapitalization.words,
                          textInputAction: TextInputAction.next,
                          decoration:
                              _decoration('Full name', Icons.person_outline),
                          validator: (value) => (value?.trim().length ?? 0) >= 2
                              ? null
                              : 'Enter your name',
                        ),
                        const SizedBox(height: 14),
                        TextFormField(
                          controller: _email,
                          enabled: !_saving,
                          keyboardType: TextInputType.emailAddress,
                          textInputAction: TextInputAction.next,
                          decoration:
                              _decoration('Email', Icons.alternate_email),
                          validator: (value) =>
                              _emailPattern.hasMatch(value?.trim() ?? '')
                                  ? null
                                  : 'Enter a valid email',
                        ),
                        const SizedBox(height: 14),
                        TextFormField(
                          controller: _phone,
                          enabled: !_saving,
                          keyboardType: TextInputType.phone,
                          textInputAction: TextInputAction.next,
                          inputFormatters: [
                            FilteringTextInputFormatter.digitsOnly,
                            LengthLimitingTextInputFormatter(10),
                          ],
                          decoration: _decoration(
                              'Mobile number', Icons.phone_outlined),
                          validator: (value) =>
                              RegExp(r'^\d{10}$').hasMatch(value ?? '')
                                  ? null
                                  : 'Enter a 10-digit mobile number',
                        ),
                        const SizedBox(height: 14),
                        TextFormField(
                          controller: _password,
                          enabled: !_saving,
                          obscureText: _obscure,
                          textInputAction: TextInputAction.done,
                          onFieldSubmitted: (_) => _submit(),
                          decoration:
                              _decoration('Password', Icons.lock_outline)
                                  .copyWith(
                            suffixIcon: IconButton(
                              tooltip:
                                  _obscure ? 'Show password' : 'Hide password',
                              onPressed: () =>
                                  setState(() => _obscure = !_obscure),
                              icon: Icon(_obscure
                                  ? Icons.visibility_outlined
                                  : Icons.visibility_off_outlined),
                            ),
                          ),
                          validator: (value) => (value?.length ?? 0) >= 6
                              ? null
                              : 'Use at least 6 characters',
                        ),
                        if (_error case final error?) ...[
                          const SizedBox(height: 14),
                          Text(error,
                              style: const TextStyle(
                                  color: Color(0xFFB3261E),
                                  fontWeight: FontWeight.w600)),
                        ],
                        const SizedBox(height: 22),
                        SizedBox(
                          height: 52,
                          child: FilledButton(
                            onPressed: _saving ? null : _submit,
                            style: FilledButton.styleFrom(
                              backgroundColor: AppColors.primary,
                              textStyle: const TextStyle(
                                  fontSize: 16, fontWeight: FontWeight.w800),
                            ),
                            child: _saving
                                ? const SizedBox.square(
                                    dimension: 22,
                                    child: CircularProgressIndicator(
                                        color: Colors.white, strokeWidth: 2),
                                  )
                                : const Text('Create account'),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
}
