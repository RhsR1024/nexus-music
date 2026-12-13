import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { join } from 'node:path';
import { favoriteHeartColor } from '../src/ui/tokens.ts';

const root = process.cwd();
const read = (rel: string) => readFileSync(join(root, rel), 'utf8');

test('favorite heart color matches GroovePlayer spiral red across all player interfaces', () => {
  assert.equal(favoriteHeartColor, '#F07A8C');

  const files = [
    'src/ui/VinylPlayer.tsx',
    'src/ui/Player.tsx',
    'src/ui/AMPlayer.tsx',
    'src/ui/AM2Player.tsx',
    'src/ui/ModernPlayer.tsx',
    'src/ui/PhotoPlayer.tsx',
    'src/ui/GroovePlayer.tsx',
    'src/ui/Groove2Player.tsx',
    'src/ui/TeletypePlayer.tsx',
    'src/ui/Teletype2Player.tsx',
    'src/ui/PlayerMenu.tsx',
    'src/ui/MiniPlayerSettings.tsx',
    'src/ui/TrackActions.tsx',
  ];

  for (const rel of files) {
    const content = read(rel);
    assert.match(content, /favoriteHeartColor/, `${rel} must use shared favoriteHeartColor`);
  }

  // VinylPlayer must color both its inline-lyrics header heart and turntable heart red when favorited
  const vinyl = read('src/ui/VinylPlayer.tsx');
  const vinylFavMatches = vinyl.match(/isFavorite\?favoriteHeartColor:paper\.heartInk/g) ?? [];
  assert.equal(vinylFavMatches.length, 2, 'VinylPlayer must apply favoriteHeartColor to both heart controls');
});

test('iOS audio tap attaches once at load and bypasses mid-playback audioMix mutation to prevent page-switch stutter', () => {
  const swiftEngine = read('modules/nexus-native/ios/NativePlaybackEngine.swift');
  const mmDsp = read('modules/nexus-native/ios/NexusAudioDSP.mm');
  const mvView = read('modules/nexus-native/ios/NexusPublicMVView.swift');

  // Attach audioMix during load before installing the item
  assert.match(swiftEngine, /if let track = tracks\.first \{ item\.audioMix = dsp\.audioMix\(for: track\) \}/);

  // syncAudioProcessing must NEVER mutate item.audioMix dynamically
  const syncBlockMatch = swiftEngine.match(/private func syncAudioProcessing\(\) \{[\s\S]*?\n  \}/);
  assert.ok(syncBlockMatch, 'syncAudioProcessing block must exist');
  assert.doesNotMatch(syncBlockMatch[0], /\.audioMix\s*=/, 'syncAudioProcessing must never mutate AVPlayerItem.audioMix mid-playback');

  // MTAudioProcessingTap callback must short-circuit when EQ and spectrum are both idle
  assert.match(mmDsp, /if\(!core->isProcessingNeeded\(\)\) return;/);

  // Embedded canvas/globe WKWebViews must not interfere with inline media playback session
  assert.match(mvView, /allowsInlineMediaPlayback = false/);
  assert.match(mvView, /mediaTypesRequiringUserActionForPlayback = \.all/);
});

test('iOS and Android lock-screen controls preserve smooth fade-in, fade-out and track-switch fades', () => {
  const swiftEngine = read('modules/nexus-native/ios/NativePlaybackEngine.swift');
  const kotlinEngine = read('modules/nexus-native/android/src/main/java/com/nexusmusic/nexusnative/NativePlaybackEngine.kt');
  const mediaService = read('modules/nexus-native/android/src/main/java/com/nexusmusic/nexusnative/NexusMediaPlaybackService.kt');

  // iOS lock screen pause/toggle must perform smooth fade-out while interruptions stay immediate
  assert.match(swiftEngine, /if action == "pause" \|\| \(action == "toggle" && wantsPlay\) \{\s*beginRemoteBackgroundTask\(\)\s*remotePause\(immediate: false\)/);
  assert.match(swiftEngine, /AVAudioSession\.interruptionNotification[\s\S]*?remotePause\(immediate: true\)/);
  assert.match(swiftEngine, /AVAudioSession\.routeChangeNotification[\s\S]*?remotePause\(immediate: true\)/);
  // iOS fade engine must protect active fades against JS remote echoes and wait for .playing before advancing fade-in
  assert.match(swiftEngine, /if !immediate && fadeMode == \.pauseOut \{\s*return\s*\}/);
  assert.match(swiftEngine, /let alreadyPlayingOrFadingIn = wantsPlay && activeItem != nil/);
  assert.match(swiftEngine, /guard player\.timeControlStatus == \.playing else \{/);
  assert.match(swiftEngine, /self\.scheduleFade\(mode: \.stopOut, from: startVol, to: 0, durationMs: tailMs\)/);
  assert.match(swiftEngine, /MPNowPlayingInfoPropertyPlaybackRate: wantsPlay \? player\.rate : 0/);

  // Android lock screen pause/toggle must perform smooth fade-out and forward setPlayWhenReady
  assert.match(kotlinEngine, /if \(action == "pause" \|\| \(action == "toggle" && wantsPlay\)\) \{\s*remotePause\(immediate = false\)/);
  assert.match(kotlinEngine, /if \(!immediate && fadeMode == FadeMode\.PAUSE_OUT\) \{\s*return\s*\}/);
  assert.match(kotlinEngine, /val alreadyPlayingOrFadingIn = wantsPlay && mediaInstalled && !isFadingOutStop/);
  assert.match(kotlinEngine, /if \(!player\.isPlaying\) \{\s*player\.volume = fadeFromVolume/);
  assert.match(kotlinEngine, /scheduleFade\(FadeMode\.STOP_OUT, startVol, 0f, tailMs\)/);
  assert.match(mediaService, /override fun setPlayWhenReady\(playWhenReady: Boolean\)/);
  assert.match(mediaService, /engine\.handleSystemCommand\(if \(playWhenReady\) "play" else "pause"\)/);
});
