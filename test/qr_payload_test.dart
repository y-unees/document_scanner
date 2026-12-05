import 'package:flutter_test/flutter_test.dart';
import 'package:scanflow/features/qr/qr_payload.dart';

void main() {
  test('Wi-Fi decodes credentials, escapes, open and hidden networks', () {
    const code = r'WIFI:T:WPA;S:Test\;room\:1;P:qa\\pass\,123\";H:true;;';
    final result = QrPayload.parse(code);
    expect(result.raw, code);
    expect(result.wifi, (
      ssid: 'Test;room:1',
      security: 'WPA',
      password: r'qa\pass,123"',
      hidden: true,
    ));
    expect(
      QrPayload.parse('WIFI:T:WPA2;S:Test;P:testing123;;').wifi?.security,
      'WPA2',
    );
    expect(QrPayload.parse('WIFI:T:nopass;S:Guest;;').wifi?.password, '');
    for (final value in [
      'WIFI:T:WPA;S:Test;;',
      'WIFI:T:nopass;P:password;;',
      'WIFI:T:nopass;S:Guest;H:maybe;;',
      r'WIFI:S:Trailing\',
      'WIFI:S:One;S:Two;;',
    ]) {
      final parsed = QrPayload.parse(value);
      expect(parsed.kind, QrKind.unknown);
      expect(parsed.raw, value);
    }
  });

  test('recognizes standard formats and retains the exact raw string', () {
    for (final (source, kind) in [
      (' https://example.com/a?x=1 ', QrKind.website),
      (
        'BEGIN:VCARD\nVERSION:3.0\nFN:Test Person\nTEL:+123456789\nEND:VCARD',
        QrKind.contact,
      ),
      ('MECARD:N:Test,Person;TEL:123456789;;', QrKind.contact),
      ('tel:+123456789', QrKind.phone),
      ('mailto:test%40example.com', QrKind.email),
      ('SMSTO:+123456789:Hello: test', QrKind.sms),
      ('sms:+123456789?body=Hello%20test', QrKind.sms),
      ('geo:27.7,85.3', QrKind.location),
      ('upi://pay?pa=fixture%40bank&pn=Test&am=10&cu=INR', QrKind.payment),
      ('  Offline QR\n', QrKind.text),
    ]) {
      final result = QrPayload.parse(source);
      expect(result.kind, kind, reason: source);
      expect(result.raw, source);
    }
    expect(
      QrPayload.parse('SMSTO:1234:Hello: test').fields['Message'],
      'Hello: test',
    );
    expect(
      QrPayload.parse('upi://pay?pa=test%40bank').fields['Recipient address'],
      'test@bank',
    );
  });

  test(
    'recognizes checksummed EMV merchant data and rejects a corrupt CRC',
    () {
      const prefix = '000201530384054041.505904TEST6004CITY6304';
      var crc = 0xffff;
      for (final byte in prefix.codeUnits) {
        crc ^= byte << 8;
        for (var bit = 0; bit < 8; bit++) {
          crc = ((crc << 1) ^ ((crc & 0x8000) == 0 ? 0 : 0x1021)) & 0xffff;
        }
      }
      final good = prefix + crc.toRadixString(16).padLeft(4, '0').toUpperCase();
      expect(QrPayload.parse(good).fields['Merchant'], 'TEST');
      expect(QrPayload.parse(good).fields['Amount'], '1.50');
      expect(QrPayload.parse('${good}0').kind, QrKind.unknown);
      expect(QrPayload.parse('${prefix}0000').kind, QrKind.unknown);
    },
  );

  test('unsafe URLs and proprietary banking data never get an action', () {
    for (final raw in [
      'javascript:alert(1)',
      'file:///etc/hosts',
      'intent://open',
      'data:text/html,test',
      'https://good.test@bad.test',
      'https://exa mple.com',
      'geo:106,45',
      'upi://collect?pa=test@bank',
      'demo-bank:unverified-data',
    ]) {
      final result = QrPayload.parse(raw);
      expect(result.kind, QrKind.unknown, reason: raw);
      expect(result.action, isNull);
      expect(result.raw, raw);
    }
  });

  test('result gate pauses while showing and ignores a code held in view', () {
    final gate = QrResultGate();
    final start = DateTime(2026);
    expect(gate.accept('one', start), isTrue);
    expect(gate.accept('two', start), isFalse);
    gate.dismiss(start);
    expect(
      gate.accept('one', start.add(const Duration(milliseconds: 200))),
      isFalse,
    );
    expect(
      gate.accept('one', start.add(const Duration(milliseconds: 600))),
      isFalse,
    );
    expect(gate.accept('one', start.add(const Duration(seconds: 2))), isTrue);
    gate.dismiss(start);
    expect(gate.accept('one', start, fromGallery: true), isTrue);
    gate.clear();
    expect(gate.accept('one', start), isTrue);
  });
}
