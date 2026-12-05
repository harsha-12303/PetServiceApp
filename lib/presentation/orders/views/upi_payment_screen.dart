import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/errors/app_exception.dart';
import '../../../core/utils/currency_format.dart';
import '../../../domain/repositories/cart_repository.dart';

/// How the "Scan to pay" screen was left.
enum UpiPaymentOutcome { paid, cancelled }

const _red = Color(0xFFDC2626);
const _teal = Color(0xFF0D9488);
const _orange = Color(0xFFEA580C);

enum _Phase { waiting, paid, cancelled }

enum _StatusNote { none, retrying, unavailable }

/// Shows the UPI QR of an ONLINE order, counts down to its expiry and polls
/// the order's payment status until it is paid, then closes itself. Pops
/// with a [UpiPaymentOutcome], or with null when the admin backs out after
/// the QR expired or the status can't be checked.
class UpiPaymentScreen extends StatefulWidget {
  const UpiPaymentScreen({
    super.key,
    required this.bearerToken,
    required this.checkout,
    required this.qr,
    required this.amount,
    required this.orderNumber,
    required this.lookupKeys,
    this.pollInterval = const Duration(milliseconds: 2500),
    this.paidCloseDelay = const Duration(milliseconds: 1600),
  });

  final String bearerToken;
  final CartRepository checkout;
  final UpiQr qr;
  final num amount;
  final String? orderNumber;
  final List<String> lookupKeys;
  final Duration pollInterval;
  final Duration paidCloseDelay;

  @override
  State<UpiPaymentScreen> createState() => _UpiPaymentScreenState();
}

class _UpiPaymentScreenState extends State<UpiPaymentScreen>
    with WidgetsBindingObserver {
  /// Polling stops this long after the QR expires.
  static const _pollGrace = Duration(seconds: 60);

  _Phase _phase = _Phase.waiting;

  /// Order keys to try, in the checkout reply's order (orderId, id, _id,
  /// orderNumber, orderNo); the order number alone when there are none.
  late final List<String> _keys = [
    ...widget.lookupKeys,
    if (widget.lookupKeys.isEmpty && widget.orderNumber != null)
      widget.orderNumber!,
  ];
  _StatusNote _note = _StatusNote.none;
  Timer? _pollTimer;
  Timer? _clock;
  Timer? _closeTimer;
  bool _checking = false;
  bool _pollingStopped = false;
  bool _foreground = true;

  /// Seconds left, shared with the full-screen view; null without expiry.
  late final ValueNotifier<int?> _secondsLeft =
      ValueNotifier(_computeSecondsLeft());

  bool _confirmingCancel = false;
  bool _cancelling = false;
  String? _cancelError;

  Route<void>? _fullScreenRoute;

  bool get _expired => (_secondsLeft.value ?? 1) <= 0;
  bool get _waiting => _phase == _Phase.waiting;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (_keys.isEmpty) {
      _note = _StatusNote.unavailable;
      _pollingStopped = true;
    }
    if (widget.qr.deadline != null) {
      _clock = Timer.periodic(const Duration(seconds: 1), (_) => _tick());
    }
    _startPolling();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _pollTimer?.cancel();
    _clock?.cancel();
    _closeTimer?.cancel();
    _secondsLeft.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final foreground = state == AppLifecycleState.resumed;
    if (foreground == _foreground) return;
    _foreground = foreground;
    if (foreground) {
      _tick();
      _startPolling();
      // Check straight away: the customer may have paid meanwhile.
      unawaited(_check());
    } else {
      _pollTimer?.cancel();
      _pollTimer = null;
    }
  }

  int? _computeSecondsLeft() {
    final deadline = widget.qr.deadline;
    if (deadline == null) return null;
    final ms = deadline.difference(DateTime.now()).inMilliseconds;
    return ms <= 0 ? 0 : (ms / 1000).ceil();
  }

  void _tick() {
    if (!mounted || !_waiting) return;
    final wasExpired = _expired;
    _secondsLeft.value = _computeSecondsLeft();
    if (_expired && !wasExpired) _closeFullScreen();
    if (_pastPollWindow) _stopPolling();
    setState(() {});
  }

  bool get _pastPollWindow {
    final deadline = widget.qr.deadline;
    return deadline != null && DateTime.now().isAfter(deadline.add(_pollGrace));
  }

  // ---- Polling -----------------------------------------------------------

  /// Starts the single polling loop, replacing any previous one.
  void _startPolling() {
    _pollTimer?.cancel();
    _pollTimer = null;
    if (_pollingStopped || !_waiting || !_foreground || _keys.isEmpty) return;
    _pollTimer = Timer.periodic(widget.pollInterval, (_) => _check());
  }

  void _stopPolling() {
    _pollingStopped = true;
    _pollTimer?.cancel();
    _pollTimer = null;
  }

  /// One status request per check, using the first remaining key.
  Future<void> _check() async {
    if (_checking || _pollingStopped || !_waiting || !_foreground) return;
    if (_pastPollWindow || _keys.isEmpty) return _stopPolling();
    final key = _keys.first;
    _checking = true;
    try {
      final status = await widget.checkout
          .fetchPaymentStatus(bearerToken: widget.bearerToken, key: key);
      if (!mounted || !_waiting) return;
      // This key works: use only it from now on.
      _keys
        ..clear()
        ..add(key);
      setState(() => _note = _StatusNote.none);
      if (isPaidPaymentStatus(status)) _onPaid();
    } on OrderLookupRejected {
      if (!mounted || !_waiting) return;
      _keys.remove(key);
      if (_keys.isEmpty) {
        _stopPolling();
        setState(() => _note = _StatusNote.unavailable);
      }
    } on Exception {
      if (!mounted || !_waiting) return;
      setState(() => _note = _StatusNote.retrying);
    } finally {
      _checking = false;
    }
  }

  void _onPaid() {
    if (!_waiting) return;
    _stopPolling();
    _clock?.cancel();
    _closeFullScreen();
    setState(() {
      _phase = _Phase.paid;
      _confirmingCancel = false;
    });
    _closeTimer = Timer(widget.paidCloseDelay, () {
      if (mounted) Navigator.of(context).pop(UpiPaymentOutcome.paid);
    });
  }

  // ---- Cancel ------------------------------------------------------------

  Future<void> _cancelPayment() async {
    final orderNumber = widget.orderNumber;
    if (orderNumber == null || _cancelling || !_waiting) return;
    setState(() {
      _cancelling = true;
      _cancelError = null;
    });
    try {
      await widget.checkout.cancelPayment(
          bearerToken: widget.bearerToken, orderNumber: orderNumber);
      if (!mounted || !_waiting) return;
      _stopPolling();
      _clock?.cancel();
      _closeFullScreen();
      setState(() {
        _phase = _Phase.cancelled;
        _confirmingCancel = false;
      });
    } on Exception catch (error) {
      if (!mounted || !_waiting) return;
      setState(() => _cancelError = error is AppException
          ? error.message
          : 'Could not cancel the payment. Check your connection and try again.');
    } finally {
      if (mounted) setState(() => _cancelling = false);
    }
  }

  void _dismissCancel() {
    if (_cancelling) return;
    setState(() {
      _confirmingCancel = false;
      _cancelError = null;
    });
  }

  // ---- Full screen -------------------------------------------------------

  Future<void> _openFullScreen() async {
    if (!_waiting ||
        _expired ||
        _confirmingCancel ||
        _fullScreenRoute != null) {
      return;
    }
    final route = MaterialPageRoute<void>(
      fullscreenDialog: true,
      builder: (_) => _FullScreenQr(
        imageUrl: widget.qr.imageUrl,
        amount: widget.amount,
        secondsLeft: _secondsLeft,
      ),
    );
    _fullScreenRoute = route;
    await Navigator.of(context).push(route);
    if (identical(_fullScreenRoute, route)) _fullScreenRoute = null;
  }

  void _closeFullScreen() {
    final route = _fullScreenRoute;
    _fullScreenRoute = null;
    if (route != null && route.isActive && mounted) {
      Navigator.of(context).removeRoute(route);
    }
  }

  // ---- UI ----------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final cancelled = _phase == _Phase.cancelled;
    final paid = _phase == _Phase.paid;
    final canLeave = cancelled ||
        (_waiting && (_expired || _note == _StatusNote.unavailable));
    final orderLabel = widget.orderNumber ?? '—';
    return PopScope(
      canPop: canLeave && !_confirmingCancel,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _confirmingCancel) _dismissCancel();
      },
      child: Scaffold(
        backgroundColor: AppColors.background,
        appBar: AppBar(
          automaticallyImplyLeading: canLeave && !cancelled,
          title: cancelled
              ? const Text('Payment cancelled',
                  style: TextStyle(fontWeight: FontWeight.w800))
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(paid ? 'Payment received' : 'Scan to pay',
                        style: const TextStyle(fontWeight: FontWeight.w800)),
                    Text(
                      paid
                          ? 'Thank you! Closing…'
                          : 'Ask the customer to scan with any UPI app · '
                              'Order $orderLabel',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontSize: 12,
                          color: AppColors.textMuted,
                          fontWeight: FontWeight.w400),
                    ),
                  ],
                ),
          bottom: PreferredSize(
            preferredSize: const Size.fromHeight(1),
            child: Container(height: 1, color: AppColors.border),
          ),
        ),
        body: AnimatedSwitcher(
          duration: const Duration(milliseconds: 300),
          child: cancelled ? _cancelledView() : _paymentView(),
        ),
      ),
    );
  }

  Widget _cancelledView() => Center(
        key: const ValueKey('cancelled'),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: _Card(
              padding: const EdgeInsets.fromLTRB(24, 32, 24, 24),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Container(
                  width: 88,
                  height: 88,
                  decoration: BoxDecoration(
                    color: _red.withValues(alpha: 0.1),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(Icons.cancel, color: _red, size: 64),
                ),
                const SizedBox(height: 18),
                const Text('Payment cancelled',
                    style:
                        TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
                const SizedBox(height: 8),
                Text(
                  'The UPI payment for order ${widget.orderNumber ?? ''} '
                  'was cancelled.',
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: AppColors.textMuted),
                ),
                const SizedBox(height: 24),
                FilledButton(
                  onPressed: () =>
                      Navigator.of(context).pop(UpiPaymentOutcome.cancelled),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(48),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12)),
                  ),
                  child: const Text('Close'),
                ),
              ]),
            ),
          ),
        ),
      );

  Widget _paymentView() => LayoutBuilder(
        key: const ValueKey('payment'),
        builder: (context, constraints) {
          const margin = 16.0;
          final contentWidth =
              math.min(constraints.maxWidth - margin * 2, 480.0);
          // Card padding (20) + quiet zone (16) + borders, per side.
          final available = contentWidth - 2 * (20 + 16 + 2);
          final heightCap = math.max(260.0, constraints.maxHeight * 0.55);
          final qrSize = math.max(math.min(available, heightCap), 0.0);
          return SingleChildScrollView(
            padding: const EdgeInsets.symmetric(vertical: 20),
            child: Center(
              child: SizedBox(
                width: contentWidth,
                child: _qrCard(qrSize),
              ),
            ),
          );
        },
      );

  Widget _countdown(int left) {
    final total = widget.qr.totalSeconds ?? left;
    final color = left <= 30 ? _red : AppColors.textMuted;
    return Row(mainAxisSize: MainAxisSize.min, children: [
      SizedBox.square(
        dimension: 18,
        child: CircularProgressIndicator(
          value: total <= 0 ? 0 : (left / total).clamp(0.0, 1.0),
          strokeWidth: 2.5,
          color: left <= 30 ? _red : AppColors.primary,
          backgroundColor: AppColors.primaryTint,
        ),
      ),
      const SizedBox(width: 8),
      Text(left <= 0 ? 'Expired 0:00' : 'Expires in ${_clockText(left)}',
          style: TextStyle(
              color: color,
              fontSize: 12,
              fontWeight: FontWeight.w600,
              fontFeatures: const [ui.FontFeature.tabularFigures()])),
    ]);
  }

  Widget _qrCard(double qrSize) {
    final paid = _phase == _Phase.paid;
    final expired = _waiting && _expired;
    final left = _secondsLeft.value;
    Widget qr = UpiQrImage(url: widget.qr.imageUrl);
    if (expired) {
      qr = ImageFiltered(
        imageFilter: ui.ImageFilter.blur(sigmaX: 5, sigmaY: 5),
        child: ColorFiltered(
          colorFilter: const ColorFilter.matrix(_greyscale),
          child: Opacity(opacity: 0.45, child: qr),
        ),
      );
    }
    return AnimatedContainer(
      duration: const Duration(milliseconds: 250),
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: paid ? _teal : AppColors.border),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Expanded(
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('AMOUNT',
                  style: TextStyle(
                      fontSize: 11,
                      letterSpacing: 1,
                      color: AppColors.textMuted,
                      fontWeight: FontWeight.w700)),
              Text(formatInr(widget.amount),
                  style: const TextStyle(
                      fontSize: 28,
                      height: 1.15,
                      color: AppColors.primary,
                      fontWeight: FontWeight.w800)),
            ]),
          ),
          if (_waiting)
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                IconButton(
                  tooltip: 'Cancel payment',
                  icon: const Icon(Icons.close_rounded),
                  color: _red,
                  onPressed: widget.orderNumber == null || _confirmingCancel
                      ? null
                      : () => setState(() => _confirmingCancel = true),
                ),
                if (left != null) _countdown(left),
              ],
            ),
        ]),
        const SizedBox(height: 16),
        Center(
          child: GestureDetector(
            onTap: _confirmingCancel ? null : _openFullScreen,
            child: Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: AppColors.border),
              ),
              child: SizedBox.square(
                dimension: qrSize,
                child: Stack(fit: StackFit.expand, children: [
                  qr,
                  if (expired)
                    const Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(Icons.warning_amber_rounded,
                            color: _red, size: 48),
                        SizedBox(height: 6),
                        Text('QR expired',
                            style: TextStyle(
                                color: _red,
                                fontSize: 16,
                                fontWeight: FontWeight.w800)),
                      ],
                    ),
                  if (paid) _PaidOverlay(amount: widget.amount),
                  if (_waiting && _confirmingCancel) _cancelOverlay(),
                ]),
              ),
            ),
          ),
        ),
        if (_waiting && !expired)
          Center(
            child: TextButton(
              onPressed: _confirmingCancel ? null : _openFullScreen,
              child: const Text('Show full screen'),
            ),
          )
        else
          const SizedBox(height: 12),
        _statusPill(expired: expired),
      ]),
    );
  }

  Widget _statusPill({required bool expired}) {
    late final Color color;
    late final Widget leading;
    late final String text;
    if (_phase == _Phase.paid) {
      color = _teal;
      leading = const Icon(Icons.verified, color: _teal, size: 18);
      text = 'Payment received · showing the order';
    } else if (_note == _StatusNote.unavailable) {
      color = _orange;
      leading =
          const Icon(Icons.warning_amber_rounded, color: _orange, size: 18);
      text = "Payment can't be checked automatically; check the order in "
          'Orders once the customer has paid';
    } else if (expired) {
      color = _red;
      leading = const Icon(Icons.timer_off_outlined, color: _red, size: 18);
      text = 'QR expired. Still checking for a late payment…';
    } else if (_note == _StatusNote.retrying) {
      color = _orange;
      leading = const Icon(Icons.sync_problem, color: _orange, size: 18);
      text = "Couldn't check the payment status; retrying…";
    } else {
      color = AppColors.primary;
      leading = const _WaitingDots();
      text = 'Waiting for payment… this closes by itself once paid';
    }
    return Row(children: [
      leading,
      const SizedBox(width: 10),
      Expanded(
        child: Text(text,
            style: TextStyle(
                color: color, fontSize: 12, fontWeight: FontWeight.w500)),
      ),
    ]);
  }

  Widget _cancelOverlay() => ColoredBox(
        color: Colors.black38,
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(10),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 320),
              child: Material(
                color: AppColors.card,
                borderRadius: BorderRadius.circular(14),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    const Text('Cancel this payment?',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontWeight: FontWeight.w800)),
                    const SizedBox(height: 10),
                    OverflowBar(
                      alignment: MainAxisAlignment.center,
                      overflowAlignment: OverflowBarAlignment.center,
                      spacing: 8,
                      overflowSpacing: 4,
                      children: [
                        OutlinedButton(
                          onPressed: _cancelling ? null : _dismissCancel,
                          child: const Text('No'),
                        ),
                        FilledButton(
                          onPressed: _cancelling ? null : _cancelPayment,
                          style: FilledButton.styleFrom(
                            backgroundColor: _red,
                            disabledBackgroundColor:
                                _red.withValues(alpha: 0.6),
                            disabledForegroundColor: Colors.white,
                          ),
                          child: _cancelling
                              ? const SizedBox.square(
                                  dimension: 16,
                                  child: CircularProgressIndicator(
                                      strokeWidth: 2, color: Colors.white),
                                )
                              : const Text('Yes, cancel'),
                        ),
                      ],
                    ),
                    if (_cancelError case final error?)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(error,
                            textAlign: TextAlign.center,
                            style: const TextStyle(color: _red, fontSize: 12)),
                      ),
                  ]),
                ),
              ),
            ),
          ),
        ),
      );
}

String _clockText(int seconds) {
  final s = math.max(seconds, 0);
  return '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
}

const List<double> _greyscale = [
  0.2126, 0.7152, 0.0722, 0, 0, //
  0.2126, 0.7152, 0.0722, 0, 0, //
  0.2126, 0.7152, 0.0722, 0, 0, //
  0, 0, 0, 1, 0, //
];

class _Card extends StatelessWidget {
  const _Card({required this.child, required this.padding});
  final Widget child;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) => Container(
        padding: padding,
        decoration: BoxDecoration(
          color: AppColors.card,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.border),
        ),
        child: child,
      );
}

class _PaidOverlay extends StatelessWidget {
  const _PaidOverlay({required this.amount});
  final num amount;

  @override
  Widget build(BuildContext context) => ColoredBox(
        color: Colors.white.withValues(alpha: 0.92),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            TweenAnimationBuilder<double>(
              tween: Tween(begin: 0.6, end: 1),
              duration: const Duration(milliseconds: 250),
              curve: Curves.easeOutBack,
              builder: (_, scale, child) =>
                  Transform.scale(scale: scale, child: child),
              child: const Icon(Icons.check_circle, color: _teal, size: 96),
            ),
            const SizedBox(height: 10),
            Text('Paid ${formatInr(amount)}',
                style: const TextStyle(
                    color: _teal, fontSize: 20, fontWeight: FontWeight.w800)),
          ],
        ),
      );
}

class _WaitingDots extends StatefulWidget {
  const _WaitingDots();

  @override
  State<_WaitingDots> createState() => _WaitingDotsState();
}

class _WaitingDotsState extends State<_WaitingDots>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 1200))
    ..repeat();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _controller,
        builder: (context, _) => Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < 3; i++)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2),
                child: Opacity(
                  opacity: 0.25 +
                      0.75 *
                          (0.5 +
                              0.5 *
                                  math.sin(2 *
                                      math.pi *
                                      (_controller.value - i / 3))),
                  child: Container(
                    width: 7,
                    height: 7,
                    decoration: const BoxDecoration(
                        color: AppColors.primary, shape: BoxShape.circle),
                  ),
                ),
              ),
          ],
        ),
      );
}

class _FullScreenQr extends StatelessWidget {
  const _FullScreenQr({
    required this.imageUrl,
    required this.amount,
    required this.secondsLeft,
  });
  final String imageUrl;
  final num amount;
  final ValueListenable<int?> secondsLeft;

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: Colors.white,
        appBar: AppBar(
          backgroundColor: Colors.white,
          title: ValueListenableBuilder<int?>(
            valueListenable: secondsLeft,
            builder: (_, left, __) => Text(
              'Scan to pay · ${formatInr(amount)}'
              '${left == null ? '' : ' (${_clockText(left)} left)'}',
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
          ),
        ),
        body: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => Navigator.of(context).maybePop(),
          child: SafeArea(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final side = math.max(
                    math.min(constraints.maxWidth, constraints.maxHeight) - 32,
                    0.0);
                return Center(
                  child: SizedBox.square(
                    dimension: side,
                    child: UpiQrImage(url: imageUrl),
                  ),
                );
              },
            ),
          ),
        ),
      );
}

/// Shows only the QR of a Razorpay UPI QR image. Razorpay's image is a tall
/// poster (logo, banner, QR, app logos, business name); when the image has
/// the poster's proportions only the QR box is drawn, otherwise the whole
/// image is shown. Nothing is drawn until the size is known, so the poster
/// never flashes before it is cropped.
class UpiQrImage extends StatefulWidget {
  const UpiQrImage({super.key, required this.url});
  final String url;

  /// Crop of the QR box in the poster, as fractions of its width/height.
  static const posterCrop = Rect.fromLTWH(0.1917, 0.3905, 0.6171, 0.2497);

  @override
  State<UpiQrImage> createState() => _UpiQrImageState();
}

class _UpiQrImageState extends State<UpiQrImage> {
  ImageStream? _stream;
  ImageStreamListener? _listener;
  ImageInfo? _info;
  bool _failed = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _resolve();
  }

  @override
  void didUpdateWidget(UpiQrImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url) _resolve();
  }

  void _resolve() {
    final stream = NetworkImage(widget.url)
        .resolve(createLocalImageConfiguration(context));
    if (_stream?.key == stream.key) return;
    _detach();
    _listener = ImageStreamListener(
      (info, _) {
        if (!mounted) return info.dispose();
        setState(() {
          _info?.dispose();
          _info = info;
          _failed = false;
        });
      },
      onError: (_, __) {
        if (mounted) setState(() => _failed = true);
      },
    );
    _stream = stream..addListener(_listener!);
  }

  void _detach() {
    if (_listener != null) _stream?.removeListener(_listener!);
    _stream = null;
    _listener = null;
  }

  @override
  void dispose() {
    _detach();
    _info?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_failed) {
      return const Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(Icons.qr_code_2, size: 64, color: AppColors.textMuted),
          SizedBox(height: 8),
          Text("The QR image couldn't be loaded.",
              textAlign: TextAlign.center,
              style: TextStyle(color: AppColors.textMuted)),
        ]),
      );
    }
    final image = _info?.image;
    if (image == null) {
      return const Center(
        child: SizedBox.square(
          dimension: 28,
          child: CircularProgressIndicator(
              strokeWidth: 3, color: AppColors.primary),
        ),
      );
    }
    return CustomPaint(
      painter: _QrPainter(image),
      child: const SizedBox.expand(),
    );
  }
}

class _QrPainter extends CustomPainter {
  _QrPainter(this.image);
  final ui.Image image;

  @override
  void paint(Canvas canvas, Size size) {
    final width = image.width.toDouble();
    final height = image.height.toDouble();
    if (width <= 0 || height <= 0) return;
    final ratio = width / height;
    final paint = Paint()..filterQuality = FilterQuality.medium;
    if (ratio >= 0.30 && ratio <= 0.55) {
      const crop = UpiQrImage.posterCrop;
      final source = Rect.fromLTWH(crop.left * width, crop.top * height,
          crop.width * width, crop.height * height);
      canvas.drawImageRect(image, source, Offset.zero & size, paint);
      return;
    }
    // Plain QR: contain.
    final scale = math.min(size.width / width, size.height / height);
    final target = Size(width * scale, height * scale);
    final offset = Offset(
        (size.width - target.width) / 2, (size.height - target.height) / 2);
    canvas.drawImageRect(
        image, Offset.zero & Size(width, height), offset & target, paint);
  }

  @override
  bool shouldRepaint(_QrPainter oldDelegate) => oldDelegate.image != image;
}
