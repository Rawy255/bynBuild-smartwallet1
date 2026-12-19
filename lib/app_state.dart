import 'package:flutter/material.dart';
import 'db.dart';
import 'l10n.dart';

class AppState extends ChangeNotifier {
  String lang = 'ar';
  String theme = 'system';
  double fontScale = 1.0;
  String passwordHash = '';
  String passwordSalt = '';
  bool sessionUnlocked = false;
  bool biometric = false;

  S get s => S(lang == 'ar');
  bool get ar => lang == 'ar';
  ThemeMode get themeMode =>
      theme == 'dark' ? ThemeMode.dark : theme == 'light' ? ThemeMode.light : ThemeMode.system;

  Future<void> load() async {
    final m = await Db.instance.settings();
    lang = m['lang'] ?? 'ar';
    theme = m['theme'] ?? 'system';
    fontScale = double.tryParse(m['fontScale'] ?? '') ?? 1.0;
    passwordHash = m['passwordHash'] ?? '';
    passwordSalt = m['passwordSalt'] ?? '';
    biometric = m['biometric'] == '1';
    notifyListeners();
  }

  Future<void> set(String key, String value) async {
    await Db.instance.setSetting(key, value);
    await load();
  }
}

Future<bool> confirmDialog(BuildContext context, AppState st, String text) async {
  final r = await showDialog<bool>(
    context: context,
    builder: (_) => AlertDialog(
      content: Text(text),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: Text(st.s('cancel'))),
        FilledButton(onPressed: () => Navigator.pop(context, true), child: Text(st.s('confirm'))),
      ],
    ),
  );
  return r ?? false;
}

void snack(BuildContext context, String msg) =>
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
