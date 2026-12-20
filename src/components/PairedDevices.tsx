import { Alert, Text, View } from 'react-native';
import { type Ferry } from '../ferry';
import { Button } from './Button';
import { s } from '../styles/settings';

export function PairedDevices({ferry}: {ferry: Ferry}) {
  const {snapshot, busy, act} = ferry;
  const devices = snapshot?.trusted ?? [];
  function forget(id: string, name: string) {
    Alert.alert(`Forget ${name}?`, 'You will need to pair again to send files.', [
      {text: 'Cancel', style: 'cancel'},
      {text: 'Forget', style: 'destructive', onPress: () => { act({op: 'forget', peer: id}); }},
    ]);
  }
  return (
    <View style={s.panel}>
      <Text style={s.kicker}>PAIRED DEVICES</Text>
      {!devices.length && <Text style={s.detail}>{ferry.preferences?.enabled ? 'No paired devices yet.' : 'Turn on Ferry to manage paired devices.'}</Text>}
      {devices.map(device => (
        <View key={device.id} style={s.row}>
          <View style={s.flex}>
            <Text style={s.name}>{device.name}</Text>
            <Text style={s.detail}>{snapshot?.peers.some(peer => peer.id === device.id) ? 'Nearby' : 'Offline'} · {device.id.slice(0, 8)}</Text>
          </View>
          <Button label="Forget" disabled={busy} onPress={() => forget(device.id, device.name)} />
        </View>
      ))}
    </View>
  );
}
