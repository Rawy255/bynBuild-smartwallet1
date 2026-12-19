import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:local_auth/local_auth.dart';
import 'accounts.dart';
import 'app_state.dart';
import 'db.dart';
import 'stats_settings.dart';
import 'transactions.dart';
import 'utils.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final st = AppState();
  await st.load();
  runApp(SmartWalletApp(st: st));
}

class SmartWalletApp extends StatelessWidget {
  final AppState st;
  const SmartWalletApp({super.key, required this.st});
  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: st,
      builder: (context, _) => MaterialApp(
        debugShowCheckedModeBanner: false,
        title: st.s('appName'),
        locale: Locale(st.lang),
        supportedLocales: const [Locale('ar'), Locale('en')],
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        themeMode: st.themeMode,
        theme: ThemeData(
            useMaterial3: true,
            colorSchemeSeed: const Color(0xFF0E7C66),
            brightness: Brightness.light),
        darkTheme: ThemeData(
            useMaterial3: true,
            colorSchemeSeed: const Color(0xFF0E7C66),
            brightness: Brightness.dark),
        builder: (context, child) {
          final mq = MediaQuery.of(context);
          return MediaQuery(
              data: mq.copyWith(textScaler: TextScaler.linear(st.fontScale)),
              child: child!);
        },
        home: (st.passwordHash.isEmpty || st.sessionUnlocked) ? HomeScreen(st: st) : LockScreen(st: st),
      ),
    );
  }
}

class LockScreen extends StatefulWidget {
  final AppState st;
  const LockScreen({super.key, required this.st});
  @override
  State<LockScreen> createState() => _LockScreenState();
}

class _LockScreenState extends State<LockScreen> {
  final c = TextEditingController();
  int attempts = 0;
  int waitSeconds = 0;
  Timer? timer;

  @override
  void initState() {
    super.initState();
    if (widget.st.biometric) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _biometricUnlock());
    }
  }

  Future<void> _biometricUnlock() async {
    final st = widget.st;
    try {
      final ok = await LocalAuthentication().authenticate(
        localizedReason: st.s('biometricHint'),
        options: const AuthenticationOptions(biometricOnly: false, stickyAuth: true),
      );
      if (ok && mounted) {
        st.sessionUnlocked = true;
        Navigator.pushReplacement(
            context, MaterialPageRoute(builder: (_) => HomeScreen(st: st)));
      }
    } catch (_) {
      if (mounted) snack(context, st.s('biometricUnavailable'));
    }
  }

  void _unlock() {
    if (waitSeconds > 0) return;
    final st = widget.st;
    if (hashPassword(c.text, st.passwordSalt) == st.passwordHash) {
      st.sessionUnlocked = true;
      Navigator.pushReplacement(
          context, MaterialPageRoute(builder: (_) => HomeScreen(st: st)));
    } else {
      attempts++;
      snack(context, st.s('wrongPassword'));
      if (attempts >= 3) {
        // Progressive delay: 5s, 10s, 20s... capped at 120s.
        var w = 5 << (attempts - 3);
        if (w > 120) w = 120;
        setState(() => waitSeconds = w);
        timer?.cancel();
        timer = Timer.periodic(const Duration(seconds: 1), (t) {
          if (!mounted) {
            t.cancel();
            return;
          }
          setState(() => waitSeconds--);
          if (waitSeconds <= 0) t.cancel();
        });
      }
    }
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final st = widget.st;
    return Scaffold(
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.lock, size: 64),
            const SizedBox(height: 16),
            Text(st.s('appName'), style: Theme.of(context).textTheme.headlineMedium),
            const SizedBox(height: 24),
            TextField(
              controller: c,
              obscureText: true,
              onSubmitted: (_) => _unlock(),
              decoration: InputDecoration(
                  labelText: st.s('enterPassword'),
                  border: const OutlineInputBorder()),
            ),
            if (waitSeconds > 0)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text('${st.s('wait')} $waitSeconds ${st.s('seconds')}'),
              ),
            const SizedBox(height: 16),
            FilledButton(
                onPressed: waitSeconds > 0 ? null : _unlock,
                child: Text(st.s('unlock'))),
            if (st.biometric) ...[
              const SizedBox(height: 12),
              OutlinedButton.icon(
                  onPressed: _biometricUnlock,
                  icon: const Icon(Icons.fingerprint),
                  label: Text(st.s('biometric'))),
            ],
          ]),
        ),
      ),
    );
  }
}

class HomeScreen extends StatefulWidget {
  final AppState st;
  const HomeScreen({super.key, required this.st});
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  Future<void> _go(Widget page) async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => page));
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final st = widget.st;
    return Scaffold(
      appBar: AppBar(title: Text(st.s('appName')), centerTitle: true),
      body: ListenableBuilder(
        listenable: st,
        builder: (context, _) => ListView(padding: const EdgeInsets.all(20), children: [
          Card(
            color: Theme.of(context).colorScheme.primaryContainer,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 36, horizontal: 16),
              child: Column(children: [
                Text(st.s('total'),
                    style: Theme.of(context).textTheme.titleLarge),
                const SizedBox(height: 12),
                FutureBuilder<int>(
                  future: Db.instance.totalBalance(),
                  builder: (context, snap) => Text(
                    snap.hasData ? fmtMoney(snap.data!, st.ar) : '...',
                    style: const TextStyle(
                        fontSize: 40, fontWeight: FontWeight.bold),
                  ),
                ),
              ]),
            ),
          ),
          const SizedBox(height: 24),
          _btn(Icons.person_add, st.s('addAccount'),
              () => _go(AccountFormScreen(st: st))),
          _btn(Icons.people, st.s('viewAccounts'),
              () => _go(AccountsScreen(st: st))),
          _btn(Icons.receipt_long, st.s('txLog'),
              () => _go(TxLogScreen(st: st))),
          _btn(Icons.archive, st.s('archive'),
              () => _go(ArchiveScreen(st: st))),
          _btn(Icons.bar_chart, st.s('statistics'),
              () => _go(StatsScreen(st: st))),
          _btn(Icons.settings, st.s('settings'),
              () => _go(SettingsScreen(st: st))),
        ]),
      ),
    );
  }

  Widget _btn(IconData icon, String label, VoidCallback onTap) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: FilledButton.tonalIcon(
          onPressed: onTap,
          icon: Icon(icon),
          label: Padding(
            padding: const EdgeInsets.symmetric(vertical: 14),
            child: Text(label, style: const TextStyle(fontSize: 18)),
          ),
        ),
      );
}
