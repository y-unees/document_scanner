import 'dart:convert';

enum QrKind {
  wifi,
  website,
  contact,
  phone,
  email,
  sms,
  location,
  payment,
  text,
  unknown,
}

typedef QrWifi = ({String ssid, String security, String password, bool hidden});

class QrPayload {
  const QrPayload(
    this.raw,
    this.kind, {
    this.fields = const {},
    this.action,
    this.wifi,
  });

  final String raw;
  final QrKind kind;
  final Map<String, String> fields;
  final String? action;
  final QrWifi? wifi;

  static QrPayload parse(String raw) {
    final value = raw.trim();
    final scheme = RegExp(
      r'^([a-z][a-z0-9+.-]*):',
      caseSensitive: false,
    ).firstMatch(value)?.group(1)?.toLowerCase();
    final data = scheme == null ? value : value.substring(scheme.length + 1);
    final unknown = QrPayload(raw, QrKind.unknown);
    switch (scheme) {
      case 'wifi':
        final parts = _delimited(data);
        final ssid = parts?['S'];
        final security = (parts?['T'] ?? 'NOPASS').toUpperCase();
        final password = parts?['P'] ?? '';
        final hidden = (parts?['H'] ?? 'false').toLowerCase();
        if (ssid == null ||
            ssid.isEmpty ||
            security.isEmpty ||
            (security == 'NOPASS' ? password.isNotEmpty : password.isEmpty) ||
            !{'true', 'false'}.contains(hidden)) {
          return unknown;
        }
        return QrPayload(
          raw,
          QrKind.wifi,
          wifi: (
            ssid: ssid,
            security: security,
            password: password,
            hidden: hidden == 'true',
          ),
        );
      case 'http':
      case 'https':
        final uri = Uri.tryParse(value);
        if (uri == null ||
            !uri.hasAuthority ||
            uri.host.isEmpty ||
            uri.userInfo.isNotEmpty ||
            RegExp(r'[\s\x00-\x1f\x7f\\]').hasMatch(value)) {
          return unknown;
        }
        return QrPayload(
          raw,
          QrKind.website,
          fields: {'URL': value},
          action: value,
        );
      case 'tel':
        return _phone.hasMatch(data)
            ? QrPayload(
                raw,
                QrKind.phone,
                fields: {'Phone': data},
                action: data,
              )
            : unknown;
      case 'mailto':
        final address = _decode(data.split('?').first);
        return address != null && _email.hasMatch(address)
            ? QrPayload(
                raw,
                QrKind.email,
                fields: {'Email': address},
                action: address,
              )
            : unknown;
      case 'sms':
      case 'smsto':
        final separator = scheme == 'sms' ? '?' : ':';
        final split = data.indexOf(separator);
        final phone = split < 0 ? data : data.substring(0, split);
        if (!_phone.hasMatch(phone)) return unknown;
        final extra = split < 0 ? '' : data.substring(split + 1);
        final body = scheme == 'sms' ? (_parameters(extra)?['body']) : extra;
        return QrPayload(
          raw,
          QrKind.sms,
          fields: {
            'Phone': phone,
            if (body != null && body.isNotEmpty) 'Message': body,
          },
          action: phone,
        );
      case 'geo':
        final pair = data.split('?').first.split(',');
        final latitude = pair.length == 2 ? double.tryParse(pair[0]) : null;
        final longitude = pair.length == 2 ? double.tryParse(pair[1]) : null;
        if (latitude == null ||
            longitude == null ||
            !latitude.isFinite ||
            !longitude.isFinite ||
            latitude.abs() > 90 ||
            longitude.abs() > 180) {
          return unknown;
        }
        return QrPayload(
          raw,
          QrKind.location,
          fields: {'Latitude': '$latitude', 'Longitude': '$longitude'},
          action: '$latitude,$longitude',
        );
      case 'upi':
        final uri = Uri.tryParse(value);
        final parameters = _parameters(uri?.query ?? '');
        final recipient = parameters?['pa'];
        if (uri?.host != 'pay' ||
            recipient == null ||
            !_email.hasMatch(recipient)) {
          return unknown;
        }
        return QrPayload(
          raw,
          QrKind.payment,
          fields: {
            'Format': 'UPI',
            'Recipient address': recipient,
            for (final (key, label) in [
              ('pn', 'Recipient'),
              ('am', 'Amount'),
              ('cu', 'Currency'),
              ('tr', 'Reference'),
            ])
              if (parameters![key]?.isNotEmpty == true) label: parameters[key]!,
          },
        );
      case 'begin':
        if (!value.toUpperCase().startsWith('BEGIN:VCARD')) return unknown;
        final fields = <String, String>{};
        final lines = value
            .replaceAll(RegExp(r'\r?\n[ \t]'), '')
            .split(RegExp(r'\r?\n'));
        if (lines.last.toUpperCase() != 'END:VCARD') return unknown;
        for (final line in lines) {
          final split = line.indexOf(':');
          if (split < 0) continue;
          final key = line
              .substring(0, split)
              .split(';')
              .first
              .split('.')
              .last
              .toUpperCase();
          final label = switch (key) {
            'FN' => 'Name',
            'TEL' => 'Phone',
            'EMAIL' => 'Email',
            'ORG' => 'Organization',
            _ => null,
          };
          if (label != null) {
            final field = line
                .substring(split + 1)
                .replaceAllMapped(
                  RegExp(r'\\([nN,;\\])'),
                  (match) => match[1]!.toLowerCase() == 'n' ? '\n' : match[1]!,
                );
            fields.update(
              label,
              (current) => '$current\n$field',
              ifAbsent: () => field,
            );
          }
        }
        return fields.isEmpty
            ? unknown
            : QrPayload(raw, QrKind.contact, fields: fields);
      case 'mecard':
        final parts = _delimited(data);
        final fields = {
          for (final (key, label) in [
            ('N', 'Name'),
            ('TEL', 'Phone'),
            ('EMAIL', 'Email'),
          ])
            if (parts?[key]?.isNotEmpty == true) label: parts![key]!,
        };
        return fields.isEmpty
            ? unknown
            : QrPayload(raw, QrKind.contact, fields: fields);
      case null:
        if (value.startsWith('000201')) {
          final fields = _emvFields(value);
          return fields == null
              ? unknown
              : QrPayload(raw, QrKind.payment, fields: fields);
        }
        if (_email.hasMatch(value)) {
          return QrPayload(
            raw,
            QrKind.email,
            fields: {'Email': value},
            action: value,
          );
        }
        return QrPayload(raw, QrKind.text);
      default:
        return unknown;
    }
  }
}

final _phone = RegExp(r'^\+?[0-9(). -]{3,32}$');
final _email = RegExp(r'^[^\s@?/:]+@[^\s@?/:]+$');

String? _decode(String value) {
  try {
    return Uri.decodeComponent(value);
  } on FormatException {
    return null;
  } on ArgumentError {
    return null;
  }
}

Map<String, String>? _parameters(String query) {
  try {
    return Uri.splitQueryString(query);
  } on FormatException {
    return null;
  } on ArgumentError {
    return null;
  }
}

Map<String, String>? _delimited(String input) {
  final fields = <String, String>{};
  var key = StringBuffer();
  var value = StringBuffer();
  var inValue = false;
  var escape = false;
  for (final character in '$input;'.split('')) {
    if (escape) {
      if (!const ['\\', ';', ':', ',', '"'].contains(character)) return null;
      (inValue ? value : key).write(character);
      escape = false;
    } else if (character == r'\') {
      escape = true;
    } else if (character == ':' && !inValue) {
      inValue = true;
    } else if (character == ';') {
      if (inValue && key.isNotEmpty && !fields.containsKey(key.toString())) {
        fields[key.toString()] = value.toString();
      } else if (inValue || key.isNotEmpty) {
        return null;
      }
      key = StringBuffer();
      value = StringBuffer();
      inValue = false;
    } else {
      (inValue ? value : key).write(character);
    }
  }
  return inValue || key.isNotEmpty ? null : fields;
}

Map<String, String>? _emvFields(String value) {
  // EMV merchant-presented data objects use two-digit identifiers and lengths.
  final bytes = utf8.encode(value);
  final fields = <String, String>{};
  var offset = 0;
  while (offset + 4 <= bytes.length) {
    final header = String.fromCharCodes(bytes, offset, offset + 4);
    if (!RegExp(r'^[0-9]{4}$').hasMatch(header)) return null;
    final key = header.substring(0, 2);
    final start = offset + 4;
    offset = start + int.parse(header.substring(2));
    if (offset > bytes.length || offset == start || fields.containsKey(key)) {
      return null;
    }
    if (key == '63') {
      if (header != '6304' || offset != bytes.length) return null;
      final checksum = String.fromCharCodes(bytes, start, offset);
      var crc = 0xffff;
      for (final byte in bytes.take(start)) {
        crc ^= byte << 8;
        for (var bit = 0; bit < 8; bit++) {
          crc = ((crc << 1) ^ ((crc & 0x8000) == 0 ? 0 : 0x1021)) & 0xffff;
        }
      }
      if (crc.toRadixString(16).padLeft(4, '0').toUpperCase() != checksum ||
          fields['00'] != '01' ||
          fields['59']?.isNotEmpty != true) {
        return null;
      }
      return {
        'Format': 'EMV merchant QR',
        for (final (id, label) in [
          ('59', 'Merchant'),
          ('60', 'City'),
          ('53', 'Currency code'),
          ('54', 'Amount'),
        ])
          if (fields.containsKey(id)) label: fields[id]!,
      };
    }
    try {
      fields[key] = utf8.decode(bytes.sublist(start, offset));
    } on FormatException {
      return null;
    }
  }
  return null;
}

class QrResultGate {
  String? _last;
  DateTime? _lastSeen;
  bool showing = false;

  bool accept(String value, DateTime now, {bool fromGallery = false}) {
    if (showing) return false;
    final duplicate =
        !fromGallery &&
        _last == value &&
        _lastSeen != null &&
        now.difference(_lastSeen!) < const Duration(seconds: 1);
    _last = value;
    _lastSeen = now;
    if (duplicate) return false;
    return showing = true;
  }

  void dismiss(DateTime now) {
    showing = false;
    _lastSeen = now;
  }

  void clear() {
    showing = false;
    _last = null;
    _lastSeen = null;
  }
}
