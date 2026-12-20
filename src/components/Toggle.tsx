import { Switch, Text, View } from 'react-native';
import { deepTide } from '../styles/colors';
import { s } from '../styles/settings';

type ToggleProps = {
  label: string;
  value: boolean;
  disabled: boolean;
  onChange: (value: boolean) => void;
};

export function Toggle({label, value, disabled, onChange}: ToggleProps) {
  return (
    <View style={s.row}>
      <Text style={s.label}>{label}</Text>
      <Switch accessibilityLabel={label} trackColor={{true: deepTide.selection, false: deepTide.border}}
        ios_backgroundColor={deepTide.tileHover} thumbColor={value ? deepTide.accent : deepTide.secondary}
        disabled={disabled} value={value} onValueChange={onChange} />
    </View>
  );
}
