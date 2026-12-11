import { useState, useSyncExternalStore, type ReactNode } from 'react';
import { Pressable, ScrollView, StyleSheet, Switch, View, useWindowDimensions } from 'react-native';
import { LinearGradient } from 'expo-linear-gradient';
import { Ionicons } from '@expo/vector-icons';
import { useSafeAreaInsets } from 'react-native-safe-area-context';
import type { Services } from '../app/services.ts';
import type { StageStyle } from '../app/preferences.ts';
import type { Track } from '../domain/track.ts';
import { Lyrics } from './Lyrics.tsx';
import { Text } from './Typography.tsx';

export const stageStyles = [['classic', '经典'], ['neon', '霓虹'], ['cyberpunk', '赛博'], ['aurora', '炫彩']] as const;

const backgrounds: Record<StageStyle, readonly [string, string, string]> = {
  classic: ['#060607', '#060607', '#060607'],
  neon: ['#0C1C2D', '#221238', '#07111C'],
  cyberpunk: ['#05212E', '#2D112B', '#080C18'],
  aurora: ['#1B244E', '#3A1F46', '#0D3329'],
};

export function StagePlayer({
  services,
  track,
  lyricTrack,
  font,
  controls,
  onMore,
  onStyle,
  onLyricSource,
}: {
  services: Services;
  track: Track;
  lyricTrack: Track;
  font?: string;
  controls: ReactNode;
  onMore: () => void;
  onStyle: () => void;
  onLyricSource?: () => void;
}) {
  const insets = useSafeAreaInsets();
  const prefs = useSyncExternalStore(services.preferences.subscribe, services.preferences.getSnapshot);
  const [choosing, setChoosing] = useState(false);
  const [error, setError] = useState('');
  const [lyricsRequest, setLyricsRequest] = useState(0);
  const { width, height, fontScale } = useWindowDimensions();
  const landscape = width > height;
  const largeText = fontScale > 1.4;

  const save = (patch: { stageStyle?: StageStyle; stageBackdrop?: boolean }) => {
    void services.preferences.update(patch).then(() => setError('')).catch(() => setError('舞台设置未保存，原设置保留'));
  };

  const backdrop = prefs.stageBackdrop && prefs.stageStyle !== 'classic';
  const topInset = landscape ? 8 : Math.max(insets.top + 4, 52);
  const sideInset = landscape ? Math.max(insets.left, insets.right, 24) : 22;

  return (
    <View testID="stage-player" style={{ flex: 1, minHeight: 0, backgroundColor: '#060607' }}>
      {/* IMG_4872 has no title row; keep the track name in the AX tree for skin parity. */}
      <Text accessibilityLabel={track.title} style={{ position: 'absolute', top: 0, left: 0, width: 1, height: 1, fontSize: 1, color: 'transparent' }}>{track.title}</Text>

      {/* Edge-to-edge full-bleed background */}
      {backdrop && (
        <LinearGradient
          testID="stage-backdrop"
          pointerEvents="none"
          colors={backgrounds[prefs.stageStyle]}
          start={{ x: 0.15, y: 0 }}
          end={{ x: 0.85, y: 1 }}
          style={StyleSheet.absoluteFill}
        />
      )}

      {/* Top HUD controls aligned with the outer dismiss handle */}
      <View style={{ position: 'absolute', top: topInset, right: landscape ? Math.max(insets.right + 12, 16) : 14, flexDirection: 'row', alignItems: 'center', gap: 4, zIndex: 5 }}>
        {onLyricSource && (
          <Pressable accessibilityRole="button" accessibilityLabel="选择歌词来源" onPress={onLyricSource} style={{ width: 44, height: 44, alignItems: 'center', justifyContent: 'center' }}>
            <Ionicons name="language-outline" size={18} color="rgba(255,255,255,0.58)" />
          </Pressable>
        )}
        <Pressable accessibilityRole="button" accessibilityLabel="打开全部歌词与偏移设置" onPress={() => setLyricsRequest(v => v + 1)} style={{ width: 44, height: 44, alignItems: 'center', justifyContent: 'center' }}>
          <Ionicons name="text-outline" size={18} color="rgba(255,255,255,0.58)" />
        </Pressable>
        <Pressable accessibilityRole="button" accessibilityLabel="更多播放控制" onPress={onMore} style={{ width: 44, height: 44, alignItems: 'center', justifyContent: 'center' }}>
          <Ionicons name="ellipsis-horizontal" size={20} color="rgba(255,255,255,0.72)" />
        </Pressable>
      </View>

      {/* Native TextKit/Choreographer stage lyric viewport (zero JS polling, word-group AX, double-tap seek) */}
      <View testID="stage-lyric-viewport" collapsable={false} style={{ flex: 1, minHeight: 0, overflow: 'hidden', paddingHorizontal: landscape ? sideInset : 18 }}>
        <Lyrics services={services} track={lyricTrack} font={font} presentation="stage" chrome={false} openRequest={lyricsRequest} />
      </View>

      {/* Bottom style selector / panel + shared transport */}
      <View style={{ flexShrink: 0, gap: landscape ? 2 : 6, paddingHorizontal: sideInset, paddingBottom: landscape ? 4 : Math.max(insets.bottom + 8, 16) }}>
        {choosing ? (
          <View testID="stage-style-panel" style={{ gap: 8, padding: 14, borderRadius: 20, backgroundColor: 'rgba(20,22,28,0.82)', borderWidth: 1, borderColor: 'rgba(255,255,255,0.14)' }}>
            <View style={{ flexDirection: 'row', alignItems: 'center', justifyContent: 'space-between' }}>
              <Text style={{ color: 'rgba(255,255,255,0.88)', fontSize: 13.5, fontWeight: '700' }}>舞台视觉风格</Text>
              <Pressable accessibilityRole="button" accessibilityLabel="收起舞台样式" onPress={() => setChoosing(false)} style={{ width: 32, height: 32, alignItems: 'center', justifyContent: 'center' }}>
                <Ionicons name="close" size={18} color="rgba(255,255,255,0.75)" />
              </Pressable>
            </View>
            <ScrollView horizontal={!largeText} showsHorizontalScrollIndicator={false} contentContainerStyle={{ flexDirection: 'row', flexWrap: largeText ? 'wrap' : 'nowrap', gap: 8 }}>
              {stageStyles.map(([id, title]) => {
                const selected = prefs.stageStyle === id;
                return (
                  <Pressable
                    key={id}
                    testID={`stage-style-${id}`}
                    accessibilityRole="radio"
                    accessibilityState={{ selected }}
                    onPress={() => save({ stageStyle: id })}
                    style={{
                      paddingHorizontal: largeText ? 12 : 18,
                      minHeight: largeText ? 48 : 36,
                      borderRadius: largeText ? 24 : 18,
                      alignItems: 'center',
                      justifyContent: 'center',
                      backgroundColor: selected ? '#FFFFFF' : 'rgba(255,255,255,0.06)',
                      borderWidth: 1,
                      borderColor: selected ? '#FFFFFF' : 'rgba(255,255,255,0.24)',
                    }}
                  >
                    <Text numberOfLines={1} style={{ color: selected ? '#111111' : '#FFFFFF', fontSize: largeText ? 15 : 14, fontWeight: selected ? '700' : '500' }}>{title}</Text>
                  </Pressable>
                );
              })}
            </ScrollView>
            <View style={{ flexDirection: 'row', gap: 12, alignItems: 'center', minHeight: largeText ? 44 : 34 }}>
              <Text style={{ color: 'rgba(255,255,255,0.88)', flex: 1, fontSize: 14, fontWeight: '500' }}>动态背景</Text>
              <Switch accessibilityLabel="舞台背景" value={prefs.stageBackdrop} onValueChange={value => save({ stageBackdrop: value })} trackColor={{ true: '#B5B7BC', false: 'rgba(255,255,255,0.22)' }} thumbColor="#FFFFFF" />
            </View>
            {!!error && <Text accessibilityRole="alert" style={{ color: '#FFD7BA' }}>{error}</Text>}
          </View>
        ) : (
          <View style={{ flexDirection: 'row', alignItems: 'center', justifyContent: 'space-between', minHeight: landscape ? 36 : 40 }}>
            <Pressable
              testID="stage-style-selector"
              accessibilityRole="button"
              accessibilityLabel="舞台样式"
              accessibilityValue={{ text: stageStyles.find(([id]) => id === prefs.stageStyle)![1] }}
              onPress={() => setChoosing(true)}
              style={{ minHeight: 34, paddingHorizontal: 14, borderRadius: 17, borderWidth: 1, borderColor: 'rgba(255,255,255,0.24)', backgroundColor: 'rgba(255,255,255,0.08)', justifyContent: 'center' }}
            >
              <Text style={{ color: 'rgba(255,255,255,0.88)', fontSize: 13, fontWeight: '600' }}>舞台样式 · {stageStyles.find(([id]) => id === prefs.stageStyle)![1]}</Text>
            </Pressable>
            <Pressable accessibilityRole="button" accessibilityLabel="调整播放界面" onPress={onStyle} style={{ minWidth: 44, minHeight: 44, alignItems: 'center', justifyContent: 'center' }}>
              <Ionicons name="options-outline" size={20} color="rgba(255,255,255,0.68)" />
            </Pressable>
          </View>
        )}
        {controls}
      </View>
    </View>
  );
}
