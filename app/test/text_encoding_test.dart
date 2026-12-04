import 'dart:convert';
import 'dart:typed_data';

import 'package:fast_gbk/fast_gbk.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:this_note/src/services/text_encoding.dart';

void main() {
  test('UTF-8、UTF-8 BOM 与 GBK 文本都能正确解码', () {
    const text = '《十年以内》\n第一段。';
    expect(decodeTextBytes(Uint8List.fromList(utf8.encode(text))), text);
    expect(
      decodeTextBytes(
        Uint8List.fromList([0xEF, 0xBB, 0xBF, ...utf8.encode(text)]),
      ),
      text,
    );
    expect(decodeTextBytes(Uint8List.fromList(gbk.encode(text))), text);
  });

  test('UTF-16LE BOM 的记事本文件能正确解码', () {
    const text = '中文测试';
    final units = text.codeUnits;
    final bytes = <int>[0xFF, 0xFE];
    for (final unit in units) {
      bytes
        ..add(unit & 0xFF)
        ..add(unit >> 8);
    }
    expect(decodeTextBytes(Uint8List.fromList(bytes)), text);
  });

  test('损坏的字节不会抛异常', () {
    final decoded = decodeTextBytes(
      Uint8List.fromList([0xE4, 0xB8, 0xAD, 0xFF, 0xFE, 0x00]),
    );
    expect(decoded, isNotEmpty);
  });
}
