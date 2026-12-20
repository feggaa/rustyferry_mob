import { useContext, useEffect, type ReactNode } from 'react';
import { Animated } from 'react-native';
import { Reduced } from '../hooks/useReducedMotion';
import { useValue } from '../hooks/useValue';

export function Reveal({
  children,
  delay = 0,
}: {
  children: ReactNode;
  delay?: number;
}) {
  const reduced = useContext(Reduced);
  const value = useValue(0);
  useEffect(() => {
    const animation = reduced
      ? Animated.timing(value, {
          toValue: 1,
          duration: 150,
          useNativeDriver: true,
        })
      : Animated.spring(value, {
          toValue: 1,
          stiffness: 235,
          damping: 22,
          delay,
          useNativeDriver: true,
        });
    animation.start();
    return () => animation.stop();
  }, [delay, reduced, value]);
  const translateY = value.interpolate({
    inputRange: [0, 1],
    outputRange: [16, 0],
  });
  return (
    <Animated.View
      style={{ opacity: value, transform: reduced ? [] : [{ translateY }] }}
    >
      {children}
    </Animated.View>
  );
}
