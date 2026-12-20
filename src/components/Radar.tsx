import { useContext, useEffect } from 'react';
import { Animated, Easing, Text, View } from 'react-native';
import { type Peer } from '../ferry';
import { Reduced } from '../hooks/useReducedMotion';
import { useValue } from '../hooks/useValue';
import { styles } from '../styles/motion';
import { PaperPlane } from './PaperPlane';
import { Pulse } from './Pulse';
import { Reveal } from './Reveal';

const positions = [
  [-85, -50],
  [94, 36],
  [52, -94],
  [-52, 92],
  [-115, 20],
  [116, -38],
];

export function Radar({ peers, active }: { peers: Peer[]; active: boolean }) {
  const reduced = useContext(Reduced);
  const orbit = useValue(0);
  useEffect(() => {
    if (reduced || !active) return;
    const loop = Animated.loop(
      Animated.timing(orbit, {
        toValue: 1,
        duration: 8800,
        easing: Easing.linear,
        isInteraction: false,
        useNativeDriver: true,
      }),
    );
    loop.start();
    return () => loop.stop();
  }, [active, reduced, orbit]);
  const rotate = orbit.interpolate({
    inputRange: [0, 1],
    outputRange: ['0deg', '360deg'],
  });
  return (
    <View
      style={styles.radar}
      accessible={false}
      importantForAccessibility="no-hide-descendants"
      accessibilityElementsHidden
    >
      {[258, 196, 138, 96].map(size => (
        <View
          key={size}
          style={[
            styles.ring,
            styles.radarRing,
            { width: size, height: size },
          ]}
        />
      ))}
      {active && !reduced && (
        <>
          <Pulse phase={0} />
          <Pulse phase={1800} />
        </>
      )}
      <Animated.View style={[styles.orbit, { transform: [{ rotate }] }]}>
        <View style={styles.comet} />
      </Animated.View>
      <View style={styles.beacon}>
        <PaperPlane />
      </View>
      {peers.slice(0, positions.length).map((peer, index) => (
        <View
          key={peer.id}
          style={{
            position: 'absolute',
            transform: [
              { translateX: positions[index][0] },
              { translateY: positions[index][1] },
            ],
          }}
        >
          <Reveal delay={index * 65}>
            <View style={styles.dot}>
              <Text style={styles.initial}>
                {peer.name.slice(0, 1).toUpperCase()}
              </Text>
            </View>
          </Reveal>
        </View>
      ))}
    </View>
  );
}
