import 'package:flutify_app/services/auth/manual_login_input.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const value =
      'AQB3x_Zk9-TL0aV1qD3nWm8eYc2Rr5Tt7Uu9Ww1Xx3Yy5Zz7Aa9Bb1Cc3Dd5Ee7Ff9Gg';

  group('parseSpDcInput', () {
    test('takes a bare value, trimmed and unquoted', () {
      expect(parseSpDcInput(value), value);
      expect(parseSpDcInput('  $value \n'), value);
      expect(parseSpDcInput('"$value"'), value);
    });

    test('takes a sp_dc=value pair', () {
      expect(parseSpDcInput('sp_dc=$value'), value);
      expect(parseSpDcInput('sp_dc = "$value";'), value);
    });

    test('picks sp_dc out of a whole cookie string or header', () {
      expect(parseSpDcInput('sp_t=abc; sp_dc=$value; sp_key=xyz'), value);
      expect(parseSpDcInput('Cookie: sp_landing=1; sp_dc=$value'), value);
    });

    test('keeps padding at the end of a bare value', () {
      expect(parseSpDcInput('$value=='), '$value==');
    });

    test('rejects empty, too short, or cookies without sp_dc', () {
      expect(parseSpDcInput(''), isNull);
      expect(parseSpDcInput('abc'), isNull);
      expect(parseSpDcInput('sp_t=abc; sp_key=$value'), isNull);
      expect(parseSpDcInput('sp_dc='), isNull);
    });

    test('rejects values with spaces or non-cookie characters', () {
      expect(
        parseSpDcInput('${value.substring(0, 20)} ${value.substring(20)}'),
        isNull,
      );
      expect(parseSpDcInput('$value中'), isNull);
    });
  });

  group('parseUserAgentInput', () {
    const ua =
        'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
        '(KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36';

    test('empty means use the built-in one', () {
      expect(parseUserAgentInput(''), isNull);
      expect(parseUserAgentInput('   '), isNull);
      expect(parseUserAgentInput("''"), isNull);
    });

    test('trims, unquotes and drops a header name', () {
      expect(parseUserAgentInput('  "$ua"  '), ua);
      expect(parseUserAgentInput('User-Agent: $ua'), ua);
    });

    test('rejects line breaks, non-ASCII and overlong values', () {
      expect(
        () => parseUserAgentInput('$ua\nX-Other: 1'),
        throwsA(isA<InvalidUserAgentException>()),
      );
      expect(
        () => parseUserAgentInput('$ua 浏览器'),
        throwsA(isA<InvalidUserAgentException>()),
      );
      expect(
        () => parseUserAgentInput('a' * (maxManualUserAgentLength + 1)),
        throwsA(isA<InvalidUserAgentException>()),
      );
    });
  });
}
