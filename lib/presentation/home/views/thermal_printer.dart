import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum ReceiptPaper {
  mm58('58 mm', 384),
  mm80('80 mm', 576);

  const ReceiptPaper(this.label, this.dots);
  final String label;
  final int dots;
}

typedef PairedPrinter = ({String address, String name});
typedef PrinterSelection = ({PairedPrinter device, ReceiptPaper paper});

class ThermalPrinter {
  const ThermalPrinter();

  static const _channel = MethodChannel('petwork/thermal_printer');
  static const _settingsKey = 'petwork_thermal_printer';

  bool get available =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  Future<PrinterSelection?> savedPrinter() async {
    final encoded = await SharedPreferencesAsync().getString(_settingsKey);
    if (encoded == null) return null;
    final Object? decoded;
    try {
      decoded = jsonDecode(encoded);
    } on FormatException {
      return null;
    }
    if (decoded is! Map ||
        decoded['address'] is! String ||
        decoded['name'] is! String) {
      return null;
    }
    final paperName = decoded['paper'];
    return (
      device: (
        address: decoded['address'] as String,
        name: decoded['name'] as String
      ),
      paper: ReceiptPaper.values
              .where((paper) => paper.name == paperName)
              .firstOrNull ??
          ReceiptPaper.mm58,
    );
  }

  Future<void> savePrinter(PrinterSelection selection) =>
      SharedPreferencesAsync().setString(
          _settingsKey,
          jsonEncode({
            'address': selection.device.address,
            'name': selection.device.name,
            'paper': selection.paper.name,
          }));

  Future<List<PairedPrinter>> pairedPrinters() async {
    final devices =
        await _channel.invokeListMethod<Map>('pairedPrinters') ?? [];
    return [
      for (final entry in devices)
        if (entry['address'] case final String address)
          (address: address, name: entry['name']?.toString() ?? address),
    ];
  }

  Future<void> openBluetoothSettings() =>
      _channel.invokeMethod<void>('openBluetoothSettings');

  Future<void> send(PrinterSelection selection, Uint8List receipt) =>
      _channel.invokeMethod<void>('print', {
        'address': selection.device.address,
        'receipt': receipt,
      });
}

typedef ReceiptPixels = ({Uint8List rgba, int width, int height});

/// ESC/POS monochrome raster stripes. Capturing the preview preserves the
/// logo, currency glyphs, and alignment on printers with limited code pages.
Uint8List encodeThermalReceipt(ReceiptPixels pixels) {
  final (:rgba, :width, :height) = pixels;
  if (width < 1 ||
      width > 576 ||
      height < 1 ||
      rgba.length != width * height * 4) {
    throw ArgumentError('Invalid receipt image dimensions.');
  }
  final rowBytes = (width + 7) ~/ 8;
  const rowsPerStripe = 64;
  final raster = BytesBuilder(copy: false)..add(const [0x1b, 0x40]);
  for (var top = 0; top < height; top += rowsPerStripe) {
    final rows = (height - top).clamp(0, rowsPerStripe);
    raster.add([0x1d, 0x76, 0x30, 0, rowBytes & 255, rowBytes >> 8, rows, 0]);
    final stripe = Uint8List(rowBytes * rows);
    var pixel = top * width * 4;
    for (var y = 0; y < rows; y++) {
      for (var x = 0; x < width; x++, pixel += 4) {
        final luma = rgba[pixel] * 299 +
            rgba[pixel + 1] * 587 +
            rgba[pixel + 2] * 114 +
            (255 - rgba[pixel + 3]) * 1000;
        if (luma < 165000) {
          stripe[y * rowBytes + (x >> 3)] |= 0x80 >> (x & 7);
        }
      }
    }
    raster.add(stripe);
  }
  raster.add(const [0x1b, 0x64, 3]);
  return raster.takeBytes();
}
