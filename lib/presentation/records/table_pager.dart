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
    // Compact: 32 px buttons with small chevrons.
    const button = Size.square(32);
    const compact = VisualDensity.compact;
    return Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.only(top: 8),
      decoration: const BoxDecoration(
        border: Border(top: BorderSide(color: Gray.g2)),
      ),
      child: Row(children: [
        Expanded(
          child: Text(
            rowCount == 0 ? 'No rows on this page' : 'Showing $first–$last',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 12, color: Tone.dimmed),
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
            fixedSize: button,
            minimumSize: button,
            padding: EdgeInsets.zero,
            visualDensity: compact,
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
          icon: const Icon(Icons.chevron_left_rounded, size: 18),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10),
          child: Text('Page ${page + 1}',
              style: const TextStyle(
                  fontSize: 13, fontWeight: FontWeight.w500, color: Gray.g8)),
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
            fixedSize: button,
            minimumSize: button,
            padding: EdgeInsets.zero,
            visualDensity: compact,
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
          icon: const Icon(Icons.chevron_right_rounded, size: 18),
        ),
      ]),
    );
  }
}
