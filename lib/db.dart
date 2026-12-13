import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

class Account {
  final int id, balance;
  final String name, number, notes, createdAt;
  final bool archived;
  final String? archivedAt;
  Account.fromMap(Map<String, Object?> m)
      : id = m['id'] as int,
        name = m['name'] as String,
        number = (m['number'] as String?) ?? '',
        notes = (m['notes'] as String?) ?? '',
        createdAt = m['created_at'] as String,
        archived = (m['archived'] as int) == 1,
        archivedAt = m['archived_at'] as String?,
        balance = (m['balance'] as num?)?.toInt() ?? 0;
}

class Tx {
  final int id, accountId, amount;
  final String type, date, notes, accountName;
  Tx.fromMap(Map<String, Object?> m)
      : id = m['id'] as int,
        accountId = m['account_id'] as int,
        amount = m['amount'] as int,
        type = m['type'] as String,
        date = m['date'] as String,
        notes = (m['notes'] as String?) ?? '',
        accountName = (m['account_name'] as String?) ?? '';
  bool get isDeposit => type == 'deposit';
}

class Db {
  Db._();
  static final Db instance = Db._();
  Database? _db;
  static const dbVersion = 1;

  Future<Database> get db async {
    if (_db != null) return _db!;
    final dir = await getDatabasesPath();
    _db = await openDatabase(p.join(dir, 'smart_wallet.db'),
        version: dbVersion, onConfigure: (d) => d.execute('PRAGMA foreign_keys=ON'),
        onCreate: (d, v) async {
      await d.execute('''CREATE TABLE accounts(
        id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL,
        number TEXT NOT NULL DEFAULT '', notes TEXT NOT NULL DEFAULT '',
        archived INTEGER NOT NULL DEFAULT 0, archived_at TEXT,
        created_at TEXT NOT NULL)''');
      await d.execute('''CREATE TABLE transactions(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        account_id INTEGER NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
        type TEXT NOT NULL CHECK(type IN ('deposit','withdrawal')),
        amount INTEGER NOT NULL CHECK(amount>0), date TEXT NOT NULL,
        notes TEXT NOT NULL DEFAULT '', created_at TEXT NOT NULL)''');
      await d.execute('CREATE TABLE settings(key TEXT PRIMARY KEY, value TEXT NOT NULL)');
      await d.execute('CREATE TABLE app_metadata(key TEXT PRIMARY KEY, value TEXT NOT NULL)');
      await d.insert('app_metadata', {'key': 'db_version', 'value': '$dbVersion'});
      await d.insert('app_metadata', {'key': 'backup_version', 'value': '1'});
    });
    return _db!;
  }

  Future<Map<String, String>> settings() async {
    final d = await db;
    final rows = await d.query('settings');
    return {for (final r in rows) r['key'] as String: r['value'] as String};
  }

  Future<void> setSetting(String k, String v) async {
    final d = await db;
    await d.insert('settings', {'key': k, 'value': v},
        conflictAlgorithm: ConflictAlgorithm.replace);
  }

  static const _balance =
      "COALESCE((SELECT SUM(CASE WHEN t.type='deposit' THEN t.amount ELSE -t.amount END) FROM transactions t WHERE t.account_id=a.id),0) AS balance";

  Future<List<Account>> accounts(
      {bool archived = false, String query = '', bool alpha = true}) async {
    final d = await db;
    final q = '%$query%';
    final rows = await d.rawQuery(
        'SELECT a.*, $_balance FROM accounts a WHERE a.archived=? AND (a.name LIKE ? OR a.number LIKE ?) ORDER BY ${alpha ? 'a.name COLLATE NOCASE ASC' : 'a.id DESC'}',
        [archived ? 1 : 0, q, q]);
    return rows.map(Account.fromMap).toList();
  }

  Future<int> totalBalance() async {
    final d = await db;
    final r = await d.rawQuery('''SELECT COALESCE(SUM(CASE WHEN t.type='deposit'
      THEN t.amount ELSE -t.amount END),0) AS total FROM transactions t
      JOIN accounts a ON a.id=t.account_id WHERE a.archived=0''');
    return (r.first['total'] as num).toInt();
  }

  Future<void> _checkDuplicate(DatabaseExecutor d, String number, int? excludeId) async {
    if (number.trim().isEmpty) return;
    final rows = await d.query('accounts',
        where: 'archived=0 AND number=? AND id!=?',
        whereArgs: [number.trim(), excludeId ?? -1]);
    if (rows.isNotEmpty) throw StateError('duplicate');
  }

  Future<void> saveAccount(
      {int? id, required String name, required String number, required String notes}) async {
    final d = await db;
    await d.transaction((txn) async {
      await _checkDuplicate(txn, number, id);
      final values = {'name': name.trim(), 'number': number.trim(), 'notes': notes.trim()};
      if (id == null) {
        await txn.insert('accounts',
            {...values, 'created_at': DateTime.now().toIso8601String()});
      } else {
        await txn.update('accounts', values, where: 'id=?', whereArgs: [id]);
      }
    });
  }

  Future<void> archiveAccount(int id) async {
    final d = await db;
    await d.transaction((txn) => txn.update('accounts',
        {'archived': 1, 'archived_at': DateTime.now().toIso8601String()},
        where: 'id=?', whereArgs: [id]));
  }

  Future<void> restoreAccount(int id) async {
    final d = await db;
    await d.transaction((txn) async {
      final rows = await txn.query('accounts', where: 'id=?', whereArgs: [id]);
      if (rows.isEmpty) return;
      await _checkDuplicate(txn, (rows.first['number'] as String?) ?? '', id);
      await txn.update('accounts', {'archived': 0, 'archived_at': null},
          where: 'id=?', whereArgs: [id]);
    });
  }

  Future<void> deleteAccountForever(int id) async {
    final d = await db;
    await d.transaction((txn) async {
      await txn.delete('transactions', where: 'account_id=?', whereArgs: [id]);
      await txn.delete('accounts', where: 'id=?', whereArgs: [id]);
    });
  }

  Future<List<Tx>> transactions(
      {int? accountId, String query = '', String? type, String? from, String? to}) async {
    final d = await db;
    final where = <String>[];
    final args = <Object?>[];
    if (accountId != null) {
      where.add('t.account_id=?');
      args.add(accountId);
    } else {
      where.add('a.archived=0');
    }
    if (query.isNotEmpty) {
      where.add('(t.notes LIKE ? OR a.name LIKE ? OR CAST(t.amount AS TEXT) LIKE ?)');
      args.addAll(['%$query%', '%$query%', '%$query%']);
    }
    if (type != null) {
      where.add('t.type=?');
      args.add(type);
    }
    if (from != null) {
      where.add('t.date>=?');
      args.add(from);
    }
    if (to != null) {
      where.add('t.date<=?');
      args.add(to);
    }
    final rows = await d.rawQuery(
        '''SELECT t.*, a.name AS account_name FROM transactions t
           JOIN accounts a ON a.id=t.account_id
           WHERE ${where.join(' AND ')} ORDER BY t.date DESC, t.id DESC''', args);
    return rows.map(Tx.fromMap).toList();
  }

  Future<void> saveTx(
      {int? id,
      required int accountId,
      required String type,
      required int amount,
      required String date,
      required String notes}) async {
    final d = await db;
    await d.transaction((txn) async {
      final v = {
        'account_id': accountId, 'type': type, 'amount': amount,
        'date': date, 'notes': notes.trim()
      };
      if (id == null) {
        await txn.insert('transactions',
            {...v, 'created_at': DateTime.now().toIso8601String()});
      } else {
        await txn.update('transactions', v, where: 'id=?', whereArgs: [id]);
      }
    });
  }

  Future<void> deleteTx(int id) async {
    final d = await db;
    await d.transaction(
        (txn) => txn.delete('transactions', where: 'id=?', whereArgs: [id]));
  }

  Future<Map<String, int>> stats(String? from, String? to) async {
    final d = await db;
    final cond = StringBuffer('a.archived=0');
    final args = <Object?>[];
    if (from != null) { cond.write(' AND t.date>=?'); args.add(from); }
    if (to != null) { cond.write(' AND t.date<=?'); args.add(to); }
    final r = await d.rawQuery('''SELECT
      COALESCE(SUM(CASE WHEN t.type='deposit' THEN t.amount ELSE 0 END),0) dep,
      COALESCE(SUM(CASE WHEN t.type='withdrawal' THEN t.amount ELSE 0 END),0) wit,
      COUNT(t.id) cnt,
      COALESCE(SUM(CASE WHEN t.type='deposit' THEN 1 ELSE 0 END),0) dcnt,
      COALESCE(SUM(CASE WHEN t.type='withdrawal' THEN 1 ELSE 0 END),0) wcnt
      FROM transactions t JOIN accounts a ON a.id=t.account_id WHERE $cond''', args);
    final active = await d.rawQuery('SELECT COUNT(*) c FROM accounts WHERE archived=0');
    int v(String k) => (r.first[k] as num).toInt();
    return {
      'dep': v('dep'), 'wit': v('wit'), 'net': v('dep') - v('wit'),
      'cnt': v('cnt'), 'dcnt': v('dcnt'), 'wcnt': v('wcnt'),
      'active': (active.first['c'] as num).toInt(),
    };
  }

  Future<Map<String, Object?>> exportData() async {
    final d = await db;
    return {
      'app': 'smart_wallet',
      'backupVersion': 1,
      'dbVersion': dbVersion,
      'exportedAt': DateTime.now().toIso8601String(),
      'accounts': await d.query('accounts', orderBy: 'id'),
      'transactions': await d.query('transactions', orderBy: 'id'),
      'settings': await d.query('settings'),
      'app_metadata': await d.query('app_metadata'),
    };
  }

  Future<void> importData(Map<String, dynamic> data) async {
    if (data['app'] != 'smart_wallet' ||
        (data['backupVersion'] as num? ?? 99) > 1 ||
        data['accounts'] is! List ||
        data['transactions'] is! List) {
      throw const FormatException('invalid backup');
    }
    final accounts = (data['accounts'] as List).cast<Map>();
    final txs = (data['transactions'] as List).cast<Map>();
    final settings = ((data['settings'] as List?) ?? []).cast<Map>();
    final meta = ((data['app_metadata'] as List?) ?? []).cast<Map>();
    // Validate before touching current data.
    for (final a in accounts) {
      if (a['id'] is! num || a['name'] is! String || a['created_at'] is! String) {
        throw const FormatException('invalid account');
      }
    }
    for (final t in txs) {
      if (t['id'] is! num || t['account_id'] is! num ||
          !['deposit', 'withdrawal'].contains(t['type']) ||
          t['amount'] is! num || (t['amount'] as num) <= 0 ||
          t['date'] is! String) {
        throw const FormatException('invalid transaction');
      }
    }
    final d = await db;
    await d.transaction((txn) async {
      await txn.delete('transactions');
      await txn.delete('accounts');
      await txn.delete('settings');
      await txn.delete('app_metadata');
      for (final a in accounts) {
        await txn.insert('accounts', {
          'id': (a['id'] as num).toInt(), 'name': a['name'],
          'number': a['number'] ?? '', 'notes': a['notes'] ?? '',
          'archived': (a['archived'] as num?)?.toInt() ?? 0,
          'archived_at': a['archived_at'], 'created_at': a['created_at'],
        });
      }
      for (final t in txs) {
        await txn.insert('transactions', {
          'id': (t['id'] as num).toInt(),
          'account_id': (t['account_id'] as num).toInt(),
          'type': t['type'], 'amount': (t['amount'] as num).toInt(),
          'date': t['date'], 'notes': t['notes'] ?? '',
          'created_at': t['created_at'] ?? t['date'],
        });
      }
      for (final s in settings) {
        if (s['key'] is String && s['value'] is String) {
          await txn.insert('settings', {'key': s['key'], 'value': s['value']});
        }
      }
      for (final m in meta) {
        if (m['key'] is String && m['value'] is String) {
          await txn.insert('app_metadata', {'key': m['key'], 'value': m['value']});
        }
      }
    });
  }
}
