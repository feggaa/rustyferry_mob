import { useEffect } from 'react';
import { Text, View } from 'react-native';
import { type Ferry, type MediaFile, type Peer } from '../ferry';
import { Button } from '../components/Button';
import { Radar } from '../components/Radar';
import { Reveal } from '../components/Reveal';
import { SendIcon } from '../components/SendIcon';
import { s } from '../styles/app';
import { bytes } from '../utils/bytes';

const RESCAN_INTERVAL_MS = 10_000;

export function Nearby({
  ferry,
  sharedFiles,
  onDiscard,
  onPicked,
  openSettings,
}: {
  ferry: Ferry;
  sharedFiles: MediaFile[];
  onDiscard: () => void;
  openSettings: () => void;
  onPicked: (peer: Peer, files: MediaFile[]) => void;
}) {
  const { snapshot, busy, act, rescan } = ferry;
  const peers = snapshot?.peers ?? [];
  const everyone = snapshot?.everyone ?? false;
  const discovering = !!ferry.preferences?.enabled && !!snapshot && !ferry.failure && !snapshot.activity.discovery_error;

  useEffect(() => {
    // A forced refresh clears discovered peers, so only retry an empty list.
    if (!discovering || peers.length > 0) return;
    const timer = setInterval(rescan, RESCAN_INTERVAL_MS);
    return () => clearInterval(timer);
  }, [discovering, peers.length, rescan]);

  const selection = sharedFiles.length > 0 && (
    <View style={s.panel}>
      <Text style={s.kicker}>CHOOSE A DEVICE</Text>
      <Text style={s.name} numberOfLines={2}>
        {sharedFiles.length === 1 ? sharedFiles[0].name : `${sharedFiles.length} files ready to share`}
      </Text>
      <Text style={s.detail}>{bytes(sharedFiles.reduce((total, file) => total + file.size, 0))}</Text>
      <Button label="Discard selection" disabled={busy} onPress={onDiscard} />
    </View>
  );

  function selectDevice(peer: Peer) {
    if (!peer.trusted) return act({ op: 'pair', peer: peer.id });
    if (sharedFiles.length) return onPicked(peer, sharedFiles);
    return ferry.pickFiles(files => onPicked(peer, files));
  }

  if (ferry.preferences?.enabled === false) {
    return (
      <View style={s.panel}>
        {selection}
        <Text style={s.title}>Ferry is off</Text>
        <Text style={s.detail}>
          Turn on sharing in Settings to find devices and receive files.
        </Text>
        <Button
          label="Open Settings"
          tone="mint"
          onPress={openSettings}
        />
      </View>
    );
  }
  return (
    <>
      {selection || <Radar peers={peers} active={discovering} />}
      <View style={s.identity}>
        <Text style={s.title}>{snapshot?.name || 'Starting Ferry…'}</Text>
        <Text style={s.detail}>
          {everyone
            ? 'Visible to everyone for up to 10 minutes'
            : 'Visible to paired devices only'}
        </Text>
        <Button
          label={everyone ? 'Switch to paired only' : 'Make visible for 10 min'}
          tone={everyone ? 'quiet' : 'mint'}
          disabled={!snapshot || busy}
          onPress={() => act({ op: 'visible', everyone: !everyone })}
        />
      </View>
      <Text style={s.heading}>
        Nearby <Text style={s.accent}>{peers.length}</Text>
      </Text>
      {!peers.length && (
        <Text style={s.detail}>
          Use the same Wi-Fi. Make the other phone visible, open Ferry settings
          on desktop, or run ferry receive in a terminal.
        </Text>
      )}
      {peers.map((peer, index) => (
        <Reveal key={peer.id} delay={Math.min(index, 8) * 55}>
          <View style={[s.panel, s.row]}>
            <View style={s.flex}>
              <Text style={s.name}>{peer.name}</Text>
              <Text style={s.detail}>
                {peer.os} · {peer.id.slice(0, 8)}
                {peer.trusted ? ' · Paired' : ''}
              </Text>
            </View>
            <Button
              label={!peer.trusted ? 'Pair' : sharedFiles.length ? 'Review' : 'Send'}
              icon={peer.trusted ? <SendIcon /> : undefined}
              disabled={busy}
              tone={peer.trusted ? 'mint' : 'quiet'}
              onPress={() => selectDevice(peer)}
            />
          </View>
        </Reveal>
      ))}
    </>
  );
}
