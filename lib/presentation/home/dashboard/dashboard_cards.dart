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

class DashboardCard extends StatelessWidget {
  const DashboardCard(
      {super.key,
      required this.spec,
      required this.child,
      this.tip,
      this.onOpen,
      this.tint});

  final DashboardWidget spec;
  final Widget child;
  final String? tip;
  final VoidCallback? onOpen;
  final Color? tint;

  @override
  Widget build(BuildContext context) {
    final isKpi = spec.type == 'kpi';
    final colors = Theme.of(context).colorScheme;
    return Card.outlined(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      color: tint?.withValues(alpha: .07) ?? colors.surface,
      child: InkWell(
        onTap: isKpi ? onOpen : null,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(children: [
                if (isKpi) ...[
                  Icon(dashboardIcon(spec.text('iconName')),
                      size: 18, color: tint ?? colors.primary),
                  const SizedBox(width: 6),
                ],
                Expanded(
                    child: Text(spec.title,
                        style: Theme.of(context).textTheme.titleSmall)),
                if (tip case final message?)
                  Tooltip(
                      message: message,
                      triggerMode: TooltipTriggerMode.tap,
                      child: const Padding(
                          padding: EdgeInsets.all(5),
                          child: Icon(Icons.info_outline, size: 17))),
                if (!isKpi && onOpen != null)
                  TextButton(
                      onPressed: onOpen, child: const Text('View all ›')),
              ]),
              const SizedBox(height: 10),
              child,
              if (isKpi && onOpen != null)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text('View all ›',
                      style: TextStyle(color: colors.primary)),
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
      'info' => (Colors.indigo, Icons.info_outline, 'To do'),
      'warning' => (
          Colors.deepOrange.shade800,
          Icons.warning_amber,
          'Needs attention'
        ),
      'critical' => (Colors.red.shade800, Icons.error_outline, 'Act now'),
      _ => (null, null, null),
    };
    final format = spec.text('format') ?? 'number';
    final date = format == 'relativeTime' ? DateTime.tryParse('$value') : null;
    final fullDate = date == null
        ? null
        : '${DateFormat('d MMM yyyy, h:mm a', 'en_IN').format(_ist(date))} IST';
    final amount = Text(
        dashboardFormat(value, format, currency: spec.text('currency')),
        style: Theme.of(context)
            .textTheme
            .headlineSmall
            ?.copyWith(fontWeight: FontWeight.w800));
    return DashboardCard(
      spec: spec,
      tip: tip,
      tint: color,
      onOpen: onOpen,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (error ?? fullDate case final message?)
          Tooltip(message: message, child: amount)
        else
          amount,
        if (label != null)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Wrap(
                spacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Icon(icon, size: 16, color: color),
                  Text(label,
                      style:
                          TextStyle(color: color, fontWeight: FontWeight.w700)),
                ]),
          ),
      ]),
    );
  }
}

typedef DashboardPoint = ({String label, double value});

class DashboardChart extends StatelessWidget {
  const DashboardChart({super.key, required this.spec, required this.points});
  final DashboardWidget spec;
  final List<DashboardPoint> points;

  static const _palette = [
    AppColors.primary,
    Colors.teal,
    Colors.deepOrange,
    Colors.indigo,
    Colors.purple,
    Colors.blue
  ];

  String _format(num value, {bool compact = false}) =>
      dashboardFormat(value, spec.text('format') ?? 'number',
          currency: spec.text('currency'), compact: compact);

  @override
  Widget build(BuildContext context) {
    if (points.isEmpty || points.every((point) => point.value == 0)) {
      return Text(spec.text('emptyMessage') ?? 'Nothing to show yet');
    }
    return switch (spec.text('chartType')) {
      'horizontalBar' => _horizontal(),
      'donut' => _donut(),
      'line' => _axisChart(true),
      'bar' => _axisChart(false),
      _ => Text(spec.text('emptyMessage') ?? 'Nothing to show yet'),
    };
  }

  Widget _horizontal() {
    final max = points.map((point) => point.value.abs()).reduce(math.max);
    return Column(children: [
      for (final point in points)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Tooltip(
            message: '${point.label}: ${_format(point.value)}',
            child: Column(children: [
              Row(children: [
                Expanded(child: Text(point.label)),
                const SizedBox(width: 8),
                Text(_format(point.value))
              ]),
              const SizedBox(height: 4),
              LinearProgressIndicator(
                  value: point.value.abs() / max,
                  borderRadius: BorderRadius.circular(4)),
            ]),
          ),
        ),
    ]);
  }

  Widget _donut() {
    final values = points.where((point) => point.value > 0).toList();
    final sum = values.fold<double>(0, (total, point) => total + point.value);
    if (sum == 0) {
      return Text(spec.text('emptyMessage') ?? 'Nothing to show yet');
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
    const axisStyle = TextStyle(fontSize: 10);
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
              lineBarsData: [
                LineChartBarData(color: AppColors.primary, spots: [
                  for (final (index, point) in points.indexed)
                    FlSpot(index.toDouble(), point.value),
                ])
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
              barGroups: [
                for (final (index, point) in points.indexed)
                  BarChartGroupData(x: index, barRods: [
                    BarChartRodData(toY: point.value, color: AppColors.primary)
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
