import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:this_note/src/core/format.dart';
import 'package:this_note/src/data/models.dart';
import 'package:this_note/src/data/repository.dart';
import 'package:this_note/src/services/lan_bundle.dart';
import 'package:this_note/src/services/lan_transfer.dart';

void main() {
  Future<NoteStore> freshStore() async {
    final temp = await Directory.systemTemp.createTemp('thisnote-lan-');
    addTearDown(() {
      try {
        temp.deleteSync(recursive: true);
      } catch (_) {}
    });
    final store = NoteStore(rootOverride: temp.path);
    await store.init();
    return store;
  }

  test('整包往返保留正文、标签与图片', () async {
    final source = await freshStore();
    final image = await source.saveAsset(
      Uint8List.fromList(List<int>.generate(64, (i) => i)),
      'png',
    );
    final now = DateTime(2026, 12, 5, 10, 30);
    final note = Note(
      id: 'original-id',
      title: '带去另一台设备',
      delta: [
        {'insert': '第一段\n'},
        {
          'insert': {'image': image},
        },
        {'insert': '\n'},
      ],
      text: '第一段',
      kind: NoteKind.essay,
      tags: const ['随笔', '测试'],
      createdAt: now,
      updatedAt: now,
      day: dayKey(now),
      words: 3,
    );
    await source.saveNote(note);

    final bytes = await buildLanBundle(source, [note], from: 'DESKTOP-TEST');
    final target = await freshStore();
    final imported = await importLanBundle(target, bytes);

    expect(imported, hasLength(1));
    final received = imported.single;
    expect(received.id, isNot('original-id'));
    expect(received.title, '带去另一台设备');
    expect(received.kind, NoteKind.essay);
    expect(received.tags, ['随笔', '测试']);
    expect(received.text, '第一段');
    expect(received.updatedAt, now);

    final embed = (received.delta[1] as Map)['insert'] as Map;
    final imagePath = embed['image'] as String;
    expect(imagePath, startsWith('assets/'));
    expect(imagePath, isNot(image));
    final copied = File(target.resolveAsset(imagePath));
    expect(await copied.exists(), isTrue);
    expect(await copied.readAsBytes(), List<int>.generate(64, (i) => i));

    final saved = await target.loadNote(received.id);
    expect(saved?.title, '带去另一台设备');
  });

  test('接收端拒绝错误配对码，正确配对码写入笔记', () async {
    final target = await freshStore();
    final service = LanTransferService(
      onReceive: (bytes, from) async {
        final notes = await importLanBundle(target, bytes);
        return notes.length;
      },
    );
    addTearDown(service.stop);
    await service.start(deviceName: 'unit-test');

    final now = DateTime(2026, 12, 5);
    final note = Note(
      id: 'local',
      title: '通过 HTTP 发送',
      delta: [
        {'insert': '正文\n'},
      ],
      text: '正文',
      kind: NoteKind.note,
      createdAt: now,
      updatedAt: now,
      day: dayKey(now),
      words: 2,
    );
    await target.saveNote(note);
    final bundle = await buildLanBundle(target, [note], from: 'sender');
    final peer = LanPeer(
      name: 'unit-test',
      host: '127.0.0.1',
      port: service.port,
    );

    final wrong = service.code == '000000' ? '111111' : '000000';
    await expectLater(
      sendLanBundle(
        peer: peer,
        code: wrong,
        deviceName: 'sender',
        bundle: bundle,
      ),
      throwsA(
        isA<LanTransferException>().having(
          (e) => e.kind,
          'kind',
          LanTransferError.badCode,
        ),
      ),
    );

    final count = await sendLanBundle(
      peer: peer,
      code: service.code,
      deviceName: 'sender',
      bundle: bundle,
    );
    expect(count, 1);
    expect(service.received, hasLength(1));
    expect(service.received.single.from, 'sender');
  });

  test('接收端会回应局域网发现请求', () async {
    final service = LanTransferService(
      onReceive: (Uint8List bundle, String from) async => 0,
    );
    addTearDown(service.stop);
    await service.start(deviceName: 'discovery-test');

    final socket = await RawDatagramSocket.bind(
      InternetAddress.loopbackIPv4,
      0,
    );
    addTearDown(socket.close);
    final reply = Completer<Map<String, dynamic>>();
    final subscription = socket.listen((event) {
      if (event != RawSocketEvent.read) return;
      final datagram = socket.receive();
      if (datagram == null) return;
      final decoded = jsonDecode(
        utf8.decode(datagram.data, allowMalformed: true),
      );
      if (decoded is Map && !reply.isCompleted) {
        reply.complete(decoded.cast<String, dynamic>());
      }
    });
    addTearDown(subscription.cancel);

    socket.send(
      utf8.encode('THISNOTE-DISCOVER-1'),
      InternetAddress.loopbackIPv4,
      lanDiscoveryPort,
    );
    final payload = await reply.future.timeout(const Duration(seconds: 3));
    expect(payload['app'], 'ThisNote-LAN-1');
    expect(payload['name'], 'discovery-test');
    expect(payload['port'], service.port);
    expect(payload['port'], isPositive);
  });
}
