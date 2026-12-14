// "Who to check on", ported from lib/features/checkon/domain/check_on.dart and
// check_on_board.dart so Claude flags the same people the app's hub card does.
// Keep the two in step: the numbers and the order of the rules are the app's.
import {
  type AttdData,
  type Json,
  type Person,
  dateOf,
  findEvent,
  liveEvents,
  livePeople,
  markIn,
  rosterOf,
  sessionsOf,
  uniqueNames,
} from './model.ts';

const MIN_SESSIONS = 4;
const NOT_COMING_MIN_CAME = 2;
const NOT_COMING_MISSES = 3;
const DROP_PRIOR_MEETINGS = 8;
const DROP_PRIOR_RATE = 0.75;
const DROP_RECENT_MEETINGS = 4;
const DROP_RECENT_MISSES = 3;
const GONE_QUIET_MIN_CAME = 3;
const GONE_QUIET_WEEKS = 6;
const NEWCOMER_WEEKS = 4;
const ONE_TIME_WEEKS = 8;
const TIME_RULE_MIN_MISSES = 2;

/** Most serious first, as in the app. */
export const FLAGS = ['notComingRecently', 'suddenDrop', 'goneQuiet', 'newcomerFollowUp', 'oneTimeVisitor'] as const;
export type Flag = (typeof FLAGS)[number];
const LABELS: Record<Flag, string> = {
  notComingRecently: 'Not coming recently',
  suddenDrop: 'Sudden drop',
  goneQuiet: 'Gone quiet',
  newcomerFollowUp: 'Newcomer follow-up',
  oneTimeVisitor: 'One-time visitor',
};

export interface CheckOnEntry {
  eventId: string;
  event: string;
  personId: string;
  name: string;
  flag: Flag;
  label: string;
  reason: string;
  lastPresent: string;
  followedUp: boolean;
}

export function whoToCheckOn(data: AttdData, opts: { eventId?: string; includeFollowedUp?: boolean } = {}) {
  const people = livePeople(data);
  const events = opts.eventId ? [findEvent(data, opts.eventId)] : liveEvents(data);
  const entries: CheckOnEntry[] = [];
  for (const event of events) {
    const stop = new Set<string>(event.checkOnStopFlagging ?? []);
    for (const entry of forEvent(event, people, data.sessions)) {
      if (stop.has(entry.personId)) continue;
      const tick = (event.checkOnFollowUps ?? {})[entry.personId];
      entry.followedUp = !!tick && tick.flag === entry.flag && dateOf(tick.lastPresent ?? '') === entry.lastPresent;
      if (entry.followedUp && !opts.includeFollowedUp) continue;
      entries.push(entry);
    }
  }
  return entries.sort(compare);
}

export function forEvent(event: Json, people: Person[], sessions: Json[]): CheckOnEntry[] {
  const meetingsAll = sessionsOf(event, sessions);
  if (meetingsAll.length < MIN_SESSIONS) return [];
  const latest = dateOf(meetingsAll[meetingsAll.length - 1].sessionDate);
  const roster = rosterOf(event, people);
  const unique = uniqueNames(roster);
  const out: CheckOnEntry[] = [];
  for (const person of roster) {
    const dates: string[] = [];
    const came: boolean[] = [];
    for (const s of meetingsAll) {
      if ((s.excludedMemberIds ?? []).includes(person.id)) continue;
      const mark = markIn(s, person, unique.has(person.name));
      dates.push(dateOf(s.sessionDate));
      came.push(mark === 'present' || mark === 'late');
    }
    const entry = evaluate(event, person, dates, came, latest);
    if (entry) out.push(entry);
  }
  return out.sort(compare);
}

function evaluate(event: Json, person: Person, dates: string[], came: boolean[], latest: string): CheckOnEntry | null {
  const total = came.filter(Boolean).length;
  if (total === 0) return null;
  const firstIdx = came.indexOf(true);
  const lastIdx = came.lastIndexOf(true);
  const lastPresent = dates[lastIdx];
  const trailingMisses = came.length - 1 - lastIdx;
  const daysAway = daysBetween(lastPresent, latest);
  const lastHere = `last here ${short(lastPresent)}`;
  const entry = (flag: Flag, reason: string): CheckOnEntry => ({
    eventId: event.id,
    event: event.title,
    personId: person.id,
    name: person.name,
    flag,
    label: LABELS[flag],
    reason,
    lastPresent,
    followedUp: false,
  });

  if (total >= NOT_COMING_MIN_CAME && trailingMisses >= NOT_COMING_MISSES) {
    return entry('notComingRecently', `Missed the last ${trailingMisses} · ${lastHere}`);
  }
  if (came.length >= DROP_PRIOR_MEETINGS + DROP_RECENT_MEETINGS) {
    const recentStart = came.length - DROP_RECENT_MEETINGS;
    const priorCame = came.slice(recentStart - DROP_PRIOR_MEETINGS, recentStart).filter(Boolean).length;
    const recentMissed = came.slice(recentStart).filter((c) => !c).length;
    if (priorCame / DROP_PRIOR_MEETINGS >= DROP_PRIOR_RATE && recentMissed >= DROP_RECENT_MISSES) {
      return entry('suddenDrop', `Missed ${recentMissed} of the last ${DROP_RECENT_MEETINGS} · ${lastHere}`);
    }
  }
  const awayLongEnough = trailingMisses >= TIME_RULE_MIN_MISSES;
  if (total >= GONE_QUIET_MIN_CAME && awayLongEnough && daysAway >= GONE_QUIET_WEEKS * 7) {
    return entry('goneQuiet', `Not seen for ${Math.floor(daysAway / 7)} weeks · ${lastHere}`);
  }
  if (total === 1 && daysBetween(dates[firstIdx], latest) < NEWCOMER_WEEKS * 7) {
    return entry('newcomerFollowUp', `First time on ${short(lastPresent)}`);
  }
  if (total === 1 && awayLongEnough && daysAway >= ONE_TIME_WEEKS * 7) {
    return entry('oneTimeVisitor', `Came once · ${short(lastPresent)}`);
  }
  return null;
}

/** Most serious flag, then away longest, then name, then event. */
function compare(a: CheckOnEntry, b: CheckOnEntry): number {
  return (
    FLAGS.indexOf(a.flag) - FLAGS.indexOf(b.flag) ||
    a.lastPresent.localeCompare(b.lastPresent) ||
    a.name.toLowerCase().localeCompare(b.name.toLowerCase()) ||
    a.event.localeCompare(b.event)
  );
}

function daysBetween(from: string, to: string): number {
  return Math.round((Date.parse(`${to}T00:00:00Z`) - Date.parse(`${from}T00:00:00Z`)) / 86_400_000);
}

const MONTHS = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
function short(date: string): string {
  return `${MONTHS[Number(date.slice(5, 7)) - 1]} ${Number(date.slice(8, 10))}`;
}
