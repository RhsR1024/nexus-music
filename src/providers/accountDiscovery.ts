// Authenticated NetEase account feeds (recent songs/playlists, play record,
// cloud drive, subscribed artists) + QQ / Kugou new song feeds for Discovery.
import type { Track } from '../domain/track.ts';
import type { ArtistItem } from './artists.ts';
import type { BrowseItem } from './discovery.ts';
import { HTTPResponseError, queryURL, requestJSON, type HTTPClient } from './http.ts';
import type { MusicAccount, MusicAccounts, MusicSession } from './musicAccounts.ts';
import { neteaseSessionAuth, neteaseWeapiRequest } from './neteaseSession.ts';
import type { NeteaseAccountProfileClient } from './neteaseAccountProfile.ts';
import { onlineTrack } from './online.ts';
import { enrichKugouTrackArtworks, resolveKugouTracks } from './kugouTrackDetails.ts';
import { validKugouDailySession } from './kugouDaily.ts';
import { parseQQCookiePayload, qqMusicIdentity } from './qqAccountProfile.ts';
import { qqSignature } from './qqSignature.ts';
import { safePublicURL } from '../storage/cleanTrack.ts';

type Row = Record<string, unknown>;
const row = (v: unknown): Row => (v && typeof v === 'object' && !Array.isArray(v) ? (v as Row) : {});
const list = (v: unknown): unknown[] => (Array.isArray(v) ? v : []);
const text = (v: unknown) =>
  typeof v === 'string' ? v : typeof v === 'number' && Number.isSafeInteger(v) ? String(v) : '';
const num = (v: unknown) => {
  const n = Number(v);
  return Number.isFinite(n) && n >= 0 ? n : undefined;
};
const isHex32 = (v: unknown): v is string => typeof v === 'string' && /^[a-f0-9]{32}$/i.test(v);
const KUGOU_UPSTREAM_SALT = 'OIlwieks28dk2k092lksi2UIkp';
const KUGOU_ANDROID_SALT = 'LnT6xpN3khm36zse0QzvmgTZ3waWdRSA';
const KUGOU_ANDROID_UA = 'Android15-1070-11440-46-0-DiscoveryDRADProtocol-wifi';
const KUGOU_GATEWAY_HEADERS: Readonly<Record<string, string>> = {
  'User-Agent': KUGOU_ANDROID_UA,
  'kg-rc': '1',
  'kg-thash': '5d816a0',
  'kg-rec': '1',
  'kg-rf': 'B9EDA08A64250DEFFBCADDEE00F8F25F',
};

function stableSortedJSON(value: unknown): string {
  if (Array.isArray(value)) return `[${value.map(stableSortedJSON).join(',')}]`;
  if (value && typeof value === 'object') {
    const entries = Object.entries(value as Row)
      .filter(([, v]) => v !== undefined)
      .sort(([a], [b]) => (a < b ? -1 : a > b ? 1 : 0));
    return `{${entries.map(([k, v]) => `${JSON.stringify(k)}:${stableSortedJSON(v)}`).join(',')}}`;
  }
  return JSON.stringify(value);
}
function cleanArt(v: unknown): string | undefined {
  const raw = text(v).trim();
  if (!raw) return undefined;
  try {
    const u = new URL(raw.replace(/^\/\//, 'https://'));
    if (u.protocol === 'http:') u.protocol = 'https:';
    return safePublicURL(u.href) ? u.href : undefined;
  } catch {
    return undefined;
  }
}

export class AccountDiscoveryError extends Error {
  readonly kind: 'login_required' | 'unavailable' | 'cancelled' | 'account_changed';
  constructor(kind: 'login_required' | 'unavailable' | 'cancelled' | 'account_changed', message?: string) {
    super(
      message ??
        (kind === 'login_required'
          ? '登录状态已失效，请重新登录账号'
          : kind === 'cancelled'
            ? '读取已取消'
            : kind === 'account_changed'
              ? '平台账号已更改，请重试'
              : '暂时无法读取平台数据，请稍后重试'),
    );
    this.kind = kind;
  }
}

export interface PlayRecordRow {
  readonly track: Track;
  readonly playCount?: number;
  readonly score?: number;
}

export interface AccountDiscoveryDeps {
  readonly http?: HTTPClient;
  readonly sha1: (value: string) => Promise<string>;
  readonly md5?: (value: string) => Promise<string>;
  readonly now?: () => number;
  readonly accounts?: Pick<MusicAccounts, 'getSnapshot' | 'session'>;
  readonly neteaseProfile?: Pick<NeteaseAccountProfileClient, 'fetch'>;
}

export function parseNeteaseRecentSongs(raw: unknown): readonly Track[] {
  const r = row(raw);
  if (r.code !== 200) {
    throw new AccountDiscoveryError([301, 401, 403].includes(Number(r.code)) ? 'login_required' : 'unavailable');
  }
  const rows = Array.isArray(r.data) ? r.data : list(row(r.data).list ?? row(r.allData).list);
  const seen = new Set<string>();
  const tracks: Track[] = [];
  for (const entry of rows) {
    const song = row(entry).data ?? entry;
    try {
      const track = onlineTrack('wy', song);
      if (track.origin.kind !== 'online' || seen.has(track.origin.id)) continue;
      seen.add(track.origin.id);
      tracks.push(track);
    } catch {}
    if (tracks.length >= 200) break;
  }
  return tracks;
}

export function parseNeteaseRecentPlaylists(raw: unknown): readonly BrowseItem[] {
  const r = row(raw);
  if (r.code !== 200) {
    throw new AccountDiscoveryError([301, 401, 403].includes(Number(r.code)) ? 'login_required' : 'unavailable');
  }
  const rows = Array.isArray(r.data) ? r.data : list(row(r.data).list ?? row(r.allData).list);
  const seen = new Set<string>();
  const items: BrowseItem[] = [];
  for (const entry of rows) {
    const outer = row(entry);
    const pl = row(outer.data ?? entry);
    const id = text(pl.id ?? outer.resourceId).trim();
    const title = text(pl.name).trim();
    if (!id || !title || seen.has(id)) continue;
    seen.add(id);
    const artwork = cleanArt(pl.coverImgUrl ?? pl.picUrl ?? pl.cover);
    const author = text(row(pl.creator).nickname).trim();
    const count = num(pl.trackCount);
    items.push({
      id,
      title,
      ...(artwork ? { artwork } : {}),
      ...(author ? { author } : {}),
      ...(count !== undefined ? { count } : {}),
    });
  }
  return items;
}

export function parseNeteasePlayRecord(raw: unknown, type: 0 | 1): readonly PlayRecordRow[] {
  const r = row(raw);
  if (r.code !== 200) {
    throw new AccountDiscoveryError([301, 401, 403].includes(Number(r.code)) ? 'login_required' : 'unavailable');
  }
  const rows = list(type === 1 ? r.weekData ?? r.allData : r.allData ?? r.weekData);
  const out: PlayRecordRow[] = [];
  const seen = new Set<string>();
  for (const entry of rows) {
    const item = row(entry);
    const song = item.song ?? item;
    try {
      const track = onlineTrack('wy', song);
      if (track.origin.kind !== 'online' || seen.has(track.origin.id)) continue;
      seen.add(track.origin.id);
      out.push({
        track,
        ...(num(item.playCount) !== undefined ? { playCount: num(item.playCount) } : {}),
        ...(num(item.score) !== undefined ? { score: num(item.score) } : {}),
      });
    } catch {}
    if (out.length >= 100) break;
  }
  return out;
}

export function parseNeteaseCloudDrive(raw: unknown): { items: readonly Track[]; hasMore: boolean; count: number } {
  const r = row(raw);
  if (r.code !== 200) {
    throw new AccountDiscoveryError([301, 401, 403].includes(Number(r.code)) ? 'login_required' : 'unavailable');
  }
  const tracks: Track[] = [];
  const seen = new Set<string>();
  for (const entry of list(r.data)) {
    const item = row(entry);
    const simple = row(item.simpleSong);
    const songId = text(simple.id ?? item.songId).trim();
    const title = text(simple.name ?? item.songName ?? item.fileName).trim();
    if (!songId || !title || seen.has(songId)) continue;
    seen.add(songId);
    const fallbackTrack: Track = {
      origin: { kind: 'online' as const, platform: 'wy' as const, id: songId },
      title,
      artist: text(item.artist) || '云盘歌手',
      album: text(item.album) || '我的云盘',
      metadata: { cloudDrive: true },
      qualities: [],
    };
    try {
      const ar = Array.isArray(simple.ar)
        ? simple.ar.filter(a => text(row(a).name).trim().length > 0)
        : [];
      const al = row(simple.al);
      const track = Object.keys(simple).length
        ? onlineTrack('wy', {
            ...simple,
            id: songId,
            name: title,
            ar: ar.length ? ar : [{ name: text(item.artist) || '云盘歌手' }],
            al: text(al.name).trim() || text(al.picUrl).trim() ? al : { name: text(item.album) || '我的云盘' },
          })
        : fallbackTrack;
      tracks.push(track);
    } catch {
      tracks.push(fallbackTrack);
    }
  }
  return {
    items: tracks,
    hasMore: r.hasMore === true,
    count: num(r.count) ?? tracks.length,
  };
}

export function parseNeteaseSubscribedArtists(raw: unknown): { items: readonly ArtistItem[]; hasMore: boolean } {
  const r = row(raw);
  if (r.code !== 200) {
    throw new AccountDiscoveryError([301, 401, 403].includes(Number(r.code)) ? 'login_required' : 'unavailable');
  }
  const items: ArtistItem[] = [];
  const seen = new Set<string>();
  for (const entry of list(r.data)) {
    const v = row(entry);
    const id = text(v.id).trim();
    const title = text(v.name).trim();
    if (!id || !title || seen.has(id)) continue;
    seen.add(id);
    const artwork = cleanArt(v.picUrl ?? v.img1v1Url);
    const albumCount = num(v.albumSize);
    const songCount = num(v.musicSize);
    items.push({
      id,
      title,
      ...(artwork ? { artwork } : {}),
      ...(albumCount !== undefined ? { albumCount } : {}),
      ...(songCount !== undefined ? { songCount } : {}),
    });
  }
  return { items, hasMore: r.hasMore === true };
}

export function parseQQHomeFeed(raw: unknown): readonly BrowseItem[] {
  const root = row(raw);
  const feed = row(root.feed ?? root.req ?? root);
  if (root.code !== undefined && Number(root.code) !== 0) {
    throw new AccountDiscoveryError('unavailable', 'QQ 音乐个性首页暂时不可用');
  }
  if (feed.code !== undefined && Number(feed.code) !== 0) {
    throw new AccountDiscoveryError(
      [301, 401, 403, 1000, 104400, 104401].includes(Number(feed.code)) ? 'login_required' : 'unavailable',
      'QQ 音乐个性首页暂时不可用',
    );
  }
  const shelves = list(row(feed.data).v_shelf);
  const items: BrowseItem[] = [];
  const seen = new Set<string>();
  for (const shelfEntry of shelves) {
    const shelf = row(shelfEntry);
    const niches = list(shelf.v_niche);
    for (const nicheEntry of niches) {
      const cards = list(row(nicheEntry).v_card);
      for (const cardEntry of cards) {
        const card = row(cardEntry);
        const jumpType = Number(card.jumptype ?? card.jump_type ?? 0);
        // Only treat playlist cards (jumptype 10014) or cards carrying an explicit numeric diss/playlist ID without video duration markers.
        const misc = row(card.miscellany);
        const isVideo = jumpType === 10012 || (jumpType !== 10014 && text(misc.video_icon_type) !== '' && text(misc.duration) !== '');
        if (isVideo || (jumpType !== 0 && jumpType !== 10014)) continue;
        const id = text(card.id ?? card.tid ?? card.dissid).trim();
        const title = text(card.title ?? card.main_title).trim();
        if (!/^[1-9]\d{4,19}$/.test(id) || !title || seen.has(id)) continue;
        seen.add(id);
        const artwork = cleanArt(card.cover ?? card.pic ?? card.cover_url);
        const playCount = num(card.cnt);
        const subTitle = text(card.sub_title ?? misc.rcmd_reason ?? misc.cnt_content).trim();
        items.push({
          id,
          title,
          ...(artwork ? { artwork } : {}),
          ...(subTitle ? { author: subTitle } : {}),
          ...(playCount !== undefined ? { playCount } : {}),
        });
        if (items.length >= 24) return items;
      }
    }
  }
  return items;
}

export function parseQQNewSongs(raw: unknown): readonly Track[] {
  const root = row(raw);
  const req = row(root.req);
  if (root.code !== 0 || req.code !== 0) {
    throw new AccountDiscoveryError('unavailable', 'QQ 音乐新歌推荐暂时不可用');
  }
  const songList = list(row(req.data).songlist);
  const tracks: Track[] = [];
  const seen = new Set<string>();
  for (const entry of songList) {
    try {
      const track = onlineTrack('tx', entry);
      if (track.origin.kind !== 'online' || seen.has(track.origin.id)) continue;
      seen.add(track.origin.id);
      tracks.push(track);
    } catch {}
    if (tracks.length >= 60) break;
  }
  return tracks;
}

export function parseKugouNewSongs(raw: unknown): readonly Track[] {
  const r = row(raw);
  const rows = list(r.data);
  const tracks: Track[] = [];
  const seen = new Set<string>();
  for (const entry of rows) {
    const v = row(entry);
    const hash = text(v.hash).trim();
    if (!hash || seen.has(hash)) continue;
    const filename = text(v.filename).trim();
    const split = filename.indexOf(' - ');
    const songName = split >= 0 ? filename.slice(split + 3).trim() : filename;
    const singerName = split >= 0 ? filename.slice(0, split).trim() : '';
    try {
      const track = onlineTrack('kg', {
        ...v,
        FileHash: hash,
        SongName: songName || filename,
        SingerName: singerName || '酷狗音乐',
        AlbumID: v.album_id,
        AlbumName: v.remark || '',
        Duration: v.duration,
        FileSize: v.filesize,
        HQFileHash: v['320hash'],
        HQFileSize: v['320filesize'],
        SQFileHash: v.sqhash,
        SQFileSize: v.sqfilesize,
      });
      seen.add(hash);
      tracks.push(track);
    } catch {}
    if (tracks.length >= 60) break;
  }
  return tracks;
}

function decodeKugouInlineTrack(rawEntry: unknown): { track?: Track; hash?: string; songId?: string } {
  const item = row(rawEntry);
  const hashVal = item.hash ?? item.filehash ?? item.file_hash ?? item.hash_128 ?? item.hash_320 ?? item.hash_flac;
  if (!isHex32(hashVal)) return {};
  const upperHash = hashVal.toUpperCase();
  const rawName = text(item.songname ?? item.name ?? item.filename ?? item.audio_name).trim();
  let title = rawName;
  let artist = text(item.author_name ?? item.singername ?? item.singer_name).trim();
  if (!artist && rawName.includes(' - ')) {
    const idx = rawName.indexOf(' - ');
    artist = rawName.slice(0, idx).trim();
    title = rawName.slice(idx + 3).trim();
  }
  const songId = text(item.album_audio_id ?? item.mixsongid ?? item.audio_id).trim() || undefined;
  if (!title) return { hash: upperHash, ...(songId ? { songId } : {}) };
  const albumInfo = row(item.album_info ?? item.albuminfo);
  const trans = row(item.trans_param);
  const rawCover = [item.sizable_cover, item.cover, albumInfo.sizable_cover, trans.union_cover, item.pic, item.img]
    .map(v => text(v).trim())
    .find(Boolean);
  const rawDur = Number(item.time_length ?? item.timelen ?? item.timelength ?? item.duration ?? 0);
  const durationSec = Number.isFinite(rawDur) && rawDur > 0 ? (rawDur > 10_000 ? rawDur / 1000 : rawDur) : 0;
  try {
    const track = onlineTrack('kg', {
      FileHash: upperHash,
      Audioid: item.audio_id ?? item.mixsongid ?? item.album_audio_id ?? 0,
      OriSongName: title,
      SingerName: artist || '酷狗音乐',
      AlbumName: text(item.album_name ?? albumInfo.album_name ?? albumInfo.name),
      AlbumID: text(item.album_id ?? albumInfo.album_id),
      sizable_cover: rawCover || undefined,
      Duration: durationSec,
      FileSize: item.filesize ?? item.size ?? item.filesize_128,
      HQFileHash: isHex32(item.hash_320) ? item.hash_320 : undefined,
      SQFileHash: isHex32(item.hash_flac) ? item.hash_flac : undefined,
      ResFileHash: isHex32(item.hash_high) ? item.hash_high : undefined,
    });
    return { track, hash: upperHash, ...(songId ? { songId } : {}) };
  } catch {
    return { hash: upperHash, ...(songId ? { songId } : {}) };
  }
}

export function parseKugouPersonalFmRows(raw: unknown): {
  readonly tracks: readonly Track[];
  readonly unresolvedHashes: readonly string[];
  readonly lastHash?: string;
  readonly lastSongId?: string;
} {
  const root = row(raw);
  if (root.status !== undefined && ![1, '1'].includes(root.status as string | number)) {
    throw new AccountDiscoveryError([401, 403, 20018].includes(Number(root.error_code)) ? 'login_required' : 'unavailable');
  }
  const data = row(root.data);
  const candidates = [data.song_list, data.songs, data.song, data.list, data.recommend_list, root.data].find(Array.isArray);
  const rows = list(candidates);
  const tracks: Track[] = [];
  const unresolvedHashes: string[] = [];
  const seen = new Set<string>();
  let lastHash: string | undefined;
  let lastSongId: string | undefined;
  for (const entry of rows) {
    const decoded = decodeKugouInlineTrack(entry);
    if (!decoded.hash || seen.has(decoded.hash)) continue;
    seen.add(decoded.hash);
    lastHash = decoded.hash;
    if (decoded.songId) lastSongId = decoded.songId;
    if (decoded.track) tracks.push(decoded.track);
    else unresolvedHashes.push(decoded.hash);
  }
  return { tracks, unresolvedHashes, ...(lastHash ? { lastHash } : {}), ...(lastSongId ? { lastSongId } : {}) };
}

export function parseKugouRecentSongs(raw: unknown): {
  readonly tracks: readonly Track[];
  readonly unresolvedHashes: readonly string[];
  readonly hasMore: boolean;
  readonly cursor?: string;
} {
  const root = row(raw);
  if (root.status !== undefined && ![1, '1'].includes(root.status as string | number)) {
    throw new AccountDiscoveryError([401, 403, 20018].includes(Number(root.error_code)) ? 'login_required' : 'unavailable');
  }
  const data = row(root.data);
  if (!Array.isArray(data.songs)) {
    throw new AccountDiscoveryError('unavailable', '酷狗最近播放格式无法识别');
  }
  const entries: Array<{ track?: Track; hash: string; playedAt: number }> = [];
  const seen = new Set<string>();
  for (const item of data.songs) {
    const entry = row(item);
    const info = row(entry.info);
    if (!Object.keys(info).length) continue;
    const merged = info.mixsongid === undefined && entry.mxid !== undefined ? { ...info, mixsongid: entry.mxid } : info;
    const decoded = decodeKugouInlineTrack(merged);
    if (!decoded.hash || seen.has(decoded.hash)) continue;
    seen.add(decoded.hash);
    const rawTime = Number(entry.ot ?? 0);
    const playedAt = Number.isFinite(rawTime) && rawTime > 0 ? (rawTime > 10_000_000_000 ? rawTime : rawTime * 1000) : 0;
    entries.push({ ...(decoded.track ? { track: decoded.track } : {}), hash: decoded.hash, playedAt });
  }
  entries.sort((a, b) => b.playedAt - a.playedAt);
  const tracks = entries.flatMap(e => (e.track ? [e.track] : []));
  const unresolvedHashes = entries.flatMap(e => (e.track ? [] : [e.hash]));
  const cursor = text(data.bp).trim() || undefined;
  return {
    tracks,
    unresolvedHashes,
    hasMore: Number(data.has_more) === 1 && !!cursor,
    ...(cursor ? { cursor } : {}),
  };
}

export function parseKugouRecommendedPlaylists(raw: unknown, limit = 30): readonly BrowseItem[] {
  const root = row(raw);
  if (root.status !== undefined && ![1, '1'].includes(root.status as string | number)) {
    throw new AccountDiscoveryError('unavailable', '酷狗推荐歌单暂时不可用');
  }
  const data = row(root.data);
  const rows = list(data.special_list ?? data.special_recommend ?? data.playlists ?? data.list ?? data.info);
  const items: BrowseItem[] = [];
  const seen = new Set<string>();
  for (const entry of rows) {
    const item = row(entry);
    const id = text(item.specialid ?? item.id).trim();
    const title = text(item.specialname ?? item.name ?? item.title).trim();
    if (!/^[1-9]\d{0,19}$/.test(id) || !title || seen.has(id)) continue;
    seen.add(id);
    const rawCover = text(item.imgurl ?? item.flexible_cover ?? item.pic ?? item.cover)
      .trim()
      .replace(/\{size\}/g, '400');
    const artwork = cleanArt(rawCover);
    const author = text(item.nickname ?? item.username ?? item.author).trim();
    const description = text(item.intro ?? item.description).trim();
    const count = num(item.songcount ?? item.song_count);
    items.push({
      id,
      title,
      ...(artwork ? { artwork } : {}),
      ...(author ? { author } : {}),
      ...(description ? { description } : {}),
      ...(count !== undefined ? { count } : {}),
    });
    if (items.length >= limit) break;
  }
  return items;
}

export class AccountDiscoveryClient {
  private readonly http: HTTPClient;
  private readonly sha1: (value: string) => Promise<string>;
  private readonly md5?: (value: string) => Promise<string>;
  private readonly now: () => number;
  private readonly accounts?: Pick<MusicAccounts, 'getSnapshot' | 'session'>;
  private readonly neteaseProfile?: Pick<NeteaseAccountProfileClient, 'fetch'>;

  constructor(deps: AccountDiscoveryDeps) {
    this.http = deps.http ?? requestJSON;
    this.sha1 = deps.sha1;
    this.md5 = deps.md5;
    this.now = deps.now ?? Date.now;
    this.accounts = deps.accounts;
    this.neteaseProfile = deps.neteaseProfile;
  }

  private async neteasePost(
    endpoint: string,
    payload: Record<string, unknown>,
    account: MusicAccount,
    session: Readonly<Record<string, unknown>>,
    signal: AbortSignal,
  ): Promise<unknown> {
    if (signal.aborted) throw new AccountDiscoveryError('cancelled');
    const auth = neteaseSessionAuth(session);
    if (!auth) throw new AccountDiscoveryError('login_required');
    try {
      // Explicitly omit ambient NSURLSession/WebView cookie jar so our saved MUSIC_U header is never overwritten.
      const primary = await this.http(endpoint, { ...neteaseWeapiRequest(payload, auth), credentials: 'omit' }, signal);
      const primaryCode = Number(row(primary).code);
      if (primaryCode === 301 && !/(?:^|;\s*)os=/i.test(auth.cookie)) {
        const pcAuth = {
          cookie: `${auth.cookie}; os=pc; appver=3.1.17.204416; channel=netease`,
          csrf: auth.csrf,
        };
        try {
          const retry = await this.http(endpoint, { ...neteaseWeapiRequest(payload, pcAuth), credentials: 'omit' }, signal);
          if (Number(row(retry).code) === 200) return retry;
        } catch {}
      }
      return primary;
    } catch (error) {
      if (signal.aborted) throw new AccountDiscoveryError('cancelled');
      if (error instanceof AccountDiscoveryError) throw error;
      if (error instanceof HTTPResponseError && [401, 403].includes(error.status)) {
        throw new AccountDiscoveryError('login_required');
      }
      throw new AccountDiscoveryError('unavailable');
    }
  }

  async recentSongs(account: MusicAccount, session: Readonly<Record<string, unknown>>, signal: AbortSignal, limit = 100): Promise<readonly Track[]> {
    const raw = await this.neteasePost('https://music.163.com/weapi/play-record/song/list', { limit }, account, session, signal);
    return parseNeteaseRecentSongs(raw);
  }

  async recentPlaylists(account: MusicAccount, session: Readonly<Record<string, unknown>>, signal: AbortSignal, limit = 60): Promise<readonly BrowseItem[]> {
    const raw = await this.neteasePost('https://music.163.com/weapi/play-record/playlist/list', { limit }, account, session, signal);
    return parseNeteaseRecentPlaylists(raw);
  }

  async playRecord(account: MusicAccount, session: Readonly<Record<string, unknown>>, type: 0 | 1, signal: AbortSignal): Promise<readonly PlayRecordRow[]> {
    const sessionUid = text(session.userId).trim();
    const accountUid = account.username.trim().replace(/^netease:/i, '');
    let uid = /^\d+$/.test(sessionUid) ? sessionUid : /^\d+$/.test(accountUid) ? accountUid : '';
    if (!uid && this.neteaseProfile) {
      const profile = await this.neteaseProfile.fetch(session, signal);
      uid = profile.userId;
    }
    if (!uid) throw new AccountDiscoveryError('login_required', '无法识别网易云用户 ID，请重新登录');
    const raw = await this.neteasePost('https://music.163.com/weapi/v1/play/record', { uid, type }, account, session, signal);
    return parseNeteasePlayRecord(raw, type);
  }

  async cloudDrive(account: MusicAccount, session: Readonly<Record<string, unknown>>, signal: AbortSignal, limit = 100, offset = 0) {
    const raw = await this.neteasePost('https://music.163.com/weapi/v1/cloud/get', { limit, offset }, account, session, signal);
    return parseNeteaseCloudDrive(raw);
  }

  async subscribedArtists(account: MusicAccount, session: Readonly<Record<string, unknown>>, signal: AbortSignal, limit = 100, offset = 0) {
    const raw = await this.neteasePost('https://music.163.com/weapi/artist/sublist', { limit, offset, total: true }, account, session, signal);
    return parseNeteaseSubscribedArtists(raw);
  }

  async qqHomeFeed(
    signal: AbortSignal,
    account?: MusicAccount,
    session?: MusicSession,
  ): Promise<readonly BrowseItem[]> {
    let headers: Record<string, string> = {
      'Content-Type': 'application/json;charset=UTF-8',
      Referer: 'https://y.qq.com/',
      Origin: 'https://y.qq.com',
    };
    let comm: Record<string, unknown> = { ct: 24, cv: 0, format: 'json', uin: 0 };
    if (account && session && account.platform === 'tx' && session.platform === 'tx' && session.accountId === account.id) {
      try {
        const cookies = parseQQCookiePayload(JSON.stringify(row(session.cookies)), 'music');
        const identity = qqMusicIdentity(cookies);
        if (session.userId === identity.uin && account.username === `qq:${identity.tmeLoginType}:${identity.uin}`) {
          headers = {
            ...headers,
            Cookie: Object.entries(cookies).map(([k, v]) => `${k}=${v}`).join('; '),
          };
          comm = {
            uin: identity.uin,
            authst: identity.authst,
            ct: 24,
            cv: 0,
            format: 'json',
            tmeAppID: 'qqmusic',
            tmeLoginType: identity.tmeLoginType,
          };
        }
      } catch {
        // Invalid session cookies fall back to public home feed.
      }
    }
    const raw = await this.http(
      'https://u.y.qq.com/cgi-bin/musicu.fcg',
      {
        method: 'POST',
        credentials: 'omit',
        headers,
        body: JSON.stringify({
          comm,
          feed: {
            module: 'music.recommend.RecommendFeed',
            method: 'get_recommend_feed',
            param: { direction: 0, page: 1, v_cache: [], v_uniq: [], s_num: 0 },
          },
        }),
      },
      signal,
    );
    return parseQQHomeFeed(raw);
  }

  async qqNewSongs(signal: AbortSignal, type = 5): Promise<readonly Track[]> {
    const body = JSON.stringify({
      comm: { ct: 24, cv: 0, format: 'json', uin: 0 },
      req: { module: 'newsong.NewSongServer', method: 'get_new_song_info', param: { type } },
    });
    const raw = await this.http(
      queryURL('https://u.y.qq.com/cgi-bin/musics.fcg', { sign: await qqSignature(body, this.sha1) }),
      { method: 'POST', credentials: 'omit', headers: { 'Content-Type': 'application/json', Referer: 'https://y.qq.com/' }, body },
      signal,
    );
    return parseQQNewSongs(raw);
  }

  async kugouNewSongs(signal: AbortSignal): Promise<readonly Track[]> {
    let tracks: readonly Track[] = [];
    try {
      const raw = await this.http(
        'https://m.kugou.com/?json=true',
        { method: 'GET', credentials: 'omit', headers: { Referer: 'https://m.kugou.com/' } },
        signal,
      );
      tracks = parseKugouNewSongs(raw);
    } catch {}
    if (!tracks.length) {
      // Fallback to Kugou mobile API new-song rank when m.kugou.com returns an anti-bot redirect stub.
      const fbRaw = row(
        await this.http(
          queryURL('https://mobilecdnbj.kugou.com/api/v3/rank/song', {
            version: 9108,
            ranktype: 1,
            plat: 0,
            pagesize: 50,
            area_code: 1,
            page: 1,
            rankid: 31308,
            with_res_tag: 0,
          }),
          { method: 'GET', credentials: 'omit' },
          signal,
        ),
      );
      tracks = parseKugouNewSongs({ data: row(fbRaw.data).info });
    }
    return enrichKugouTrackArtworks(this.http, tracks, signal);
  }

  private async signKugouGateway(
    salt: string,
    query: Readonly<Record<string, string | number>>,
    bodyText: string,
  ): Promise<string> {
    if (!this.md5) throw new AccountDiscoveryError('unavailable', '缺少酷狗签名能力');
    const sorted = Object.keys(query)
      .sort()
      .map(key => `${key}=${query[key]}`)
      .join('');
    const digest = await this.md5(`${salt}${sorted}${bodyText}${salt}`);
    if (!isHex32(digest)) throw new AccountDiscoveryError('unavailable');
    return digest;
  }

  async kugouPersonalFm(
    account: MusicAccount,
    session: MusicSession,
    signal: AbortSignal,
    limit = 15,
  ): Promise<readonly Track[]> {
    if (signal.aborted) throw new AccountDiscoveryError('cancelled');
    if (!validKugouDailySession(account, session) || (session.accountId !== undefined && session.accountId !== account.id)) {
      throw new AccountDiscoveryError('login_required');
    }
    if (!this.md5) throw new AccountDiscoveryError('unavailable');
    const target = Math.max(1, Math.min(30, limit));
    const collected: Track[] = [];
    const pendingHashes: string[] = [];
    const seen = new Set<string>();
    let lastHash: string | undefined;
    let lastSongId: string | undefined;
    const batches = Math.min(6, Math.ceil(target / 3) + 1);
    for (let i = 0; i < batches; i++) {
      if (signal.aborted) throw new AccountDiscoveryError('cancelled');
      const nowMs = this.now();
      const nowSec = Math.floor(nowMs / 1000);
      const mid = String(session.mid);
      const uidNum = Number(session.userId) || 0;
      const paramsKey = await this.md5(`1005${KUGOU_UPSTREAM_SALT}20489${nowMs}`);
      const payload: Record<string, unknown> = {
        appid: '1005',
        clienttime: nowMs,
        mid,
        action: 'play',
        recommend_source_locked: 0,
        song_pool_id: 0,
        callerid: 0,
        m_type: 1,
        platform: 'ios',
        area_code: 1,
        remain_songcnt: 0,
        clientver: '20489',
        is_overplay: lastHash ? 1 : 0,
        mode: 'normal',
        key: paramsKey,
        userid: uidNum,
        kguid: uidNum,
        token: String(session.token),
        ...(lastHash ? { hash: lastHash } : {}),
        ...(lastSongId ? { songid: lastSongId } : {}),
      };
      const bodyText = JSON.stringify(payload);
      const query: Record<string, string | number> = {
        dfid: '-',
        mid,
        uuid: '-',
        appid: '1005',
        clientver: '20489',
        clienttime: nowSec,
        userid: String(session.userId),
        token: String(session.token),
      };
      const signature = await this.signKugouGateway(KUGOU_UPSTREAM_SALT, query, bodyText);
      const raw = await this.http(
        queryURL('https://gateway.kugou.com/v2/personal_recommend', { ...query, signature }),
        {
          method: 'POST',
          credentials: 'omit',
          headers: {
            ...KUGOU_GATEWAY_HEADERS,
            'Content-Type': 'application/json',
            'x-router': 'persnfm.service.kugou.com',
            dfid: '-',
            mid,
            Cookie: `userid=${session.userId}; token=${session.token}; KUGOU_API_MID=${mid}; dfid=-`,
          },
          body: bodyText,
        },
        signal,
      );
      const parsed = parseKugouPersonalFmRows(raw);
      let added = 0;
      for (const track of parsed.tracks) {
        const key = String(track.metadata.hash ?? track.origin.id).toUpperCase();
        if (seen.has(key)) continue;
        seen.add(key);
        collected.push(track);
        added++;
      }
      for (const h of parsed.unresolvedHashes) {
        const key = h.toUpperCase();
        if (seen.has(key)) continue;
        seen.add(key);
        pendingHashes.push(key);
        added++;
      }
      lastHash = parsed.lastHash ?? lastHash;
      lastSongId = parsed.lastSongId ?? lastSongId;
      if (collected.length + pendingHashes.length >= target || added === 0 || (!parsed.lastHash && !parsed.lastSongId)) {
        break;
      }
    }
    if (pendingHashes.length) {
      try {
        const resolved = await resolveKugouTracks(
          { http: this.http, now: this.now },
          pendingHashes.slice(0, Math.max(0, target - collected.length)),
          signal,
        );
        for (const t of resolved) {
          const key = String(t.metadata.hash ?? t.origin.id).toUpperCase();
          if (!collected.some(existing => String(existing.metadata.hash ?? existing.origin.id).toUpperCase() === key)) {
            collected.push(t);
          }
        }
      } catch {
        if (signal.aborted) throw new AccountDiscoveryError('cancelled');
      }
    }
    return enrichKugouTrackArtworks(this.http, collected.slice(0, target), signal);
  }

  async kugouRecentSongs(
    account: MusicAccount,
    session: MusicSession,
    signal: AbortSignal,
    limit = 100,
  ): Promise<readonly Track[]> {
    if (signal.aborted) throw new AccountDiscoveryError('cancelled');
    if (!validKugouDailySession(account, session) || (session.accountId !== undefined && session.accountId !== account.id)) {
      throw new AccountDiscoveryError('login_required');
    }
    if (!this.md5) throw new AccountDiscoveryError('unavailable');
    const target = Math.max(1, Math.min(200, limit));
    const collected: Track[] = [];
    const pendingHashes: string[] = [];
    const seen = new Set<string>();
    const cursors = new Set<string>();
    let cursor: string | undefined;
    for (let page = 0; page < 6; page++) {
      if (signal.aborted) throw new AccountDiscoveryError('cancelled');
      const nowSec = Math.floor(this.now() / 1000);
      const mid = String(session.mid);
      const bodyObj: Record<string, unknown> = {
        userid: Number(session.userId),
        token: String(session.token),
        source_classify: 'app',
        to_subdivide_sr: 1,
        ...(cursor ? { bp: cursor } : {}),
      };
      const bodyText = stableSortedJSON(bodyObj);
      const query: Record<string, string | number> = {
        appid: '3116',
        clientver: '11440',
        uuid: '-',
        clienttime: nowSec,
        mid,
        dfid: '-',
        userid: String(session.userId),
        token: String(session.token),
      };
      const signature = await this.signKugouGateway(KUGOU_ANDROID_SALT, query, bodyText);
      const raw = await this.http(
        queryURL('https://gateway.kugou.com/playhistory/v1/get_songs', { ...query, signature }),
        {
          method: 'POST',
          credentials: 'omit',
          headers: {
            'User-Agent': KUGOU_ANDROID_UA,
            'Content-Type': 'application/json',
            mid,
            dfid: '-',
            clienttime: String(nowSec),
          },
          body: bodyText,
        },
        signal,
      );
      const parsed = parseKugouRecentSongs(raw);
      for (const t of parsed.tracks) {
        const key = String(t.metadata.hash ?? t.origin.id).toUpperCase();
        if (seen.has(key)) continue;
        seen.add(key);
        collected.push(t);
      }
      for (const h of parsed.unresolvedHashes) {
        const key = h.toUpperCase();
        if (seen.has(key)) continue;
        seen.add(key);
        pendingHashes.push(key);
      }
      if (collected.length + pendingHashes.length >= target || !parsed.hasMore || !parsed.cursor || cursors.has(parsed.cursor)) {
        break;
      }
      cursors.add(parsed.cursor);
      cursor = parsed.cursor;
    }
    if (pendingHashes.length) {
      try {
        const resolved = await resolveKugouTracks(
          { http: this.http, now: this.now },
          pendingHashes.slice(0, Math.max(0, target - collected.length)),
          signal,
        );
        for (const t of resolved) {
          const key = String(t.metadata.hash ?? t.origin.id).toUpperCase();
          if (!collected.some(existing => String(existing.metadata.hash ?? existing.origin.id).toUpperCase() === key)) {
            collected.push(t);
          }
        }
      } catch {
        if (signal.aborted) throw new AccountDiscoveryError('cancelled');
      }
    }
    return enrichKugouTrackArtworks(this.http, collected.slice(0, target), signal);
  }

  async kugouRecommendedPlaylists(
    signal: AbortSignal,
    account?: MusicAccount,
    session?: MusicSession,
    limit = 30,
  ): Promise<readonly BrowseItem[]> {
    if (signal.aborted) throw new AccountDiscoveryError('cancelled');
    if (!this.md5) throw new AccountDiscoveryError('unavailable');
    const nowSec = Math.floor(this.now() / 1000);
    const authed =
      account &&
      session &&
      validKugouDailySession(account, session) &&
      (session.accountId === undefined || session.accountId === account.id);
    const mid = authed ? String(session.mid) : await this.md5(`nexus-kg-rec-${nowSec}`);
    const useridNum = authed ? Number(session.userId) || 0 : 0;
    const paramsKey = await this.md5(`1005${KUGOU_UPSTREAM_SALT}20489${nowSec}`);
    const bodyObj = {
      appid: '1005',
      mid,
      clientver: '20489',
      platform: 'android',
      clienttime: nowSec,
      userid: useridNum,
      module_id: 1,
      page: 1,
      pagesize: Math.max(1, Math.min(30, limit)),
      key: paramsKey,
      special_recommend: {
        withtag: 1,
        withsong: 1,
        sort: 1,
        ugc: 1,
        is_selected: 0,
        withrecommend: 1,
        area_code: 1,
        categoryid: 0,
      },
      req_multi: 1,
      retrun_min: 5,
      return_special_falg: 1,
    };
    const bodyText = JSON.stringify(bodyObj);
    const query: Record<string, string | number> = {
      dfid: '-',
      mid,
      uuid: '-',
      appid: '1005',
      clientver: '20489',
      clienttime: nowSec,
      ...(authed ? { userid: String(session.userId), token: String(session.token) } : {}),
    };
    const signature = await this.signKugouGateway(KUGOU_UPSTREAM_SALT, query, bodyText);
    const raw = await this.http(
      queryURL('https://gateway.kugou.com/v2/special_recommend', { ...query, signature }),
      {
        method: 'POST',
        credentials: 'omit',
        headers: {
          ...KUGOU_GATEWAY_HEADERS,
          'Content-Type': 'application/json',
          'x-router': 'specialrec.service.kugou.com',
          dfid: '-',
          mid,
          ...(authed ? { Cookie: `userid=${session.userId}; token=${session.token}; KUGOU_API_MID=${mid}; dfid=-` } : {}),
        },
        body: bodyText,
      },
      signal,
    );
    return parseKugouRecommendedPlaylists(raw, limit);
  }
}
