import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'port_session.dart';

void main() => runApp(const PortTester());

class PortTester extends StatefulWidget {
  const PortTester({super.key});

  @override
  State<PortTester> createState() => _PortTesterState();
}

class _PortTesterState extends State<PortTester> {
  static const _themeChannel = MethodChannel('tup/system_theme');
  Color _accent = const Color(0xff39d7ae);
  late final bool _usesWindowsAccent;

  @override
  void initState() {
    super.initState();
    _usesWindowsAccent = defaultTargetPlatform == TargetPlatform.windows;
    if (_usesWindowsAccent) {
      _themeChannel.setMethodCallHandler((call) async {
        if (call.method == 'accentChanged') _applyAccent(call.arguments);
      });
      _readAccent();
    }
  }

  Future<void> _readAccent() async {
    try {
      _applyAccent(await _themeChannel.invokeMethod<int>('getAccent'));
    } on MissingPluginException {
      // The desktop runner provides this channel.
    }
  }

  void _applyAccent(Object? value) {
    if (!mounted || value is! int) return;
    final accent = Color(value);
    if (_accent != accent) setState(() => _accent = accent);
  }

  @override
  void dispose() {
    if (_usesWindowsAccent) _themeChannel.setMethodCallHandler(null);
    super.dispose();
  }

  ThemeData _theme(Brightness brightness) {
    return ThemeData(
      colorScheme: ColorScheme.fromSeed(
        seedColor: _accent,
        brightness: brightness,
      ),
      inputDecorationTheme: const InputDecorationTheme(
        border: OutlineInputBorder(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'TUP 端口测试',
      debugShowCheckedModeBanner: false,
      themeMode: ThemeMode.system,
      theme: _theme(Brightness.light),
      darkTheme: _theme(Brightness.dark),
      home: const TesterPage(),
    );
  }
}

typedef LogEntry = ({
  DateTime time,
  String action,
  String peer,
  List<int>? data,
});

class TesterPage extends StatefulWidget {
  const TesterPage({super.key});

  @override
  State<TesterPage> createState() => _TesterPageState();
}

class _TesterPageState extends State<TesterPage> {
  final _address = TextEditingController(text: '127.0.0.1');
  final _port = TextEditingController(text: '60000');
  final _payload = TextEditingController();
  final _entries = <LogEntry>[];
  Mode _mode = Mode.tcpServer;
  PortSession? _session;
  bool _opening = false;
  bool _sending = false;
  bool _hex = false;

  void _log(String action, String peer, List<int>? data) {
    if (!mounted) return;
    setState(() {
      if (_entries.length == 500) _entries.removeAt(0);
      _entries.add((
        time: DateTime.now(),
        action: action,
        peer: peer,
        data: data,
      ));
    });
  }

  Future<void> _toggle() async {
    final active = _session;
    if (active != null) {
      active.close();
      setState(() {
        _session = null;
        _opening = false;
        _sending = false;
      });
      _log('状态', '会话已停止', null);
      return;
    }
    final host = _address.text.trim();
    final port = int.tryParse(_port.text.trim());
    if (host.isEmpty || port == null || port < 1 || port > 65535) {
      _log('错误', '请输入有效地址及 1–65535 范围内的端口', null);
      return;
    }

    final session = PortSession(_mode, _log);
    setState(() {
      _session = session;
      _opening = true;
    });
    try {
      await session.open(host, port);
    } catch (error) {
      session.close();
      if (!mounted || _session != session) return;
      setState(() => _session = null);
      _log('错误', error.toString(), null);
    } finally {
      if (mounted && (_session == session || _session == null)) {
        setState(() => _opening = false);
      }
    }
  }

  Future<void> _send() async {
    final session = _session;
    if (session == null || _opening || _sending) return;
    setState(() => _sending = true);
    try {
      final input = _payload.text;
      final compact = _hex ? input.replaceAll(RegExp(r'\s+'), '') : input;
      if (compact.isEmpty) throw const FormatException('请输入要发送的数据');
      if (_hex &&
          (compact.length.isOdd ||
              !RegExp(r'^[0-9a-fA-F]+$').hasMatch(compact))) {
        throw const FormatException('十六进制数据须由成对的数字组成，例如 48 69');
      }
      final data = _hex
          ? List.generate(
              compact.length ~/ 2,
              (i) => int.parse(compact.substring(i * 2, i * 2 + 2), radix: 16),
            )
          : utf8.encode(input);
      await session.send(Uint8List.fromList(data));
    } catch (error) {
      if (_session == session) _log('错误', error.toString(), null);
    } finally {
      if (mounted && _session == session) setState(() => _sending = false);
    }
  }

  @override
  void dispose() {
    _session?.close();
    _address.dispose();
    _port.dispose();
    _payload.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final active = _session != null;
    final colors = Theme.of(context).colorScheme;
    final panel = colors.surfaceContainerLow;
    return Scaffold(
      appBar: AppBar(
        title: const Row(
          children: [
            Icon(Icons.settings_ethernet_rounded),
            SizedBox(width: 12),
            Text('TUP 端口测试'),
          ],
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 24),
            child: Chip(
              avatar: Icon(
                Icons.circle,
                size: 10,
                color: active ? colors.primary : colors.outline,
              ),
              label: Text(
                _opening
                    ? '启动中'
                    : active
                    ? '会话运行中'
                    : '未启动',
              ),
            ),
          ),
        ],
      ),
      body: Padding(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: SegmentedButton<Mode>(
                showSelectedIcon: false,
                segments: [
                  for (final mode in Mode.values)
                    ButtonSegment(value: mode, label: Text(mode.label)),
                ],
                selected: {_mode},
                onSelectionChanged: active
                    ? null
                    : (modes) {
                        setState(() {
                          final next = modes.single;
                          if (next == Mode.udpGroup) {
                            _address.text = '239.255.0.1';
                          } else if (_mode == Mode.udpGroup) {
                            _address.text = '127.0.0.1';
                          }
                          _mode = next;
                        });
                      },
              ),
            ),
            const SizedBox(height: 10),
            Text(_mode.help, style: TextStyle(color: colors.onSurfaceVariant)),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _address,
                    enabled: !active,
                    decoration: InputDecoration(
                      labelText: _mode.listens
                          ? '监听地址'
                          : _mode == Mode.udpGroup
                          ? '多播地址'
                          : '目标地址',
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                SizedBox(
                  width: 92,
                  child: TextField(
                    controller: _port,
                    enabled: !active,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: '端口'),
                  ),
                ),
                const SizedBox(width: 12),
                FilledButton(
                  onPressed: _toggle,
                  child: Text(
                    active
                        ? '停止'
                        : _mode == Mode.tcpClient
                        ? '连接'
                        : '启动',
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Expanded(
              child: Card(
                margin: EdgeInsets.zero,
                color: panel,
                child: Column(
                  children: [
                    ListTile(
                      title: const Text('收发记录'),
                      trailing: TextButton(
                        onPressed: _entries.isEmpty
                            ? null
                            : () => setState(_entries.clear),
                        child: const Text('清空'),
                      ),
                    ),
                    const Divider(height: 1),
                    Expanded(
                      child: _entries.isEmpty
                          ? const Center(child: Text('暂无收发记录'))
                          : ListView.builder(
                              reverse: true,
                              padding: const EdgeInsets.all(12),
                              itemCount: _entries.length,
                              itemBuilder: (context, index) => _logRow(
                                _entries[_entries.length - 1 - index],
                              ),
                            ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _payload,
              minLines: 2,
              maxLines: 3,
              decoration: InputDecoration(
                labelText: '发送数据',
                hintText: _hex ? '例如 48 69' : '输入 UTF-8 文本',
              ),
            ),
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                SegmentedButton<bool>(
                  segments: const [
                    ButtonSegment(value: false, label: Text('UTF-8')),
                    ButtonSegment(value: true, label: Text('HEX')),
                  ],
                  selected: {_hex},
                  showSelectedIcon: false,
                  onSelectionChanged: (values) =>
                      setState(() => _hex = values.single),
                ),
                FilledButton.icon(
                  onPressed: active && !_opening && !_sending ? _send : null,
                  icon: const Icon(Icons.send_rounded, size: 17),
                  label: const Text('发送'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _logRow(LogEntry entry) {
    final time = entry.time.toIso8601String().substring(11, 23);
    final data = entry.data;
    final colors = Theme.of(context).colorScheme;
    final content = data == null
        ? null
        : _hex
        ? data.map((byte) => byte.toRadixString(16).padLeft(2, '0')).join(' ')
        : utf8.decode(data, allowMalformed: true);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: SelectableText.rich(
        TextSpan(
          children: [
            TextSpan(
              text: '$time  ${entry.action}  ',
              style: TextStyle(
                color: entry.action == '错误' ? colors.error : colors.primary,
              ),
            ),
            TextSpan(text: entry.peer),
            if (data != null)
              TextSpan(text: '  ·  ${data.length} 字节\n$content'),
          ],
        ),
      ),
    );
  }
}
