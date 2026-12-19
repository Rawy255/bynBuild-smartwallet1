import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:local_auth/local_auth.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'app_state.dart';
import 'db.dart';
import 'utils.dart';

class StatsScreen extends StatefulWidget {
  final AppState st;
  const StatsScreen({super.key, required this.st});
  @override
  State<StatsScreen> createState() => _StatsScreenState();
}

class _StatsScreenState extends State<StatsScreen> {
  String filter = 'all';
  DateTimeRange? range;

  (String?, String?) get dates {
    final now = DateTime.now();
    switch (filter) {
      case 'today':
        return (dateStr(now), dateStr(now));
      case 'month':
        return (dateStr(DateTime(now.year, now.month, 1)),
            dateStr(DateTime(now.year, now.month + 1, 0)));
      case 'year':
        return ('${now.year}-01-01', '${now.year}-12-31');
      case 'custom':
        if (range == null) return (null, null);
        return (dateStr(range!.start), dateStr(range!.end));
      default:
        return (null, null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final st = widget.st;
    final (from, to) = dates;
    return Scaffold(
      appBar: AppBar(title: Text(st.s('statistics'))),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Wrap(spacing: 8, children: [
          for (final f in ['today', 'month', 'year', 'all', 'custom'])
            ChoiceChip(
              label: Text(st.s(f == 'all' ? 'allPeriods' : f)),
              selected: filter == f,
              onSelected: (_) async {
                if (f == 'custom') {
                  final r = await showDateRangePicker(
                      context: context,
                      firstDate: DateTime(2000),
                      lastDate: DateTime(2100));
                  if (r == null) return;
                  range = r;
                }
                setState(() => filter = f);
              },
            ),
        ]),
        if (filter == 'custom' && range != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text('${dateStr(range!.start)} - ${dateStr(range!.end)}'),
          ),
        const SizedBox(height: 16),
        FutureBuilder<List<Object>>(
          future: Future.wait([
            Db.instance.stats(from, to),
            Db.instance.accounts(),
          ]),
          builder: (context, snap) {
            if (!snap.hasData) return const Center(child: CircularProgressIndicator());
            final s = snap.data![0] as Map<String, int>;
            final accounts = snap.data![1] as List<Account>;
            Widget card(String label, String value, [Color? color]) => Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(children: [
                      Text(label, textAlign: TextAlign.center),
                      const SizedBox(height: 8),
                      Text(value,
                          style: TextStyle(
                              fontSize: 20, fontWeight: FontWeight.bold, color: color)),
                    ]),
                  ),
                );
            return Column(children: [
              GridView.count(
                crossAxisCount: 2,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                childAspectRatio: 1.5,
                children: [
                  card(st.s('totalDeposits'), fmtMoney(s['dep']!, st.ar), Colors.green),
                  card(st.s('totalWithdrawals'), fmtMoney(s['wit']!, st.ar), Colors.red),
                  card(st.s('net'), fmtMoney(s['net']!, st.ar),
                      s['net']! < 0 ? Colors.red : Colors.green),
                  card(st.s('activeAccounts'), '${s['active']}'),
                  card(st.s('txCount'), '${s['cnt']}'),
                  card(st.s('depositCount'), '${s['dcnt']}'),
                  card(st.s('withdrawalCount'), '${s['wcnt']}'),
                ],
              ),
              const SizedBox(height: 16),
              Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: Text(st.s('accountBalances'),
                      style: Theme.of(context).textTheme.titleLarge)),
              ...accounts.map((a) => Card(
                    child: ListTile(
                      title: Text(a.name),
                      subtitle: Text(a.number),
                      trailing: Text(fmtMoney(a.balance, st.ar),
                          style: TextStyle(
                              fontWeight: FontWeight.bold,
                              color: a.balance < 0 ? Colors.red : Colors.green)),
                    ),
                  )),
            ]);
          },
        ),
      ]),
    );
  }
}

class SettingsScreen extends StatefulWidget {
  final AppState st;
  const SettingsScreen({super.key, required this.st});
  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  Future<String?> _passwordDialog(String title) async {
    final c = TextEditingController();
    return showDialog<String>(
      context: context,
      builder: (_) => AlertDialog(
        title: Text(title),
        content: TextField(
            controller: c,
            obscureText: true,
            decoration: const InputDecoration(border: OutlineInputBorder())),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(widget.st.s('cancel'))),
          FilledButton(
              onPressed: () => Navigator.pop(context, c.text),
              child: Text(widget.st.s('confirm'))),
        ],
      ),
    );
  }

  bool _check(String? pw) =>
      pw != null &&
      widget.st.passwordHash.isNotEmpty &&
      hashPassword(pw, widget.st.passwordSalt) == widget.st.passwordHash;

  Future<void> _setPassword(String pw) async {
    widget.st.sessionUnlocked = true;
    final salt = newSalt();
    await Db.instance.setSetting('passwordSalt', salt);
    await widget.st.set('passwordHash', hashPassword(pw, salt));
  }

  Future<void> _backup() async {
    final st = widget.st;
    try {
      final data = await Db.instance.exportData();
      final bytes = Uint8List.fromList(utf8.encode(jsonEncode(data)));
      final now = DateTime.now();
      final stamp =
          '${dateStr(now)}_${now.hour.toString().padLeft(2, '0')}${now.minute.toString().padLeft(2, '0')}${now.second.toString().padLeft(2, '0')}';
      final path = await FilePicker.platform.saveFile(
          dialogTitle: st.s('backup'),
          fileName: 'smart_wallet_backup_$stamp.json',
          type: FileType.custom,
          allowedExtensions: ['json'],
          bytes: bytes);
      if (path != null && mounted) snack(context, st.s('backupDone'));
    } catch (_) {
      if (mounted) snack(context, st.s('error'));
    }
  }

  Future<void> _restore() async {
    final st = widget.st;
    try {
      final result = await FilePicker.platform.pickFiles(
          type: FileType.custom, allowedExtensions: ['json'], withData: true);
      if (result == null || result.files.single.bytes == null) return;
      final decoded = jsonDecode(utf8.decode(result.files.single.bytes!));
      if (decoded is! Map<String, dynamic>) throw const FormatException();
      // Validate shape before warning/replacing.
      if (decoded['app'] != 'smart_wallet' || decoded['accounts'] is! List) {
        throw const FormatException();
      }
      if (!mounted) return;
      if (!await confirmDialog(context, st, st.s('restoreWarn'))) return;
      // Safety copy of current data inside app documents.
      final current = await Db.instance.exportData();
      final dir = await getApplicationDocumentsDirectory();
      final now = DateTime.now();
      await File(p.join(dir.path,
              'pre_restore_${now.millisecondsSinceEpoch}.json'))
          .writeAsString(jsonEncode(current));
      await Db.instance.importData(decoded);
      await st.load();
      if (!mounted) return;
      snack(context, st.s('restoreDone'));
      Navigator.of(context).popUntil((r) => r.isFirst);
    } catch (_) {
      if (mounted) snack(context, st.s('invalidBackup'));
    }
  }

  @override
  Widget build(BuildContext context) {
    final st = widget.st;
    return Scaffold(
      appBar: AppBar(title: Text(st.s('settings'))),
      body: ListenableBuilder(
        listenable: st,
        builder: (context, _) => ListView(padding: const EdgeInsets.all(16), children: [
          Text(st.s('fontSize'), style: Theme.of(context).textTheme.titleLarge),
          Row(children: [
            const Text('A', style: TextStyle(fontSize: 14)),
            Expanded(
              child: Slider(
                value: st.fontScale,
                min: 0.8,
                max: 1.4,
                divisions: 6,
                label: st.fontScale.toStringAsFixed(1),
                onChanged: (v) => st.set('fontScale', v.toString()),
              ),
            ),
            const Text('A', style: TextStyle(fontSize: 24)),
          ]),
          const Divider(),
          Text(st.s('language'), style: Theme.of(context).textTheme.titleLarge),
          RadioListTile<String>(
              value: 'ar', groupValue: st.lang, title: const Text('العربية'),
              onChanged: (v) => st.set('lang', v!)),
          RadioListTile<String>(
              value: 'en', groupValue: st.lang, title: const Text('English'),
              onChanged: (v) => st.set('lang', v!)),
          const Divider(),
          Text(st.s('appearance'), style: Theme.of(context).textTheme.titleLarge),
          for (final t in ['light', 'dark', 'system'])
            RadioListTile<String>(
                value: t, groupValue: st.theme, title: Text(st.s(t)),
                onChanged: (v) => st.set('theme', v!)),
          const Divider(),
          Text(st.s('password'), style: Theme.of(context).textTheme.titleLarge),
          if (st.passwordHash.isEmpty)
            ListTile(
              leading: const Icon(Icons.lock),
              title: Text(st.s('enablePassword')),
              onTap: () async {
                final pw = await _passwordDialog(st.s('newPassword'));
                if (pw == null) return;
                if (pw.length < 4) {
                  if (mounted) snack(context, st.s('passwordShort'));
                  return;
                }
                await _setPassword(pw);
                if (mounted) snack(context, st.s('saved'));
              },
            )
          else ...[
            ListTile(
              leading: const Icon(Icons.lock_reset),
              title: Text(st.s('changePassword')),
              onTap: () async {
                final old = await _passwordDialog(st.s('currentPassword'));
                if (!_check(old)) {
                  if (mounted && old != null) snack(context, st.s('wrongPassword'));
                  return;
                }
                final pw = await _passwordDialog(st.s('newPassword'));
                if (pw == null) return;
                if (pw.length < 4) {
                  if (mounted) snack(context, st.s('passwordShort'));
                  return;
                }
                await _setPassword(pw);
                if (mounted) snack(context, st.s('saved'));
              },
            ),
            ListTile(
              leading: const Icon(Icons.lock_open),
              title: Text(st.s('disablePassword')),
              onTap: () async {
                final old = await _passwordDialog(st.s('currentPassword'));
                if (!_check(old)) {
                  if (mounted && old != null) snack(context, st.s('wrongPassword'));
                  return;
                }
                await Db.instance.setSetting('passwordSalt', '');
                await Db.instance.setSetting('biometric', '0');
                await st.set('passwordHash', '');
                if (mounted) snack(context, st.s('saved'));
              },
            ),
            SwitchListTile(
              secondary: const Icon(Icons.fingerprint),
              title: Text(st.s('biometric')),
              subtitle: Text(st.s('biometricHint')),
              value: st.biometric,
              onChanged: (v) async {
                if (v) {
                  try {
                    final auth = LocalAuthentication();
                    final supported = await auth.isDeviceSupported();
                    final ok = supported &&
                        await auth.authenticate(
                          localizedReason: st.s('biometricHint'),
                          options: const AuthenticationOptions(
                              biometricOnly: false, stickyAuth: true),
                        );
                    if (!ok) {
                      if (mounted) snack(context, st.s('biometricUnavailable'));
                      return;
                    }
                  } catch (_) {
                    if (mounted) snack(context, st.s('biometricUnavailable'));
                    return;
                  }
                }
                await st.set('biometric', v ? '1' : '0');
              },
            ),
          ],
          const Divider(),
          FilledButton.icon(
              onPressed: _backup,
              icon: const Icon(Icons.backup),
              label: Text(st.s('backup'))),
          const SizedBox(height: 12),
          OutlinedButton.icon(
              onPressed: _restore,
              icon: const Icon(Icons.restore),
              label: Text(st.s('restoreBackup'))),
          const SizedBox(height: 40),
          const Center(
              child: Text('إعداد وتصميم راوي التيتاوي',
                  style: TextStyle(fontWeight: FontWeight.bold))),
        ]),
      ),
    );
  }
}
