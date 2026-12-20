import { Feather } from '@react-native-vector-icons/feather/static';
import { Pressable, StyleSheet } from 'react-native';
import { deepTide } from '../styles/colors';

type Props = {
  action: 'Save' | 'Share';
  name: string;
  disabled: boolean;
  onPress: () => void;
};

export function FileAction({ action, name, disabled, onPress }: Props) {
  return (
    <Pressable
      accessibilityRole="button"
      accessibilityLabel={`${action} ${name}`}
      disabled={disabled}
      onPress={onPress}
      style={({ pressed }) => [
        styles.button,
        pressed && styles.pressed,
        disabled && styles.disabled,
      ]}
    >
      <Feather
        name={action === 'Share' ? 'share-2' : 'download'}
        size={18}
        color={deepTide.accent}
      />
    </Pressable>
  );
}

const styles = StyleSheet.create({
  button: {
    width: 32,
    height: 32,
    borderRadius: 22,
    alignItems: 'center',
    justifyContent: 'center',
  },
  pressed: { backgroundColor: deepTide.selection },
  disabled: { opacity: 0.4 },
});
