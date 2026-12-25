import 'package:flutter/material.dart';
import '../services/db_helper.dart';
import '../services/printer_service.dart';

class SettingsProvider extends ChangeNotifier {
  String shopName = 'MY SHOP';
  String shopAddress = '';
  String shopPhone = '';
  String footerNote = 'Thank you! Come again.';
  int paperMm = 58;
  String savedPrinterName = '';
  String savedPrinterMac = '';
  bool isPrinterConnected = false;
  ThemeMode themeMode = ThemeMode.light;
  double fontScale = 1;
  bool compactBillingLayout = false;
  bool loyaltyEnabled = true;
  double loyaltyEarnEvery = 100;
  double loyaltyPointValue = 1;

  Future<void> loadSettings() async {
    final map = await DBHelper.getAllSettings();
    shopName = map['shop_name'] ?? 'MY SHOP';
    shopAddress = map['shop_address'] ?? '';
    shopPhone = map['shop_phone'] ?? '';
    footerNote = map['footer_note'] ?? 'Thank you! Come again.';
    paperMm = int.tryParse(map['paper_mm'] ?? '58') ?? 58;
    savedPrinterName = map['printer_name'] ?? '';
    savedPrinterMac = map['printer_mac'] ?? '';
    themeMode = switch (map['theme_mode']) {
      'dark' => ThemeMode.dark,
      'system' => ThemeMode.system,
      _ => ThemeMode.light,
    };
    fontScale =
        (double.tryParse(map['font_scale'] ?? '') ?? 1).clamp(0.8, 1.4);
    compactBillingLayout = map['compact_billing_layout'] == 'true';
    loyaltyEnabled = map['loyalty_enabled'] != 'false';
    loyaltyEarnEvery =
        double.tryParse(map['loyalty_earn_every'] ?? '') ?? 100;
    loyaltyPointValue =
        double.tryParse(map['loyalty_point_value'] ?? '') ?? 1;
    isPrinterConnected = await PrinterService.isConnected();
    notifyListeners();
  }

  Future<void> savePreferences({
    required ThemeMode newThemeMode,
    required double newFontScale,
    required bool compactBilling,
    required bool newLoyaltyEnabled,
    required double earnEveryAmount,
    required double pointValue,
  }) async {
    if (!newFontScale.isFinite ||
        newFontScale < 0.8 ||
        newFontScale > 1.4 ||
        !earnEveryAmount.isFinite ||
        earnEveryAmount <= 0 ||
        !pointValue.isFinite ||
        pointValue <= 0) {
      throw ArgumentError('Preference values are invalid.');
    }
    themeMode = newThemeMode;
    fontScale = newFontScale;
    compactBillingLayout = compactBilling;
    loyaltyEnabled = newLoyaltyEnabled;
    loyaltyEarnEvery = earnEveryAmount;
    loyaltyPointValue = pointValue;
    await DBHelper.setSettings({
      'theme_mode': newThemeMode.name,
      'font_scale': newFontScale.toString(),
      'compact_billing_layout': compactBilling.toString(),
      'loyalty_enabled': newLoyaltyEnabled.toString(),
      'loyalty_earn_every': earnEveryAmount.toString(),
      'loyalty_point_value': pointValue.toString(),
    });
    notifyListeners();
  }

  Future<void> saveShopInfo({
    required String name,
    required String address,
    required String phone,
    required String footer,
    required int paperSizeMm,
  }) async {
    shopName = name.trim().isEmpty ? 'MY SHOP' : name.trim();
    shopAddress = address.trim();
    shopPhone = phone.trim();
    footerNote = footer.trim();
    paperMm = paperSizeMm == 80 ? 80 : 58;

    await DBHelper.setSetting('shop_name', shopName);
    await DBHelper.setSetting('shop_address', shopAddress);
    await DBHelper.setSetting('shop_phone', shopPhone);
    await DBHelper.setSetting('footer_note', footerNote);
    await DBHelper.setSetting('paper_mm', paperMm.toString());
    notifyListeners();
  }

  Future<bool> connectPrinter(String name, String mac) async {
    final ok = await PrinterService.connect(mac);
    isPrinterConnected = ok;
    if (ok) {
      savedPrinterName = name;
      savedPrinterMac = mac;
      await DBHelper.setSetting('printer_name', name);
      await DBHelper.setSetting('printer_mac', mac);
    }
    notifyListeners();
    return ok;
  }

  Future<void> disconnectPrinter() async {
    await PrinterService.disconnect();
    isPrinterConnected = false;
    notifyListeners();
  }

  Future<void> refreshConnectionStatus() async {
    isPrinterConnected = await PrinterService.isConnected();
    notifyListeners();
  }
}
