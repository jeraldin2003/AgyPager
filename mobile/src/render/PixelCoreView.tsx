import React, { useEffect, useState } from 'react';
import { StyleSheet, View } from 'react-native';
import type { AgentActivity, AgentLifecycle } from '../protocol/types';
import { pixelColorHex, samplePixelGrid } from './PixelMotion';

interface Props {
  lifecycle: AgentLifecycle;
  activity?: AgentActivity;
  size?: number;
}

export const PixelCoreView: React.FC<Props> = ({ lifecycle, activity, size = 30 }) => {
  const [elapsed, setElapsed] = useState(0);

  useEffect(() => {
    const start = Date.now();
    const id = setInterval(() => {
      setElapsed((Date.now() - start) / 1000);
    }, 50);
    return () => clearInterval(id);
  }, [lifecycle, activity]);

  const color = pixelColorHex(lifecycle, activity);
  const samples = samplePixelGrid(lifecycle, elapsed);
  const cell = Math.floor((size - 4) / 3);

  return (
    <View style={[styles.grid, { width: size, height: size }]}>
      {samples.map((s) => (
        <View
          key={s.index}
          style={{
            width: cell,
            height: cell,
            margin: 0.5,
            borderRadius: 2,
            backgroundColor: color,
            opacity: s.intensity,
            transform: [{ scale: s.scale }],
          }}
        />
      ))}
    </View>
  );
};

const styles = StyleSheet.create({
  grid: {
    flexDirection: 'row',
    flexWrap: 'wrap',
    alignItems: 'center',
    justifyContent: 'center',
  },
});
