import { useState } from 'react';
import { Animated } from 'react-native';

export function useValue(initial: number) {
  return useState(() => new Animated.Value(initial))[0];
}
