// 生成のモデルは null の項目を送らない (build.yaml の include_if_null) が、
// after は null で「先頭に置く」を表すので、null のまま送るよう手で書く
class MemberMove {
  const MemberMove({required this.id, required this.after});

  factory MemberMove.fromJson(Map<String, dynamic> json) =>
      MemberMove(id: json['id'] as String, after: json['after'] as String?);

  static const fromJsonFactory = MemberMove.fromJson;

  Map<String, dynamic> toJson() => {'id': id, 'after': after};

  final String id;

  /// この生徒の後ろに置く。null なら先頭に置く
  final String? after;

  @override
  bool operator ==(Object other) =>
      other is MemberMove && other.id == id && other.after == after;

  @override
  int get hashCode => Object.hash(id, after);
}
