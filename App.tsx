import { StatusBar } from 'react-native';
import { SafeAreaProvider } from 'react-native-safe-area-context';
import { Reduced, useReducedMotion } from './src/hooks/useReducedMotion';
import { Home } from './src/Home';

export default function App() {
  const reduced = useReducedMotion();
  return (
    <SafeAreaProvider>
      <StatusBar barStyle="light-content" />
      <Reduced.Provider value={reduced}>
        <Home />
      </Reduced.Provider>
    </SafeAreaProvider>
  );
}
