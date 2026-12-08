import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:landrop/core/device_identity.dart';
import 'package:landrop/core/models/peer_device.dart';
import 'package:landrop/core/transfer_client.dart';
import 'package:landrop/core/transfer_server.dart';

void main() {
  test('传输中取消：抛出 TransferCancelled，只传了第一片', () async {
    final dir = await Directory.systemTemp.createTemp('landrop_cancel');
    final server = TransferServer(
      identity: const DeviceIdentity(id: 'srv', alias: '接收端', platform: 'android'),
      directoryProvider: () async => dir,
    );
    await server.start();

    final src = File('${dir.path}/big.bin');
    src.writeAsBytesSync(List.filled(8 * 1024 * 1024, 7));

    final peer = PeerDevice(
      id: 'srv',
      alias: '接收端',
      platform: 'android',
      host: '127.0.0.1',
      port: server.port,
      lastSeen: DateTime.now(),
    );

    var cancelled = false;
    var progressCalls = 0;

    await expectLater(
      TransferClient().sendFile(
        peer: peer,
        filePath: src.path,
        fileName: 'big.bin',
        transferId: 'cancel-test',
        senderAlias: '发送端',
        senderId: 'me',
        onProgress: (p) {
          progressCalls++;
          if (p > 0.01) cancelled = true; // 第一片传完就要求停止
        },
        isCancelled: () => cancelled,
      ),
      throwsA(isA<TransferCancelled>()),
    );

    expect(cancelled, isTrue);
    // 8 MB / 2 MB = 4 片；取消后不应把剩下的都传完
    expect(progressCalls, lessThan(4));

    await server.stop();
    try {
      dir.deleteSync(recursive: true);
    } catch (_) {}
  }, timeout: const Timeout(Duration(seconds: 60)));
}
