import { useContext, type ReactNode } from 'react';
import { Animated, Pressable, Text } from 'react-native';
import { Reduced } from '../hooks/useReducedMotion';
import { useValue } from '../hooks/useValue';
import { styles } from '../styles/motion';

type ButtonProps = {
  label: string;
  icon?: ReactNode;
  compact?: boolean;
  onPress: () => void;
  tone?: 'mint' | 'quiet' | 'muted';
  disabled?: boolean;
  children?: ReactNode;
};

export function Button({
  label,
  icon,
  compact,
  onPress,
  tone = 'quiet',
  disabled,
  children,
}: ButtonProps) {
  const scale = useValue(1);
  const reduced = useContext(Reduced);
  function bounce(toValue: number) {
    Animated.spring(scale, {
      toValue,
      stiffness: 430,
      damping: 23,
      useNativeDriver: true,
    }).start();
  }
  return (
    <Pressable
      accessibilityRole="button"
      accessibilityLabel={label}
      disabled={disabled}
      accessibilityState={{ disabled }}
      onPress={onPress}
      onPressIn={() => bounce(0.93)}
      onPressOut={() => bounce(1)}
    >
      {({ pressed }) => (
        <Animated.View
          style={[
            styles.button,
            compact && { paddingHorizontal: 7 },
            icon != null && { flexDirection: 'row', gap: 6 },
            styles[tone],
            {
              opacity: disabled ? 0.45 : pressed ? 0.75 : 1,
              transform: reduced ? [] : [{ scale }],
            },
          ]}
        >
          {children ?? (
            <>
              <Text style={[styles.buttonLabel, tone === 'mint' && styles.dark]}>
                {label}
              </Text>
              {icon}
            </>
          )}
        </Animated.View>
      )}
    </Pressable>
  );
}
