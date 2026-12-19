import 'package:nocsis/core/unexpected_failure.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nocsis/components/page_body.dart';
import 'package:nocsis/components/subpage_scaffold.dart';
import 'package:nocsis/core/in_app_navigation.dart';
import 'package:nocsis/core/page_operation.dart';
import 'package:nocsis/features/console/displays/display_name.dart';
import 'package:nocsis/features/console/displays/register/camera_availability.dart';
import 'package:nocsis/features/console/displays/register/camera_availability_provider.dart';
import 'package:nocsis/features/console/displays/register/code_field.dart';
import 'package:nocsis/features/console/displays/register/code_scanner.dart';
import 'package:nocsis/features/console/displays/register/touch_device_provider.dart';
import 'package:nocsis/core/route_access.dart';
import 'package:nocsis/core/window_size_class.dart';
import 'package:nocsis/generated/api_client/api.models.swagger.dart';
import 'package:nocsis/providers/api_client.dart';
import 'package:nocsis/providers/current_group_id.dart';
import 'package:nocsis/providers/displays.dart';
import 'package:nocsis/providers/me.dart';
import 'package:nocsis/routes/router.dart';
import 'package:riverpod_annotation/experimental/scope.dart';

@Dependencies([currentGroupId])
class RegisterDisplayPage extends ConsumerStatefulWidget {
  /// 教室ディスプレイの QR コードから開いたときのコード
  final String? code;

  const RegisterDisplayPage({super.key, this.code});

  @override
  ConsumerState<RegisterDisplayPage> createState() =>
      _RegisterDisplayPageState();
}

class _RegisterDisplayPageState extends ConsumerState<RegisterDisplayPage> {
  late final _code = TextEditingController(text: widget.code);
  final _name = TextEditingController();
  bool _submitting = false;
  String? _error;

  bool get _canSubmit =>
      !_submitting &&
      RegExp(r'^\d{6}$').hasMatch(_code.text) &&
      (_name.text.trim().isEmpty || isValidDisplayName(_name.text));

  @override
  void dispose() {
    _code.dispose();
    _name.dispose();
    super.dispose();
  }

  void _onScanned(String code) {
    setState(() {
      _code.text = code;
      _error = null;
    });
  }

  @override
  void didUpdateWidget(RegisterDisplayPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    // 開いたまま別の QR コードから開き直したとき、画面は作り直されない
    final code = widget.code;
    if (code != null && code != oldWidget.code) {
      _code.text = code;
      _error = null;
    }
  }

  /// URL や QR コードから直接開いたときも、一覧へ戻る
  void _back(String groupId) => leaveToParent(
    context,
    goParent: () => ConsoleDisplaysPageRoute(groupId).go(context),
  );

  Future<void> _submit() async {
    final groupId = ref.read(currentGroupIdProvider);
    setState(() {
      _submitting = true;
      _error = null;
    });

    final code = _code.text;
    final name = _name.text.trim();
    final container = ProviderScope.containerOf(context, listen: false);
    int? rejected;
    final outcome = await runPageOperationOutcome(context, () async {
      try {
        final client = await container.read(apiClientProvider.future);
        final response = await client.apiV1GroupsGroupIdDisplaysPost(
          groupId: groupId,
          body: DisplayCreateJson(code: code, name: name),
        );
        if (response.isSuccessful) return OperationOutcome.succeeded;
        if (response.statusCode case 404 || 429) {
          rejected = response.statusCode;
          return OperationOutcome.rejected;
        }
        reportUnexpectedResponse(response);
        return OperationOutcome.failed;
      } catch (error, stack) {
        reportUnexpected(error, stack);
        return OperationOutcome.failed;
      }
    });
    if (outcome != OperationOutcome.rejected) {
      container.invalidate(displaysProvider(groupId));
    }
    if (!mounted) return;
    if (outcome == OperationOutcome.succeeded) {
      if (!isLeavingPage(context)) _back(groupId);
      return;
    }

    setState(() {
      _submitting = false;
      _error = switch (rejected) {
        404 => 'コードが違うか、期限が切れています。ディスプレイのコードを確かめてください。',
        429 => '間違いが続いたため、少し時間をおいてから入力してください。',
        _ => null,
      };
    });
  }

  @override
  Widget build(BuildContext context) {
    // スマートフォンやタブレットでは、教室ディスプレイの前に立ってカメラで読み取れる。
    // QR コードから開いたときは、もう読み取ってある。
    // 読み取りの欄は、カメラがあるか分かる前から場所をとっておく。指で操作する端末なら、ほぼカメラがある
    final touch = ref.watch(touchDeviceProvider);
    final camera = ref.watch(cameraAvailabilityProvider).value;
    final canScan =
        widget.code == null && touch && camera != CameraAvailability.none;
    final compact = context.windowSizeClass < .medium;
    final groupId = ref.watch(currentGroupIdProvider);
    final uid = ref.watch(currentUidProvider);
    final me = uid == null ? null : ref.watch(meProvider(uid)).value;
    // 登録できるグループが1つなら、選ぶものは無い
    final groups = [
      if (me != null)
        for (final membership in me.memberships)
          if (canRegisterDisplay(me, membership.group.id)) membership.group,
    ];

    return SubpageScaffold(
      onBack: () => _back(groupId),
      child: PageBody(
        title: '教室ディスプレイを登録',
        description: switch ((widget.code, canScan)) {
          (_?, _) => 'ディスプレイに表示されているコードと同じか確かめてください。',
          (null, true) => 'ディスプレイに表示されている QR コードを読み取るか、コードを入力してください。',
          (null, false) => 'ディスプレイに表示されているコードを入力してください。',
        },
        children: [
          ConstrainedBox(
            // スマホでは余白の内側いっぱいに広げ、広い幅ではコードのマスの大きさで止める
            constraints: BoxConstraints(
              maxWidth: compact ? double.infinity : CodeField.width,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 40,
              children: [
                if (canScan)
                  CodeScanner(
                    availability: camera,
                    onCode: _onScanned,
                    onRefused: () => ref.invalidate(cameraAvailabilityProvider),
                  ),
                CodeField(
                  controller: _code,
                  errorText: _error,
                  // 開いてすぐキーボードが出ると、カメラの映像が隠れる
                  autofocus: !canScan && _code.text.isEmpty,
                  onChanged: (_) => setState(() {}),
                  onSubmitted: () => _canSubmit ? _submit() : null,
                ),
                if (groups.length > 1)
                  DropdownMenu<String>(
                    expandedInsets: EdgeInsets.zero,
                    label: const Text('グループ'),
                    trailingIcon: const Icon(Symbols.arrow_drop_down),
                    selectedTrailingIcon: const Icon(Symbols.arrow_drop_up),
                    initialSelection: groupId,
                    // 登録の返事を待つ間に切り替えると、別のグループの一覧へ戻ってしまう
                    enabled: !_submitting,
                    onSelected: (value) {
                      if (value == null || value == groupId) return;
                      // 手で打ったコードを渡すと、QR コードから開いた画面になってしまう
                      RegisterDisplayPageRoute(
                        value,
                        code: widget.code,
                      ).go(context);
                    },
                    dropdownMenuEntries: [
                      for (final group in groups)
                        DropdownMenuEntry(value: group.id, label: group.name),
                    ],
                  ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 16,
                  children: [
                    TextField(
                      controller: _name,
                      maxLength: 50,
                      onChanged: (_) => setState(() {}),
                      onSubmitted: (_) => _canSubmit ? _submit() : null,
                      decoration: const InputDecoration(labelText: '名前（任意）'),
                    ),
                    FilledButton(
                      onPressed: _canSubmit ? _submit : null,
                      child: const Text('登録'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
