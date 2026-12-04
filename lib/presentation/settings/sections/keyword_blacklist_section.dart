import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/utils/keyword_blacklist.dart';
import '../bloc/settings_cubit.dart';
import '../bloc/settings_state.dart';
import 'section_widgets.dart';

/// Small, additive settings section; the rest of the settings UI is unchanged.
class KeywordBlacklistSection extends StatefulWidget {
  const KeywordBlacklistSection({super.key, required this.state});

  final SettingsState state;

  @override
  State<KeywordBlacklistSection> createState() =>
      _KeywordBlacklistSectionState();
}

class _KeywordBlacklistSectionState extends State<KeywordBlacklistSection> {
  final TextEditingController _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _addTerms() {
    final input = _controller.text.trim();
    if (input.isEmpty) return;
    final current = widget.state.settings.keywordBlacklist;
    final updated = KeywordBlacklist.normalize([...current, input]);
    context.read<SettingsCubit>().setKeywordBlacklist(updated);
    _controller.clear();
  }

  void _removeTerm(String term) {
    final updated = widget.state.settings.keywordBlacklist
        .where((item) => item.toLowerCase() != term.toLowerCase())
        .toList();
    context.read<SettingsCubit>().setKeywordBlacklist(updated);
  }

  @override
  Widget build(BuildContext context) {
    final terms = widget.state.settings.keywordBlacklist;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        buildSettingsSectionHeader('关键词黑名单'),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Text(
            '命中作品标题、别名、作者、最新章节或简介时，将从搜索和发现列表中隐藏。多个关键词可用逗号或换行分隔；不会删除收藏或本地文件。',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _controller,
                  minLines: 1,
                  maxLines: 3,
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) => _addTerms(),
                  decoration: const InputDecoration(
                    labelText: '输入要屏蔽的关键词',
                    hintText: '例如：关键词A，关键词B',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              IconButton.filled(
                onPressed: _addTerms,
                tooltip: '添加关键词',
                icon: const Icon(Icons.add),
              ),
            ],
          ),
        ),
        if (terms.isEmpty)
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 4, 16, 12),
            child: Text('暂未添加屏蔽关键词', style: TextStyle(color: Colors.grey)),
          )
        else
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
            child: Wrap(
              spacing: 8,
              runSpacing: 4,
              children: terms
                  .map(
                    (term) => InputChip(
                      label: Text(term),
                      onDeleted: () => _removeTerm(term),
                    ),
                  )
                  .toList(),
            ),
          ),
        const Divider(),
      ],
    );
  }
}
