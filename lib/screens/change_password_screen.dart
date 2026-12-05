import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/owner_backend.dart';
import '../core/owner_l10n.dart';
import '../core/owner_state.dart';
import '../core/owner_theme.dart';

class OwnerChangePasswordScreen extends StatefulWidget {
  const OwnerChangePasswordScreen({super.key});

  @override
  State<OwnerChangePasswordScreen> createState() =>
      _OwnerChangePasswordScreenState();
}

class _OwnerChangePasswordScreenState extends State<OwnerChangePasswordScreen> {
  final _form = GlobalKey<FormState>();
  final _current = TextEditingController();
  final _password = TextEditingController();
  final _confirmation = TextEditingController();
  bool _busy = false;
  bool _visible = false;
  String? _error;

  @override
  void dispose() {
    _current.dispose();
    _password.dispose();
    _confirmation.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_busy || !_form.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await OwnerBackend.changePassword(_current.text, _password.text);
      if (!mounted) return;
      TextInput.finishAutofillContext();
      _current.clear();
      _password.clear();
      _confirmation.clear();
      Navigator.of(context).pop(true);
    } catch (error) {
      if (mounted) {
        setState(() => _error = error is OwnerApiException
            ? error.message
            : 'Не удалось изменить пароль. Попробуйте ещё раз.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = OwnerScope.of(context);
    String tr(String text) => OwnerL10n.tr(state.language, text);

    return PopScope(
      canPop: !_busy,
      child: Scaffold(
        appBar: AppBar(title: Text(tr('Изменить пароль'))),
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 430),
                child: AutofillGroup(
                  onDisposeAction: AutofillContextAction.cancel,
                  child: Form(
                    key: _form,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(tr(
                            'Новый пароль будет действовать на сайте и в SH Owner.')),
                        const SizedBox(height: 20),
                        TextFormField(
                          controller: _current,
                          decoration:
                              InputDecoration(labelText: tr('Текущий пароль')),
                          obscureText: !_visible,
                          enableSuggestions: false,
                          autocorrect: false,
                          enabled: !_busy,
                          autofillHints: const [AutofillHints.password],
                          textInputAction: TextInputAction.next,
                          validator: (value) => value == null || value.isEmpty
                              ? tr('Введите текущий пароль.')
                              : null,
                        ),
                        const SizedBox(height: 14),
                        TextFormField(
                          controller: _password,
                          decoration:
                              InputDecoration(labelText: tr('Новый пароль')),
                          obscureText: !_visible,
                          enableSuggestions: false,
                          autocorrect: false,
                          enabled: !_busy,
                          autofillHints: const [AutofillHints.newPassword],
                          textInputAction: TextInputAction.next,
                          validator: (value) {
                            if (value == null || value.length < 8) {
                              return tr(
                                  'Пароль должен содержать минимум 8 символов.');
                            }
                            if (value == _current.text) {
                              return tr(
                                  'Новый пароль должен отличаться от текущего.');
                            }
                            return null;
                          },
                        ),
                        const SizedBox(height: 14),
                        TextFormField(
                          controller: _confirmation,
                          decoration: InputDecoration(
                              labelText: tr('Повторите пароль')),
                          obscureText: !_visible,
                          enableSuggestions: false,
                          autocorrect: false,
                          enabled: !_busy,
                          autofillHints: const [AutofillHints.newPassword],
                          onFieldSubmitted: (_) => _save(),
                          validator: (value) => value != _password.text
                              ? tr('Пароли не совпадают.')
                              : null,
                        ),
                        CheckboxListTile(
                          contentPadding: EdgeInsets.zero,
                          controlAffinity: ListTileControlAffinity.leading,
                          title: Text(tr('Показать пароль')),
                          value: _visible,
                          onChanged: (value) =>
                              setState(() => _visible = value ?? false),
                        ),
                        if (_error != null)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 12),
                            child: Semantics(
                              liveRegion: true,
                              child: Text(tr(_error!),
                                  style: const TextStyle(
                                      color: OwnerPalette.error)),
                            ),
                          ),
                        FilledButton(
                          onPressed: _busy ? null : _save,
                          child: Text(tr(_busy
                              ? 'Сохраняем пароль...'
                              : 'Сохранить пароль')),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
