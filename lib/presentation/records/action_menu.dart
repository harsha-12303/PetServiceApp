import 'package:flutter/material.dart';

import '../../core/theme/app_tokens.dart';

/// One entry of an [ActionMenu].
class ActionMenuEntry {
  const ActionMenuEntry({
    required this.label,
    required this.icon,
    required this.onTap,
    this.color,
    this.enabled = true,
    this.hint,
    this.count = 0,
  });

  final String label;
  final IconData icon;
  final VoidCallback onTap;

  /// The icon tile's colour; brand blue when null.
  final Color? color;
  final bool enabled;

  /// Shown under the label while disabled, e.g. "Select rows first".
  final String? hint;

  /// Shown as a pill on the right when above zero (e.g. checked rows).
  final int count;
}

/// The app bar's "⋮": a soft rounded button that opens a card of actions,
/// growing out of the button with the items sliding in one by one.
class ActionMenu extends StatefulWidget {
  const ActionMenu(
      {super.key, required this.entries, this.tooltip = 'More actions'});

  final List<ActionMenuEntry> entries;
  final String tooltip;

  @override
  State<ActionMenu> createState() => _ActionMenuState();
}

class _ActionMenuState extends State<ActionMenu>
    with SingleTickerProviderStateMixin {
  final _portal = OverlayPortalController();
  final _link = LayerLink();
  late final _animation = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 260),
    reverseDuration: const Duration(milliseconds: 160),
  );

  bool get _open => _portal.isShowing;

  void _show() {
    setState(_portal.show);
    _animation.forward(from: 0);
  }

  Future<void> _close() async {
    if (!_open) return;
    await _animation.reverse();
    if (mounted) setState(_portal.hide);
  }

  Future<void> _run(ActionMenuEntry entry) async {
    await _close();
    entry.onTap();
  }

  @override
  void dispose() {
    _animation.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final count = widget.entries
        .where((e) => e.enabled)
        .fold<int>(0, (most, e) => e.count > most ? e.count : most);
    return OverlayPortal(
      controller: _portal,
      overlayChildBuilder: (_) => _menu(),
      child: CompositedTransformTarget(
        link: _link,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6),
          child: Tooltip(
            message: widget.tooltip,
            child: _Trigger(
              open: _open,
              count: count,
              onTap: _open ? _close : _show,
            ),
          ),
        ),
      ),
    );
  }

  Widget _menu() {
    final grow = CurvedAnimation(
      parent: _animation,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInCubic,
    );
    final entries = widget.entries;
    return Stack(children: [
      // Taps outside close the menu.
      Positioned.fill(
        child: GestureDetector(
          behavior: HitTestBehavior.translucent,
          onTap: _close,
        ),
      ),
      CompositedTransformFollower(
        link: _link,
        targetAnchor: Alignment.bottomRight,
        followerAnchor: Alignment.topRight,
        offset: const Offset(-6, 8),
        child: Align(
          alignment: Alignment.topRight,
          child: FadeTransition(
            opacity: grow,
            child: ScaleTransition(
              alignment: Alignment.topRight,
              scale: Tween(begin: 0.86, end: 1.0).animate(grow),
              child: Container(
                width: 260,
                decoration: BoxDecoration(
                  color: Tone.surface,
                  borderRadius: BorderRadius.circular(Radii.lg),
                  border: Border.all(color: Gray.g2),
                  boxShadow: Shadows.cardRaised,
                ),
                child: Material(
                  type: MaterialType.transparency,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      maxHeight: MediaQuery.sizeOf(context).height * 0.6,
                    ),
                    child: ListView(
                      shrinkWrap: true,
                      padding: const EdgeInsets.all(6),
                      children: [
                        const Padding(
                          padding: EdgeInsets.fromLTRB(10, 6, 10, 6),
                          child: Text(
                            'ACTIONS',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 0.8,
                              color: Gray.g6,
                            ),
                          ),
                        ),
                        for (final (i, entry) in entries.indexed)
                          _Stagger(
                            animation: _animation,
                            index: i,
                            count: entries.length,
                            child:
                                _Item(entry: entry, onTap: () => _run(entry)),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ]);
  }
}

/// The "⋮" button: a translucent rounded square on the app bar that
/// brightens and turns while the menu is open.
class _Trigger extends StatelessWidget {
  const _Trigger(
      {required this.open, required this.count, required this.onTap});

  final bool open;
  final int count;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Badge.count(
        count: count,
        isLabelVisible: count > 0,
        backgroundColor: Colors.white,
        textColor: Brand.c700,
        offset: const Offset(2, -4),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: open ? 0.26 : 0.12),
            borderRadius: BorderRadius.circular(Radii.md + 2),
            border: Border.all(
              color: Colors.white.withValues(alpha: open ? 0.45 : 0.18),
            ),
          ),
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              key: const ValueKey('header-more'),
              borderRadius: BorderRadius.circular(Radii.md + 2),
              onTap: onTap,
              child: AnimatedRotation(
                turns: open ? 0.25 : 0,
                duration: const Duration(milliseconds: 260),
                curve: Curves.easeOutCubic,
                child: const Icon(Icons.more_vert_rounded,
                    color: Colors.white, size: 22),
              ),
            ),
          ),
        ),
      );
}

/// Fades and slides an item in, a little after the one above it.
class _Stagger extends StatelessWidget {
  const _Stagger({
    required this.animation,
    required this.index,
    required this.count,
    required this.child,
  });

  final Animation<double> animation;
  final int index;
  final int count;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final start = (0.15 + index * 0.08).clamp(0.0, 0.6);
    final curved = CurvedAnimation(
      parent: animation,
      curve: Interval(start, (start + 0.45).clamp(0.0, 1.0),
          curve: Curves.easeOutCubic),
    );
    return FadeTransition(
      opacity: curved,
      child: SlideTransition(
        position: Tween(begin: const Offset(0.06, 0), end: Offset.zero)
            .animate(curved),
        child: child,
      ),
    );
  }
}

class _Item extends StatelessWidget {
  const _Item({required this.entry, required this.onTap});

  final ActionMenuEntry entry;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = entry.color ?? Brand.c600;
    final hint = entry.enabled ? null : entry.hint;
    return AnimatedOpacity(
      duration: const Duration(milliseconds: 200),
      opacity: entry.enabled ? 1 : 0.45,
      child: InkWell(
        borderRadius: BorderRadius.circular(Radii.md + 2),
        hoverColor: Brand.c50,
        splashColor: color.withValues(alpha: 0.10),
        highlightColor: color.withValues(alpha: 0.06),
        onTap: entry.enabled ? onTap : null,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
          child: Row(children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(Radii.md + 2),
              ),
              child: Icon(entry.icon, size: 18, color: color),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    entry.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: Gray.g9,
                    ),
                  ),
                  if (hint != null)
                    Text(
                      hint,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 12, color: Gray.g6),
                    ),
                ],
              ),
            ),
            if (entry.count > 0 && entry.enabled)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(Radii.xl),
                ),
                child: Text(
                  '${entry.count}',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: color,
                  ),
                ),
              ),
          ]),
        ),
      ),
    );
  }
}
