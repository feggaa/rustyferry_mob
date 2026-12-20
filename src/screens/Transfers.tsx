import { Text, View } from 'react-native';
import { type Ferry, type Transfer } from '../ferry';
import { Reveal } from '../components/Reveal';
import { TransferCard } from '../components/TransferCard';
import { Button } from '../components/Button';
import { s } from '../styles/app';

export function Transfers({ transfers, ferry }: {
  transfers: [string, Transfer][];
  ferry: Ferry;
}) {
  const { act, snapshot, busy } = ferry;
  const pending = Object.entries(snapshot?.activity.pending ?? {});
  return (
    <Reveal>
      <View style={s.stack}>
        <Text style={s.title}>Transfers</Text>
        <Text style={s.detail}>
          {transfers.length || pending.length
            ? 'Keep both devices connected. Reopen Ferry if a transfer is interrupted.'
            : 'Pair with a nearby device, then tap Send files. Incoming requests appear automatically.'}
        </Text>
        {pending.map(([job, send]) => {
          const nearby = snapshot?.peers.some(peer => peer.trusted && peer.id === send.peer);
          return (
            <View key={job} style={s.panel}>
              <Text style={s.name}>{send.label}</Text>
              <Text style={s.detail}>
                {send.manual ? 'Paused · Retry manually' : `Waiting to retry · ${send.retries} of 3 retries used`}
                {!nearby && ' · Paired device unavailable'}
              </Text>
              <View style={s.row}>
                <Button label="Retry" tone="mint" disabled={busy || !nearby}
                  onPress={() => act({ op: 'retry', job })} />
                <Button label="Discard" disabled={busy} onPress={() => act({ op: 'discard', job })} />
              </View>
            </View>
          );
        })}
        {transfers.map(([id, transfer]) => (
          <TransferCard
            key={id}
            transfer={transfer}
            cancel={() => act({ op: 'cancel', id: Number(id) })}
          />
        ))}
      </View>
    </Reveal>
  );
}
