import { useState } from 'react';
import { Text, TextInput, View } from 'react-native';
import { type Ferry } from '../ferry';
import { Button } from './Button';
import { deepTide } from '../styles/colors';
import { s } from '../styles/settings';

export function DeviceName({ferry, disabled}: {ferry: Ferry; disabled: boolean}) {
  const saved = ferry.preferences?.name || ferry.snapshot?.name || '';
  const [edit, setEdit] = useState<string>();
  const draft = edit ?? saved;
  const name = draft.trim();
  const save = () => {
    if (!name && !ferry.preferences?.name) {
      setEdit(undefined);
      return;
    }
    return ferry.savePreferences({name});
  };
  return (
    <>
      <Text style={s.kicker}>DEVICE NAME</Text>
      <View style={s.row}>
        <TextInput style={s.input} accessibilityLabel="Device name" placeholder="Use device default"
          placeholderTextColor={deepTide.tertiary} selectionColor={deepTide.accent}
          maxLength={40} autoCorrect={false} value={draft}
          onChangeText={setEdit} editable={!disabled} />
        <Button label={name ? 'Save' : 'Reset'} disabled={disabled || name === saved} onPress={save} />
      </View>
      <Text style={s.detail}>Clear the name to restore the device default.</Text>
    </>
  );
}
