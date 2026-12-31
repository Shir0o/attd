import 'package:attendance_tracker/core/design/app_theme.dart';
import 'package:attendance_tracker/features/attendance/models/member.dart';
import 'package:attendance_tracker/features/attendance/presentation/match_guest_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final members = [
    Member(id: 'zed', displayName: 'Zed Young'),
    Member(id: 'amy', displayName: 'Amy Stone'),
    Member(id: 'sam', displayName: 'Samuel Rivers'),
    Member(id: 'samlee', displayName: 'Sam Lee'),
    Member(id: 'amy', displayName: 'Amy Stone'),
    Member(id: 'gone', displayName: 'Sam Gone', deletedAt: DateTime(2026)),
  ];

  Future<Member? Function()> open(
    WidgetTester tester, {
    String guestName = 'Sam Lee',
    Set<String>? rosterMemberIds,
  }) async {
    Member? picked;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme(),
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async => picked = await showModalBottomSheet<Member>(
              context: context,
              isScrollControlled: true,
              builder: (_) => MatchGuestSheet(
                guestName: guestName,
                members: members,
                rosterMemberIds: rosterMemberIds,
              ),
            ),
            child: const Text('Open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    return () => picked;
  }

  /// The listed member ids, top to bottom.
  List<String> listed(WidgetTester tester) => [
        for (final e in find
            .byWidgetPredicate((w) =>
                w.key is ValueKey<String> &&
                (w.key! as ValueKey<String>)
                    .value
                    .startsWith('matchGuestMember_'))
            .evaluate())
          (e.widget.key! as ValueKey<String>).value.split('_').last,
      ];

  testWidgets('lists similar names first, then everyone else A to Z', (
    tester,
  ) async {
    await open(tester);

    expect(find.text('Who is Sam Lee?'), findsOneWidget);
    expect(listed(tester), ['samlee', 'sam', 'amy', 'zed']);
    expect(find.text('SIMILAR NAMES'), findsOneWidget);
    expect(find.text('EVERYONE ELSE'), findsOneWidget);
  });

  testWidgets('lists everyone when no name is similar', (tester) async {
    await open(tester, guestName: 'Bo');

    expect(listed(tester), ['amy', 'samlee', 'sam', 'zed']);
    expect(find.text('YOUR MEMBERS'), findsOneWidget);
    expect(find.text('SIMILAR NAMES'), findsNothing);
  });

  testWidgets('says who would be added to the event', (tester) async {
    await open(tester, rosterMemberIds: {'amy', 'zed', 'sam'});

    expect(find.text('On this event'), findsNWidgets(3));
    expect(find.text('Will be added to this event'), findsOneWidget);
  });

  testWidgets('search narrows the list and a tap picks the person', (
    tester,
  ) async {
    final picked = await open(tester);

    await tester.enterText(
      find.byKey(const Key('matchGuestSearchField')),
      'st',
    );
    await tester.pumpAndSettle();
    expect(listed(tester), ['amy']);

    await tester.tap(find.text('Amy Stone'));
    await tester.pumpAndSettle();
    expect(picked()?.id, 'amy');
  });

  testWidgets('says when a search finds no one, and clearing brings all back', (
    tester,
  ) async {
    await open(tester);

    await tester.enterText(
      find.byKey(const Key('matchGuestSearchField')),
      'nobody',
    );
    await tester.pumpAndSettle();
    expect(listed(tester), isEmpty);
    expect(find.text('NO ONE BY THAT NAME'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.clear_rounded));
    await tester.pumpAndSettle();
    expect(listed(tester), hasLength(4));
  });

  testWidgets('is readable and tappable', (tester) async {
    final semantics = tester.ensureSemantics();
    await open(tester, rosterMemberIds: {'amy'});

    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(textContrastGuideline));
    semantics.dispose();
  });
}
