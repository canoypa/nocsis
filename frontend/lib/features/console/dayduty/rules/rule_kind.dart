import 'package:nocsis/generated/api_client/api.swagger.dart';
import 'package:nocsis/routes/router.dart';

/// 日直の決まりの種類。生徒を指さない決まりは日直のない日、指す決まりは生徒ごとの日直をしない日
enum RuleKind {
  noDuty(
    title: '日直のない日',
    description: '決めた日には日直を置かず、誰の番も使いません。',
    noun: '日直のない日',
  ),
  exclusion(
    title: '日直をしない日',
    description: '決めた日には、その生徒を日直に選びません。',
    noun: '日直をしない日',
  );

  /// 一覧の見出し
  final String title;
  final String description;

  /// 追加・変更・削除の見出しに入れる名前
  final String noun;

  const RuleKind({
    required this.title,
    required this.description,
    required this.noun,
  });

  bool matches(DaydutyRule rule) => (rule.member == null) == (this == noDuty);

  String listLocation(String groupId) => switch (this) {
    noDuty => DaydutyNoDutyDaysPageRoute(groupId).location,
    exclusion => DaydutyExclusionsPageRoute(groupId).location,
  };

  String newLocation(String groupId) => switch (this) {
    noDuty => NewDaydutyNoDutyDayPageRoute(groupId).location,
    exclusion => NewDaydutyExclusionPageRoute(groupId).location,
  };

  String editLocation(String groupId, String ruleId) => switch (this) {
    noDuty => EditDaydutyNoDutyDayPageRoute(groupId, ruleId).location,
    exclusion => EditDaydutyExclusionPageRoute(groupId, ruleId).location,
  };
}
