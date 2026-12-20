import { View } from 'react-native';
import { styles } from '../styles/motion';

export function PaperPlane() {
  return (
    <View style={styles.plane}>
      <View style={styles.wing} />
      <View style={styles.fold} />
    </View>
  );
}
