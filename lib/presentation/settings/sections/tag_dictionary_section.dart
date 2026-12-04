import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:get_it/get_it.dart';
import 'package:comic_reader/data/local/tag_dictionary_store.dart';
import 'section_widgets.dart';

/// User-editable aliases plus downloadable offline Pixiv and Danbooru databases.
class TagDictionarySection extends StatefulWidget {
  const TagDictionarySection({super.key});

  @override
  State<TagDictionarySection> createState() => _TagDictionarySectionState();
}

class _TagDictionarySectionState extends State<TagDictionarySection> {
  final _aliasController = TextEditingController();
  final _canonicalController = TextEditingController();
  final _store = GetIt.instance<TagDictionaryStore>();

  @override
  void initState() {
    super.initState();
    _store.init();
  }

  @override
  void dispose() {
    _aliasController.dispose();
    _canonicalController.dispose();
    super.dispose();
  }

  Future<void> _add() async {
    final alias = _aliasController.text.trim();
    final canonical = _canonicalController.text.trim();
    if (alias.isEmpty || canonical.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('请同时填写来源标签和统一标签')),
      );
      return;
    }
    final saved = await _store.setAlias(alias, canonical);
    if (!mounted) return;
    if (saved) {
      _aliasController.clear();
      _canonicalController.clear();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('标签映射已保存，后续搜索立即生效')),
      );
    }
  }

  Future<void> _download(TagDictionaryKind kind) async {
    try {
      await _store.downloadDictionary(kind);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('${TagDictionaryStore.descriptors[kind]!.displayName}已下载并启用')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('词典下载失败：$e')),
      );
    }
  }

  Future<void> _import(TagDictionaryKind kind) async {
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['sqlite', 'db'],
      );
      if (result == null || result.files.isEmpty) return;
      final path = result.files.single.path;
      if (path == null || path.isEmpty) {
        throw StateError('文件选择器没有提供可读取的文件路径');
      }
      await _store.importDatabase(kind, path);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('${TagDictionaryStore.descriptors[kind]!.displayName}导入成功')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('导入失败：$e')),
      );
    }
  }

  Future<void> _remove(TagDictionaryKind kind) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('删除本地词典？'),
        content: Text('将删除本机保存的${TagDictionaryStore.descriptors[kind]!.displayName}数据库，不会影响用户自定义映射。'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('取消')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('删除')),
        ],
      ),
    );
    if (confirmed != true) return;
    await _store.removeDatabase(kind);
  }

  String _sizeLabel(int bytes) {
    if (bytes <= 0) return '未安装';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(0)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  Widget _databaseTile(TagDictionaryKind kind) {
    final descriptor = TagDictionaryStore.descriptors[kind]!;
    final installed = _store.hasDictionary(kind);
    final downloading = _store.isDownloading(kind);
    final count = _store.rowCount(kind);
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(
              installed ? Icons.menu_book : Icons.menu_book_outlined,
              color: installed ? Colors.teal : null,
            ),
            title: Text(descriptor.displayName),
            subtitle: Text(installed
                ? '已安装 · ${count.toString()} 条 · ${_sizeLabel(_store.fileSize(kind))}'
                : '尚未安装 · 预计 ${_sizeLabel(descriptor.expectedBytes)}'),
            trailing: downloading
                ? const SizedBox(width: 28, height: 28, child: CircularProgressIndicator(strokeWidth: 2))
                : PopupMenuButton<String>(
                    tooltip: '词典操作',
                    onSelected: (value) {
                      if (value == 'download') _download(kind);
                      if (value == 'import') _import(kind);
                      if (value == 'remove') _remove(kind);
                    },
                    itemBuilder: (_) => [
                      PopupMenuItem(value: 'download', child: Text(installed ? '检查更新 / 重新下载' : '下载词典')),
                      const PopupMenuItem(value: 'import', child: Text('从本地文件导入')),
                      if (installed) const PopupMenuItem(value: 'remove', child: Text('删除本地词典')),
                    ],
                    child: const Padding(
                      padding: EdgeInsets.all(8),
                      child: Icon(Icons.more_vert),
                    ),
                  ),
          ),
          if (downloading) ...[
            LinearProgressIndicator(value: _store.progress(kind)),
            const SizedBox(height: 4),
            Text('正在下载 ${(100 * _store.progress(kind)).toStringAsFixed(0)}%',
                style: Theme.of(context).textTheme.bodySmall),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _store,
      builder: (context, _) {
        final aliases = _store.aliases.entries.toList()
          ..sort((a, b) => a.key.compareTo(b.key));
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            buildSettingsSectionHeader('本地标签词典'),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Text(
                '可下载 Pixiv 与 Danbooru 的大型离线中英日标签数据库，也可以导入数据库文件。词典按搜索结果中的标签按需查询，不会把几十万条数据全部载入内存。用户自定义映射始终拥有最高优先级。',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
              ),
            ),
            if (!_store.isDatabaseSupported)
              const Padding(
                padding: EdgeInsets.fromLTRB(16, 8, 16, 4),
                child: Text('大容量 SQLite 词典目前支持 Android、iOS 和 macOS；此平台仍可使用自定义映射。', style: TextStyle(color: Colors.orange)),
              )
            else ...[
              _databaseTile(TagDictionaryKind.pixiv),
              _databaseTile(TagDictionaryKind.danbooru),
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 16),
                child: Text(
                  '来源：ffdkj/Pixiv_Tag-Chinese-English-Translation-Table 与 ffdkj-Danbooru_Tag-Chinese-English-Translation-Table。首次下载需要网络，下载后可离线查询。',
                  style: TextStyle(fontSize: 11, color: Colors.grey),
                ),
              ),
            ],
            const Divider(),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Text('自定义映射', style: Theme.of(context).textTheme.titleSmall),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
              child: Column(
                children: [
                  TextField(
                    controller: _aliasController,
                    textInputAction: TextInputAction.next,
                    decoration: const InputDecoration(
                      labelText: '来源标签 / 别名',
                      hintText: '例如：white_hair、白髪',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _canonicalController,
                          textInputAction: TextInputAction.done,
                          onSubmitted: (_) => _add(),
                          decoration: const InputDecoration(
                            labelText: '统一标签',
                            hintText: '例如：白发',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      IconButton.filled(
                        onPressed: _add,
                        tooltip: '保存映射',
                        icon: const Icon(Icons.add),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            if (aliases.isEmpty)
              const Padding(
                padding: EdgeInsets.fromLTRB(16, 4, 16, 12),
                child: Text('尚未添加自定义标签映射', style: TextStyle(color: Colors.grey)),
              )
            else
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                child: Column(
                  children: aliases.map((entry) {
                    return ListTile(
                      dense: true,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                      title: Text(entry.key),
                      subtitle: Text('统一为：${entry.value}'),
                      trailing: IconButton(
                        tooltip: '删除映射',
                        icon: const Icon(Icons.close, size: 18),
                        onPressed: () => _store.removeAlias(entry.key),
                      ),
                    );
                  }).toList(),
                ),
              ),
            const Divider(),
          ],
        );
      },
    );
  }
}
