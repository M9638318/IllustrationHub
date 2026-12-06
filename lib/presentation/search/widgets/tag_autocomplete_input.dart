import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get_it/get_it.dart';
import 'package:comic_reader/data/local/tag_dictionary_store.dart';

/// Compact multilingual tag autocomplete backed by the on-device SQLite
/// dictionaries. Suggestions are fetched only for the token being edited.
class TagAutocompleteInput extends StatefulWidget {
  final TextEditingController controller;
  final String label;
  final String hint;
  final String category;

  const TagAutocompleteInput({
    super.key,
    required this.controller,
    required this.label,
    required this.hint,
    this.category = 'all',
  });

  @override
  State<TagAutocompleteInput> createState() => _TagAutocompleteInputState();
}

class _TagAutocompleteInputState extends State<TagAutocompleteInput> {
  Timer? _debounce;
  List<TagSuggestion> _suggestions = const [];
  bool _loading = false;
  bool _searched = false;
  int _request = 0;

  String _currentToken(String value) {
    final parts = value.split(RegExp(r'[,，、;；\n]'));
    return parts.isEmpty ? '' : parts.last.trim();
  }

  void _onChanged(String value) {
    final token = _currentToken(value);
    final request = ++_request;
    _debounce?.cancel();
    if (token.length < 1) {
      setState(() {
        _suggestions = const [];
        _loading = false;
        _searched = false;
      });
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 220), () async {
      if (mounted) setState(() => _loading = true);
      try {
        final result = await GetIt.instance<TagDictionaryStore>().suggestTags(
          token,
          category: widget.category,
          limit: 12,
        );
        if (!mounted || request != _request) return;
        setState(() {
          _suggestions = result;
          _loading = false;
          _searched = true;
        });
      } catch (_) {
        if (!mounted || request != _request) return;
        setState(() {
          _suggestions = const [];
          _loading = false;
          _searched = true;
        });
      }
    });
  }

  void _select(TagSuggestion suggestion) {
    final current = widget.controller.text;
    final delimiter = RegExp(r'[,，、;；\n]');
    final last = current.lastIndexOf(delimiter);
    final prefix = last < 0 ? '' : current.substring(0, last + 1);
    final separator = prefix.isEmpty || RegExp(r'[,，、;；\n]\s*$').hasMatch(prefix)
        ? ''
        : ', ';
    widget.controller.value = TextEditingValue(
      text: '$prefix$separator${suggestion.canonical}, ',
      selection: TextSelection.collapsed(
        offset: ('$prefix$separator${suggestion.canonical}, ').length,
      ),
    );
    setState(() => _suggestions = const []);
    _onChanged('');
  }

  @override
  void didUpdateWidget(covariant TagAutocompleteInput oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.category != widget.category) {
      _onChanged(widget.controller.text);
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          controller: widget.controller,
          onChanged: _onChanged,
          textInputAction: TextInputAction.next,
          decoration: InputDecoration(
            labelText: widget.label,
            hintText: widget.hint,
            helperText: '支持中文 / 日文 / 英文；输入后可从本地词典选择',
            border: const OutlineInputBorder(),
          ),
        ),
        if (_loading)
          const LinearProgressIndicator(minHeight: 2)
        else if (_searched && _suggestions.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 5, left: 4),
            child: Text(
              '本地词典没有匹配项；请确认已在设置中安装 Pixiv / Danbooru 标签词典。',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
            ),
          )
        else if (_suggestions.isNotEmpty)
          Container(
            margin: const EdgeInsets.only(top: 4),
            constraints: const BoxConstraints(maxHeight: 220),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surfaceContainer,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: Theme.of(context).dividerColor),
            ),
            child: ListView.separated(
              shrinkWrap: true,
              padding: EdgeInsets.zero,
              itemCount: _suggestions.length,
              separatorBuilder: (_, __) => const Divider(height: 1),
              itemBuilder: (context, index) {
                final item = _suggestions[index];
                return ListTile(
                  dense: true,
                  title: Text(item.canonical),
                  subtitle: Text([
                    item.nativeTag,
                    if (item.english != null && item.english!.isNotEmpty)
                      item.english!,
                  ].join(' · ')),
                  trailing: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(item.categoryLabel,
                          style: Theme.of(context).textTheme.labelSmall),
                      if (item.count != null)
                        Text('${item.count}',
                            style: Theme.of(context).textTheme.labelSmall),
                    ],
                  ),
                  onTap: () => _select(item),
                );
              },
            ),
          ),
      ],
    );
  }
}
