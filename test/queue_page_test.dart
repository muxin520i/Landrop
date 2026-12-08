import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:landrop/core/models/chat_message.dart';
import 'package:landrop/state/app_state.dart';
import 'package:landrop/ui/queue_page.dart';

ChatMessage _m({
  required String id,
  required MessageStatus status,
  double progress = 0,
  String? error,
  String name = '示例文件.mp4',
  int size = 104857600,
}) {
  return ChatMessage(
    id: id,
    peerId: 'peer-1',
    peerAlias: '另一台手机',
    direction: MessageDirection.outgoing,
    fileName: name,
    fileSize: size,
    timestamp: DateTime.now().millisecondsSinceEpoch,
    localPath: '/tmp/$name',
    status: status,
    progress: progress,
    error: error,
  );
}

void main() {
  testWidgets('队列页三种状态都能渲染', (tester) async {
    final app = AppState();
    app.messages.addAll([
      _m(id: 'a', status: MessageStatus.transferring, progress: 0.42),
      _m(id: 'b', status: MessageStatus.waiting, name: '合同扫描件.pdf', size: 3200000),
      _m(id: 'c', status: MessageStatus.failed, error: '对方已离线，请重新选择设备', name: '备份.zip'),
      _m(id: 'd', status: MessageStatus.success, progress: 1, name: '已经完成的.txt'),
    ]);

    await tester.pumpWidget(
      ChangeNotifierProvider<AppState>.value(
        value: app,
        child: const MaterialApp(home: QueuePage()),
      ),
    );
    await tester.pump();

    expect(find.text('传输队列'), findsOneWidget);
    expect(find.text('42%'), findsOneWidget);
    expect(find.text('排队中 · 3.1 MB'), findsOneWidget);
    expect(find.text('对方已离线，请重新选择设备'), findsOneWidget);
    // 已完成的不进队列
    expect(find.text('已经完成的.txt'), findsNothing);
    expect(find.text('暂停全部 (2)'), findsOneWidget);
    expect(find.text('全部重试 (1)'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('队列为空时显示空状态', (tester) async {
    await tester.pumpWidget(
      ChangeNotifierProvider<AppState>.value(
        value: AppState(),
        child: const MaterialApp(home: QueuePage()),
      ),
    );
    await tester.pump();
    expect(find.text('没有进行中的传输'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
