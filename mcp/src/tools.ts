// The connector's tools. Reads load the Drive files fresh on every call, so an
// answer is as current as the app's last sync. Writes load, change and upload
// in one call, and record "Claude" as who made each mark and session version.
import { McpServer } from '@modelcontextprotocol/sdk/server/mcp.js';
import { z } from 'zod';
import { whoToCheckOn } from './checkon.ts';
import { ConflictError, type FileKey, type Loaded } from './drive.ts';
import {
  type AttdData,
  UserError,
  addPerson,
  findPeople,
  getAttendance,
  isDate,
  listEvents,
  listSessions,
  markAttendance,
  personHistory,
  updateRoster,
} from './model.ts';

export interface Store {
  load(): Promise<Loaded>;
  save(loaded: Loaded, keys: FileKey[]): Promise<void>;
}

export interface Options {
  /** IANA zone for "today", e.g. America/Los_Angeles. */
  timeZone: string;
  now?: () => Date;
  newId?: () => string;
}

const date = z.string().describe('Calendar date, YYYY-MM-DD');
const id = z.string().min(1).max(100);

export function createMcpServer(store: Store, opts: Options): McpServer {
  const now = opts.now ?? (() => new Date());
  const newId = opts.newId ?? (() => crypto.randomUUID());
  const today = () => localDate(now(), opts.timeZone);

  const server = new McpServer(
    { name: 'attd', version: '0.1.0' },
    {
      instructions:
        'Attendance from the owner\'s attd app, read from the Google Drive copy the app syncs. ' +
        'Answers are as current as the phone\'s last sync. Find ids with list_events and find_people ' +
        'before marking. Writes appear on the phone at its next sync. Nothing here deletes people, ' +
        'events or sessions.',
    }
  );

  const read = async <T>(fn: (data: AttdData) => T) => text((await store.load()).data, fn);

  const write = async <T>(keys: FileKey[], fn: (data: AttdData) => T) => {
    for (let attempt = 0; ; attempt++) {
      const loaded = await store.load();
      const result = fn(loaded.data);
      try {
        await store.save(loaded, keys);
        return json(result);
      } catch (error) {
        if (!(error instanceof ConflictError) || attempt > 0) throw error;
      }
    }
  };

  const tool = (
    name: string,
    meta: { title: string; description: string; inputSchema: z.ZodRawShape; readOnly: boolean },
    run: (args: any) => Promise<string>
  ) =>
    server.registerTool(
      name,
      {
        title: meta.title,
        description: meta.description,
        inputSchema: meta.inputSchema,
        annotations: { readOnlyHint: meta.readOnly, destructiveHint: false, openWorldHint: false },
      },
      async (args: unknown) => {
        try {
          return { content: [{ type: 'text' as const, text: await run(args) }] };
        } catch (error) {
          const message = error instanceof Error ? error.message : String(error);
          return { content: [{ type: 'text' as const, text: `Error: ${message}` }], isError: true };
        }
      }
    );

  tool(
    'list_events',
    {
      title: 'List events',
      description: 'Events in attd with schedule, roster size, sessions recorded and the last session date.',
      inputSchema: {},
      readOnly: true,
    },
    () => read((d) => ({ today: today(), events: listEvents(d) }))
  );

  tool(
    'find_people',
    {
      title: 'Find people',
      description:
        'People by name or family, optionally only one event\'s roster. Gives ids, rosters and the last date present.',
      inputSchema: { query: z.string().max(100).optional(), eventId: id.optional(), limit: z.number().int().min(1).max(500).optional() },
      readOnly: true,
    },
    (a) => read((d) => findPeople(d, a))
  );

  tool(
    'get_attendance',
    {
      title: 'Attendance for one meeting',
      description: 'Who was present, late, absent or unmarked at one event on one date, plus guests.',
      inputSchema: { eventId: id, date },
      readOnly: true,
    },
    (a) => read((d) => getAttendance(d, a.eventId, checkDate(a.date)))
  );

  tool(
    'list_sessions',
    {
      title: 'List recorded meetings',
      description: 'Recorded meetings of one event with present and absent counts, optionally in a date range.',
      inputSchema: { eventId: id, from: date.optional(), to: date.optional() },
      readOnly: true,
    },
    (a) => read((d) => listSessions(d, a.eventId, a.from && checkDate(a.from), a.to && checkDate(a.to)))
  );

  tool(
    'person_history',
    {
      title: 'One person\'s attendance',
      description: 'One person\'s marks per event: attended out of meetings, last present and the recent meetings.',
      inputSchema: { personId: id, eventId: id.optional(), last: z.number().int().min(1).max(100).optional() },
      readOnly: true,
    },
    (a) => read((d) => personHistory(d, a.personId, a))
  );

  tool(
    'who_to_check_on',
    {
      title: 'Who to check on',
      description:
        'The app\'s "Who to check on" flags: not coming recently, sudden drop, gone quiet, newcomer follow-up, ' +
        'one-time visitor. Follows the owner\'s "stop flagging" choices and hides people already followed up on.',
      inputSchema: { eventId: id.optional(), includeFollowedUp: z.boolean().optional() },
      readOnly: true,
    },
    (a) => read((d) => whoToCheckOn(d, a))
  );

  tool(
    'mark_attendance',
    {
      title: 'Mark attendance',
      description:
        'Mark people present, late or absent at one event on one date, or clear a mark. Uses that date\'s ' +
        'session or starts it. Other people\'s marks stay. The app keeps the previous version in its history.',
      inputSchema: {
        eventId: id,
        date,
        marks: z
          .array(z.object({ personId: id, status: z.enum(['present', 'late', 'absent', 'clear']) }))
          .min(1)
          .max(200),
      },
      readOnly: false,
    },
    (a) => {
      const day = checkDate(a.date);
      if (day > today()) throw new UserError(`${day} is after today (${today()}).`);
      return write(['sessions', 'history'], (d) => markAttendance(d, { ...a, date: day }, now(), newId));
    }
  );

  tool(
    'add_person',
    {
      title: 'Add a person',
      description:
        'Add a new person, as the app adds someone with no family, optionally onto event rosters. ' +
        'Refuses a name that already exists unless allowSameName is set.',
      inputSchema: {
        name: z.string().min(1).max(100),
        isVisitor: z.boolean().optional(),
        eventIds: z.array(id).max(20).optional(),
        allowSameName: z.boolean().optional(),
      },
      readOnly: false,
    },
    (a) => write(['families', 'events'], (d) => addPerson(d, a, now(), newId))
  );

  tool(
    'update_roster',
    {
      title: 'Update an event roster',
      description:
        'Add people to or remove them from one event\'s roster. Their past marks stay. An event with no ' +
        'roster includes everyone and is left that way.',
      inputSchema: { eventId: id, add: z.array(id).max(200).optional(), remove: z.array(id).max(200).optional() },
      readOnly: false,
    },
    (a) => write(['events'], (d) => updateRoster(d, a, now()))
  );

  return server;
}

function text<T>(data: AttdData, fn: (data: AttdData) => T): string {
  return json(fn(data));
}

function json(value: unknown): string {
  return JSON.stringify(value, null, 1);
}

function checkDate(value: string): string {
  if (!isDate(value)) throw new UserError(`${value} is not a date like 2026-12-14.`);
  return value;
}

/** YYYY-MM-DD in the given zone. */
export function localDate(at: Date, timeZone: string): string {
  return new Intl.DateTimeFormat('en-CA', { timeZone, year: 'numeric', month: '2-digit', day: '2-digit' }).format(at);
}
