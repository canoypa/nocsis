import 'package:material_ui/material_ui.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:flutter/services.dart';
import 'package:nocsis/core/window_size_class.dart';

class LoginForm extends StatefulWidget {
  /// 大きい画面で入力欄やボタンが横に間延びしないよう、中身の幅を抑える
  static const maxWidth = 412.0;

  final String title;
  final String? description;
  final VoidCallback onGoogleLogin;

  /// ログインできたら true を返す。true のときだけパスワードマネージャーに保存を促す。
  final Future<bool> Function(String email, String password) onPasswordLogin;

  /// ログインするアカウントが決まっているときのメールアドレス。入力欄を出さず、このアドレスでログインする
  final String? email;

  /// Google でのログインが失敗した理由。Google のボタンの下に出す
  final String? googleError;

  /// メールアドレスとパスワードでのログインが失敗した理由。パスワードの欄の下に出す
  final String? passwordError;

  const LoginForm({
    super.key,
    this.title = 'ログイン',
    this.description,
    required this.onGoogleLogin,
    required this.onPasswordLogin,
    this.email,
    this.googleError,
    this.passwordError,
  });

  @override
  State<LoginForm> createState() => _LoginFormState();
}

class _LoginFormState extends State<LoginForm> {
  final _formKey = GlobalKey<FormState>();
  final _passwordFocusNode = FocusNode();

  bool invisiblePassword = true;

  final emailFieldController = TextEditingController();
  final passwordFieldController = TextEditingController();

  void _togglePasswordVisibility() {
    setState(() {
      invisiblePassword = invisiblePassword ? false : true;
    });
  }

  IconData _passwordVisibilityIcon() {
    if (invisiblePassword) {
      return Symbols.visibility_off;
    } else {
      return Symbols.visibility;
    }
  }

  String? _validateEmailField(String? value) {
    if (value == null || value.isEmpty) {
      return 'メールアドレスを入力してください';
    }

    return null;
  }

  String? _validatePasswordField(String? value) {
    if (value == null || value.isEmpty) {
      return 'パスワードを入力してください';
    }

    return null;
  }

  @override
  void dispose() {
    _passwordFocusNode.dispose();
    emailFieldController.dispose();
    passwordFieldController.dispose();
    super.dispose();
  }

  Future<void> _onEmailAndPasswordFormSubmitted(
    String email,
    String password,
  ) async {
    if (!_formKey.currentState!.validate()) {
      return;
    }

    if (await widget.onPasswordLogin(widget.email ?? email, password)) {
      // メールアドレスの欄がないときに保存させると、ユーザー名のない項目ができる
      TextInput.finishAutofillContext(shouldSave: widget.email == null);
    }
  }

  Widget _intro() {
    final textTheme = Theme.of(context).textTheme;
    final colorScheme = Theme.of(context).colorScheme;
    final sizeClass = context.windowSizeClass;
    final description = widget.description;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: sizeClass < .medium ? 40 : 24,
      children: [
        Row(
          spacing: 16,
          children: [
            Image.asset(
              "assets/images/Icon-192.png",
              width: 40,
              excludeFromSemantics: true,
            ),
            Text('Nocsis', style: textTheme.titleMedium),
          ],
        ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 8,
          children: [
            // M3 の既定の字間は欧文向けで、和文では間延びする
            Text(
              widget.title,
              style:
                  (sizeClass >= .expanded
                          ? textTheme.displaySmall
                          : textTheme.headlineSmall)
                      ?.copyWith(letterSpacing: 0),
            ),
            if (description != null)
              Text(
                description,
                style: textTheme.bodyMedium?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
          ],
        ),
      ],
    );
  }

  Widget _orDivider() {
    final textTheme = Theme.of(context).textTheme;
    final colorScheme = Theme.of(context).colorScheme;

    return Row(
      children: [
        const Expanded(child: Divider()),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Text(
            'または',
            style: textTheme.labelMedium?.copyWith(
              color: colorScheme.onSurfaceVariant,
            ),
          ),
        ),
        const Expanded(child: Divider()),
      ],
    );
  }

  Widget _actions() {
    final colorScheme = Theme.of(context).colorScheme;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 8,
          children: [
            // G ロゴは色付きの背景に置けないので、tonal ではなく surface の塗りにする
            OutlinedButton(
              onPressed: widget.onGoogleLogin,
              style: OutlinedButton.styleFrom(
                backgroundColor: colorScheme.surface,
                foregroundColor: colorScheme.onSurface,
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Image.asset(
                    "assets/images/google/google.png",
                    width: 20,
                    height: 20,
                    excludeFromSemantics: true,
                  ),
                  const SizedBox(width: 10),
                  const Text("Google で続行"),
                ],
              ),
            ),
            if (widget.googleError case final error?)
              // 入力欄の下の文と同じ位置にそろえる
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                // 入力欄の下の文と同じく、出たときに読み上げる
                child: Semantics(
                  liveRegion: true,
                  child: Text(
                    error,
                    style: Theme.of(context).textTheme.bodySmall
                        ?.copyWith(color: colorScheme.error),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 32),
        _orDivider(),
        const SizedBox(height: 32),
        Form(
          key: _formKey,
          child: AutofillGroup(
            // 既定の commit だと、失敗した入力や Google でのログインでも保存を促してしまう
            onDisposeAction: AutofillContextAction.cancel,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 24,
              children: [
                if (widget.email == null)
                  TextFormField(
                    controller: emailFieldController,
                    autofillHints: const [AutofillHints.username],
                    keyboardType: TextInputType.emailAddress,
                    autovalidateMode: AutovalidateMode.onUserInteraction,
                    decoration: const InputDecoration(
                      border: OutlineInputBorder(),
                      labelText: 'メールアドレス',
                    ),
                    validator: _validateEmailField,
                    onFieldSubmitted: (value) {
                      FocusScope.of(context).requestFocus(_passwordFocusNode);
                    },
                  ),
                TextFormField(
                  controller: passwordFieldController,
                  autofillHints: const [AutofillHints.password],
                  autovalidateMode: AutovalidateMode.onUserInteraction,
                  focusNode: _passwordFocusNode,
                  decoration: InputDecoration(
                    border: const OutlineInputBorder(),
                    labelText: 'パスワード',
                    errorText: widget.passwordError,
                    suffixIcon: IconButton(
                      onPressed: _togglePasswordVisibility,
                      icon: Icon(_passwordVisibilityIcon()),
                    ),
                  ),
                  obscureText: invisiblePassword,
                  validator: _validatePasswordField,
                  onFieldSubmitted: (value) {
                    _onEmailAndPasswordFormSubmitted(
                      emailFieldController.text,
                      passwordFieldController.text,
                    );
                  },
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 24),
        FilledButton(
          onPressed: () {
            _onEmailAndPasswordFormSubmitted(
              emailFieldController.text,
              passwordFieldController.text,
            );
          },
          child: const Text('ログイン'),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: LoginForm.maxWidth),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 32,
          children: [_intro(), _actions()],
        ),
      ),
    );
  }
}
