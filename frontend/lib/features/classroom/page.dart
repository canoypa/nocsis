import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:go_router/go_router.dart';
import 'package:nocsis/features/classroom/deployed_version.dart';
import 'package:nocsis/features/classroom/reload_page.dart';
import 'package:nocsis/features/classroom/display_binding_provider.dart';
import 'package:nocsis/providers/firebase.dart';
import 'package:nocsis/features/classroom/during_class_data_provider.dart';
import 'package:nocsis/providers/current_group_id.dart';
import 'package:nocsis/routes/router.dart';
import 'package:nocsis/features/classroom/classroom_screen.dart';
import 'package:nocsis/features/classroom/during_class_screen.dart';
import 'package:nocsis/themes/display.dart';
import 'package:riverpod_annotation/experimental/scope.dart';

@Dependencies([currentGroupId])
class ClassroomPage extends ConsumerStatefulWidget {
  const ClassroomPage({super.key});

  @override
  ConsumerState<ClassroomPage> createState() => _ClassroomPageState();
}

class _ClassroomPageState extends ConsumerState<ClassroomPage> {
  bool _isMouseMoving = false;
  Timer? _mouseTimer;

  final _httpClient = http.Client();

  // 他の画面に入れないのは、操作中に state が消えるため。この画面は主に
  // サイネージとして放置されるので、人がリロードするのを待てない
  late final _newVersionWatcher = NewVersionWatcher(
    current: builtVersion,
    fetchDeployed: () => fetchDeployedVersion(_httpClient, Uri.base),
    reload: reloadPage,
    interval: const Duration(hours: 1),
    // 授業中に画面が一瞬消えないよう、休み時間まで待つ
    canReload: () =>
        ref
            .read(duringClassDataProvider(ref.read(currentGroupIdProvider)))
            .value ==
        null,
  );

  @override
  void initState() {
    super.initState();
    _newVersionWatcher.start();
  }

  void _onMouseMove(PointerEvent details) {
    setState(() {
      _isMouseMoving = true;
    });

    _mouseTimer?.cancel();
    _mouseTimer = Timer(const Duration(seconds: 2), () {
      setState(() {
        _isMouseMoving = false;
      });
    });
  }

  @override
  void dispose() {
    _mouseTimer?.cancel();
    _newVersionWatcher.stop();
    _httpClient.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final groupId = ref.watch(currentGroupIdProvider);
    final user = ref.watch(firebaseAuthProvider).currentUser;
    final isDevice = user?.isAnonymous ?? false;
    if (user != null && isDevice) {
      // サインアウトすれば、ルーターが登録を待つ画面に戻す
      ref.listen(displayBoundProvider(user.uid, groupId), (_, next) {
        if (next.value == false) {
          ref.read(firebaseAuthProvider).signOut();
        }
      });
    }
    final duringClassData = ref
        .watch(duringClassDataProvider(groupId))
        .maybeWhen(data: (data) => data, orElse: () => null);

    // 終了のメニューは、教室ディスプレイ用の大きな文字でなく、普段の画面と同じテーマで出す
    final appTheme = Theme.of(context);

    return ScreenUtilInit(
      designSize: const Size(960, 540),
      builder: (context, child) {
        return Theme(
          data: createDisplayTheme(context),
          child: Scaffold(
            body: MouseRegion(
              onHover: _onMouseMove,
              child: Stack(
                children: [
                  AnimatedOpacity(
                    opacity: duringClassData == null ? 1 : 0,
                    duration: const Duration(milliseconds: 300),
                    child: const ClassroomScreen(),
                  ),
                  AnimatedOpacity(
                    opacity: duringClassData == null ? 0 : 1,
                    duration: const Duration(milliseconds: 300),
                    child: DuringClassScreen(data: duringClassData),
                  ),
                  // 端末の匿名アカウントは人の画面を持たないので、出る先が無い
                  if (!isDevice)
                    Theme(
                      data: appTheme,
                      // 文字の土台 (DefaultTextStyle) も普段のテーマにする
                      child: Material(
                        type: MaterialType.transparency,
                        child: AnimatedOpacity(
                          opacity: _isMouseMoving ? 1 : 0,
                          duration: const Duration(milliseconds: 100),
                          child: Padding(
                            padding: const EdgeInsets.all(24),
                            child: Align(
                              alignment: Alignment.topLeft,
                              child: Container(
                                constraints: const BoxConstraints(
                                  maxWidth: 600,
                                ),
                                decoration: BoxDecoration(
                                  color: appTheme
                                      .colorScheme
                                      .surfaceContainerHighest,
                                  border: Border.all(
                                    width: 2,
                                    color: appTheme.colorScheme.outline,
                                  ),
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                padding: const EdgeInsets.all(16),
                                child: ListView(
                                  physics: const NeverScrollableScrollPhysics(),
                                  shrinkWrap: true,
                                  children: [
                                    ListTile(
                                      title: const Text('教室ディスプレイを終了'),
                                      onTap: () {
                                        if (GoRouter.of(context).canPop()) {
                                          GoRouter.of(context).pop();
                                        } else {
                                          PersonalHomePageRoute(groupId)
                                              .go(context);
                                        }
                                      },
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
