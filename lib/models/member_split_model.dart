class MemberSplitModel {
  const MemberSplitModel({
    required this.name,
    required this.share,
    this.memberId,
  });

  final String? memberId;
  final String name;
  final double share;

  factory MemberSplitModel.fromMap(Map<String, dynamic> map) {
    return MemberSplitModel(
      memberId: map['memberId'] as String?,
      name: map['name'] as String? ?? '',
      share: (map['share'] as num?)?.toDouble() ?? 0,
    );
  }

  Map<String, dynamic> toMap() => <String, dynamic>{
    if (memberId != null) 'memberId': memberId,
    'name': name,
    'share': share,
  };
}
