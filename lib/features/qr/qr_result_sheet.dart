import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/ui.dart';
import 'qr_payload.dart';

const _qr = MethodChannel('app.scanflow/qr');

enum _ResultOption { raw, copyDetails, share }

class QrResultSheet extends StatefulWidget {
  const QrResultSheet({super.key, required this.payload});
  final QrPayload payload;

  @override
  State<QrResultSheet> createState() => _QrResultSheetState();
}

class _QrResultSheetState extends State<QrResultSheet> {
  bool _password = false;
  String? _feedback;
  bool _raw = false;
  bool _wifiBusy = false;
  String? _wifiStatus;
  bool _wifiFallback = false;
  QrPayload get _payload => widget.payload;

  Future<void> _copy(String value, {bool sensitive = false}) async {
    try {
      await _qr.invokeMethod<void>('copy', {
        'value': value,
        'sensitive': sensitive,
      });
      if (mounted) setState(() => _feedback = 'Copied to clipboard.');
    } on PlatformException {
      if (mounted) setState(() => _feedback = 'Could not copy to clipboard.');
    }
  }

  Future<void> _connect(QrWifi wifi) async {
    setState(() {
      _wifiBusy = true;
      _wifiStatus = null;
      _feedback = null;
      _wifiFallback = false;
      _password = _raw = false;
    });
    String? status;
    try {
      status = await _qr.invokeMethod<String>('wifi', {
        'ssid': wifi.ssid,
        'security': wifi.security,
        'password': wifi.password,
        'hidden': wifi.hidden,
      });
    } on PlatformException {
      status = 'failed';
    }
    if (!mounted) return;
    setState(() {
      _wifiBusy = false;
      _wifiFallback = status != 'cancelled';
      _wifiStatus = switch (status) {
        'saved' =>
          'Network saved. Check Android Wi-Fi settings for connection status.',
        'exists' =>
          'This network is already saved. Check Android Wi-Fi settings for connection status.',
        'cancelled' => 'Network setup cancelled.',
        'unsupported' => 'Add this network manually in Android Wi-Fi settings.',
        _ =>
          'Android could not save the network. Try adding it in Wi-Fi settings.',
      };
    });
  }

  Future<void> _openWifiSettings() async {
    final launched = await _qr.invokeMethod<bool>('wifiSettings');
    if (mounted && launched != true) {
      message(context, 'Wi-Fi settings unavailable.');
    }
  }

  Future<void> _open(String label) async {
    if (_payload.kind == QrKind.website) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Open website?'),
          content: SingleChildScrollView(
            child: SelectableText(_payload.action!),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Open website'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
    }
    final opened = await _qr.invokeMethod<bool>('open', {
      'kind': _payload.kind.name,
      'value': _payload.action,
      'body': _payload.fields['Message'],
    });
    if (mounted && opened != true) {
      message(context, 'No app available to $label.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final kind = _payload.kind;
    final wifi = _payload.wifi;
    final (title, icon) = switch (kind) {
      QrKind.wifi => ('Wi-Fi network', Icons.wifi),
      QrKind.website => ('Website', Icons.language),
      QrKind.contact => ('Contact card', Icons.contact_page_outlined),
      QrKind.phone => ('Phone number', Icons.phone_outlined),
      QrKind.email => ('Email address', Icons.mail_outline),
      QrKind.sms => ('SMS message', Icons.sms_outlined),
      QrKind.location => ('Location', Icons.location_on_outlined),
      QrKind.payment => ('Payment QR', Icons.payments_outlined),
      QrKind.text => ('Text', Icons.notes),
      QrKind.unknown => ('Unrecognized QR', Icons.qr_code),
    };
    final action = switch (kind) {
      QrKind.website => ('Open website', Icons.open_in_new),
      QrKind.phone => ('Open dialer', Icons.phone_outlined),
      QrKind.email => ('Open email app', Icons.mail_outline),
      QrKind.sms => ('Open messaging app', Icons.sms_outlined),
      QrKind.location => ('Open maps', Icons.map_outlined),
      _ => null,
    };
    final plain = kind == QrKind.text || kind == QrKind.unknown;
    final sensitive =
        wifi != null || kind == QrKind.payment || kind == QrKind.unknown;
    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * .78,
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(icon, size: 23),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      title,
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                  if (kind != QrKind.unknown) _options(plain),
                  IconButton(
                    tooltip: 'Scan again',
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.qr_code_scanner),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              if (wifi != null) ...[
                _field(
                  'Network name',
                  wifi.ssid,
                  boxed: true,
                  buttons: [_copyButton('Copy network name', wifi.ssid)],
                ),
                _field(
                  'Security',
                  wifi.security == 'NOPASS' ? 'Open' : wifi.security,
                ),
                if (wifi.hidden) _field('Hidden network', 'Yes'),
                if (wifi.password.isNotEmpty)
                  _field(
                    'Password',
                    _password ? wifi.password : '••••••••',
                    boxed: true,
                    selectable: false,
                    buttons: [
                      IconButton(
                        tooltip: _password ? 'Hide password' : 'Show password',
                        onPressed: () => setState(() => _password = !_password),
                        icon: Icon(
                          _password
                              ? Icons.visibility_off_outlined
                              : Icons.visibility_outlined,
                        ),
                      ),
                      _copyButton(
                        'Copy password',
                        wifi.password,
                        sensitive: true,
                      ),
                    ],
                  ),
              ],
              for (final field in _payload.fields.entries)
                _field(
                  field.key,
                  field.value,
                  boxed: kind == QrKind.website,
                  buttons: switch (kind) {
                    QrKind.website => [_copyButton('Copy URL', field.value)],
                    QrKind.phone => [_copyButton('Copy number', field.value)],
                    QrKind.email => [_copyButton('Copy address', field.value)],
                    _ => const [],
                  },
                ),
              if (plain || _raw)
                _field(
                  kind == QrKind.text ? 'Content' : 'Raw QR',
                  _payload.raw,
                  boxed: true,
                  selectable: !sensitive,
                  buttons: [
                    _copyButton(
                      'Copy raw QR',
                      _payload.raw,
                      sensitive: sensitive,
                    ),
                  ],
                ),
              if (_feedback case final status?)
                Semantics(liveRegion: true, child: Text(status)),
              if (wifi != null)
                FilledButton.icon(
                  onPressed: _wifiBusy ? null : () => _connect(wifi),
                  icon: const Icon(Icons.wifi),
                  label: const Text('Connect to Wi-Fi'),
                )
              else if (action != null)
                FilledButton.icon(
                  onPressed: () => _open(action.$1.toLowerCase()),
                  icon: Icon(action.$2),
                  label: Text(action.$1),
                ),
              if (_wifiStatus case final status?)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(status),
                ),
              if (_wifiFallback)
                TextButton(
                  onPressed: _openWifiSettings,
                  child: const Text('Open Wi-Fi settings'),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _options(bool plain) => PopupMenuButton<_ResultOption>(
    tooltip: 'Result options',
    onSelected: (choice) {
      switch (choice) {
        case _ResultOption.raw:
          setState(() => _raw = !_raw);
        case _ResultOption.copyDetails:
          _copy(
            _payload.fields.entries
                .map((entry) => '${entry.key}: ${entry.value}')
                .join('\n'),
            sensitive: true,
          );
        case _ResultOption.share:
          SharePlus.instance.share(ShareParams(text: _payload.raw));
      }
    },
    itemBuilder: (context) => [
      if (!plain)
        PopupMenuItem(
          value: _ResultOption.raw,
          child: Text(_raw ? 'Hide raw QR' : 'Show raw QR'),
        ),
      if (_payload.kind == QrKind.payment)
        const PopupMenuItem(
          value: _ResultOption.copyDetails,
          child: Text('Copy payment details'),
        ),
      if (_payload.kind == QrKind.text)
        const PopupMenuItem(value: _ResultOption.share, child: Text('Share')),
    ],
  );

  Widget _copyButton(String label, String value, {bool sensitive = false}) =>
      IconButton(
        tooltip: label,
        onPressed: () => _copy(value, sensitive: sensitive),
        icon: const Icon(Icons.content_copy_outlined, size: 20),
      );

  Widget _field(
    String label,
    String value, {
    bool boxed = false,
    bool selectable = true,
    List<Widget> buttons = const [],
  }) {
    final theme = Theme.of(context);
    final style = theme.textTheme.bodyLarge?.copyWith(
      fontWeight: FontWeight.w600,
    );
    final data = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: theme.textTheme.labelMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 2),
        if (selectable)
          SelectableText(value, style: style)
        else
          Text(value, style: style),
      ],
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: boxed ? theme.colorScheme.surfaceContainerHighest : null,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Padding(
          padding: boxed
              ? const EdgeInsets.fromLTRB(12, 8, 2, 8)
              : EdgeInsets.zero,
          child: Row(
            children: [
              Expanded(child: data),
              ...buttons,
            ],
          ),
        ),
      ),
    );
  }
}
