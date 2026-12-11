import {memo,useMemo} from 'react';
import {requireNativeView} from 'expo';
import {StyleSheet,Text,View,useWindowDimensions,type TextStyle,type ViewProps} from 'react-native';
import type {StageStyle} from '../app/preferences.ts';
import type {LyricLine} from '../lyrics/parser.ts';
const NativeLine=requireNativeView<ViewProps&{configuration:string}>('NexusLyrics');
// RN measures the same font/line height; native draws and animates visible ink.
export const NativeLyricLine=memo(function NativeLyricLine({line,position,playing,rate=1,size,color,center,font,fontURI,lineHeight=1.35,blur=0,emphasis=true,stageStyle='classic',weight='600',embolden=0,maxLines}:{line:LyricLine;position:number;playing:boolean;rate?:number;size:number;color:string;center:boolean;font?:string;fontURI?:string;lineHeight?:number;blur?:number;emphasis?:boolean;stageStyle?:StageStyle;weight?:'500'|'600'|'700'|'800'|'900';embolden?:number;maxLines?:number}) {
  // TextKit receives explicit points. Measure with those same points instead
  // of scaling only the invisible RN placeholder at accessibility text sizes.
  const {fontScale}=useWindowDimensions(),points=Math.min(100,Math.max(10,size*fontScale));
  // NSLayoutManager does not paint the Core Text ruby attribute. Reserve a
  // compact annotation row and let the native renderer place it over the base.
  // Ruby is supporting text, but it must still grow with accessibility sizes.
  // Keep it subordinate to the base while reserving the actual TextKit line.
  const rubyHeight=Math.ceil(Math.max(9,Math.min(24,points*.46))*1.25+1);
  const rubyInset=line.words?.some(word=>word.ruby?.trim())?rubyHeight:0;
  const rubyAfterInset=line.words?.some(word=>word.rubyAfter?.trim())?rubyHeight:0;
  const rubyLineSpacing=fontScale>1.8||line.words?.some(word=>word.rubyAlign==='withBase')?rubyInset+rubyAfterInset:0;
  const measured=line.words?.some(word=>word.style);
  const hasTimedCues=Boolean(line.words?.length||line.timedCues?.length);
  const effectivePosition=hasTimedCues?position:0;
  const effectivePlaying=hasTimedCues&&playing;
  const configuration=useMemo(
    ()=>JSON.stringify({text:line.text,words:line.words,timedCues:line.timedCues,position:effectivePosition,playing:effectivePlaying,rate,size:points,color,center,fontURI,lineHeight,blur,emphasis,stageStyle,weight,embolden,maxLines,rubyInset,rubyAfterInset,rubyLineSpacing}),
    [line.text,line.words,line.timedCues,effectivePosition,effectivePlaying,rate,points,color,center,fontURI,lineHeight,blur,emphasis,stageStyle,weight,embolden,maxLines,rubyInset,rubyAfterInset,rubyLineSpacing],
  );
  return <View pointerEvents="none" style={rubyInset||rubyAfterInset?{...(rubyInset?{paddingTop:rubyInset}:{}),...(rubyAfterInset?{paddingBottom:rubyAfterInset}:{})}:undefined}><Text accessible={false} allowFontScaling={false} numberOfLines={maxLines} style={{fontSize:points,lineHeight:Math.ceil(points*lineHeight)+rubyLineSpacing,fontFamily:font,fontWeight:font?'400':weight,textAlign:center?'center':'left',opacity:0}}>{measured&&line.words?line.words.map((word,index)=><Text key={index} style={measurementStyle(word.style)}>{word.text}</Text>):line.text}</Text>
    <NativeLine testID={line.words?'native-word-lyrics':line.timedCues?.length?'native-sparse-lyrics':'native-lyric-line'} accessible={false} style={StyleSheet.absoluteFill} configuration={configuration}/>
  </View>;
});
function measurementStyle(style:NonNullable<NonNullable<LyricLine['words']>[number]['style']>|undefined):TextStyle|undefined {
  if(!style)return;
  const decoration=(style.textDecoration??[]).map(value=>value==='lineThrough'?'line-through':value);
  return{
    ...(style.fontStyle?{fontStyle:style.fontStyle==='oblique'?'italic':style.fontStyle}:{}),
    ...(style.fontWeight?{fontWeight:style.fontWeight}:{}),
    ...(style.textDecoration?{textDecorationLine:decoration.length?decoration.join(' ') as TextStyle['textDecorationLine']:'none'}:{}),
  };
}
