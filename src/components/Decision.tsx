import { Modal, ScrollView, Text, View } from 'react-native';
import { SafeAreaView } from 'react-native-safe-area-context';
import { type Ferry } from '../ferry';
import { bytes } from '../utils/bytes';
import { Button } from './Button';
import { Reveal } from './Reveal';
import { s } from '../styles/app';

export function Decision({
  ferry,
  onReceive,
}: {
  ferry: Ferry;
  onReceive: () => void;
}) {
  const { snapshot, act, busy } = ferry;
  const pairing = Object.entries(snapshot?.activity.codes ?? {})[0];
  const offer = Object.values(snapshot?.activity.offers ?? {})[0];
  if (!pairing && !offer) return null;
  const [peer, code] = pairing ?? [offer.peer, ''];
  const name = pairing
    ? snapshot?.peers.find(p => p.id === peer)?.name
    : offer.name;
  function answer(yes: boolean) {
    if (pairing) return act({ op: 'confirm', peer, code, yes });
    if (yes) onReceive();
    return act({ op: 'answer', offer: offer.id, yes });
  }
  return (
    <Modal
      transparent
      animationType="fade"
      onRequestClose={() => {
        if (!busy) answer(false);
      }}
    >
      <SafeAreaView style={s.scrim}>
        <ScrollView contentContainerStyle={s.sheet}>
          <Reveal key={code || offer.id}>
            <View style={s.panel}>
              <Text style={s.kicker}>
                {pairing
                  ? 'VERIFY DEVICE'
                  : offer.trusted
                  ? 'PAIRED DEVICE'
                  : 'UNPAIRED DEVICE'}
              </Text>
              <Text style={s.title}>{name || 'Nearby device'}</Text>
              <Text selectable style={s.detail}>
                {peer}
              </Text>
              {pairing ? (
                <>
                  <Text style={s.code}>{code}</Text>
                  <Text style={s.detail}>
                    Only pair if both screens show this exact code.
                  </Text>
                </>
              ) : (
                <>
                  <Text style={s.heading}>
                    {offer.count} files · {bytes(offer.bytes)}
                  </Text>
                  <Text style={s.detail}>{offer.names.join('\n')}</Text>
                </>
              )}
              <Button
                disabled={busy}
                tone="mint"
                label={pairing ? 'Codes match' : 'Accept files'}
                onPress={() => answer(true)}
              />
              <Button
                disabled={busy}
                label="Decline"
                onPress={() => answer(false)}
              />
            </View>
          </Reveal>
        </ScrollView>
      </SafeAreaView>
    </Modal>
  );
}
