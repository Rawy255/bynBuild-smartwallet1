import 'package:flutter/material.dart';
import 'app_state.dart';
import 'db.dart';
import 'transactions.dart';
import 'utils.dart';

class AccountFormScreen extends StatefulWidget {
  final AppState st;
  final Account? account;
  const AccountFormScreen({super.key, required this.st, this.account});
  @override
  State<AccountFormScreen> createState() => _AccountFormScreenState();
}

class _AccountFormScreenState extends State<AccountFormScreen> {
  final name = TextEditingController();
  final number = TextEditingController();
  final notes = TextEditingController();
  @override
  void initState() {
    super.initState();
    final a = widget.account;
    if (a != null) {
      name.text = a.name;
      number.text = a.number;
      notes.text = a.notes;
    }
  }

  @override
  Widget build(BuildContext context) {
    final st = widget.st;
    return Scaffold(
      appBar: AppBar(title: Text(widget.account == null ? st.s('addAccount') : st.s('edit'))),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        TextField(controller: name,
            decoration: InputDecoration(labelText: st.s('name'), border: const OutlineInputBorder())),
        const SizedBox(height: 16),
        TextField(controller: number,
            decoration: InputDecoration(labelText: st.s('accNumber'), border: const OutlineInputBorder())),
        const SizedBox(height: 16),
        TextField(controller: notes, maxLines: 3,
            decoration: InputDecoration(labelText: st.s('notes'), border: const OutlineInputBorder())),
        const SizedBox(height: 24),
        FilledButton(
          onPressed: () async {
            if (name.text.trim().isEmpty) {
              snack(context, st.s('required'));
              return;
            }
            try {
              await Db.instance.saveAccount(
                  id: widget.account?.id,
                  name: name.text, number: number.text, notes: notes.text);
              if (context.mounted) Navigator.pop(context);
            } on StateError {
              if (context.mounted) snack(context, st.s('duplicate'));
            }
          },
          child: Text(st.s('save')),
        ),
      ]),
    );
  }
}

class AccountsScreen extends StatefulWidget {
  final AppState st;
  const AccountsScreen({super.key, required this.st});
  @override
  State<AccountsScreen> createState() => _AccountsScreenState();
}

class _AccountsScreenState extends State<AccountsScreen> {
  String query = '';
  bool alpha = true;
  @override
  Widget build(BuildContext context) {
    final st = widget.st;
    return Scaffold(
      appBar: AppBar(title: Text(st.s('viewAccounts'))),
      floatingActionButton: FloatingActionButton(
        onPressed: () async {
          await Navigator.push(context,
              MaterialPageRoute(builder: (_) => AccountFormScreen(st: st)));
          setState(() {});
        },
        child: const Icon(Icons.add),
      ),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.all(16),
          child: Row(children: [
            Expanded(
              child: TextField(
                decoration: InputDecoration(
                    prefixIcon: const Icon(Icons.search),
                    hintText: st.s('search'),
                    border: const OutlineInputBorder()),
                onChanged: (v) => setState(() => query = v),
              ),
            ),
            const SizedBox(width: 8),
            DropdownButton<bool>(
              value: alpha,
              items: [
                DropdownMenuItem(value: true, child: Text(st.s('sortAlpha'))),
                DropdownMenuItem(value: false, child: Text(st.s('sortNew'))),
              ],
              onChanged: (v) => setState(() => alpha = v ?? true),
            ),
          ]),
        ),
        Expanded(
          child: FutureBuilder<List<Account>>(
            future: Db.instance.accounts(query: query, alpha: alpha),
            builder: (context, snap) {
              if (!snap.hasData) return const Center(child: CircularProgressIndicator());
              if (snap.data!.isEmpty) return Center(child: Text(st.s('noData')));
              return ListView(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                children: snap.data!.map((a) {
                  return Card(
                    child: ListTile(
                      leading: const CircleAvatar(child: Icon(Icons.person)),
                      title: Text(a.name),
                      subtitle: Text(a.number.isEmpty ? st.s('balance') : a.number),
                      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                        Text(fmtMoney(a.balance, st.ar),
                            style: TextStyle(
                                fontWeight: FontWeight.bold,
                                color: a.balance < 0 ? Colors.red : Colors.green)),
                        PopupMenuButton<String>(
                          onSelected: (v) async {
                            if (v == 'edit') {
                              await Navigator.push(context, MaterialPageRoute(
                                  builder: (_) => AccountFormScreen(st: st, account: a)));
                            } else if (await confirmDialog(
                                context, st, st.s('archiveConfirm'))) {
                              await Db.instance.archiveAccount(a.id);
                            }
                            setState(() {});
                          },
                          itemBuilder: (_) => [
                            PopupMenuItem(value: 'edit', child: Text(st.s('edit'))),
                            PopupMenuItem(value: 'archive', child: Text(st.s('archiveAction'))),
                          ],
                        ),
                      ]),
                      onTap: () async {
                        await Navigator.push(context, MaterialPageRoute(
                            builder: (_) => AccountDetailScreen(st: st, account: a)));
                        setState(() {});
                      },
                    ),
                  );
                }).toList(),
              );
            },
          ),
        ),
      ]),
    );
  }
}

class ArchiveScreen extends StatefulWidget {
  final AppState st;
  const ArchiveScreen({super.key, required this.st});
  @override
  State<ArchiveScreen> createState() => _ArchiveScreenState();
}

class _ArchiveScreenState extends State<ArchiveScreen> {
  @override
  Widget build(BuildContext context) {
    final st = widget.st;
    return Scaffold(
      appBar: AppBar(title: Text(st.s('archive'))),
      body: FutureBuilder<List<Account>>(
        future: Db.instance.accounts(archived: true),
        builder: (context, snap) {
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          if (snap.data!.isEmpty) return Center(child: Text(st.s('noData')));
          return ListView(
            padding: const EdgeInsets.all(16),
            children: snap.data!.map((a) {
              final archivedDate = (a.archivedAt ?? '').split('T').first;
              return Card(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(a.name),
                        subtitle: Text(
                            '${a.number}\n${st.s('archivedAt')}: $archivedDate'),
                        trailing: Text(fmtMoney(a.balance, st.ar),
                            style: TextStyle(
                                fontWeight: FontWeight.bold,
                                color: a.balance < 0 ? Colors.red : Colors.green)),
                        onTap: () => Navigator.push(context, MaterialPageRoute(
                            builder: (_) => AccountDetailScreen(
                                st: st, account: a, readOnly: true))),
                      ),
                      Row(children: [
                        Expanded(
                          child: FilledButton.icon(
                            icon: const Icon(Icons.restore),
                            label: Text(st.s('restore')),
                            onPressed: () async {
                              try {
                                await Db.instance.restoreAccount(a.id);
                                setState(() {});
                              } on StateError {
                                if (context.mounted) snack(context, st.s('duplicate'));
                              }
                            },
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: OutlinedButton.icon(
                            icon: const Icon(Icons.delete_forever, color: Colors.red),
                            label: Text(st.s('deleteForever'),
                                style: const TextStyle(color: Colors.red)),
                            onPressed: () async {
                              if (!await confirmDialog(
                                  context, st, st.s('deleteForeverWarn'))) return;
                              if (!context.mounted) return;
                              if (!await confirmDialog(context, st,
                                  '${st.s('confirm')}: ${a.name}')) return;
                              await Db.instance.deleteAccountForever(a.id);
                              setState(() {});
                            },
                          ),
                        ),
                      ]),
                    ],
                  ),
                ),
              );
            }).toList(),
          );
        },
      ),
    );
  }
}
