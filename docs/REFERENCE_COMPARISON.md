## 2026-11-28 自有 Wayferar-Music「网络与音源检测」评估与双端原生移植比较

按用户要求核查本机自有仓库 `/Users/ningli/WorkSpace/Wayferar-Music` 固定提交 `485a828242201d1533e3c4a2a6d981a557f8a0d0`（亲读 `NetworkCheckPage.java`、`NetworkCheckRun.java`、`NetworkCheckPresentation.java`、`NetworkCheckViews.java`、`NetworkTransfer.java`、`SourceSettings.java`），并与其余四参考项目（悦音 `d6f1af7`、Q-1515 `547ccfe`、wtfdelphia `6624ab5`、CyMusic `bf0d469`）既有边界对照：

- **实现对比**：四外部参考工程均未提供“多平台四阶段分层链路 + 全部自定义音源横向批测”的独立设置诊断页。自有 Wayferar-Music 在设置页提供独立 `NetworkCheckPage`，覆盖 6 平台 × 4 阶段（发现 / 搜索 / 解析 / 音频）与全部已启用用户音源 5 平台批测，具备 90 秒总期限、单阶段超时、代次取消、无上传脱敏复制；其音频验证为下载整首（上限 64 MiB）并用 Android `MediaExtractor` / `MediaCodec` 抽样解码。
- **音枢原创适配与改进**：音枢以纯 TypeScript 原创实现 `src/providers/networkDiagnostics.ts` 与 `src/ui/NetworkCheckScreen.tsx`，零复制任何 Java/smali/布局文件，并在三处做出更适合移动双端的改进：① 扩展为音枢全部 **7 个平台**（新增波点音乐，覆盖网易云 / QQ / 酷我 / 酷狗 / 咪咕 / 汽水 / 波点）；② 音频校验复用音枢现有双端 1:1 原生 `AudioURLProbe`（4 KiB Range 媒体头魔数与重定向/降级校验，零播放器副作用，避免移动网络下每轮下载数十至数百 MB 流量）；③ 全部 LX 音源批测运行在独立诊断沙箱（`createSourceDiagnostics`），并发严格匹配原生 `probes < 2` / `diagnosticRuntimes < 2` 预算，绝不修改选源顺序或打断当前播放。
- **维护与 Android / iOS 双端边界**：核心检测调度、状态机与 UI 位于共享 `src/`；系统网络状态读取通过 `NexusNative.getNetworkStatus()` 实现 iOS（`Network.NWPathMonitor`，零新增依赖与权限）与 Android（`ConnectivityManager` + `NetworkCapabilities` + `LinkProperties`，复用已声明的 `ACCESS_NETWORK_STATE`）1:1 同构契约。
- **许可边界**：Wayferar-Music 为用户自有工程，本批仍坚持清洁室原创 TypeScript + Swift/Kotlin 编写，不引入任何第三方库、反编译资源或外部上报逻辑。
- **验收边界**：通过单元测试覆盖 7 平台四阶段状态机、全部 LX 音源独立诊断、超时/取消/旧代次隔离、URL 脱敏与分平台路由协同，并完成 iOS 无签名 Release IPA 干净归档；真实网络环境下的各平台实机链路状态仍以实际终端网络与账号权限为准。

## 2026-11-28 Wow-CaiCai/Coda 协议参考与波点 / 汽水 / 账号直连对比

按用户指令检查公开仓库 `https://github.com/Wow-CaiCai/Coda`，固定提交 `22bc58e`（许可声明为 **AGPL-3.0 / GPL-3.0**）。音枢严格遵守清洁室（clean-room）许可边界：**零复制任何 Coda 源码、Swift/JS 逻辑、PNG 图标或依赖**，仅提取公开协议端点、字段映射与产品能力清单，100% 以音枢原创 TypeScript + Swift/Kotlin + Ionicons 实现：

- **波点音乐接入（原创 `src/providers/bodian.ts` + `src/ui/BodianDiscoverSection.tsx`）**：仅参考 `bd-api.kuwo.cn` / `mlyric.kuwo.cn` 端点语义与 `kuwotest` MD5 签名结构，自写二维码生成与轮询状态机、本机钥匙串凭据隔离、`精选 / 榜单 / 歌单` 目录与 7 项账号快捷能力（`潮趣日推`、`私人FM`、`我喜欢`、`个人歌单`、`最近播放`、`收藏专辑`、`关注歌手`）、`checkRight` 状态 3/7 试听拒绝与 `[kuwo:NN]` 八进制逐字歌词解码。
- **账号自身权限优先播放（原创 `src/providers/accountPlaybackResolver.ts`）**：新增 `preferAccountPlayback`（默认开启）配置项，播放前优先尝试已登录平台账号官方完整播放权限（网易云 `/weapi/song/enhance/player/url/v1`、QQ `vkey.GetVkeyServer.CgiGetVkey`、酷狗 `/v5/url`、波点 `checkRight + audioUrl`、汽水 `/luna/pc/track_v2`），严格拒绝 30 秒试听 / `freeTrialInfo` / `is_try` / 加密 `spade_a` 流，无权限或失败时自动回退音枢自定义 LX 音源。
- **汽水音乐登录方式对比（取其精华，弃其糟粕）**：
  - 坚决**不采纳**漫途音乐车机版登录（车机版与 PC 版会员及曲库权益不互通），也**严禁接入** Coda 中将用户 Cookie 经明文 HTTP 发送至第三方未托管签名服务（`http://103.236.75.83:8899/sign`）的做法，且不引入 Coda 内置的 React 17 UMD 网页包装脚本。
  - **保留并增强音枢原生官方 PC WebView 登录**（`https://music.douyin.com/qishui`，原生环境自动执行官方 `bdms.js` 与 `2046` 安全风控校验，iOS/Android 双端零第三方中转），同时吸纳 Coda 对官方 PC 端 Cookie 字段（补充 `ssid_ucp_v1`、`session_tlb_tag`、`passport_csrf_token_default`）及官方直连端点（`/luna/pc/me`、`/luna/pc/me/playlist`、`/luna/pc/me/recently-played-media`、`/luna/pc/discover`、`/luna/pc/charts/{id}`）的字段事实，并在保留音枢原有汽水发现页 UI 框架的基础上集成 **48 种听歌模式**（3 大核心默认模式 + 45 种场景/情绪/曲风模式），点击模式即直接切换并播放。

## 2026-11-05 网易云平台歌单创建与 2026-11-18 加歌/删歌/删除

亲读 MIT Sollin-Music-Desktop 固定 `c9d446f6ad3b7ea1aff64bd5ce290b6e7f9712a8` 的 `neteaseAuth.ts` `createPlaylist`，采用 `/api/playlist/create` 的 `name/privacy/type` 与响应字段事实；自写账号/会话绑定、单次创建、目录回读、取消与状态机，未复制运行时、UI、依赖或私有逻辑。平台加歌/删歌在 2026-11-18 接入：采用 `updatePlaylistTracks` 的 `/api/playlist/manipulate/tracks` `op: add/del` 参数事实和 `/v6/playlist/detail` 的 `trackIds/trackCount/creator.userId` 字段事实，自写创建者核对、先读后单写、回读确认、重复成员处理、取消和幂等状态机。同日平台歌单删除采用固定参考的 `/api/playlist/remove` 与单 ID `ids` 事实，自写账号/`creator.userId` 绑定、目录回读、单写和确认缺席；同参考的重命名会通过 eAPI batch 同时写描述、标签和名称，因此音枢继续关闭该入口。匿名核验只证明端点需要登录，真实账号和跨设备效果未验。见[创建回执](2026-11-05-netease-platform-playlist-create-report.md)、[加歌回执](2026-11-18-netease-playlist-track-add-report.md)、[删歌回执](2026-11-18-netease-playlist-track-remove-report.md)与[平台删除回执](2026-11-18-netease-platform-playlist-delete-report.md)。

## 2026-11-05 网易云平台收藏

亲读 MIT Sollin-Music-Desktop 固定 `c9d446f6ad3b7ea1aff64bd5ce290b6e7f9712a8` 的 `neteaseAuth.ts` 中 `likeSong`/`getLikelist`，以及 NeteaseCloudMusicApi 固定 `984cc021b8598cf94c22134f32a8426887fb2de7` 的 `song_like`/`song_like_check`；仅采用端点和参数事实。音枢自写账号绑定、先读后单次写入、回读确认、取消竞态及19位ID不透明处理，没有复制运行时、UI、依赖或私有逻辑。五参考既有实现、维护、Android与许可边界保留；匿名核验只证明端点存在与鉴权要求，真实账号写入及跨设备效果仍未验收。见[回执](2026-11-05-netease-platform-favorite-report.md)。

## 2026-11-05 酷狗平台写入边界

复核 Q-music Android `5db858f`、Sollin-Music-Desktop `c9d446f` 与 MakcRe/KuGouMusicApi `7ac64e1`：前者只支持目录/曲目读取，Sollin桌面收藏为本地或网易云路径，KuGouMusicApi提供向显式listid加歌及建单参数但没有可靠“我喜欢”身份。未新增代码采纳、依赖或Sollin结论；协议缺口见[边界](2026-11-05-kugou-platform-write-boundary.md)。

## 2026-11-04 网易新碟公开目录

五参考既有实现、维护、Android与许可边界保留；本批不声称重新审查其全部目录模块。额外亲读MIT Sollin-Music-Desktop固定c9d446f6ad3b7ea1aff64bd5ce290b6e7f9712a8的neteaseAuth.ts/getNewAlbums，仅采用官方`/api/album/new`与分页参数事实，自写匿名HTTPS、严格总数/身份/取消与正式导航。未复制运行时、素材、依赖、原生补丁或商业逻辑；不推断Sollin私有HTTP。见[回执](2026-11-04-new-albums-report.md)。

## 2026-11-03 咪咕艺术家专辑与数字资源

独立核验官网公开模块、匿名艺术家目录及普通/数字专辑资料和曲目，采用协议字段事实，原创类型化目录ID、固定分页、完整性/取消/旧ID兼容与公开范围提示；不复制官网实现、素材、依赖或登录/购买逻辑。五参考既有职责/维护/Android/许可比较保持，无新增第三方实现采纳或Sollin结论。见[回执](2026-11-03-migu-artist-albums-report.md)。

## 2026-11-03 咪咕艺术家歌曲目录

本批独立读取咪咕官网公开模块与匿名ID目录，采用固定50条分页、歌曲/歌手ID与版权字段的协议事实；原创HTTPS重分页、身份/续页/取消保护，不复制官网实现、资源、依赖或登录逻辑。五参考既有实现/维护/Android/许可边界保持，无新增第三方实现采纳或Sollin结论。见[来源与验证](2026-11-03-migu-artist-songs-report.md)。

## 2026-11-02 酷我公开评论回复协议核验

本批只亲读酷我官方公开 Web/H5 bundle和匿名根列表响应，没有采纳新的第三方实现、依赖、资源或原生补丁；既有 Q-music Android 酷我 provider 的固定提交、Apache-2.0 与 Nshpiter/LX 归属保持不变。官方公开模块只支持根评论与单条预览，不能据 bridge 名称或单一响应推断完整回复协议，因此不新增代码采纳项，也不把协议缺口归因于 Sollin。核验与来源哈希见[脱敏回执](2026-11-02_kuwo-comment-replies-protocol-report.md)。

## 2026-11-01 批次1补缺：歌曲公开分享

共享歌曲菜单与播放器统一系统分享，五平台按公开ID白名单生成详情链接；本机/私人来源只分享可见名称，排除账号/路径/播放URL/认证元数据。修正系统分享期间播放器菜单底层按钮仍可触发的问题。885检查、最终D实源专项1/0（153.968秒）、8PNG同源ready/亲看；两入口实际caption含正确网易名称/链接，外侧取消回原菜单/暂停歌曲，最终Shape重启暂停、全部偏好/下载记录/4份音频保持。见[回执](2026-11-01_song-share-report.md)。

复用E-1278→F-081→P-078可见入口证据，原生路由/APK gate/--review及395E/101F/99P严格review保持，无新增Sollin采集或口令/内部接口结论。A/B/C失败与修正过程保留。五平台链接构造不等于其余平台原生/外部网页通过；私有来源UI、错误/竞态矩阵、Android/实体机/签名/动效及原F/J继续。用户无专用账号，继续独立能力，不重复请求。

## 2026-11-01 相似页控制与随机模式一致性

相似页播放全部/定位/逐行加入队列/随机补真实验收；修正相似与发现随机动作同时退出单曲循环，避免界面随机而曲终仍单曲。880检查、实源专项1/0（288.307秒）、12PNG同源ready/亲看；home 2:59/3:02继续后切Dance Monkey/PCM，队列4/5随机。最终模式/偏好、4个已有音频及下载记录保持，原Shape暂停恢复。见[回执](2026-11-01_similar-controls-report.md)。

原生路由、APK gate/--review和395E/101F/99P严格review保持，无新增Sollin采集。旧A/B源码副本已字节不变改为文本扩展并更新索引/回执，避免参与tsc；无原始证据删除。其他平台/真实空错取消矩阵、发现随机独立回归、实体机/签名/动效及原F/J继续；授权态按用户暂无专用账号保持待验。

## 2026-11-01 批次3：网易相似歌曲纵向接线

共享歌曲菜单/播放器更多加入网易公开相似推荐，读取/刷新/推荐内搜索与选曲均走正式组件；选曲沿playTracks/LX替换权威队列并解锁。880检查、最终B真实源专项1/0（205.594秒）、9PNG同源ready/亲看；只读保留原Shape暂停，明确选择home后30首锁队列→5首/恢复编辑，NativePCM/进度及重启暂停保持。全部偏好/下载记录/4个已有公开音频保持。见[回执](2026-11-01_similar-songs-report.md)。

其他平台/真实空错取消矩阵、播放全部/随机/定位/更多逐项交互、实体机/签名/动效及原F/J继续；不报全部相似能力完成。原生路由、APK gate/--review及395E/101F/99P严格review保持，无新增Sollin采集；A测试文本多匹配失败留档未计通过。无专用账号仍按用户决定保留授权态待验。

## 2026-11-01 播放器三处下载入口

播放器正文、更多菜单、队列面板已复用单次音质/真实检测/任务回执，保留各自返回路径和原Track目标。873检查、最终C实源专项1/0（202.696秒）、11PNG同源ready/亲看；新文件实际约320kbps并完整解码，全部偏好及原Shape/Perfect保持。整轮明确播放操作改变queue.v1，不报整轮队列哈希不变。见[回执](2026-11-01_player-download-choice-report.md)。

原生路由、APK gate/--review及395E/101F/99P严格review保持，无新增Sollin采集；本机过期工具索引已只检测刷新并保留核验隔离注册。A/B测试定位失败留档，未计通过。全布局/来源/错误竞态、实体机/签名/动效及原F/J继续；无专用账号按用户决定保留授权态待验，不重复请求。前两阶段云端c627b1a/160cfc4均已成功，本轮新候选须另核对CI。

## 2026-10-30 单次下载音质：共享菜单链路

共享在线歌曲菜单加入本次音质选择/真实解析检测，任务持久化首选并在重启/重试保持；全局默认、播放匹配和权威队列保持。873检查、实源专项1/0（204.845秒）、11PNG同源ready/亲看，实际文件由系统读得约320/128kbps并完整解码。见[回执](2026-10-30_song-download-quality-choice-report.md)。播放器独立保存入口下一继续，未记全部下载入口/平台/错误矩阵完成；实体机/签名和原F/J继续。无新增Sollin采集，395E/101F/99P严格review保持；用户无专用账号，不重复请求。

## 2026-10-30 批次1/6补缺：歌曲下载提交入口

共享歌曲菜单加入下载；搜索/发现批量提交落盘后立即调度，逐项显示受理/已有/未受理，并展示真实任务、本批优先及准确未完成统计。866检查、最终F实源专项1/0（167.356秒）、7PNG同源ready/亲看；新增两公开目录项实际文件完整解码通过，原权威队列及两原音频保持。见[回执](2026-10-30_song-download-entry-report.md)。单次音质抽屉、全来源/入口/错误矩阵、实体机/签名及原F/J仍继续；不记全部下载完成。用户无专用账号，继续独立能力，不重复请求。

上一提交云端40909252530为checks成功、iOS21/1（字体/唱臂停靠几何），未报云端全过。既有395E/101F/99P严格review保持，无新增Sollin采集。旧成功结果包轮换后的可取性见[保留回执](2026-10-30_build-retention.md)。

## 2026-10-30 咪咕匹配建议适配

五固定HEAD复核不变；本批仅组合自有OnlineProvider的既有匿名公开歌曲协议，未引入第三方新实现/依赖/原生补丁。源词为真实元数据标题/艺术家、页面明确匹配来源，旧咪咕联想跳首页仍不采用；原Apache/LX及五参考维护/Android边界不变，不推断Sollin后端，不声称专用官方联想服务已验。实际请求、两项真实UI与未验矩阵见[回执](2026-10-30_migu-matching-report.md)。

## 2026-10-29 公开热搜与输入联想

五固定HEAD复核；Q-1515十个hotSearch/tipSearch模块全文与kg/util.js签名段定向阅读，连同LICENSE共12文件匹配固定对象。Apache/LX归属保留，原创匿名HTTPS、结构/去重、取消协调与正式UI；不复制静态标识、依赖或原生补丁。网易热搜独立核验替代官方路由、QQ采用新HotkeyService，酷狗生成临时mid，咪咕旧联想跳首页不采纳。wtf旧咪咕路由、Cy腾讯与悦音/Wayferar既有职责边界区分，不冒称全项目新模块审查；未推断Sollin接口。9项真实能力与未验矩阵见[回执](2026-10-29_search-assistance-report.md)。

## 2026-10-29 网易视频目录与来源边界

五固定HEAD已复核；采用已许可MIT镜像32531f1331fe9db7af8e7def33b4702e59275bfe的mv_sublist.js只读请求参数，Binaryify归属/许可保留。另看固定f4ed2c7的NeteasePotPlayer公开字段线索，该仓库未声明许可，不采用其实现/依赖/资产；只记录协议字段事实，不将它或MIT接口称为Sollin实现。共用保护/UI为音枢原创，授权结构仍未实服务验收，见[回执](2026-10-29_netease-account-mvs-report.md)。

## 2026-10-29 网易远端收藏专辑只读协议

五固定HEAD/既有许可与维护边界复核，本批定向检索没有把它们虚称为远端专辑协议来源。额外亲读公开镜像IcyBlue17/NeteaseCloudMusicApiVercel固定32531f1331fe9db7af8e7def33b4702e59275bfe的module/album_sublist.js及LICENSE，MIT / Binaryify 2013-2022，许可和NOTICE保留。仅采用官方只读地址与分页字段，自写账号/取消/完整性/界面，不运行服务器、不采代理/凭据/依赖，也不推断Sollin后端；实际授权结构和服务仍需验收。见[来源与结果](2026-10-29_netease-account-albums-report.md)。

## 2026-10-29 本机目录采纳边界

五参考HEAD再次核对，与下文固定提交相同。本批catalogFavorites模型、存储与UI自行实现，复用既有provider及已记录许可/维护边界，没有新增参考代码、依赖、原生补丁、商业业务或令牌。MV本机保存为音枢能力，不归因于Sollin；参考接口仍不作为Sollin实现证据。见[回执](2026-10-29_catalog-favorites-report.md)。

## 2026-10-29 MV公开目录与浏览边界

五固定HEAD及既有许可/维护/Android边界复核；新增亲读Q-1515固定547ccfe的kw/musicSearch.js前95行，定向检索未发现专用MV模块，不冒称五参考新增MV实现审查。原创VideoProvider复用已有归属的公开搜索/签名适配，真实核验五目录与四官方页面；不复制静态设备标识、HTTP回退、运行时、原生补丁或私人材料，不推断Sollin后端。酷我歌曲时长不冒充MV时长，咪咕旧路由跳首页不采纳为详情。Apache/LX/lyswhut归属保留；见[回执](2026-10-29_mv-search-report.md)。

## 2026-10-29 艺术家搜索与目录

五固定HEAD复核；本批新增亲读Q-1515固定547ccfe的kg/singer.js及LICENSE并逐字节匹配，沿用已有归属的公开搜索/签名适配。其专辑方法误用singer/song，音枢自行核验singer/album；QQ新版歌曲模块同样以真实响应核验，不移植参考错误、运行时或依赖。其余四项目维持下方既有实现/维护/Android/许可边界，不冒称新增核对其艺术家模块。Apache/LX/lyswhut归属保留；不推断Sollin后端。实际可用性与未验项见[回执](2026-10-29_artist-search-report.md)。

## 2026-10-29 专辑搜索与详情契约

五固定HEAD核对；Q-1515的kw/kg/mg album.js和LICENSE逐字节匹配，采用公开字段/详情契约，原创HTTPS与严格完整性、媒体映射及元信息。wtf同类职责、悦音歌曲入口、Cy歌单模块及自有Wayferar原边界交叉区分，不把它们冒称完整五平台专辑实现；不复制HTTP回退、静态设备标识、依赖/原生补丁或商业逻辑。Apache/LX/lyswhut归属保留，不推断Sollin后端。来源、真实可用性和维护边界见[回执](2026-10-29_album-search-report.md)。

## 2026-10-29 五平台公开歌单搜索

五固定HEAD复核；Q-1515五songList.js与LICENSE逐字节匹配固定对象，采用公开搜索/分页字段，原创HTTPS、无执行酷我解析与取消/重试协调器。悦音歌曲搜索职责、wtf独立歌单聚合、Cy腾讯歌单搜索交叉核对；不采用错误伪空态、旧HTTP、递归重试或参考运行时。自有Wayferar既有许可/产品边界保留，不采未跟踪恢复代码。Apache/LX/lyswhut归属保留；不推断Sollin后端，不复制依赖/原生补丁/凭据。详细来源、维护与未验矩阵见[回执](2026-10-29_playlist-search-report.md)。

## 2026-10-28 批次8：QQ微信电脑配对

固定Q-music Android 5db858f新增9个文件核对，accountTransfer/qqImportedSession/qqCredentials与原生线协议适配到原创iOS URLSession/CryptoKit/AVFoundation和确认状态机；Apache/Nshpiter/LX归属保留，无Android桥/依赖/桌面商业逻辑移植，不推断Sollin使用相同后端。真实对端/授权/签名未验。

见[实施回执](2026-10-28_qq-computer-pairing-report.md)。

## 2026-10-28 批次8：酷狗二维码照片与同机切换

正式酷狗QR页新增用户主动保存到照片，仅请求addOnly；成功保存后可在原期限内切换酷狗，后台停止新轮询、在途结果等前台处理，离开账号页仍取消。764检查、最终真实音频允许/拒绝专项各1/0（77.707/74.624秒），13PNG ready/亲看，实际照片新增1/拒绝新增0；无照片读取权限。真实同机酷狗扫码确认、账号保存及实体机/签名仍未验，不报F30完成。见[回执](2026-10-28_kugou-qr-photo-report.md)。参考固定Q-music同机说明/归属已核对；自写PhotoKit，不复制Android权限/依赖，不新增Sollin采集，其他全范围继续。

## 2026-10-28 酷狗账号歌单参考

Q-music Android固定5db858f32695d10c5e9ef0f7037d586aef6a8c4b的playlists/kugouApi/kugou/kg-songList及说明/三归属文件共8份逐字节匹配Git对象。仅只读签名/分页/公开详情契约，自写完整性/归属与副本事务；不复制NativeModules存储、依赖、同步或远端写操作。Apache-2.0/Nshpiter/LX与MakcRe MIT归属保留；不推断Sollin接口。见[回执](2026-10-28_kugou-account-playlist-report.md)。

## 2026-10-28 QQ账号歌单参考

固定Q-music Android 5db858f32695d10c5e9ef0f7037d586aef6a8c4b的playlists/requests/cookies/qqCredentials/tx-songList及说明/三归属文件，共9份与Git对象逐字节一致。采用只读目录/详情和QQ身份字段契约，自写完整性检查及本机副本；不复制Android依赖、平台写入或同步。Apache-2.0、Nshpiter/LX归属保留，不推断Sollin接口；验证与维护边界见[回执](2026-10-28_qq-account-playlist-report.md)。

## 2026-10-28 网易云账号歌单协议

固定Q-music Android 5db858f32695d10c5e9ef0f7037d586aef6a8c4b的playlists/requests/netease/wy-songList及说明和三许可文件共8份与Git对象逐字节一致。仅借鉴只读分页、ID完整性及权限对应；自写账号对象/请求代次、预览与设备复制事务，不复制参考同步/收藏写入、Android依赖或桥接。Apache-2.0、Nshpiter/LX归属保留；不推断Sollin接口。真实授权目录/复制与其他平台未验，见[实施回执](2026-10-28_netease-account-playlist-report.md)。

## 2026-10-28 QQ日推独立官方页面

固定Q-music 5db858f的十个来源/归属文件逐字节核对，采用Skills固定页面/桌面UA/qmk格式与独立校验语义，原创原生主文档读取/导航代次/Cookie身份及期望对象写入保护。未复制RN消息桥、Android补丁、依赖或私人令牌，Apache/Nshpiter/LX保留；不推断Sollin后端。见[回执](2026-10-28_qq-daily-authorization-report.md)。

## 2026-10-28 QQ雷达/独立日推读取

固定Q-music 5db858f的daily/requests/qqCredentials/cookies/dailyAuthorization与说明及三许可归属文件共九份逐字节核对。只采用协议字段/状态语义，原创HTTPS/账号隔离/严格详情，保留Apache/Nshpiter/LX；独立授权页仍未接入，不推断Sollin接口。见[回执](2026-10-28_qq-radar-report.md)。

## 2026-10-28 酷狗日推协议适配

追加核对固定Q-music 5db858f的kugouApi/daily/kg-songList及账号说明、LICENSE/NOTICE/MODIFICATIONS七文件，与固定对象逐字节一致。仅采纳官方请求/签名字段、详情匹配与保序语义，原创HTTPS客户端和账号隔离，Apache/Nshpiter/LX及MakcRe MIT保持；实际公开详情已返回，不代表授权日推，亦不推断Sollin接口。见[回执](2026-10-28_kugou-daily-report.md)。

## 2026-10-28 酷狗官方二维码来源复核

采用用户指定的Q-music Android固定5db858f32695d10c5e9ef0f7037d586aef6a8c4b，kugouApi/账号说明及LICENSE/NOTICE/MODIFICATIONS五文件与固定对象一致。只采纳官方二维码协议字段/签名，音枢自写有界客户端、取消与Keychain流程，不导入Android桥接、依赖、个人数据或其他商业业务；保留Apache/Nshpiter/LX及MakcRe MIT。实际匿名创建/等待与正常UI生命周期已验；不推断Sollin后端，完整授权仍未通过。见[回执](2026-10-28_kugou-qr-login-report.md)。

## 2026-10-28 QQ 网页账号来源复核

按用户指定的 Q-music Android 例外推进 F30，区别于 Q-1515：固定 5db858f32695d10c5e9ef0f7037d586aef6a8c4b，9个许可/来源文件与固定提交逐字节一致。采用公开 OAuth 起点、音乐身份/Cookie 与资料/音乐接口字段，原创 iOS WebKit、state 验证及 TypeScript 适配，不搬运 Android 桥接、配对/原生补丁、依赖或私有令牌。Apache/NOTICE 已保留于第三方说明。实际仅验匿名表单与取消路径；不推断 Sollin 后端，不把源码调用链记作真实账号授权通过。详见[参考边界](Q_MUSIC_ANDROID_REFERENCE.md)和[回执](2026-10-28_qq-web-login-report.md)。

## 2026-10-24 真实公开搜索缺封面修复

五固定HEAD再核对未变（joy d6f1af7、Q547ccfe、wtf6624ab5、Cybf0d469、自有8e47cdc）。沿决策0028的封面职责、许可与Android边界；本批新增核对悦音 wy.ts:78–105 的公开song/detail精确ID和al.picUrl，Q/wtf的wy/index.js:26、musicInfo.js:6为独立weapi路径。不复制加密/客户端或源码；音枢原创OnlineProvider.artwork与CoverService可选回调，保留本地/私人媒体边界、四并发、取消与清理代次。TS可共享未来Android；ImageIO缓存/原生歌词绘制仍需Android对应实现。参考工程的根许可不覆盖其第三方依赖，未引入依赖或资源。真实验证与尚未通过的边界见[本批回执](implementation-shared-song-actions-2026-10-24.md)，不以此声称Sollin使用相同API。

## 2026-10-20 Mineradio / AMLL / Youmi 补充参考

用户指定三仓已在Windows独立检出并固定：Mineradio-paused `d43de565acabfdc1a9c9820a27e81a98ccbebcef`、applemusic-like-lyrics `ca0f41d67882d936c0365ffd99c16841ea2fa39d`、7DaysMax/Youmi-Music-IOS `152567b3c4a337c9c5bee06bb7f40ebaa49d40c2`。与音枢e72827d的21项源码/符号/行号、现有能力、候选落点、Android与维护/许可/验收边界见[具体比较](MINERADIO_AMLL_YOUMI_REFERENCE_REVIEW.md)。仅行为与契约研究，未复制GPL/AGPL或未明许可的代码/资产；不因项目有能力就扩范围或改变既定视觉目标。

## 2026-10-19 Beans-Music 补充参考

用户指定 Beans-Music 已同步至相邻 Windows 目录，固定 main / `f9881318caf774129205c3160510ef0dfa318adc`。与音枢 `d2d24e2` 的15项具体比较、双方源码/符号/行号、适配建议、许可和验收边界见 [BEANS_MUSIC_REFERENCE_REVIEW.md](BEANS_MUSIC_REFERENCE_REVIEW.md)。优先补账号provider行为，不替换现有播放/宿主/存储架构或Sollin视觉目标；报告不是产品采纳或完成记录。

## 2026-10-19 写真主体与操作区比较

五固定HEAD实核，逐一亲读图片/容器/歌词/异步边界；实现、维护、Android、许可和验收逐项见[0072](decisions/0072-photo-lyrics-composition.md)。不复制代码/资产/依赖/原生补丁，静态E041经严格review后原创适配，实际App验收中。

## 2026-10-18 AM 正文与完整封面

五固定HEAD逐一核对并亲读封面/歌词容器与当前行职责；实现、维护、Android、许可与原创取舍见[0071](decisions/0071-am-body-and-artwork.md)。采纳限E040门禁后三态正文及E039截图视觉，无代码/资产/依赖移植；实际App验收中。

## 2026-10-18 用户截图与完整封面构图

本轮亲读五固定参考的封面同宽高/窗口边界、native旋转、实际播放意图与可见性门控；按[0070](decisions/0070-player-square-composition.md)记录实现、维护、Android、许可和验收，未复制代码或资产。主要结构依据原IPA E013/E037/E038，用户31图仅补视觉，不扩大私有服务/商业逻辑许可。

## 2026-10-18 黑胶主轴方向与配重

按本轮五固定HEAD/核心源码比较继续0068，均无本次机械方向/配重实现；E038门禁后原创采纳，维护/Android/许可边界见[0069](decisions/0069-vinyl-primary-axis.md)。无代码、资产、依赖或补丁移植；实际App验收另记。

## 2026-10-18 黑胶分层几何比较

五固定HEAD已逐一实核并亲读旋转/封面/播放意图/附着可见职责；无可移植完整唱盘几何，按门禁后的E036/E037原创分层布局。实现、维护、Android与许可逐项见[0068](decisions/0068-vinyl-layered-geometry.md)，无代码/资源/依赖/补丁复制；实际App验收另记。

## 2026-10-18 黑胶双动效与相位

五固定HEAD逐一实核，亲读悦音原生旋转、Q/wtf静态封面/常亮、Cy实际播放与意图区分、自有Wayferar附着/可见/动画缩放职责；实现/维护/Android/许可逐项见[0066](decisions/0066-vinyl-independent-motion.md)。没有完整参考唱针实现可移植，音枢依据门禁后的E034/E035有限证据原创实现，未复制源码/资源/依赖或原生补丁；实际App验证进行中。

## 2026-10-18 评论容器与固定头比较

本批重新核对五参考固定HEAD并亲读评论状态/标题/列表或构建边界，具体来源、维护/许可/Android取舍见[0063](decisions/0063-comments-sheet.md)；Sollin IPA E033经reverse-skill采纳前strict review，报告见[评论静态报告](2026-10-18_reverse-sollin-comments-report.md)。原创实现原生Sheet/固定头/虚拟分区，不移植网络SDK/参考源码/资源/依赖。

## 2026-10-18 经典滚动视口安全区

[0062](decisions/0062-classic-player-scroll-safe-area.md)记录五固定HEAD实核、亲读的安全区职责与逐项维护/Android/许可取舍。本批为音枢实际截图确认的本地缺陷修复，不移植参考功能或声称Sollin具体insets已恢复；使用既有safe-area-context约束经典滚动视口，背景、播放和队列保持。375业务/类型通过，正式App旋转/滚动几何和原背景回归仍待终态。

## 2026-10-18 平台登录与每日推荐参考调整（用户明确补充）

QQ、酷狗、网易云三平台登录与每日推荐改以 [Nshpiter/Q-music](https://github.com/Nshpiter/Q-music) 的 **android 分支**为实现参考，不再要求先逆向 Sollin 的这部分后端。酷我、咪咕的登录与每日推荐不进入该批范围，既有五平台搜索/公开数据能力继续保留。参考源码必须固定提交、核对文件级许可与认证/日推调用链，再适配音枢 provider、iOS 网络/登录呈现及 Keychain；不整包复制 Android 工程或凭据存储。登录、日推、个人歌单/收藏及 FM 分别验收，不因找到源码即记完成。其他 Sollin IPA/APK 分析、UI/交互对齐仍完整执行 reverse-skill 门禁；先已有UI/交互、后新增功能顺序不变。评论请求、分页与数据解析也可参考该安卓源码；评论UI、弹层、层级和交互继续按Sollin IPA优先/截图补充并执行reverse-skill，不照搬Q-music界面。源码核对与后续接入证据见 [Q-music安卓接入记录](Q_MUSIC_ANDROID_REFERENCE.md)。

## 2026-10-18 全屏呈现与背景拥有关系

[0060](decisions/0060-presentation-background-ownership.md)按E024限定路由/活动证据继续0052。重新核对五固定HEAD并亲读：悦音局部active清理、Q/wtf图片children分层、Cy URI/active与LRU、自有Wayferar home图层/前景；没有现成层级拥有算法，音枢原创实例内注册表和Context。保留根MIT/README、Q/wtf Apache2及文件MetaMIT、Cy Apache2/RNTP独立许可、自有/反编译/第三方边界；未复制代码/资源/依赖/补丁。TS状态可共享，Android Modal关闭回调和原生动画需独立适配。375业务/类型通过，App呈现恢复/完整回归待实际结果，不宣称能耗或参考运行。

## 2026-10-18 HSL/双色配色采纳前比较

亲读五固定HEAD：悦音d6f1af7的theme.ts9–33只提供模式缓存/延时保存；Q547ccfe与wtf6624ab5的ImageBackground.tsx52–104提供图片/内容分层与旧RN尺寸修补；Cybf0d469的usePlayerBackground.tsx20–122提供iOS background而非primary、相对亮度上限、URI/active拒绝迟到及50LRU；自有Wayferar8e47cdc的HomeCardTheme.java44–87区分home图层恢复和文字/控制前景。均没有本批HSL/双色/主题覆盖算法，不以这些参考替代Sollin门禁后E026/E027/E028/E030/E032证据。

下一原创实施将原始色板送入有界原生场景，HSL软化/字节量化后供贴图与双色基底，主题覆盖层置于两场混合外；现有语义前景映射保持独立，安全三色和额外.42不能当完整对齐。维护上不引入旧RN/RNTP补丁、全局事件或新依赖。TS身份/活动契约可共享Android，CALayer/CGImage需Android独立实现；不宣称双端已交付。

许可沿已核边界：悦音根MIT及README限制，Q/wtf根Apache2且该文件Meta MIT头，Cy根Apache2/RNTP另许可，Wayferar自有/反编译/第三方各自边界。只做结构/职责对照，不复制源代码、图片、依赖或原生补丁。当前仅静态证据ready，下一实际颜色/像素/明暗主题/生命周期与异步回归通过后才采纳。

## 2026-10-18 全场旋转采纳比较

[0056](decisions/0056-seeded-ambient-rotation.md)再次亲读五参考固定HEAD：悦音模式缓存，Q/wtf图片/内容分层，Cy URI/active/50LRU，自有Wayferar home图层与前景职责。均不提供本次随机旋转；实现/维护/Android/逐文件许可取舍已记录，无源码/资源/依赖/原生补丁移植。算法依据门禁后的Sollin E027/E028/E031有限证据，Nexus原生实现和实际App独立验收。

## 2026-10-18 原生四场柔光设计

[0054](decisions/0054-native-ambient-soft-lights.md)已逐一复核五参考固定HEAD并亲读主题模式、图片分层、平台主色/亮度/URI隔离及home图层恢复；实现、维护、Android和许可分别记录。E026/E027严格review与原始字节重放后，音枢仅原创采纳144径向贴图和四场有限数学，采用自身锚点/随机/有界颜色策略；不复制AOT、缺失字段、参考渲染器/依赖或原生补丁。原生数值/栅格专项、完整native和366业务/类型通过，最终图层版正式App354.349秒通过，含实际像素运动/停止、PCM、播放中开关及清理；清洁IPA/对应iOS27继续，不计完整对齐。

## 2026-10-18 三色背景比较

[0053](decisions/0053-three-color-flow-palette.md)重核五参考固定HEAD与主题/图片分层/URI活动隔离/有界缓存：悦音主题缓存、Q/wtf图片层、Cy原生主色与50项LRU、自有Wayferar home-only恢复均不等于本次HSV三色算法；维护、Android和许可逐项记录。算法来自门禁后的Sollin离线E025有限证据，音枢原生/TS原创实现，无参考代码/依赖/资源移植。366业务/类型、完整native及正式背景App329.540秒/两页真实三色像素与PCM/重启/前后台/清理通过，截图已亲看；清洁归档/云端另验。

## 2026-10-18 背景可见性比较

[0052](decisions/0052-background-visible-owner.md)逐一重核五个固定HEAD，亲读悦音MiniPlayer显隐/异步清理、Q/wtf图片分层、Cy URI/active/有界缓存及自有Wayferar home-only图层恢复；分别记录维护、Android和许可。音枢仅原创增加全屏呈现状态及隐藏图层移除，无参考源码/依赖/资源/原生补丁移植。Sollin E024有限静态边界与完整运行未知保持。

## 2026-10-18 分页与刷新恢复比较

[0051](decisions/0051-discovery-pager-recovery-validation.md)重新核对五参考固定HEAD与刷新/缓存/失败路径：两LX分支刷新page1/缓存绕过及失败clear、CyMusic固定榜单后本地slice、悦音本地reducer、自有Wayferar的Android文档边界分开。保留音枢成功后替换/失败保留/同页重试，不复制参考全局缓存或依赖；实现、维护、Android、许可和验收分别记录。Sollin E023仅支持静态调用边界，不把合成App回归当作参考运行。

## 2026-10-18 完整公开歌单读取保护

按[0050](decisions/0050-complete-playlist-count-validation.md)仅修音枢原创数量/取消边界，保留重复项和原始顺序；reverse-skill E022静态边界与参考协议未恢复限制保持。359业务/类型、App完整发现125.372秒零失败/跳过及截图通过；5项失败基线留存。清洁归档/云端/真实服务/签名/手机另验，完整A/F/J范围保持。

## 2026-10-18 发现完整读取的导航取消（本地通过）

reverse-skill新路由R2/mobile-reverse，既有离线scope/case-guard及E022→F021→P021严格review保持；采纳前39事件，验收后22E/21F/21P、8WI/40事件零错误/警告。五参考固定HEAD/生命周期/维护/Android/许可与边界见[决策0049](decisions/0049-discovery-read-navigation-cancellation.md)；不把参考静态loadAll名称解释为完整取消语义。

音枢原问题是完整读取abort后旧finally保留importing，返回再入详情时导入入口一直禁用。服务器hold/release屏障确认held=1，旧代码1792268341340在22.380秒精确失败于入口未恢复；仅在上下文变化复位局部读取状态/旧提示，保留Abort/迟到guard。352业务/类型通过，最终1792268529189完整发现专项114.383秒通过、零失败/跳过，包含重入/重新读取预览并取消/无迟到确认和原收藏/重复歌单项/两种Sheet归属/清理；截图已亲看。3列表/5详情为本机合成服务，不计真实provider；无新原生后端/依赖，清洁归档/push/对应iOS27继续。并行跟进AM2云端离线测试可见性失败，详见最新构建回执；全部A/F/J、真实服务/签名/手机保留。

## 2026-10-18 播放历史本机日期分隔（本地通过）

reverse-skill E022→F021→P021采纳前strict review22E/21F/21P、8WI/38事件零错误/警告，2033原始指令/15BL/5分配头及池偏移已独立核对。五参考固定HEAD/维护/Android/许可与原创取舍见[决策0048](decisions/0048-history-calendar-sections.md)。仅现有最近播放增加本机日历日期标题，不排序或改变歌曲索引/身份/前20项加载更多及唯一播放入口；无效日期回退，epoch0有效，不把未知参考时区/文案当作已还原。

352业务/类型检查通过，含UTC/上海/纽约午夜/跨年/闰日及夏令时跳时与重复时刻。正式入口SourceUITests-1792267559956的实际Navidrome合成播放/PCM/八布局/歌词/统计/mini/凭据清理260.169秒通过，零失败/跳过；新增日期标题可达与重启保持断言通过，日期/时间轴/歌曲截图已亲看。鉴权8次成功、0失败，无新stream请求，使用既有临时音频缓存，不能称本次冷下载或真实个人服务。验收后strict review22E/21F/21P、8WI/39事件零错误/警告。无新原生后端/依赖，清洁归档/push/对应iOS27待；发现完整分页/参考运行、全部A/F/J与真实服务/签名/手机继续。

## 2026-10-18 EQ权威状态审查

五参考本批固定HEAD逐一核对，Q增益/有界预设/await原生apply与等待保存职责亲读；悦音/wtf/Cy限定src、Wayferar限定docs检索无equalizer/preamp匹配，不外推全仓。沿音枢原子偏好/唯一DSP，原创补启用布尔校验和独立归零/重置/旁路持久化验收，不复制0.06容差/预设/商业后端；维护/Android/许可见[0047](decisions/0047-eq-state-validation.md)。

## 2026-10-18 主题与背景设置弹层

五参考固定HEAD再次逐一核对，亲读悦音theme.ts:9–33、Q/wtf ImageBackground.tsx:52–96、Cy usePlayerBackground.tsx:20–115及自有Wayferar HomeCardTheme.java:44–87；实现/维护/Android/逐文件许可和取舍见[0046](decisions/0046-theme-background-sheet.md)。原生Sheet只组合现有原创控件，无源码/资源/依赖或原生补丁移植。Sollin采用经严格review的E020/E009有限模态边界，不移植商业或完整调色默认逻辑。

## 2026-10-18 字体角色与显示呈现比较

五固定HEAD已核对，亲读悦音LyricsView108–130、Q Basic/FontSize14–78、wtf SettingLrcFontSize18–38、Cy settingModal403–435、自有Wayferar LyricFontImport21–59和FontChoiceState8–27。逐项实现、维护/Android/许可与取舍见[0045](decisions/0045-font-display-settings-sheets.md)。复用音枢FontCatalog/PreferenceStore/SheetModal，无参考源码/资源/依赖移植；Sollin E019严格review支持有限角色/呈现采纳，完整选项/runtime未声称。

## 2026-10-18 mini／底栏模态职责复核

五个固定HEAD已核对；亲读悦音MiniPlayer42、Q TimeoutExitEditModal163/169/215、wtf QualityModal51–80、Cy settingModal403/615与自有Wayferar SourceSettings8–18/58–59。实现、维护/Android/许可及原创取舍见[0044](decisions/0044-mini-navigation-settings-sheets.md)。只采纳呈现/保存/清理职责，复用既有SheetModal和原子仓储，无新源码/资产/依赖/原生补丁。Sollin新证据E018经严格review，完整底栏/九动作/runtime未声称。

## 2026-10-17 AM2职责复核

本批五参考固定HEAD未变，亲读横竖布局/首次可见挂载、iOS pager高度、歌词容器/当前行与宽度边界；具体file:line、维护/Android/许可及不采纳项见[AM2专项报告](2026-10-17_reverse-sollin-am2-report.md)。仅准备独立AM2实施，不复制来源代码/依赖，也不将Android组件当作iOS实现或完整参考证据。

## 2026-10-17 歌词舞台比较

五个固定HEAD再次核对；本批亲读悦音LyricsView、Q/wtf Vertical/Lyric、Cy lyric/index与自有Wayferar StageLyricLayout。逐项实现、维护/Android/许可及原创取舍见[0042](decisions/0042-bounded-lyric-stage.md)。采纳职责分离与Unicode边界，复用音枢现有TextKit/歌词仓储/唯一播放控制器，无参考源码/资源/依赖移植；Sollin采用E-014/E-015受限证据，不宣称完整算法/特效/运行等价。

## 2026-10-17 声波核环形定位比较

本批亲读悦音CircleSlider（实际线性Slider）、Q/wtf ProgressBar、Cy PlayerProgressbar及自有Wayferar QishuiPlayer.smali seek/generation；固定提交和许可沿原表。预览/提交职责可参考，不复制依赖、未处理terminate、全局事件、RNTP或汽水专用后端。音枢原创圆环几何和token/duration事务，未来Android共享TS语义，触摸/无障碍各自验；逐项实现/维护/许可与证据见[0041](decisions/0041-wave-ring-seek.md)。

## 2026-10-17 播放样式选择 Sheet（本地专项通过）

reverse-skill mobile-reverse E-011→F-010→P-010严格review通过（11E/10F/10P、7工作项/17事件，零错误/警告），原始BL/池引用确认独立模态、八标签及普通setStyle→pop；只采纳选择交互。音枢设置样式改为原生pageSheet，六种真实布局、原子保存后关闭/失败保留、重开session隔离与原分类滚动保持；不冒称八布局/参考运行完成。五参考比较、维护/Android/许可和边界见[决策0040](decisions/0040-player-style-sheet.md)，脱敏[专项报告](2026-10-17_reverse-sollin-player-style-report.md)。331项业务/类型检查通过；正式App最终三项回归通过、零失败/跳过（分组96.095秒、样式最大辅助字号91.027秒、主题37.948秒），亲看样式截图。首轮大字分类行跳变已修正并保留失败；修正前Navidrome综合185.508秒通过，未混称为最终复测。清洁归档/push及对应iOS27仍待；全部其他F/J与真实服务/签名/手机范围继续。

## 2026-10-17 全局背景分支与动效边界比较

五固定HEAD已逐一复核：悦音theme.ts:1–40（MIT/README原边界）、Q/wtf ImageBackground.tsx:52–104（根Apache2.0、文件Meta MIT头）、Cy usePlayerBackground.tsx:1–122/useAppTheme.tsx（根Apache2.0、RNTP独立许可）、自有Wayferar HomeCardTheme.java:44–87（home-only，反编译/第三方边界保留）。分别参考主题状态、图片/内容分层、有界缓存/身份/语义可读性；不移植源码/依赖/原生补丁/资源，避免引入旧RN或RNTP/Expo版本与Android Activity差异。音枢原创全局/播放页动效独立与原子迁移，TS状态可共享Android，原生图片/生命周期分别验收，详见[0039](decisions/0039-independent-global-background-motion.md)。

## 2026-10-17 主题呈现复核

五参考均沿固定HEAD/许可证：悦音Library908–947为三主题选项行，Cy settingModal615–645为原生MenuView；Q/wtf Theme/IsAutoTheme13–34通过平台支持开关复用主题store；Wayferar SourceSettings8–18不提供本次iOS模态方案。音枢采用已有原生pageSheet及原子PreferenceStore，无新依赖/源码移植；Android复用契约且独立验收。Sollin采纳限E-009直接包装调用，见[0038](decisions/0038-theme-mode-sheet.md)。

## 2026-10-17 设置分组参考复核

本批五参考固定HEAD/许可沿下表，亲读悦音Library806–824、Q设置Main14–25、wtf设置Main16–36、Cy settingModal403–435和Wayferar SourceSettings8–18；仅采纳分组职责与平台过滤原则，无源码/资源/依赖移植。Sollin分类/EQ采用E-008对象归属和原始BL证据，截图34补顺序，详见[本批报告](2026-10-17_reverse-sollin-settings-objects-report.md)。TS组织可共享Android，原生音频/返回/权限/服务仍分别验收。

## 2026-10-17 用户新增硬门禁：reverse-skill

后续 Sollin IPA/APK 逆向分析及功能、UI、交互对齐**必须使用 reverse-skill**，先路由/PRIMARY、检查工具、校验离线 scope，再产生该批 Evidence→Finding→Path 并严格 review 后采纳；禁止绕过或以“已读”代替执行。包已克隆到 `/Users/ningli/WorkSpace/reverse-skill`，固定 `cab634bd855fc287f6e420c1f36fd1a6b9245960`，项目入口 `.agents/skills/reverse-skill-router`。开工运行 `node scripts/sollin-reverse-gate.mjs ipa|apk`，采纳前加 `--review`；功能证据须覆盖当前工作项，安装检查不能代替。安装/路由/两案例严格review已通过，高级反编译/动态工具缺口如实保留；当前不声称对象调用图或完整UI对齐完成。完整安装、命令、拒绝路径及工具结果见[强制工作流](REVERSE_SKILL_WORKFLOW.md)，根 AGENTS.md 同步作为接手硬约束。IPA首要、APK互补、截图辅助、音枢特有能力、许可与隐私边界不变。

# 功能参考与移植决策规则

## 通用后端能力的 Sollin 对齐边界（2026-10-17）

参考 Sollin 时比较的不只是 UI：凡属于通用音乐产品的请求、鉴权、队列、下载、缓存、完整性、后台调度和状态恢复逻辑，都要先记录 IPA/APK 的静态或动态证据，再在音枢现有 provider、播放器和数据安全边界内原创实现。三平台登录/每日推荐已按2026-10-18用户指令改用Q-music安卓源码，不再依赖Sollin后端逆向；其他推荐/FM、识曲和离线下载中依赖Sollin结论的部分仍属于此类能力；不得以一次接口成功或一个按钮存在代替逻辑证据。

逆向分析统一走项目安装的 `reverse-skill-router`，执行平台 PRIMARY、`case-init`/`case-guard`、工具索引检查和功能工作项严格 review；未形成当前功能的 Evidence→Finding→Path 时，不得把 Sollin 结论用于实现或进度宣告。Sollin 自有账号体系、用户中心、服务支持、激活/赞助及商业权益仍是排除项。

如果证据显示能力依赖 Sollin 私有云端、专用链接或不可授权服务，不复制该服务或协议。先评估本地实现、已有音乐平台 provider 和音枢本地仓储；无法替代的部分登记为待决项并暂缓，完成其他开发，进入开发收尾和真机验证前再请用户选择落地方案。

用户要求将以下项目保存在 `/Users/ningli/WorkSpace/ReferenceProject`，后续每项功能比较后再采纳。它们都是参考仓库，不作为音枢整体替换底座；没有安装这些仓库的依赖，也没有把其功能算作本项目完成。

## 固定源码基线

### Sollin Android 互补逆向样本（2026-10-17）

用户补充了本机 `/Users/ningli/WorkSpace/ReferenceProject/Sollin-60-v8a.Apk`，SHA256 为 `668f590753e5c9d79d6b8835f68ba702be6ce90f484d0af2bd721afd50fe4c7f`。该 APK 是 Flutter Android arm64 发布包，当前仅作与 Sollin iOS 2.0.0 build 60 IPA 的互补静态证据源；APK、解包产物、反编译代码和其中资源不进入仓库。

Android 证据用于交叉核对页面层级、设置分组、播放器皮肤、歌词/背景、音源与数据流程，帮助后续 Android 支持时复用可共享的 TS/协议/状态模型，并识别 iOS 与 Android 原生适配差异。当前交付边界仍为 iOS：Android 静态资产不能证明 Android 运行、后台播放、签名、真机或服务验收，也不能替代 IPA 作为 iOS 行为的首要证据；两端静态证据都不能替代音枢本地/云端 XCTest、真实服务和真机验收。

APK 的 Flutter/Dart、第三方库、品牌资源和服务调用按各自许可单独核对，不整体复制或据包内依赖宣告许可。涉及具体功能时，记录 APK/IPA 的文件、符号、资源和证据等级，再决定原创重实现、共享契约或平台专属适配。

2026-10-16新增用户提供的直接移动参考：Sollin iOS 2.0.0（60）unsigned IPA，SHA256 `c2ee2deba236ef1b9e097e1d8cdc0b816137aa57cf85d4c8e2811dae9924bc07`。已确认Flutter编译包、设备arm64、未标记FairPlay加密，以及皮肤/歌词/识曲/同步等模块字符串和可读识曲桥接；不能据此称取得源码或运行通过。移动端事实优先于桌面推测，原包/解包资产不提交，来源、许可与后续采纳规则见[IPA分析](SOLLIN_IPA_ANALYSIS.md)和[决策0033](decisions/0033-sollin-mobile-scope.md)。

Sollin IPA 只作为移动端 UI、交互、页面层级、弹窗、手势、错误反馈和设置组织的参考。完整纳入音枢对齐矩阵的是“播放与歌词、外观与界面、下载管理、数据与存储”四组设置；音枢保留自身 LX、多源择源、Navidrome、WebDAV、汽水匹配、漫途迁移、PCM/EQ、系统媒体和安全边界。Sollin 自有账号/用户中心、赞助/付费解锁、免责声明、服务支持、自推广帮助、遥测/诊断回传及其私有 API 不采纳，也不计入进度分母；网易云、QQ、酷狗等音乐平台自身账号登录继续作为 provider 能力保留，平台登录成功不自动等于歌单同步。不得复制 Flutter AOT、私有服务、品牌资源或未核验的第三方资产。

| 项目 / 本机目录 | 分支 / 提交 | 首要用途 |
| --- | --- | --- |
| 悦音 `joy-music-mobile` | master / d6f1af7f911e84babce56cd07297b44cfe46eed9 | iOS页面组织、发现/搜索provider、导入导出与主题 |
| Q-1515 `q1515-lx-music-mobile` | ios-adaptation / 547ccfe63ea5b8f734e6842c3b4c3b1225bbf39a | 完整LX模型、宿主契约、原生音频/FLAC路径 |
| wtfdelphia `wtfdelphia-lx-music-mobile` | main / 6624ab58cbd2f5bda52ab8006912d3c60dc1f847 | 模块化iOS宿主、Rust加密边界、脚本回归/维护组织 |
| CyMusic `Cymusic` | main / bf0d4694acb52973bcd594d31b3c61f655e166cb | 独立JSC与生命周期、业务队列/播放意图、文件缓存与系统媒体控制 |
| 自有车机恢复项目 `Wayferar-Music` | main / 8e47cdc701cdbb772577b2bf7abb699e285b0fa6 | 既有用户行为与兼容需求的权威参考，尤其音源/队列/歌词/备份；不编译其反编译Java或将车机功能带入iOS |

不得只看默认分支README否定fork的iOS实现，也不得未经检查切到其他分支后沿用本表证据。需要新版本时记录新提交及差异，再跑音枢自己的回归。

## 已阅读源码的初步比较

下表是源码可见事实与工程判断，**不是五个项目实机性能比较或本项目最终选型**。

| 能力 | 事实与证据 | 初步采纳方向 / 仍要验证 |
| --- | --- | --- |
| LX原生宿主 | Q的JSC/串行队列/crypto较集中于ios/LxMusicMobile/AppDelegate.mm；wtf的ios/LxMusicMobile/Modules/UserApiModule.m独立，具备generation和preload事件通道；Cy为modules/cymusic-native/ios/CyMusicUserApiRuntime.m；悦音sources/joy.ts的new Function/mock属于探测 | 优先比较wtf/Cy的模块边界，用Q和自有旧工程校验完整契约；不把悦音探测器直接当生产宿主 |
| HTTP与后台下一首 | Q/wtf的src/core/init/userApi将request/response事件接到JS请求链；Cy宿主也有事件/生命周期设计 | 必须跟踪真正出站路径及锁屏行为；是否将HTTP放入原生URLSession须用实际脚本与十首锁屏测试验证 |
| 加密/编码 | wtf UserApiModule调用Rust lxcore C ABI；Q在原生代码中处理RSA/AES；Cy以native utils桥提供工具 | 对相同字节/模式/padding做黄金向量；Rust提高共享实现潜力但多一套构建工具，不能仅为复制功能立即引入。Buffer/Base64须含非UTF8和四字节UTF8测试 |
| 数据模型/provider | Q/wtf有LXMusicInfo/meta/qualitys等完整模型；悦音src/core/config/playlist.ts normalizeTrack保留部分字段但较简化；Cy存在平台适配与音质回退 | 统一模型保留平台原始ID、meta及实际档位；不整体照搬简化Track导致丢字段，也不固定tx平台。provider可移植部分先契约测试 |
| 播放器与队列 | Cy迁移到RNTP5.9.2并维护remote-control补丁与业务token；Q/wtf RN0.73依赖不同RNTP fork；悦音Expo54/expo-audio | 单独比较后台、FLAC、请求头、媒体事件、暂停竞态、维护/许可；只选一个后端，不把多个项目播放器叠加 |
| UI组织 | 悦音Library的来源/外观/缓存等分组，MiniPlayer将歌词加载与进度交互分开；Q/wtf现有导航体系不同；Cy使用Expo Router等较新栈 | 借鉴信息分组/触达路径，保留音枢的视觉与可选数据降级；不整屏复制或引入第二套导航/状态管理。首批界面仅工程空态 |
| 歌单持久化 | 悦音使用AsyncStorage持久化和归一化；旧漫途备份有来源、收藏、歌单与设置 | 本项目先定义版本化仓储、原子写入和重复曲序，不照搬忽略错误/字段的路径；真实漫途样本映射后置 |

## 维护与Android移植成本

| 项目 | 当前可见维护成本 | Android边界判断 |
| --- | --- | --- |
| 悦音 | Expo54/RN0.81.5与本机候选基线接近；仍要逐个核对原生库、长页面职责和临时adapter | TS数据/provider易共享；expo-audio等有跨平台实现，不能据此声称Android后台/媒体控制已满足音枢 |
| Q-1515 | RN0.73.11与新架构基线差距；AppDelegate承载多个模块，移植不能整文件覆盖 | 上游有Android协议资产；iOS自定义FLAC/DSP等需等价Android实现或明确能力差异 |
| wtfdelphia | RN0.73.11；iOS模块拆分、spec/回归和上游合并记录可供学习；Rust加密与fork依赖增加工具链成本 | Android仍有QuickJS等实现；文档说明Rust当前仅供iOS，不能宣称已双端共享加密库。复用前需逐字节双端对照 |
| CyMusic | Expo57/RN0.86.3；维护文档记录Xcode26.6和严格补丁，超出当前本机已验收基线；RNTP5另有独立许可 | TS与后端抽象有共享价值；iOS本地模块需要Android对应实现。新版本依赖不能未经构建证明直接复制 |
| 自有恢复工程 | 已阅读README与docs/BUILDING.md：正式入口tools/build_core_apk.ps1，app/src/main/smali为权威，Java为反编译参考；Windows构建工具链不能直接当作iOS工程 | 用作已有行为/测试向量基线；ECARX、Android文件路径、权限和后台服务不能直接搬到iOS |

“更易维护/移植”在这里是基于职责边界、依赖数量与版本差距的工程判断；实际成本要用最小移植和双端契约证据复核，不以星数或最新版本排名。

## 每项功能移植前必须留下的记录

1. 音枢需求/验收：对应F编号，输入、输出、错误与数据缺失行为。
2. 来源证据：候选仓库、固定提交、文件/符号；查清真实调用链，不只看README。
3. 对比：协议完整性、后台与竞态、数据保留、iOS版本/新架构、Android替代层、依赖/原生补丁和上游更新成本。
4. 来源与许可：自有代码/第三方代码区分，逐文件保留要求；悦音README与MIT文案并存需保留原信息，RNTP5不由Cy Apache许可覆盖。
5. 采纳结论：选择哪个模块、直接移植还是按契约重写、放弃其他候选的具体原因；不选“整个项目赢家”。
6. 实验证据：先黄金/契约测试，再本机Release构建、实际脚本/服务器和真机；记录未覆盖项。
7. 后续维护：固定版本、补丁位置、替换接口、回滚边界、升级后必跑的测试。

比较完成前允许推进独立领域接口与原创契约测试；涉及生产播放器、宿主加密或大块第三方实现时，先写该功能决策记录再移植。

## 当前已经做出的决定

- S8/F33按[0032](decisions/0032-webdav-device-sync.md)亲读五参考及Sollin后原创实现：采用持久三方基线、显式冲突选择、删除标记、条件写/回读与同一SQLite事务。TS合并/状态可共享Android，URLSession/Keychain另适配，无新依赖或复制代码。真实设备/个人服务和自动触发仍单独验收。

- S8/F32云备份按[决策0030](decisions/0030-webdav-backups.md)亲读五参考及Sollin固定源码：采用职责分离和确认恢复；原创实现条件版本上传、回读SHA256、MKCOL后目录核验、Keychain复用及事务恢复。不复制明文配置/URL日志/吞错覆盖；F33同步另外设计。TS数据与状态可共享Android，URLSession/Keychain需另实现，不宣称Android交付。

- Expo54/RN0.81仅为已通过本机构建的工程候选基线，不自动决定播放器或音源引擎。
- PlaybackBackend、MediaResolver、MetadataProvider、ScriptHost各自分离；队列与播放意图只有一个权威。
- LX bootstrap/Swift宿主为原创实现，没有复制上述native模块；生产桥与AES/RSA/zlib采用系统框架，逐字节测试通过；App导入/真实曲目播放待验收，见决策0002及LX_HOST_PROGRESS。
- 最新功能优先级：LX→核心播放→Navidrome→在线/UI/歌词缓存；漫途导入后置。

2026-10-15：五个参考仓库均已通过本地Git取得。Wayferar-Music为SSH部分克隆，当前稀疏检出README、docs及app/src/main/assets/script；未检出根目录大型APK。工作树干净，后续按具体功能补取对应Smali/importer源码及测试，不把“已取得参考仓库”当作已完成逐项比较或运行验收。

歌词/缓存/LX导入收尾按[决策0008](decisions/0008-lyrics-fonts-cache.md)复核五项目：Q/wtf保留实际字时间、压缩容器和LXMC结构；悦音提供普通LRC与库交互，Cy缓存抽象但不引入其RNTP/新框架，Wayferar保序与数据边界继续采用。QRC仅协议常量适配并注明Apache来源，原生有界执行；其余解析/仓储/缓存原创。分类收尾按[决策0009](decisions/0009-discovery-playlist-import.md)：KW必须保留43/10000的不同协议，MG分类与推荐模板不同，不能用返回空数组掩盖未识别字段。TS可用于Android，QRC/图片缓存等原生接口需对应实现。


## Sollin 桌面端补充参考（2026-10-15）

本地 `/Users/ningli/WorkSpace/ReferenceProject/Sollin-Music-Desktop`，origin `https://github.com/Ryderwe/Sollin-Music-Desktop.git`，固定提交 `c9d446f6ad3b7ea1aff64bd5ce290b6e7f9712a8`，package.json 版本 1.3.8。根 LICENSE 为 MIT / Copyright 2026 Sollin contributors；vendor/lxmusic、AMLL、Mineradio 与其他资源许可独立核对，不能用根 MIT 覆盖第三方。未安装/执行参考工程及其原生二进制。

| 源码证据（固定提交） | 能参考什么 | iOS/Android 与维护边界 |
| --- | --- | --- |
| src/components/player/AmllFullPlayer.tsx:2，PlayerBackdrop.tsx:2 | 确认桌面使用 AMLL LyricPlayer/BackgroundRender，背景与歌词分离；非“推测用某库” | React DOM/CSS/canvas 不是 RN 组件；不证明 iOS 用 AMLL；当前不引入 WebView/第二播放器 |
| src/components/player/ttmlLyrics.ts:167–171 | TTML 分词时间、agent、背景人声的结构参考 | 依赖 DOMParser，RN 无相同 DOM；需有界 XML 解析、坏数据测试和独立许可审查 |
| src/components/player/TtmlLyricPlayer.tsx:86–111 | 时间轴、焦点行、行/词样式 | 约 30Hz setDisplayTime 重渲染列表，与音枢约定不符，不移植该循环 |
| src/stores/uiStore.ts:12、52、388、423 | 外观模式、背景设置和默认值迁移 | 参考设置职责，音枢继续用自己的原子 PreferenceStore；不引入 Zustand/localStorage |
| src/constants/playerModes.ts:12 | 皮肤是配置，业务播放独立 | 桌面三模式不等于移动五皮肤，不照搬 Electron 布局 |
| src/services/webdavBackup.ts:9、178、212、259 | PROPFIND/目录/备份流程、兼容请求头 | DOM/XML/桌面持久化不可直接搬；iOS 凭据继续 Keychain，不照搬明文配置存储 |

本轮采用结论：根据九张移动截图原创 RN 主题/导航/mini 布局，桌面代码仅用于职责和状态模型参考；不复制其图片、CSS、整仓依赖或二进制。与前五参考比较：悦音同 Expo54 页面组织更接近本项目；Q/wtf 保留协议与回归；Cy 新框架不升级；Wayferar 保留多源/队列/真实逐字行为；Sollin 提供用户指定视觉目标及桌面歌词/背景可读证据。Android 可共享 TS 设置和皮肤定义，iOS 模糊层/音频/未来原生歌词需要对应 Android 实现。

2026-10-15 S4/S5：新增决策 [0014](decisions/0014-graphical-eq.md) 与 [0015](decisions/0015-ttml-native-lyrics.md)。Q 的 SoundEffectControl/原生 adapter 与 Sollin WebAudio 比较后，原创扩展现有 C++ DSP 为用户前级 + 自动余量、图形精调和有界命名预设；不复制其音效后端。TTML 用有界 TS XML/时间子集，原生 TextKit 负责当前行累计裁切和强调，不采纳桌面全列表 30Hz React 更新；解析与原生绘制的 Android 替代边界分别保留。

S6文件音频采纳边界见 [0016](decisions/0016-local-audio.md)：Cy的localFile.ts保留容器迁移/文件所有权问题，localMusic.tsx保留多选/曲库组织参考，但不采用文件名去重、绝对URI身份、在线结果改ID或打印私人元数据；不移植其JS ID3依赖。音枢用原创AVFoundation/CryptoKit/ImageIO与独立来源/相对标识，Android需替换对应原生实现；Sollin Electron目录扫描和Wayferar Android权限不直接搬入iOS。

S6设备媒体库按[0017](decisions/0017-device-media-library.md)处理：四RN参考限定Swift/ObjC/TS/配置检索未发现可直接采用的MPMediaQuery/MPMediaLibrary/ipod-library管线，不推导全仓无此功能。Wayferar Android媒体权限和Sollin Electron扫描不直接移植；原创iOS MediaPlayer原生边界，TS身份/分页/权限状态模型保留可共享部分，Android需对应实现。145项TS/原生与本地授权拒绝UI通过，不冒充设备媒体播放已验收。

WebDAV连接/协议基础采纳见[0018](decisions/0018-webdav.md)：比较Sollin目录/备份、Cy配置与其余限定检索后原创实现，不移植明文配置/响应日志/DOM。154项业务检查、真实原生合成HTTP与iOS SDK类型检查通过；App远程播放和元数据仍待接入。

WebDAV App接入继续按0018原创实现：AVFoundation远程读取复用0016的标签问题边界，音频仍是现有AVPlayer与队列。未复制Sollin的DOM/明文持久化/日志；未引入新npm依赖。已验证七种格式远程PCM与定位、合成App重启播放及账号移除；Basic之外的服务兼容性、手机后台、云备份/同步继续分别验证。

S7普通在线匹配按[0019](decisions/0019-online-fallback-matching.md)比较Q/wtf getOtherSource/findMusic、Cy findMusic、悦音URL重试与Wayferar imported守卫后原创实现；保留严格版本/时长和原始身份，不照搬宽松首项、共享取消Promise或第二播放器。TS匹配/记录/路由可供Android共享，原生播放后端仍分别适配；无新第三方依赖/复制源码。179项业务检查、合成App自动/人工/取消/重启已通过，真实服务及双构建按BUILD_STATUS实际记录。

S7音源平台/音质批测按[0020](decisions/0020-source-health.md)比较：Cy固定128k/非空URL、Sollin显式sourceId逐档、Q/wtf单宿主生命周期、悦音自动重试、Wayferar更新检查隔离，原创实现精确源/档位和原生有界响应检查。不复制打印地址/错误的路径，不把响应头当解码成功；TS调度/报告可共享Android，URLSession探测需对应平台实现。188项业务与完整原生/HTTP已通过，App集成验证中，无新依赖。

S7网易公开评论按[0021](decisions/0021-public-comments.md)比较六参考后原创实现，精确原曲身份/普通行数游标、热门与普通分区、失败留旧内容及取消隔离；其他平台不因参考存在代码就算已接入，无新依赖。2026-10-16用户另明确授权暂用漫途图标，固定素材路径、尺寸/无透明通道适配及许可边界见[0022](decisions/0022-temporary-app-icon.md)，不重新生成或改造其标志造型。

F34本地实际播放统计按[0023](decisions/0023-playback-statistics.md)原创实现，保留原生单调时钟与单一队列归属；参考中的歌单热度不当作个人聆听次数。TS仓储可共享，Android需替换原生计时采样；无新依赖或复制源码。

S4跨平台歌词选择按[0024](decisions/0024-lyric-selection.md)原创实现：Q/wtf候选循环、Cy歌词搜索与悦音行级/翻译、Sollin多平台协议、Wayferar实际时间职责逐项对比；不复制原实现、DOM或依赖。候选/持久化可共享Android，原生绘制继续分别适配。

S4/J41/J44字体与深度样式按[0025](decisions/0025-fonts-lyric-style.md)比较六参考后原创实现：公共Text/输入入口、全局与独立歌词字体优先级、私有字体文件与串行提交、TextKit静态模糊和原生累计绘制；不复制DOM字体、资产、动画或新依赖。设置/仓储可共享Android，字体文件和原生绘制分别适配。实际Files导入及重启已验证，完整App验收继续。

S10系统媒体按[0026](decisions/0026-system-now-playing-island.md)复核五参考后原创实现：Q封面requestId与命令可用性、wtf真实字段回查、Cy下一曲元数据、悦音expo-audio边界及自有Wayferar期望状态幂等收藏。复用唯一AVPlayer、CoverService与LibraryStore，不复制RNTP补丁/假音频/第二队列，不新增依赖或资产。TS协调语义可共享Android，MediaPlayer/UIImage另需Android适配。

S3 图片/取色/播放背景按[0028](decisions/0028-visual-assets-and-player-backgrounds.md)比较五参考及 Sollin 后原创实现：采纳职责隔离、有界取色与图片身份保护，不引入参考图片、图片依赖、DOM/WebGL 或 Android 路径。TS 资产槽位与设置可共享，ImageIO 解码/去元数据和取色需 Android 适配。实际 Files/UI 与双构建以 BUILD_STATUS 后续证据为准。

J40/J49 按[0029](decisions/0029-mini-player-controls-and-lyrics.md)亲读五参考及 Sollin 后原创实现：采用可达控制、共享意图和按身份取消，保留最多四按钮与必留播放暂停、原队列和歌词选择仓储；不引入 RNTP/Slider/BlurView/Android窗口或 Electron 特性。TS 配置/预览可共享 Android，原生适配分别维护，无复制代码/资产/新依赖。

2026-10-17用户明确调整执行顺序：**先按Sollin IPA逆向信息对齐已有UI/交互和音乐核心，截图仅补充；保留音枢特有能力，再扩展其他功能**。补充图筛选后68张/35组只留本机忽略目录，1张Apple ID/签名验证图剔除，原文件不动。全局封面主体色/模糊与切歌更新列为优先移植项；IPA已有全局作用文案和主题符号，但算法/调用关系尚待恢复，不能把播放页模糊当全局完成。最新逐项门槛见[对齐清单](SOLLIN_ALIGNMENT_PLAN.md)和[IPA专项](SOLLIN_IPA_ANALYSIS.md)，本条覆盖早期“根据九图原创布局”的证据优先级，不改变五参考的来源、许可及Android边界。

## Ryderwe 作者仓库全量盘点（2026-10-17）

已遍历 Ryderwe GitHub 主页显示的 46 个公开仓库（含 profile README 仓库），固定默认分支 HEAD、fork 上游、许可证结论和采纳边界见 [RYDERWE_REPOSITORY_REVIEW](RYDERWE_REPOSITORY_REVIEW.md)。重点新增参考为 Sollin-Music-Desktop、Youmi-Music-IOS、LX/网易 provider、网易 API、酷狗/QQ字段和 Meting；发布仓库只提供截图或包来源线索，其他网站/工具仓库不进入音枢实现。

Youmi 是 `7DaysMax/Youmi-Music-IOS` 的 fork 且未声明许可证；其网易登录、公开推荐/日推、私人 FM、缓存和下载状态可作为行为线索，但公开 API 服务、Cookie 协议、账号数据和品牌资源不能复制。下载实现没有足够证据替代音枢现有的暂停/续传/完整性/在播保护设计。所有 Sollin IPA/APK 对齐仍须先通过 `reverse-skill` PRIMARY、离线 scope 和严格 review。

## M10 启动/前台下载恢复（2026-10-17）

本批亲读固定参考的下载实现：wtf `src/core/download/scheduler.ts:25–35` 的恢复对齐锁、初始化/前台区分与 `reconcile.ts` 文件对账；Cy `src/helpers/fileDownload.ts:17–23` 明确为 FOREGROUND；Q `src/core/music/download.ts` 负责 URL/歌词解析，不作为持久任务恢复引擎；悦音 `src/core/music/audioCache.ts` 是临时音频缓存职责；自有 Wayferar 固定稀疏检出中未取得下载恢复模块，只有 `docs/WAYFARER_MUSIC.md:12` 数据迁移边界，不宣称已核验其任务恢复。Sollin desktop `src/stores/downloadStore.ts:159–180` 持久化任务/设置，不能证明 iOS 后台实现。固定提交与许可沿上表，没有复制参考代码或依赖。

采纳：音枢自行复用 `OfflineDownloadStore` 的串行队列与任务去重，只恢复 queued/中断任务，尊重 paused/failed；LX 就绪后才取下载 URL，首屏不等待所有源。TS 调度可为将来 Android 共享，原生后台、进程被系统挂起/终止的行为仍需单独适配。完整验收见[决策0036](decisions/0036-offline-recovery.md)。

## A06 既有下载UI归组（2026-10-17）

按[0037](decisions/0037-download-settings-and-tasks.md)亲读五参考的设置分类、缓存/下载入口与Sollin desktop任务页，固定提交/许可沿上表；采用声明式入口和职责分离，在既有音枢store上原创实现偏好/虚拟任务页及批量动作，无参考源码/资源复制。wtf仅iOS下载分组与Cy前台下载都不作为Android或系统后台能力证明。IPA E-006分类/模块线索优先、截图11/34/36补层级；不把截图或共存字符串写成调用图、默认值或算法证据。

## A07 既有 EQ 预设卡片（2026-10-17）

五参考HEAD按固定表重新核对。Q `SoundEffectControl.tsx:38–45` 保留增益/有界预设和声明式UI职责；悦音/wtf/Cy当前src、Wayferar当前docs限定检索无EQ/preamp匹配，沿0014边界，不外推全仓无能力。IPA E-007→F-006→P-006 严格review通过，截图02/07只补视觉。原创卡片用音枢实际十频段值绘制、按曲线和前级计算选中态；保留七预设/24个自定义与唯一DSP，不复制Q参数、参考图片或商业配额。共享TS与未来Android原生音效边界见 [本批报告](2026-10-17_reverse-sollin-eq-report.md)。
## 2026-10-24 榜单目录与歌曲列表接口核对

榜单名称/ID是provider目录数据，不应按榜单逐个计为产品功能。验收对象是可复用路径：平台目录加载（动态接口或provider内置目录）→选择ID→读取对应歌曲列表→通用列表状态和歌曲动作。无需为了“覆盖榜单”逐个打开全部目录值；Sollin截图证据只证明UI行为，不证明其内部provider/API调用。

本机参考源码核对（固定HEAD，仅静态源码，不代表本轮实际请求/运行）：

| 项目 | 平台与入口 | 证据位置 | 适用边界 |
|---|---|---|---|
| `joy-music-mobile` `d6f1af7` | 网易云 `getBoards`/`getBoardList`；QQ同一双入口；酷狗、酷我、咪咕也各有目录/详情适配器 | `src/core/discover/sources/wy.ts:281,337`；`tx.ts:348,401`；`kg.ts:484,518`；`kw.ts:336,369`；`mg.ts:228,235` | WY/TX/KG/KW示例从平台端点读取目录/列表；MG当前目录来自内置目录常量，歌曲列表按ID请求平台接口。展示了各平台可复用provider边界，不表示目录都必须在线动态拉取 |
| `q1515-lx-music-mobile` `547ccfe` | 五个平台分别有榜单模块与平台目录/详情请求方法 | `src/utils/musicSdk/{wy,tx,kg,kw,mg}/leaderboard.js`：网易云110/118/168；QQ 99/104/224；酷狗76/81/185；酷我98/103/200；咪咕145/158/218 | 该checkout中多个 `getBoards()` 当前返回内置榜单常量；`getBoardsData`/`getData` 与 `getList` 展示的是平台请求边界，不能仅凭函数存在声称该动态目录分支在当前版本被调用 |
| `wtfdelphia-lx-music-mobile` `6624ab5` | WY/TX/KG/KW/MG五个provider均有榜单目录与按榜单ID取歌曲列表的方法 | `src/utils/musicSdk/{wy,tx,kg,kw,mg}/leaderboard.js`：WY `getBoardsData/getList` 110/168；TX 99/224；KG 76/185；KW 98/200；MG 145/218 | 当前 `getBoards()` 返回 `topList`/`boardList` 常量；动态目录请求/解析路径存在于模块中，但部分调用段落注释，不能据此声称运行时会动态取目录。各 `getList(bangid,page)` 是列表请求路径 |
| `Cymusic` `bf0d469` | QQ `getTopLists()` 获取目录，`getTopListDetail(topListItem)` 读取歌曲详情 | `src/helpers/userApi/getMusicSource.ts:235,151` | 单平台实例，补充目录和详情分离的明确调用示例 |

本次核对的是少量代表项目的接口/架构入口，不按具体榜单值逐一打开；没有复制参考实现，也没有把任何参考代码当成目标应用行为证据。音枢未来可按provider与榜单ID建立可复用目录、详情分页、错误/空态契约；平台API可用性、账号条件、许可与实现差异仍需独立审查。

## 2026-12-13 Coda 0.1.6（`575e364`）与五平台插件发现页推荐能力洁净室核对

本次参考本地拉取的 `Wow-CaiCai/Coda` 固定提交 `575e364`（2026-12-12 `发布：0.1.6`）及其官方在线插件索引 `https://cdn.jsdelivr.net/gh/GJY1026/coda-plugins@main/index.json`（含 `qq`、`netease`、`kugou`、`qishui`、`bodian` 五个 `1.0.1` 插件包），**仅提取公开官方协议端点、字段结构与发现页快捷入口能力清单，未复制任何源码、脚本、签名服务或依赖**（`coda-plugins` 中波点/汽水等组件含 AGPL-3.0 协议，严禁源码移植；汽水插件中的明文 HTTP 第三方签名服务 `http://103.236.75.83:8899/sign` 按音枢安全红线严格禁止调用或发送用户 Cookie）。

| 平台 | Coda 0.1.6 推荐/首页核心能力 | 音枢核对结果与采纳动作（全部原创 TypeScript，iOS/Android 共享） |
| --- | --- | --- |
| 网易云（`wy`） | 每日推荐、私人漫游、雷达、推荐歌单、曲库/历史/云盘/专辑/歌手/MV | 音枢已有 15 项完整快捷栏，保持不变并补齐 `forceRefresh` 透传 |
| QQ 音乐（`tx`） | 每日 30 首（`aiDissInfo dirid=202`）、猜你喜欢（`MbTrackRadioSvr id=99`）、雷达电台、首页推荐、推荐歌单、新歌 | 发现页补齐至 8 项固定顺序：**每日推荐、猜你喜欢、我喜欢、个人歌单、雷达推荐、新歌推荐、推荐歌单、个性首页**；`每日推荐` 支持官方 Skills 密钥（`a.y.qq.com/discover/daily-mix`）与账号 Cookie 每日 30 首（`dirid=202`）双通道；独立拆分日推/猜你喜欢/雷达通道缓存，修复重登/配对覆盖 `qqDailyKey` 与单曲缺 `media_mid` 整批失败 |
| 酷狗音乐（`kg`） | 每日推荐、私人漫游（`/v2/personal_recommend`）、播放历史（`/playhistory/v1/get_songs`）、推荐歌单（`/v2/special_recommend`）、新歌、曲库 | 复用音枢既有酷狗网关 MD5 签名（MIT `MakcRe/KuGouMusicApi` 归属不变）原创实现私人漫游、最近播放与推荐歌单读取，发现页从 4 项扩充至 7 项：**每日推荐、私人漫游、我喜欢、个人歌单、最近播放、推荐歌单、新歌速递** |
| 波点音乐（`bodian`） | 潮趣日推、私人 FM、推荐歌单、榜单、个人曲库 | 音枢 `BodianDiscoverSection` 已有完整 7 项快捷栏 + 推荐歌单/榜单，无需改动 |
| 汽水音乐（`qishui`） | 汽水推荐、连续推荐/电台、官方榜单、个人曲库 | 仅采用官方公开免签名 HTTPS 端点 `POST https://api.qishui.com/luna/pc/discover`（修复原 GET 404 导致官方榜单缺失）与 `POST https://api.qishui.com/luna/pc/discover/mix`（`sub_channel_id=0` 官方推荐歌单），绝不引入第三方明文签名代理；发现页快捷栏补齐至 5 项：**汽水推荐、随心电台、喜欢的歌、我的歌单、最近播放** |

- **双端同构边界**：全部新增协议解析、缓存隔离与 UI 快捷入口均位于共享 `src/` 层，iOS 与 Android 双端零差异共享，无新增原生依赖。
- **验收方式**：以 `npm run check`（`tsc --noEmit` + 全量单元测试，含 `tests/discovery-daily-alignment.test.ts`）验证协议签名、容错降级、通道隔离、重登凭据保留与快捷栏顺序；真实登录后各平台实网表现仍需真机实登复验。

