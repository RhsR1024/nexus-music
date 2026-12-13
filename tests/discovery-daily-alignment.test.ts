import test from 'node:test';
import assert from 'node:assert/strict';
import crypto from 'node:crypto';
import { readFileSync } from 'node:fs';
import { join } from 'node:path';
import { QQDailyClient } from '../src/providers/qqDaily.ts';
import { AccountDailyClient } from '../src/providers/accountDaily.ts';
import {
  AccountDiscoveryClient,
  parseKugouPersonalFmRows,
  parseKugouRecentSongs,
  parseKugouRecommendedPlaylists,
  parseQQHomeFeed,
} from '../src/providers/accountDiscovery.ts';
import { QishuiProvider } from '../src/providers/qishui.ts';
import { AccountFeatureCache } from '../src/providers/accountFeatureCache.ts';
import { MusicAccounts, type MusicAccount, type MusicSession } from '../src/providers/musicAccounts.ts';
import { MusicAuthFlow } from '../src/providers/musicAuth.ts';
import { MusicWebLoginCoordinator } from '../src/providers/musicWebLogin.ts';
import { QQAccountTransfer } from '../src/providers/qqAccountTransfer.ts';
import type { HTTPClient } from '../src/providers/http.ts';
import type { Track } from '../src/domain/track.ts';

const md5 = async (value: string) => crypto.createHash('md5').update(value).digest('hex');
const sha1 = async (value: string) => crypto.createHash('sha1').update(value).digest('hex');
const sha256 = async (value: string) => crypto.createHash('sha256').update(value).digest('hex');
const signal = () => new AbortController().signal;

const qqAccount: MusicAccount = {
  id: 'a'.repeat(64),
  platform: 'tx',
  label: 'QQ',
  username: 'qq:2:123456',
  capabilities: ['daily'],
  updatedAt: 100,
};
const qqSession: MusicSession = {
  version: 1,
  platform: 'tx',
  accountId: qqAccount.id,
  userId: '123456',
  cookies: { login_type: '1', uin: 'o000123456', qqmusic_key: 'Q_H_L_synthetic_token' },
};
const qqKey = 'qmk-synthetic_daily_key_999999';

const kgAccount: MusicAccount = {
  id: 'b'.repeat(64),
  platform: 'kg',
  label: '酷狗',
  username: '888888',
  capabilities: ['daily'],
  updatedAt: 200,
};
const kgSession: MusicSession = {
  version: 1,
  platform: 'kg',
  accountId: kgAccount.id,
  userId: '888888',
  mid: '0123456789abcdef0123456789abcdef',
  token: 'kg-synthetic-token',
};

const fullQQSong = (mid: string, opts?: { omitMediaMid?: boolean }) => ({
  mid,
  title: `Track ${mid}`,
  singer: [{ name: 'Tester' }],
  album: { mid: 'alb1', name: 'Album 1' },
  file: opts?.omitMediaMid ? {} : { media_mid: mid, size_128mp3: 1000 },
  interval: 200,
});

test('QQ fetchOfficialDaily resolves Skills daily leniently (missing media_mid & single-song fallback) and never calls Radar', async () => {
  const seenUrls: string[] = [];
  const client = new QQDailyClient({
    http: async (url, req) => {
      seenUrls.push(url);
      if (url.includes('/discover/daily-mix')) {
        return {
          ret: 0,
          sub_ret: 0,
          songlist: [
            { songMid: 'm1', songName: 'Song 1', singerName: 'Singer 1' },
            { songMid: 'm2', songName: 'Song 2', singerName: 'Singer 2' },
            { songMid: 'm3', songName: 'Song 3', singerName: 'Singer 3' },
          ],
        };
      }
      const body = JSON.parse(req.body!);
      assert.equal(body.radio, undefined, 'fetchOfficialDaily must never call GetRadarSong');
      return {
        code: 0,
        detail_0: { code: 0, data: { track_info: fullQQSong('m1') } },
        detail_1: { code: 0, data: { track_info: fullQQSong('m2', { omitMediaMid: true }) } },
        detail_2: { code: 0, data: { track_info: { mid: 'wrong-mid' } } },
      };
    },
  });

  const res = await client.fetchOfficialDaily(
    qqAccount,
    { ...qqSession, qqDailyKey: qqKey, qqDailyKeyOwner: qqAccount.id },
    signal(),
  );
  assert.equal(res.kind, 'tx_official_daily');
  assert.equal(res.reason, '');
  assert.deepEqual(
    res.tracks.map(t => t.origin.id),
    ['m1', 'm2', 'm3'],
  );
  assert.equal(res.tracks[1]!.metadata.strMediaMid, 'm2');
  assert.equal(res.tracks[2]!.title, 'Song 3');
  assert.equal(res.tracks[2]!.artist, 'Singer 3');
  assert.ok(seenUrls[0]!.includes('https://a.y.qq.com/discover/daily-mix'));
});

test('QQ fetchOfficialDaily falls back to Cookie dirid=202 daily-30 without Skills key, or returns authorization_required when unavailable', async () => {
  const withCookieDaily = new QQDailyClient({
    http: async (_url, req) => {
      const body = JSON.parse(req.body!);
      assert.equal(body.daily.module, 'music.srfDissInfo.aiDissInfo');
      assert.equal(body.daily.param.dirid, 202);
      return {
        code: 0,
        daily: {
          code: 0,
          data: { songlist: [fullQQSong('d1'), fullQQSong('d2')] },
        },
      };
    },
  });
  const ok = await withCookieDaily.fetchOfficialDaily(qqAccount, qqSession, signal());
  assert.equal(ok.kind, 'tx_official_daily');
  assert.equal(ok.reason, '');
  assert.deepEqual(
    ok.tracks.map(t => t.origin.id),
    ['d1', 'd2'],
  );

  const withoutCookieDaily = new QQDailyClient({
    http: async () => ({ code: 0, daily: { code: 80120, data: {} } }),
  });
  const needAuth = await withoutCookieDaily.fetchOfficialDaily(qqAccount, qqSession, signal());
  assert.equal(needAuth.kind, 'tx_official_daily');
  assert.equal(needAuth.reason, 'authorization_required');
  assert.deepEqual(needAuth.tracks, []);
});

test('QQ fetchRadar always queries GetRadarSong even when Skills daily key is present', async () => {
  let calledRadar = false;
  let calledDailyMix = false;
  const client = new QQDailyClient({
    http: async (url, req) => {
      if (url.includes('daily-mix')) {
        calledDailyMix = true;
        return { ret: 0, songlist: [{ songMid: 'dailyOnly' }] };
      }
      const body = JSON.parse(req.body!);
      if (body.radio) {
        calledRadar = true;
        assert.equal(body.radio.method, 'GetRadarSong');
        assert.equal(body.radio.param.ReqType, 0);
        return {
          code: 0,
          radio: { code: 0, data: { VecSongs: body.radio.param.Page === 1 ? [{ Track: { mid: 'r1' } }] : [] } },
        };
      }
      return { code: 0, detail_0: { code: 0, data: { track_info: fullQQSong('r1') } } };
    },
  });
  const res = await client.fetchRadar(
    qqAccount,
    { ...qqSession, qqDailyKey: qqKey, qqDailyKeyOwner: qqAccount.id },
    signal(),
  );
  assert.equal(calledRadar, true);
  assert.equal(calledDailyMix, false);
  assert.equal(res.kind, 'tx_radar');
  assert.deepEqual(
    res.tracks.map(t => t.origin.id),
    ['r1'],
  );
});

test('QQ fetchGuessLike uses MbTrackRadioSvr id=99 primary and falls back to Skills /discover/radio', async () => {
  const primary = new QQDailyClient({
    http: async (_url, req) => {
      const body = JSON.parse(req.body!);
      assert.equal(body.radio.module, 'music.radioProxy.MbTrackRadioSvr');
      assert.equal(body.radio.param.id, 99);
      assert.equal(body.radio.param.firstplay, 1);
      return { code: 0, radio: { code: 0, data: { tracks: [fullQQSong('g1'), fullQQSong('g2')] } } };
    },
  });
  const resPrimary = await primary.fetchGuessLike(qqAccount, qqSession, signal());
  assert.equal(resPrimary.kind, 'tx_guess_like');
  assert.deepEqual(
    resPrimary.tracks.map(t => t.origin.id),
    ['g1', 'g2'],
  );

  const fallback = new QQDailyClient({
    http: async (url, req) => {
      if (url.includes('/discover/radio')) {
        return { ret: 0, sub_ret: 0, songlist: [{ songMid: 'sr1', songName: 'Radio 1', singerName: 'Artist' }] };
      }
      const body = JSON.parse(req.body!);
      if (body.radio) return { code: 0, radio: { code: 500, data: {} } };
      return { code: 0, detail_0: { code: 0, data: { track_info: fullQQSong('sr1') } } };
    },
  });
  const resFallback = await fallback.fetchGuessLike(
    qqAccount,
    { ...qqSession, qqDailyKey: qqKey, qqDailyKeyOwner: qqAccount.id },
    signal(),
  );
  assert.equal(resFallback.kind, 'tx_guess_like');
  assert.deepEqual(
    resFallback.tracks.map(t => t.origin.id),
    ['sr1'],
  );
});

test('AccountDailyClient isolates QQ officialDaily / radar / guessLike caches and skips caching failed reasons', async () => {
  let dailyCalls = 0;
  let radarCalls = 0;
  let guessCalls = 0;
  const track = (id: string): Track => ({
    origin: { kind: 'online', platform: 'tx', id },
    title: id,
    artist: 'A',
    album: '',
    metadata: {},
    qualities: [],
  });
  const daily = new AccountDailyClient({
    accounts: { getSnapshot: () => [qqAccount] },
    qq: {
      validate: () => true,
      fetch: async () => ({ kind: 'tx_radar', reason: '', tracks: [track('legacy')] }),
      fetchOfficialDaily: async () => {
        dailyCalls++;
        if (dailyCalls === 1) return { kind: 'tx_official_daily', reason: 'authorization_required', tracks: [] };
        return { kind: 'tx_official_daily', reason: '', tracks: [track(`d${dailyCalls}`)] };
      },
      fetchRadar: async () => {
        radarCalls++;
        return { kind: 'tx_radar', reason: '', tracks: [track(`r${radarCalls}`)] };
      },
      fetchGuessLike: async () => {
        guessCalls++;
        return { kind: 'tx_guess_like', reason: '', tracks: [track(`g${guessCalls}`)] };
      },
    },
  });

  const d1 = await daily.fetchQQOfficialDaily(qqAccount, qqSession, signal());
  assert.equal(d1.reason, 'authorization_required');
  const d2 = await daily.fetchQQOfficialDaily(qqAccount, qqSession, signal());
  assert.equal(d2.tracks[0]!.origin.id, 'd2', 'error reason must not be cached');
  const d3 = await daily.fetchQQOfficialDaily(qqAccount, qqSession, signal());
  assert.equal(d3.tracks[0]!.origin.id, 'd2', 'success should be cached');
  const d4 = await daily.fetchQQOfficialDaily(qqAccount, qqSession, signal(), true);
  assert.equal(d4.tracks[0]!.origin.id, 'd3', 'force=true must bypass cache');

  const r1 = await daily.fetchQQRadar(qqAccount, qqSession, signal());
  const g1 = await daily.fetchQQGuessLike(qqAccount, qqSession, signal());
  assert.equal(r1.tracks[0]!.origin.id, 'r1');
  assert.equal(g1.tracks[0]!.origin.id, 'g1');

  daily.clear(qqAccount.id);
  const r2 = await daily.fetchQQRadar(qqAccount, qqSession, signal());
  assert.equal(r2.tracks[0]!.origin.id, 'r2');
});

test('parseQQHomeFeed extracts playlist cards and filters out video cards (jumptype 10012)', () => {
  const items = parseQQHomeFeed({
    code: 0,
    feed: {
      code: 0,
      data: {
        v_shelf: [
          {
            v_niche: [
              {
                v_card: [
                  { id: '90012345', title: '深夜氛围歌单', jumptype: 10014, cover: 'http://y.qq.com/p1.jpg', cnt: 12000 },
                  { id: '90099999', title: 'MV 视频卡', jumptype: 10012, cover: 'http://y.qq.com/v1.jpg' },
                  { id: '90012345', title: '重复歌单', jumptype: 10014 },
                ],
              },
            ],
          },
        ],
      },
    },
  });
  assert.equal(items.length, 1);
  assert.equal(items[0]!.id, '90012345');
  assert.equal(items[0]!.title, '深夜氛围歌单');
  assert.equal(items[0]!.artwork, 'https://y.qq.com/p1.jpg');
});

test('Kugou Personal FM, Recent Plays and Recommended Playlists sign & parse official envelopes cleanly', async () => {
  const hash1 = 'a1'.repeat(16);
  const hash2 = 'b2'.repeat(16);
  const calls: Array<{ url: string; router?: string }> = [];
  const http: HTTPClient = async (url, req) => {
    calls.push({ url, router: req.headers?.['x-router'] });
    if (url.includes('/v2/personal_recommend')) {
      return {
        status: 1,
        data: {
          song_list: [
            { hash: hash1, songname: '漫游单曲', author_name: '歌手甲', album_name: '专辑A', time_length: 215000, album_audio_id: 11 },
          ],
        },
      };
    }
    if (url.includes('/playhistory/v1/get_songs')) {
      return {
        status: 1,
        data: {
          has_more: 0,
          songs: [
            { ot: 1700000100, mxid: 21, info: { hash: hash1, name: '旧歌 - 歌手1', timelen: 180000 } },
            { ot: 1700000900, mxid: 22, info: { hash: hash2, name: '新歌 - 歌手2', timelen: 200000 } },
          ],
        },
      };
    }
    if (url.includes('/v2/special_recommend')) {
      return {
        status: 1,
        data: {
          special_list: [
            {
              specialid: 477946,
              specialname: '酷狗精选歌单',
              imgurl: 'http://imge.kugou.com/soft/{size}/a.jpg',
              nickname: '编辑精选',
              songcount: 25,
            },
          ],
        },
      };
    }
    return { status: 0, data: {} };
  };

  const client = new AccountDiscoveryClient({ http, sha1, md5, now: () => 1700000000000 });
  const fm = await client.kugouPersonalFm(kgAccount, kgSession, signal(), 1);
  assert.equal(fm.length, 1);
  assert.equal(fm[0]!.title, '漫游单曲');
  assert.equal(calls[0]!.router, 'persnfm.service.kugou.com');

  const recent = await client.kugouRecentSongs(kgAccount, kgSession, signal(), 20);
  assert.deepEqual(
    recent.map(t => t.metadata.hash),
    [hash2.toUpperCase(), hash1.toUpperCase()],
  );

  const recPl = await client.kugouRecommendedPlaylists(signal(), kgAccount, kgSession, 10);
  assert.equal(recPl.length, 1);
  assert.equal(recPl[0]!.id, '477946');
  assert.equal(recPl[0]!.artwork, 'https://imge.kugou.com/soft/400/a.jpg');

  // Direct parser sanity checks
  assert.equal(parseKugouPersonalFmRows({ status: 1, data: { song_list: [{ hash: hash1, songname: 'X', author_name: 'Y' }] } }).tracks.length, 1);
  assert.equal(parseKugouRecentSongs({ status: 1, data: { songs: [] } }).tracks.length, 0);
  assert.equal(parseKugouRecommendedPlaylists({ status: 1, data: { special_list: [] } }).length, 0);
});

test('QishuiProvider uses POST /luna/pc/discover & /luna/pc/discover/mix for charts and recommended playlists', async () => {
  const seen: Array<{ url: string; method?: string }> = [];
  const provider = new QishuiProvider(async (url, req) => {
    seen.push({ url, method: req.method });
    if (url.includes('/luna/pc/discover/mix')) {
      return {
        inner_block: [
          {
            resources: [
              {
                type: 'playlist',
                entity: {
                  playlist: {
                    id: '7142706865305042974',
                    title: '汽水治愈精选',
                    count_tracks: 15,
                    url_cover: { urls: ['https://p3-luna.douyinpic.com/img/'], uri: 'ies-music/cover.jpg' },
                  },
                },
              },
            ],
          },
        ],
      };
    }
    if (url.includes('/luna/pc/discover')) {
      return {
        blocks: [
          {
            type: 'discover_top_song_list',
            inner_block: [
              { type: 'discover_track_top_list', inner_block_id: '7036274230471712007', title: '热歌榜', resources: [] },
            ],
          },
        ],
      };
    }
    if (url.includes('/luna/pc/charts/7036274230471712007')) {
      return {
        chart: {
          track_ranks: [
            {
              track: {
                id: '6777691046773000193',
                name: '热歌第一',
                artists: [{ name: '歌手' }],
                album: { name: '专辑' },
                duration: 210000,
              },
            },
          ],
        },
      };
    }
    return {};
  });

  const rec = await provider.fetchRecommendedPlaylists(signal());
  assert.equal(rec.length, 1);
  assert.equal(rec[0]!.id, '7142706865305042974');
  assert.equal(seen[0]!.method, 'POST');

  const charts = await provider.fetchCharts(signal());
  assert.equal(charts.length, 1);
  assert.equal(charts[0]!.title, '热歌榜');
  assert.equal(seen[1]!.method, 'POST');

  const tracks = await provider.fetchChartTracks('7036274230471712007', signal());
  assert.equal(tracks.length, 1);
  assert.equal(tracks[0]!.title, '热歌第一');
});

test('QQ same-account relogin and computer pairing preserve qqDailyKey while different account never inherits it', async () => {
  const db = new Map<string, unknown>();
  const secretsMap = new Map<string, string>();
  const accounts = new MusicAccounts(
    {
      get: async <T>(k: string) => structuredClone(db.get(k)) as T | undefined,
      put: async (k: string, v: unknown) => { db.set(k, structuredClone(v)); },
    },
    {
      get: async k => secretsMap.get(k) ?? null,
      set: async (k, v) => { secretsMap.set(k, v); },
      remove: async k => { secretsMap.delete(k); },
    },
    sha256,
  );
  await accounts.restore();

  const accountId = await sha256(JSON.stringify(['tx', 'qq:2:123456']));
  const saved = await accounts.save(
    {
      platform: 'tx',
      label: 'QQ',
      username: 'qq:2:123456',
      displayName: 'Old Nick',
      avatar: 'https://y.qq.com/old-avatar.jpg',
      capabilities: ['daily'],
    },
    {
      version: 1,
      platform: 'tx',
      accountId,
      userId: '123456',
      cookies: { login_type: '1', uin: 'o000123456', qqmusic_key: 'Q_H_L_old' },
      qqDailyKey: qqKey,
      qqDailyKeyOwner: accountId,
    },
  );

  // Same-account web relogin must preserve qqDailyKey & daily capability
  const webLogin = new MusicWebLoginCoordinator({
    native: {
      open: async () => JSON.stringify({ login_type: '1', uin: 'o000123456', qqmusic_key: 'Q_H_L_new_cookie' }),
      cancel: async () => {},
    },
    flow: new MusicAuthFlow(),
    accounts,
    profile: { fetch: async () => { throw new Error('unused'); } } as never,
    qqProfile: { fetch: async () => ({ userId: '123456', nickname: 'New Nick', vip: false }) } as never,
    hash: sha256,
    uuid: () => 'attempt-1',
  });
  const relogged = await webLogin.login('tx');
  assert.equal(relogged.account.id, saved.id);
  assert.ok(relogged.account.capabilities.includes('daily'));
  assert.equal(relogged.account.avatar, 'https://y.qq.com/old-avatar.jpg');
  const reloggedSession = await accounts.session(relogged.account.id);
  assert.equal(reloggedSession?.qqDailyKey, qqKey);
  assert.equal(reloggedSession?.qqDailyKeyOwner, saved.id);

  // Different account login must NEVER inherit the previous account's qqDailyKey
  const webLoginOther = new MusicWebLoginCoordinator({
    native: {
      open: async () => JSON.stringify({ login_type: '1', uin: 'o000999999', qqmusic_key: 'Q_H_L_other' }),
      cancel: async () => {},
    },
    flow: new MusicAuthFlow(),
    accounts,
    profile: { fetch: async () => { throw new Error('unused'); } } as never,
    qqProfile: { fetch: async () => ({ userId: '999999', nickname: 'Other', vip: false }) } as never,
    hash: sha256,
    uuid: () => 'attempt-2',
  });
  const other = await webLoginOther.login('tx');
  assert.notEqual(other.account.id, saved.id);
  assert.equal(other.account.capabilities.includes('daily'), false);
  const otherSession = await accounts.session(other.account.id);
  assert.equal(otherSession?.qqDailyKey, undefined);

  // Same-account computer pairing must also preserve qqDailyKey
  const fixedNow = 1700000000000;
  const transferPayload = JSON.stringify({
    v: 1,
    provider: 'tx',
    expiresAt: fixedNow + 60_000,
    cookies: {
      login_type: '1',
      uin: 'o000123456',
      qqmusic_uin: '123456',
      qqmusic_key: 'Q_H_L_paired',
    },
  });
  const transfer = new QQAccountTransfer({
    native: {
      receiveQQTransfer: async () => transferPayload,
      scanQQTransfer: async () => 'code-123',
      cancelQQTransfer: async () => {},
    },
    accounts,
    profile: { fetch: async () => ({ userId: '123456', nickname: 'Paired Nick', vip: false }) } as never,
    hash: sha256,
    uuid: () => 'attempt-3',
    now: () => fixedNow,
  });
  await transfer.connect('code-123');
  assert.equal(transfer.getSnapshot().status, 'confirm');
  await transfer.confirm();
  assert.equal(transfer.getSnapshot().status, 'succeeded');
  const paired = accounts.getSnapshot().find(a => a.id === saved.id)!;
  assert.ok(paired.capabilities.includes('daily'));
  const pairedSession = await accounts.session(paired.id);
  assert.equal(pairedSession?.qqDailyKey, qqKey);
});

test('AccountFeatureCache.clearKeys removes stale daily entries while keeping liked playlist cache', async () => {
  const db = new Map<string, unknown>();
  const cache = new AccountFeatureCache({
    get: async <T>(k: string) => structuredClone(db.get(k)) as T | undefined,
    put: async (k: string, v: unknown) => { db.set(k, structuredClone(v)); },
  });
  await cache.restore();
  const sample: Track = { origin: { kind: 'online', platform: 'tx', id: 'm1' }, title: 'T', artist: 'A', album: '', metadata: {}, qualities: [] };
  await cache.setTracks('acct1:tx_daily', [sample]);
  await cache.setTracks('acct1:tx_liked', [sample]);
  await cache.clearKeys(['acct1:tx_daily', 'acct1:tx_radar']);
  assert.equal(cache.getTracks('acct1:tx_daily'), undefined);
  assert.equal(cache.getTracks('acct1:tx_liked')?.tracks.length, 1);
});

test('Discovery UI exposes aligned QQ 8-item bar, Kugou 7-item bar, Qishui 5-item bar, and reactive AccountFeatureSheet', () => {
  const discoverySrc = readFileSync(join(process.cwd(), 'src', 'ui', 'Discovery.tsx'), 'utf8');
  const qqExpectedOrder = [
    'discovery-tx-daily',
    'discovery-tx-guess-like',
    'discovery-tx-liked',
    'discovery-tx-playlists',
    'discovery-tx-radar',
    'discovery-tx-new-songs',
    'discovery-tx-rec-playlists',
    'discovery-tx-home-feed',
  ];
  let prevIdx = -1;
  for (const id of qqExpectedOrder) {
    const idx = discoverySrc.indexOf(`testID:'${id}'`);
    assert.ok(idx > prevIdx, `QQ shortcut ${id} missing or out of order`);
    prevIdx = idx;
  }

  for (const id of [
    'discovery-kg-daily',
    'discovery-kg-fm',
    'discovery-kg-liked',
    'discovery-kg-playlists',
    'discovery-kg-recent',
    'discovery-kg-rec-playlists',
    'discovery-kg-new-songs',
  ]) {
    assert.ok(discoverySrc.includes(`testID:'${id}'`), `Kugou shortcut ${id} missing`);
  }

  const qishuiSrc = readFileSync(join(process.cwd(), 'src', 'ui', 'QishuiDiscoverSection.tsx'), 'utf8');
  for (const id of ['recommend', 'radio', 'liked', 'playlists', 'recent']) {
    assert.ok(qishuiSrc.includes(`id: '${id}'`), `Qishui shortcut ${id} missing`);
  }

  const sheetSrc = readFileSync(join(process.cwd(), 'src', 'ui', 'AccountFeatureSheet.tsx'), 'utf8');
  assert.ok(sheetSrc.includes('activeAccount?.updatedAt'), 'AccountFeatureSheet must reload on account updatedAt changes');
  assert.ok(sheetSrc.includes('fetchQQOfficialDaily(acct!, session!, ctrl.signal, forceRefresh)'));
  assert.ok(sheetSrc.includes('fetchQQGuessLike(acct!, session!, ctrl.signal, forceRefresh)'));
  assert.ok(sheetSrc.includes('fetchQQRadar(acct!, session!, ctrl.signal, forceRefresh)'));
  assert.ok(sheetSrc.includes('kugouPersonalFm'));
  assert.ok(sheetSrc.includes('kugouRecentSongs'));
  assert.ok(sheetSrc.includes('kugouRecommendedPlaylists'));
});
