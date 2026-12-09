import 'package:flutter/material.dart';

import '../../core/theme/app_tokens.dart';
import 'record_list_logic.dart' show pageSize;

/// "Showing 25–48 … ‹ Page 2 ›" under a list; serves both the full list
/// and search results.
class TablePager extends StatelessWidget {
  const TablePager({
    super.key,
    required this.page,
    required this.rowCount,
    required this.hasNext,
    required this.loading,
    required this.onPrevious,
    required this.onNext,
  });

  /// 0-based.
  final int page;
  final int rowCount;
  final bool hasNext;
  final bool loading;
  final VoidCallback onPrevious;
  final VoidCallback onNext;

  @override
  Widget build(BuildContext context) {
    final first = page * pageSize + 1;
    final last = page * pageSize + rowCount;
    final square =
        RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.md));
    return Container(
      margin: const EdgeInsets.only(top: 16),
      padding: const EdgeInsets.only(top: 12),
      decoration: const BoxDecoration(
        border: Border(top: BorderSide(color: Gray.g2)),
      ),
      child: Row(children: [
        Expanded(
          child: Text(
            rowCount == 0 ? 'No rows on this page' : 'Showing $first–$last',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 13, color: Tone.dimmed),
          ),
        ),
        IconButton.outlined(
          key: const ValueKey('pager-previous'),
          tooltip: 'Previous page',
          onPressed: page == 0 || loading ? null : onPrevious,
          style: IconButton.styleFrom(
            shape: square,
            side: const BorderSide(color: Gray.g3),
            foregroundColor: Gray.g8,
          ),
          icon: const Icon(Icons.chevron_left_rounded),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Text('Page ${page + 1}',
              style:
                  const TextStyle(fontWeight: FontWeight.w500, color: Gray.g8)),
        ),
        IconButton.filled(
          key: const ValueKey('pager-next'),
          tooltip: 'Next page',
          onPressed: !hasNext || loading ? null : onNext,
          style: IconButton.styleFrom(
            shape: square,
            backgroundColor: Brand.c600,
            foregroundColor: Colors.white,
            disabledBackgroundColor: Gray.g2,
            disabledForegroundColor: Gray.g5,
          ),
          icon: const Icon(Icons.chevron_right_rounded),
        ),
      ]),
    );
  }
}
