import { useEffect, useState } from 'react';
import { AppState, DeviceEventEmitter, ScrollView, Text, View } from 'react-native';
import { SafeAreaView } from 'react-native-safe-area-context';
import { useFerry, type MediaFile, type Peer } from './ferry';
import { Button } from './components/Button';
import { Decision } from './components/Decision';
import { Header } from './components/Header';
import { Reveal } from './components/Reveal';
import { SendReview } from './components/SendReview';
import { TabBar, type Page } from './components/TabBar';
import { Inbox } from './screens/Inbox';
import { Nearby } from './screens/Nearby';
import { Settings } from './screens/Settings';
import { Transfers } from './screens/Transfers';
import { s } from './styles/app';

export function Home() {
  const ferry = useFerry();
  const { snapshot, message, failure, busy, restart, act } = ferry;
  const [page, setPage] = useState<Page>('Nearby');
  const [files, setFiles] = useState<MediaFile[]>([]);
  const [sendTarget, setSendTarget] = useState<Peer>();
  const [checkShares, setCheckShares] = useState(true);
  const { takeSharedFiles } = ferry;

  useEffect(() => {
    const incoming = DeviceEventEmitter.addListener('FerrySharedFiles', () => setCheckShares(true));
    const foreground = AppState.addEventListener('change', state => {
      if (state === 'active') setCheckShares(true);
    });
    return () => {
      incoming.remove();
      foreground.remove();
    };
  }, []);

  useEffect(() => {
    if (!checkShares || busy || files.length) return;
    setCheckShares(false);
    void takeSharedFiles(selection => {
      setFiles(selection);
      setPage('Nearby');
      setCheckShares(true);
    });
  }, [busy, checkShares, files.length, takeSharedFiles]);
  const transfers = Object.entries(
    snapshot?.activity.transfers ?? {},
  ).reverse();
  const running = transfers.filter(([, transfer]) => !transfer.result);
  const pending = Object.keys(snapshot?.activity.pending ?? {}).length;
  const problem = failure || snapshot?.activity.discovery_error;
  const off = ferry.preferences?.enabled === false;
  const status = problem
    ? 'Offline'
    : off
    ? 'Ferry off'
    : ferry.copying
    ? 'Copying…'
    : busy
    ? 'Working…'
    : snapshot
    ? '●  Listening'
    : 'Starting…';
  const openTransfers = () => setPage('Transfers');
  function chooseFiles(peer: Peer, selected: MediaFile[]) {
    setSendTarget(peer);
    setFiles(selected);
  }
  function cancelFileReview() {
    ferry.act({ op: 'clear', paths: files.map(file => file.path) });
    setFiles([]);
    setSendTarget(undefined);
  }
  function sendSelectedFiles() {
    if (!sendTarget) return;
    ferry.send(sendTarget, files, () => {
      setFiles([]);
      setSendTarget(undefined);
      openTransfers();
    });
  }
  const notices = (
    <>
      {!!ferry.copyError && (
        <Text accessibilityLiveRegion="polite" style={s.error}>
          {ferry.copyError}
        </Text>
      )}
      {problem && (
        <View style={s.panel}>
          <Text style={s.error}>{problem}</Text>
          <Text style={s.detail}>
            Check Wi-Fi and local network access in Settings.
          </Text>
          <Button
            label="Reconnect"
            disabled={busy || running.length > 0}
            onPress={restart}
          />
        </View>
      )}
    </>
  );
  return (
    <SafeAreaView style={s.screen}>
      <Header status={status} />
      {page === 'Inbox' ? (
        <Inbox ferry={ferry} notices={notices} />
      ) : (
        <ScrollView key={page} contentContainerStyle={s.content} keyboardShouldPersistTaps="handled">
          {notices}
          {page === 'Settings' && <Settings ferry={ferry} />}
          {page === 'Nearby' && (
            <Nearby ferry={ferry} sharedFiles={files} onPicked={chooseFiles}
              onDiscard={cancelFileReview} openSettings={() => setPage('Settings')} />
          )}
          {page === 'Transfers' && <Transfers transfers={transfers} ferry={ferry} />}
        </ScrollView>
      )}
      {!!message && (
        <Reveal key={message}>
          <Text accessibilityLiveRegion="polite" style={s.toast}>
            {message}
          </Text>
        </Reveal>
      )}
      {page !== 'Transfers' && (running.length > 0 || pending > 0) && (
        <Button
          label={`${running.length} active · ${pending} queued · View transfers →`}
          onPress={openTransfers}
        />
      )}
      <TabBar page={page} navigate={setPage} />
      <Decision ferry={ferry} onReceive={openTransfers} />
      {sendTarget && (
        <SendReview
          recipient={sendTarget.name}
          files={files}
          busy={busy}
          onCancel={cancelFileReview}
          onSend={sendSelectedFiles}
        />
      )}
    </SafeAreaView>
  );
}
