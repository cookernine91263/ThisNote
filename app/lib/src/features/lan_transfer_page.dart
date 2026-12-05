import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';

import '../core/format.dart';
import '../core/i18n.dart';
import '../core/theme.dart';
import '../core/ui.dart';
import '../data/models.dart';
import '../services/lan_transfer.dart';
import '../state/app_state.dart';

const Map<String, String> _en = <String, String>{
  '局域网互传': 'LAN transfer',
  '同一 Wi-Fi 下，在两台设备之间直接传笔记':
      'Send notes directly between two devices on the same Wi-Fi',
  '发送': 'Send',
  '接收': 'Receive',
  '要发送的笔记': 'Notes to send',
  '图片会随笔记一起传输；文件夹、历史版本和 AI 对话不会带走。': 'Images travel with the notes. Folders, version history and AI chats do not.',
  '搜索笔记': 'Search notes',
  '全选': 'Select all',
  '取消全选': 'Clear',
  '已选 {n} 篇': '{n} selected',
  '没有可发送的笔记': 'No notes to send',
  '附近设备': 'Nearby devices',
  '扫描': 'Scan',
  '重新扫描': 'Scan again',
  '正在查找同一 Wi-Fi 下的设备…': 'Looking for devices on this Wi-Fi…',
  '没有找到设备。本机地址：{ips}。请确认手机与电脑在同一网段，且路由器没有开启 AP 隔离。': 'No devices found. This device: {ips}. Make sure both are on the same subnet and that AP/client isolation is off on the router.',
  '手动连接': 'Connect manually',
  '例如 192.168.1.5:47821（端口可省略）': 'e.g. 192.168.1.5:47821 (port optional)',
  '连接': 'Connect',
  '地址格式应为 IP:端口，例如 192.168.1.5:47821（端口可省略）':
      'Use IP:port, e.g. 192.168.1.5:47821 (port optional)',
  '输入配对码': 'Enter pairing code',
  '在「{name}」上显示的 6 位数字': 'The 6-digit code shown on "{name}"',
  '配对码不正确': 'The pairing code is not correct',
  '已发送 {n} 篇，「{name}」已收到': 'Sent {n} · {name} received them',
  '正在发送…': 'Sending…',
  '正在打包…': 'Packing…',
  '请先选择要发送的笔记': 'Choose at least one note first',
  '发送失败：{error}': 'Could not send: {error}',
  '打包失败：{error}': 'Could not pack the notes: {error}',
  '允许接收': 'Allow receiving',
  '开启后，这台设备会临时监听局域网；离开此页自动关闭。': 'While on, this device listens on the local network and stops when you leave this page.',
  '配对码': 'Pairing code',
  '在另一台设备上输入这 6 位数字': 'Enter these 6 digits on the other device',
  '本机地址': 'This device',
  '复制地址': 'Copy address',
  '已复制地址': 'Address copied',
  '网络自检：在手机浏览器打开上面的地址；如果打不开，说明两台设备之间被路由器隔离或防火墙拦截，不是此记的问题。': 'Network check: open the address above in the phone browser. If it will not load, the router or a firewall is isolating the two devices — not ThisNote.',
  '首次使用如弹出防火墙提示请允许；部分安全软件（如 360、火绒）也会拦截局域网连接。': 'Allow the firewall prompt on first use. Some security suites (360, Huorong) also block LAN connections.',
  '最近收到': 'Recently received',
  '收到 {n} 篇，来自「{name}」': 'Received {n} from "{name}"',
  '{name} · {n} 篇 · {time}': '{name} · {n} · {time}',
  '还没有收到笔记。': 'Nothing received yet.',
  '未开启接收': 'Receiving is off',
  '开启后，配对码会显示在这里。': 'Turn it on and the pairing code will appear here.',
  '接收已关闭': 'Receiving stopped',
  '无法开启接收：{error}': 'Could not start receiving: {error}',
  '无法连接到对方。请确认两台设备在同一网段，且路由器没有开启 AP 隔离。': 'Could not reach the other device. Make sure both are on the same subnet and AP isolation is off.',
  '无法连接到 {address}。本机：{ips}。请确认手机与电脑在同一网段，且路由器没有开启 AP 隔离。': 'Could not reach {address}. This device: {ips}. Make sure both are on the same subnet and AP isolation is off.',
  '手机与电脑不在同一网段、路由器开了 AP 隔离、或手机开着 VPN/代理，都会导致连不上。': 'Different subnets, router AP isolation, or a phone VPN/proxy will all prevent a connection.',
  '目标 {address} 与本机（{ips}）不在同一网段，直接连接很可能失败。请把两台设备连到同一个路由器。': '{address} and this device ({ips}) are on different subnets, so a direct connection will probably fail. Connect both devices to the same router.',
  '连接超时。可能被防火墙或路由器隔离拦截。': 'The connection timed out. A firewall or router isolation may be blocking it.',
  '对方没有在接收': 'The other device is not receiving',
  '笔记太大': 'The notes are too large',
  '对方接收失败': 'The other device could not import the notes',
  '请求格式不正确': 'The request was not valid',
  '传输失败：{error}': 'Transfer failed: {error}',
  '发送到这台设备': 'Send to this device',
};

String _t(String zh, [Map<String, Object?>? args]) => tr(zh, args, _en);

class LanTransferPage extends StatefulWidget {
  const LanTransferPage({super.key});

  @override
  State<LanTransferPage> createState() => _LanTransferPageState();
}

class _LanTransferPageState extends State<LanTransferPage> {
  late final AppState _state = context.read<AppState>();
  final TextEditingController _search = TextEditingController();
  final TextEditingController _address = TextEditingController();
  final Set<String> _selected = <String>{};

  int _mode = 0;
  bool _scanning = false;
  bool _sending = false;
  int _receivedSeen = 0;
  List<LanPeer> _peers = const [];
  List<String> _addresses = const [];

  @override
  void initState() {
    super.initState();
    _state.lanTransfer.addListener(_onLanEvent);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(_loadAddresses());
      unawaited(_scan(silent: true));
    });
  }

  @override
  void dispose() {
    _state.lanTransfer.removeListener(_onLanEvent);
    // 离开页面就停止监听，避免把接收口一直留在后台。
    if (_state.lanTransfer.enabled) {
      unawaited(_state.stopLanReceive());
    }
    _search.dispose();
    _address.dispose();
    super.dispose();
  }

  void _onLanEvent() {
    final received = _state.lanTransfer.received;
    if (!mounted) return;
    if (received.length > _receivedSeen && received.isNotEmpty) {
      final last = received.first;
      showToast(
        context,
        _t('收到 {n} 篇，来自「{name}」', {'n': last.count, 'name': last.from}),
        icon: LucideIcons.download,
      );
    }
    _receivedSeen = received.length;
  }

  Future<void> _loadAddresses() async {
    final list = await _state.lanTransfer.localAddresses();
    if (!mounted) return;
    setState(() => _addresses = list);
  }

  Future<void> _scan({bool silent = false}) async {
    if (_scanning) return;
    setState(() => _scanning = true);
    try {
      final peers = await LanDiscovery.scan();
      if (!mounted) return;
      setState(() => _peers = peers);
      if (peers.isEmpty && !silent) {
        showToast(
          context,
          _t('没有找到设备。本机地址：{ips}。请确认手机与电脑在同一网段，且路由器没有开启 AP 隔离。', {
            'ips': _addresses.isEmpty ? '—' : _addresses.join(' / '),
          }),
        );
      }
    } catch (e) {
      if (!mounted) return;
      if (!silent) showToast(context, _errorText(e));
    } finally {
      if (mounted) setState(() => _scanning = false);
    }
  }

  Future<void> _toggleReceive(bool value) async {
    if (value) {
      try {
        await _state.startLanReceive();
        await _loadAddresses();
      } catch (e) {
        if (!mounted) return;
        showToast(context, _t('无法开启接收：{error}', {'error': _errorText(e)}));
      }
    } else {
      await _state.stopLanReceive();
      if (mounted) showToast(context, _t('接收已关闭'));
    }
  }

  Future<void> _sendTo(LanPeer peer) async {
    if (_selected.isEmpty) {
      showToast(context, _t('请先选择要发送的笔记'));
      return;
    }
    final warning = _subnetWarning(peer);
    if (warning != null) {
      showToast(context, warning, icon: LucideIcons.triangleAlert);
    }
    final code = await _askCode(peer);
    if (code == null || !mounted) return;
    setState(() => _sending = true);
    try {
      final bundle = await _state.buildLanBundleFor(_selected);
      final count = await sendLanBundle(
        peer: peer,
        code: code,
        deviceName: _state.lanDeviceName,
        bundle: bundle,
      );
      if (!mounted) return;
      showToast(
        context,
        _t('已发送 {n} 篇，「{name}」已收到', {'n': count, 'name': peer.name}),
        icon: LucideIcons.checkCheck,
      );
      setState(_selected.clear);
    } catch (e) {
      if (!mounted) return;
      showToast(
        context,
        _t('发送失败：{error}', {'error': _errorText(e, peer: peer)}),
      );
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<String?> _askCode(LanPeer peer) {
    final controller = TextEditingController();
    return showDialog<String>(
      context: context,
      builder: (dialogContext) {
        final c = AppPalette.of(dialogContext);
        var code = '';
        return Dialog(
          backgroundColor: Colors.transparent,
          elevation: 0,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 330),
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(22, 20, 22, 14),
              decoration: BoxDecoration(
                color: c.surface,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: c.line),
              ),
              child: StatefulBuilder(
                builder: (context, setDialogState) => Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _t('输入配对码'),
                      style: TextStyle(
                        fontFamily: 'WenKai',
                        fontSize: 20,
                        color: c.ink,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      _t('在「{name}」上显示的 6 位数字', {'name': peer.name}),
                      style: TextStyle(
                        fontFamily: 'NotoSansSC',
                        fontSize: 10.5,
                        height: 1.5,
                        color: c.inkMuted,
                      ),
                    ),
                    const SizedBox(height: 16),
                    TextField(
                      controller: controller,
                      autofocus: true,
                      keyboardType: TextInputType.number,
                      textAlign: TextAlign.center,
                      maxLength: 6,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      onChanged: (value) => setDialogState(() => code = value),
                      onSubmitted: (value) {
                        if (value.length == 6) {
                          Navigator.pop(dialogContext, value);
                        }
                      },
                      style: TextStyle(
                        fontFamily: 'NotoSansSC',
                        fontSize: 22,
                        letterSpacing: 10,
                        color: c.ink,
                      ),
                      decoration: InputDecoration(
                        counterText: '',
                        hintText: '000000',
                        hintStyle: TextStyle(
                          fontFamily: 'NotoSansSC',
                          fontSize: 22,
                          letterSpacing: 10,
                          color: c.inkMuted.withValues(alpha: 0.35),
                        ),
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 12,
                        ),
                        filled: true,
                        fillColor: c.paper,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8),
                          borderSide: BorderSide(color: c.line),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8),
                          borderSide: BorderSide(color: c.line),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8),
                          borderSide: BorderSide(color: c.accent),
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        TextButton(
                          onPressed: () => Navigator.pop(dialogContext),
                          child: Text(_t('取消')),
                        ),
                        const SizedBox(width: 4),
                        FilledButton(
                          style: FilledButton.styleFrom(
                            backgroundColor: c.ink,
                            foregroundColor: c.paper,
                          ),
                          onPressed: code.length == 6
                              ? () => Navigator.pop(dialogContext, code)
                              : null,
                          child: Text(_t('发送')),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  void _connectManual() {
    final peer = _parseAddress(_address.text);
    if (peer == null) {
      showToast(context, _t('地址格式应为 IP:端口，例如 192.168.1.5:47821（端口可省略）'));
      return;
    }
    unawaited(_sendTo(peer));
  }

  LanPeer? _parseAddress(String raw) {
    var text = raw.trim();
    if (text.isEmpty) return null;
    var port = lanTransferPort;
    final colon = text.lastIndexOf(':');
    if (colon > 0) {
      port = int.tryParse(text.substring(colon + 1)) ?? 0;
      text = text.substring(0, colon);
    }
    if (text.isEmpty || port <= 0 || port > 65535) return null;
    return LanPeer(name: text, host: text, port: port);
  }

  /// 目标 IP 和本机所有地址都不在同一个 /24 时给一句提醒。
  /// 仍然允许尝试：有些网络会把两个网段路由到一起。
  String? _subnetWarning(LanPeer peer) {
    final ipv4 = RegExp(r'^\d{1,3}(\.\d{1,3}){3}$');
    if (!ipv4.hasMatch(peer.host) || _addresses.isEmpty) return null;
    String prefix(String address) => address.split('.').take(3).join('.');
    final target = prefix(peer.host);
    final same = _addresses
        .where(ipv4.hasMatch)
        .any((address) => prefix(address) == target);
    if (same) return null;
    return _t('目标 {address} 与本机（{ips}）不在同一网段，直接连接很可能失败。请把两台设备连到同一个路由器。', {
      'address': peer.address,
      'ips': _addresses.join(' / '),
    });
  }

  String _errorText(Object error, {LanPeer? peer}) {
    if (error is LanTransferException) {
      final address = peer?.address;
      return switch (error.kind) {
        LanTransferError.unreachable =>
          address == null
              ? _t('无法连接到对方。请确认两台设备在同一网段，且路由器没有开启 AP 隔离。')
              : _t('无法连接到 {address}。本机：{ips}。请确认手机与电脑在同一网段，且路由器没有开启 AP 隔离。', {
                  'address': address,
                  'ips': _addresses.isEmpty ? '—' : _addresses.join(' / '),
                }),
        LanTransferError.timeout => _t('连接超时。可能被防火墙或路由器隔离拦截。'),
        LanTransferError.refused => _t('对方没有在接收'),
        LanTransferError.badCode => _t('配对码不正确'),
        LanTransferError.tooLarge => _t('笔记太大'),
        LanTransferError.server => _t('对方接收失败'),
        LanTransferError.badRequest => _t('请求格式不正确'),
        LanTransferError.unknown => _t('传输失败：{error}', {
          'error': error.detail ?? '',
        }),
      };
    }
    return '$error';
  }

  List<NoteMeta> get _selectable {
    final query = _search.text.trim().toLowerCase();
    final list = _state.activeNotes
        .where(
          (note) =>
              query.isEmpty ||
              note.title.toLowerCase().contains(query) ||
              note.preview.toLowerCase().contains(query) ||
              note.tags.any((tag) => tag.toLowerCase().contains(query)),
        )
        .toList();
    list.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return list;
  }

  @override
  Widget build(BuildContext context) {
    final c = AppPalette.of(context);
    final compact = MediaQuery.sizeOf(context).width < 900;
    return Scaffold(
      backgroundColor: c.paper,
      body: SafeArea(
        child: Column(
          children: [
            _header(c, compact),
            Expanded(
              child: SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(
                  compact ? 14 : 30,
                  6,
                  compact ? 14 : 30,
                  36,
                ),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 820),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _modeSwitch(c),
                        const SizedBox(height: 14),
                        if (_mode == 0) _buildSend(c) else _buildReceive(c),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _header(AppPalette c, bool compact) {
    return Padding(
      padding: EdgeInsets.fromLTRB(compact ? 8 : 18, 8, 18, 2),
      child: Row(
        children: [
          IconButton(
            tooltip: _t('返回'),
            onPressed: () => Navigator.of(context).maybePop(),
            icon: Icon(LucideIcons.arrowLeft, size: 18, color: c.inkSoft),
          ),
          const SizedBox(width: 2),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _t('局域网互传'),
                  style: TextStyle(
                    fontFamily: 'WenKai',
                    fontSize: compact ? 24 : 30,
                    letterSpacing: 2,
                    color: c.ink,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  _t('同一 Wi-Fi 下，在两台设备之间直接传笔记'),
                  style: TextStyle(
                    fontFamily: 'NotoSansSC',
                    fontSize: 10,
                    color: c.inkMuted,
                  ),
                ),
              ],
            ),
          ),
          if (_sending)
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  width: 13,
                  height: 13,
                  child: CircularProgressIndicator(
                    strokeWidth: 1.8,
                    color: c.accent,
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  _t('正在发送…'),
                  style: TextStyle(
                    fontFamily: 'NotoSansSC',
                    fontSize: 10,
                    color: c.inkMuted,
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }

  Widget _modeSwitch(AppPalette c) {
    return Row(
      children: [
        SoftButton(
          label: _t('发送'),
          icon: LucideIcons.send,
          dense: true,
          active: _mode == 0,
          primary: _mode == 0,
          onPressed: () => setState(() => _mode = 0),
        ),
        const SizedBox(width: 8),
        SoftButton(
          label: _t('接收'),
          icon: LucideIcons.download,
          dense: true,
          active: _mode == 1,
          primary: _mode == 1,
          onPressed: () => setState(() => _mode = 1),
        ),
      ],
    );
  }

  Widget _buildSend(AppPalette c) {
    final notes = _selectable;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _card(
          c,
          icon: LucideIcons.feather,
          title: _t('要发送的笔记'),
          subtitle: _t('图片会随笔记一起传输；文件夹、历史版本和 AI 对话不会带走。'),
          children: [
            _searchField(c),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: Text(
                    _t('已选 {n} 篇', {'n': _selected.length}),
                    style: TextStyle(
                      fontFamily: 'NotoSansSC',
                      fontSize: 10,
                      color: c.inkMuted,
                    ),
                  ),
                ),
                _linkButton(
                  c,
                  notes.isEmpty
                      ? _t('全选')
                      : (_selected.containsAll(notes.map((e) => e.id))
                            ? _t('取消全选')
                            : _t('全选')),
                  onTap: () {
                    final ids = notes.map((e) => e.id).toSet();
                    setState(() {
                      if (_selected.containsAll(ids)) {
                        _selected.removeAll(ids);
                      } else {
                        _selected.addAll(ids);
                      }
                    });
                  },
                ),
              ],
            ),
            const SizedBox(height: 6),
            Container(
              height: 286,
              decoration: BoxDecoration(
                color: c.paper,
                borderRadius: BorderRadius.circular(9),
                border: Border.all(color: c.line),
              ),
              clipBehavior: Clip.antiAlias,
              child: notes.isEmpty
                  ? Center(
                      child: Text(
                        _t('没有可发送的笔记'),
                        style: TextStyle(
                          fontFamily: 'NotoSansSC',
                          fontSize: 10.5,
                          color: c.inkMuted,
                        ),
                      ),
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      itemCount: notes.length,
                      separatorBuilder: (_, index) => Divider(
                        height: 1,
                        thickness: 0.5,
                        color: c.line.withValues(alpha: 0.7),
                      ),
                      itemBuilder: (context, index) {
                        final note = notes[index];
                        return _noteRow(c, note);
                      },
                    ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        _card(
          c,
          icon: LucideIcons.wifi,
          title: _t('附近设备'),
          subtitle: _t('同一 Wi-Fi 下，在两台设备之间直接传笔记'),
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                SoftButton(
                  icon: LucideIcons.radar,
                  label: _t(_peers.isEmpty ? '扫描' : '重新扫描'),
                  dense: true,
                  onPressed: _scanning ? null : () => _scan(),
                ),
                if (_scanning)
                  Text(
                    _t('正在查找同一 Wi-Fi 下的设备…'),
                    style: TextStyle(
                      fontFamily: 'NotoSansSC',
                      fontSize: 10,
                      color: c.inkMuted,
                    ),
                  ),
              ],
            ),
            if (_peers.isNotEmpty) ...[
              const SizedBox(height: 10),
              for (final peer in _peers) _peerRow(c, peer),
            ] else if (!_scanning) ...[
              const SizedBox(height: 10),
              Text(
                _t('没有找到设备。本机地址：{ips}。请确认手机与电脑在同一网段，且路由器没有开启 AP 隔离。', {
                  'ips': _addresses.isEmpty ? '—' : _addresses.join(' / '),
                }),
                style: TextStyle(
                  fontFamily: 'NotoSansSC',
                  fontSize: 9.5,
                  height: 1.6,
                  color: c.inkMuted,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                _t('手机与电脑不在同一网段、路由器开了 AP 隔离、或手机开着 VPN/代理，都会导致连不上。'),
                style: TextStyle(
                  fontFamily: 'NotoSansSC',
                  fontSize: 9.5,
                  height: 1.6,
                  color: c.inkMuted,
                ),
              ),
            ],
            const SizedBox(height: 12),
            Text(
              _t('手动连接'),
              style: TextStyle(
                fontFamily: 'NotoSansSC',
                fontSize: 10,
                color: c.inkMuted,
              ),
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _address,
                    onSubmitted: (_) => _connectManual(),
                    style: TextStyle(
                      fontFamily: 'NotoSansSC',
                      fontSize: 11.5,
                      color: c.ink,
                    ),
                    decoration: _inputDecoration(
                      c,
                      _t('例如 192.168.1.5:47821（端口可省略）'),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                SoftButton(
                  label: _t('连接'),
                  dense: true,
                  onPressed: _connectManual,
                ),
              ],
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildReceive(AppPalette c) {
    final service = _state.lanTransfer;
    return AnimatedBuilder(
      animation: service,
      builder: (context, _) {
        final enabled = service.enabled;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _card(
              c,
              icon: LucideIcons.download,
              title: _t('接收'),
              subtitle: _t('开启后，这台设备会临时监听局域网；离开此页自动关闭。'),
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        _t('允许接收'),
                        style: TextStyle(
                          fontFamily: 'NotoSansSC',
                          fontSize: 11.5,
                          color: c.ink,
                        ),
                      ),
                    ),
                    Switch(
                      value: enabled,
                      onChanged: (value) => unawaited(_toggleReceive(value)),
                      activeThumbColor: c.onAccent,
                      activeTrackColor: c.accent,
                      inactiveTrackColor: c.surfaceAlt,
                      inactiveThumbColor: c.inkMuted,
                    ),
                  ],
                ),
                if (!enabled)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      _t('开启后，配对码会显示在这里。'),
                      style: TextStyle(
                        fontFamily: 'NotoSansSC',
                        fontSize: 9.5,
                        color: c.inkMuted,
                      ),
                    ),
                  )
                else ...[
                  const SizedBox(height: 12),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 16,
                    ),
                    decoration: BoxDecoration(
                      color: c.paper,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: c.line),
                    ),
                    child: Column(
                      children: [
                        Text(
                          _t('配对码'),
                          style: TextStyle(
                            fontFamily: 'NotoSansSC',
                            fontSize: 9.5,
                            color: c.inkMuted,
                          ),
                        ),
                        const SizedBox(height: 6),
                        SelectableText(
                          '${service.code.substring(0, 3)} '
                          '${service.code.substring(3)}',
                          style: TextStyle(
                            fontFamily: 'NotoSansSC',
                            fontSize: 30,
                            fontWeight: FontWeight.w600,
                            letterSpacing: 5,
                            color: c.accent,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          _t('在另一台设备上输入这 6 位数字'),
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontFamily: 'NotoSansSC',
                            fontSize: 9.5,
                            height: 1.5,
                            color: c.inkMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    _t('本机地址'),
                    style: TextStyle(
                      fontFamily: 'NotoSansSC',
                      fontSize: 10,
                      color: c.inkMuted,
                    ),
                  ),
                  const SizedBox(height: 6),
                  if (_addresses.isEmpty)
                    Text(
                      '—',
                      style: TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 11,
                        color: c.inkSoft,
                      ),
                    )
                  else
                    for (final address in _addresses)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: _addressRow(c, '$address:${service.port}'),
                      ),
                  const SizedBox(height: 2),
                  Text(
                    _t(
                      '网络自检：在手机浏览器打开上面的地址；如果打不开，说明两台设备之间被路由器隔离或防火墙拦截，不是此记的问题。',
                    ),
                    style: TextStyle(
                      fontFamily: 'NotoSansSC',
                      fontSize: 9,
                      height: 1.6,
                      color: c.inkMuted,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    _t('首次使用如弹出防火墙提示请允许；部分安全软件（如 360、火绒）也会拦截局域网连接。'),
                    style: TextStyle(
                      fontFamily: 'NotoSansSC',
                      fontSize: 9,
                      height: 1.6,
                      color: c.inkMuted,
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 12),
            _card(
              c,
              icon: LucideIcons.checkCheck,
              title: _t('最近收到'),
              subtitle: enabled ? _t('发送到这台设备') : _t('未开启接收'),
              children: [
                if (service.received.isEmpty)
                  Text(
                    _t('还没有收到笔记。'),
                    style: TextStyle(
                      fontFamily: 'NotoSansSC',
                      fontSize: 10,
                      color: c.inkMuted,
                    ),
                  )
                else
                  for (final item in service.received)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Row(
                        children: [
                          Icon(LucideIcons.download, size: 13, color: c.sage),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              _t('{name} · {n} 篇 · {time}', {
                                'name': item.from,
                                'n': item.count,
                                'time': relativeTime(item.at),
                              }),
                              style: TextStyle(
                                fontFamily: 'NotoSansSC',
                                fontSize: 10.5,
                                color: c.inkSoft,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
              ],
            ),
          ],
        );
      },
    );
  }

  Widget _card(
    AppPalette c, {
    required IconData icon,
    required String title,
    required String subtitle,
    required List<Widget> children,
  }) {
    return PaperSurface(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 18),
      radius: 14,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 15, color: c.accent),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontFamily: 'NotoSansSC',
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: c.ink,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      subtitle,
                      style: TextStyle(
                        fontFamily: 'NotoSansSC',
                        fontSize: 9.5,
                        height: 1.35,
                        color: c.inkMuted,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          ...children,
        ],
      ),
    );
  }

  Widget _searchField(AppPalette c) {
    return TextField(
      controller: _search,
      onChanged: (_) => setState(() {}),
      style: TextStyle(fontFamily: 'NotoSansSC', fontSize: 11.5, color: c.ink),
      decoration: _inputDecoration(c, _t('搜索笔记')).copyWith(
        prefixIcon: Icon(LucideIcons.search, size: 14, color: c.inkMuted),
        prefixIconConstraints: const BoxConstraints(minWidth: 34),
      ),
    );
  }

  InputDecoration _inputDecoration(AppPalette c, String hint) {
    return InputDecoration(
      hintText: hint,
      hintStyle: TextStyle(
        fontFamily: 'NotoSansSC',
        fontSize: 11,
        color: c.inkMuted.withValues(alpha: 0.7),
      ),
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
      filled: true,
      fillColor: c.paper,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(7),
        borderSide: BorderSide(color: c.line),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(7),
        borderSide: BorderSide(color: c.line),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(7),
        borderSide: BorderSide(color: c.accent),
      ),
    );
  }

  Widget _noteRow(AppPalette c, NoteMeta note) {
    final selected = _selected.contains(note.id);
    return InkWell(
      onTap: () {
        setState(() {
          if (selected) {
            _selected.remove(note.id);
          } else {
            _selected.add(note.id);
          }
        });
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
        child: Row(
          children: [
            Checkbox(
              value: selected,
              onChanged: (value) {
                setState(() {
                  if (value == true) {
                    _selected.add(note.id);
                  } else {
                    _selected.remove(note.id);
                  }
                });
              },
              activeColor: c.accent,
              checkColor: c.onAccent,
              side: BorderSide(color: c.lineStrong),
              materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
              visualDensity: VisualDensity.compact,
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    note.title.trim().isEmpty ? _t('无题') : note.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: 'NotoSansSC',
                      fontSize: 11.5,
                      color: c.ink,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${note.kind.label} · ${I18n.count(note.words, '字', 'word')} · ${shortDate(note.updatedAt)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: 'NotoSansSC',
                      fontSize: 9,
                      color: c.inkMuted,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _peerRow(AppPalette c, LanPeer peer) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 7),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(9),
          onTap: _sending ? null : () => _sendTo(peer),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: c.paper,
              borderRadius: BorderRadius.circular(9),
              border: Border.all(color: c.line),
            ),
            child: Row(
              children: [
                Icon(
                  peer.name.toLowerCase().contains('android')
                      ? LucideIcons.smartphone
                      : LucideIcons.laptop,
                  size: 16,
                  color: c.accent,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        peer.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: 'NotoSansSC',
                          fontSize: 11.5,
                          color: c.ink,
                        ),
                      ),
                      Text(
                        peer.address,
                        style: TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 9,
                          color: c.inkMuted,
                        ),
                      ),
                    ],
                  ),
                ),
                Text(
                  _t('发送'),
                  style: TextStyle(
                    fontFamily: 'NotoSansSC',
                    fontSize: 10,
                    color: c.accent,
                  ),
                ),
                const SizedBox(width: 2),
                Icon(LucideIcons.arrowRight, size: 12, color: c.accent),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _addressRow(AppPalette c, String address) {
    return Row(
      children: [
        Expanded(
          child: SelectableText(
            address,
            style: TextStyle(
              fontFamily: 'monospace',
              fontSize: 11,
              color: c.inkSoft,
            ),
          ),
        ),
        IconButton(
          tooltip: _t('复制地址'),
          visualDensity: VisualDensity.compact,
          iconSize: 14,
          onPressed: () async {
            await Clipboard.setData(ClipboardData(text: address));
            if (!mounted) return;
            showToast(context, _t('已复制地址'));
          },
          icon: Icon(LucideIcons.copy, size: 14, color: c.inkMuted),
        ),
      ],
    );
  }

  Widget _linkButton(
    AppPalette c,
    String label, {
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
        child: Text(
          label,
          style: TextStyle(
            fontFamily: 'NotoSansSC',
            fontSize: 10,
            color: c.accent,
          ),
        ),
      ),
    );
  }
}
