import { Platform, Text, View } from 'react-native';
import { type Ferry } from '../ferry';
import { Button } from '../components/Button';
import { DeviceName } from '../components/DeviceName';
import { PairedDevices } from '../components/PairedDevices';
import { Reveal } from '../components/Reveal';
import { Toggle } from '../components/Toggle';
import { s } from '../styles/settings';

export function Settings({ferry}: {ferry: Ferry}) {
  const {preferences, snapshot, busy, savePreferences, folder, changeFolder, copying} = ferry;
  if (!preferences) return <Text style={s.detail}>Loading settings…</Text>;
  const active = Object.values(snapshot?.activity.transfers ?? {}).some(transfer => !transfer.result);
  const locked = busy || active || copying > 0 || (!snapshot && !ferry.failure);
  return (
    <Reveal>
      <View style={s.stack}>
        <Text style={s.title}>Settings</Text>
        <View style={s.panel}>
          <Toggle label="Ferry" value={preferences.enabled} disabled={locked}
            onChange={enabled => savePreferences({enabled})} />
          <Text style={s.detail}>{preferences.enabled ? 'Find devices and receive files on this network.' : 'Network sharing is off. Your inbox is still available.'}</Text>
          <DeviceName key={preferences.name} ferry={ferry} disabled={locked} />
          <Toggle label="Visible to everyone" value={!!snapshot?.everyone} disabled={busy || !preferences.enabled || !snapshot}
            onChange={everyone => ferry.act({op: 'visible', everyone})} />
          <Text style={s.detail}>Returns to paired devices only after 10 minutes or when Ferry restarts.</Text>
        </View>
        <View style={s.panel}>
          <Text style={s.kicker}>RECEIVING</Text>
          <Toggle label="Auto-accept paired devices" value={preferences.autoAccept} disabled={locked}
            onChange={autoAccept => savePreferences({autoAccept})} />
          <Text style={s.detail}>{preferences.autoAccept ? 'Paired devices can save files without asking. Other devices still need approval.' : 'Ask before saving each transfer.'}</Text>
          <Text style={s.kicker}>AUTOMATIC COPY</Text>
          <Text style={s.name}>{folder || 'Inbox only'}</Text>
          <Text style={s.detail}>{ferry.downloads
            ? 'New files are also saved in shared Downloads. No storage permission is needed.'
            : 'Keep originals in Inbox and copy new arrivals to a second folder. A cloud folder may sync files online.'}</Text>
          {Platform.OS === 'android' && <Text style={s.detail}>For a custom location, open or create a subfolder, then tap Use this folder and Allow.</Text>}
          {Platform.OS === 'android' && Platform.Version >= 29 && !ferry.downloads && (
            <Button label="Use Download/RustyFerry" disabled={locked} onPress={() => changeFolder('downloadsFolder')} />
          )}
          <Button label={folder ? 'Change folder' : 'Choose folder'} tone="mint" disabled={locked} onPress={() => changeFolder('chooseFolder')} />
          {(!!folder || !!ferry.copyError) && <Button label="Use Inbox only" disabled={locked} onPress={() => changeFolder('resetFolder')} />}
        </View>
        <Text style={s.detail}>{active || copying ? 'Wait for transfers and copies to finish before changing settings.' : 'Changing the name or auto-accept restarts Ferry and clears session activity.'}</Text>
        <PairedDevices ferry={ferry} />
      </View>
    </Reveal>
  );
}
