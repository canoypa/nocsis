import 'dart:async';
import 'dart:convert';

import 'package:chopper/chopper.dart' show Response;
import 'package:nocsis/core/unexpected_failure.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nocsis/components/page_body.dart';
import 'package:nocsis/components/segmented_list.dart';
import 'package:nocsis/components/subpage_scaffold.dart';
import 'package:nocsis/core/in_app_navigation.dart';
import 'package:nocsis/core/page_operation.dart';
import 'package:nocsis/features/console/members/slack_provider.dart';
import 'package:nocsis/features/console/slack/scopes.dart';
import 'package:nocsis/features/console/slack/slack_integration_provider.dart';
import 'package:nocsis/features/console/slack/slack_notification_results_provider.dart';
import 'package:nocsis/generated/api_client/api.swagger.dart';
import 'package:nocsis/providers/api_client.dart';
import 'package:nocsis/providers/current_group_id.dart';
import 'package:nocsis/routes/router.dart';
import 'package:riverpod_annotation/experimental/scope.dart';

/// backend が受け付けるボットトークンの形。形の違うものは Slack に問い合わせずに知らせる
final _botToken = RegExp(r'^xoxb-[\w-]+$');

/// 貼ったトークンを Slack に問い合わせた結果
sealed class _Result {
  const _Result();
}

class _Checked extends _Result {
  final SlackTokenCheck check;

  /// 登録しているものと別のワークスペースのトークン
  final bool otherWorkspace;

  const _Checked(this.check, {this.otherWorkspace = false});
}

class _Malformed extends _Result {
  const _Malformed();
}

class _Unavailable extends _Result {
  const _Unavailable();
}

/// ボットトークンを登録・変更する。貼ったトークンの権限を下に出し、必須の権限があるときだけ保存できる
@Dependencies([currentGroupId])
class SlackTokenPage extends ConsumerStatefulWidget {
  /// 登録しているトークンを変えるか
  final bool change;

  const SlackTokenPage({super.key, required this.change});

  @override
  ConsumerState<SlackTokenPage> createState() => _SlackTokenPageState();
}

class _SlackTokenPageState extends ConsumerState<SlackTokenPage> {
  /// 打つたびに問い合わせないよう、手が止まるのを待つ
  static const _settle = Duration(milliseconds: 400);

  final _token = TextEditingController();
  bool _obscured = true;
  Timer? _wait;

  /// 遅れて届いた前のトークンの結果で、今のトークンの結果を上書きしないための番号
  int _asked = 0;
  bool _checking = false;
  bool _submitting = false;
  _Result? _result;

  @override
  void dispose() {
    _wait?.cancel();
    _token.dispose();
    super.dispose();
  }

  void _back(String groupId) => leaveToParent(
    context,
    goParent: () => ConsoleSlackPageRoute(groupId).go(context),
  );

  void _onChanged(String groupId) {
    _wait?.cancel();
    final token = _token.text.trim();
    final asked = ++_asked;
    setState(() {
      _result = null;
      _checking = false;
    });
    PageBody.clearProblem(context);
    if (token.isEmpty) return;
    _wait = Timer(_settle, () => _check(groupId, token, asked));
  }

  Future<void> _check(String groupId, String token, int asked) async {
    if (!_botToken.hasMatch(token) || token.length > 256) {
      setState(() => _result = const _Malformed());
      return;
    }
    setState(() => _checking = true);

    _Result result;
    try {
      final client = await ref.read(apiClientProvider.future);
      final response = await client.apiV1GroupsGroupIdSlackIntegrationCheckPost(
        groupId: groupId,
        body: SlackBotTokenJson(token: token),
      );
      result = _resultOf(response) ?? _unavailable(response);
    } catch (error, stack) {
      reportUnexpected(error, stack);
      result = const _Unavailable();
    }
    if (!mounted || asked != _asked) return;
    setState(() {
      _checking = false;
      _result = result;
    });
    if (result is _Unavailable) PageBody.showProblem(context);
  }

  _Unavailable _unavailable(Response<SlackTokenCheck> response) {
    reportUnexpectedResponse(response);
    return const _Unavailable();
  }

  /// 問い合わせの結果。409 と 400 の本文はエラーとして生のまま届く
  _Result? _resultOf(Response<SlackTokenCheck> response) {
    if (response.isSuccessful && response.body != null) {
      return _Checked(response.body!);
    }
    if (response.statusCode != 400 && response.statusCode != 409) return null;
    try {
      final body = jsonDecode(response.bodyString);
      if (body is! Map<String, dynamic>) return null;
      return _Checked(
        SlackTokenCheck.fromJson(body),
        otherWorkspace: response.statusCode == 409,
      );
    } on Object {
      // 形の違うトークンの 400 は、本文が SlackTokenCheck ではない
      return response.statusCode == 400 ? const _Malformed() : null;
    }
  }

  bool get _canSubmit {
    final result = _result;
    return !_checking &&
        !_submitting &&
        result is _Checked &&
        !result.otherWorkspace &&
        result.check.scopes?.chatWrite == true;
  }

  Future<void> _submit(String groupId) async {
    // Enter は前に描いたときのボタンの状態で呼ばれるので、今の状態で確かめ直す
    if (!_canSubmit) return;
    setState(() => _submitting = true);

    final token = _token.text.trim();
    final container = ProviderScope.containerOf(context, listen: false);
    _Result? rejected;
    final outcome = await runPageOperationOutcome(context, () async {
      try {
        final client = await container.read(apiClientProvider.future);
        final response = await client.apiV1GroupsGroupIdSlackIntegrationPut(
          groupId: groupId,
          body: SlackBotTokenJson(token: token),
        );
        if (response.isSuccessful) return OperationOutcome.succeeded;
        rejected = _resultOf(response);
        if (rejected != null) return OperationOutcome.rejected;
        reportUnexpectedResponse(response);
        return OperationOutcome.failed;
      } catch (error, stack) {
        reportUnexpected(error, stack);
        return OperationOutcome.failed;
      }
    });
    if (outcome != OperationOutcome.rejected) {
      container
        ..invalidate(slackIntegrationProvider(groupId))
        ..invalidate(slackMembersProvider(groupId))
        ..invalidate(slackNotificationResultsProvider(groupId));
    }
    if (!mounted) return;
    if (outcome == OperationOutcome.succeeded) {
      if (!isLeavingPage(context)) _back(groupId);
      return;
    }
    setState(() {
      _submitting = false;
      if (rejected case final rejected?) _result = rejected;
    });
  }

  @override
  Widget build(BuildContext context) {
    final groupId = ref.watch(currentGroupIdProvider);
    final result = _result;
    final check = result is _Checked ? result.check : null;
    final canSubmit = _canSubmit;

    return SubpageScaffold(
      onBack: () => _back(groupId),
      child: PageBody(
        title: widget.change ? 'ボットトークンを変更' : 'ボットトークンを登録',
        description: 'Slack app の管理画面 (api.slack.com/apps) の OAuth & Permissions にある Bot User OAuth Token を入力してください。',
        children: [
          TextField(
            controller: _token,
            enabled: !_submitting,
            autofocus: true,
            obscureText: _obscured,
            autocorrect: false,
            enableSuggestions: false,
            onChanged: (_) => _onChanged(groupId),
            onSubmitted: (_) => _submit(groupId),
            decoration: InputDecoration(
              labelText: 'ボットトークン',
              hintText: 'xoxb-',
              suffixIcon: IconButton(
                onPressed: () => setState(() => _obscured = !_obscured),
                tooltip: _obscured ? 'トークンを表示' : 'トークンを非表示',
                icon: Icon(
                  _obscured ? Symbols.visibility : Symbols.visibility_off,
                ),
              ),
              errorText: switch (result) {
                _Malformed() ||
                _Checked(
                  check: SlackTokenCheck(authenticated: false),
                ) => 'トークンが正しくありません。',
                _Checked(otherWorkspace: true) =>
                  '別のワークスペースのトークンです。ワークスペースを変えるには、先に今のトークンの登録を解除してください。',
                _Checked(:final check) when check.scopes?.chatWrite == false =>
                  '必要な権限が不足しています。',
                _ => null,
              },
            ),
          ),
          SegmentedList(
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: SlackScopes(checking: _checking, scopes: check?.scopes),
              ),
            ],
          ),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: FilledButton(
              onPressed: canSubmit ? () => _submit(groupId) : null,
              child: const Text('保存'),
            ),
          ),
        ],
      ),
    );
  }
}
