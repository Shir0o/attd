import 'package:flutter/material.dart';

import '../../../core/design/app_colors.dart';
import '../../../core/design/app_radii.dart';
import '../../../core/design/app_shimmer.dart';
import '../../../core/design/app_typography.dart';
import '../../../core/design/widgets/conv_widgets.dart';
import '../domain/active_roster_index.dart';
import '../models/attendance_status.dart';
import '../models/member.dart';
import '../utils/session_roster_utils.dart';
import '../../../data/session.dart';

typedef MemberToggle = Future<void> Function(Member member, bool isPresent);

/// The roster list on the session summary page: members grouped by status
/// (present, then absent), with a name search filter, tap-to-flip, and a
/// per-row menu for editing or removing a person.
class AttendanceRosterList extends StatefulWidget {
  const AttendanceRosterList({
    super.key,
    required this.session,
    required this.members,
    required this.onToggle,
    this.onEdit,
    this.onRemove,
    this.onMatchGuest,
    this.showSearch = true,
    this.shrinkWrap = false,
    this.disableAnimations = false,
  });

  final Session session;
  final List<Member> members;
  final MemberToggle onToggle;

  final void Function(Member member)? onEdit;
  final void Function(Member member)? onRemove;

  /// Offered on visitors only: says which existing member a guest is.
  final void Function(Member member)? onMatchGuest;
  final bool showSearch;

  /// When true, the roster shrink-wraps its rows instead of scrolling, for
  /// placement inside a parent scroll view on compact / large-text layouts.
  final bool shrinkWrap;

  /// When true, skips the 800ms skeleton frame and disables shimmer animation.
  /// Set by widget tests to keep `pumpAndSettle` from hanging on the
  /// indefinitely-repeating shimmer controller.
  final bool disableAnimations;

  @override
  State<AttendanceRosterList> createState() => _AttendanceRosterListState();
}

class _AttendanceRosterListState extends State<AttendanceRosterList> {
  String _query = '';
  final TextEditingController _searchController = TextEditingController();
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    if (widget.disableAnimations) {
      _isLoading = false;
    } else {
      Future.delayed(const Duration(milliseconds: 800), () {
        if (mounted) setState(() => _isLoading = false);
      });
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  late ActiveRosterIndex _rosterIndex = _buildIndex();

  ActiveRosterIndex _buildIndex() => ActiveRosterIndex(members: widget.members);

  @override
  void didUpdateWidget(AttendanceRosterList oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.members != oldWidget.members) {
      _rosterIndex = _buildIndex();
    }
  }

  SessionRoster _buildRoster() => SessionRoster(widget.session, widget.members);

  bool _matchesQuery(String valueLower) =>
      _rosterIndex.matchesLowercased(valueLower, _query);

  @override
  Widget build(BuildContext context) {
    return SkeletonSwitcher(
      loading: _isLoading,
      disableAnimations: widget.disableAnimations,
      skeleton: _buildSkeleton(context.conv),
      child: _buildContent(context),
    );
  }

  Widget _buildContent(BuildContext context) {
    final c = context.conv;
    final roster = _buildRoster();

    final searchField = Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (widget.showSearch) ...[
            ConvSearchField(
              fieldKey: const Key('rosterSearchField'),
              controller: _searchController,
              hintText: 'Search by name',
              onChanged: (v) => setState(() => _query = v.trim().toLowerCase()),
              onClear: () {
                _searchController.clear();
                setState(() => _query = '');
              },
            ),
          ],
        ],
      ),
    );
    final statusList = _buildStatusList(roster, c);

    if (widget.shrinkWrap) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [searchField, statusList],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        searchField,
        Expanded(
          child: statusList,
        ),
      ],
    );
  }

  Widget _buildSkeleton(ConvocationColors c) {
    final disable = widget.disableAnimations;
    final rows = ListView.separated(
      padding: EdgeInsets.zero,
      shrinkWrap: widget.shrinkWrap,
      physics: widget.shrinkWrap ? const NeverScrollableScrollPhysics() : null,
      primary: widget.shrinkWrap ? false : null,
      itemCount: 6,
      separatorBuilder: (_, __) => const SizedBox(height: 10),
      itemBuilder: (_, __) => AppShimmer(
        width: double.infinity,
        height: 56,
        borderRadius: AppRadii.compactR,
        disableAnimations: disable,
      ),
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: widget.shrinkWrap ? MainAxisSize.min : MainAxisSize.max,
        children: [
          if (widget.showSearch) ...[
            AppShimmer(
              width: double.infinity,
              height: 48,
              borderRadius: AppRadii.compactR,
              disableAnimations: disable,
            ),
            const SizedBox(height: 12),
          ],
          if (widget.shrinkWrap) rows else Expanded(child: rows),
        ],
      ),
    );
  }

  Widget _buildStatusList(SessionRoster roster, ConvocationColors c) {
    // The roster is keyed by member id, so a member stored under more than
    // one family record is still listed once.
    final filtered = roster.sortedMembers
        .where((m) => _matchesQuery(m.displayNameLowercase))
        .toList();
    final present = filtered
        .where((m) => roster.getStatus(m) == AttendanceStatus.present)
        .toList();
    final absent = filtered
        .where((m) => roster.getStatus(m) == AttendanceStatus.absent)
        .toList();

    if (present.isEmpty && absent.isEmpty) {
      return _emptyState(c);
    }

    final children = <Widget>[];
    if (present.isNotEmpty) {
      children.add(
        const Padding(
          padding: EdgeInsets.fromLTRB(16, 4, 16, 0),
          child: ConvSectionLabel(
            label: 'Marked Present',
            tone: ConvTone.present,
          ),
        ),
      );
      for (final m in present) {
        children.add(
          _MemberRow(
            key: ValueKey('present_row_${m.id}'),
            member: m,
            isPresent: true,
            onToggle: (val) => widget.onToggle(m, val),
            onEdit: widget.onEdit,
            onRemove: widget.onRemove,
            onMatchGuest: m.isVisitor ? widget.onMatchGuest : null,
          ),
        );
      }
    }
    if (absent.isNotEmpty) {
      children.add(
        const Padding(
          padding: EdgeInsets.fromLTRB(16, 4, 16, 0),
          child: ConvSectionLabel(
            label: 'Marked Absent',
            tone: ConvTone.absent,
          ),
        ),
      );
      for (final m in absent) {
        children.add(
          _MemberRow(
            key: ValueKey('absent_row_${m.id}'),
            member: m,
            isPresent: false,
            onToggle: (val) => widget.onToggle(m, val),
            onEdit: widget.onEdit,
            onRemove: widget.onRemove,
            onMatchGuest: m.isVisitor ? widget.onMatchGuest : null,
          ),
        );
      }
    }

    return ListView.builder(
      key: const PageStorageKey('rosterStatusList'),
      padding: EdgeInsets.only(bottom: widget.shrinkWrap ? 24 : 80),
      shrinkWrap: widget.shrinkWrap,
      physics: widget.shrinkWrap ? const NeverScrollableScrollPhysics() : null,
      primary: widget.shrinkWrap ? false : null,
      itemCount: children.length,
      itemBuilder: (context, i) => children[i],
    );
  }

  Widget _emptyState(ConvocationColors c) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Text(
          _query.isEmpty ? 'No members to show.' : 'No matches for "$_query".',
          style: AppTypography.geist(fontSize: 14, color: c.ink2),
        ),
      ),
    );
  }
}

class _MemberRow extends StatelessWidget {
  const _MemberRow({
    super.key,
    required this.member,
    required this.isPresent,
    required this.onToggle,
    this.onEdit,
    this.onRemove,
    this.onMatchGuest,
  });

  /// Minimum row width, before text scaling, that keeps the controls inline.
  static const double _inlineRowWidth = 280;

  final Member member;
  final bool isPresent;
  final ValueChanged<bool> onToggle;
  final void Function(Member)? onEdit;
  final void Function(Member)? onRemove;
  final void Function(Member)? onMatchGuest;

  @override
  Widget build(BuildContext context) {
    final c = context.conv;
    final tone = isPresent ? ConvTone.present : ConvTone.absent;
    final bg = isPresent
        ? Color.alphaBlend(c.present.withValues(alpha: 0.06), c.card)
        : c.card;

    final avatar = ExcludeSemantics(
      child: ConvAvatar(
        letter: member.displayName.isNotEmpty
            ? member.displayName[0].toUpperCase()
            : '?',
        tone: tone,
        size: 36,
      ),
    );

    Widget details({required bool allowWrap}) {
      return MergeSemantics(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              member.displayName,
              style: AppTypography.geist(
                fontSize: 15,
                fontWeight: FontWeight.w500,
                color: c.ink,
              ),
              maxLines: allowWrap ? null : 1,
              overflow: allowWrap ? null : TextOverflow.ellipsis,
            ),
            const SizedBox(height: 2),
            Text(
              member.isVisitor
                  ? 'Visitor'
                  : isPresent
                      ? 'Marked present'
                      : 'Marked absent',
              style: AppTypography.geist(
                fontSize: 12,
                fontWeight: FontWeight.w400,
                color: isPresent
                    ? c.present
                    : (member.isVisitor ? c.ink3 : c.absentInk),
              ),
              maxLines: allowWrap ? null : 1,
              overflow: allowWrap ? null : TextOverflow.ellipsis,
            ),
          ],
        ),
      );
    }

    final toggle = ConvToggle(
      key: ValueKey('memberToggle_${member.id}_${member.displayName}'),
      value: isPresent,
      onChanged: onToggle,
    );
    final moreActions = onEdit != null || onRemove != null
        ? _MoreActionsButton(
            member: member,
            onEdit: onEdit,
            onRemove: onRemove,
            onMatchGuest: onMatchGuest,
          )
        : null;

    final tile = Container(
      decoration: BoxDecoration(
        color: bg,
        borderRadius: AppRadii.compactR,
      ),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: LayoutBuilder(
        builder: (context, constraints) {
          // Nonlinear scaling: ask the scaler for the 14 px step.
          final textScale = MediaQuery.textScalerOf(context).scale(14) / 14;
          if (constraints.maxWidth >= _inlineRowWidth * textScale) {
            return Row(
              children: [
                // The initial is decoration; the name below carries the
                // meaning, so keep it out of the row's spoken label (and out
                // of contrast audits).
                avatar,
                const SizedBox(width: 12),
                Expanded(child: details(allowWrap: false)),
                const SizedBox(width: 8),
                toggle,
                if (moreActions != null) moreActions,
              ],
            );
          }

          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  avatar,
                  const SizedBox(width: 12),
                  Expanded(child: details(allowWrap: true)),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  toggle,
                  if (moreActions != null) moreActions,
                ],
              ),
            ],
          );
        },
      ),
    );

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: tile,
    );
  }
}

enum _RowAction { matchGuest, edit, remove }

/// The visible per-row "more" control: a 48dp target that opens a small menu
/// with Edit name and Remove from session (the destructive one in danger ink),
/// and on a visitor's row Match to a member.
class _MoreActionsButton extends StatelessWidget {
  const _MoreActionsButton({
    required this.member,
    this.onEdit,
    this.onRemove,
    this.onMatchGuest,
  });

  final Member member;
  final void Function(Member)? onEdit;
  final void Function(Member)? onRemove;
  final void Function(Member)? onMatchGuest;

  @override
  Widget build(BuildContext context) {
    final c = context.conv;
    final label = 'More actions for ${member.displayName}';
    return PopupMenuButton<_RowAction>(
      key: ValueKey('memberMore_${member.id}_${member.displayName}'),
      tooltip: label,
      icon: Icon(Icons.more_vert, color: c.ink2),
      iconSize: 24,
      padding: const EdgeInsets.all(12),
      color: c.card,
      shape: RoundedRectangleBorder(borderRadius: AppRadii.compactR),
      onSelected: (action) {
        switch (action) {
          case _RowAction.matchGuest:
            onMatchGuest?.call(member);
          case _RowAction.edit:
            onEdit?.call(member);
          case _RowAction.remove:
            onRemove?.call(member);
        }
      },
      itemBuilder: (context) => [
        if (onMatchGuest != null)
          PopupMenuItem(
            value: _RowAction.matchGuest,
            child: Text(
              'Match to a member',
              style: AppTypography.geist(fontSize: 15, color: c.ink),
            ),
          ),
        if (onEdit != null)
          PopupMenuItem(
            value: _RowAction.edit,
            child: Text(
              'Edit name',
              style: AppTypography.geist(fontSize: 15, color: c.ink),
            ),
          ),
        if (onRemove != null)
          PopupMenuItem(
            value: _RowAction.remove,
            child: Text(
              'Remove from session',
              style: AppTypography.geist(fontSize: 15, color: c.danger),
            ),
          ),
      ],
    );
  }
}
