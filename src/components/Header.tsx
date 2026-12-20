import { Text, View } from 'react-native';
import { s } from '../styles/app';

export function Header({ status }: { status: string }) {
  return (
    <View style={[s.row, s.header]}>
      <Text style={s.brand}>
        Rusty<Text style={s.accent}>Ferry</Text>
      </Text>
      <Text style={s.detail}>{status}</Text>
    </View>
  );
}
