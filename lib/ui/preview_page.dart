import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';
import 'package:video_player/video_player.dart';

import '../core/models/chat_message.dart';

/// 能在 App 内直接看的格式。其余类型仍然交给系统分享面板。
const Set<String> kImageExtensions = {
  'jpg',
  'jpeg',
  'png',
  'gif',
  'webp',
  'bmp',
  'heic',
  'heif',
};

const Set<String> kVideoExtensions = {
  'mp4',
  'mov',
  'm4v',
  'webm',
  'mkv',
  'avi',
};

String _extOf(String name) {
  final dot = name.lastIndexOf('.');
  if (dot < 0 || dot == name.length - 1) return '';
  return name.substring(dot + 1).toLowerCase();
}

bool isPreviewableImage(String name) => kImageExtensions.contains(_extOf(name));

bool isPreviewableVideo(String name) => kVideoExtensions.contains(_extOf(name));

bool isPreviewable(String name) =>
    isPreviewableImage(name) || isPreviewableVideo(name);

/// 媒体预览页：图片可双指缩放、左右滑动切换，视频内嵌播放。
///
/// 只接收图片与视频；其他类型在点开时仍走系统分享面板。
class PreviewPage extends StatefulWidget {
  const PreviewPage({
    super.key,
    required this.items,
    required this.initialIndex,
  });

  final List<ChatMessage> items;
  final int initialIndex;

  @override
  State<PreviewPage> createState() => _PreviewPageState();
}

class _PreviewPageState extends State<PreviewPage> {
  late final PageController _controller;
  late int _index;

  @override
  void initState() {
    super.initState();
    _index = widget.initialIndex.clamp(0, widget.items.length - 1);
    _controller = PageController(initialPage: _index);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  ChatMessage get _current => widget.items[_index];

  Rect _shareOrigin() {
    final box = context.findRenderObject() as RenderBox?;
    if (box == null) return const Rect.fromLTWH(0, 0, 1, 1);
    return Rect.fromCenter(
      center: Offset(box.size.width / 2, box.size.height / 2),
      width: 1,
      height: 1,
    );
  }

  Future<void> _share() async {
    final path = _current.localPath;
    if (path == null) return;
    try {
      await Share.shareXFiles(
        [XFile(path)],
        subject: _current.fileName,
        sharePositionOrigin: _shareOrigin(),
      );
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: Colors.black,
        body: Stack(
          children: [
            PageView.builder(
              controller: _controller,
              itemCount: widget.items.length,
              onPageChanged: (i) => setState(() => _index = i),
              itemBuilder: (context, i) {
                final item = widget.items[i];
                final path = item.localPath;
                if (path == null) return const _Broken();
                if (isPreviewableImage(item.fileName)) {
                  return _ImageView(path: path, name: item.fileName);
                }
                return _VideoView(
                  path: path,
                  name: item.fileName,
                  active: i == _index,
                );
              },
            ),
            Positioned(
              left: 0,
              right: 0,
              top: 0,
              child: _TopBar(
                title: _current.fileName,
                subtitle: widget.items.length > 1
                    ? '${_index + 1} / ${widget.items.length}'
                    : null,
                onClose: () => Navigator.of(context).maybePop(),
                onShare: _share,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TopBar extends StatelessWidget {
  const _TopBar({
    required this.title,
    required this.subtitle,
    required this.onClose,
    required this.onShare,
  });

  final String title;
  final String? subtitle;
  final VoidCallback onClose;
  final VoidCallback onShare;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xB3000000), Color(0x00000000)],
        ),
      ),
      padding: const EdgeInsets.only(top: 4, bottom: 18),
      child: SafeArea(
        bottom: false,
        child: Row(
          children: [
            IconButton(
              tooltip: '关闭',
              onPressed: onClose,
              icon: const Icon(Icons.close_rounded, color: Colors.white),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (subtitle != null)
                    Text(
                      subtitle!,
                      style: const TextStyle(
                        color: Color(0xB3FFFFFF),
                        fontSize: 11,
                      ),
                    ),
                ],
              ),
            ),
            IconButton(
              tooltip: '发送到其他应用',
              onPressed: onShare,
              icon: const Icon(Icons.ios_share_rounded, color: Colors.white),
            ),
            const SizedBox(width: 4),
          ],
        ),
      ),
    );
  }
}

class _ImageView extends StatefulWidget {
  const _ImageView({required this.path, required this.name});

  final String path;
  final String name;

  @override
  State<_ImageView> createState() => _ImageViewState();
}

class _ImageViewState extends State<_ImageView> {
  final TransformationController _controller = TransformationController();
  bool _zoomed = false;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_onTransform);
  }

  void _onTransform() {
    final zoomed = _controller.value.getMaxScaleOnAxis() > 1.01;
    if (zoomed != _zoomed && mounted) {
      setState(() => _zoomed = zoomed);
    }
  }

  @override
  void dispose() {
    _controller.removeListener(_onTransform);
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return InteractiveViewer(
      transformationController: _controller,
      minScale: 1,
      maxScale: 4,
      // 没放大时不接管单指拖动，否则会和左右翻页抢手势；
      // 放大之后才允许平移，双指缩放始终可用。
      panEnabled: _zoomed,
      child: SizedBox.expand(
        child: Image.file(
          File(widget.path),
          fit: BoxFit.contain,
          errorBuilder: (_, __, ___) =>
              _Broken(name: widget.name, path: widget.path),
        ),
      ),
    );
  }
}

class _VideoView extends StatefulWidget {
  const _VideoView({
    required this.path,
    required this.name,
    required this.active,
  });

  final String path;
  final String name;
  final bool active;

  @override
  State<_VideoView> createState() => _VideoViewState();
}

class _VideoViewState extends State<_VideoView> {
  VideoPlayerController? _controller;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    // 只有当前页才加载视频，滑到相邻页时再初始化，避免一次开好几个解码器
    if (widget.active) _init();
  }

  Future<void> _init() async {
    if (_controller != null) return;
    final controller = VideoPlayerController.file(File(widget.path));
    try {
      await controller.initialize();
      if (!mounted) {
        await controller.dispose();
        return;
      }
      await controller.setLooping(false);
      setState(() => _controller = controller);
    } catch (_) {
      await controller.dispose();
      if (mounted) setState(() => _failed = true);
    }
  }

  @override
  void didUpdateWidget(covariant _VideoView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!oldWidget.active && widget.active) {
      _init();
    }
    // 滑到别的页就暂停，避免背景里还在响
    if (oldWidget.active && !widget.active) {
      _controller?.pause();
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_failed) return _Broken(name: widget.name, path: widget.path);
    final controller = _controller;
    if (controller == null) {
      return const Center(
        child: SizedBox(
          width: 26,
          height: 26,
          child: CircularProgressIndicator(strokeWidth: 2.2, color: Colors.white),
        ),
      );
    }

    return Center(
      child: GestureDetector(
        onTap: () {
          if (controller.value.isPlaying) {
            controller.pause();
          } else {
            controller.play();
          }
        },
        child: Stack(
          alignment: Alignment.center,
          children: [
            AspectRatio(
              aspectRatio: controller.value.aspectRatio,
              child: VideoPlayer(controller),
            ),
            // 播放/暂停图标跟着播放器状态走：缓冲、播完都会自动更新
            ValueListenableBuilder<VideoPlayerValue>(
              valueListenable: controller,
              builder: (context, value, _) {
                if (value.isPlaying) return const SizedBox.shrink();
                return Container(
                  width: 62,
                  height: 62,
                  decoration: const BoxDecoration(
                    color: Color(0x66000000),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.play_arrow_rounded,
                    color: Colors.white,
                    size: 38,
                  ),
                );
              },
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: VideoProgressIndicator(
                controller,
                allowScrubbing: true,
                padding: const EdgeInsets.symmetric(vertical: 6),
                colors: const VideoProgressColors(
                  playedColor: Colors.white,
                  bufferedColor: Color(0x66FFFFFF),
                  backgroundColor: Color(0x33FFFFFF),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Broken extends StatelessWidget {
  const _Broken({this.name, this.path});

  final String? name;
  final String? path;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(
            Icons.broken_image_outlined,
            color: Color(0x99FFFFFF),
            size: 46,
          ),
          const SizedBox(height: 12),
          const Text(
            '这个格式没法直接预览',
            style: TextStyle(color: Colors.white, fontSize: 14),
          ),
          const SizedBox(height: 6),
          Text(
            name ?? '',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: Color(0x99FFFFFF), fontSize: 12),
          ),
          if (path != null) ...[
            const SizedBox(height: 18),
            OutlinedButton(
              style: OutlinedButton.styleFrom(
                foregroundColor: Colors.white,
                side: const BorderSide(color: Color(0x66FFFFFF)),
              ),
              onPressed: () {
                final box = context.findRenderObject() as RenderBox?;
                Share.shareXFiles(
                  [XFile(path!)],
                  subject: name,
                  sharePositionOrigin: box == null
                      ? const Rect.fromLTWH(0, 0, 1, 1)
                      : Rect.fromCenter(
                          center: Offset(
                            box.size.width / 2,
                            box.size.height / 2,
                          ),
                          width: 1,
                          height: 1,
                        ),
                );
              },
              child: const Text('用其他应用打开'),
            ),
          ],
        ],
      ),
    );
  }
}
