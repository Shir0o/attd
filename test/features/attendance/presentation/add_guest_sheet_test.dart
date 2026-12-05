import 'package:attendance_tracker/core/design/widgets/conv_widgets.dart';
import 'package:attendance_tracker/features/attendance/models/member.dart';
import 'package:attendance_tracker/features/attendance/presentation/add_guest_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

typedef _Added = ({
  String name,
  bool isPresent,
  bool isGuest,
  Member? existing
});

void main() {
  final jon = Member(id: 'jon', displayName: 'Jon Reyes');
  final jonah = Member(id: 'jonah', displayName: 'Jonah Abel');

  Future<List<_Added>> pumpSheet(
    WidgetTester tester, {
    Set<String>? rosterMemberIds,
    List<Member>? availableMembers,
  }) async {
    final added = <_Added>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () => showModalBottomSheet<void>(
                context: context,
                isScrollControlled: true,
                builder: (_) => AddMemberSheet(
                  onAdd: (name, isPresent, isGuest, existing) => added.add((
                    name: name,
                    isPresent: isPresent,
                    isGuest: isGuest,
                    existing: existing,
                  )),
                  availableMembers: availableMembers ?? [jon, jonah],
                  rosterMemberIds: rosterMemberIds,
                ),
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    return added;
  }

  testWidgets('opens as "Add someone" with both submit pills', (tester) async {
    await pumpSheet(tester);
    expect(find.text('Add someone'), findsOneWidget);
    expect(find.byKey(const Key('addSheetAddToRoster')), findsOneWidget);
    expect(find.byKey(const Key('addSheetMarkGuest')), findsOneWidget);
  });

  testWidgets('only the violet "Add to roster" pill presses in', (
    tester,
  ) async {
    await pumpSheet(tester);
    expect(
      find.descendant(
        of: find.byKey(const Key('addSheetAddToRoster')),
        matching: find.byType(ConvPressable),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const Key('addSheetMarkGuest')),
        matching: find.byType(ConvPressable),
      ),
      findsNothing,
    );
  });

  testWidgets('submit pills do nothing until a name is typed', (tester) async {
    final added = await pumpSheet(tester);
    await tester.tap(find.byKey(const Key('addSheetAddToRoster')));
    await tester.tap(find.byKey(const Key('addSheetMarkGuest')));
    await tester.pumpAndSettle();

    expect(added, isEmpty);
    expect(find.text('Add someone'), findsOneWidget);
  });

  testWidgets('"Add to roster" adds a new present member and closes',
      (tester) async {
    final added = await pumpSheet(tester);
    await tester.enterText(
        find.byKey(const Key('addSheetNameField')), 'Ana Li');
    await tester.tap(find.byKey(const Key('addSheetAddToRoster')));
    await tester.pumpAndSettle();

    expect(added.single.name, 'Ana Li');
    expect(added.single.isPresent, isTrue);
    expect(added.single.isGuest, isFalse);
    expect(added.single.existing, isNull);
    expect(find.text('Add someone'), findsNothing);
  });

  testWidgets('"Mark as guest" adds a present guest and closes',
      (tester) async {
    final added = await pumpSheet(tester);
    await tester.enterText(
        find.byKey(const Key('addSheetNameField')), 'Ana Li');
    await tester.tap(find.byKey(const Key('addSheetMarkGuest')));
    await tester.pumpAndSettle();

    expect(added.single.isGuest, isTrue);
    expect(added.single.isPresent, isTrue);
    expect(find.text('Add someone'), findsNothing);
  });

  testWidgets('the keyboard action adds to the roster', (tester) async {
    final added = await pumpSheet(tester);
    await tester.enterText(
        find.byKey(const Key('addSheetNameField')), 'Ana Li');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();

    expect(added.single.isGuest, isFalse);
  });

  testWidgets('tapping a suggested member marks them here in one tap',
      (tester) async {
    final added = await pumpSheet(tester);
    await tester.enterText(find.byKey(const Key('addSheetNameField')), 'jon');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('addSheetSuggestion_jon')));
    await tester.pumpAndSettle();

    expect(added.single.existing, jon);
    expect(added.single.isPresent, isTrue);
    expect(find.text('Add someone'), findsNothing);
  });

  testWidgets('suggestions say whether the person is on this event',
      (tester) async {
    await pumpSheet(tester, rosterMemberIds: {'jonah'});
    await tester.enterText(find.byKey(const Key('addSheetNameField')), 'jon');
    await tester.pumpAndSettle();

    expect(find.text('Reyes · Not on this event'), findsOneWidget);
    expect(find.text('Abel · On this event'), findsOneWidget);
  });

  testWidgets('suggestions show the given name over the surname',
      (tester) async {
    await pumpSheet(tester);
    await tester.enterText(find.byKey(const Key('addSheetNameField')), 'jon');
    await tester.pumpAndSettle();

    final row = find.byKey(const Key('addSheetSuggestion_jon'));
    expect(
        find.descendant(of: row, matching: find.text('Jon')), findsOneWidget);
    expect(
      find.descendant(of: row, matching: find.text('Reyes')),
      findsOneWidget,
    );
    expect(find.text('Jon Reyes'), findsNothing);
    expect(find.textContaining('Loner'), findsNothing);
  });

  testWidgets('a single-name suggestion has no surname subtitle',
      (tester) async {
    await pumpSheet(tester,
        availableMembers: [Member(id: 'cher', displayName: 'Cher')]);
    await tester.enterText(find.byKey(const Key('addSheetNameField')), 'che');
    await tester.pumpAndSettle();

    final row = find.byKey(const Key('addSheetSuggestion_cher'));
    expect(
        find.descendant(of: row, matching: find.text('Cher')), findsOneWidget);
    expect(find.descendant(of: row, matching: find.byType(Text)),
        findsNWidgets(2));
  });

  group('a submit pops with the control used and where it was', () {
    late Future<AddMemberSheetResult?> result;

    Future<void> openForResult(WidgetTester tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () =>
                    result = showModalBottomSheet<AddMemberSheetResult>(
                  context: context,
                  isScrollControlled: true,
                  builder: (_) => AddMemberSheet(
                    onAdd: (name, isPresent, isGuest, existing) {},
                    availableMembers: [jon],
                  ),
                ),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
    }

    Future<void> expectResult(
      WidgetTester tester,
      Finder control,
      AddMemberSheetControl expected, {
      Future<void> Function()? submit,
    }) async {
      final rect = tester.getRect(control);
      if (submit != null) {
        await submit();
      } else {
        await tester.tap(control);
      }
      await tester.pumpAndSettle();
      final popped = await result;
      expect(popped?.control, expected);
      expect(popped?.rect, rect);
    }

    testWidgets('"Add to roster"', (tester) async {
      await openForResult(tester);
      await tester.enterText(find.byKey(const Key('addSheetNameField')), 'A');
      await expectResult(
        tester,
        find.byKey(const Key('addSheetAddToRoster')),
        AddMemberSheetControl.addToRoster,
      );
    });

    testWidgets('the keyboard action reports the "Add to roster" pill',
        (tester) async {
      await openForResult(tester);
      await tester.enterText(find.byKey(const Key('addSheetNameField')), 'A');
      await expectResult(
        tester,
        find.byKey(const Key('addSheetAddToRoster')),
        AddMemberSheetControl.addToRoster,
        submit: () => tester.testTextInput.receiveAction(TextInputAction.done),
      );
    });

    testWidgets('"Mark as guest"', (tester) async {
      await openForResult(tester);
      await tester.enterText(find.byKey(const Key('addSheetNameField')), 'A');
      await expectResult(
        tester,
        find.byKey(const Key('addSheetMarkGuest')),
        AddMemberSheetControl.markGuest,
      );
    });

    testWidgets('a suggested member row', (tester) async {
      await openForResult(tester);
      await tester.enterText(find.byKey(const Key('addSheetNameField')), 'jon');
      await tester.pumpAndSettle();
      await expectResult(
        tester,
        find.byKey(const Key('addSheetSuggestion_jon')),
        AddMemberSheetControl.existingMember,
      );
    });

    testWidgets('a cancel pops with null', (tester) async {
      await openForResult(tester);
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();
      expect(await result, isNull);
    });
  });

  group('at 320x568 with large text the submit pills stack', () {
    void useNarrowLargeText(WidgetTester tester, double textScale) {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = textScale;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
        tester.platformDispatcher.clearTextScaleFactorTestValue();
      });
    }

    Future<void> openSheet(WidgetTester tester, double textScale) async {
      useNarrowLargeText(tester, textScale);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () => showModalBottomSheet<void>(
                  context: context,
                  isScrollControlled: true,
                  builder: (_) => AddMemberSheet(
                    onAdd: (name, isPresent, isGuest, existing) {},
                    availableMembers: const [],
                  ),
                ),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
    }

    Future<Future<AddMemberSheetResult?>> openForResult(
      WidgetTester tester,
      double textScale,
    ) async {
      useNarrowLargeText(tester, textScale);
      late Future<AddMemberSheetResult?> result;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () =>
                    result = showModalBottomSheet<AddMemberSheetResult>(
                  context: context,
                  isScrollControlled: true,
                  builder: (_) => AddMemberSheet(
                    onAdd: (name, isPresent, isGuest, existing) {},
                    availableMembers: const [],
                  ),
                ),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      return result;
    }

    for (final scale in [1.6, 2.0]) {
      testWidgets('${scale}x: pills stack vertically and no label is clipped',
          (tester) async {
        await openSheet(tester, scale);

        final roster = find.byKey(const Key('addSheetAddToRoster'));
        final guest = find.byKey(const Key('addSheetMarkGuest'));
        final rosterRect = tester.getRect(roster);
        final guestRect = tester.getRect(guest);
        final rosterLabel = tester.getRect(find.text('Add to roster'));
        final guestLabel = tester.getRect(find.text('Mark as guest'));

        // Stacked: "Add to roster" first, "Mark as guest" below it, no overlap.
        expect(rosterRect.bottom, lessThan(guestRect.top));
        expect(rosterRect.left, guestRect.left);
        expect(rosterRect.width, guestRect.width);

        // The pill grows to fit its label rather than clipping it.
        expect(rosterRect.height, greaterThanOrEqualTo(52));
        expect(guestRect.height, greaterThanOrEqualTo(52));
        expect(rosterRect.height, greaterThan(rosterLabel.height));
        expect(guestRect.height, greaterThan(guestLabel.height));
        expect(rosterRect.top, lessThanOrEqualTo(rosterLabel.top));
        expect(rosterRect.bottom, greaterThanOrEqualTo(rosterLabel.bottom));
        expect(guestRect.top, lessThanOrEqualTo(guestLabel.top));
        expect(guestRect.bottom, greaterThanOrEqualTo(guestLabel.bottom));
        expect(tester.takeException(), isNull);
      });

      testWidgets('${scale}x: each stacked pill reports its exact rect',
          (tester) async {
        for (final (key, control) in [
          (
            const Key('addSheetAddToRoster'),
            AddMemberSheetControl.addToRoster,
          ),
          (
            const Key('addSheetMarkGuest'),
            AddMemberSheetControl.markGuest,
          ),
        ]) {
          final result = await openForResult(tester, scale);
          await tester.enterText(
            find.byKey(const Key('addSheetNameField')),
            'Zed',
          );
          await tester.pumpAndSettle();

          await tester.ensureVisible(find.byKey(key));
          await tester.pumpAndSettle();
          final rect = tester.getRect(find.byKey(key));

          await tester.tap(find.byKey(key));
          await tester.pumpAndSettle();

          final popped = await result;
          expect(popped?.control, control);
          expect(popped?.rect, rect);
          expect(tester.takeException(), isNull);
        }
      });
    }
  });
}
