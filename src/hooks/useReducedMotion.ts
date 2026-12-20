import { createContext, useEffect, useState } from 'react';
import { AccessibilityInfo } from 'react-native';

export const Reduced = createContext(true);

export function useReducedMotion() {
  const [reduced, setReduced] = useState(true);
  useEffect(() => {
    const listener = AccessibilityInfo.addEventListener(
      'reduceMotionChanged',
      setReduced,
    );
    AccessibilityInfo.isReduceMotionEnabled().then(setReduced, () =>
      setReduced(true),
    );
    return () => listener.remove();
  }, []);
  return reduced;
}
