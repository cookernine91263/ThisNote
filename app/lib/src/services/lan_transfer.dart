import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';

/// 局域网互传的固定发现端口。实际接收端口由系统分配，发现协议会把它带给对方。
const int lanDiscoveryPort = 47822;

/// 接收端的首选 TCP 端口。固定端口让手动填写更省事，也方便防火墙放行；
/// 被占用时退回系统分配的空闲端口。
const int lanTransferPort = 47821;

const String _discoveryToken = 'THISNOTE-DISCOVER-1';
const String _appToken = 'ThisNote-LAN-1';

/// 单次传输上限。发送端在打包时也按这个数限制。
const int lanMaxBundleBytes = 512 * 1024 * 1024;

const String _codeHeader = 'X-ThisNote-Code';
const String _fromHeader = 'X-ThisNote-From';

enum LanTransferError {
  /// 找不到对方，或地址 / 端口不可达。
  unreachable,

  /// 连接或传输超时。
  timeout,

  /// 对方拒绝连接。
  refused,

  /// 配对码不正确。
  badCode,

  /// 包太大。
  tooLarge,

  /// 对方接收失败。
  server,

  /// 请求格式不对。
  badRequest,

  unknown,
}

class LanTransferException implements Exception {
  LanTransferException(this.kind, [this.detail]);

  final LanTransferError kind;
  final String? detail;

  @override
  String toString() => detail == null ? '$kind' : '$kind: $detail';
}

class LanPeer {
  const LanPeer({required this.name, required this.host, required this.port});

  final String name;
  final String host;
  final int port;

  String get address => '$host:$port';

  @override
  bool operator ==(Object other) =>
      other is LanPeer && other.host == host && other.port == port;

  @override
  int get hashCode => Object.hash(host, port);
}

class LanReceived {
  const LanReceived({
    required this.from,
    required this.count,
    required this.at,
  });

  final String from;
  final int count;
  final DateTime at;
}

/// 接收端：在本机开一个只做局域网互传的 HTTP 服务，同时用 UDP 回应发现请求。
///
/// 接收端不保存任何配置，退出页面 / 关闭应用即停止监听。配对码每次开启都会
/// 重新生成，所以同一 Wi-Fi 下的其他设备必须看到屏幕上这 6 位数字才能发送。
class LanTransferService extends ChangeNotifier {
  LanTransferService({required this.onReceive});

  /// 收到整包后由状态层导入，返回真正写入的篇数。
  final Future<int> Function(Uint8List bundle, String from) onReceive;

  HttpServer? _server;
  RawDatagramSocket? _udp;
  StreamSubscription<HttpRequest>? _httpSub;
  StreamSubscription<RawSocketEvent>? _udpSub;

  String _code = '';
  String _deviceName = '';
  int _port = 0;
  final List<LanReceived> _received = <LanReceived>[];

  bool get enabled => _server != null;
  String get code => _code;
  String get deviceName => _deviceName;
  int get port => _port;
  List<LanReceived> get received => List.unmodifiable(_received);

  Future<void> start({required String deviceName}) async {
    if (enabled) return;
    _deviceName = deviceName.trim().isEmpty ? 'ThisNote' : deviceName.trim();
    _code = _newCode();
    _received.clear();
    try {
      _server = await HttpServer.bind(InternetAddress.anyIPv4, lanTransferPort);
    } catch (_) {
      // 固定端口被别的程序占用时退回系统分配，发现协议仍会带上真实端口。
      try {
        _server = await HttpServer.bind(InternetAddress.anyIPv4, 0);
      } catch (e) {
        _code = '';
        _port = 0;
        notifyListeners();
        throw LanTransferException(LanTransferError.server, '$e');
      }
    }
    _port = _server!.port;
    _httpSub = _server!.listen(
      (request) => unawaited(_handle(request)),
      onError: (_) {
        // 单个连接出错不应该让接收服务整个停掉。
      },
      cancelOnError: false,
    );
    try {
      final udp = await RawDatagramSocket.bind(
        InternetAddress.anyIPv4,
        lanDiscoveryPort,
        reuseAddress: true,
      );
      udp.broadcastEnabled = true;
      _udp = udp;
      _udpSub = udp.listen(_onDatagram);
    } catch (_) {
      // 有些路由器 / 系统不允许监听广播端口；调用方仍可手动输入地址。
      _udp = null;
      _udpSub = null;
    }
    notifyListeners();
  }

  Future<void> stop() async {
    final httpSub = _httpSub;
    final udpSub = _udpSub;
    final server = _server;
    final udp = _udp;
    _httpSub = null;
    _udpSub = null;
    _server = null;
    _udp = null;
    await httpSub?.cancel();
    await udpSub?.cancel();
    await server?.close(force: true);
    udp?.close();
    _code = '';
    _port = 0;
    notifyListeners();
  }

  void _onDatagram(RawSocketEvent event) {
    if (event != RawSocketEvent.read) return;
    final socket = _udp;
    if (socket == null) return;
    // 一次事件可能对应多个数据包，收干净再返回。
    while (true) {
      final datagram = socket.receive();
      if (datagram == null) return;
      if (utf8.decode(datagram.data, allowMalformed: true) != _discoveryToken) {
        continue;
      }
      final payload = utf8.encode(
        jsonEncode({
          'app': _appToken,
          'v': 1,
          'name': _deviceName,
          'port': _port,
        }),
      );
      try {
        socket.send(payload, datagram.address, datagram.port);
      } catch (_) {
        // 对方已经离开时回一个失败也无所谓。
      }
    }
  }

  Future<void> _handle(HttpRequest request) async {
    final response = request.response;
    try {
      if (request.method == 'GET' && request.uri.path == '/') {
        response.headers.contentType = ContentType.html;
        response.write(
          '<!doctype html><meta charset="utf-8">'
          '<title>此记 · 局域网互传</title>'
          '<p>此记 · 局域网互传正在等待接收。请在此记应用里输入配对码发送笔记。</p>',
        );
        await response.close();
        return;
      }
      if (!_authorized(request)) {
        response.statusCode = HttpStatus.unauthorized;
        _json(response, {'ok': false, 'error': 'bad-code'});
        await response.close();
        return;
      }
      if (request.method == 'GET' && request.uri.path == '/api/ping') {
        _json(response, {
          'ok': true,
          'app': _appToken,
          'name': _deviceName,
          'port': _port,
        });
        await response.close();
        return;
      }
      if (request.method == 'POST' && request.uri.path == '/api/receive') {
        final bytes = await _readBody(request);
        final rawFrom = request.headers.value(_fromHeader) ?? '';
        String from;
        try {
          from = Uri.decodeComponent(rawFrom).trim();
        } catch (_) {
          from = rawFrom.trim();
        }
        final count = await onReceive(bytes, from);
        _received.insert(
          0,
          LanReceived(
            from: from.isEmpty ? '?' : from,
            count: count,
            at: DateTime.now(),
          ),
        );
        if (_received.length > 20) {
          _received.removeRange(20, _received.length);
        }
        _json(response, {'ok': true, 'imported': count});
        await response.close();
        notifyListeners();
        return;
      }
      response.statusCode = HttpStatus.notFound;
      _json(response, {'ok': false, 'error': 'not-found'});
      await response.close();
    } on _TooLarge {
      try {
        response.statusCode = HttpStatus.requestEntityTooLarge;
        _json(response, {'ok': false, 'error': 'too-large'});
        await response.close();
      } catch (_) {}
    } catch (e) {
      try {
        response.statusCode = HttpStatus.internalServerError;
        _json(response, {'ok': false, 'error': '$e'});
        await response.close();
      } catch (_) {}
    }
  }

  bool _authorized(HttpRequest request) {
    final given = _normalizeCode(request.headers.value(_codeHeader) ?? '');
    return given.isNotEmpty && given == _code;
  }

  Future<Uint8List> _readBody(HttpRequest request) async {
    final builder = BytesBuilder(copy: false);
    await for (final chunk in request) {
      builder.add(chunk);
      if (builder.length > lanMaxBundleBytes) {
        throw const _TooLarge();
      }
    }
    return builder.takeBytes();
  }

  void _json(HttpResponse response, Map<String, Object?> body) {
    response.headers.contentType = ContentType(
      'application',
      'json',
      charset: 'utf-8',
    );
    response.write(jsonEncode(body));
  }

  /// 本机所有非回环 IPv4 地址，接收页用它们告诉对方该填什么。
  Future<List<String>> localAddresses() => lanLocalAddresses();
}

/// 发送端扫描同一 Wi-Fi 下正在接收的设备。
class LanDiscovery {
  const LanDiscovery._();

  static Future<List<LanPeer>> scan({
    Duration timeout = const Duration(seconds: 2),
  }) async {
    final peers = <String, LanPeer>{};
    final self = (await lanLocalAddresses()).toSet();
    RawDatagramSocket? socket;
    StreamSubscription<RawSocketEvent>? subscription;
    try {
      socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      socket.broadcastEnabled = true;
      subscription = socket.listen((event) {
        if (event != RawSocketEvent.read) return;
        final active = socket;
        if (active == null) return;
        while (true) {
          final datagram = active.receive();
          if (datagram == null) return;
          if (datagram.address.isLoopback) continue;
          try {
            final decoded = jsonDecode(
              utf8.decode(datagram.data, allowMalformed: true),
            );
            if (decoded is! Map || decoded['app'] != _appToken) continue;
            final port = decoded['port'];
            if (port is! int || port <= 0 || port > 65535) continue;
            final host = datagram.address.address;
            if (self.contains(host)) continue;
            final rawName = decoded['name'];
            final name = rawName is String && rawName.trim().isNotEmpty
                ? rawName.trim()
                : host;
            peers['$host:$port'] = LanPeer(name: name, host: host, port: port);
          } catch (_) {
            // 同一端口上可能还有别的程序的广播，忽略即可。
          }
        }
      });
      final data = utf8.encode(_discoveryToken);
      // 同时发到全局广播和本机各网卡的 /24 定向广播；有些路由器只放行其中一种。
      final subnets = <String>[];
      final targets = <String>{'255.255.255.255'};
      for (final address in self) {
        final parts = address.split('.');
        if (parts.length != 4) continue;
        final prefix = '${parts[0]}.${parts[1]}.${parts[2]}';
        subnets.add(prefix);
        targets.add('$prefix.255');
      }
      void sendDiscovery() {
        for (final target in targets) {
          try {
            socket?.send(data, InternetAddress(target), lanDiscoveryPort);
          } catch (_) {
            // 个别网卡不允许广播，下面手动输入地址仍然可用。
          }
        }
      }

      sendDiscovery();
      // 有些路由器会过滤广播，但普通单播可以通；再把同一网段的地址挨个问一遍。
      for (final prefix in subnets) {
        for (var host = 1; host <= 254; host++) {
          final target = '$prefix.$host';
          if (self.contains(target)) continue;
          try {
            socket.send(data, InternetAddress(target), lanDiscoveryPort);
          } catch (_) {}
        }
      }
      // 有些 Android / 路由器会丢掉第一个广播包，隔一会儿再发一次。
      await Future<void>.delayed(const Duration(milliseconds: 350));
      sendDiscovery();
      await Future<void>.delayed(timeout);
    } catch (e) {
      throw LanTransferException(LanTransferError.unreachable, '$e');
    } finally {
      await subscription?.cancel();
      socket?.close();
    }
    final list = peers.values.toList();
    list.sort((a, b) => a.name.compareTo(b.name));
    return list;
  }
}

Future<List<String>> lanLocalAddresses() async {
  final result = <String>[];
  try {
    final interfaces = await NetworkInterface.list(
      type: InternetAddressType.IPv4,
      includeLoopback: false,
    );
    for (final interface in interfaces) {
      for (final address in interface.addresses) {
        if (address.isLoopback) continue;
        result.add(address.address);
      }
    }
  } catch (_) {
    // 拿不到网卡列表时由调用方显示「未知」。
  }
  return result;
}

/// 把一个完整包发到接收端，返回对方实际写入的篇数。
Future<int> sendLanBundle({
  required LanPeer peer,
  required String code,
  required String deviceName,
  required Uint8List bundle,
}) async {
  final client = HttpClient()
    ..connectionTimeout = const Duration(seconds: 8)
    ..idleTimeout = const Duration(seconds: 15);
  try {
    final request = await client
        .postUrl(
          Uri(
            scheme: 'http',
            host: peer.host,
            port: peer.port,
            path: '/api/receive',
          ),
        )
        .timeout(const Duration(seconds: 10));
    request.headers.contentType = ContentType('application', 'zip');
    request.headers.set(_codeHeader, _normalizeCode(code));
    request.headers.set(_fromHeader, Uri.encodeComponent(deviceName));
    request.contentLength = bundle.length;
    request.add(bundle);
    final response = await request.close().timeout(const Duration(minutes: 2));
    final body = await response
        .transform(utf8.decoder)
        .join()
        .timeout(const Duration(seconds: 15));
    switch (response.statusCode) {
      case HttpStatus.ok:
        try {
          final decoded = jsonDecode(body);
          if (decoded is Map && decoded['imported'] is int) {
            return decoded['imported'] as int;
          }
        } catch (_) {}
        return 0;
      case HttpStatus.unauthorized:
        throw LanTransferException(LanTransferError.badCode);
      case HttpStatus.requestEntityTooLarge:
        throw LanTransferException(LanTransferError.tooLarge);
      default:
        throw LanTransferException(
          LanTransferError.server,
          '${response.statusCode} $body',
        );
    }
  } on LanTransferException {
    rethrow;
  } on TimeoutException catch (e) {
    throw LanTransferException(LanTransferError.timeout, '$e');
  } on SocketException catch (e) {
    final refused =
        e.osError?.errorCode == 111 ||
        e.osError?.errorCode == 10061 ||
        e.message.toLowerCase().contains('refused');
    throw LanTransferException(
      refused ? LanTransferError.refused : LanTransferError.unreachable,
      e.message,
    );
  } catch (e) {
    throw LanTransferException(LanTransferError.unknown, '$e');
  } finally {
    client.close(force: true);
  }
}

class _TooLarge implements Exception {
  const _TooLarge();
}

String _newCode() {
  final random = Random.secure();
  return List.generate(6, (_) => random.nextInt(10)).join();
}

String _normalizeCode(String raw) => raw.replaceAll(RegExp(r'\D'), '');
