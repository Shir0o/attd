import 'package:flutter/material.dart';

import '../../../core/design/app_radii.dart';
import '../../../core/design/app_typography.dart';
import '../../../core/design/widgets/conv_widgets.dart';
import '../domain/active_roster_index.dart';
import '../models/member.dart';
import 'add_guest_sheet.dart';

/// "Who is …?": picks the existing member a guest turned out to be. Pops with
/// that [Member], or null when closed.
///
/// People whose names share a word with the guest's come first; everyone else
/// follows A to Z, and the search narrows the whole list.
class MatchGuestSheet extends StatefulWidget {
  const MatchGuestSheet({
    super.key,
    required this.guestName,
    required this.members,
    this.rosterMemberIds,
  });

  final String guestName;
  final List<Member> members;

  /// Ids on this event's roster. When given, each person says whether they are
  /// on this event or would be added to it.
  final Set<String>? rosterMemberIds;

  @override
  State<MatchGuestSheet> createState() => _MatchGuestSheetState();
}

class _MatchGuestSheetState extends State<MatchGuestSheet> {
  final _searchController = TextEditingController();

  /// Live members, one per id, A to Z.
  late final List<Member> _members;

  /// The members who share a word with the guest's name, best first.
  late final List<Member> _likely;

  @override
  void initState() {
    super.initState();
    final seenIds = <String>{};
    _members = [
      for (final m in widget.members)
        if (m.deletedAt == null && m.id.isNotEmpty && seenIds.add(m.id)) m,
    ]..sort((a, b) => a.displayNameLowercase.compareTo(b.displayNameLowercase));

    final guestWords =
        ActiveRosterIndex.tokenizeName(widget.guestName.toLowerCase());
    final shared = {
      for (final m in _members) m.id: _sharedWords(guestWords, m),
    };
    _likely = _members.where((m) => shared[m.id]! > 0).toList()
      ..sort((a, b) {
        final byShared = shared[b.id]!.compareTo(shared[a.id]!);
        return byShared != 0
            ? byShared
            : a.displayNameLowercase.compareTo(b.displayNameLowercase);
      });
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  /// How many of [guestWords] appear in [member]'s name. A short form counts
  /// ("Sam" for "Samuel") from three letters up.
  static int _sharedWords(List<String> guestWords, Member member) {
    final words = ActiveRosterIndex.tokenizeName(member.displayNameLowercase);
    bool alike(String a, String b) =>
        a == b ||
        (a.length >= 3 && b.startsWith(a)) ||
        (b.length >= 3 && a.startsWith(b));
    return guestWords.where((g) => words.any((w) => alike(g, w))).length;
  }

  List<Member> _search(String query) {
    final rank = {
      for (final m in _members)
        m.id: ActiveRosterIndex.calculateMatchRankLowercased(
          m.displayNameLowercase,
          query,
        ),
    };
    return _members.where((m) => rank[m.id] != null).toList()
      ..sort((a, b) {
        final byRank = rank[a.id]!.compareTo(rank[b.id]!);
        return byRank != 0
            ? byRank
            : a.displayNameLowercase.compareTo(b.displayNameLowercase);
      });
  }

  Widget _row(Member member) {
    final roster = widget.rosterMemberIds;
    return MemberSuggestionRow(
      key: Key('matchGuestMember_${member.id}'),
      member: member,
      title: member.displayName,
      subtitle: roster == null
          ? ''
          : roster.contains(member.id)
              ? 'On this event'
              : 'Will be added to this event',
      icon: Icons.chevron_right_rounded,
      onTap: (_) => Navigator.of(context).pop(member),
    );
  }

  Widget _eyebrow(String text) => Padding(
        padding: const EdgeInsets.only(top: 16, bottom: 6),
        child: ConvEyebrow(text),
      );

  Widget _header() {
    final c = context.conv;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Center(
          child: Container(
            width: 36,
            height: 4,
            decoration: BoxDecoration(
              color: c.hair,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
        ),
        const SizedBox(height: 16),
        Text(
          'Who is ${widget.guestName}?',
          style: AppTypography.fraunces(
            fontSize: 24,
            fontWeight: FontWeight.w600,
            color: c.ink,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          'Their guest entry becomes this person\'s own attendance for this '
          'session. Other sessions stay as they are.',
          style: AppTypography.geist(fontSize: 14, color: c.ink2),
        ),
        const SizedBox(height: 16),
        ConvSearchField(
          fieldKey: const Key('matchGuestSearchField'),
          controller: _searchController,
          hintText: 'Search your members',
          onChanged: (_) => setState(() {}),
          onClear: () => setState(_searchController.clear),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.conv;
    final query = _searchController.text.trim().toLowerCase();

    final List<Widget Function()> items;
    if (query.isNotEmpty) {
      final found = _search(query);
      items = [
        () => found.isEmpty
            ? _eyebrow('No one by that name')
            : const SizedBox(height: 16),
        for (final m in found) () => _row(m),
      ];
    } else {
      final likelyIds = {for (final m in _likely) m.id};
      final rest = _members.where((m) => !likelyIds.contains(m.id));
      items = [
        if (_likely.isNotEmpty) () => _eyebrow('Similar names'),
        for (final m in _likely) () => _row(m),
        if (rest.isNotEmpty)
          () => _eyebrow(_likely.isEmpty ? 'Your members' : 'Everyone else'),
        for (final m in rest) () => _row(m),
      ];
    }

    return Container(
      height: MediaQuery.sizeOf(context).height * 0.85,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(color: c.bg, borderRadius: AppRadii.sheetR),
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      // The header scrolls with the names, so a short screen or large text
      // never squeezes the list out.
      child: ListView.builder(
        padding: const EdgeInsets.fromLTRB(24, 12, 24, 28),
        itemCount: items.length + 1,
        itemBuilder: (context, i) => i == 0 ? _header() : items[i - 1](),
      ),
    );
  }
}
