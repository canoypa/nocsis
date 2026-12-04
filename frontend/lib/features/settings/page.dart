import 'package:collection/collection.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nocsis/components/page_title.dart';
import 'package:nocsis/features/settings/google_account_token_provider.dart';
import 'package:nocsis/custom_icons.dart';
import 'package:nocsis/features/settings/user_provider.dart';
import 'package:nocsis/routes/router.dart';
import 'package:nocsis/core/window_size_class.dart';
import 'package:nocsis/features/settings/auth_time_provider.dart';
import 'package:nocsis/features/settings/google_account_swap_provider.dart';
import 'package:nocsis/features/settings/replace_google_account.dart';
import 'package:nocsis/features/settings/google_account_picker_loaded_provider.dart';

String _groupId(BuildContext context) =>
    GoRouterState.of(context).pathParameters['groupId']!;

class SettingsTopPage extends ConsumerWidget {
  const SettingsTopPage({super.key});

  Future<void> _onReplaceGoogleAccountPressed(
    BuildContext context,
    WidgetRef ref,
  ) async {
    final container = ProviderScope.containerOf(context, listen: false);
    final messenger = ScaffoldMessenger.of(context);
    final swapState = ref.read(googleAccountSwapStateProvider.notifier);
    swapState.set(GoogleAccountSwapState.choosing);

    final router = GoRouter.of(context);
    final groupId = _groupId(context);
    // ログインし直したあとは、アカウントを選ぶボタンのあるダイアログに移る
    final reauthentication = ReauthenticationPageRoute(
      groupId,
      continueUri: Uri.parse(ReplaceGoogleAccountDialogRoute(groupId).location),
    );

    try {
      if (!loggedInRecently(ref.read(authTimeProvider).value)) {
        reauthentication.push(context);
        return;
      }

      // ポップアップは押した直後にしか開けないので、アカウント選択より前に await しない
      final accessToken = await ref.read(pickGoogleAccountTokenProvider)();
      if (accessToken == null) return;

      final result = await submitGoogleAccount(
        container,
        messenger,
        accessToken,
      );
      // 選んでいる間にログインから時間がたったときは、再ログインからやり直す
      if (result == ReplaceGoogleAccountResult.requiresRecentLogin) {
        router.push(reauthentication.location);
      }
    } finally {
      swapState.set(GoogleAccountSwapState.idle);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(authenticatedUserProvider);

    final googleEmail = user.providerData
        .firstWhereOrNull((e) => e.providerId == GoogleAuthProvider.PROVIDER_ID)
        ?.email;

    final pickerLoaded = ref.watch(googleAccountPickerLoadedProvider).hasValue;
    final swapState = ref.watch(googleAccountSwapStateProvider);
    final replacing = swapState == GoogleAccountSwapState.replacing;
    ref.watch(authTimeProvider);
    final compact = context.windowSizeClass < .medium;

    return Align(
      alignment: Alignment.topLeft,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 800),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const PageTitle('設定'),
            const SizedBox(height: 48),
            const SectionTitle('アカウント'),
            const SizedBox(height: 24),
            Container(
              width: double.infinity,
              decoration: BoxDecoration(
                border: Border.all(
                  color: Theme.of(context).colorScheme.outlineVariant,
                ),
                borderRadius: BorderRadius.circular(12),
              ),
              padding: const EdgeInsets.all(16),
              child: _ActionRow(
                compact: compact,
                content: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'メールアドレス',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 4),
                    Text(user.email ?? ''),
                  ],
                ),
                action: TextButton(
                  onPressed: () {
                    ChangeEmailDialogRoute(_groupId(context)).push(context);
                  },
                  child: const Text('変更する'),
                ),
              ),
            ),
            const SizedBox(height: 48),
            const SectionTitle('ログイン'),
            const SizedBox(height: 24),
            Container(
              decoration: BoxDecoration(
                border: Border.all(
                  color: Theme.of(context).colorScheme.outlineVariant,
                ),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: _ActionRow(
                      compact: compact,
                      content: Row(
                        children: [
                          const Icon(CustomIcons.google),
                          const SizedBox(width: 16),
                          Flexible(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text('Google'),
                                if (replacing)
                                  // メールアドレスの行と同じ高さ
                                  Container(
                                    width: 200,
                                    height: 16,
                                    margin: const EdgeInsets.symmetric(
                                      vertical: 2,
                                    ),
                                    decoration: BoxDecoration(
                                      color: Theme.of(context)
                                          .colorScheme
                                          .surfaceContainerHighest,
                                      borderRadius: BorderRadius.circular(4),
                                    ),
                                  )
                                else if (googleEmail != null)
                                  Text(
                                    googleEmail,
                                    style: Theme.of(context)
                                        .textTheme
                                        .bodyMedium
                                        ?.copyWith(
                                          color: Theme.of(context)
                                              .colorScheme
                                              .onSurfaceVariant,
                                        ),
                                  ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      action: TextButton(
                        onPressed:
                            pickerLoaded &&
                                swapState == GoogleAccountSwapState.idle
                            ? () => _onReplaceGoogleAccountPressed(context, ref)
                            : null,
                        child: const Text("別アカウントと連携する"),
                      ),
                    ),
                  ),
                  const Divider(),
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: _ActionRow(
                      compact: compact,
                      content: const Row(
                        children: [
                          Icon(Symbols.password),
                          SizedBox(width: 8),
                          Text('パスワード'),
                        ],
                      ),
                      action: TextButton(
                        onPressed: () {
                          ChangePasswordDialogRoute(_groupId(context))
                              .push(context);
                        },
                        child:
                            user.providerData.any(
                              (e) => e.providerId == 'password',
                            )
                            ? const Text('変更する')
                            : const Text('設定する'),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 狭い幅ではボタンを次の行に回す
class _ActionRow extends StatelessWidget {
  final bool compact;
  final Widget content;
  final Widget action;

  const _ActionRow({
    required this.compact,
    required this.content,
    required this.action,
  });

  @override
  Widget build(BuildContext context) {
    if (compact) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [content, const SizedBox(height: 8), action],
      );
    }
    return Row(
      children: [
        Expanded(child: content),
        const SizedBox(width: 16),
        action,
      ],
    );
  }
}
