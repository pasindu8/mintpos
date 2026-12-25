import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:path/path.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:sqflite/sqflite.dart' as plain;
import 'package:sqflite_sqlcipher/sqflite.dart';

import '../models/product.dart';
import '../models/customer.dart';
import '../models/expense_record.dart';
import '../models/supplier.dart';

class DBHelper {
  static const FlutterSecureStorage _secureStorage = FlutterSecureStorage();
  static const _databaseKeyName = 'shop_pos_sqlcipher_key';
  static const _encryptionReadyKey = 'shop_pos_sqlcipher_ready';
  static Database? _db;
  static Future<Database>? _opening;

  static Future<Database> get database async {
    if (_db != null) return _db!;
    final opening = _opening ??= _openDatabase();
    try {
      return await opening;
    } catch (_) {
      _opening = null;
      rethrow;
    }
  }

  static Future<Database> _openDatabase() async {
    final dbPath = join(await getDatabasesPath(), 'shop_pos_offline.db');
    final password = await _loadOrCreateDatabasePassword();
    await _prepareEncryptedDatabase(dbPath, password);
    _db = await openDatabase(
      dbPath,
      version: 3,
      password: password,
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE products (
            barcode TEXT PRIMARY KEY,
            name TEXT NOT NULL,
            price REAL NOT NULL CHECK(price >= 0),
            cost_price REAL NOT NULL DEFAULT 0 CHECK(cost_price >= 0),
            stock INTEGER NOT NULL DEFAULT 0 CHECK(stock >= 0),
            min_stock INTEGER NOT NULL DEFAULT 5 CHECK(min_stock >= 0),
            expiry_date TEXT
          )
        ''');
        await db.execute('''
          CREATE TABLE bills (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            date_iso TEXT NOT NULL,
            subtotal REAL NOT NULL,
            discount REAL NOT NULL DEFAULT 0,
            total REAL NOT NULL,
            cash_received REAL NOT NULL DEFAULT 0,
            balance REAL NOT NULL DEFAULT 0,
            items_json TEXT NOT NULL,
            payment_details_json TEXT NOT NULL DEFAULT '[]',
            gross_profit REAL NOT NULL DEFAULT 0,
            returned_total REAL NOT NULL DEFAULT 0,
            customer_id INTEGER,
            points_earned INTEGER NOT NULL DEFAULT 0,
            points_redeemed INTEGER NOT NULL DEFAULT 0,
            loyalty_discount REAL NOT NULL DEFAULT 0
          )
        ''');
        await db.execute('''
          CREATE TABLE settings (
            key TEXT PRIMARY KEY,
            value TEXT NOT NULL
          )
        ''');
        await _createPhaseOneTables(db);
        await _createPhaseTwoTables(db);
      },
      onUpgrade: (db, oldVersion, newVersion) async {
        if (oldVersion < 2) {
          await db.execute(
            'ALTER TABLE products ADD COLUMN cost_price REAL NOT NULL DEFAULT 0',
          );
          await db.execute(
            'ALTER TABLE products ADD COLUMN min_stock INTEGER NOT NULL DEFAULT 5',
          );
          await db.execute('ALTER TABLE products ADD COLUMN expiry_date TEXT');
          await db.execute(
            "ALTER TABLE bills ADD COLUMN payment_details_json TEXT NOT NULL DEFAULT '[]'",
          );
          await db.execute(
            'ALTER TABLE bills ADD COLUMN gross_profit REAL NOT NULL DEFAULT 0',
          );
          await db.execute(
            'ALTER TABLE bills ADD COLUMN returned_total REAL NOT NULL DEFAULT 0',
          );
          await _createPhaseOneTables(db);
        }
        if (oldVersion < 3) {
          await db.execute('ALTER TABLE bills ADD COLUMN customer_id INTEGER');
          await db.execute(
            'ALTER TABLE bills ADD COLUMN points_earned INTEGER NOT NULL DEFAULT 0',
          );
          await db.execute(
            'ALTER TABLE bills ADD COLUMN points_redeemed INTEGER NOT NULL DEFAULT 0',
          );
          await db.execute(
            'ALTER TABLE bills ADD COLUMN loyalty_discount REAL NOT NULL DEFAULT 0',
          );
          if (oldVersion >= 2) {
            await db.execute(
              'ALTER TABLE auth_users ADD COLUMN cloud_user_id TEXT',
            );
            await db.execute(
              'ALTER TABLE sales_returns ADD COLUMN points_reversed INTEGER NOT NULL DEFAULT 0',
            );
            await db.execute(
              'ALTER TABLE sales_returns ADD COLUMN points_restored INTEGER NOT NULL DEFAULT 0',
            );
          }
          await _createPhaseTwoTables(db);
        }
      },
    );
    await _secureStorage.write(key: _encryptionReadyKey, value: 'true');
    return _db!;
  }

  static Future<String> _loadOrCreateDatabasePassword() async {
    final saved = await _secureStorage.read(key: _databaseKeyName);
    if (saved != null && saved.isNotEmpty) {
      return saved;
    }
    if (await _secureStorage.read(key: _encryptionReadyKey) == 'true') {
      throw StateError(
        'The SQLCipher key is missing from secure storage. '
        'The encrypted database was left untouched.',
      );
    }
    final bytes = List<int>.generate(32, (_) => Random.secure().nextInt(256));
    final generated = base64UrlEncode(bytes);
    await _secureStorage.write(key: _databaseKeyName, value: generated);
    return generated;
  }

  static Future<void> _prepareEncryptedDatabase(
    String dbPath,
    String password,
  ) async {
    final databaseFile = File(dbPath);
    final legacyFile = File('$dbPath.plaintext-backup');
    final temporaryFile = File('$dbPath.encrypted-temp');

    if (!await databaseFile.exists()) {
      if (await legacyFile.exists()) {
        if (await temporaryFile.exists() &&
            await _isValidEncryptedDatabase(temporaryFile.path, password)) {
          await temporaryFile.rename(dbPath);
        } else {
          await legacyFile.rename(dbPath);
        }
      } else {
        return;
      }
    }

    if (await _isValidEncryptedDatabase(dbPath, password)) {
      if (await legacyFile.exists()) await legacyFile.delete();
      await _secureStorage.write(key: _encryptionReadyKey, value: 'true');
      return;
    }

    if (await legacyFile.exists()) {
      throw StateError(
        'An earlier database encryption attempt needs recovery. '
        'The original database has been preserved at ${legacyFile.path}.',
      );
    }

    if (await temporaryFile.exists()) await temporaryFile.delete();
    final source = await plain.openDatabase(dbPath);
    Database? encrypted;
    try {
      await source.rawQuery('PRAGMA wal_checkpoint(FULL)');
      encrypted = await openDatabase(
        temporaryFile.path,
        password: password,
        version: 1,
        onCreate: (db, version) async {},
      );
      await _copyDatabaseContents(source, encrypted);
      await encrypted.execute(
        'PRAGMA user_version = ${await source.getVersion()}',
      );
      final integrity = await encrypted.rawQuery('PRAGMA integrity_check');
      if (integrity.isEmpty || integrity.first.values.first != 'ok') {
        throw StateError('Encrypted database integrity check failed.');
      }
      await encrypted.close();
      encrypted = null;
      await source.close();

      await databaseFile.rename(legacyFile.path);
      try {
        await temporaryFile.rename(dbPath);
      } catch (_) {
        await legacyFile.rename(dbPath);
        rethrow;
      }
      if (!await _isValidEncryptedDatabase(dbPath, password)) {
        await File(dbPath).delete();
        await legacyFile.rename(dbPath);
        throw StateError('Could not verify the encrypted database.');
      }
      await legacyFile.delete();
      await _secureStorage.write(key: _encryptionReadyKey, value: 'true');
    } catch (_) {
      if (encrypted != null) await encrypted.close();
      if (source.isOpen) await source.close();
      rethrow;
    }
  }

  static Future<bool> _isValidEncryptedDatabase(
    String path,
    String password,
  ) async {
    Database? candidate;
    try {
      candidate = await openReadOnlyDatabase(path, password: password);
      final integrity = await candidate.rawQuery('PRAGMA integrity_check');
      return integrity.isNotEmpty && integrity.first.values.first == 'ok';
    } on Exception {
      return false;
    } finally {
      await candidate?.close();
    }
  }

  static Future<void> _copyDatabaseContents(
    plain.Database source,
    Database target,
  ) async {
    final tableSchemas = await source.rawQuery(
      "SELECT name, sql FROM sqlite_master WHERE type = 'table' AND name NOT LIKE 'sqlite_%' AND sql IS NOT NULL ORDER BY name",
    );
    for (final schema in tableSchemas) {
      await target.execute(schema['sql'] as String);
    }
    await target.transaction((txn) async {
      for (final schema in tableSchemas) {
        final table = schema['name'] as String;
        final rows = await source.query(table);
        for (final row in rows) {
          await txn.insert(table, row);
        }
      }
    });
    final otherSchemas = await source.rawQuery(
      "SELECT sql FROM sqlite_master WHERE type IN ('index', 'trigger', 'view') AND sql IS NOT NULL ORDER BY type, name",
    );
    for (final schema in otherSchemas) {
      await target.execute(schema['sql'] as String);
    }
  }

  static Future<void> _createPhaseOneTables(DatabaseExecutor db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS auth_users (
        id INTEGER PRIMARY KEY CHECK(id = 1),
        owner_name TEXT NOT NULL,
        username TEXT NOT NULL UNIQUE,
        password_salt TEXT NOT NULL,
        password_hash TEXT NOT NULL,
        cloud_user_id TEXT
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS stock_movements (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        barcode TEXT NOT NULL,
        movement_type TEXT NOT NULL,
        quantity INTEGER NOT NULL CHECK(quantity > 0),
        note TEXT NOT NULL DEFAULT '',
        date_iso TEXT NOT NULL,
        FOREIGN KEY(barcode) REFERENCES products(barcode)
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS held_bills (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL,
        items_json TEXT NOT NULL,
        discount REAL NOT NULL DEFAULT 0,
        date_iso TEXT NOT NULL
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS sales_returns (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        bill_id INTEGER NOT NULL,
        items_json TEXT NOT NULL,
        refund_total REAL NOT NULL,
        date_iso TEXT NOT NULL,
        points_reversed INTEGER NOT NULL DEFAULT 0,
        points_restored INTEGER NOT NULL DEFAULT 0,
        FOREIGN KEY(bill_id) REFERENCES bills(id)
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS audit_logs (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        actor TEXT NOT NULL,
        action TEXT NOT NULL,
        entity TEXT NOT NULL,
        entity_id TEXT NOT NULL,
        details_json TEXT NOT NULL,
        date_iso TEXT NOT NULL
      )
    ''');
  }

  static Future<void> _createPhaseTwoTables(DatabaseExecutor db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS customers (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL,
        phone TEXT NOT NULL DEFAULT '',
        points INTEGER NOT NULL DEFAULT 0 CHECK(points >= 0),
        created_at TEXT NOT NULL
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS suppliers (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL,
        phone TEXT NOT NULL DEFAULT '',
        address TEXT NOT NULL DEFAULT '',
        created_at TEXT NOT NULL
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS supplier_products (
        supplier_id INTEGER NOT NULL,
        barcode TEXT NOT NULL,
        cost_price REAL NOT NULL CHECK(cost_price >= 0),
        PRIMARY KEY(supplier_id, barcode),
        FOREIGN KEY(supplier_id) REFERENCES suppliers(id),
        FOREIGN KEY(barcode) REFERENCES products(barcode)
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS expenses (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        category TEXT NOT NULL,
        amount REAL NOT NULL CHECK(amount > 0),
        note TEXT NOT NULL DEFAULT '',
        date_iso TEXT NOT NULL
      )
    ''');
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_bills_date ON bills(date_iso)',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_expenses_date ON expenses(date_iso)',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_customers_phone ON customers(phone)',
    );
  }

  static void _validateProduct(Product product) {
    if (product.barcode.trim().isEmpty) {
      throw ArgumentError('Barcode is required.');
    }
    if (product.barcode.trim().length > 128 ||
        product.barcode.contains(RegExp(r'[\x00-\x1F\x7F]'))) {
      throw ArgumentError('Barcode format is invalid.');
    }
    if (product.name.trim().isEmpty) {
      throw ArgumentError('Product name is required.');
    }
    if (!product.price.isFinite || product.price < 0) {
      throw ArgumentError('Selling price must be zero or greater.');
    }
    if (!product.costPrice.isFinite || product.costPrice < 0) {
      throw ArgumentError('Cost price must be zero or greater.');
    }
    if (product.stock < 0 || product.minStock < 0) {
      throw ArgumentError('Stock quantities cannot be negative.');
    }
    if (product.expiryDate != null &&
        DateTime.tryParse(product.expiryDate!) == null) {
      throw ArgumentError('Expiry date is invalid.');
    }
  }

  static Future<void> upsertProduct(Product product, {String? actor}) async {
    _validateProduct(product);
    final db = await database;
    await db.transaction((txn) async {
      final previous = await txn.query(
        'products',
        where: 'barcode = ?',
        whereArgs: [product.barcode.trim()],
        limit: 1,
      );
      final normalized = product.copyWith(barcode: product.barcode.trim());
      await txn.insert(
        'products',
        normalized.toMap(),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
      if (previous.isEmpty && product.stock > 0) {
        await txn.insert('stock_movements', {
          'barcode': normalized.barcode,
          'movement_type': 'initial',
          'quantity': product.stock,
          'note': 'Initial stock',
          'date_iso': DateTime.now().toIso8601String(),
        });
      }
      await _writeAudit(
        txn,
        actor: actor,
        action: previous.isEmpty ? 'product.created' : 'product.updated',
        entity: 'product',
        entityId: normalized.barcode,
        details: {'before': previous.firstOrNull, 'after': normalized.toMap()},
      );
    });
  }

  static Future<void> deleteProduct(String barcode) async {
    final db = await database;
    await db.transaction((txn) async {
      final movements = await txn.query(
        'stock_movements',
        where: 'barcode = ?',
        whereArgs: [barcode],
      );
      final bills = await txn.query('bills', columns: ['items_json']);
      final appearsOnBill = bills.any((bill) {
        final items = jsonDecode(bill['items_json'] as String) as List;
        return items.any((raw) => (raw as Map)['barcode'] == barcode);
      });
      if (movements.isNotEmpty || appearsOnBill) {
        throw StateError(
          'Products with stock or sales history cannot be deleted.',
        );
      }
      await txn.delete('products', where: 'barcode = ?', whereArgs: [barcode]);
      await _writeAudit(
        txn,
        actor: null,
        action: 'product.deleted',
        entity: 'product',
        entityId: barcode,
        details: const {},
      );
    });
  }

  static Future<void> adjustStock({
    required String barcode,
    required int change,
    required String type,
    String note = '',
    String? actor,
  }) async {
    if (change == 0) throw ArgumentError('Stock adjustment cannot be zero.');
    if (type != 'stock_in' && type != 'stock_out') {
      throw ArgumentError('Invalid stock movement type.');
    }
    if ((type == 'stock_in' && change < 0) ||
        (type == 'stock_out' && change > 0)) {
      throw ArgumentError('Stock change does not match movement type.');
    }
    final db = await database;
    await db.transaction((txn) async {
      final rows = await txn.query(
        'products',
        columns: ['stock'],
        where: 'barcode = ?',
        whereArgs: [barcode],
        limit: 1,
      );
      if (rows.isEmpty) throw StateError('Product not found.');
      final current = (rows.first['stock'] as num).toInt();
      final updated = current + change;
      if (updated < 0) throw StateError('Stock cannot become negative.');
      await txn.update(
        'products',
        {'stock': updated},
        where: 'barcode = ?',
        whereArgs: [barcode],
      );
      await txn.insert('stock_movements', {
        'barcode': barcode,
        'movement_type': type,
        'quantity': change.abs(),
        'note': note.trim(),
        'date_iso': DateTime.now().toIso8601String(),
      });
      await _writeAudit(
        txn,
        actor: actor,
        action: 'stock.adjusted',
        entity: 'product',
        entityId: barcode,
        details: {'before': current, 'after': updated, 'note': note.trim()},
      );
    });
  }

  static Future<Product?> getProductByBarcode(String barcode) async {
    final db = await database;
    final rows = await db.query(
      'products',
      where: 'barcode = ?',
      whereArgs: [barcode.trim()],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return Product.fromMap(rows.first);
  }

  static Future<List<Product>> getAllProducts({String query = ''}) async {
    final db = await database;
    final trimmed = query.trim();
    final rows = await db.query(
      'products',
      where: trimmed.isEmpty ? null : 'name LIKE ? OR barcode LIKE ?',
      whereArgs: trimmed.isEmpty ? null : ['%$trimmed%', '%$trimmed%'],
      orderBy: 'name ASC',
    );
    return rows.map(Product.fromMap).toList();
  }

  static Future<List<Product>> getLowStockProducts() async {
    final db = await database;
    final rows = await db.query(
      'products',
      where: 'stock <= min_stock',
      orderBy: 'stock ASC, name ASC',
    );
    return rows.map(Product.fromMap).toList();
  }

  static Future<List<Product>> getExpiringProducts({
    int withinDays = 30,
  }) async {
    if (withinDays < 0) throw ArgumentError('Days cannot be negative.');
    final db = await database;
    final cutoff = DateTime.now().add(Duration(days: withinDays));
    final rows = await db.query(
      'products',
      where: 'expiry_date IS NOT NULL AND expiry_date <= ?',
      whereArgs: [cutoff.toIso8601String().substring(0, 10)],
      orderBy: 'expiry_date ASC',
    );
    return rows.map(Product.fromMap).toList();
  }

  static Future<List<Map<String, Object?>>> getStockMovements({
    String? barcode,
  }) async {
    final db = await database;
    return db.query(
      'stock_movements',
      where: barcode == null ? null : 'barcode = ?',
      whereArgs: barcode == null ? null : [barcode],
      orderBy: 'id DESC',
    );
  }

  static Future<List<Customer>> getCustomers({String query = ''}) async {
    final db = await database;
    final trimmed = query.trim();
    final rows = await db.query(
      'customers',
      where: trimmed.isEmpty ? null : 'name LIKE ? OR phone LIKE ?',
      whereArgs: trimmed.isEmpty ? null : ['%$trimmed%', '%$trimmed%'],
      orderBy: 'name COLLATE NOCASE ASC',
    );
    return rows.map(Customer.fromMap).toList();
  }

  static Future<int> saveCustomer(Customer customer) async {
    if (customer.name.trim().isEmpty || customer.points < 0) {
      throw ArgumentError('Customer name and points are invalid.');
    }
    final db = await database;
    return db.transaction((txn) async {
      final values = customer.toMap()
        ..remove('id')
        ..['created_at'] = DateTime.now().toIso8601String();
      late final int id;
      if (customer.id == null) {
        id = await txn.insert('customers', values);
      } else {
        final existing = await txn.query(
          'customers',
          where: 'id = ?',
          whereArgs: [customer.id],
          limit: 1,
        );
        if (existing.isEmpty) throw StateError('Customer not found.');
        values.remove('created_at');
        await txn.update(
          'customers',
          values,
          where: 'id = ?',
          whereArgs: [customer.id],
        );
        id = customer.id!;
      }
      await _writeAudit(
        txn,
        actor: null,
        action: customer.id == null ? 'customer.created' : 'customer.updated',
        entity: 'customer',
        entityId: '$id',
        details: values,
      );
      return id;
    });
  }

  static Future<void> deleteCustomer(int id) async {
    final db = await database;
    await db.transaction((txn) async {
      final bills = await txn.query(
        'bills',
        columns: ['id'],
        where: 'customer_id = ?',
        whereArgs: [id],
        limit: 1,
      );
      if (bills.isNotEmpty) {
        throw StateError('Customers linked to bills cannot be deleted.');
      }
      await txn.delete('customers', where: 'id = ?', whereArgs: [id]);
      await _writeAudit(
        txn,
        actor: null,
        action: 'customer.deleted',
        entity: 'customer',
        entityId: '$id',
        details: const {},
      );
    });
  }

  static Future<List<Supplier>> getSuppliers() async {
    final db = await database;
    final rows = await db.query('suppliers', orderBy: 'name COLLATE NOCASE');
    return rows.map(Supplier.fromMap).toList();
  }

  static Future<int> saveSupplier(Supplier supplier) async {
    if (supplier.name.trim().isEmpty) {
      throw ArgumentError('Supplier name is required.');
    }
    final db = await database;
    return db.transaction((txn) async {
      final values = supplier.toMap()
        ..remove('id')
        ..['created_at'] = DateTime.now().toIso8601String();
      late final int id;
      if (supplier.id == null) {
        id = await txn.insert('suppliers', values);
      } else {
        values.remove('created_at');
        final changed = await txn.update(
          'suppliers',
          values,
          where: 'id = ?',
          whereArgs: [supplier.id],
        );
        if (changed == 0) throw StateError('Supplier not found.');
        id = supplier.id!;
      }
      await _writeAudit(
        txn,
        actor: null,
        action: supplier.id == null ? 'supplier.created' : 'supplier.updated',
        entity: 'supplier',
        entityId: '$id',
        details: values,
      );
      return id;
    });
  }

  static Future<void> recordSupplierPurchase({
    required int supplierId,
    required String barcode,
    required int quantity,
    required double unitCost,
    String note = '',
  }) async {
    if (quantity <= 0 || !unitCost.isFinite || unitCost < 0) {
      throw ArgumentError('Purchase quantity or cost is invalid.');
    }
    final db = await database;
    await db.transaction((txn) async {
      final supplier = await txn.query(
        'suppliers',
        columns: ['id'],
        where: 'id = ?',
        whereArgs: [supplierId],
        limit: 1,
      );
      final products = await txn.query(
        'products',
        columns: ['stock', 'cost_price'],
        where: 'barcode = ?',
        whereArgs: [barcode],
        limit: 1,
      );
      if (supplier.isEmpty || products.isEmpty) {
        throw StateError('Supplier or product was not found.');
      }
      final oldStock = (products.first['stock'] as num).toInt();
      await txn.rawUpdate(
        'UPDATE products SET stock = stock + ?, cost_price = ? WHERE barcode = ?',
        [quantity, unitCost, barcode],
      );
      await txn.insert('supplier_products', {
        'supplier_id': supplierId,
        'barcode': barcode,
        'cost_price': unitCost,
      }, conflictAlgorithm: ConflictAlgorithm.replace);
      final now = DateTime.now().toIso8601String();
      await txn.insert('stock_movements', {
        'barcode': barcode,
        'movement_type': 'purchase',
        'quantity': quantity,
        'note': note.trim().isEmpty
            ? 'Supplier #$supplierId purchase'
            : note.trim(),
        'date_iso': now,
      });
      await _writeAudit(
        txn,
        actor: null,
        action: 'supplier.purchase_received',
        entity: 'product',
        entityId: barcode,
        details: {
          'supplierId': supplierId,
          'quantity': quantity,
          'oldStock': oldStock,
          'newStock': oldStock + quantity,
          'unitCost': unitCost,
        },
      );
    });
  }

  static Future<int> saveExpense(ExpenseRecord expense) async {
    if (expense.category.trim().isEmpty ||
        !expense.amount.isFinite ||
        expense.amount <= 0 ||
        DateTime.tryParse(expense.dateIso) == null) {
      throw ArgumentError('Expense details are invalid.');
    }
    final db = await database;
    return db.transaction((txn) async {
      final id = await txn.insert('expenses', {
        'category': expense.category.trim(),
        'amount': expense.amount,
        'note': expense.note.trim(),
        'date_iso': expense.dateIso,
      });
      await _writeAudit(
        txn,
        actor: null,
        action: 'expense.created',
        entity: 'expense',
        entityId: '$id',
        details: expense.toMap(),
      );
      return id;
    });
  }

  static Future<List<ExpenseRecord>> getExpenses({
    DateTime? from,
    DateTime? to,
  }) async {
    final db = await database;
    final filters = <String>[];
    final args = <Object?>[];
    if (from != null) {
      filters.add('date_iso >= ?');
      args.add(from.toIso8601String().substring(0, 10));
    }
    if (to != null) {
      filters.add('date_iso < ?');
      args.add(
        to.add(const Duration(days: 1)).toIso8601String().substring(0, 10),
      );
    }
    final rows = await db.query(
      'expenses',
      where: filters.isEmpty ? null : filters.join(' AND '),
      whereArgs: filters.isEmpty ? null : args,
      orderBy: 'date_iso DESC',
    );
    return rows.map(ExpenseRecord.fromMap).toList();
  }

  static Future<void> deleteExpense(int id) async {
    final db = await database;
    await db.transaction((txn) async {
      await txn.delete('expenses', where: 'id = ?', whereArgs: [id]);
      await _writeAudit(
        txn,
        actor: null,
        action: 'expense.deleted',
        entity: 'expense',
        entityId: '$id',
        details: const {},
      );
    });
  }

  static Future<Map<String, num>> getFinancialSummary({
    required DateTime from,
    required DateTime to,
  }) async {
    if (to.isBefore(from)) throw ArgumentError('Report range is invalid.');
    final db = await database;
    final start = from.toIso8601String().substring(0, 10);
    final end = to
        .add(const Duration(days: 1))
        .toIso8601String()
        .substring(0, 10);
    final billRows = await db.rawQuery(
      'SELECT COUNT(*) AS count, COALESCE(SUM(total - returned_total), 0) AS sales, COALESCE(SUM(gross_profit), 0) AS gross_profit FROM bills WHERE date_iso >= ? AND date_iso < ?',
      [start, end],
    );
    final expenseRows = await db.rawQuery(
      'SELECT COALESCE(SUM(amount), 0) AS expenses FROM expenses WHERE date_iso >= ? AND date_iso < ?',
      [start, end],
    );
    final bill = billRows.first;
    final sales = (bill['sales'] as num).toDouble();
    final grossProfit = (bill['gross_profit'] as num).toDouble();
    final expenses = (expenseRows.first['expenses'] as num).toDouble();
    return {
      'count': (bill['count'] as num).toInt(),
      'sales': sales,
      'gross_profit': grossProfit,
      'expenses': expenses,
      'net_profit': grossProfit - expenses,
    };
  }

  static Future<List<Map<String, Object?>>> getProductSalesReport({
    required DateTime from,
    required DateTime to,
  }) async {
    if (to.isBefore(from)) throw ArgumentError('Report range is invalid.');
    final db = await database;
    final start = from.toIso8601String().substring(0, 10);
    final end = to
        .add(const Duration(days: 1))
        .toIso8601String()
        .substring(0, 10);
    final bills = await db.query(
      'bills',
      columns: ['id', 'items_json'],
      where: 'date_iso >= ? AND date_iso < ?',
      whereArgs: [start, end],
    );
    final sales = <String, Map<String, Object?>>{};
    for (final bill in bills) {
      final items = jsonDecode(bill['items_json'] as String) as List;
      for (final raw in items) {
        final item = Map<String, dynamic>.from(raw as Map);
        final barcode = item['barcode'] as String;
        final quantity = (item['qty'] as num).toInt();
        final record = sales.putIfAbsent(
          barcode,
          () => {
            'barcode': barcode,
            'name': item['name'] as String,
            'quantity': 0,
            'sales': 0.0,
          },
        );
        record['quantity'] = (record['quantity'] as int) + quantity;
        record['sales'] =
            (record['sales'] as double) +
            (item['price'] as num).toDouble() * quantity;
      }
    }
    final billIds = bills.map((bill) => bill['id']).toList();
    if (billIds.isNotEmpty) {
      final returns = await db.query(
        'sales_returns',
        columns: ['items_json'],
        where: 'bill_id IN (${List.filled(billIds.length, '?').join(',')})',
        whereArgs: billIds,
      );
      for (final record in returns) {
        final items = jsonDecode(record['items_json'] as String) as List;
        for (final raw in items) {
          final item = Map<String, dynamic>.from(raw as Map);
          final sale = sales[item['barcode'] as String];
          if (sale == null) continue;
          final quantity = (item['qty'] as num).toInt();
          sale['quantity'] = (sale['quantity'] as int) - quantity;
          sale['sales'] =
              (sale['sales'] as double) -
              (item['price'] as num).toDouble() * quantity;
        }
      }
    }
    return sales.values.where((row) => row['quantity'] as int > 0).toList()
      ..sort((a, b) => (b['quantity'] as int).compareTo(a['quantity'] as int));
  }

  static Future<List<Map<String, Object?>>> getDailySales({
    int days = 7,
  }) async {
    if (days < 1 || days > 366) {
      throw ArgumentError('Daily report range must be between 1 and 366.');
    }
    final db = await database;
    final today = DateTime.now();
    final start = DateTime(
      today.year,
      today.month,
      today.day,
    ).subtract(Duration(days: days - 1));
    final end = DateTime(
      today.year,
      today.month,
      today.day,
    ).add(const Duration(days: 1));
    final rows = await db.rawQuery(
      'SELECT substr(date_iso, 1, 10) AS day, COALESCE(SUM(total - returned_total), 0) AS sales FROM bills WHERE date_iso >= ? AND date_iso < ? GROUP BY substr(date_iso, 1, 10)',
      [start.toIso8601String(), end.toIso8601String()],
    );
    final sales = {
      for (final row in rows)
        row['day'] as String: (row['sales'] as num).toDouble(),
    };
    return List.generate(days, (index) {
      final date = start.add(Duration(days: index));
      final key = date.toIso8601String().substring(0, 10);
      return {'day': key, 'sales': sales[key] ?? 0.0};
    });
  }

  static Future<int> saveBillAndUpdateStock({
    required List<CartItem> items,
    required double subtotal,
    required double discount,
    required double total,
    required double cashReceived,
    required double balance,
    required List<PaymentEntry> payments,
    int? customerId,
    int pointsEarned = 0,
    int pointsRedeemed = 0,
    double loyaltyDiscount = 0,
  }) async {
    if (items.isEmpty) throw ArgumentError('Cannot save an empty bill.');
    if (!subtotal.isFinite ||
        !discount.isFinite ||
        !total.isFinite ||
        discount < 0 ||
        discount > subtotal ||
        total < 0 ||
        (subtotal - discount - total).abs() > 0.01) {
      throw ArgumentError('Bill totals are invalid.');
    }
    if (pointsEarned < 0 ||
        pointsRedeemed < 0 ||
        !loyaltyDiscount.isFinite ||
        loyaltyDiscount < 0 ||
        loyaltyDiscount > discount) {
      throw ArgumentError('Loyalty values are invalid.');
    }
    if (payments.isEmpty ||
        payments.any(
          (payment) =>
              payment.amount <= 0 ||
              !payment.amount.isFinite ||
              !{
                'Cash',
                'Card',
                'Bank Transfer',
                'QR Payment',
              }.contains(payment.method),
        ) ||
        (payments.fold<double>(0, (sum, p) => sum + p.amount) - total).abs() >
            0.01) {
      throw ArgumentError('Payment amounts must equal the bill total.');
    }
    if (!cashReceived.isFinite ||
        cashReceived < 0 ||
        !balance.isFinite ||
        balance < 0) {
      throw ArgumentError('Cash received and change must be valid amounts.');
    }
    final cashAllocated = payments
        .where((payment) => payment.method == 'Cash')
        .fold<double>(0, (sum, payment) => sum + payment.amount);
    final expectedBalance = cashReceived > cashAllocated
        ? cashReceived - cashAllocated
        : 0.0;
    if (cashReceived < cashAllocated ||
        (expectedBalance - balance).abs() > 0.01) {
      throw ArgumentError('Cash and change amounts are inconsistent.');
    }
    final db = await database;
    final nowIso = DateTime.now().toIso8601String();
    final itemsJson = jsonEncode(items.map((item) => item.toJson()).toList());
    final paymentJson = jsonEncode(
      payments.map((entry) => entry.toMap()).toList(),
    );

    return db.transaction((txn) async {
      final settingsRows = await txn.query('settings');
      final settings = {
        for (final row in settingsRows)
          row['key'] as String: row['value'] as String,
      };
      final loyaltyEnabled =
          settings['loyalty_enabled']?.toLowerCase() != 'false';
      final earnEvery =
          double.tryParse(settings['loyalty_earn_every'] ?? '') ?? 100;
      final pointValue =
          double.tryParse(settings['loyalty_point_value'] ?? '') ?? 1;
      if (!earnEvery.isFinite ||
          earnEvery <= 0 ||
          !pointValue.isFinite ||
          pointValue <= 0) {
        throw StateError('Loyalty settings are invalid.');
      }
      var customerPoints = 0;
      if (customerId != null) {
        final customerRows = await txn.query(
          'customers',
          columns: ['points'],
          where: 'id = ?',
          whereArgs: [customerId],
          limit: 1,
        );
        if (customerRows.isEmpty) throw StateError('Customer not found.');
        customerPoints = (customerRows.first['points'] as num).toInt();
      }
      final expectedPointsEarned = loyaltyEnabled && customerId != null
          ? (total / earnEvery).floor()
          : 0;
      final expectedLoyaltyDiscount = loyaltyEnabled && customerId != null
          ? pointsRedeemed * pointValue
          : 0;
      if (pointsRedeemed > customerPoints ||
          (!loyaltyEnabled && (pointsEarned > 0 || pointsRedeemed > 0)) ||
          pointsEarned != expectedPointsEarned ||
          (loyaltyDiscount - expectedLoyaltyDiscount).abs() > 0.01 ||
          (customerId == null &&
              (pointsEarned > 0 ||
                  pointsRedeemed > 0 ||
                  loyaltyDiscount > 0))) {
        throw ArgumentError(
          'Customer loyalty values do not match the balance.',
        );
      }
      for (final item in items) {
        if (item.quantity <= 0 ||
            !item.product.price.isFinite ||
            item.product.price < 0 ||
            !item.product.costPrice.isFinite ||
            item.product.costPrice < 0) {
          throw ArgumentError('Bill item values are invalid.');
        }
        final rows = await txn.query(
          'products',
          columns: ['stock'],
          where: 'barcode = ?',
          whereArgs: [item.product.barcode],
          limit: 1,
        );
        if (rows.isEmpty ||
            (rows.first['stock'] as num).toInt() < item.quantity) {
          throw StateError('Insufficient stock for ${item.product.name}.');
        }
      }
      final profitBeforeDiscount = items.fold<double>(
        0,
        (sum, item) =>
            sum + (item.product.price - item.product.costPrice) * item.quantity,
      );
      final grossProfit = profitBeforeDiscount - discount;
      final billId = await txn.insert('bills', {
        'date_iso': nowIso,
        'subtotal': subtotal,
        'discount': discount,
        'total': total,
        'cash_received': cashReceived,
        'balance': balance,
        'items_json': itemsJson,
        'payment_details_json': paymentJson,
        'gross_profit': grossProfit,
        'customer_id': customerId,
        'points_earned': pointsEarned,
        'points_redeemed': pointsRedeemed,
        'loyalty_discount': loyaltyDiscount,
      });
      if (customerId != null) {
        await txn.update(
          'customers',
          {'points': customerPoints - pointsRedeemed + pointsEarned},
          where: 'id = ?',
          whereArgs: [customerId],
        );
      }
      for (final item in items) {
        await txn.rawUpdate(
          'UPDATE products SET stock = stock - ? WHERE barcode = ?',
          [item.quantity, item.product.barcode],
        );
        await txn.insert('stock_movements', {
          'barcode': item.product.barcode,
          'movement_type': 'sale',
          'quantity': item.quantity,
          'note': 'Bill #$billId',
          'date_iso': nowIso,
        });
      }
      await _writeAudit(
        txn,
        actor: null,
        action: 'bill.created',
        entity: 'bill',
        entityId: '$billId',
        details: {
          'total': total,
          'items': itemsJson,
          'customerId': customerId,
          'pointsEarned': pointsEarned,
          'pointsRedeemed': pointsRedeemed,
        },
      );
      return billId;
    });
  }

  static Future<int> processReturn({
    required int billId,
    required Map<String, int> quantities,
    String? actor,
  }) async {
    if (quantities.isEmpty || quantities.values.any((qty) => qty <= 0)) {
      throw ArgumentError('Select a positive return quantity.');
    }
    final db = await database;
    return db.transaction((txn) async {
      final bills = await txn.query(
        'bills',
        where: 'id = ?',
        whereArgs: [billId],
        limit: 1,
      );
      if (bills.isEmpty) throw StateError('Bill not found.');
      final bill = bills.first;
      final items = (jsonDecode(bill['items_json'] as String) as List)
          .map((item) => Map<String, dynamic>.from(item as Map))
          .toList();
      final returns = await txn.query(
        'sales_returns',
        columns: [
          'items_json',
          'refund_total',
          'points_reversed',
          'points_restored',
        ],
        where: 'bill_id = ?',
        whereArgs: [billId],
      );
      final alreadyReturned = <String, int>{};
      for (final record in returns) {
        final oldItems = jsonDecode(record['items_json'] as String) as List;
        for (final raw in oldItems) {
          final item = Map<String, dynamic>.from(raw as Map);
          final barcode = item['barcode'] as String;
          alreadyReturned[barcode] =
              (alreadyReturned[barcode] ?? 0) + (item['qty'] as int);
        }
      }
      var refund = 0.0;
      final returnedItems = <Map<String, dynamic>>[];
      for (final entry in quantities.entries) {
        final match = items.where((item) => item['barcode'] == entry.key);
        if (match.isEmpty) throw StateError('Item was not on this bill.');
        final original = match.first;
        final originalQty = (original['qty'] as num).toInt();
        if ((alreadyReturned[entry.key] ?? 0) + entry.value > originalQty) {
          throw StateError('Return quantity exceeds the amount purchased.');
        }
        final price = (original['price'] as num).toDouble();
        final cost = (original['costPrice'] as num?)?.toDouble() ?? 0;
        returnedItems.add({
          'barcode': entry.key,
          'name': original['name'],
          'price': price,
          'costPrice': cost,
          'qty': entry.value,
        });
      }
      final subtotal = (bill['subtotal'] as num).toDouble();
      final discount = (bill['discount'] as num).toDouble();
      final discountRatio = subtotal == 0 ? 0.0 : discount / subtotal;
      refund = returnedItems.fold<double>(
        0,
        (sum, item) =>
            sum +
            (item['price'] as double) *
                (item['qty'] as int) *
                (1 - discountRatio),
      );
      final returnedCost = returnedItems.fold<double>(
        0,
        (sum, item) =>
            sum + (item['costPrice'] as double) * (item['qty'] as int),
      );
      final returnedProfit = refund - returnedCost;
      final nowIso = DateTime.now().toIso8601String();
      final previousRefund = returns.fold<double>(
        0,
        (sum, record) => sum + (record['refund_total'] as num).toDouble(),
      );
      final total = (bill['total'] as num).toDouble();
      final returnedRatio = total <= 0
          ? 1.0
          : ((previousRefund + refund) / total).clamp(0.0, 1.0);
      final totalPointsReversed = returns.fold<int>(
        0,
        (sum, record) =>
            sum + ((record['points_reversed'] as num?)?.toInt() ?? 0),
      );
      final totalPointsRestored = returns.fold<int>(
        0,
        (sum, record) =>
            sum + ((record['points_restored'] as num?)?.toInt() ?? 0),
      );
      final pointsEarned = (bill['points_earned'] as num?)?.toInt() ?? 0;
      final pointsRedeemed = (bill['points_redeemed'] as num?)?.toInt() ?? 0;
      final pointsToReverse =
          (pointsEarned * returnedRatio).floor() - totalPointsReversed;
      final pointsToRestore =
          (pointsRedeemed * returnedRatio).floor() - totalPointsRestored;
      final returnId = await txn.insert('sales_returns', {
        'bill_id': billId,
        'items_json': jsonEncode(returnedItems),
        'refund_total': refund,
        'date_iso': nowIso,
        'points_reversed': pointsToReverse,
        'points_restored': pointsToRestore,
      });
      for (final entry in quantities.entries) {
        await txn.rawUpdate(
          'UPDATE products SET stock = stock + ? WHERE barcode = ?',
          [entry.value, entry.key],
        );
        await txn.insert('stock_movements', {
          'barcode': entry.key,
          'movement_type': 'return',
          'quantity': entry.value,
          'note': 'Return #$returnId for bill #$billId',
          'date_iso': nowIso,
        });
      }
      await txn.rawUpdate(
        'UPDATE bills SET returned_total = returned_total + ?, gross_profit = gross_profit - ? WHERE id = ?',
        [refund, returnedProfit, billId],
      );
      final customerId = (bill['customer_id'] as num?)?.toInt();
      if (customerId != null && (pointsToReverse > 0 || pointsToRestore > 0)) {
        await txn.rawUpdate(
          'UPDATE customers SET points = MAX(0, points - ? + ?) WHERE id = ?',
          [pointsToReverse, pointsToRestore, customerId],
        );
      }
      await _writeAudit(
        txn,
        actor: actor,
        action: 'bill.returned',
        entity: 'bill',
        entityId: '$billId',
        details: {'refund': refund, 'items': returnedItems},
      );
      return returnId;
    });
  }

  static Future<List<Map<String, dynamic>>> getReturnableItems(
    int billId,
  ) async {
    final db = await database;
    final bills = await db.query(
      'bills',
      where: 'id = ?',
      whereArgs: [billId],
      limit: 1,
    );
    if (bills.isEmpty) throw StateError('Bill not found.');
    final items = (jsonDecode(bills.first['items_json'] as String) as List)
        .map((item) => Map<String, dynamic>.from(item as Map))
        .toList();
    final returns = await db.query(
      'sales_returns',
      columns: ['items_json'],
      where: 'bill_id = ?',
      whereArgs: [billId],
    );
    final returned = <String, int>{};
    for (final record in returns) {
      final oldItems = jsonDecode(record['items_json'] as String) as List;
      for (final raw in oldItems) {
        final item = Map<String, dynamic>.from(raw as Map);
        final barcode = item['barcode'] as String;
        returned[barcode] =
            (returned[barcode] ?? 0) + (item['qty'] as num).toInt();
      }
    }
    return items
        .map((item) {
          final barcode = item['barcode'] as String;
          final purchased = (item['qty'] as num).toInt();
          return {
            ...item,
            'remainingQty': purchased - (returned[barcode] ?? 0),
          };
        })
        .where((item) => item['remainingQty'] as int > 0)
        .toList();
  }

  static Future<List<BillRecord>> getAllBills() async {
    final db = await database;
    final rows = await db.query('bills', orderBy: 'id DESC');
    return rows.map(BillRecord.fromMap).toList();
  }

  static Future<Map<String, num>> getTodaySummary() async {
    final db = await database;
    final todayPrefix = DateTime.now().toIso8601String().substring(0, 10);
    final rows = await db.rawQuery(
      'SELECT COUNT(*) as count, COALESCE(SUM(total - returned_total), 0) as sales, COALESCE(SUM(gross_profit), 0) as gross_profit FROM bills WHERE date_iso LIKE ?',
      ['$todayPrefix%'],
    );
    final row = rows.first;
    return {
      'count': (row['count'] as num?)?.toInt() ?? 0,
      'sales': (row['sales'] as num?)?.toDouble() ?? 0,
      'gross_profit': (row['gross_profit'] as num?)?.toDouble() ?? 0,
    };
  }

  static Future<int> saveHeldBill({
    required String name,
    required List<CartItem> items,
    required double discount,
  }) async {
    if (items.isEmpty) throw ArgumentError('Cannot hold an empty bill.');
    final subtotal = items.fold<double>(0, (sum, item) => sum + item.lineTotal);
    if (!discount.isFinite || discount < 0 || discount > subtotal) {
      throw ArgumentError('Discount is invalid.');
    }
    final db = await database;
    return db.insert('held_bills', {
      'name': name.trim().isEmpty ? 'Held bill' : name.trim(),
      'items_json': jsonEncode(items.map((item) => item.toJson()).toList()),
      'discount': discount,
      'date_iso': DateTime.now().toIso8601String(),
    });
  }

  static Future<List<Map<String, Object?>>> getHeldBills() async {
    final db = await database;
    return db.query('held_bills', orderBy: 'id DESC');
  }

  static Future<void> deleteHeldBill(int id) async {
    final db = await database;
    await db.delete('held_bills', where: 'id = ?', whereArgs: [id]);
  }

  static Future<Map<String, Object?>?> getAuthUser() async {
    final db = await database;
    final rows = await db.query('auth_users', where: 'id = 1', limit: 1);
    return rows.isEmpty ? null : rows.first;
  }

  static Future<void> createAuthUser({
    required String ownerName,
    required String username,
    required String salt,
    required String passwordHash,
    String? cloudUserId,
  }) async {
    final db = await database;
    await db.insert('auth_users', {
      'id': 1,
      'owner_name': ownerName.trim(),
      'username': username.trim().toLowerCase(),
      'password_salt': salt,
      'password_hash': passwordHash,
      'cloud_user_id': cloudUserId,
    });
    await setSetting('auth_session_active', 'true');
  }

  static Future<void> setCloudUserId(String cloudUserId) async {
    final db = await database;
    await db.update('auth_users', {
      'cloud_user_id': cloudUserId,
    }, where: 'id = 1');
  }

  static Future<Uint8List> createPortableBackup(String password) async {
    if (password.length < 8) {
      throw ArgumentError('Backup password must be at least 8 characters.');
    }
    final db = await database;
    final backupPath = join(
      await getDatabasesPath(),
      'shop_pos_portable_${DateTime.now().microsecondsSinceEpoch}.db',
    );
    try {
      await db.execute('ATTACH DATABASE ? AS portable KEY ?', [
        backupPath,
        password,
      ]);
      try {
        await db.rawQuery("SELECT sqlcipher_export('portable')");
        await db.execute('PRAGMA portable.user_version = 3');
      } finally {
        await db.execute('DETACH DATABASE portable');
      }
      final backup = File(backupPath);
      final readOnly = await openReadOnlyDatabase(
        backupPath,
        password: password,
      );
      try {
        final integrity = await readOnly.rawQuery('PRAGMA integrity_check');
        if (integrity.isEmpty || integrity.first.values.first != 'ok') {
          throw StateError('Portable backup integrity check failed.');
        }
      } finally {
        await readOnly.close();
      }
      return await backup.readAsBytes();
    } finally {
      final backup = File(backupPath);
      if (await backup.exists()) await backup.delete();
    }
  }

  static Future<void> restorePortableBackup(
    Uint8List bytes, {
    required String password,
  }) async {
    if (password.length < 8 || bytes.isEmpty) {
      throw ArgumentError('Backup password or file is invalid.');
    }
    if (bytes.length > 512 * 1024 * 1024) {
      throw ArgumentError('Backup file is larger than 512 MB.');
    }
    final dbPath = join(await getDatabasesPath(), 'shop_pos_offline.db');
    final portablePath = '$dbPath.restore-portable';
    final restoredPath = '$dbPath.restore-encrypted';
    final previousPath = '$dbPath.restore-previous';
    final portableFile = File(portablePath);
    final restoredFile = File(restoredPath);
    final previousFile = File(previousPath);
    var previousMoved = false;
    var restoredInstalled = false;
    try {
      for (final file in [portableFile, restoredFile]) {
        if (await file.exists()) await file.delete();
      }
      await portableFile.writeAsBytes(bytes, flush: true);

      Database? portable;
      try {
        portable = await openDatabase(portablePath, password: password);
        final integrity = await portable.rawQuery('PRAGMA integrity_check');
        if (integrity.isEmpty || integrity.first.values.first != 'ok') {
          throw StateError('Backup integrity check failed.');
        }
        if (await portable.getVersion() != 3) {
          throw StateError('This backup version is not supported.');
        }
        final devicePassword = await _loadOrCreateDatabasePassword();
        await portable.execute('ATTACH DATABASE ? AS restored KEY ?', [
          restoredPath,
          devicePassword,
        ]);
        try {
          await portable.rawQuery("SELECT sqlcipher_export('restored')");
          await portable.execute('PRAGMA restored.user_version = 3');
        } finally {
          await portable.execute('DETACH DATABASE restored');
        }
      } finally {
        await portable?.close();
      }
      final devicePassword = await _loadOrCreateDatabasePassword();
      if (!await _isValidEncryptedDatabase(restoredPath, devicePassword)) {
        throw StateError(
          'Restored database failed encryption/integrity checks.',
        );
      }

      final currentDb = _db;
      if (currentDb != null) await currentDb.close();
      _db = null;
      _opening = null;
      final currentFile = File(dbPath);
      if (await previousFile.exists()) await previousFile.delete();
      if (await currentFile.exists()) {
        await currentFile.rename(previousPath);
        previousMoved = true;
      }
      await restoredFile.rename(dbPath);
      restoredInstalled = true;
      if (!await _isValidEncryptedDatabase(dbPath, devicePassword)) {
        throw StateError('Restored database could not be verified.');
      }
      if (await previousFile.exists()) await previousFile.delete();
    } catch (_) {
      final currentFile = File(dbPath);
      if (restoredInstalled && await currentFile.exists()) {
        await currentFile.delete();
      }
      if (previousMoved && await previousFile.exists()) {
        await previousFile.rename(dbPath);
      }
      rethrow;
    } finally {
      if (await portableFile.exists()) await portableFile.delete();
      if (await restoredFile.exists()) await restoredFile.delete();
      if (!await File(dbPath).exists() && await previousFile.exists()) {
        await previousFile.rename(dbPath);
      }
    }
  }

  static Future<bool> hasActiveSession() async =>
      (await getAllSettings())['auth_session_active'] == 'true';

  static Future<void> setSessionActive(bool active) =>
      setSetting('auth_session_active', active ? 'true' : 'false');

  static Future<void> setSetting(String key, String value) async {
    final db = await database;
    await db.insert('settings', {
      'key': key,
      'value': value,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  static Future<void> setSettings(Map<String, String> values) async {
    final db = await database;
    await db.transaction((txn) async {
      final batch = txn.batch();
      for (final entry in values.entries) {
        batch.insert('settings', {
          'key': entry.key,
          'value': entry.value,
        }, conflictAlgorithm: ConflictAlgorithm.replace);
      }
      await batch.commit(noResult: true);
    });
  }

  static Future<Map<String, String>> getAllSettings() async {
    final db = await database;
    final rows = await db.query('settings');
    return {
      for (final row in rows) row['key'] as String: row['value'] as String,
    };
  }

  static Future<void> _writeAudit(
    DatabaseExecutor db, {
    required String? actor,
    required String action,
    required String entity,
    required String entityId,
    required Map<String, Object?> details,
  }) async {
    final account = actor == null
        ? await db.query(
            'auth_users',
            columns: ['username'],
            where: 'id = 1',
            limit: 1,
          )
        : const <Map<String, Object?>>[];
    await db.insert('audit_logs', {
      'actor':
          actor ??
          (account.isEmpty ? 'system' : account.first['username'] as String),
      'action': action,
      'entity': entity,
      'entity_id': entityId,
      'details_json': jsonEncode(details),
      'date_iso': DateTime.now().toIso8601String(),
    });
  }
}
