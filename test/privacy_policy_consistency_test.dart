import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The policy is published in two places: `docs/PRIVACY_POLICY.md` (the
/// project site) and `privacy_policy.md` (the repository root). Their text
/// must not drift apart; the in-app summary must show the same date.
void main() {
  String policyBody(String path) {
    final text = File(path).readAsStringSync();
    final start = text.indexOf('**Effective Date:**');
    final end = text.indexOf('## 9. Contact Us');
    expect(start, isNonNegative, reason: '$path has no effective date');
    expect(end, greaterThan(start), reason: '$path has no contact section');
    return text.substring(start, end);
  }

  test('both privacy policy copies have the same text', () {
    expect(policyBody('privacy_policy.md'),
        policyBody('docs/PRIVACY_POLICY.md'));
  });

  test('the in-app summary shows the policy effective date', () {
    final date = RegExp(r'\*\*Effective Date:\*\* (.+)')
        .firstMatch(File('docs/PRIVACY_POLICY.md').readAsStringSync())!
        .group(1)!
        .trim();
    final settings = File(
      'lib/features/settings/presentation/settings_page.dart',
    ).readAsStringSync();
    expect(settings, contains("'Effective Date: $date'"));
  });
}
