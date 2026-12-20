import { useCallback, useEffect, useRef, useState } from 'react';
import { Alert, AppState, NativeModules, Platform } from 'react-native';

export type Peer = { id: string; name: string; os: string; trusted: boolean };
type Offer = {
  id: number;
  peer: string;
  name: string;
  trusted: boolean;
  names: string[];
  bytes: number;
  count: number;
};
export type Transfer = {
  label: string;
  incoming: boolean;
  done: number;
  total: number;
  result: string | null;
  success: boolean;
};
export type PendingSend = {
  label: string;
  peer: string;
  retries: number;
  manual: boolean;
};
export type MediaFile = {
  path: string;
  name: string;
  size: number;
  mime: string;
  mediaType: 'image' | 'video' | 'file';
  previewPath?: string;
};
export type Preferences = { enabled: boolean; name: string; autoAccept: boolean };
type Snapshot = {
  name: string;
  trusted: Pick<Peer, 'id' | 'name'>[];
  everyone: boolean;
  peers: Peer[];
  activity: {
    discovery_error: string | null;
    notice: string | null;
    received: string[];
    codes: Record<string, string>;
    offers: Record<string, Offer>;
    transfers: Record<string, Transfer>;
    pending: Record<string, PendingSend>;
  };
};
type Folder = { folder: string; downloads?: boolean };
type FolderAction = 'chooseFolder' | 'resetFolder' | 'downloadsFolder';
type Command =
  | { op: 'stop' | 'poll' | 'refresh' | 'pick' | 'sharedFiles' | 'inbox' | 'preferences' }
  | { op: 'start'; enabled: boolean; alias: string; auto_accept: boolean }
  | ({ op: 'savePreferences' } & Preferences)
  | { op: 'folder' | FolderAction }
  | { op: 'copyReceived'; paths: string[] }
  | { op: 'forget'; peer: string }
  | { op: 'visible'; everyone: boolean }
  | { op: 'pair'; peer: string }
  | { op: 'confirm'; peer: string; code: string; yes: boolean }
  | { op: 'answer'; offer: number; yes: boolean }
  | { op: 'send'; peer: string; paths: string[] }
  | { op: 'clear'; paths: string[] }
  | { op: 'inspect' | 'saved'; paths: string[] }
  | { op: 'cancel'; id: number }
  | { op: 'retry' | 'discard'; job: string }
  | { op: 'export' | 'open' | 'share'; path: string };

async function request<T = unknown>(command: Command): Promise<T> {
  const ferry = NativeModules.Ferry as
    | { request(input: string): Promise<string> }
    | undefined;
  if (!ferry)
    throw new Error('Ferry is missing. Rebuild the native app with Rust.');
  const response: T & { error?: string } = JSON.parse(
    await ferry.request(JSON.stringify(command)),
  );
  if (response.error) throw new Error(response.error);
  return response;
}

export async function readInbox(previous: MediaFile[]) {
  const { paths } = await request<{ paths: string[] }>({ op: 'inbox' });
  if (paths.length === previous.length && paths.every((path, i) => path === previous[i].path)) {
    return previous;
  }
  const known = new Map(previous.map(file => [file.path, file]));
  const added = paths.filter(path => !known.has(path));
  if (added.length) {
    const { files } = await request<{ files: MediaFile[] }>({ op: 'inspect', paths: added });
    for (const file of files) known.set(file.path, file);
  }
  return paths.map(path => known.get(path)).filter((file): file is MediaFile => !!file);
}

export async function savedFiles(files: MediaFile[]) {
  const { paths } = await request<{ paths: string[] }>({
    op: 'saved', paths: files.map(file => file.path),
  });
  return new Set(paths);
}

export async function openFile(path: string) {
  try {
    await request({ op: 'open', path });
  } catch (error) {
    Alert.alert('Cannot open file', error instanceof Error ? error.message : String(error));
  }
}

export type Ferry = ReturnType<typeof useFerry>;

export function useFerry() {
  const [snapshot, setSnapshot] = useState<Snapshot>();
  const [preferences, setPreferences] = useState<Preferences>();
  const [destination, setDestination] = useState<Folder>({folder: ''});
  const prompted = useRef(false);
  const [copyError, setCopyError] = useState('');
  const [copying, setCopying] = useState(0);
  const [inboxRevision, setInboxRevision] = useState(0);
  const enabled = useRef(false);
  const [message, setMessage] = useState('');
  const [failure, setFailure] = useState('');
  const [attempt, setAttempt] = useState(0);
  const [busy, setBusy] = useState(false);
  const locked = useRef(false);
  const refreshing = useRef(false);

  const rescan = useCallback(async () => {
    if (!enabled.current || locked.current || refreshing.current || AppState.currentState !== 'active') return;
    refreshing.current = true;
    try {
      await request({ op: 'refresh' });
    } catch (error) {
      setMessage(String(error));
    } finally {
      refreshing.current = false;
    }
  }, []);

  useEffect(() => {
    let disposed = false;
    let timer: ReturnType<typeof setTimeout>;
    async function poll() {
      if (disposed) return;
      try {
        const next = await request<Snapshot>({ op: 'poll' });
        const paths = next.activity.received;
        if (paths.length) {
          setInboxRevision(value => value + 1);
          setCopying(count => count + 1);
          request({ op: 'copyReceived', paths })
            .catch(error => setCopyError(`Copy failed. Originals remain in Inbox. ${String(error)}`))
            .finally(() => setCopying(count => count - 1));
        }
        if (disposed) return;
        setSnapshot(next);
        if (next.activity.notice) setMessage(next.activity.notice);
        const active = Object.values(next.activity.transfers).some(
          t => !t.result,
        );
        if (!disposed && enabled.current) timer = setTimeout(poll, active ? 200 : 650);
      } catch (error) {
        if (!disposed) setFailure(String(error));
      }
    }
    async function start() {
      try {
        const saved = await request<Preferences>({ op: 'preferences' });
        if (disposed) return;
        setPreferences(saved);
        enabled.current = saved.enabled;
        request<Folder>({op: 'folder'})
          .then(result => { if (!disposed) setDestination(result); })
          .catch(error => {
            if (disposed) return;
            setDestination({folder: 'Folder unavailable'});
            setCopyError(`Choose the folder again in Settings. ${String(error)}`);
          });
        await request({ op: 'start', enabled: saved.enabled, alias: saved.name, auto_accept: saved.autoAccept });
        await poll();
      } catch (error) {
        if (!disposed) setFailure(String(error));
      }
    }
    start();
    const subscription = AppState.addEventListener('change', state => {
      if (state === 'active') void rescan();
    });
    return () => {
      disposed = true;
      clearTimeout(timer);
      subscription.remove();
    };
  }, [attempt, rescan]);

  useEffect(() => {
    if (!message) return;
    const timer = setTimeout(() => setMessage(''), 5000);
    return () => clearTimeout(timer);
  }, [message]);

  const run = useCallback(async (action: () => Promise<void>) => {
    if (locked.current) return;
    locked.current = true;
    setBusy(true);
    try {
      await action();
    } catch (error) {
      setMessage(String(error));
    } finally {
      locked.current = false;
      setBusy(false);
    }
  }, []);

  const takeSharedFiles = useCallback((onFiles: (files: MediaFile[]) => void) => {
    return run(async () => {
      const { files } = await request<{ files: MediaFile[] }>({ op: 'sharedFiles' });
      if (files.length) onFiles(files);
    });
  }, [run]);

  function act(command: Command) {
    return run(async () => {
      await request(command);
      if (command.op === 'discard' && !enabled.current) {
        setSnapshot(await request<Snapshot>({ op: 'poll' }));
      }
      if (command.op === 'pair') setMessage('Waiting for a pairing code…');
      if (command.op === 'confirm' && command.yes)
        setMessage('Waiting for the other device…');
    });
  }

  function pickFiles(onPicked: (files: MediaFile[]) => void) {
    return run(async () => {
      const { files } = await request<{ files: MediaFile[] }>({ op: 'pick' });
      if (files.length) onPicked(files);
    });
  }

  function send(peer: Peer, files: MediaFile[], onSent: () => void) {
    return run(async () => {
      if (!files.length) return;
      const paths = files.map(file => file.path);
      await request({ op: 'send', peer: peer.id, paths });
      onSent();
      await request({ op: 'clear', paths });
    });
  }

  function saveFile(path: string, onSaved: () => void) {
    return run(async () => {
      const result = await request<{ saved: boolean }>({ op: 'export', path });
      if (result.saved) onSaved();
    });
  }


  function savePreferences(changes: Partial<Preferences>) {
    return run(async () => {
      if (!preferences) return;
      const next = { ...preferences, ...changes };
      await request({ op: 'savePreferences', ...next });
      setPreferences(next);
      await restart();
    });
  }

  function changeFolder(op: FolderAction) {
    return run(async () => {
      const result = await request<Folder>({op});
      setDestination(result);
      setCopyError('');
      prompted.current = false;
    });
  }

  useEffect(() => {
    if (Platform.OS !== 'android' || destination.downloads || !destination.folder || !copyError) return;
    if (busy || copying || prompted.current || Object.values(snapshot?.activity.transfers ?? {}).some(t => !t.result)) return;
    prompted.current = true;
    Alert.alert('Automatic copy unavailable',
      'Your originals stay in Inbox. If folder access was revoked, select the folder again and tap Allow.', [
        {text: 'Not now', style: 'cancel'},
        {text: 'Choose folder', onPress: () => { changeFolder('chooseFolder'); }},
      ]);
  }, [copyError, busy, copying, destination, snapshot, changeFolder]);

  async function restart() {
    try {
      await request({ op: 'stop' });
    } catch (error) {
      setFailure(String(error));
      return;
    }
    setFailure('');
    setSnapshot(undefined);
    setAttempt(value => value + 1);
  }

  return {
    snapshot,
    preferences,
    savePreferences,
    folder: destination.folder,
    downloads: destination.downloads,
    changeFolder,
    copying,
    copyError,
    message,
    failure,
    busy,
    restart,
    rescan,
    act,
    pickFiles,
    takeSharedFiles,
    send,
    saveFile,
    inboxRevision,
  };
}
