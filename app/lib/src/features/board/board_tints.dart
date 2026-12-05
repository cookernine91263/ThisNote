import 'dart:ui' show Color;

import '../../core/i18n.dart';

/// 一张纸的颜色。只在纸面底色上做变化，字仍然用墨色，
/// 所以同一种色值在浅色、深色画布上都读得清。
class BoardTint {
  const BoardTint({
    required this.id,
    required this.color,
    required this.label,
    required this.english,
  });

  final String id;
  final Color color;
  final String label;
  final String english;
}

const List<BoardTint> boardTints = <BoardTint>[
  BoardTint(
    id: 'paper',
    color: Color(0xFFFEFEFE),
    label: '素白',
    english: 'White',
  ),
  BoardTint(
    id: 'cream',
    color: Color(0xFFFBF2DF),
    label: '米黄',
    english: 'Cream',
  ),
  BoardTint(
    id: 'sage',
    color: Color(0xFFEEF2E6),
    label: '竹青',
    english: 'Bamboo',
  ),
  BoardTint(
    id: 'rose',
    color: Color(0xFFF8E9E3),
    label: '藕荷',
    english: 'Lotus',
  ),
  BoardTint(
    id: 'blue',
    color: Color(0xFFECEFF4),
    label: '黛蓝',
    english: 'Slate',
  ),
];

BoardTint boardTintOf(String id) {
  for (final tint in boardTints) {
    if (tint.id == id) return tint;
  }
  return boardTints.first;
}

Color boardTintColor(String id) => boardTintOf(id).color;

String boardTintLabel(String id) => _t(boardTintOf(id).label);

const Map<String, String> _en = <String, String>{
  '素白': 'White',
  '米黄': 'Cream',
  '竹青': 'Bamboo',
  '藕荷': 'Lotus',
  '黛蓝': 'Slate',
};

String _t(String zh, [Map<String, Object?>? args]) => tr(zh, args, _en);
