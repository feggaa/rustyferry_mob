import { useContext, useEffect, useState } from 'react';
import { Animated, Easing, View } from 'react-native';
import { Reduced } from '../hooks/useReducedMotion';
import { useValue } from '../hooks/useValue';
import { styles } from '../styles/motion';

export function Progress({ fraction }: { fraction: number }) {
  const value = useValue(0);
  const [width, setWidth] = useState(0);
  const reduced = useContext(Reduced);
  useEffect(() => {
    const animation = Animated.timing(value, {
      toValue: fraction,
      duration: reduced ? 0 : 200,
      easing: Easing.out(Easing.quad),
      useNativeDriver: true,
    });
    animation.start();
    return () => animation.stop();
  }, [fraction, reduced, value]);
  const translateX = value.interpolate({
    inputRange: [0, 1],
    outputRange: [-width, 0],
  });
  return (
    <View
      style={styles.track}
      onLayout={event => setWidth(event.nativeEvent.layout.width)}
      accessibilityRole="progressbar"
      accessibilityValue={{ min: 0, max: 100, now: Math.round(fraction * 100) }}
    >
      {width > 0 && (
        <Animated.View style={[styles.fill, { transform: [{ translateX }] }]} />
      )}
    </View>
  );
}
