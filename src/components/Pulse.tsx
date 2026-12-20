import { useEffect } from 'react';
import { Animated, Easing } from 'react-native';
import { useValue } from '../hooks/useValue';
import { styles } from '../styles/motion';

export function Pulse({ phase }: { phase: number }) {
  const value = useValue(0);
  useEffect(() => {
    const loop = Animated.loop(
      Animated.timing(value, {
        toValue: 1,
        duration: 3600,
        easing: Easing.linear,
        isInteraction: false,
        useNativeDriver: true,
      }),
    );
    const timer = setTimeout(() => loop.start(), phase);
    return () => {
      clearTimeout(timer);
      loop.stop();
    };
  }, [phase, value]);
  const opacity = value.interpolate({
    inputRange: [0, 0.12, 1],
    outputRange: [0, 0.58, 0],
  });
  const scale = value.interpolate({
    inputRange: [0, 1],
    outputRange: [0.28, 1.1],
  });
  return (
    <Animated.View
      style={[
        styles.ring,
        { width: 268, height: 268, opacity, transform: [{ scale }] },
      ]}
    />
  );
}
