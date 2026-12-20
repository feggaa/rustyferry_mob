import { StyleSheet } from 'react-native';
import { deepTide } from './colors';

export const s = StyleSheet.create({
  stack: {gap: 14, paddingTop: 12},
  title: {fontSize: 28, fontWeight: '700', color: deepTide.text},
  panel: {backgroundColor: deepTide.card, borderRadius: 24, gap: 12, padding: 18},
  row: {flexDirection: 'row', alignItems: 'center', gap: 10},
  flex: {flex: 1},
  label: {flex: 1, fontWeight: '600', fontSize: 17, color: deepTide.text},
  name: {fontWeight: '600', fontSize: 16, color: deepTide.text},
  input: {flex: 1, minHeight: 46, paddingHorizontal: 12, color: deepTide.text, backgroundColor: deepTide.content, borderRadius: 14},
  detail: {fontSize: 14, lineHeight: 20, color: deepTide.secondary},
  kicker: {color: deepTide.accent, fontSize: 11, fontWeight: '700', letterSpacing: 2, marginTop: 6},
});
