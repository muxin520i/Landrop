import 'package:flutter_test/flutter_test.dart';

import 'package:landrop/core/received_files.dart';
import 'package:landrop/ui/files_page.dart';

ReceivedFile _f(String name, {int size = 1024}) {
  return ReceivedFile(
    path: '/tmp/Received/$name',
    name: name,
    size: size,
    modified: DateTime(2026, 12, 8, 20),
  );
}

void main() {
  group('文件类型归类', () {
    test('常见扩展名', () {
      expect(fileKindOf('jpg'), FileKind.image);
      expect(fileKindOf('heic'), FileKind.image);
      expect(fileKindOf('mov'), FileKind.video);
      expect(fileKindOf('pdf'), FileKind.doc);
      expect(fileKindOf('docx'), FileKind.doc);
      expect(fileKindOf('zip'), FileKind.archive);
      expect(fileKindOf('apk'), FileKind.other);
      expect(fileKindOf(''), FileKind.other);
    });

    test('大小写不敏感（extension getter 已转小写）', () {
      final f = _f('照片.HEIC');
      expect(f.extension, 'heic');
      expect(fileKindOf(f.extension), FileKind.image);
    });
  });

  group('筛选', () {
    final all = [
      _f('IMG_2043.jpg'),
      _f('录屏 2026.mov'),
      _f('产品需求文档.pdf'),
      _f('backup.zip'),
      _f('README'),
    ];

    test('全部 + 空查询：原样返回', () {
      expect(filterReceivedFiles(all, '', FileKind.all).length, 5);
      expect(filterReceivedFiles(all, '   ', FileKind.all).length, 5);
    });

    test('按类型', () {
      expect(filterReceivedFiles(all, '', FileKind.image).single.name,
          'IMG_2043.jpg');
      expect(filterReceivedFiles(all, '', FileKind.video).single.name,
          '录屏 2026.mov');
      expect(filterReceivedFiles(all, '', FileKind.archive).single.name,
          'backup.zip');
    });

    test('按名称，中文与大小写都能搜', () {
      expect(filterReceivedFiles(all, '合同', FileKind.all), isEmpty);
      expect(filterReceivedFiles(all, '需求', FileKind.all).single.name,
          '产品需求文档.pdf');
      expect(filterReceivedFiles(all, 'readme', FileKind.all).single.name,
          'README');
    });

    test('类型与关键字叠加', () {
      expect(filterReceivedFiles(all, '录屏', FileKind.video).length, 1);
      expect(filterReceivedFiles(all, '录屏', FileKind.image), isEmpty);
    });
  });

  group('日期分组', () {
    final now = DateTime(2026, 12, 8, 21);

    test('今天 / 昨天 / 本周 / 本月 / 更早', () {
      expect(fileGroupLabel(DateTime(2026, 12, 8, 1), now: now), '今天');
      expect(fileGroupLabel(DateTime(2026, 12, 7, 23), now: now), '昨天');
      expect(fileGroupLabel(DateTime(2026, 12, 4), now: now), '本周');
      expect(fileGroupLabel(DateTime(2026, 11, 20), now: now), '本月');
      expect(fileGroupLabel(DateTime(2026, 9, 1), now: now), '更早');
    });

    test('未来时间按今天处理（设备时间不准时不会跑到「更早」）', () {
      expect(fileGroupLabel(DateTime(2026, 12, 9), now: now), '今天');
    });
  });
}
