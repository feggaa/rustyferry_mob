import { View } from 'react-native';
import { Button } from './Button';
import { s } from '../styles/app';

const pages = ['Nearby', 'Transfers', 'Inbox', 'Settings'] as const;
export type Page = (typeof pages)[number];

export function TabBar({ page, navigate }: { page: Page; navigate: (page: Page) => void }) {
  return (
    <View style={s.nav}>
      {pages.map(tab => (
        <Button
          key={tab}
          label={tab}
          compact
          tone={page === tab ? 'mint' : 'muted'}
          onPress={() => navigate(tab)}
        />
      ))}
    </View>
  );
}
