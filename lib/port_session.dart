import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

enum Mode {
  tcpServer('TCP Server', '监听 TCP 连接'),
  tcpClient('TCP Client', '连接远端 TCP 服务'),
  udpServer('UDP Server', '监听 UDP 数据报，可回复最近的发送方'),
  udpClient('UDP Client', '发送 UDP 数据报并接收回复'),
  udpGroup('UDP Group', '加入 IPv4 多播组并收发数据');

  const Mode(this.label, this.help);
  final String label;
  final String help;

  bool get listens => this == tcpServer || this == udpServer;
}

typedef NetworkLog = void Function(String action, String peer, List<int>? data);

class PortSession {
  PortSession(this.mode, this.log);
  final Mode mode;
  final NetworkLog log;
  final _peers = <Socket>{};
  ServerSocket? _server;
  RawDatagramSocket? _udp;
  InternetAddress? _destination;
  int? _port;
  bool _closed = false;

  Future<void> open(String host, int port) async {
    final addresses = await InternetAddress.lookup(host)
        .timeout(const Duration(seconds: 5));
    if (_closed) return;
    final address = addresses.first;
    switch (mode) {
      case Mode.tcpServer:
        final server = await ServerSocket.bind(address, port);
        if (_closed) {
          await server.close();
          return;
        }
        _server = server;
        server.listen(_attach, onError: _error);
        log('状态', '监听 ${address.address}:$port', null);
      case Mode.tcpClient:
        final socket = await Socket.connect(
          address,
          port,
          timeout: const Duration(seconds: 5),
        );
        _attach(socket);
      case Mode.udpServer:
      case Mode.udpClient:
      case Mode.udpGroup:
        final group = mode == Mode.udpGroup;
        if (group &&
            (address.type != InternetAddressType.IPv4 ||
                !address.isMulticast)) {
          throw const FormatException('请输入 IPv4 多播地址');
        }
        final wildcard = address.type == InternetAddressType.IPv6
            ? InternetAddress.anyIPv6
            : InternetAddress.anyIPv4;
        final socket = await RawDatagramSocket.bind(
          mode.listens ? address : wildcard,
          mode == Mode.udpClient ? 0 : port,
        );
        if (_closed) {
          socket.close();
          return;
        }
        _udp = socket;
        if (group) socket.joinMulticast(address);
        if (!mode.listens) {
          _destination = address;
          _port = port;
        }
        socket.writeEventsEnabled = false;
        socket.listen((event) {
          if (event != RawSocketEvent.read || _closed) return;
          Datagram? packet;
          while ((packet = socket.receive()) != null) {
            final received = packet!;
            if (mode == Mode.udpServer) {
              _destination = received.address;
              _port = received.port;
            }
            log(
              '接收',
              '${received.address.address}:${received.port}',
              received.data,
            );
          }
        }, onError: _error);
        log('状态', '本地端口 ${socket.port}', null);
    }
  }

  void _attach(Socket socket) {
    if (_closed) {
      socket.destroy();
      return;
    }
    _peers.add(socket);
    final peer = '${socket.remoteAddress.address}:${socket.remotePort}';
    log('状态', '已连接 $peer', null);
    socket.listen(
      (data) => log('接收', peer, data),
      onError: _error,
      onDone: () {
        _peers.remove(socket);
        socket.destroy();
        if (!_closed) log('状态', '已断开 $peer', null);
      },
      cancelOnError: false,
    );
  }

  void _error(Object error) {
    if (!_closed) log('错误', error.toString(), null);
  }

  Future<void> send(Uint8List data) async {
    final udp = _udp;
    if (udp != null) {
      final destination = _destination;
      final port = _port;
      if (destination == null || port == null) {
        throw StateError('请先接收一条 UDP 数据，以确定回复地址');
      }
      if (udp.send(data, destination, port) != data.length) {
        throw StateError('数据报未发送，请重试');
      }
      log('发送', '${destination.address}:$port', data);
      return;
    }
    if (_peers.isEmpty) throw StateError('当前没有 TCP 连接');
    await Future.wait(
      _peers.toList().map((socket) async {
        final peer = '${socket.remoteAddress.address}:${socket.remotePort}';
        socket.add(data);
        await socket.flush();
        if (!_closed) log('发送', peer, data);
      }),
    );
  }

  void close() {
    _closed = true;
    final server = _server;
    if (server != null) unawaited(server.close());
    _udp?.close();
    for (final socket in _peers.toList()) {
      socket.destroy();
    }
    _peers.clear();
  }
}
