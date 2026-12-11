import {PlaybackProgress} from './PlaybackProgress.tsx';
import {StagePlayer} from './StagePlayer.tsx';
import {PhotoPlayer} from './PhotoPlayer.tsx';
import {requireNativeView} from 'expo';
import {Image,type ViewProps} from 'react-native';
import {AMPlayer} from './AMPlayer.tsx';
import {AM2Player} from './AM2Player.tsx';
import {useVisualAssets,useVisualImage,MotionImage,AmbientMeshGradient} from './VisualBackground.tsx';
import {darkenCoverColor,meshPalette,playerBackgroundImage} from '../domain/appearance.ts';
import {playbackTimeline} from '../playback/timeline.ts';
import {Text} from './Typography.tsx';
import {useEffect,useRef,useState,useSyncExternalStore} from 'react';
import {Alert, Pressable, StyleSheet, View, useWindowDimensions} from 'react-native';
import {LinearGradient} from 'expo-linear-gradient';
import {Ionicons,MaterialCommunityIcons} from '@expo/vector-icons';
import type {Services} from '../app/services.ts';
import type {Track} from '../domain/track.ts';
import type {TrackArtistRef} from '../domain/artistNames.ts';
import {ClickableArtistLine} from './ClickableArtistLine.tsx';
import {FrequencyHalo} from './PlayerVisuals.tsx';
import {VinylPlayer} from './VinylPlayer.tsx';
import {GroovePlayer} from './GroovePlayer.tsx';
import {Groove2Player} from './Groove2Player.tsx';
import {TeletypePlayer} from './TeletypePlayer.tsx';
import {Teletype2Player} from './Teletype2Player.tsx';
import {SkipGlyph} from './SkipGlyph.tsx';
import type {PlayerLayout} from '../app/preferences.ts';
import {Cover} from './Cover.tsx';
import {Lyrics} from './Lyrics.tsx';
import {PlayModeButton} from './PlayModeButton.tsx';
import {QualityPill,qualityBadgeText} from './QualityPickerSheet.tsx';
import {useStablePlaybackStatus} from './usePlaybackStatus.ts';
import {useSafeAreaInsets} from 'react-native-safe-area-context';
const PhotoMask=requireNativeView<ViewProps>('NexusNative','PhotoMask');
const clock=(seconds:number)=>`${Math.floor(Math.max(0,seconds)/60)}:${String(Math.floor(Math.max(0,seconds)%60)).padStart(2,'0')}`;

export function ArtworkBackdrop({services,track,photo=false}:{services:Services;track:Track;photo?:boolean}){
  const {width,height}=useWindowDimensions();
  const preferences=useSyncExternalStore(services.preferences.subscribe,services.preferences.getSnapshot),playback=useSyncExternalStore(services.playback.controller.subscribeMeta,services.playback.controller.getMetaSnapshot);
  const assets=useVisualAssets(services),custom=useVisualImage(services,assets.photo);
  const [artwork,setArtwork]=useState<{key:string;uri:string}>(),[failedImages,setFailedImages]=useState<readonly string[]>([]),[tint,setTint]=useState('#183647'),[mesh,setMesh]=useState<readonly string[]>();
  const key=JSON.stringify([track.origin,track.artwork,track.metadata.davVersion,track.metadata.coverArtId]);
  useEffect(()=>{const abort=new AbortController();setArtwork(undefined);setFailedImages([]);services.covers.loadTrack(track,abort.signal).then(value=>{if(!abort.signal.aborted&&value)setArtwork({key,uri:value});}).catch(()=>{});return()=>abort.abort();},[services,key]);
  const file=artwork?.key===key?artwork.uri:undefined;
  const uri=playerBackgroundImage(preferences.playerBackground,photo,custom,file,failedImages);
  useEffect(()=>{let valid=true;setTint('#183647');if(uri&&preferences.coverColor)void services.visualColors.color(uri).then(color=>{if(valid)setTint(darkenCoverColor(color));}).catch(()=>{});return()=>{valid=false;};},[services,uri,preferences.coverColor]);
  useEffect(()=>{let valid=true;setMesh(undefined);if(uri&&preferences.coverColor)void services.visualColors.flowPalette(uri).then(palette=>{if(valid)setMesh(meshPalette(undefined,palette));}).catch(()=>{});return()=>{valid=false;};},[services,uri,preferences.coverColor]);
  const blur=preferences.playerBlur;
  const d=preferences.playerDarkness;
  const backdropMoving=preferences.dynamicBackground&&playback.phase==='ready'&&playback.intent==='playing'&&!playback.buffering;
  // Photo skin displays the crisp uncropped cover/portrait across the upper half (~52% height)
  // rather than stretching a square artwork to full screen height (which caused blur & cropping).
  const photoHeroHeight=Math.max(260,Math.min(Math.round(width*1.08),Math.round(height*0.54)));
  return <View pointerEvents="none" style={[StyleSheet.absoluteFill,{backgroundColor:tint}]}>
    {uri&&!mesh&&<MotionImage uri={uri} blur={photo?Math.max(28,blur):blur} opacity={preferences.coverColor?.54:1} moving={backdropMoving} onError={()=>setFailedImages(previous=>previous.includes(uri)?previous:[...previous.slice(-3),uri])}/>}
    {mesh&&<AmbientMeshGradient colors={mesh} identity={key} moving={backdropMoving} pending={false} dark/>}
    <LinearGradient colors={photo?[`rgba(8,10,14,${Math.max(.26,d*.55)})`,`rgba(8,10,14,${Math.min(.80,d+.12)})`,`rgba(6,8,12,${Math.min(.92,d+.26)})`]:[`rgba(10,14,22,${Math.max(.18,d*.52)})`,`rgba(10,14,22,${Math.min(.62,d*.74)})`,`rgba(10,14,22,${Math.min(.72,d+.12)})`]} style={StyleSheet.absoluteFill}/>
    {photo&&uri&&<PhotoMask testID="photo-hero-mask" pointerEvents="none" style={{position:'absolute',top:0,left:0,right:0,height:photoHeroHeight}}>
      <Image testID="photo-hero-image" source={{uri}} resizeMode="cover" onError={()=>setFailedImages(previous=>previous.includes(uri)?previous:[...previous.slice(-3),uri])} style={StyleSheet.absoluteFill}/>
    </PhotoMask>}
    {photo&&uri&&<LinearGradient colors={['rgba(6,8,12,0.16)','rgba(6,8,12,0)','rgba(6,8,12,0.46)','rgba(6,8,12,0)']} locations={[0,0.22,0.88,1]} style={{position:'absolute',top:0,left:0,right:0,height:photoHeroHeight+24}}/>}
  </View>;
}

function WaveTimeRow({services,qualityLabel,onQuality}:{services:Services;qualityLabel:string;onQuality?:()=>void}){
  const controller=services.playback.controller;
  const state=useSyncExternalStore(controller.subscribe,controller.getSnapshot);
  const timeline=playbackTimeline(state);
  return <View accessible accessibilityRole="adjustable" accessibilityLabel="播放进度" accessibilityState={{disabled:!timeline.seekable}} accessibilityValue={{min:0,max:Math.floor(timeline.duration),now:Math.floor(timeline.position),text:`${clock(timeline.position)} / ${clock(timeline.duration)}`}} accessibilityActions={[{name:'increment'},{name:'decrement'}]} onAccessibilityAction={event=>{if(timeline.seekable)controller.seek(state.position+(event.nativeEvent.actionName==='increment'?10:-10));}} style={{flexDirection:'row',alignItems:'center',justifyContent:'space-between',paddingHorizontal:2}}>
    <Text style={styles.waveTime}>{clock(timeline.position)}</Text>
    <QualityPill label={qualityLabel} dark onPress={()=>onQuality?.()}/>
    <Text style={styles.waveTime}>−{clock(Math.max(0,timeline.duration-timeline.position))}</Text>
  </View>;
}

export function ModernPlayer({services,track,favoriteTrack,lyricTrack,font,layout,onMore,onStyle,onLyricsSettings,onLyricSource,onQueue,onComments,onSleep,onPlaylist,onArtistPress,onQuality,onNotify,onChromeHiddenChange,visible=true}:{services:Services;track:Track;favoriteTrack:Track;lyricTrack:Track;font?:string;layout:Exclude<PlayerLayout,'classic'>;onMore:()=>void;onStyle:()=>void;onLyricsSettings?:()=>void;onLyricSource?:()=>void;onQueue?:()=>void;onComments?:()=>void;onSleep?:()=>void;onPlaylist?:()=>void;onArtistPress?:(artist:TrackArtistRef)=>void;onQuality?:()=>void;onNotify?:(msg:string)=>void;onChromeHiddenChange?:(hidden:boolean)=>void;visible?:boolean}){
  const state=useSyncExternalStore(services.playback.controller.subscribeMeta,services.playback.controller.getMetaSnapshot);
  const status=useStablePlaybackStatus(state,{resolving:'正在选择可用音源…',buffering:'正在缓冲…'});
  const preferences=useSyncExternalStore(services.preferences.subscribe,services.preferences.getSnapshot);
  useSyncExternalStore(services.songFavorites.subscribe,services.songFavorites.getSnapshot);
  const {width,height}=useWindowDimensions(),insets=useSafeAreaInsets(),controller=services.playback.controller;
  const [inlineLyrics,setInlineLyrics]=useState(false);
  useEffect(()=>{
    if(layout==='immersive'||layout==='wave'){
      onChromeHiddenChange?.(inlineLyrics);
      return()=>{onChromeHiddenChange?.(false);};
    }
  },[layout,inlineLyrics,onChromeHiddenChange]);
  const swipeStart=useRef<{x:number;y:number}|null>(null);
  const didSwipe=useRef(false);
  const icon=(name:React.ComponentProps<typeof Ionicons>['name'],label:string,action:()=>void,size=24)=><Pressable accessibilityRole="button" accessibilityLabel={label} onPress={action} style={{minWidth:46,minHeight:46,alignItems:'center',justifyContent:'center'}}><Ionicons name={name} size={size} color="#FFFFFF"/></Pressable>;
  const isFavorite=services.songFavorites.isFavorite(favoriteTrack);
  const toggleFavorite=()=>{void services.songFavorites.toggle(favoriteTrack).catch(()=>Alert.alert('收藏未保存','已有数据保留，请重试。'));};
  const favoriteButton=<Pressable accessibilityRole="button" accessibilityLabel="收藏歌曲" accessibilityValue={{text:isFavorite?'已收藏':'未收藏'}} onPress={toggleFavorite} style={{minWidth:46,minHeight:46,alignItems:'center',justifyContent:'center'}}><Ionicons name={isFavorite?'heart':'heart-outline'} size={24} color="#FFFFFF"/></Pressable>;
  const doublePillTransport=<Pressable accessibilityRole="button" accessibilityLabel={state.intent==='playing'?'暂停':'播放'} onPress={()=>{if(state.intent==='playing')controller.pause();else void controller.play();}} style={{width:68,height:68,alignItems:'center',justifyContent:'center'}}>{state.intent==='playing'?<View style={{flexDirection:'row',gap:9}}><View style={{width:9,height:32,borderRadius:4.5,backgroundColor:'#FFFFFF'}}/><View style={{width:9,height:32,borderRadius:4.5,backgroundColor:'#FFFFFF'}}/></View>:<Ionicons name="play" size={44} color="#FFFFFF" style={{marginLeft:4}}/>}</Pressable>;
  const cycleMode=(next:{repeat:'off'|'one'|'all';shuffle:boolean;label:string})=>{void services.preferences.update({repeat:next.repeat,shuffle:next.shuffle}).catch(()=>Alert.alert('设置未保存'));};
  const qualityLabel=qualityBadgeText(state.media?.quality??preferences.quality);
  if(layout==='vinyl')return <VinylPlayer services={services} track={track} favoriteTrack={favoriteTrack} lyricTrack={lyricTrack} font={font} onMore={onMore} onStyle={onStyle} onLyricsSettings={onLyricsSettings??onMore} onQueue={onQueue??onMore} onSleep={onSleep??onMore} onArtistPress={onArtistPress} onQuality={onQuality} onNotify={onNotify} onChromeHiddenChange={onChromeHiddenChange}/>;
  if(layout==='groove')return <GroovePlayer services={services} track={track} favoriteTrack={favoriteTrack} lyricTrack={lyricTrack} font={font} onMore={onMore} onStyle={onStyle} onQueue={onQueue??onMore} onComments={onComments} onArtistPress={onArtistPress}/>;
  if(layout==='groove2')return <Groove2Player services={services} track={track} favoriteTrack={favoriteTrack} lyricTrack={lyricTrack} onMore={onMore} onQueue={onQueue??onMore} onArtistPress={onArtistPress}/>;
  if(layout==='teletype')return <TeletypePlayer services={services} track={track} favoriteTrack={favoriteTrack} lyricTrack={lyricTrack} onMore={onMore} onStyle={onStyle} onQueue={onQueue??onMore} onComments={onComments} onArtistPress={onArtistPress}/>;
  if(layout==='teletype2')return <Teletype2Player services={services} track={track} favoriteTrack={favoriteTrack} lyricTrack={lyricTrack} onMore={onMore} onArtistPress={onArtistPress}/>;
  if(layout==='stage')return <StagePlayer services={services} track={track} lyricTrack={lyricTrack} font={font} onMore={onMore} onStyle={onStyle} onLyricSource={onLyricSource} controls={<><PlaybackProgress services={services} adaptive variant="stage"/><View style={{flexDirection:'row',alignItems:'center',justifyContent:'center',gap:34,marginTop:6}}><Pressable accessibilityRole="button" accessibilityLabel="上一首" onPress={()=>services.playback.next(-1)} style={{minWidth:44,minHeight:56,alignItems:'center',justifyContent:'center'}}><SkipGlyph direction="back" width={20} height={26} gap={3.5} color="#FFFFFF"/></Pressable><Pressable accessibilityRole="button" accessibilityLabel={state.intent==='playing'?'暂停':'播放'} onPress={()=>{if(state.intent==='playing')controller.pause();else void controller.play();}} style={{width:72,height:72,borderRadius:36,backgroundColor:'#FFFFFF',alignItems:'center',justifyContent:'center'}}>{state.intent==='playing'?<View style={{flexDirection:'row',gap:6}}><View style={{width:6.5,height:22,borderRadius:3.25,backgroundColor:'#101010'}}/><View style={{width:6.5,height:22,borderRadius:3.25,backgroundColor:'#101010'}}/></View>:<Ionicons name="play" size={32} color="#101010" style={{marginLeft:3}}/>}</Pressable><Pressable accessibilityRole="button" accessibilityLabel="下一首" onPress={()=>services.playback.next()} style={{minWidth:44,minHeight:56,alignItems:'center',justifyContent:'center'}}><SkipGlyph direction="forward" width={20} height={26} gap={3.5} color="#FFFFFF"/></Pressable></View></>}/>;
  if(layout==='photo')return <PhotoPlayer services={services} track={track} favoriteTrack={favoriteTrack} lyricTrack={lyricTrack} font={font} visible={visible} onMore={onMore} onStyle={onStyle} onQueue={onQueue} onArtistPress={onArtistPress} onNotify={onNotify}/>;
  if(layout==='am')return <AMPlayer services={services} track={track} favoriteTrack={favoriteTrack} lyricTrack={lyricTrack} font={font} onMore={onMore} onStyle={onStyle} onComments={onComments} onArtistPress={onArtistPress} onChromeHiddenChange={onChromeHiddenChange} controls={<>
    {!!status.text&&<Text accessibilityLiveRegion="polite" style={styles.small}>{status.text}</Text>}
    <PlaybackProgress services={services} adaptive variant="am" qualityLabel={qualityLabel} onQualityPress={onQuality}/>
    {/* IMG_4861: pill-capped pause bars (14x48.7pt, 7pt caps) sit 2pt higher than
        the first render, so the whole row lifts with a 46.6pt top margin. */}
    <View style={{flexDirection:'row',alignItems:'center',justifyContent:'space-around',marginTop:46.6}}><Pressable accessibilityRole="button" accessibilityLabel="上一首" onPress={()=>services.playback.next(-1)} style={{minWidth:48,minHeight:48,alignItems:'center',justifyContent:'center'}}><SkipGlyph direction="back" width={22.3} height={29.3} gap={4} color="#FFFFFF"/></Pressable><Pressable accessibilityRole="button" accessibilityLabel={state.intent==='playing'?'暂停':'播放'} onPress={()=>{if(state.intent==='playing')controller.pause();else void controller.play();}} style={{width:68,height:68,alignItems:'center',justifyContent:'center'}}>{state.intent==='playing'?<View style={{flexDirection:'row',gap:14.4}}><View style={{width:14,height:48.7,borderRadius:7,backgroundColor:'#FFFFFF'}}/><View style={{width:14,height:48.7,borderRadius:7,backgroundColor:'#FFFFFF'}}/></View>:<Ionicons name="play" size={68} color="#FFFFFF" style={{marginLeft:4}}/>}</Pressable><Pressable accessibilityRole="button" accessibilityLabel="下一首" onPress={()=>services.playback.next()} style={{minWidth:48,minHeight:48,alignItems:'center',justifyContent:'center'}}><SkipGlyph direction="forward" width={22.3} height={29.3} gap={4} color="#FFFFFF"/></Pressable></View>
  </>}/>;
  if(layout==='am2')return <AM2Player services={services} track={track} favoriteTrack={favoriteTrack} lyricTrack={lyricTrack} font={font} identity={JSON.stringify([state.queue.currentId,lyricTrack.origin])} visible={visible} onMore={onMore} onStyle={onStyle} onLyricSource={onLyricSource} onArtistPress={onArtistPress} onChromeHiddenChange={onChromeHiddenChange} controls={<>
    {!!status.text&&status.kind!=='resolving'&&<Text style={styles.small}>{status.text}</Text>}
    <PlaybackProgress services={services} adaptive variant="am2" qualityLabel={qualityLabel} onQualityPress={onQuality}/>
    <View style={{flexDirection:'row',alignItems:'center',justifyContent:'space-around',paddingVertical:4}}>
      <Pressable accessibilityRole="button" accessibilityLabel="上一首" onPress={()=>services.playback.next(-1)} style={{minWidth:48,minHeight:48,alignItems:'center',justifyContent:'center'}}><SkipGlyph direction="back" width={21} height={27} gap={3.5} color="#FFFFFF"/></Pressable>
      <Pressable accessibilityRole="button" accessibilityLabel={state.intent==='playing'?'暂停':'播放'} onPress={()=>{if(state.intent==='playing')controller.pause();else void controller.play();}} style={{width:64,height:64,alignItems:'center',justifyContent:'center'}}>{state.intent==='playing'?<View style={{flexDirection:'row',gap:12}}><View style={{width:12,height:42,borderRadius:6,backgroundColor:'#FFFFFF'}}/><View style={{width:12,height:42,borderRadius:6,backgroundColor:'#FFFFFF'}}/></View>:<Ionicons name="play" size={54} color="#FFFFFF" style={{marginLeft:4}}/>}</Pressable>
      <Pressable accessibilityRole="button" accessibilityLabel="下一首" onPress={()=>services.playback.next()} style={{minWidth:48,minHeight:48,alignItems:'center',justifyContent:'center'}}><SkipGlyph direction="forward" width={21} height={27} gap={3.5} color="#FFFFFF"/></Pressable>
    </View>
  </>}/>;
  const swipeHandlers={
    onTouchStart:(e:{nativeEvent:{pageX:number;pageY:number}})=>{didSwipe.current=false;swipeStart.current={x:e.nativeEvent.pageX,y:e.nativeEvent.pageY};},
    onTouchEnd:(e:{nativeEvent:{pageX:number;pageY:number}})=>{const s=swipeStart.current;swipeStart.current=null;if(!s)return;const dx=e.nativeEvent.pageX-s.x,dy=e.nativeEvent.pageY-s.y;if(Math.abs(dx)>56&&Math.abs(dx)>Math.abs(dy)*1.4){didSwipe.current=true;services.playback.next(dx<0?1:-1);}},
  };
  if(layout==='immersive'){
    // Clean rounded square artwork below bare top-left chevron, centered 5-line lyrics,
    // single clickable quality pill inside progress bar, and balanced 5-icon footer.
    const coverSide=Math.max(180,Math.min(width-48,height*0.41,382));
    return <View style={{flex:1,minHeight:0,paddingHorizontal:24,paddingTop:inlineLyrics?Math.max(insets.top+10,56):Math.max(insets.top+54,102),paddingBottom:Math.max(insets.bottom+14,22),justifyContent:'space-between'}}>
      {inlineLyrics?<>
        <View style={{flexDirection:'row',alignItems:'center',gap:12,paddingBottom:8}}>
          <Pressable testID="immersive-lyrics-back" accessibilityRole="button" accessibilityLabel="返回封面视图" onPress={()=>setInlineLyrics(false)}>
            <Cover services={services} track={track} size={46} radius={10}/>
          </Pressable>
          <View style={{flex:1,minWidth:0,gap:2}}>
            <Pressable accessibilityRole="button" accessibilityLabel="返回封面视图" onPress={()=>setInlineLyrics(false)}>
              <Text numberOfLines={1} style={{fontSize:16,fontWeight:'700',color:'#FFFFFF'}}>{track.title}</Text>
            </Pressable>
            <ClickableArtistLine track={track} onArtistPress={onArtistPress} textStyle={styles.small}/>
          </View>
          {favoriteButton}{icon('ellipsis-horizontal','更多播放控制',onMore,23)}
        </View>
        <View testID="immersive-inline-lyrics" style={{flex:1,minHeight:160,overflow:'hidden'}}>
          <Lyrics services={services} track={lyricTrack} font={font} presentation="am" chrome={false}/>
        </View>
      </>:<>
        <Pressable {...swipeHandlers} testID="player-artwork-viewport" accessibilityRole="button" accessibilityLabel="点击封面切换全屏歌词" collapsable={false} onPress={()=>{if(!didSwipe.current)setInlineLyrics(true);}} style={{width:coverSide,height:coverSide,alignSelf:'center',borderRadius:16,overflow:'hidden',shadowColor:'#000000',shadowOpacity:0.32,shadowRadius:20,shadowOffset:{width:0,height:10}}}>
          <View testID="player-artwork-square" collapsable={false}><Cover services={services} track={track} size={coverSide} radius={16}/></View>
        </Pressable>
        <View style={{flexDirection:'row',alignItems:'center',gap:10,marginTop:16}}>
          <View style={{flex:1,minWidth:0,gap:3}}>
            <Text numberOfLines={1} style={{fontSize:21,fontWeight:'700',color:'#FFFFFF',letterSpacing:-0.2}}>{track.title}</Text>
            <ClickableArtistLine track={track} onArtistPress={onArtistPress} suffix={track.album?` · ${track.album}`:undefined} textStyle={styles.small}/>
          </View>
          {favoriteButton}{icon('ellipsis-horizontal','更多播放控制',onMore,23)}
        </View>
        <Pressable accessibilityRole="button" accessibilityLabel="展开完整歌词" onPress={()=>setInlineLyrics(true)} testID="player-lyric-viewport" collapsable={false} style={{flex:1,minHeight:96,overflow:'hidden',justifyContent:'center',marginVertical:4}}><Lyrics services={services} track={lyricTrack} font={font} visibleLines={5} presentation="immersive" chrome={false}/></Pressable>
      </>}
      <View style={{gap:4}}>
        {!!status.text&&<Text accessibilityLiveRegion="polite" style={[styles.small,{textAlign:'center'}]}>{status.text}</Text>}
        <PlaybackProgress services={services} adaptive variant="immersive" qualityLabel={qualityLabel} onQualityPress={onQuality}/>
        <View style={{flexDirection:'row',alignItems:'center',justifyContent:'space-around',paddingVertical:4}}>
          <Pressable accessibilityRole="button" accessibilityLabel="上一首" onPress={()=>services.playback.next(-1)} style={{minWidth:48,minHeight:48,alignItems:'center',justifyContent:'center'}}><SkipGlyph direction="back" width={20} height={26} gap={3.5} color="#FFFFFF"/></Pressable>
          {doublePillTransport}
          <Pressable accessibilityRole="button" accessibilityLabel="下一首" onPress={()=>services.playback.next()} style={{minWidth:48,minHeight:48,alignItems:'center',justifyContent:'center'}}><SkipGlyph direction="forward" width={20} height={26} gap={3.5} color="#FFFFFF"/></Pressable>
        </View>
        <View style={{flexDirection:'row',alignItems:'center',justifyContent:'space-around',paddingTop:2}}>
          <PlayModeButton repeat={preferences.repeat} shuffle={preferences.shuffle} color="#FFFFFF" activeColor="#F5A6B8" mutedColor="#FFFFFF" size={21} onCycle={cycleMode}/>
          {icon('albums-outline','加入歌单',onPlaylist??onMore,21)}
          <Pressable accessibilityRole="button" accessibilityLabel="队列与播放选项" onPress={onQueue??onMore} style={{minWidth:46,minHeight:46,alignItems:'center',justifyContent:'center'}}><MaterialCommunityIcons name="playlist-music" size={22} color="#FFFFFF"/></Pressable>
          {icon('chatbubble-ellipses-outline','歌曲评论',onComments??onMore,21)}
          {icon('options-outline','调整播放界面',onStyle,21)}
        </View>
      </View>
    </View>;
  }
  // Wave skin (IMG_4867 / 08-wave.png): square artwork cleanly below top chrome, centered metadata & lyrics, time+FLAC row, single-ring FrequencyHalo, 5-icon footer.
  const waveSide=Math.max(1,Math.min(width-64,344,height*.34));
  const waveRadius=Math.max(18,Math.min(28,preferences.coverRadius));
  const waveTransport=<Pressable accessibilityRole="button" accessibilityLabel={state.intent==='playing'?'暂停':'播放'} onPress={()=>{if(state.intent==='playing')controller.pause();else void controller.play();}} style={{width:72,height:72,alignItems:'center',justifyContent:'center'}}>{state.intent==='playing'?<View style={{flexDirection:'row',gap:7.5}}><View style={{width:7.5,height:27,borderRadius:3.75,backgroundColor:'#FFFFFF'}}/><View style={{width:7.5,height:27,borderRadius:3.75,backgroundColor:'#FFFFFF'}}/></View>:<Ionicons name="play" size={38} color="#FFFFFF" style={{marginLeft:4}}/>}</Pressable>;
  return <View style={{flex:1,minHeight:0,justifyContent:'space-between',gap:8,paddingTop:inlineLyrics?Math.max(insets.top+10,56):Math.max(insets.top+58,108),paddingBottom:Math.max(insets.bottom+12,20)}}>
    {inlineLyrics?<>
      <View style={{flexDirection:'row',alignItems:'center',gap:12}}>
        <Pressable testID="wave-lyrics-back" accessibilityRole="button" accessibilityLabel="返回封面视图" onPress={()=>setInlineLyrics(false)}>
          <Cover services={services} track={track} size={46} radius={10}/>
        </Pressable>
        <View style={{flex:1,minWidth:0,gap:2}}>
          <Pressable accessibilityRole="button" accessibilityLabel="返回封面视图" onPress={()=>setInlineLyrics(false)}>
            <Text numberOfLines={1} style={{fontSize:16,fontWeight:'700',color:'#FFFFFF'}}>{track.title}</Text>
          </Pressable>
          <ClickableArtistLine track={track} onArtistPress={onArtistPress} textStyle={styles.small}/>
        </View>
        {icon('ellipsis-vertical','更多播放控制',onMore,21)}
      </View>
      <View testID="wave-inline-lyrics" style={{flex:1,minHeight:160,overflow:'hidden'}}>
        <Lyrics services={services} track={lyricTrack} font={font} presentation="am" chrome={false}/>
      </View>
    </>:<>
      <Pressable {...swipeHandlers} testID="player-artwork-viewport" accessibilityRole="button" accessibilityLabel="点击封面切换全屏歌词" collapsable={false} onPress={()=>{if(!didSwipe.current)setInlineLyrics(true);}} style={{width:waveSide,height:waveSide,alignSelf:'center',overflow:'hidden',borderRadius:waveRadius,shadowColor:'#000000',shadowOpacity:0.35,shadowRadius:22,shadowOffset:{width:0,height:10}}}><View testID="player-artwork-square" collapsable={false}><Cover services={services} track={track} size={waveSide} radius={waveRadius}/></View></Pressable>
      <View style={{alignItems:'center',gap:3,paddingHorizontal:8}}>
        <Text numberOfLines={1} style={{fontSize:21,fontWeight:'700',color:'#FFFFFF',letterSpacing:-0.2}}>{track.title}</Text>
        <ClickableArtistLine track={track} onArtistPress={onArtistPress} suffix={track.album?` · ${track.album}`:undefined} centered textStyle={styles.small}/>
      </View>
      <Pressable accessibilityRole="button" accessibilityLabel="展开完整歌词" onPress={()=>setInlineLyrics(true)} testID="player-lyric-viewport" collapsable={false} style={{height:100,overflow:'hidden',justifyContent:'center'}}><Lyrics services={services} track={lyricTrack} font={font} visibleLines={3} presentation="wave" chrome={false}/></Pressable>
    </>}
    <View style={{minHeight:19,justifyContent:'center'}}>{!!status.text&&<Text accessibilityLiveRegion="polite" style={[styles.small,{textAlign:'center'}]}>{status.text}</Text>}</View>
    <WaveTimeRow services={services} qualityLabel={qualityLabel} onQuality={onQuality}/>
    <View style={{flexDirection:'row',alignItems:'center',justifyContent:'space-around'}}>
      <Pressable accessibilityRole="button" accessibilityLabel="上一首" onPress={()=>services.playback.next(-1)} style={{minWidth:48,minHeight:48,alignItems:'center',justifyContent:'center'}}><SkipGlyph direction="back" width={19} height={24} gap={3.5} color="#FFFFFF"/></Pressable>
      <FrequencyHalo services={services} playing={state.intent==='playing'&&!state.buffering}>{waveTransport}</FrequencyHalo>
      <Pressable accessibilityRole="button" accessibilityLabel="下一首" onPress={()=>services.playback.next()} style={{minWidth:48,minHeight:48,alignItems:'center',justifyContent:'center'}}><SkipGlyph direction="forward" width={19} height={24} gap={3.5} color="#FFFFFF"/></Pressable>
    </View>
    <View style={{flexDirection:'row',alignItems:'center',justifyContent:'space-around',paddingBottom:2}}>
      <PlayModeButton repeat={preferences.repeat} shuffle={preferences.shuffle} color="#FFFFFF" activeColor="#F5A6B8" mutedColor="#FFFFFF" size={21} onCycle={cycleMode}/>
      {favoriteButton}
      <Pressable accessibilityRole="button" accessibilityLabel="播放队列" onPress={onQueue??onMore} style={{minWidth:46,minHeight:46,alignItems:'center',justifyContent:'center'}}><MaterialCommunityIcons name="playlist-music" size={22} color="#FFFFFF"/></Pressable>
      {icon('chatbubble-ellipses-outline','歌曲评论',onComments??onLyricsSettings??onMore,21)}
      {icon('ellipsis-vertical','更多播放控制',onMore,21)}
    </View>
  </View>;
}
const styles=StyleSheet.create({small:{color:'rgba(255,255,255,0.68)',fontSize:13,lineHeight:19},waveTime:{color:'rgba(255,255,255,0.72)',fontSize:12,lineHeight:15,fontVariant:['tabular-nums']}});
