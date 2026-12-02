import 'package:flutter/material.dart';
import '../core/permissions.dart';
import 'theme.dart';

/// Shows the app's permission screen until every permission is granted, then shows [child].
/// Re-checks on every return to the app, so a permission switched off in settings closes the gate again.
class PermissionGate extends StatefulWidget {
  final Widget child;
  final VoidCallback? onAllowed;
  const PermissionGate({super.key, required this.child, this.onAllowed});

  @override
  State<PermissionGate> createState() => _PermissionGateState();
}

class _PermissionGateState extends State<PermissionGate> with WidgetsBindingObserver {
  bool _checking = true;
  bool _ok = false;
  bool _asking = false;
  bool _denied = false;
  List<bool> _status = const [];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refresh();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refresh();
  }

  Future<void> _refresh() async {
    final ok = await AppPermissions.allGranted();
    final status = await AppPermissions.statusList();
    final denied = ok ? false : await AppPermissions.anyPermanentlyDenied();
    if (!mounted) return;
    final wasOk = _ok;
    setState(() {
      _ok = ok;
      _status = status;
      _denied = denied;
      _checking = false;
    });
    if (ok && !wasOk) widget.onAllowed?.call();
  }

  Future<void> _allow() async {
    if (_asking) return;
    setState(() => _asking = true);
    await AppPermissions.requestAll();
    if (!mounted) return;
    setState(() => _asking = false);
    await _refresh();
  }

  @override
  Widget build(BuildContext context) {
    if (_ok) return widget.child;
    if (_checking) {
      return Scaffold(backgroundColor: C.bg, body: const Center(child: CircularProgressIndicator()));
    }
    final perms = AppPermissions.list;
    return Scaffold(
      backgroundColor: C.bg,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                const SizedBox(height: 24),
                Icon(Icons.verified_user_outlined, size: 56, color: C.sun),
                const SizedBox(height: 16),
                Text('Allow permissions to continue',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: C.text, fontSize: 22, fontWeight: FontWeight.w800)),
                const SizedBox(height: 8),
                Text(
                  'Solar Planner needs these permissions to work fully. The welcome screen opens once all are allowed.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: C.mute, fontSize: 14, height: 1.35),
                ),
                const SizedBox(height: 20),
                for (var i = 0; i < perms.length; i++)
                  Container(
                    margin: const EdgeInsets.only(bottom: 10),
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: C.card,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: (i < _status.length && _status[i] ? C.green : C.amber).withValues(alpha: .5)),
                    ),
                    child: Row(children: [
                      Icon(i < _status.length && _status[i] ? Icons.check_circle : Icons.radio_button_unchecked,
                          color: i < _status.length && _status[i] ? C.green : C.amber),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(perms[i].title, style: TextStyle(color: C.text, fontWeight: FontWeight.w700, fontSize: 15)),
                          const SizedBox(height: 2),
                          Text(perms[i].reason, style: TextStyle(color: C.mute, fontSize: 12.5, height: 1.3)),
                        ]),
                      ),
                    ]),
                  ),
                const SizedBox(height: 12),
                FilledButton.icon(
                  onPressed: _asking ? null : _allow,
                  icon: const Icon(Icons.lock_open),
                  label: Text(_asking ? 'Waiting for your answer…' : 'Allow all permissions'),
                ),
                if (_denied) ...[
                  const SizedBox(height: 10),
                  Text(
                    'Some permissions were refused for good. Turn them on in app settings, then come back here.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: C.mute, fontSize: 12.5),
                  ),
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed: AppPermissions.openSettings,
                    icon: const Icon(Icons.settings_outlined),
                    label: const Text('Open app settings'),
                  ),
                ],
                const SizedBox(height: 8),
                TextButton(onPressed: _refresh, child: const Text('I have allowed them — check again')),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
