import { View } from 'react-native';
import { styles } from '../styles/motion';
import { PaperPlane } from './PaperPlane';

export function SendIcon() {
  return <View style={styles.sendIcon}><PaperPlane /></View>;
}
