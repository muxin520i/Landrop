import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/models/chat_message.dart';
import '../state/app_state.dart';

/// 传输队列：看清整体进度，单独取消或重试，也可以一键暂停/继续。
class QueuePage extends StatelessWidget {
  const QueuePage({super.key});

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final items = app.queueMessages;
    final scheme = Theme.of(context).colorScheme;

    final running = items.where((m) => m.status == MessageStatus.transferring);
    final waiting = items.where((m) => m.status == MessageStatus.waiting);
    final failed = items.where((m) => m.status == MessageStatus.failed);

    final activeCount = running.length + waiting.length;
    final failedCount = failed.length;

    var totalBytes = 0;
    var doneBytes = 0.0;
    for (final m in items) {
      if (m.status == MessageStatus.failed) continue;
      totalBytes += m.fileSize;
      doneBytes += m.fileSize * m.progress;
    }
    final overall = totalBytes == 0 ? 0.0 : (doneBytes / totalBytes);

    return Scaffold(
      appBar: AppBar(title: const Text('传输队列')),
      body: items.isEmpty
          ? const _EmptyQueue()
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
              children: [
                _SummaryCard(
                  active: activeCount,
                  failed: failedCount,
                  progress: overall,
                  activeBytes: totalBytes,
                ),
                const SizedBox(height: 14),
                for (final m in items) ...[
                  _QueueTile(
                    message: m,
                    speed: app.speedOf(m.id),
                    onCancel: () => app.cancelSend(m.id),
                    onRetry: () => app.retryMessage(m),
                  ),
                  const SizedBox(height: 8),
                ],
                if (activeCount > 0 || failedCount > 0) ...[
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      if (activeCount > 0)
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: app.pauseAllSends,
                            icon: const Icon(Icons.pause_rounded, size: 18),
                            label: Text('暂停全部 ($activeCount)'),
                          ),
                        ),
                      if (activeCount > 0 && failedCount > 0)
                        const SizedBox(width: 10),
                      if (failedCount > 0)
                        Expanded(
                          child: FilledButton.icon(
                            onPressed: app.retryAllFailed,
                            icon: const Icon(Icons.refresh_rounded, size: 18),
                            label: Text('全部重试 ($failedCount)'),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    '暂停后已传的部分保留在对方，点重试会从断点接着传',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 11,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ],
            ),
    );
  }
}

class _SummaryCard extends StatelessWidget {
  const _SummaryCard({
    required this.active,
    required this.failed,
    required this.progress,
    required this.activeBytes,
  });

  final int active;
  final int failed;
  final double progress;
  final int activeBytes;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final percent = (progress * 100).clamp(0, 100).toStringAsFixed(0);

    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 15),
      decoration: BoxDecoration(
        color: scheme.primary.withOpacity(0.08),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                '$percent%',
                style: TextStyle(
                  fontSize: 26,
                  height: 1,
                  fontWeight: FontWeight.w700,
                  color: scheme.primary,
                ),
              ),
              const SizedBox(width: 8),
              Padding(
                padding: const EdgeInsets.only(bottom: 3),
                child: Text(
                  active > 0
                      ? '$active 个在队列 · ${formatBytes(activeBytes)}'
                      : '没有进行中的传输',
                  style: TextStyle(
                    fontSize: 12,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 11),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: progress,
              minHeight: 6,
              backgroundColor: scheme.primary.withOpacity(0.14),
            ),
          ),
          if (failed > 0) ...[
            const SizedBox(height: 9),
            Row(
              children: [
                Icon(Icons.error_outline_rounded, size: 15, color: scheme.error),
                const SizedBox(width: 5),
                Text(
                  '$failed 个失败，可单独重试或全部重试',
                  style: TextStyle(fontSize: 11.5, color: scheme.error),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _QueueTile extends StatelessWidget {
  const _QueueTile({
    required this.message,
    required this.speed,
    required this.onCancel,
    required this.onRetry,
  });

  final ChatMessage message;
  final double? speed;
  final VoidCallback onCancel;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final failed = message.status == MessageStatus.failed;
    final transferring = message.status == MessageStatus.transferring;

    final String status;
    if (failed) {
      status = message.error?.isNotEmpty == true ? message.error! : '传输失败';
    } else if (transferring) {
      final pct = (message.progress * 100).clamp(0, 100).toStringAsFixed(0);
      final sp = speed == null ? '' : ' · ${formatSpeed(speed!)}';
      status = '$pct%$sp';
    } else {
      status = '排队中 · ${formatBytes(message.fileSize)}';
    }

    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 6, 12),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest.withOpacity(0.5),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: (failed ? scheme.error : scheme.primary).withOpacity(0.12),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(
              _iconFor(message.fileName),
              size: 19,
              color: failed ? scheme.error : scheme.primary,
            ),
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  message.fileName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  status,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11,
                    color: failed ? scheme.error : scheme.onSurfaceVariant,
                  ),
                ),
                if (transferring) ...[
                  const SizedBox(height: 6),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(3),
                    child: LinearProgressIndicator(
                      value: message.progress,
                      minHeight: 3.5,
                      backgroundColor: scheme.primary.withOpacity(0.12),
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 4),
          TextButton(
            onPressed: failed ? onRetry : onCancel,
            style: TextButton.styleFrom(
              minimumSize: const Size(56, 36),
              padding: const EdgeInsets.symmetric(horizontal: 10),
              foregroundColor: failed ? scheme.primary : scheme.onSurfaceVariant,
            ),
            child: Text(
              failed ? '重试' : '取消',
              style: const TextStyle(fontSize: 12.5),
            ),
          ),
        ],
      ),
    );
  }
}

IconData _iconFor(String name) {
  final dot = name.lastIndexOf('.');
  final ext = dot < 0 ? '' : name.substring(dot + 1).toLowerCase();
  if (const {'jpg', 'jpeg', 'png', 'gif', 'webp', 'heic', 'bmp'}
      .contains(ext)) {
    return Icons.image_outlined;
  }
  if (const {'mp4', 'mov', 'm4v', 'webm', 'mkv', 'avi'}.contains(ext)) {
    return Icons.movie_outlined;
  }
  if (const {'zip', 'rar', '7z', 'tar', 'gz'}.contains(ext)) {
    return Icons.folder_zip_outlined;
  }
  if (const {'pdf'}.contains(ext)) return Icons.picture_as_pdf_outlined;
  if (const {'doc', 'docx', 'txt', 'md'}.contains(ext)) {
    return Icons.description_outlined;
  }
  return Icons.insert_drive_file_outlined;
}

class _EmptyQueue extends StatelessWidget {
  const _EmptyQueue();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 80,
            height: 80,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: scheme.primary.withOpacity(0.09),
            ),
            child: Icon(
              Icons.swap_vert_rounded,
              size: 34,
              color: scheme.primary,
            ),
          ),
          const SizedBox(height: 16),
          const Text(
            '没有进行中的传输',
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 6),
          Text(
            '发送文件后会出现在这里\n可以取消、暂停，失败了一键重试',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 12,
              height: 1.6,
              color: scheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}
