import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { join } from 'node:path';
import { PlaybackController, type MediaResolver, type PlaybackBackend, type PlaybackToken } from '../src/playback/controller.ts';
import { makeQueue } from '../src/domain/queue.ts';
import type { Track } from '../src/domain/track.ts';

const root = process.cwd();
const read = (rel: string) => readFileSync(join(root, rel), 'utf8');

function sampleTrack(id: string): Track {
  return {
    origin: { kind: 'online', platform: 'wy', id },
    title: `Song ${id}`,
    artist: 'Artist',
    album: 'Album',
    durationMs: 200_000,
    metadata: {},
    qualities: [{ id: '320k' }],
  };
}

test('PlaybackController.subscribeMeta stays silent on steady progress ticks and fires on structural changes', async () => {
  const resolver: MediaResolver = {
    async resolve() {
      return { url: 'https://example.com/audio.m4a', quality: '320k' };
    },
  };
  let loadedToken: PlaybackToken | undefined;
  const backend: PlaybackBackend = {
    stop() {},
    load(_media, token) { loadedToken = token; },
    play() {},
    pause() {},
    seek() {},
  };
  const queue = makeQueue([{ id: 'e1', track: sampleTrack('1') }]);
  const controller = new PlaybackController(resolver, backend, queue);

  await controller.play();
  assert.ok(loadedToken);
  controller.onReady(loadedToken, { duration: 200 });
  // Establish initial duration + cross 0.15s resolving-hold threshold
  controller.onProgress(loadedToken, 0.5, 200, false);

  let fullCalls = 0;
  let metaCalls = 0;
  const unsubFull = controller.subscribe(() => { fullCalls++; });
  const unsubMeta = controller.subscribeMeta(() => { metaCalls++; });

  // Steady progress ticks must NOT notify subscribeMeta
  controller.onProgress(loadedToken, 1.0, 200, false);
  controller.onProgress(loadedToken, 1.25, 200, false);
  controller.onProgress(loadedToken, 1.5, 200, false);
  controller.onProgress(loadedToken, 1.75, 200, false);
  assert.equal(fullCalls, 4);
  assert.equal(metaCalls, 0);

  // Duplicate tick with identical state notifies neither listener
  controller.onProgress(loadedToken, 1.75, 200, false);
  assert.equal(fullCalls, 4);
  assert.equal(metaCalls, 0);

  // Buffering state change DOES notify subscribeMeta
  controller.onProgress(loadedToken, 1.75, 200, true);
  assert.equal(fullCalls, 5);
  assert.equal(metaCalls, 1);

  // Returning to non-buffering DOES notify subscribeMeta
  controller.onProgress(loadedToken, 2.0, 200, false);
  assert.equal(fullCalls, 6);
  assert.equal(metaCalls, 2);

  // Seek DOES notify subscribeMeta
  controller.seek(45);
  assert.equal(fullCalls, 7);
  assert.equal(metaCalls, 3);
  assert.equal(controller.getMetaSnapshot().position, 45);

  // Pause DOES notify subscribeMeta
  controller.pause();
  assert.equal(metaCalls, 4);
  assert.equal(controller.getMetaSnapshot().intent, 'paused');

  unsubFull();
  unsubMeta();
  controller.dispose();
});

test('PlaybackController.subscribeMeta notifies once when position crosses 0.15s start threshold', async () => {
  const resolver: MediaResolver = {
    async resolve() {
      return { url: 'https://example.com/audio.m4a' };
    },
  };
  let loadedToken: PlaybackToken | undefined;
  const backend: PlaybackBackend = {
    stop() {},
    load(_media, token) { loadedToken = token; },
    play() {},
    pause() {},
  };
  const controller = new PlaybackController(resolver, backend, makeQueue([{ id: 'e2', track: sampleTrack('2') }]));
  await controller.play();
  assert.ok(loadedToken);
  controller.onReady(loadedToken);
  controller.onProgress(loadedToken, 0.05, 180, false);

  let metaCalls = 0;
  controller.subscribeMeta(() => { metaCalls++; });
  controller.onProgress(loadedToken, 0.10, 180, false);
  assert.equal(metaCalls, 0);

  // Crossing > 0.15s wakes meta listeners (e.g. useStablePlaybackStatus)
  controller.onProgress(loadedToken, 0.25, 180, false);
  assert.equal(metaCalls, 1);

  // Subsequent ticks above 0.15s stay silent
  controller.onProgress(loadedToken, 0.50, 180, false);
  controller.onProgress(loadedToken, 0.75, 180, false);
  assert.equal(metaCalls, 1);

  controller.dispose();
});

test('iOS and Android native playback modules keep thermal power-gate contract aligned', () => {
  const swiftMod = read('modules/nexus-native/ios/NexusPlaybackModule.swift');
  const kotlinMod = read('modules/nexus-native/android/src/main/java/com/nexusmusic/nexusnative/NexusPlaybackModule.kt');
  for (const method of ['setSpectrumEnabled', 'setBackgroundProgressEnabled', 'setAppForeground']) {
    assert.match(swiftMod, new RegExp(`AsyncFunction\\("${method}"\\)`), `iOS module must expose ${method}`);
    assert.match(kotlinMod, new RegExp(`AsyncFunction\\("${method}"\\)`), `Android module must expose ${method}`);
  }

  // iOS engine must not spam MPNowPlayingInfoCenter XPC on progress/listening ticks
  const swiftEngine = read('modules/nexus-native/ios/NativePlaybackEngine.swift');
  assert.match(swiftEngine, /if kind != "progress" && kind != "listening" \{\s*updateNowPlaying\(\)/);

  // Android DSP processor must support zero-conversion fast passthrough when DSP is idle
  const kotlinProcessor = read('modules/nexus-native/android/src/main/java/com/nexusmusic/nexusnative/NexusDspAudioProcessor.kt');
  assert.match(kotlinProcessor, /if \(!dsp\.isProcessingNeeded\(\) && inputEncoding == C\.ENCODING_PCM_16BIT\)/);
});
