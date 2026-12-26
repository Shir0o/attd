import 'package:attendance_tracker/features/settings/data/apps_script_boilerplate.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Apps Script boilerplate verifies the shared sync token before writes',
      () {
    expect(appsScriptSyncBoilerplate, contains('PropertiesService'));
    expect(appsScriptSyncBoilerplate, contains('ATTENDANCE_SYNC_TOKEN'));
    expect(appsScriptSyncBoilerplate, contains('data.syncToken'));
    expect(appsScriptSyncBoilerplate, contains('tokensMatch'));
    final authCheck = appsScriptSyncBoilerplate.indexOf('tokensMatch');
    final wipe = appsScriptSyncBoilerplate.indexOf('clearContent');
    expect(authCheck, isNonNegative);
    expect(wipe, isNonNegative);
    expect(authCheck, lessThan(wipe));
  });
}
