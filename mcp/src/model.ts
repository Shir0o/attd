// The attd data files as the app writes them, and the reads and writes the
// connector makes on them.
//
// Records are kept as the raw JSON objects the app wrote. Writes change only
// the keys they own, so fields this file does not know about (labels,
// check-on answers, future additions) survive a round trip untouched.
//
// Shapes follow the app's models: lib/features/hub/domain/event.dart,
// lib/features/attendance/models/{family,member}.dart, lib/data/session.dart,
// lib/data/session_record.dart and the history entries in
// lib/data/local_session_repository.dart.

export type Json = Record<string, any>;

export interface AttdData {
  events: Json[];
  families: Json[];
  sessions: Json[];
  /** sessions_history.json: session id -> versions, newest first. */
  history: Record<string, Json[]>;
}

export type Mark = 'present' | 'late' | 'absent';
export type MarkChange = Mark | 'clear';

/** Matches the app's `maxHistoryVersionsPerSession`. */
export const MAX_HISTORY_VERSIONS = 5;

/** Who the connector's writes are recorded as, in marks and version history. */
export const ACTOR = 'Claude';

export interface Person {
  id: string;
  name: string;
  family: string;
  isVisitor: boolean;
}

/** Calendar date (YYYY-MM-DD) of a stored date. Session dates are local midnight. */
export function dateOf(iso: string): string {
  return String(iso).slice(0, 10);
}

/** A session date in the app's format: local midnight with no offset. */
export function sessionDateFor(date: string): string {
  return `${date}T00:00:00.000`;
}

export function isDate(value: string): boolean {
  return /^\d{4}-\d{2}-\d{2}$/.test(value) && !Number.isNaN(Date.parse(`${value}T00:00:00Z`));
}

/** Events the owner runs: not deleted and not handed off from someone else. */
export function liveEvents(data: AttdData): Json[] {
  return data.events.filter((e) => !e.deletedAt && !e.handoffEventId);
}

export function findEvent(data: AttdData, eventId: string): Json {
  const event = liveEvents(data).find((e) => e.id === eventId);
  if (!event) throw new UserError(`No event with id ${eventId}. Use list_events to find it.`);
  return event;
}

/** Live members, once each, as the app shows them. */
export function livePeople(data: AttdData): Person[] {
  const seen = new Set<string>();
  const out: Person[] = [];
  for (const family of data.families) {
    if (family.deletedAt) continue;
    for (const m of (family.members as Json[] | undefined) ?? []) {
      if (m.deletedAt || seen.has(m.id)) continue;
      seen.add(m.id);
      out.push({
        id: m.id,
        name: String(m.displayName ?? '').trim(),
        family: String(family.displayName ?? '').trim(),
        isVisitor: m.isVisitor === true,
      });
    }
  }
  return out;
}

export function findPerson(people: Person[], personId: string): Person {
  const person = people.find((p) => p.id === personId);
  if (!person) throw new UserError(`No person with id ${personId}. Use find_people to find them.`);
  return person;
}

/** The event's roster. An empty roster on the event means everyone, as in the app. */
export function rosterOf(event: Json, people: Person[]): Person[] {
  const ids: string[] = event.memberIds ?? [];
  if (ids.length === 0) return people;
  const wanted = new Set(ids);
  return people.filter((p) => wanted.has(p.id));
}

/** Live sessions of the event, oldest first. Old sessions without an event id match by title. */
export function sessionsOf(event: Json, sessions: Json[]): Json[] {
  const title = String(event.title ?? '').trim();
  return sessions
    .filter((s) => {
      if (s.deletedAt) return false;
      if (s.eventId) return s.eventId === event.id;
      return String(s.title ?? '').trim() === title;
    })
    .sort((a, b) => dateOf(a.sessionDate).localeCompare(dateOf(b.sessionDate)));
}

/**
 * The person's mark in a session. A record without a member id counts when its
 * name matches a person whose name is unique on the roster, as the app does.
 */
export function markIn(session: Json, person: Person, matchByName: boolean): Mark | null {
  for (const r of (session.records as Json[] | undefined) ?? []) {
    const mid = typeof r.memberId === 'string' ? r.memberId.trim() : '';
    const mine = mid ? mid === person.id : matchByName && r.attendee === person.name;
    if (!mine) continue;
    if (r.status === 'present') return r.isLate === true ? 'late' : 'present';
    return 'absent';
  }
  return null;
}

export function uniqueNames(people: Person[]): Set<string> {
  const counts = new Map<string, number>();
  for (const p of people) counts.set(p.name, (counts.get(p.name) ?? 0) + 1);
  return new Set([...counts].filter(([, n]) => n === 1).map(([name]) => name));
}

export class UserError extends Error {}

// ---------------------------------------------------------------- reads

function eventTime(value: unknown): string | undefined {
  if (typeof value !== 'string') return undefined;
  const match = /^(\d{1,2}):(\d{1,2})$/.exec(value.trim());
  if (!match) return value;
  const hours = Number(match[1]);
  const minutes = Number(match[2]);
  if (hours > 23 || minutes > 59) return value;
  return `${String(hours).padStart(2, '0')}:${String(minutes).padStart(2, '0')}`;
}

export function listEvents(data: AttdData) {
  const people = livePeople(data);
  return liveEvents(data).map((e) => {
    const sessions = sessionsOf(e, data.sessions);
    const roster: string[] = e.memberIds ?? [];
    return {
      id: e.id as string,
      title: e.title as string,
      frequency: e.frequency as string,
      days: (e.repeatingDays as string[] | undefined) ?? [],
      time: eventTime(e.time),
      oneTimeDate: e.oneTimeDate ? dateOf(e.oneTimeDate) : undefined,
      roster: roster.length === 0 ? 'everyone' : `${rosterOf(e, people).length} people`,
      sessionsRecorded: sessions.length,
      lastSession: sessions.length ? dateOf(sessions[sessions.length - 1].sessionDate) : null,
    };
  });
}

export function findPeople(data: AttdData, opts: { query?: string; eventId?: string; limit?: number }) {
  const people = livePeople(data);
  const events = liveEvents(data);
  let scope = opts.eventId ? rosterOf(findEvent(data, opts.eventId), people) : people;
  const q = opts.query?.trim().toLowerCase();
  if (q) scope = scope.filter((p) => p.name.toLowerCase().includes(q) || p.family.toLowerCase().includes(q));
  const unique = uniqueNames(people);
  return scope
    .sort((a, b) => a.name.localeCompare(b.name))
    .slice(0, opts.limit ?? 50)
    .map((p) => {
      const onEvents = events.filter((e) => (e.memberIds ?? []).includes(p.id)).map((e) => e.title as string);
      let lastPresent: string | null = null;
      for (const s of data.sessions) {
        if (s.deletedAt) continue;
        const mark = markIn(s, p, unique.has(p.name));
        if ((mark === 'present' || mark === 'late') && (!lastPresent || dateOf(s.sessionDate) > lastPresent)) {
          lastPresent = dateOf(s.sessionDate);
        }
      }
      return { id: p.id, name: p.name, family: p.family, isVisitor: p.isVisitor, rosterOf: onEvents, lastPresent };
    });
}

export function getAttendance(data: AttdData, eventId: string, date: string) {
  const event = findEvent(data, eventId);
  const people = livePeople(data);
  const roster = rosterOf(event, people);
  const unique = uniqueNames(roster);
  const sessions = sessionsOf(event, data.sessions).filter((s) => dateOf(s.sessionDate) === date);
  if (sessions.length === 0) {
    return { event: event.title as string, date, recorded: false, rosterSize: roster.length };
  }
  const session = latestUpdated(sessions);
  const byMark: Record<Mark, string[]> = { present: [], late: [], absent: [] };
  const unmarked: string[] = [];
  const excluded = new Set<string>(session.excludedMemberIds ?? []);
  for (const p of roster) {
    if (excluded.has(p.id)) continue;
    const mark = markIn(session, p, unique.has(p.name));
    if (mark) byMark[mark].push(p.name);
    else unmarked.push(p.name);
  }
  const rosterIds = new Set(roster.map((p) => p.id));
  const others = ((session.records as Json[]) ?? [])
    .filter((r) => r.status === 'present' && !(r.memberId && rosterIds.has(r.memberId)))
    .filter((r) => r.memberId || !unique.has(r.attendee))
    .map((r) => String(r.attendee));
  return {
    event: event.title as string,
    date,
    recorded: true,
    sessionId: session.id as string,
    present: byMark.present,
    late: byMark.late,
    absent: byMark.absent,
    unmarked,
    guestsOrOffRoster: others,
    lastChangedBy: lastActor(data, session),
  };
}

export function listSessions(data: AttdData, eventId: string, from?: string, to?: string) {
  const event = findEvent(data, eventId);
  return sessionsOf(event, data.sessions)
    .filter((s) => (!from || dateOf(s.sessionDate) >= from) && (!to || dateOf(s.sessionDate) <= to))
    .map((s) => {
      const records = (s.records as Json[]) ?? [];
      return {
        sessionId: s.id as string,
        date: dateOf(s.sessionDate),
        present: records.filter((r) => r.status === 'present').length,
        absent: records.filter((r) => r.status !== 'present').length,
      };
    });
}

export function personHistory(data: AttdData, personId: string, opts: { eventId?: string; last?: number }) {
  const people = livePeople(data);
  const person = findPerson(people, personId);
  const events = opts.eventId
    ? [findEvent(data, opts.eventId)]
    : liveEvents(data).filter((e) => rosterOf(e, people).some((p) => p.id === person.id));
  return {
    person: person.name,
    events: events.map((e) => {
      const matchByName = uniqueNames(rosterOf(e, people)).has(person.name);
      const meetings = sessionsOf(e, data.sessions)
        .filter((s) => !(s.excludedMemberIds ?? []).includes(person.id))
        .map((s) => ({ date: dateOf(s.sessionDate), mark: markIn(s, person, matchByName) ?? 'unmarked' }));
      const came = meetings.filter((m) => m.mark === 'present' || m.mark === 'late');
      return {
        event: e.title as string,
        attended: came.length,
        meetings: meetings.length,
        lastPresent: came.length ? came[came.length - 1].date : null,
        recent: meetings.slice(-(opts.last ?? 12)),
      };
    }),
  };
}

function latestUpdated(sessions: Json[]): Json {
  return sessions.reduce((a, b) => (Date.parse(b.updatedAt) > Date.parse(a.updatedAt) ? b : a));
}

function lastActor(data: AttdData, session: Json): string | null {
  const versions = data.history[session.id];
  return versions?.[0]?.actor ?? session.createdBy ?? null;
}

// ---------------------------------------------------------------- writes

export interface MarkInput {
  personId: string;
  status: MarkChange;
}

/**
 * Sets marks for one event on one date. Uses the event's session for that date,
 * or creates it as the app does when someone opens a meeting to mark. Each mark
 * replaces only that person's record; everyone else keeps theirs.
 */
export function markAttendance(
  data: AttdData,
  input: { eventId: string; date: string; marks: MarkInput[] },
  now: Date,
  newId: () => string
) {
  const event = findEvent(data, input.eventId);
  const people = livePeople(data);
  const stamp = now.toISOString();
  const notes: string[] = [];
  // Resolve everyone first, so a bad id changes nothing.
  const targets = input.marks.map((m) => ({ status: m.status, person: findPerson(people, m.personId) }));

  const existing = sessionsOf(event, data.sessions).filter((s) => dateOf(s.sessionDate) === input.date);
  let session: Json;
  let created = false;
  if (existing.length) {
    session = latestUpdated(existing);
  } else {
    session = {
      id: newId(),
      eventId: event.id,
      title: event.title,
      sessionDate: sessionDateFor(input.date),
      records: [],
      createdAt: stamp,
      updatedAt: stamp,
      createdBy: ACTOR,
      currentVersion: 0,
      excludedMemberIds: [],
    };
    data.sessions.push(session);
    created = true;
  }

  const rosterIds = new Set<string>(event.memberIds ?? []);
  let records: Json[] = [...((session.records as Json[]) ?? [])];
  let excluded: string[] = [...(session.excludedMemberIds ?? [])];
  const changed: { name: string; mark: MarkChange }[] = [];
  const uniqueOnRoster = uniqueNames(rosterOf(event, people));

  for (const { status, person } of targets) {
    if (rosterIds.size > 0 && !rosterIds.has(person.id)) {
      notes.push(`${person.name} is not on the ${event.title} roster; marked anyway.`);
    }
    // Drop this person's record, including an old name-only one that counts as theirs.
    records = records.filter((r) => {
      const mid = typeof r.memberId === 'string' ? r.memberId.trim() : '';
      return mid ? mid !== person.id : !(uniqueOnRoster.has(person.name) && r.attendee === person.name);
    });
    if (status !== 'clear') {
      records.push({
        memberId: person.id,
        attendee: person.name,
        status: status === 'absent' ? 'absent' : 'present',
        recordedAt: stamp,
        recordedBy: ACTOR,
        isLate: status === 'late',
      });
      excluded = excluded.filter((id) => id !== person.id);
    }
    changed.push({ name: person.name, mark: status });
  }

  const version = Number(session.currentVersion ?? 0) + 1;
  Object.assign(session, { records, excludedMemberIds: excluded, updatedAt: stamp, currentVersion: version });
  const entry = { sessionId: session.id, version, snapshot: structuredClone(session), recordedAt: stamp, actor: ACTOR };
  data.history[session.id] = [entry, ...(data.history[session.id] ?? [])].slice(0, MAX_HISTORY_VERSIONS);

  return { event: event.title as string, date: input.date, sessionId: session.id as string, sessionCreated: created, changed, notes };
}

/**
 * Adds a person the way the app adds someone with no family: a one-person
 * family named after them. Optionally puts them on event rosters.
 */
export function addPerson(
  data: AttdData,
  input: { name: string; isVisitor?: boolean; eventIds?: string[]; allowSameName?: boolean },
  now: Date,
  newId: () => string
) {
  const name = input.name.trim().replace(/\s+/g, ' ');
  if (!name) throw new UserError('A name is needed.');
  if (name.length > 100) throw new UserError('That name is too long.');
  const same = livePeople(data).filter((p) => p.name.toLowerCase() === name.toLowerCase());
  if (same.length && !input.allowSameName) {
    throw new UserError(
      `${same.map((p) => `${p.name} (${p.id})`).join(', ')} already exists. ` +
        'Use that person, or pass allowSameName to add a different person with the same name.'
    );
  }
  const events = (input.eventIds ?? []).map((id) => findEvent(data, id));
  const stamp = now.toISOString();
  const member = {
    id: newId(),
    displayName: name,
    canonicalName: name,
    mergedIntoMemberId: null,
    isVisitor: input.isVisitor === true,
    labels: { autoLabels: [], manualLabels: [] },
    updatedAt: stamp,
  };
  data.families.push({
    id: newId(),
    displayName: name,
    canonicalName: name,
    mergedIntoFamilyId: null,
    members: [member],
    labels: { autoLabels: [], manualLabels: [] },
    updatedAt: stamp,
    isAutoSingleton: true,
  });
  const rosters = events.map((e) => addToRoster(e, [member.id], stamp));
  return { id: member.id, name, isVisitor: member.isVisitor, rosters };
}

/** Adds and removes people on one event's roster. Nobody's records change. */
export function updateRoster(
  data: AttdData,
  input: { eventId: string; add?: string[]; remove?: string[] },
  now: Date
) {
  const event = findEvent(data, input.eventId);
  const people = livePeople(data);
  const add = (input.add ?? []).map((id) => findPerson(people, id));
  const remove = (input.remove ?? []).map((id) => findPerson(people, id));
  const stamp = now.toISOString();
  const notes: string[] = [];
  if (add.length) notes.push(addToRoster(event, add.map((p) => p.id), stamp));
  if (remove.length) {
    const ids: string[] = event.memberIds ?? [];
    if (ids.length === 0) {
      throw new UserError(
        `${event.title} has no roster, so it includes everyone. Set its roster in the app before removing people.`
      );
    }
    const drop = new Set(remove.map((p) => p.id));
    const next = ids.filter((id) => !drop.has(id));
    if (next.length === 0) {
      throw new UserError(`That would empty the ${event.title} roster, which the app reads as everyone.`);
    }
    Object.assign(event, { memberIds: next, updatedAt: stamp });
    notes.push(`Removed ${remove.map((p) => p.name).join(', ')} from ${event.title}.`);
  }
  return { event: event.title as string, notes };
}

function addToRoster(event: Json, ids: string[], stamp: string): string {
  const current: string[] = event.memberIds ?? [];
  if (current.length === 0) return `${event.title} has no roster, so it already includes everyone.`;
  const next = [...current, ...ids.filter((id) => !current.includes(id))];
  if (next.length !== current.length) Object.assign(event, { memberIds: next, updatedAt: stamp });
  return `Added to ${event.title}.`;
}
