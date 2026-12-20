import { useEffect, useState, type ReactNode } from 'react';
import { FlatList, Text, View } from 'react-native';
import { savedFiles, type Ferry } from '../ferry';
import { useInbox } from '../hooks/useInbox';
import { FileAction } from '../components/FileAction';
import { FilePreview } from '../components/FilePreview';
import { Reveal } from '../components/Reveal';
import { s } from '../styles/app';

export function Inbox({ ferry, notices }: { ferry: Ferry; notices: ReactNode }) {
  const { busy, copying, act, saveFile } = ferry;
  const { files, loading, error } = useInbox(ferry.inboxRevision);
  const [saved, setSaved] = useState<Set<string>>();
  const [checking, setChecking] = useState(true);
  const [statusError, setStatusError] = useState(false);

  useEffect(() => {
    if (copying || !files.length) return;
    let active = true;
    setChecking(true);
    savedFiles(files).then(paths => {
      if (!active) return;
      setSaved(paths);
      setStatusError(false);
    }).catch(() => {
      if (active) setStatusError(true);
    }).finally(() => {
      if (active) setChecking(false);
    });
    return () => { active = false; };
  }, [files, copying]);

  return (
    <FlatList
      style={s.flex}
      contentContainerStyle={s.content}
      data={files}
      keyExtractor={file => file.path}
      ListHeaderComponent={
        <Reveal>
          <View style={s.stack}>
            {notices}
            <Text style={s.title}>Inbox</Text>
            {error && <Text style={s.error}>Could not refresh Inbox. Retrying automatically.</Text>}
            {statusError && files.length > 0 && <Text style={s.error}>Could not check saved files.</Text>}
          </View>
        </Reveal>
      }
      ListEmptyComponent={error ? undefined : (
        <Text style={s.detail}>{loading ? 'Loading Inbox…' : 'Received files will appear here.'}</Text>
      )}
      renderItem={({ item: file }) => (
        <View style={[s.panel, s.row]}>
          <View style={s.flex}>
            <FilePreview file={file} disabled={busy} />
          </View>
          <View style={{
            display: 'flex',
            flexDirection: 'column'
            }}>
            {saved && !saved.has(file.path) && (
              <FileAction action="Save" name={file.name} disabled={busy || checking || copying > 0}
                onPress={() => saveFile(file.path, () => setSaved(paths => new Set(paths).add(file.path)))} />
            )}
            <FileAction action="Share" name={file.name} disabled={busy}
              onPress={() => act({ op: 'share', path: file.path })} />
          </View>
          
        </View>
      )}
    />
  );
}
