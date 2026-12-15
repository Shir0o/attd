import { describe, expect, it } from 'vitest';
import { forEvent, whoToCheckOn } from '../src/checkon.ts';
import { ConflictError, type FileKey, type Loaded } from '../src/drive.ts';
import {
  type AttdData,
  type Json,
  addPerson,
  getAttendance,
  listEvents,
  livePeople,
  markAttendance,
  personHistory,
  updateRoster,
} from '../src/model.ts';
import { createMcpServer, localDate } from '../src/tools.ts';

const T0 = '2026-01-01T00:00:00.000Z';
const NOW = new Date('2026-12-14T19:00:00Z');

function member(id: string, name: string, extra: Json = {}): Json {
  return { id, displayName: name, canonicalName: name, isVisitor: false, labels: {}, updatedAt: T0, ...extra };
}

function family(id: string, members: Json[], extra: Json = {}): Json {
  return { id, displayName: members[0].displayName, members, updatedAt: T0, isAutoSingleton: true, ...extra };
}

function session(id: string, date: string, records: Json[], extra: Json = {}): Json {
  return {
    id,
    eventId: 'ya',
    title: 'YA',
    sessionDate: `${date}T00:00:00.000`,
    records,
    createdAt: T0,
    updatedAt: T0,
    createdBy: 'User',
    currentVersion: 1,
    excludedMemberIds: [],
    ...extra,
  };
}

const present = (memberId: string, attendee: string, extra: Json = {}) => ({
  memberId,
  attendee,
  status: 'present',
  recordedAt: T0,
  recordedBy: 'User',
  isLate: false,
  ...extra,
});
const absent = (memberId: string, attendee: string) => ({ ...present(memberId, attendee), status: 'absent' });

function fixture(): AttdData {
  return {
    events: [
      { id: 'ya', title: 'YA', time: '19:30', frequency: 'Weekly', repeatingDays: ['Friday'], memberIds: ['a', 'b', 'c'], createdAt: T0, updatedAt: T0, checkOnFollowUps: { keep: { flag: 'x', lastPresent: '2026-01-01' } } },
      { id: 'all', title: 'Lord\'s Table', time: '10:0', frequency: 'Weekly', memberIds: [], createdAt: T0, updatedAt: T0 },
      { id: 'old', title: 'Old', time: '10:0', frequency: 'Weekly', memberIds: [], createdAt: T0, updatedAt: T0, deletedAt: T0 },
    ],
    families: [
      family('fa', [member('a', 'Ann')]),
      family('fb', [member('b', 'Ben')]),
      family('fc', [member('c', 'Cal'), member('gone', 'Gone', { deletedAt: T0 })]),
      family('fd', [member('d', 'Dee')], { deletedAt: T0 }),
    ],
    sessions: [
      session('s1', '2026-11-06', [present('a', 'Ann'), present('b', 'Ben'), present('c', 'Cal')]),
      session('s2', '2026-11-13', [present('a', 'Ann'), absent('b', 'Ben'), present('c', 'Cal')]),
      session('s3', '2026-11-20', [present('a', 'Ann'), absent('b', 'Ben')]),
      session('s4', '2026-11-27', [present('a', 'Ann', { isLate: true }), absent('b', 'Ben')]),
      session('s5', '2026-12-04', [{ memberId: null, attendee: 'Ann', status: 'present', recordedAt: T0, recordedBy: 'User', isLate: false }, absent('b', 'Ben')]),
    ],
    history: { s5: [{ sessionId: 's5', version: 1, snapshot: {}, recordedAt: T0, actor: 'User' }] },
  };
}

let counter = 0;
const newId = () => `new-${++counter}`;

describe('reads', () => {
  it('lists live people only', () => {
    expect(livePeople(fixture()).map((p) => p.id)).toEqual(['a', 'b', 'c']);
  });

  it('reads one meeting, counting a name-only mark for a unique name', () => {
    const r = getAttendance(fixture(), 'ya', '2026-12-04');
    expect(r).toMatchObject({ recorded: true, present: ['Ann'], absent: ['Ben'], unmarked: ['Cal'], guestsOrOffRoster: [] });
    expect(getAttendance(fixture(), 'ya', '2026-12-11')).toMatchObject({ recorded: false });
  });

  it('gives one person\'s history with late as present', () => {
    const h = personHistory(fixture(), 'a', { eventId: 'ya' });
    expect(h.events[0]).toMatchObject({ attended: 5, meetings: 5, lastPresent: '2026-12-04' });
    expect(h.events[0].recent[3]).toEqual({ date: '2026-11-27', mark: 'late' });
  });

  it('refuses deleted events', () => {
    expect(() => getAttendance(fixture(), 'old', '2026-12-04')).toThrow(/No event/);
  });
});

describe('who to check on', () => {
  it('flags the app\'s rules', () => {
    const d = fixture();
    const entries = forEvent(d.events[0], livePeople(d), d.sessions);
    expect(entries.map((e) => [e.name, e.flag, e.reason])).toEqual([
      ['Cal', 'notComingRecently', 'Missed the last 3 · last here Nov 13'],
    ]);
  });

  it('honours stop flagging and follow-up ticks', () => {
    const d = fixture();
    d.events[0].checkOnStopFlagging = ['c'];
    expect(whoToCheckOn(d, { eventId: 'ya' })).toEqual([]);
    delete d.events[0].checkOnStopFlagging;
    d.events[0].checkOnFollowUps = { c: { flag: 'notComingRecently', lastPresent: '2026-11-13' } };
    expect(whoToCheckOn(d, { eventId: 'ya' })).toEqual([]);
    expect(whoToCheckOn(d, { eventId: 'ya', includeFollowedUp: true })[0].followedUp).toBe(true);
  });
});

describe('mark_attendance', () => {
  it('replaces only the marked people and records a version', () => {
    const d = fixture();
    const r = markAttendance(d, { eventId: 'ya', date: '2026-12-04', marks: [{ personId: 'a', status: 'absent' }, { personId: 'c', status: 'late' }] }, NOW, newId);
    expect(r.sessionCreated).toBe(false);
    const s = d.sessions.find((x) => x.id === 's5')!;
    expect(s.records).toHaveLength(3);
    expect(s.records.find((x: Json) => x.attendee === 'Ann')).toMatchObject({ memberId: 'a', status: 'absent', recordedBy: 'Claude' });
    expect(s.records.find((x: Json) => x.memberId === 'b')).toMatchObject({ status: 'absent', recordedBy: 'User' });
    expect(s.records.find((x: Json) => x.memberId === 'c')).toMatchObject({ status: 'present', isLate: true });
    expect(s).toMatchObject({ currentVersion: 2, updatedAt: NOW.toISOString() });
    expect(d.history.s5.map((v) => [v.version, v.actor])).toEqual([[2, 'Claude'], [1, 'User']]);
  });

  it('starts a session in the app\'s shape when none exists', () => {
    const d = fixture();
    const r = markAttendance(d, { eventId: 'ya', date: '2026-12-11', marks: [{ personId: 'b', status: 'present' }] }, NOW, newId);
    expect(r.sessionCreated).toBe(true);
    const s = d.sessions.at(-1)!;
    expect(s).toMatchObject({ eventId: 'ya', title: 'YA', sessionDate: '2026-12-11T00:00:00.000', createdBy: 'Claude', currentVersion: 1 });
    expect(d.history[s.id]).toHaveLength(1);
  });

  it('clears a mark and keeps history to five versions', () => {
    const d = fixture();
    for (let i = 0; i < 6; i++) {
      markAttendance(d, { eventId: 'ya', date: '2026-12-04', marks: [{ personId: 'b', status: 'clear' }] }, NOW, newId);
    }
    expect(d.sessions.find((x) => x.id === 's5')!.records.map((r: Json) => r.attendee)).toEqual(['Ann']);
    expect(d.history.s5).toHaveLength(5);
  });

  it('refuses unknown people without changing anything', () => {
    const d = fixture();
    const before = JSON.stringify(d);
    expect(() => markAttendance(d, { eventId: 'ya', date: '2026-12-11', marks: [{ personId: 'zz', status: 'present' }] }, NOW, newId)).toThrow(/No person/);
    expect(JSON.stringify(d)).toBe(before);
  });
});

describe('add_person and update_roster', () => {
  it('adds a one-person family and puts them on a roster', () => {
    const d = fixture();
    const r = addPerson(d, { name: '  Eve  Lee ', eventIds: ['ya', 'all'] }, NOW, newId);
    expect(r.name).toBe('Eve Lee');
    expect(d.families.at(-1)).toMatchObject({ displayName: 'Eve Lee', isAutoSingleton: true, members: [{ id: r.id, displayName: 'Eve Lee' }] });
    expect(d.events[0].memberIds).toContain(r.id);
    expect(d.events[1].memberIds).toEqual([]);
    expect(r.rosters[1]).toMatch(/includes everyone/);
  });

  it('refuses a name that exists unless asked', () => {
    expect(() => addPerson(fixture(), { name: 'ann' }, NOW, newId)).toThrow(/already exists/);
    expect(() => addPerson(fixture(), { name: 'ann', allowSameName: true }, NOW, newId)).not.toThrow();
  });

  it('never empties a roster or edits an everyone roster', () => {
    const d = fixture();
    expect(() => updateRoster(d, { eventId: 'ya', remove: ['a', 'b', 'c'] }, NOW)).toThrow(/empty/);
    expect(() => updateRoster(d, { eventId: 'all', remove: ['a'] }, NOW)).toThrow(/everyone/);
    updateRoster(d, { eventId: 'ya', remove: ['c'] }, NOW);
    expect(d.events[0]).toMatchObject({ memberIds: ['a', 'b'], updatedAt: NOW.toISOString() });
    expect(d.events[0].checkOnFollowUps).toBeDefined();
  });
});

describe('tools', () => {
  it('normalizes legacy event times to HH:MM', () => {
  const events = listEvents(fixture());
  expect(events.find((e) => e.id === 'all')?.time).toBe('10:00');
  expect(events.find((e) => e.id === 'ya')?.time).toBe('19:30');
});

it('retries a write once when Drive changed in between', async () => {
    const data = fixture();
    let saves = 0;
    const store = {
      load: async (): Promise<Loaded> => ({ data: structuredClone(data), files: {} }),
      save: async (_l: Loaded, _k: FileKey[]) => {
        saves++;
        if (saves === 1) throw new ConflictError('changed');
      },
    };
    const server = createMcpServer(store, { timeZone: 'America/Los_Angeles', now: () => NOW, newId });
    const tools = (server as unknown as { _registeredTools: Record<string, { handler: (a: unknown) => Promise<any> }> })._registeredTools;
    const res = await tools.mark_attendance.handler({ eventId: 'ya', date: '2026-12-04', marks: [{ personId: 'c', status: 'present' }] });
    expect(res.isError).toBeUndefined();
    expect(saves).toBe(2);
    const future = await tools.mark_attendance.handler({ eventId: 'ya', date: '2026-12-15', marks: [{ personId: 'c', status: 'present' }] });
    expect(future.isError).toBe(true);
  });

  it('uses the owner\'s calendar date', () => {
    expect(localDate(new Date('2026-12-15T05:00:00Z'), 'America/Los_Angeles')).toBe('2026-12-14');
  });
});
