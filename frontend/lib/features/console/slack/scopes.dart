import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nocsis/generated/api_client/api.models.swagger.dart';

/// Nocsis が使う権限のそれぞれと、あるかどうか。登録の画面と登録済みの画面で同じ一覧を出す。
/// 必須を先に、必須と任意のそれぞれの中は scope の名前の順に並べる
class SlackScopes extends StatelessWidget {
  final bool checking;

  /// null はまだ確かめていない
  final SlackTokenCheck$Scopes? scopes;

  const SlackScopes({super.key, required this.checking, required this.scopes});

  @override
  Widget build(BuildContext context) {
    final scopes = this.scopes;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _Scope(
          checking: checking,
          granted: scopes?.chatWrite,
          required: true,
          scope: 'chat:write',
          use: '日直とイベントの通知を送るのに使います。',
        ),
        _Scope(
          checking: checking,
          granted: scopes?.channelsRead,
          required: false,
          scope: 'channels:read',
          use: '通知の送り先のチャンネルを一覧から選ぶのに使います。',
        ),
        _Scope(
          checking: checking,
          granted: scopes?.chatWriteCustomize,
          required: false,
          scope: 'chat:write.customize',
          use: '通知の送り主の名前とアイコンに使います。',
        ),
        _Scope(
          checking: checking,
          granted: scopes?.teamRead,
          required: false,
          scope: 'team:read',
          use: 'ワークスペースのアイコンの表示に使います。',
        ),
        _Scope(
          checking: checking,
          granted: scopes?.usersRead,
          required: false,
          scope: 'users:read',
          use: 'メンバーの画面で Slack アカウントを検索するのに使います。',
        ),
      ],
    );
  }
}

class _Scope extends StatelessWidget {
  final bool checking;

  /// null はまだ確かめていない
  final bool? granted;
  final bool required;
  final String scope;
  final String use;

  const _Scope({
    required this.checking,
    required this.granted,
    required this.required,
    required this.scope,
    required this.use,
  });

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: checking
          ? const CheckingIndicator()
          : Icon(
              switch (granted) {
                null => Symbols.radio_button_unchecked,
                true => Symbols.check_circle,
                false when required => Symbols.cancel,
                false => Symbols.do_not_disturb_on,
              },
              color: switch (granted) {
                true => colors.primary,
                false when required => colors.error,
                _ => colors.onSurfaceVariant,
              },
            ),
      title: Text.rich(
        TextSpan(
          children: [
            TextSpan(text: scope),
            TextSpan(
              text: required ? '  必須' : '  任意',
              style: TextStyle(color: colors.onSurfaceVariant),
            ),
          ],
        ),
      ),
      subtitle: Text(use),
    );
  }
}

/// Slack に確かめている間、アイコンの代わりに回す印
class CheckingIndicator extends StatelessWidget {
  const CheckingIndicator({super.key});

  @override
  Widget build(BuildContext context) {
    return const Padding(
      padding: EdgeInsets.all(2),
      child: SizedBox.square(
        dimension: 20,
        child: CircularProgressIndicator(strokeWidth: 2),
      ),
    );
  }
}
