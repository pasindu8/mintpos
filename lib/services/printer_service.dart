import 'package:esc_pos_utils_plus/esc_pos_utils_plus.dart';
import 'package:intl/intl.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:print_bluetooth_thermal/print_bluetooth_thermal.dart';

import '../models/product.dart';

class PrinterService {
  static Future<bool> requestBluetoothPermissions() async {
    final statuses = await [
      Permission.bluetoothScan,
      Permission.bluetoothConnect,
      Permission.locationWhenInUse,
    ].request();

    final scanOk = statuses[Permission.bluetoothScan]?.isGranted ?? true;
    final connectOk = statuses[Permission.bluetoothConnect]?.isGranted ?? true;
    return scanOk && connectOk;
  }

  static Future<List<BluetoothInfo>> getPairedPrinters() async {
    final granted = await requestBluetoothPermissions();
    if (!granted) return [];
    final isEnabled = await PrintBluetoothThermal.bluetoothEnabled;
    if (!isEnabled) return [];
    return PrintBluetoothThermal.pairedBluetooths;
  }

  static Future<bool> connect(String macAddress) async {
    final granted = await requestBluetoothPermissions();
    if (!granted) return false;
    return PrintBluetoothThermal.connect(macPrinterAddress: macAddress);
  }

  static Future<bool> disconnect() async {
    return PrintBluetoothThermal.disconnect;
  }

  static Future<bool> isConnected() async {
    return PrintBluetoothThermal.connectionStatus;
  }

  static PaperSize _paperSize(int mm) {
    return mm == 80 ? PaperSize.mm80 : PaperSize.mm58;
  }

  static Future<bool> printTestPage({
    required String shopName,
    required int paperMm,
  }) async {
    final connected = await isConnected();
    if (!connected) return false;

    final profile = await CapabilityProfile.load();
    final generator = Generator(_paperSize(paperMm), profile);
    List<int> bytes = [];

    bytes += generator.text(
      shopName,
      styles: const PosStyles(
        align: PosAlign.center,
        bold: true,
        height: PosTextSize.size2,
      ),
    );
    bytes += generator.hr();
    bytes += generator.text(
      'PRINTER TEST OK ($paperMm mm)',
      styles: const PosStyles(align: PosAlign.center, bold: true),
    );
    bytes += generator.text(
      DateFormat('yyyy-MM-dd hh:mm a').format(DateTime.now()),
      styles: const PosStyles(align: PosAlign.center),
    );
    bytes += generator.feed(2);
    bytes += generator.cut();

    return PrintBluetoothThermal.writeBytes(bytes);
  }

  static Future<bool> printBill({
    required String shopName,
    required String shopAddress,
    required String shopPhone,
    required String footerNote,
    required int paperMm,
    required int billId,
    required DateTime date,
    required List<Map<String, dynamic>> items,
    required double subtotal,
    required double discount,
    required double total,
    required double cashReceived,
    required double balance,
    List<PaymentEntry>? paymentDetails,
  }) async {
    final connected = await isConnected();
    if (!connected) return false;

    final profile = await CapabilityProfile.load();
    final generator = Generator(_paperSize(paperMm), profile);
    List<int> bytes = [];

    bytes += generator.text(
      shopName,
      styles: const PosStyles(
        align: PosAlign.center,
        bold: true,
        height: PosTextSize.size2,
        width: PosTextSize.size1,
      ),
    );
    if (shopAddress.trim().isNotEmpty) {
      bytes += generator.text(
        shopAddress.trim(),
        styles: const PosStyles(align: PosAlign.center),
      );
    }
    if (shopPhone.trim().isNotEmpty) {
      bytes += generator.text(
        'Tel: ${shopPhone.trim()}',
        styles: const PosStyles(align: PosAlign.center),
      );
    }

    bytes += generator.hr();
    bytes += generator.row([
      PosColumn(text: 'Bill #: $billId', width: 5),
      PosColumn(
        text: DateFormat('dd/MM/yy HH:mm').format(date),
        width: 7,
        styles: const PosStyles(align: PosAlign.right),
      ),
    ]);
    bytes += generator.hr();

    bytes += generator.row([
      PosColumn(text: 'ITEM', width: 6, styles: const PosStyles(bold: true)),
      PosColumn(
        text: 'QTY',
        width: 2,
        styles: const PosStyles(align: PosAlign.right, bold: true),
      ),
      PosColumn(
        text: 'AMT',
        width: 4,
        styles: const PosStyles(align: PosAlign.right, bold: true),
      ),
    ]);

    for (final item in items) {
      final name = (item['name'] ?? '').toString();
      final qty = (item['qty'] as num?)?.toInt() ?? 1;
      final price = (item['price'] as num?)?.toDouble() ?? 0.0;
      final lineTotal = (price * qty).toStringAsFixed(2);

      bytes += generator.row([
        PosColumn(text: name, width: 6),
        PosColumn(
          text: '$qty',
          width: 2,
          styles: const PosStyles(align: PosAlign.right),
        ),
        PosColumn(
          text: lineTotal,
          width: 4,
          styles: const PosStyles(align: PosAlign.right),
        ),
      ]);
      bytes += generator.text(
        '  @ ${price.toStringAsFixed(2)}',
        styles: const PosStyles(align: PosAlign.left),
      );
    }

    bytes += generator.hr();

    bytes += generator.row([
      PosColumn(text: 'Subtotal', width: 7),
      PosColumn(
        text: subtotal.toStringAsFixed(2),
        width: 5,
        styles: const PosStyles(align: PosAlign.right),
      ),
    ]);

    if (discount > 0) {
      bytes += generator.row([
        PosColumn(text: 'Discount', width: 7),
        PosColumn(
          text: '-${discount.toStringAsFixed(2)}',
          width: 5,
          styles: const PosStyles(align: PosAlign.right),
        ),
      ]);
    }

    bytes += generator.row([
      PosColumn(
        text: 'TOTAL (Rs.)',
        width: 6,
        styles: const PosStyles(bold: true),
      ),
      PosColumn(
        text: total.toStringAsFixed(2),
        width: 6,
        styles: const PosStyles(align: PosAlign.right, bold: true),
      ),
    ]);

    if (paymentDetails != null && paymentDetails.isNotEmpty) {
      for (final payment in paymentDetails) {
        bytes += generator.row([
          PosColumn(text: payment.method, width: 7),
          PosColumn(
            text: payment.amount.toStringAsFixed(2),
            width: 5,
            styles: const PosStyles(align: PosAlign.right),
          ),
        ]);
      }
    } else if (cashReceived > 0) {
      bytes += generator.row([
        PosColumn(text: 'Cash', width: 7),
        PosColumn(
          text: cashReceived.toStringAsFixed(2),
          width: 5,
          styles: const PosStyles(align: PosAlign.right),
        ),
      ]);
    }
    if (cashReceived > 0 && balance > 0) {
      bytes += generator.row([
        PosColumn(text: 'Balance', width: 7),
        PosColumn(
          text: balance.toStringAsFixed(2),
          width: 5,
          styles: const PosStyles(align: PosAlign.right),
        ),
      ]);
    }

    bytes += generator.hr();
    if (footerNote.trim().isNotEmpty) {
      bytes += generator.text(
        footerNote.trim(),
        styles: const PosStyles(align: PosAlign.center),
      );
    }
    bytes += generator.feed(2);
    bytes += generator.cut();

    return PrintBluetoothThermal.writeBytes(bytes);
  }
}
