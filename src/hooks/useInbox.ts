import { useEffect, useRef, useState } from 'react';
import { AppState } from 'react-native';
import { readInbox, type MediaFile } from '../ferry';

const REFRESH_INTERVAL_MS = 10_000;

export function useInbox(revision: number) {
  const [files, setFiles] = useState<MediaFile[]>([]);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState(false);
  const refresh = useRef<() => void>(() => {});

  useEffect(() => {
    let disposed = false;
    let running = false;
    let pending = false;
    let previous: MediaFile[] = [];

    async function update() {
      if (disposed || AppState.currentState !== 'active') return;
      if (running) {
        pending = true;
        return;
      }
      running = true;
      try {
        previous = await readInbox(previous);
        if (!disposed) {
          setFiles(previous);
          setError(false);
        }
      } catch {
        if (!disposed) setError(true);
      } finally {
        running = false;
        if (!disposed) setLoading(false);
        if (pending) {
          pending = false;
          void update();
        }
      }
    }

    refresh.current = update;
    const timer = setInterval(update, REFRESH_INTERVAL_MS);
    const subscription = AppState.addEventListener('change', state => {
      if (state === 'active') void update();
    });
    return () => {
      disposed = true;
      clearInterval(timer);
      subscription.remove();
    };
  }, []);

  useEffect(() => { refresh.current(); }, [revision]);
  return { files, loading, error };
}
