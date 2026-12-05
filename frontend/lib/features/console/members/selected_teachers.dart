import 'package:nocsis/generated/api_client/api.models.swagger.dart';

/// 選んだ ID のうち、今の一覧にいる先生。選んだ後に一覧を読み直して、いなくなった人は数えず送らない
List<Teacher> selectedTeachers(List<Teacher> teachers, Set<String> selection) =>
    [
      for (final teacher in teachers)
        if (selection.contains(teacher.id)) teacher,
    ];
