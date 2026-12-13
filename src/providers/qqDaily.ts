// Official request contracts:
// - Q-music Android 5db858f (daily.ts, requests.ts, qqCredentials.ts, Apache-2.0)
// - Official QQ Music Skills API (tencentmusic/qqmusic-skills discover.md: /discover/daily-mix, /discover/radio)
// - QQ Music musicu.fcg MbTrackRadioSvr.get_radio_track (id=99 Guess You Like radio)
// Independent HTTPS reader. Radar is never labeled as official daily.
import {bounded,throwIfAborted} from './async.ts';
import {AccountDailyError,type DailyRecommendation} from './accountDaily.ts';
import {HTTPResponseError,type HTTPClient} from './http.ts';
import {parseQQCookiePayload,qqMusicIdentity} from './qqAccountProfile.ts';
import type {MusicAccount,MusicSession} from './musicAccounts.ts';
import type {Track} from '../domain/track.ts';
import {onlineTrack} from './online.ts';

type Row=Record<string,unknown>;
interface OfficialSongStub{readonly mid:string;readonly title?:string;readonly artist?:string}
const row=(value:unknown):Row=>value&&typeof value==='object'&&!Array.isArray(value)?value as Row:{};
const mid=(value:unknown):value is string=>typeof value==='string'&&/^[A-Za-z0-9]{1,128}$/.test(value);
const text=(value:unknown)=>typeof value==='string'?value.trim():'';
const loginCode=(value:unknown)=>[301,401,403,1000,104400,104401].includes(Number(value));
export const validQQDailyKey=(value:unknown):value is string=>typeof value==='string'&&/^qmk-[A-Za-z0-9_-]{12,1024}$/.test(value);

function credentials(account:MusicAccount,session:MusicSession){
  if(account.platform!=='tx'||session.version!==1||session.platform!=='tx'||session.accountId!==account.id)throw new AccountDailyError('login_required');
  const cookies=parseQQCookiePayload(JSON.stringify(row(session.cookies)),'music'),identity=qqMusicIdentity(cookies);
  if(account.username!==`qq:${identity.tmeLoginType}:${identity.uin}`||session.userId!==identity.uin)throw new AccountDailyError('login_required');
  return{cookies,...identity};
}
export function validQQDailySession(account:MusicAccount,session:MusicSession):boolean{try{credentials(account,session);return true;}catch{return false;}}
export type QQDailyResult=Pick<DailyRecommendation,'kind'|'reason'|'tracks'>;

function fallbackTrackFromStub(stub:OfficialSongStub):Track|null{
  if(!stub.title)return null;
  return{
    origin:{kind:'online',platform:'tx',id:stub.mid},
    title:stub.title,
    artist:stub.artist||'QQ 音乐',
    album:'',
    metadata:{songId:stub.mid,songmid:stub.mid,strMediaMid:stub.mid},
    qualities:[],
  };
}

function decodeTrackDetail(value:unknown,expectedId:string,lenient:boolean):Track{
  const info=row(value);
  if(info.mid!==expectedId)throw new AccountDailyError('unavailable');
  const fileObj=row(info.file);
  if(!lenient){
    if(!mid(fileObj.media_mid)||!info.album)throw new AccountDailyError('unavailable');
    return onlineTrack('tx',info);
  }
  const safeFile=mid(fileObj.media_mid)?fileObj:{...fileObj,media_mid:expectedId};
  const safeAlbum=info.album&&typeof info.album==='object'&&!Array.isArray(info.album)?info.album:{mid:'',name:''};
  return onlineTrack('tx',{...info,file:safeFile,album:safeAlbum});
}

function decodeDirectRadioTrack(value:unknown):Track|null{
  const raw=row(value),info=row(raw.Track??raw.track_info??raw);
  const id=info.mid??info.songmid;
  if(!mid(id))return null;
  const title=text(info.title??info.name??info.songname);
  if(!title)return null;
  const fileObj=row(info.file);
  const safeFile=mid(fileObj.media_mid)?fileObj:{...fileObj,media_mid:id};
  const safeAlbum=info.album&&typeof info.album==='object'&&!Array.isArray(info.album)?info.album:{mid:text(info.albummid),name:text(info.albumname)};
  try{return onlineTrack('tx',{...info,mid:id,file:safeFile,album:safeAlbum});}
  catch{return null;}
}

export class QQDailyClient{
  validate=validQQDailySession;
  private readonly http:HTTPClient;
  constructor(options:{http:HTTPClient}){this.http=options.http;}

  private async officialRows(account:MusicAccount,session:MusicSession,key:string,path:'/discover/daily-mix'|'/discover/radio',signal:AbortSignal):Promise<readonly OfficialSongStub[]>{
    credentials(account,session);
    if(!validQQDailyKey(key))throw new AccountDailyError('unavailable');
    const result=row(await this.http(`https://a.y.qq.com${path}`,{method:'POST',credentials:'omit',headers:{Authorization:`Bearer ${key}`,'Content-Type':'application/json',Accept:'application/json',Referer:'https://y.qq.com/'},body:JSON.stringify({params:{},comm:{skill_version:'0.0.3'}})},signal));
    throwIfAborted(signal);
    if(result.ret!==undefined&&Number(result.ret)!==0||result.sub_ret!==undefined&&Number(result.sub_ret)!==0||!Array.isArray(result.songlist))throw new AccountDailyError('unavailable');
    const seen=new Set<string>(),items:OfficialSongStub[]=[];
    for(const value of result.songlist){
      const item=row(value),id=item.songMid??item.songmid??item.mid;
      if(mid(id)&&!seen.has(id)){
        seen.add(id);
        const title=text(item.songName??item.title??item.name),artist=text(item.singerName??item.artist);
        items.push({mid:id,...(title?{title}:{}),...(artist?{artist}:{})});
      }
      if(items.length===30)break;
    }
    if(result.songlist.length&&!items.length)throw new AccountDailyError('unavailable');
    return items;
  }

  private async musicuRequest(creds:ReturnType<typeof credentials>,calls:Row,signal:AbortSignal,ct=19):Promise<Row>{
    throwIfAborted(signal);
    const result=row(await this.http('https://u.y.qq.com/cgi-bin/musicu.fcg',{
      method:'POST',
      credentials:'omit',
      headers:{Cookie:Object.entries(creds.cookies).map(([name,value])=>`${name}=${value}`).join('; '),Referer:'https://y.qq.com/',Origin:'https://y.qq.com','Content-Type':'application/json;charset=UTF-8'},
      body:JSON.stringify({comm:{uin:creds.uin,authst:creds.authst,ct,cv:0,format:'json',tmeAppID:'qqmusic',tmeLoginType:creds.tmeLoginType},...calls}),
    },signal));
    throwIfAborted(signal);
    for(const code of [result.code,...Object.keys(calls).map(key=>row(result[key]).code)])if(code!==0)throw new AccountDailyError(loginCode(code)?'login_required':'unavailable');
    for(const key of Object.keys(calls))if(!row(result[key]).data||typeof row(result[key]).data!=='object'||Array.isArray(row(result[key]).data))throw new AccountDailyError('unavailable');
    return result;
  }

  private async resolveSongDetails(creds:ReturnType<typeof credentials>,stubs:readonly OfficialSongStub[],signal:AbortSignal,lenient:boolean):Promise<readonly Track[]>{
    if(!stubs.length)return [];
    const call=(id:string)=>({module:'music.pf_song_detail_svr',method:'get_song_detail_yqq',param:{song_type:0,song_mid:id}});
    const batches:Promise<Track[]>[]=[];
    for(let offset=0;offset<stubs.length;offset+=10){
      const group=stubs.slice(offset,offset+10);
      batches.push((async()=>{
        try{
          const result=await this.musicuRequest(creds,Object.fromEntries(group.map((stub,index)=>[`detail_${index}`,call(stub.mid)])),signal,19);
          if(!lenient)return group.map((stub,index)=>decodeTrackDetail(row(row(result[`detail_${index}`]).data).track_info,stub.mid,false));
          const resolved:Track[]=[];
          for(let index=0;index<group.length;index++){
            const stub=group[index]!;
            try{resolved.push(decodeTrackDetail(row(row(result[`detail_${index}`]).data).track_info,stub.mid,true));}
            catch{const fb=fallbackTrackFromStub(stub);if(fb)resolved.push(fb);}
          }
          return resolved;
        }catch(error){
          if(signal.aborted||error instanceof AccountDailyError&&error.kind==='login_required')throw error;
          if(!lenient){
            // One bounded per-song retry; strict mode never publishes an incomplete list.
            return Promise.all(group.map(async stub=>{
              const result=await this.musicuRequest(creds,{detail:call(stub.mid)},signal,19);
              return decodeTrackDetail(row(row(result.detail).data).track_info,stub.mid,false);
            }));
          }
          // Lenient mode: recover per-song details individually so one delisted/gray song
          // never discards the other 29 official daily or guess-like tracks.
          const perSong=await Promise.all(group.map(async stub=>{
            try{
              const result=await this.musicuRequest(creds,{detail:call(stub.mid)},signal,19);
              return decodeTrackDetail(row(row(result.detail).data).track_info,stub.mid,true);
            }catch(perErr){
              if(signal.aborted||perErr instanceof AccountDailyError&&perErr.kind==='login_required')throw perErr;
              return fallbackTrackFromStub(stub);
            }
          }));
          return perSong.filter((item):item is Track=>item!==null);
        }
      })());
    }
    const flattened=(await Promise.all(batches)).flat();
    if(lenient&&stubs.length&&!flattened.length)throw new AccountDailyError('unavailable');
    return flattened;
  }

  private async loadRadarIds(creds:ReturnType<typeof credentials>,signal:AbortSignal):Promise<readonly OfficialSongStub[]>{
    const ids:string[]=[];
    for(const pages of [[1,2],[3,4]]){
      const results=await Promise.all(pages.map(async Page=>{
        const result=await this.musicuRequest(creds,{radio:{module:'music.recommend.TrackRelationServer',method:'GetRadarSong',param:{Page,ReqType:0,FavSongs:[],EntranceSongs:[]}}},signal,19);
        const data=row(row(result.radio).data),rows=[data.VecSongs,data.tracks,data.track,data.songList,data.vec_song,data.List].find(Array.isArray);
        if(!rows||rows.length>1000)throw new AccountDailyError('unavailable');
        return rows;
      }));
      for(const rows of results){
        for(const value of rows){
          if(ids.length>=30)break;
          const raw=row(value),track=row(raw.Track??raw.track_info??raw),id=track.mid??track.songmid;
          if(mid(id)&&!ids.includes(id))ids.push(id);
          if(ids.length===30)break;
        }
      }
      if(ids.length>=30||!results.some(rows=>rows.length))break;
    }
    return ids.slice(0,30).map(id=>({mid:id}));
  }

  private async loadCookieDaily30(creds:ReturnType<typeof credentials>,signal:AbortSignal):Promise<readonly Track[]>{
    const result=await this.musicuRequest(creds,{daily:{module:'music.srfDissInfo.aiDissInfo',method:'uniform_get_Dissinfo',param:{dirid:202,optype:3,tag:1,userinfo:0,pic_dpi:300}}},signal,19);
    const data=row(row(result.daily).data);
    const rawRows=[data.songlist,data.songList,data.track_list].find(Array.isArray);
    if(!Array.isArray(rawRows)||!rawRows.length)return [];
    const seen=new Set<string>(),direct:Track[]=[],needDetail:OfficialSongStub[]=[];
    for(const item of rawRows){
      const parsed=decodeDirectRadioTrack(item);
      if(parsed){
        if(!seen.has(parsed.origin.id)){seen.add(parsed.origin.id);direct.push(parsed);}
      }else{
        const raw=row(item),info=row(raw.Track??raw.track_info??raw),id=info.mid??info.songmid;
        if(mid(id)&&!seen.has(id)){seen.add(id);needDetail.push({mid:id});}
      }
      if(direct.length+needDetail.length>=30)break;
    }
    const enriched=needDetail.length?await this.resolveSongDetails(creds,needDetail,signal,true):[];
    return [...direct,...enriched].slice(0,30);
  }

  /** For the separate official authorization flow; never persists the key. */
  async validateKey(account:MusicAccount,session:MusicSession,key:string,signal:AbortSignal):Promise<void>{
    try{await bounded(async child=>{if(!(await this.officialRows(account,session,key,'/discover/daily-mix',child)).length)throw new AccountDailyError('unavailable');},signal,12_000);}
    catch(error){
      if(signal.aborted)throw new AccountDailyError('cancelled');
      if(error instanceof AccountDailyError)throw error;
      throw new AccountDailyError('unavailable');
    }
  }

  /** Dedicated QQ Official Daily Recommendations (Skills daily-mix when authorized, with QQ Cookie dirid=202 daily-30 path; never silently substitutes Radar). */
  async fetchOfficialDaily(account:MusicAccount,session:MusicSession,signal:AbortSignal):Promise<QQDailyResult>{
    try{
      const creds=credentials(account,session);
      const hasOfficialKey=validQQDailyKey(session.qqDailyKey)&&session.qqDailyKeyOwner===account.id;
      return await bounded(async child=>{
        if(hasOfficialKey){
          try{
            const rows=await this.officialRows(account,session,String(session.qqDailyKey),'/discover/daily-mix',child);
            if(rows.length){
              const tracks=await this.resolveSongDetails(creds,rows,child,true);
              if(tracks.length)return{kind:'tx_official_daily',reason:'',tracks};
            }
          }catch(error){
            throwIfAborted(child);
            if(error instanceof AccountDailyError&&error.kind==='login_required')throw error;
          }
        }
        try{
          const cookieDaily=await this.loadCookieDaily30(creds,child);
          if(cookieDaily.length)return{kind:'tx_official_daily',reason:'',tracks:cookieDaily};
        }catch(error){
          throwIfAborted(child);
          if(!hasOfficialKey&&error instanceof AccountDailyError&&error.kind==='login_required')throw error;
        }
        return{kind:'tx_official_daily',reason:hasOfficialKey?'official_unavailable':'authorization_required',tracks:[]};
      },signal,45_000);
    }catch(error){
      if(signal.aborted)throw new AccountDailyError('cancelled');
      if(error instanceof AccountDailyError)throw error;
      if(!validQQDailySession(account,session)||error instanceof HTTPResponseError&&[401,403].includes(error.status))throw new AccountDailyError('login_required');
      throw new AccountDailyError('unavailable');
    }
  }

  /** Dedicated QQ Personal Radar (always reads GetRadarSong even when Skills daily key is configured). */
  async fetchRadar(account:MusicAccount,session:MusicSession,signal:AbortSignal):Promise<QQDailyResult>{
    try{
      const creds=credentials(account,session);
      return await bounded(async child=>{
        const stubs=await this.loadRadarIds(creds,child);
        return{kind:'tx_radar',reason:'',tracks:await this.resolveSongDetails(creds,stubs,child,true)};
      },signal,45_000);
    }catch(error){
      if(signal.aborted)throw new AccountDailyError('cancelled');
      if(error instanceof AccountDailyError)throw error;
      if(!validQQDailySession(account,session)||error instanceof HTTPResponseError&&[401,403].includes(error.status))throw new AccountDailyError('login_required');
      throw new AccountDailyError('unavailable');
    }
  }

  /** Dedicated QQ Guess You Like (MbTrackRadioSvr.get_radio_track id=99, with official Skills /discover/radio fallback). */
  async fetchGuessLike(account:MusicAccount,session:MusicSession,signal:AbortSignal):Promise<QQDailyResult>{
    try{
      const creds=credentials(account,session);
      const hasOfficialKey=validQQDailyKey(session.qqDailyKey)&&session.qqDailyKeyOwner===account.id;
      return await bounded(async child=>{
        let primaryLoginError=false;
        let primarySucceededEmpty=false;
        try{
          const result=await this.musicuRequest(creds,{radio:{module:'music.radioProxy.MbTrackRadioSvr',method:'get_radio_track',param:{id:99,firstplay:1,num:20,from:0,scene:0,song_ids:[]}}},child,19);
          const data=row(row(result.radio).data);
          const rawRows=[data.tracks,data.track_list,data.songlist,data.VecSongs].find(Array.isArray);
          if(Array.isArray(rawRows)){
            const seen=new Set<string>(),direct:Track[]=[],needDetail:OfficialSongStub[]=[];
            for(const item of rawRows){
              const parsed=decodeDirectRadioTrack(item);
              if(parsed){
                if(!seen.has(parsed.origin.id)){seen.add(parsed.origin.id);direct.push(parsed);}
              }else{
                const raw=row(item),info=row(raw.Track??raw.track_info??raw),id=info.mid??info.songmid;
                if(mid(id)&&!seen.has(id)){seen.add(id);needDetail.push({mid:id});}
              }
              if(direct.length+needDetail.length>=30)break;
            }
            const enriched=needDetail.length?await this.resolveSongDetails(creds,needDetail,child,true):[];
            const combined=[...direct,...enriched].slice(0,30);
            if(combined.length)return{kind:'tx_guess_like',reason:'',tracks:combined};
            if(!rawRows.length)primarySucceededEmpty=true;
          }
        }catch(error){
          throwIfAborted(child);
          if(error instanceof AccountDailyError&&error.kind==='login_required'){
            primaryLoginError=true;
            if(!hasOfficialKey)throw error;
          }
        }
        if(hasOfficialKey){
          try{
            const rows=await this.officialRows(account,session,String(session.qqDailyKey),'/discover/radio',child);
            if(rows.length){
              const tracks=await this.resolveSongDetails(creds,rows,child,true);
              if(tracks.length)return{kind:'tx_guess_like',reason:'',tracks};
            }else if(primarySucceededEmpty){
              return{kind:'tx_guess_like',reason:'',tracks:[]};
            }
          }catch{
            throwIfAborted(child);
          }
        }
        if(primaryLoginError)throw new AccountDailyError('login_required');
        if(primarySucceededEmpty)return{kind:'tx_guess_like',reason:'',tracks:[]};
        throw new AccountDailyError('unavailable');
      },signal,45_000);
    }catch(error){
      if(signal.aborted)throw new AccountDailyError('cancelled');
      if(error instanceof AccountDailyError)throw error;
      if(!validQQDailySession(account,session)||error instanceof HTTPResponseError&&[401,403].includes(error.status))throw new AccountDailyError('login_required');
      throw new AccountDailyError('unavailable');
    }
  }

  /** Combined reader for AccountRecommendations card: official daily when authorized, explicit fallback to Radar. */
  async fetch(account:MusicAccount,session:MusicSession,signal:AbortSignal):Promise<QQDailyResult>{
    try{
      const creds=credentials(account,session);
      return await bounded(async child=>{
        let reason:DailyRecommendation['reason']='';
        if(session.qqDailyKey!==undefined){
          try{
            if(session.qqDailyKeyOwner!==account.id)throw new AccountDailyError('unavailable');
            const rows=await this.officialRows(account,session,String(session.qqDailyKey),'/discover/daily-mix',child);
            if(rows.length){
              const tracks=await this.resolveSongDetails(creds,rows,child,true);
              if(tracks.length)return{kind:'tx_official_daily',reason:'',tracks};
            }
          }catch{throwIfAborted(child);}
          reason='official_unavailable';
        }
        const stubs=await this.loadRadarIds(creds,child);
        return{kind:'tx_radar',reason,tracks:await this.resolveSongDetails(creds,stubs,child,false)};
      },signal,45_000);
    }catch(error){
      if(signal.aborted)throw new AccountDailyError('cancelled');
      if(error instanceof AccountDailyError)throw error;
      if(!validQQDailySession(account,session)||error instanceof HTTPResponseError&&[401,403].includes(error.status))throw new AccountDailyError('login_required');
      throw new AccountDailyError('unavailable');
    }
  }
}
