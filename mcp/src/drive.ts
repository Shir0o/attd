// Reads and writes the app's sync files in the owner's Google Drive.
//
// The app keeps its data as JSON files in a Drive folder named
// "Attendance Tracker Data" (lib/features/settings/data/drive_service.dart).
// It uses the drive.file scope, which only sees files made by the same Google
// Cloud project, so the connector's OAuth client must live in that project.
//
// Drive v3 has no conditional upload, so a write checks each file's version
// just before uploading and gives up if the phone synced in between; the
// caller then reloads and tries once more.
import type { AttdData } from './model.ts';

export const FOLDER_NAME = 'Attendance Tracker Data';

export const FILES = {
  events: 'events.json',
  families: 'families.json',
  sessions: 'sessions.json',
  history: 'sessions_history.json',
} as const;
export type FileKey = keyof typeof FILES;

const API = 'https://www.googleapis.com/drive/v3';
const UPLOAD = 'https://www.googleapis.com/upload/drive/v3';

interface RemoteFile {
  id: string;
  version: string;
}

export interface Loaded {
  data: AttdData;
  files: Partial<Record<FileKey, RemoteFile>>;
}

export class ConflictError extends Error {}
export class DriveError extends Error {}

export class DriveStore {
  private readonly token: string;
  private readonly fetchImpl: typeof fetch;

  constructor(token: string, fetchImpl?: typeof fetch) {
    this.token = token;
    // Workers' fetch must be called with the global object as `this`. Stored
    // bare and called as this.fetchImpl(...), it runs with the DriveStore as
    // `this` and throws "Illegal invocation", so wrap it in an arrow.
    this.fetchImpl = fetchImpl ?? ((input, init) => fetch(input, init));
  }

  async load(): Promise<Loaded> {
    const files = await this.listFiles();
    const read = async (key: FileKey, fallback: unknown) => {
      const file = files[key];
      if (!file) return fallback;
      const res = await this.call(`${API}/files/${file.id}?alt=media`);
      return res.json();
    };
    if (!files.sessions || !files.events || !files.families) {
      throw new DriveError(
        'The attendance data is not in Google Drive yet. Turn on Drive sync in the app and sync once.'
      );
    }
    const [events, families, sessions, history] = await Promise.all([
      read('events', []),
      read('families', []),
      read('sessions', []),
      read('history', {}),
    ]);
    if (!Array.isArray(events) || !Array.isArray(families) || !Array.isArray(sessions) || !isObject(history)) {
      throw new DriveError('A data file in Drive is not in the shape the app writes. Nothing was changed.');
    }
    return { data: { events, families, sessions, history: history as AttdData['history'] }, files };
  }

  /** Uploads the named files, unless any of them changed in Drive since `loaded`. */
  async save(loaded: Loaded, keys: FileKey[]): Promise<void> {
    const now = await this.listFiles();
    for (const key of keys) {
      if (now[key]?.version !== loaded.files[key]?.version) {
        throw new ConflictError(`${FILES[key]} changed in Drive while writing.`);
      }
    }
    for (const key of keys) {
      const file = loaded.files[key];
      if (!file) continue; // The connector never creates the app's files.
      await this.call(`${UPLOAD}/files/${file.id}?uploadType=media`, {
        method: 'PATCH',
        headers: { 'content-type': 'application/json; charset=utf-8' },
        body: JSON.stringify(loaded.data[key]),
      });
    }
  }

  private async listFiles(): Promise<Partial<Record<FileKey, RemoteFile>>> {
    const folderQuery = `name = '${FOLDER_NAME}' and mimeType = 'application/vnd.google-apps.folder' and trashed = false`;
    const folders = await this.list(folderQuery, 'files(id)');
    const folderId = folders[0]?.id;
    if (!folderId) {
      throw new DriveError(
        'No "Attendance Tracker Data" folder is visible. Turn on Drive sync in the app, and check that the ' +
          'connector uses an OAuth client from the same Google Cloud project as the app.'
      );
    }
    const inFolder = await this.list(`'${folderId}' in parents and trashed = false`, 'files(id,name,version)');
    const out: Partial<Record<FileKey, RemoteFile>> = {};
    for (const [key, name] of Object.entries(FILES) as [FileKey, string][]) {
      const f = inFolder.find((x) => x.name === name);
      if (f) out[key] = { id: f.id, version: String(f.version) };
    }
    return out;
  }

  private async list(q: string, fields: string): Promise<{ id: string; name?: string; version?: string }[]> {
    const url = `${API}/files?${new URLSearchParams({ q, fields, spaces: 'drive', pageSize: '100' })}`;
    const res = await this.call(url);
    const body = (await res.json()) as { files?: { id: string; name?: string; version?: string }[] };
    return body.files ?? [];
  }

  private async call(url: string, init: RequestInit = {}): Promise<Response> {
    const headers = new Headers(init.headers);
    headers.set('authorization', `Bearer ${this.token}`);
    const res = await this.fetchImpl(url, { ...init, headers });
    if (!res.ok) {
      if (res.status === 401) throw new DriveError('Google sign-in expired. Reconnect the attd connector.');
      throw new DriveError(`Google Drive answered ${res.status}.`);
    }
    return res;
  }
}

function isObject(value: unknown): boolean {
  return typeof value === 'object' && value !== null && !Array.isArray(value);
}
