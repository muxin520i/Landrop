import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:share_plus/share_plus.dart';

import '../core/received_files.dart';

enum FileKind { all, image, video, doc, archive, other }

FileKind fileKindOf(String ext) {
  const images = {'jpg', 'jpeg', 'png', 'gif', 'webp', 'heic', 'heif', 'bmp'};
  const videos = {'mp4', 'mov', 'm4v', 'webm', 'mkv', 'avi', '3gp'};
  const docs = {
    'pdf',
    'doc',
    'docx',
    'xls',
    'xlsx',
    'csv',
    'ppt',
    'pptx',
    'txt',
    'md',
  };
  const archives = {'zip', 'rar', '7z', 'tar', 'gz'};
  if (images.contains(ext)) return FileKind.image;
  if (videos.contains(ext)) return FileKind.video;
  if (docs.contains(ext)) return FileKind.doc;
  if (archives.contains(ext)) return FileKind.archive;
  return FileKind.other;
}

String fileKindLabel(FileKind kind) {
  switch (kind) {
    case FileKind.all:
      return '全部';
    case FileKind.image:
      return '图片';
    case FileKind.video:
      return '视频';
    case FileKind.doc:
      return '文档';
    case FileKind.archive:
      return '压缩包';
    case FileKind.other:
      return '其他';
  }
}

/// 按文件名与类型筛选。查询串为空、类型为 all 时原样返回。
List<ReceivedFile> filterReceivedFiles(
  List<ReceivedFile> all,
  String query,
  FileKind kind,
) {
  final q = query.trim().toLowerCase();
  return all.where((f) {
    if (q.isNotEmpty && !f.name.toLowerCase().contains(q)) return false;
    if (kind == FileKind.all) return true;
    return fileKindOf(f.extension) == kind;
  }).toList();
}

/// 按修改时间分组：今天 / 昨天 / 本周 / 本月 / 更早。
String fileGroupLabel(DateTime time, {DateTime? now}) {
  final current = now ?? DateTime.now();
  final today = DateTime(current.year, current.month, current.day);
  final day = DateTime(time.year, time.month, time.day);
  final diff = today.difference(day).inDays;
  if (diff <= 0) return '今天';
  if (diff == 1) return '昨天';
  if (diff < 7) return '本周';
  if (diff < 30) return '本月';
  return '更早';
}

/// 管理已接收的文件：搜索、按类型筛选、按日期分组、批量分享与删除。
class FilesPage extends StatefulWidget {
  const FilesPage({super.key});

  @override
  State<FilesPage> createState() => _FilesPageState();
}

class _FilesPageState extends State<FilesPage> {
  List<ReceivedFile>? _files;
  bool _busy = false;

  String _query = '';
  FileKind _kind = FileKind.all;

  /// 多选模式：长按任意文件进入，标题栏变成「已选 N 项」。
  bool _selecting = false;
  final Set<String> _selected = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final files = await listReceivedFiles();
    if (!mounted) return;
    setState(() => _files = files);
  }

  List<ReceivedFile> get _filtered =>
      filterReceivedFiles(_files ?? const <ReceivedFile>[], _query, _kind);

  int get _totalBytes =>
      (_files ?? const <ReceivedFile>[]).fold(0, (sum, f) => sum + f.size);

  int get _filteredBytes =>
      _filtered.fold<int>(0, (sum, f) => sum + f.size);

  Rect _shareOrigin() {
    final box = context.findRenderObject() as RenderBox?;
    if (box == null) return const Rect.fromLTWH(0, 0, 1, 1);
    final size = box.size;
    return Rect.fromCenter(
      center: Offset(size.width / 2, size.height / 2),
      width: 1,
      height: 1,
    );
  }

  Future<void> _open(ReceivedFile file) async {
    try {
      await Share.shareXFiles(
        [XFile(file.path)],
        subject: file.name,
        sharePositionOrigin: _shareOrigin(),
      );
    } catch (e) {
      _snack('打开失败：$e');
    }
  }

  Future<void> _delete(ReceivedFile file) async {
    final ok = await _confirm(
      '删除文件',
      '「${file.name}」会从本机磁盘上删掉，无法恢复。',
      '删除',
    );
    if (ok != true) return;
    setState(() => _busy = true);
    final done = await deleteReceivedFile(file);
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (done) {
        _files = [...?_files?.where((e) => e.path != file.path)];
      }
    });
    _snack(done ? '已删除' : '删除失败，请重试');
  }

  Future<void> _clearAll() async {
    final count = _files?.length ?? 0;
    final ok = await _confirm(
      '清空全部',
      '将删除 $count 个文件，共 ${formatBytes(_totalBytes)}，无法恢复。',
      '全部删除',
    );
    if (ok != true) return;
    setState(() => _busy = true);
    final removed = await deleteAllReceivedFiles();
    if (!mounted) return;
    setState(() => _busy = false);
    await _load();
    if (!mounted) return;
    _snack('已删除 $removed 个文件');
  }

  void _enterSelect(ReceivedFile file) {
    setState(() {
      _selecting = true;
      _selected.add(file.path);
    });
  }

  void _toggle(ReceivedFile file) {
    setState(() {
      if (!_selected.remove(file.path)) {
        _selected.add(file.path);
      }
      if (_selected.isEmpty) _selecting = false;
    });
  }

  void _exitSelect() {
    setState(() {
      _selecting = false;
      _selected.clear();
    });
  }

  void _toggleSelectAll() {
    final visible = _filtered;
    setState(() {
      final allSelected = visible.every((f) => _selected.contains(f.path));
      if (allSelected) {
        _selected.removeAll(visible.map((e) => e.path));
      } else {
        _selected.addAll(visible.map((e) => e.path));
      }
      if (_selected.isEmpty) _selecting = false;
    });
  }

  Future<void> _shareSelected() async {
    final targets =
        _filtered.where((f) => _selected.contains(f.path)).toList();
    if (targets.isEmpty) return;
    try {
      await Share.shareXFiles(
        targets.map((f) => XFile(f.path)).toList(),
        subject: targets.length == 1 ? targets.first.name : '${targets.length} 个文件',
        sharePositionOrigin: _shareOrigin(),
      );
    } catch (e) {
      _snack('分享失败：$e');
    }
  }

  Future<void> _deleteSelected() async {
    final targets =
        _filtered.where((f) => _selected.contains(f.path)).toList();
    if (targets.isEmpty) return;

    final bytes = targets.fold<int>(0, (sum, f) => sum + f.size);
    final ok = await _confirm(
      '删除 ${targets.length} 个文件',
      '共 ${formatBytes(bytes)}，会从本机磁盘上删掉，无法恢复。',
      '删除',
    );
    if (ok != true) return;

    setState(() => _busy = true);
    final paths = targets.map((f) => f.path).toSet();
    var removed = 0;
    for (final file in targets) {
      if (await deleteReceivedFile(file)) removed++;
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _selecting = false;
      _selected.clear();
      _files = _files?.where((f) => !paths.contains(f.path)).toList();
    });
    _snack('已删除 $removed 个文件');
  }

  Future<bool?> _confirm(String title, String content, String action) {
    return showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(content),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(ctx).colorScheme.error,
              foregroundColor: Theme.of(ctx).colorScheme.onError,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(action),
          ),
        ],
      ),
    );
  }

  void _snack(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(text), duration: const Duration(seconds: 2)),
      );
  }

  @override
  Widget build(BuildContext context) {
    final files = _files;
    final scheme = Theme.of(context).colorScheme;
    final filtered = _filtered;

    // 扁平成「分组头 + 文件」的列表，ListView.builder 直接按 index 取
    final entries = <Object>[];
    String? group;
    for (final f in filtered) {
      final g = fileGroupLabel(f.modified);
      if (g != group) {
        entries.add(g);
        group = g;
      }
      entries.add(f);
    }

    final total = files?.length ?? 0;
    final allVisibleSelected = filtered.isNotEmpty &&
        filtered.every((f) => _selected.contains(f.path));

    return Scaffold(
      appBar: AppBar(
        leading: _selecting
            ? IconButton(
                tooltip: '退出多选',
                icon: const Icon(Icons.close_rounded),
                onPressed: _exitSelect,
              )
            : null,
        title: Text(_selecting ? '已选 ${_selected.length} 项' : '管理文件'),
        actions: [
          if (_selecting)
            TextButton(
              onPressed: filtered.isEmpty ? null : _toggleSelectAll,
              child: Text(allVisibleSelected ? '取消全选' : '全选'),
            ),
          if (!_selecting && total > 0)
            IconButton(
              tooltip: '清空全部',
              icon: const Icon(Icons.delete_sweep_outlined),
              onPressed: _busy ? null : _clearAll,
            ),
          const SizedBox(width: 4),
        ],
      ),
      bottomNavigationBar: _selecting
          ? SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size.fromHeight(46),
                        ),
                        onPressed: (_selected.isEmpty || _busy)
                            ? null
                            : _shareSelected,
                        icon: const Icon(Icons.ios_share_rounded, size: 19),
                        label: Text('分享 ${_selected.length} 项'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: scheme.error,
                          foregroundColor: scheme.onError,
                          minimumSize: const Size.fromHeight(46),
                        ),
                        onPressed: (_selected.isEmpty || _busy)
                            ? null
                            : _deleteSelected,
                        icon: const Icon(Icons.delete_outline_rounded, size: 19),
                        label: Text('删除 ${_selected.length} 项'),
                      ),
                    ),
                  ],
                ),
              ),
            )
          : null,
      body: files == null
          ? const Center(child: CircularProgressIndicator(strokeWidth: 2.4))
          : Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 8, 14, 0),
                  child: TextField(
                    onChanged: (v) => setState(() => _query = v),
                    textInputAction: TextInputAction.search,
                    style: const TextStyle(fontSize: 13.5),
                    decoration: InputDecoration(
                      hintText: '搜索文件名',
                      hintStyle: TextStyle(
                        fontSize: 13.5,
                        color: scheme.onSurfaceVariant,
                      ),
                      prefixIcon: Icon(
                        Icons.search_rounded,
                        size: 20,
                        color: scheme.onSurfaceVariant,
                      ),
                      suffixIcon: _query.isEmpty
                          ? null
                          : IconButton(
                              tooltip: '清除',
                              icon: const Icon(Icons.cancel_rounded, size: 17),
                              onPressed: () {
                                FocusScope.of(context).unfocus();
                                setState(() => _query = '');
                              },
                            ),
                      isDense: true,
                      contentPadding:
                          const EdgeInsets.symmetric(vertical: 11),
                      filled: true,
                      fillColor: scheme.surfaceContainerHighest.withOpacity(0.6),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                ),
                SizedBox(
                  height: 46,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.fromLTRB(14, 8, 14, 4),
                    children: [
                      for (final kind in FileKind.values) ...[
                        _FilterChip(
                          label: fileKindLabel(kind),
                          active: _kind == kind,
                          onTap: () => setState(() => _kind = kind),
                        ),
                        const SizedBox(width: 8),
                      ],
                    ],
                  ),
                ),
                Expanded(
                  child: files.isEmpty
                      ? const _EmptyFiles()
                      : filtered.isEmpty
                          ? const _NoMatch()
                          : RefreshIndicator(
                              onRefresh: _load,
                              child: ListView.builder(
                                padding:
                                    const EdgeInsets.fromLTRB(14, 4, 14, 20),
                                itemCount: entries.length + 1,
                                itemBuilder: (context, index) {
                                  if (index == 0) {
                                    return Padding(
                                      padding: const EdgeInsets.only(
                                          left: 4, bottom: 6),
                                      child: Text(
                                        _query.isEmpty && _kind == FileKind.all
                                            ? '${filtered.length} 个文件 · 共 ${formatBytes(_filteredBytes)}'
                                            : '筛选出 ${filtered.length} 个 · ${formatBytes(_filteredBytes)}',
                                        style: TextStyle(
                                          fontSize: 12,
                                          color: scheme.onSurfaceVariant,
                                        ),
                                      ),
                                    );
                                  }
                                  final entry = entries[index - 1];
                                  if (entry is String) {
                                    return Padding(
                                      padding: const EdgeInsets.fromLTRB(
                                          4, 10, 4, 7),
                                      child: Text(
                                        entry,
                                        style: TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w600,
                                          color: scheme.onSurfaceVariant,
                                        ),
                                      ),
                                    );
                                  }
                                  final file = entry as ReceivedFile;
                                  final selected =
                                      _selected.contains(file.path);
                                  return Padding(
                                    padding: const EdgeInsets.only(bottom: 8),
                                    child: _FileTile(
                                      file: file,
                                      selecting: _selecting,
                                      selected: selected,
                                      onTap: _selecting
                                          ? () => _toggle(file)
                                          : () => _open(file),
                                      onLongPress: _selecting
                                          ? () => _toggle(file)
                                          : () => _enterSelect(file),
                                      onDelete: (_busy || _selecting)
                                          ? null
                                          : () => _delete(file),
                                    ),
                                  );
                                },
                              ),
                            ),
                ),
              ],
            ),
    );
  }
}

class _FilterChip extends StatelessWidget {
  const _FilterChip({
    required this.label,
    required this.active,
    required this.onTap,
  });

  final String label;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: active
          ? scheme.primary.withOpacity(0.14)
          : scheme.surfaceContainerHighest.withOpacity(0.55),
      borderRadius: BorderRadius.circular(9),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 7),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: active ? FontWeight.w600 : FontWeight.w400,
              color: active ? scheme.primary : scheme.onSurfaceVariant,
            ),
          ),
        ),
      ),
    );
  }
}

class _FileTile extends StatelessWidget {
  const _FileTile({
    required this.file,
    required this.onTap,
    required this.onDelete,
    required this.selecting,
    required this.selected,
    required this.onLongPress,
  });

  final ReceivedFile file;
  final VoidCallback onTap;
  final VoidCallback? onDelete;
  final bool selecting;
  final bool selected;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final time = DateFormat('MM-dd HH:mm').format(file.modified);

    return Material(
      color: selected
          ? scheme.primary.withOpacity(0.10)
          : scheme.surfaceContainerHighest.withOpacity(0.5),
      borderRadius: BorderRadius.circular(14),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        child: Padding(
          padding: EdgeInsets.fromLTRB(selecting ? 8 : 12, 10, 4, 10),
          child: Row(
            children: [
              if (selecting) ...[
                Icon(
                  selected
                      ? Icons.check_circle_rounded
                      : Icons.radio_button_unchecked_rounded,
                  size: 21,
                  color: selected ? scheme.primary : scheme.outline,
                ),
                const SizedBox(width: 10),
              ],
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: scheme.primary.withOpacity(0.12),
                  borderRadius: BorderRadius.circular(11),
                ),
                child: Icon(
                  _iconFor(file.extension),
                  color: scheme.primary,
                  size: 21,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      file.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 13.5,
                        height: 1.3,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '${formatBytes(file.size)} · $time',
                      style: TextStyle(
                        fontSize: 11,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              if (!selecting)
                IconButton(
                  tooltip: '删除',
                  icon: Icon(
                    Icons.delete_outline_rounded,
                    size: 20,
                    color: scheme.error,
                  ),
                  onPressed: onDelete,
                )
              else
                const SizedBox(width: 8),
            ],
          ),
        ),
      ),
    );
  }
}

class _EmptyFiles extends StatelessWidget {
  const _EmptyFiles();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 84,
            height: 84,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: scheme.primary.withOpacity(0.09),
            ),
            child: Icon(
              Icons.folder_open_rounded,
              size: 36,
              color: scheme.primary,
            ),
          ),
          const SizedBox(height: 18),
          const Text(
            '还没有接收过文件',
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 6),
          Text(
            '收到的文件会出现在这里\n可以在这里直接删除',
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

class _NoMatch extends StatelessWidget {
  const _NoMatch();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.search_off_rounded,
            size: 40,
            color: scheme.onSurfaceVariant.withOpacity(0.6),
          ),
          const SizedBox(height: 12),
          Text(
            '没有匹配的文件',
            style: TextStyle(fontSize: 13.5, color: scheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}

IconData _iconFor(String ext) {
  switch (ext) {
    case 'jpg':
    case 'jpeg':
    case 'png':
    case 'gif':
    case 'webp':
    case 'heic':
    case 'bmp':
      return Icons.image_outlined;
    case 'mp4':
    case 'mov':
    case 'mkv':
    case 'avi':
    case 'webm':
      return Icons.movie_outlined;
    case 'mp3':
    case 'm4a':
    case 'wav':
    case 'flac':
    case 'aac':
      return Icons.audiotrack_outlined;
    case 'pdf':
      return Icons.picture_as_pdf_outlined;
    case 'zip':
    case 'rar':
    case '7z':
    case 'tar':
    case 'gz':
      return Icons.folder_zip_outlined;
    case 'apk':
      return Icons.android_rounded;
    case 'doc':
    case 'docx':
      return Icons.description_outlined;
    case 'xls':
    case 'xlsx':
    case 'csv':
      return Icons.table_chart_outlined;
    case 'ppt':
    case 'pptx':
      return Icons.slideshow_outlined;
    case 'txt':
    case 'md':
      return Icons.article_outlined;
    default:
      return Icons.insert_drive_file_outlined;
  }
}
