import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:tup/port_session.dart';

void main() {
  for (final (serverMode, clientMode) in [
    (Mode.tcpServer, Mode.tcpClient),
    (Mode.udpServer, Mode.udpClient),
  ]) {
    test('${serverMode.label} exchanges bytes in both directions', () async {
      const host = '127.0.0.1';
      final probe = await ServerSocket.bind(host, 0);
      final port = probe.port;
      await probe.close();

      final request = Completer<List<int>>();
      final reply = Completer<List<int>>();
      final server = PortSession(serverMode, (action, _, bytes) {
        if (action == '接收') request.complete(bytes!);
      });
      final client = PortSession(clientMode, (action, _, bytes) {
        if (action == '接收') reply.complete(bytes!);
      });
      addTearDown(server.close);
      addTearDown(client.close);
      await server.open(host, port);
      await client.open(host, port);
      await client.send(Uint8List.fromList([0, 0xff, 0x48]));
      expect(await request.future.timeout(const Duration(seconds: 3)), [
        0,
        0xff,
        0x48,
      ]);
      await server.send(Uint8List.fromList([0x49]));
      expect(await reply.future.timeout(const Duration(seconds: 3)), [0x49]);
    });
  }
}
