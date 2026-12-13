import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';
import 'app_state.dart';
import 'db.dart';
import 'utils.dart';

Future<void> shareTx(AppState st, Tx t) async {
  final label = t.isDeposit ? st.s('deposit') : st.s('withdrawal');
  await Share.share(
      '${st.s('appName')}\n${t.accountName}\n$label: ${fmtMoney(t.amount, st.ar)}\n${st.s('date')}: ${t.date}${t.notes.isEmpty ? '' : '\n${t.notes}'}');
}

Widget txTile(BuildContext context, AppState st, Tx t,
    {bool showAccount = false, VoidCallback? onLongPress}) {
  final color = t.isDeposit ? Colors.green : Colors.red;
  final title = t.notes.isEmpty
      ? (t.isDeposit ? st.s('deposit') : st.s('withdrawal'))
      : t.notes;
  return Card(
    child: ListTile(
      onLongPress: onLongPress,
      leading: CircleAvatar(
        backgroundColor: color.withOpacity(0.15),
        child: Icon(t.isDeposit ? Icons.arrow_downward : Icons.arrow_upward, color: color),
      ),
      title: Text(title),
      subtitle: Text(
          '${showAccount ? '${t.accountName} • ' : ''}${t.isDeposit ? st.s('deposit') : st.s('withdrawal')} • ${t.date}'),
      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
        Text('${t.isDeposit ? '+' : '-'}${fmtMoney(t.amount, st.ar)}',
            style: TextStyle(color: color, fontWeight: FontWeight.bold)),
        IconButton(icon: const Icon(Icons.share), onPressed: () => shareTx(st, t)),
      ]),
    ),
  );
}

class AccountDetailScreen extends StatefulWidget {
  final AppState st;
  final Account account;
  final bool readOnly;
  const AccountDetailScreen(
      {super.key, required this.st, required this.account, this.readOnly = false});
  @override
  State<AccountDetailScreen> createState() => _AccountDetailScreenState();
}

class _AccountDetailScreenState extends State<AccountDetailScreen> {
  String query = '';
  late Future<List<Object>> future;
  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    future = Future.wait([
      Db.instance.accounts(archived: widget.account.archived).then(
          (list) => list.firstWhere((a) => a.id == widget.account.id,
              orElse: () => widget.account)),
      Db.instance.transactions(accountId: widget.account.id, query: query),
    ]);
  }

  void refresh() => setState(_load);

  Future<void> _options(Tx t) async {
    final st = widget.st;
    await showModalBottomSheet<void>(
      context: context,
      builder: (_) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
            leading: const Icon(Icons.edit),
            title: Text(st.s('edit')),
            onTap: () async {
              Navigator.pop(context);
              await Navigator.push(
                  context,
                  MaterialPageRoute(
                      builder: (_) => TxFormScreen(
                          st: st, accountId: widget.account.id, tx: t)));
              refresh();
            },
          ),
          ListTile(
            leading: const Icon(Icons.delete, color: Colors.red),
            title: Text(st.s('delete')),
            onTap: () async {
              Navigator.pop(context);
              if (await confirmDialog(context, st, st.s('deleteTxConfirm'))) {
                await Db.instance.deleteTx(t.id);
                refresh();
              }
            },
          ),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final st = widget.st;
    return Scaffold(
      appBar: AppBar(title: Text(widget.account.name)),
      floatingActionButton: widget.readOnly
          ? null
          : FloatingActionButton(
              onPressed: () async {
                await Navigator.push(
                    context,
                    MaterialPageRoute(
                        builder: (_) =>
                            TxFormScreen(st: st, accountId: widget.account.id)));
                refresh();
              },
              child: const Icon(Icons.add),
            ),
      body: FutureBuilder<List<Object>>(
        future: future,
        builder: (context, snap) {
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          final acc = snap.data![0] as Account;
          final txs = snap.data![1] as List<Tx>;
          return ListView(padding: const EdgeInsets.all(16), children: [
            Card(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(children: [
                  Text(acc.name, style: Theme.of(context).textTheme.headlineSmall),
                  if (acc.number.isNotEmpty) Text(acc.number),
                  if (acc.notes.isNotEmpty) Text(acc.notes),
                  const SizedBox(height: 12),
                  Text(st.s('balance')),
                  Text(fmtMoney(acc.balance, st.ar),
                      style: TextStyle(
                          fontSize: 30,
                          fontWeight: FontWeight.bold,
                          color: acc.balance < 0 ? Colors.red : Colors.green)),
                ]),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              decoration: InputDecoration(
                  prefixIcon: const Icon(Icons.search),
                  hintText: st.s('searchTx'),
                  border: const OutlineInputBorder()),
              onChanged: (v) {
                query = v;
                refresh();
              },
            ),
            const SizedBox(height: 12),
            if (txs.isEmpty) Center(child: Text(st.s('noData'))),
            ...txs.map((t) => txTile(context, st, t,
                onLongPress: widget.readOnly ? null : () => _options(t))),
            const SizedBox(height: 80),
          ]);
        },
      ),
    );
  }
}

class TxFormScreen extends StatefulWidget {
  final AppState st;
  final int accountId;
  final Tx? tx;
  const TxFormScreen({super.key, required this.st, required this.accountId, this.tx});
  @override
  State<TxFormScreen> createState() => _TxFormScreenState();
}

class _TxFormScreenState extends State<TxFormScreen> {
  final amount = TextEditingController();
  final notes = TextEditingController();
  String type = 'deposit';
  DateTime date = DateTime.now();
  @override
  void initState() {
    super.initState();
    final t = widget.tx;
    if (t != null) {
      type = t.type;
      amount.text = fmtNum(t.amount);
      notes.text = t.notes;
      date = parseDate(t.date);
    }
  }

  @override
  Widget build(BuildContext context) {
    final st = widget.st;
    return Scaffold(
      appBar: AppBar(title: Text(st.s('addTx'))),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        SegmentedButton<String>(
          segments: [
            ButtonSegment(value: 'deposit', label: Text(st.s('deposit')), icon: const Icon(Icons.arrow_downward)),
            ButtonSegment(value: 'withdrawal', label: Text(st.s('withdrawal')), icon: const Icon(Icons.arrow_upward)),
          ],
          selected: {type},
          onSelectionChanged: (v) => setState(() => type = v.first),
        ),
        const SizedBox(height: 16),
        TextField(
          controller: amount,
          keyboardType: TextInputType.number,
          inputFormatters: [ThousandsFormatter()],
          decoration: InputDecoration(
              labelText: '${st.s('amount')} (${st.ar ? 'ج.س' : 'SDG'})',
              border: const OutlineInputBorder()),
        ),
        const SizedBox(height: 16),
        ListTile(
          shape: RoundedRectangleBorder(
              side: BorderSide(color: Theme.of(context).dividerColor),
              borderRadius: BorderRadius.circular(8)),
          leading: const Icon(Icons.calendar_month),
          title: Text('${st.s('date')}: ${dateStr(date)}'),
          onTap: () async {
            final d = await showDatePicker(
                context: context,
                initialDate: date,
                firstDate: DateTime(2000),
                lastDate: DateTime(2100));
            if (d != null) setState(() => date = d);
          },
        ),
        const SizedBox(height: 16),
        TextField(
          controller: notes,
          decoration: InputDecoration(
              labelText: st.s('description'), border: const OutlineInputBorder()),
        ),
        const SizedBox(height: 24),
        FilledButton(
          onPressed: () async {
            final v = parseAmount(amount.text);
            if (v <= 0) {
              snack(context, st.s('invalidAmount'));
              return;
            }
            await Db.instance.saveTx(
                id: widget.tx?.id,
                accountId: widget.accountId,
                type: type,
                amount: v,
                date: dateStr(date),
                notes: notes.text);
            if (context.mounted) Navigator.pop(context);
          },
          child: Text(st.s('save')),
        ),
      ]),
    );
  }
}

class TxLogScreen extends StatefulWidget {
  final AppState st;
  const TxLogScreen({super.key, required this.st});
  @override
  State<TxLogScreen> createState() => _TxLogScreenState();
}

class _TxLogScreenState extends State<TxLogScreen> {
  String query = '';
  String? type;
  DateTimeRange? range;
  @override
  Widget build(BuildContext context) {
    final st = widget.st;
    return Scaffold(
      appBar: AppBar(title: Text(st.s('txLog'))),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.all(16),
          child: Column(children: [
            TextField(
              decoration: InputDecoration(
                  prefixIcon: const Icon(Icons.search),
                  hintText: st.s('searchTx'),
                  border: const OutlineInputBorder()),
              onChanged: (v) => setState(() => query = v),
            ),
            const SizedBox(height: 10),
            Wrap(spacing: 8, children: [
              ChoiceChip(label: Text(st.s('all')), selected: type == null,
                  onSelected: (_) => setState(() => type = null)),
              ChoiceChip(label: Text(st.s('deposit')), selected: type == 'deposit',
                  onSelected: (_) => setState(() => type = 'deposit')),
              ChoiceChip(label: Text(st.s('withdrawal')), selected: type == 'withdrawal',
                  onSelected: (_) => setState(() => type = 'withdrawal')),
              ActionChip(
                avatar: const Icon(Icons.date_range, size: 18),
                label: Text(range == null
                    ? st.s('custom')
                    : '${dateStr(range!.start)} - ${dateStr(range!.end)}'),
                onPressed: () async {
                  final r = await showDateRangePicker(
                      context: context,
                      firstDate: DateTime(2000),
                      lastDate: DateTime(2100));
                  if (r != null) setState(() => range = r);
                },
              ),
              if (range != null)
                ActionChip(label: Text(st.s('clearFilter')),
                    onPressed: () => setState(() => range = null)),
            ]),
          ]),
        ),
        Expanded(
          child: FutureBuilder<List<Tx>>(
            future: Db.instance.transactions(
                query: query,
                type: type,
                from: range == null ? null : dateStr(range!.start),
                to: range == null ? null : dateStr(range!.end)),
            builder: (context, snap) {
              if (!snap.hasData) return const Center(child: CircularProgressIndicator());
              if (snap.data!.isEmpty) return Center(child: Text(st.s('noData')));
              return ListView(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                children: snap.data!
                    .map((t) => txTile(context, st, t, showAccount: true))
                    .toList(),
              );
            },
          ),
        ),
      ]),
    );
  }
}
