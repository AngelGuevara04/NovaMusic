import 'dart:async';
import 'package:flutter/material.dart';

class SearchAutocompleteField extends StatefulWidget {
  final TextEditingController controller;
  final String hintText;
  final Future<List<String>> Function(String query) fetchSuggestions;
  final void Function(String query) onSubmit;
  final Color fillColor;

  const SearchAutocompleteField({
    Key? key,
    required this.controller,
    required this.hintText,
    required this.fetchSuggestions,
    required this.onSubmit,
    this.fillColor = const Color(0xFF2C2C2C),
  }) : super(key: key);

  @override
  State<SearchAutocompleteField> createState() => _SearchAutocompleteFieldState();
}

class _SearchAutocompleteFieldState extends State<SearchAutocompleteField> {
  Timer? _debounce;
  List<String> _suggestions = [];
  bool _showSuggestions = false;
  int _requestSeq = 0;

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }

  void _onChanged(String value) {
    setState(() {});
    _debounce?.cancel();
    final trimmed = value.trim();
    if (trimmed.length < 2 || trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
      setState(() {
        _suggestions = [];
        _showSuggestions = false;
      });
      return;
    }

    final seq = ++_requestSeq;
    _debounce = Timer(const Duration(milliseconds: 220), () async {
      final results = await widget.fetchSuggestions(trimmed);
      if (!mounted || seq != _requestSeq) return;
      setState(() {
        _suggestions = results;
        _showSuggestions = results.isNotEmpty;
      });
    });
  }

  void _submit(String text) {
    _debounce?.cancel();
    setState(() => _showSuggestions = false);
    widget.onSubmit(text);
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        TextField(
          controller: widget.controller,
          style: const TextStyle(color: Colors.white),
          onChanged: _onChanged,
          onSubmitted: _submit,
          decoration: InputDecoration(
            hintText: widget.hintText,
            hintStyle: const TextStyle(color: Colors.white70, fontSize: 13),
            filled: true,
            fillColor: widget.fillColor,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide.none,
            ),
            contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            suffixIcon: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (widget.controller.text.isNotEmpty)
                  IconButton(
                    icon: const Icon(Icons.close, color: Colors.white54, size: 18),
                    onPressed: () {
                      widget.controller.clear();
                      setState(() {
                        _suggestions = [];
                        _showSuggestions = false;
                      });
                    },
                  ),
                IconButton(
                  icon: const Icon(Icons.search, color: Colors.white70),
                  onPressed: () => _submit(widget.controller.text),
                ),
              ],
            ),
          ),
        ),
        if (_showSuggestions && _suggestions.isNotEmpty)
          Container(
            margin: const EdgeInsets.only(top: 4),
            decoration: BoxDecoration(
              color: const Color(0xFF1F1F1F),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: Colors.white12),
            ),
            child: ListView.separated(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: _suggestions.length,
              separatorBuilder: (_, __) => const Divider(height: 1, color: Colors.white10),
              itemBuilder: (context, index) {
                final suggestion = _suggestions[index];
                return InkWell(
                  onTap: () {
                    widget.controller.text = suggestion;
                    widget.controller.selection = TextSelection.fromPosition(
                      TextPosition(offset: suggestion.length),
                    );
                    _submit(suggestion);
                  },
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                    child: Row(
                      children: [
                        const Icon(Icons.search, color: Colors.white38, size: 16),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            suggestion,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: Colors.white, fontSize: 13),
                          ),
                        ),
                        GestureDetector(
                          onTap: () {
                            widget.controller.text = suggestion;
                            widget.controller.selection = TextSelection.fromPosition(
                              TextPosition(offset: suggestion.length),
                            );
                            _onChanged(suggestion);
                          },
                          child: const Icon(Icons.north_west, color: Colors.white54, size: 16),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
      ],
    );
  }
}
