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

/// Dashboard colours: the brand blue and its tints only. Red/orange appear
/// solely for blueprint alerts and status chips that carry meaning.
abstract final class DashboardTones {
  static const blue = AppColors.primary;
  static const blueMid = Color(0xFF5B7DB8);
  static const blueLight = Color(0xFF94ACD6);
  static const blueDeep = AppColors.primaryDark;
  static const bluePale = Color(0xFFC4D2E9);
  static const line = Color(0xFFE3E9F3);

  /// Chart series colours, darkest to lightest.
  static const palette = [blue, blueMid, blueLight, blueDeep, bluePale];
}

/// Every widget uses the brand blue; kept as a function so call sites stay
/// stable if per-widget accents are ever wanted again.
Color dashboardAccent(String? iconName, String seed) => AppColors.primary;

class DashboardIconBadge extends StatelessWidget {
  const DashboardIconBadge(
      {super.key, required this.icon, required this.color, this.filled = true});
  final IconData icon;
  final Color color;
  final bool filled;

  @override
  Widget build(BuildContext context) => Container(
        width: 32,
        height: 32,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(9),
          color: color.withValues(alpha: filled ? .10 : .07),
        ),
        child: Icon(icon, size: 17, color: color),
      );
}

/// Quiet empty state used by tables and charts.
class DashboardEmpty extends StatelessWidget {
  const DashboardEmpty(this.message, {super.key});
  final String message;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        decoration: BoxDecoration(
          color: AppColors.primarySoft,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(children: [
          Icon(Icons.inbox_outlined,
              size: 18, color: AppColors.primary.withValues(alpha: .5)),
          const SizedBox(width: 10),
          Expanded(
            child: Text(message,
                style: Theme.of(context)
                    .textTheme
                    .bodyMedium
                    ?.copyWith(color: AppColors.textMuted)),
          ),
        ]),
      );
}

IconData _widgetIcon(DashboardWidget spec) => switch (spec.type) {
      'datatable' => Icons.table_rows_outlined,
      'chart' => Icons.insights_rounded,
      'quickactions' => Icons.bolt_rounded,
      _ => dashboardIcon(spec.text('iconName')),
    };

class DashboardCard extends StatelessWidget {
  const DashboardCard(
      {super.key,
      required this.spec,
      required this.child,
      this.tip,
      this.onOpen,
      this.tint,
      this.badge});

  final DashboardWidget spec;
  final Widget child;
  final String? tip;
  final VoidCallback? onOpen;
  final Color? tint;

  /// Shown at the bottom-left of KPI cards (e.g. "Needs attention").
  final Widget? badge;

  @override
  Widget build(BuildContext context) {
    final isKpi = spec.type == 'kpi';
    final theme = Theme.of(context);
    final accent = tint ?? AppColors.primary;
    final radius = BorderRadius.circular(14);
    return Material(
      color: tint?.withValues(alpha: .04) ?? AppColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: radius,
        side: BorderSide(
            color: tint?.withValues(alpha: .35) ?? DashboardTones.line),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: isKpi ? onOpen : null,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 14, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(children: [
                DashboardIconBadge(
                    icon: _widgetIcon(spec), color: accent, filled: isKpi),
                const SizedBox(width: 10),
                Expanded(
                    child: Text(spec.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyMedium?.copyWith(
                            color: isKpi ? AppColors.textMuted : AppColors.text,
                            fontWeight:
                                isKpi ? FontWeight.w500 : FontWeight.w700))),
                if (tip case final message?)
                  Tooltip(
                      message: message,
                      triggerMode: TooltipTriggerMode.tap,
                      child: Padding(
                          padding: const EdgeInsets.all(5),
                          child: Icon(Icons.info_outline,
                              size: 16,
                              color:
                                  AppColors.textMuted.withValues(alpha: .45)))),
                if (!isKpi && onOpen != null)
                  TextButton(
                      onPressed: onOpen,
                      style: TextButton.styleFrom(
                        foregroundColor: AppColors.primary,
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        textStyle: const TextStyle(
                            fontWeight: FontWeight.w600, fontSize: 13),
                      ),
                      child: const Text('View all ›')),
              ]),
              SizedBox(height: isKpi ? 10 : 12),
              child,
              if (isKpi)
                SizedBox(
                  height: 24,
                  child: Row(children: [
                    Expanded(
                        child: Align(
                            alignment: Alignment.centerLeft,
                            child: badge ?? const SizedBox.shrink())),
                    if (onOpen != null)
                      Text('View all ›',
                          style: TextStyle(
                              color: accent,
                              fontWeight: FontWeight.w600,
                              fontSize: 12.5)),
                  ]),
                ),
            ],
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
      this.onOpen});

  final DashboardWidget spec;
  final Object? value;
  final String? tip;
  final String? error;
  final VoidCallback? onOpen;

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
        style: Theme.of(context).textTheme.headlineSmall?.copyWith(
            fontWeight: FontWeight.w700,
            color: AppColors.text,
            letterSpacing: -.3));
    return DashboardCard(
      spec: spec,
      tip: tip,
      tint: color,
      onOpen: onOpen,
      badge: label == null
          ? null
          : Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: color!.withValues(alpha: .12),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(icon, size: 14, color: color),
                const SizedBox(width: 4),
                Text(label,
                    style: TextStyle(
                        color: color,
                        fontSize: 12,
                        fontWeight: FontWeight.w700)),
              ]),
            ),
      child: Align(
        alignment: Alignment.centerLeft,
        child: switch (error ?? fullDate) {
          final message? => Tooltip(message: message, child: amount),
          null => amount,
        },
      ),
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
