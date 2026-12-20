import { Text, View } from 'react-native';
import { type Transfer } from '../ferry';
import { bytes } from '../utils/bytes';
import { Button } from './Button';
import { Progress } from './Progress';
import { Reveal } from './Reveal';
import { s } from '../styles/app';

export function TransferCard({
  transfer,
  cancel,
}: {
  transfer: Transfer;
  cancel: () => void;
}) {
  const { label, incoming, done, total, result, success } = transfer;
  const fraction = success ? 1 : total ? Math.min(done / total, 1) : 0;
  const stage = incoming
    ? 'Receiving'
    : total
    ? 'Sending'
    : 'Waiting for acceptance';
  return (
    <Reveal>
      <View style={s.panel}>
        <Text style={s.name}>{label || 'Incoming request'}</Text>
        <View style={s.row}>
          <Text style={[s.flex, result && !success ? s.error : s.accent]}>
            {result ?? stage}
          </Text>
          {!result && <Button label="Cancel" onPress={cancel} />}
        </View>
        {(!result || success) && <Progress fraction={fraction} />}
        <Text style={s.detail}>
          {bytes(done)} / {bytes(total)} · {Math.floor(fraction * 100)}%
        </Text>
      </View>
    </Reveal>
  );
}
