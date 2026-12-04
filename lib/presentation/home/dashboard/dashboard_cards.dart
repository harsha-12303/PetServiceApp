import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../core/constants/app_colors.dart';
import 'dashboard_blueprint.dart';

String dashboardFormat(Object? value, String? format,
    {String? currency, bool compact = false}) {
  if (format == 'relativeTime') {
    final date = DateTime.tryParse('$value');
    return date == null ? '—' : dashboardRelativeTime(date);
  }
  if (format == 'currency' || format == 'number' || compact) {
    final number = dashNumber(value);
    if (number == null) return '—';
    final code = currency ?? 'INR';
    final symbol = code == 'INR' ? '₹' : null;
    if (format == 'currency') {
      return (compact
              ? NumberFormat.compactCurrency(
                  locale: 'en_IN', name: code, symbol: symbol)
              : NumberFormat.currency(
                  locale: 'en_IN',
                  name: code,
                  symbol: symbol,
                  decimalDigits: 0))
          .format(number);
    }
    return (compact
            ? NumberFormat.compact(locale: 'en_IN')
            : NumberFormat.decimalPattern('en_IN'))
        .format(number);
  }
  return dashboardText(value) ?? '—';
}

DateTime _ist(DateTime value) => value.toUtc().add(istOffset);

String dashboardRelativeTime(DateTime value) {
  final elapsed = DateTime.now().difference(value);
  if (elapsed.inSeconds < 45) return 'just now';
  String ago(int amount, String unit) =>
      '$amount $unit${amount == 1 ? '' : 's'} ago';
  if (elapsed.inMinutes < 60) {
    return ago(math.max(1, elapsed.inMinutes), 'minute');
  }
  if (elapsed.inHours < 24) return ago(elapsed.inHours, 'hour');
  if (elapsed.inDays <= 7) return ago(elapsed.inDays, 'day');
  return DateFormat('d MMM', 'en_IN').format(_ist(value));
}

String dashboardChartLabel(DashboardWidget widget, Object? value) {
  final raw = dashboardText(value) ?? '—';
  final label = dashboardText(dashboardMap(widget.json['labels'])[raw]);
  if (label != null) return label;
  if (widget.text('labelFormat') == 'hour') {
    final hour = int.tryParse(raw);
    if (hour != null && hour >= 0 && hour < 24) {
      return DateFormat('h a', 'en_IN').format(DateTime.utc(2000, 1, 1, hour));
    }
    final date = DateTime.tryParse(raw);
    if (date != null) return DateFormat('h a', 'en_IN').format(_ist(date));
  }
  if (widget.text('labelFormat') == 'dayMonth') {
    final date = DateTime.tryParse(raw);
    if (date != null) return DateFormat('d MMM', 'en_IN').format(_ist(date));
  }
  return raw;
}

IconData dashboardIcon(String? name) => switch (name?.toLowerCase()) {
      'fa-indian-rupee-sign' || 'fa-rupee-sign' => Icons.currency_rupee,
      'fa-receipt' => Icons.receipt_long,
      'fa-scale-balanced' => Icons.balance,
      'fa-qrcode' => Icons.qr_code,
      'fa-box-open' => Icons.inventory_2,
      'fa-truck' => Icons.local_shipping,
      'fa-arrow-trend-down' => Icons.trending_down,
      'fa-circle-exclamation' => Icons.error_outline,
      'fa-hourglass-half' => Icons.hourglass_bottom,
      'fa-ban' => Icons.block,
      'fa-store' => Icons.store,
      'fa-paw' => Icons.pets,
      'fa-users' => Icons.people,
      'fa-user-plus' => Icons.person_add,
      'fa-cash-register' => Icons.point_of_sale,
      'fa-cart-shopping' || 'fa-shopping-cart' => Icons.shopping_cart,
      'fa-right-left' => Icons.swap_horiz,
      'fa-add' || 'fa-plus' => Icons.add,
      'fa-eye' => Icons.visibility,
      'fa-print' => Icons.print,
      _ => Icons.bar_chart,
    };

/// Dashboard look: light grey page, white panels with hairline borders,
/// and stat tiles that each carry one soft accent colour.
abstract final class DashboardTones {
  static const blue = AppColors.primary;
  static const violet = Color(0xFF7C3AED);
  static const sky = Color(0xFF0284C7);
  static const emerald = Color(0xFF059669);
  static const amber = Color(0xFFD97706);
  static const rose = Color(0xFFE11D48);

  static const page = Color(0xFFF5F6F8);
  static const line = Color(0xFFE5E7EB);
  static const divider = Color(0xFFEFF1F4);
  static const heading = Color(0xFF111827);
  static const muted = Color(0xFF6B7280);

  /// Stat tile / chart series accents, in display order.
  static const palette = [blue, violet, sky, emerald, amber, rose];
}

/// Accent for the [index]th tile of a group, so neighbouring tiles differ.
Color dashboardAccent(int index) =>
    DashboardTones.palette[index % DashboardTones.palette.length];

class DashboardIconBadge extends StatelessWidget {
  const DashboardIconBadge(
      {super.key, required this.icon, required this.color, this.size = 44});
  final IconData icon;
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(size >= 40 ? 8 : 6),
          color: color.withValues(alpha: .10),
        ),
        child: Icon(icon, size: size * .48, color: color),
      );
}

/// Centered grey message for empty tables and charts.
class DashboardEmpty extends StatelessWidget {
  const DashboardEmpty(this.message, {super.key});
  final String message;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 8),
        child: Text(message,
            textAlign: TextAlign.center,
            style: Theme.of(context)
                .textTheme
                .bodyMedium
                ?.copyWith(color: DashboardTones.muted)),
      );
}

Widget _infoTip(String message) => Tooltip(
    message: message,
    triggerMode: TooltipTriggerMode.tap,
    child: Padding(
        padding: const EdgeInsets.all(4),
        child: Icon(Icons.info_outline,
            size: 16, color: DashboardTones.muted.withValues(alpha: .6))));

IconData _widgetIcon(DashboardWidget spec) => switch (spec.type) {
      'datatable' => Icons.receipt_long_outlined,
      'chart' => Icons.insights_outlined,
      'quickactions' => Icons.bolt_outlined,
      _ => dashboardIcon(spec.text('iconName')),
    };

/// White panel with an icon + title header and an optional "View all" link.
class DashboardPanel extends StatelessWidget {
  const DashboardPanel(
      {super.key,
      required this.child,
      this.title,
      this.icon = Icons.grid_view_rounded,
      this.tip,
      this.onOpen});

  static const contentPadding = EdgeInsets.all(18);

  final Widget child;
  final String? title;
  final IconData icon;
  final String? tip;
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context) => DecoratedBox(
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: DashboardTones.line),
          boxShadow: const [
            BoxShadow(
                color: Color(0x0D000000), blurRadius: 3, offset: Offset(0, 1)),
          ],
        ),
        child: Padding(
          padding: contentPadding,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (title case final title?) ...[
                Row(children: [
                  DashboardIconBadge(
                      icon: icon, color: AppColors.primary, size: 30),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            fontSize: 16.5,
                            fontWeight: FontWeight.w600,
                            color: DashboardTones.heading)),
                  ),
                  if (tip case final message?) _infoTip(message),
                  if (onOpen != null)
                    TextButton(
                      onPressed: onOpen,
                      style: TextButton.styleFrom(
                        foregroundColor: AppColors.primary,
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                        textStyle: const TextStyle(
                            fontSize: 13.5, fontWeight: FontWeight.w500),
                      ),
                      child:
                          const Row(mainAxisSize: MainAxisSize.min, children: [
                        Text('View all'),
                        SizedBox(width: 4),
                        Icon(Icons.arrow_forward, size: 15),
                      ]),
                    ),
                ]),
                const SizedBox(height: 16),
              ],
              child,
            ],
          ),
        ),
      );
}

/// A KPI renders as a stat tile (icon box, uppercase label, coloured value);
/// every other widget renders inside a [DashboardPanel].
class DashboardCard extends StatelessWidget {
  const DashboardCard(
      {super.key,
      required this.spec,
      required this.child,
      this.tip,
      this.onOpen,
      this.tint,
      this.accent,
      this.badge});

  final DashboardWidget spec;
  final Widget child;
  final String? tip;
  final VoidCallback? onOpen;

  /// Alert colour, when the blueprint's alertWhen matches.
  final Color? tint;

  /// The tile's own accent colour.
  final Color? accent;

  /// Shown under a KPI value (e.g. "Needs attention").
  final Widget? badge;

  @override
  Widget build(BuildContext context) {
    if (spec.type != 'kpi') {
      return DashboardPanel(
          title: spec.title,
          icon: _widgetIcon(spec),
          tip: tip,
          onOpen: onOpen,
          child: child);
    }
    final color = tint ?? accent ?? AppColors.primary;
    final badgeIcon = DashboardIconBadge(
        icon: dashboardIcon(spec.text('iconName')), color: color);
    final info = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(spec.title.toUpperCase(),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w500,
                letterSpacing: .3,
                color: DashboardTones.muted)),
        const SizedBox(height: 2),
        child,
        if (badge case final badge?)
          Padding(padding: const EdgeInsets.only(top: 4), child: badge),
      ],
    );
    final infoTip = tip == null ? null : _infoTip(tip!);
    return Material(
      color: AppColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(8),
        side: BorderSide(
            color: tint?.withValues(alpha: .5) ?? DashboardTones.line),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onOpen,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 8, 16),
          // Narrow tiles (two per row on phones) stack the icon above the
          // text; wider tiles put it beside, as in the reference layout.
          child: LayoutBuilder(
            builder: (context, constraints) => constraints.maxWidth < 200
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                        Row(children: [
                          badgeIcon,
                          const Spacer(),
                          if (infoTip != null) infoTip,
                        ]),
                        const SizedBox(height: 10),
                        info,
                      ])
                : Row(children: [
                    badgeIcon,
                    const SizedBox(width: 14),
                    Expanded(child: info),
                    if (infoTip != null) infoTip,
                  ]),
          ),
        ),
      ),
    );
  }
}

class DashboardKpi extends StatelessWidget {
  const DashboardKpi(
      {super.key,
      required this.spec,
      this.value,
      this.tip,
      this.error,
      this.onOpen,
      this.accent});

  final DashboardWidget spec;
  final Object? value;
  final String? tip;
  final String? error;
  final VoidCallback? onOpen;
  final Color? accent;

  @override
  Widget build(BuildContext context) {
    final tone = spec.alert?.matches(dashNumber(value)) == true
        ? spec.alert?.tone
        : null;
    final (color, icon, label) = switch (tone) {
      'info' => (AppColors.primary, Icons.info_outline, 'To do'),
      'warning' => (
          Colors.deepOrange.shade700,
          Icons.warning_amber_rounded,
          'Needs attention'
        ),
      'critical' => (Colors.red.shade700, Icons.error_outline, 'Act now'),
      _ => (null, null, null),
    };
    final format = spec.text('format') ?? 'number';
    final date = format == 'relativeTime' ? DateTime.tryParse('$value') : null;
    final fullDate = date == null
        ? null
        : '${DateFormat('d MMM yyyy, h:mm a', 'en_IN').format(_ist(date))} IST';
    final amount = Text(
        dashboardFormat(value, format, currency: spec.text('currency')),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
            fontSize: 24,
            height: 1.25,
            fontWeight: FontWeight.w700,
            color: color ?? accent ?? AppColors.primary));
    return DashboardCard(
      spec: spec,
      tip: tip,
      tint: color,
      accent: accent,
      onOpen: onOpen,
      badge: label == null
          ? null
          : Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(icon, size: 14, color: color),
              const SizedBox(width: 4),
              Flexible(
                child: Text(label,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        color: color,
                        fontSize: 12,
                        fontWeight: FontWeight.w600)),
              ),
            ]),
      child: switch (error ?? fullDate) {
        final message? => Tooltip(message: message, child: amount),
        null => amount,
      },
    );
  }
}

typedef DashboardPoint = ({String label, double value});

class DashboardChart extends StatelessWidget {
  const DashboardChart({super.key, required this.spec, required this.points});
  final DashboardWidget spec;
  final List<DashboardPoint> points;

  static const _palette = DashboardTones.palette;

  String _format(num value, {bool compact = false}) =>
      dashboardFormat(value, spec.text('format') ?? 'number',
          currency: spec.text('currency'), compact: compact);

  @override
  Widget build(BuildContext context) {
    if (points.isEmpty || points.every((point) => point.value == 0)) {
      return DashboardEmpty(spec.text('emptyMessage') ?? 'Nothing to show yet');
    }
    return switch (spec.text('chartType')) {
      'horizontalBar' => _horizontal(),
      'donut' => _donut(),
      'line' => _axisChart(true),
      'bar' => _axisChart(false),
      _ => DashboardEmpty(spec.text('emptyMessage') ?? 'Nothing to show yet'),
    };
  }

  Widget _horizontal() {
    final max = points.map((point) => point.value.abs()).reduce(math.max);
    return Column(children: [
      for (final (index, point) in points.indexed)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Tooltip(
            message: '${point.label}: ${_format(point.value)}',
            child: Column(children: [
              Row(children: [
                Expanded(
                    child: Text(point.label,
                        maxLines: 1, overflow: TextOverflow.ellipsis)),
                const SizedBox(width: 8),
                Text(_format(point.value),
                    style: const TextStyle(
                        fontWeight: FontWeight.w700, color: AppColors.text))
              ]),
              const SizedBox(height: 6),
              LinearProgressIndicator(
                  value: point.value.abs() / max,
                  minHeight: 6,
                  color: _palette[index % _palette.length],
                  backgroundColor: AppColors.primaryTint,
                  borderRadius: BorderRadius.circular(8)),
            ]),
          ),
        ),
    ]);
  }

  Widget _donut() {
    final values = points.where((point) => point.value > 0).toList();
    final sum = values.fold<double>(0, (total, point) => total + point.value);
    if (sum == 0) {
      return DashboardEmpty(spec.text('emptyMessage') ?? 'Nothing to show yet');
    }
    return Column(children: [
      SizedBox(
          height: 170,
          child: PieChart(PieChartData(
            centerSpaceRadius: 40,
            sections: [
              for (final (index, point) in values.indexed)
                PieChartSectionData(
                    value: point.value,
                    color: _palette[index % _palette.length],
                    radius: 31,
                    showTitle: false),
            ],
          ))),
      for (final (index, point) in values.indexed)
        Tooltip(
          message: _format(point.value),
          child: Padding(
            padding: const EdgeInsets.only(top: 5),
            child: Row(children: [
              Icon(Icons.circle,
                  size: 10, color: _palette[index % _palette.length]),
              const SizedBox(width: 8),
              Expanded(child: Text(point.label)),
              Text(
                  '${_format(point.value)} · ${(point.value / sum * 100).toStringAsFixed(1)}%'),
            ]),
          ),
        ),
    ]);
  }

  Widget _axisChart(bool line) {
    const axisStyle = TextStyle(fontSize: 10, color: AppColors.textMuted);
    const tipStyle = TextStyle(color: Colors.white);
    final ticks = math.max(1, (points.length / 6).ceil());
    Widget? axisName(String key) {
      final label = spec.text(key);
      return label == null ? null : Text(label, style: axisStyle);
    }

    final titles = FlTitlesData(
      topTitles: const AxisTitles(),
      rightTitles: const AxisTitles(),
      leftTitles: AxisTitles(
        axisNameWidget: axisName('yAxisLabel'),
        sideTitles: SideTitles(
            showTitles: true,
            reservedSize: 48,
            getTitlesWidget: (value, meta) =>
                Text(_format(value, compact: true), style: axisStyle)),
      ),
      bottomTitles: AxisTitles(
        axisNameWidget: axisName('xAxisLabel'),
        sideTitles: SideTitles(
            showTitles: true,
            reservedSize: 24,
            interval: 1,
            getTitlesWidget: (value, meta) {
              final index = value.round();
              if (index < 0 || index >= points.length || index % ticks != 0) {
                return const SizedBox.shrink();
              }
              return SizedBox(
                  width: 44,
                  child: Text(points[index].label,
                      style: axisStyle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center));
            }),
      ),
    );
    final minY =
        points.fold<double>(0, (min, point) => math.min(min, point.value));
    final maxY =
        points.fold<double>(0, (max, point) => math.max(max, point.value));
    final border = FlBorderData(show: false);
    final grid = FlGridData(
      drawVerticalLine: false,
      getDrawingHorizontalLine: (_) =>
          FlLine(color: DashboardTones.line, strokeWidth: 1),
    );
    return SizedBox(
      height: 230,
      child: line
          ? LineChart(LineChartData(
              minY: minY,
              maxY: maxY,
              minX: 0,
              maxX: math.max(1, points.length - 1).toDouble(),
              titlesData: titles,
              borderData: border,
              gridData: grid,
              lineBarsData: [
                LineChartBarData(
                  color: AppColors.primary,
                  isCurved: true,
                  preventCurveOverShooting: true,
                  barWidth: 2.5,
                  isStrokeCapRound: true,
                  dotData: FlDotData(show: points.length <= 12),
                  belowBarData: BarAreaData(
                    show: true,
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        AppColors.primary.withValues(alpha: .10),
                        AppColors.primary.withValues(alpha: 0),
                      ],
                    ),
                  ),
                  spots: [
                    for (final (index, point) in points.indexed)
                      FlSpot(index.toDouble(), point.value),
                  ],
                )
              ],
              lineTouchData: LineTouchData(
                  touchTooltipData: LineTouchTooltipData(
                fitInsideHorizontally: true,
                getTooltipItems: (spots) => [
                  for (final spot in spots)
                    LineTooltipItem(
                        '${points[spot.spotIndex].label}\n${_format(spot.y)}',
                        tipStyle),
                ],
              )),
            ))
          : BarChart(BarChartData(
              minY: minY,
              maxY: maxY,
              titlesData: titles,
              borderData: border,
              gridData: grid,
              barGroups: [
                for (final (index, point) in points.indexed)
                  BarChartGroupData(x: index, barRods: [
                    BarChartRodData(
                      toY: point.value,
                      width: points.length > 16 ? 8 : 16,
                      color: AppColors.primary,
                      borderRadius:
                          const BorderRadius.vertical(top: Radius.circular(4)),
                    )
                  ]),
              ],
              barTouchData: BarTouchData(
                  touchTooltipData: BarTouchTooltipData(
                fitInsideHorizontally: true,
                getTooltipItem: (group, _, rod, __) => BarTooltipItem(
                    '${points[group.x].label}\n${_format(rod.toY)}', tipStyle),
              )),
            )),
    );
  }
}
