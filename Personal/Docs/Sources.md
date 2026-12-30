# 来源、归属与许可边界

核对日期为 2026-12-30。面向单人、个人设备上的阅读。技术可访问、作者身份、可分发范围需要分别核对。这里记录了接入依据和未知项，公开访问不能替代作者授权、平台协议或法律审核。

## 本人动态

[名录原件](../AIReading/People/AuthorDirectory.json) 逐人记录机构职位证据 `evidence`，逐渠道记录归属依据 `proof`、主页 `page` 和可选的自动接口 `feed`。角色用于识别署名，随日期可能变动。只保存辨别作者所需的最小信息，无头像、履历库、联系人、画像评分、关注关系推断或云端检索。主页、媒体访谈和搜索仅供核对，不能生成动态。

| 自动来源 | 订阅及身份核验 | 展示 |
|---|---|---|
| Simon Willison | [作者本人列出的账号](https://simonwillison.net/about/)与 [Mastodon 账号](https://fedi.simonwillison.net/@simon) | 社交原帖 |
| Emily M. Bender | [华盛顿大学个人页](https://faculty.washington.edu/ebender/)与 [Mastodon 账号](https://dair-community.social/@emilymbender) | 社交原帖 |
| Sam Altman | [机构材料](https://forum.openai.com/public/videos/event-replay-sam-altman-on-building-the-future-of-ai-2026-04-06)、[作者 Atom](https://blog.samaltman.com/posts.atom)及入口署名 | 文章标题 |
| Dario Amodei | [Anthropic 领导团队](https://www.anthropic.com/company/leadership)、[作者网站](https://darioamodei.com/)、[站点地图](https://darioamodei.com/sitemap.xml)与[访问指示](https://darioamodei.com/robots.txt) | 文章标题及原站日期 |
| Simon Willison | [自有网站长文 Atom](https://simonwillison.net/atom/entries/)，排除单独的链接、转述来源 | 文章标题 |
| Werner Vogels | [作者简介](https://www.allthingsdistributed.com/about.html)、[作者 Atom](https://www.allthingsdistributed.com/atom.xml)，核对 Dr. Werner Vogels 署名 | 文章标题 |
| Lilian Weng | [作者网站](https://lilianweng.github.io/)及[专属 RSS](https://lilianweng.github.io/index.xml) | 文章标题 |
| Andrej Karpathy | [个人主页](https://karpathy.ai/)及[专属 RSS](https://karpathy.github.io/feed.xml) | 文章标题 |
| Mark Russinovich | [Azure 作者页](https://azure.microsoft.com/en-us/blog/author/mark-russinovich/)及[作者专栏 RSS](https://azure.microsoft.com/en-us/blog/author/mark-russinovich/feed/)，只接受源内单独署名 | 文章标题 |

Mastodon 社交源使用 [Mastodon 官方接口](https://docs.joinmastodon.org/methods/accounts/#statuses)，每账号最近 40 条窗口，请求排除回复和转发。本机复核账号 ID、实例、规范链接、作者主页、公开可见性、时间和原帖标识。排除机器人、明确拒绝索引、敏感标记、内容预警、引用、回复、转发等记录。移除链接锚文本和标签，用省略号标明省略，仅本机展示带标记的原文短片段，不拉附件。实例可随时关闭匿名访问，见 [Simon 实例条款页](https://fedi.simonwillison.net/terms-of-service)和 [DAIR 实例条款页](https://dair-community.social/terms-of-service)。没有取得对外再分发许可。Bluesky 官方接口与对应公开 RSS 在本次网络超时，未作为接入源。

作者订阅最多读取 50 个条目，用网站标题、原域名、路径、发表时间、署名（若源提供）和单作者出版物归属核验。专栏出现客座、多个不同署名或不匹配会跳过，个人站无条目署名时依赖预先核对的单作者渠道，因此仍可能漏掉未标明的客稿。RSS/Atom 窗口取近 730 天。Dario 网站没有找到可用 RSS，改用站主地图列出的最近改动至多 8 个文章地址，逐页核对 canonical、标题前缀和 time 标签，按网站日期显示，不把修改日期当成发布时间。站点访问指示仅说明访问路径，不证明版权许可。Google AI 和 DeepMind 机构混合订阅仅入资讯，Google Cloud RSS 此次超时。苏剑林订阅虽有响应，两个[原文](https://spaces.ac.cn/archives/12052) [样本](https://spaces.ac.cn/archives/12040)均为 403，只保留主页。

内容判定使用中英文、繁体和若干日、韩、法、德、西文术语。去掉 URL 和账号名，只依据原帖或文章标题及前文判断，尽量排除引文。按人、平台、原 ID 和规范链接去重。X 使用全局字符串帖号，不因两条短帖文字相同而合并。不同平台有独立出处，可能出现跨平台近似内容。人名、机构、主页和行业身份本身不构成入选条件。关键词仍有误漏，传统多义词、图片或视频中的内容、未标识的转述、中文短帖、同文异措辞尤其如此。文章原题不一定含 AI 字样。不自动翻译或改写。镜像的本机翻译和摘要仅在点选后展示，带来源提示。原站移除或修改内容后可能短暂残留旧缓存，旧链接也可能失效。"…" 内可隐藏、屏蔽或到原站反馈。

## X 公开作者 RSS

[nitter.gq 服务说明](https://nitter.gq/about)与[公开 RSS 示例](https://nitter.gq/thsottiaux/rss)可核对第三方来源及输入结构。只向用户指定的这一个镜像请求名录中的公开作者 RSS。遵守[站点访问指示](https://nitter.gq/robots.txt)，不用全站、检索、私有会话、网页抓取、登录信息、付费 API 或轮换镜像。只用设备网络和系统 HTTPS 信任链。站点提供公开 RSS 不等于 X 官方授权，也没有取得转售、公开再分发或上架许可。仅供有权访问和阅读者个人使用。

[名录](../AIReading/People/AuthorDirectory.json)保留 17 个 X 主页与相配的镜像频道，逐一记录账号证据。重点作者有 [Tibo 的 OpenAI 资料](https://forum.openai.com/public/events/codex-is-for-everyone-why-codex-matters-beyond-code-fa40puy7wi)及 [@thsottiaux](https://x.com/thsottiaux/with_replies)、[Sam Altman](https://x.com/sama/with_replies)、[Dario Amodei 的账号归属](https://techcrunch.com/2026/08/16/anthropic-ceo-says-ai-backlash-is-fundamentally-a-crisis-of-trust/)、[Geoffrey Hinton 访谈与账号](https://www.diamandis.com/podcast/ray-kurzweil-geoff-hinton)。其余覆盖 Google、DeepMind、Google Cloud、Amazon、AWS、Microsoft、Meta、研究者和开源作者。Emily M. Bender 的旧流长期未更新，保留 Mastodon。Mark Russinovich 候选无可核对帖子，保留 Azure 署名源。苏剑林未核实 X 账号，未纳入同名账号。

镜像只提供账号文本，无法证明永久的 X 账号 ID 或内容真伪。标题与主页、自引用 RSS、逐帖作者、链接及 GUID 必须匹配。只取第一段可归属的文字，移除 HTML，不拉评论串、头像、卡片、附件和嵌入媒体。只含附件或文章卡的记录在「含短帖」中保留可核对的入口，不假造正文。不从作者职业、转引内容或 URL 推断 AI 主题。敏感词过滤不保证无遗漏；只在本人选择联网、成年社交及镜像后获取。点击外链进入浏览器或相应 App，其广告、媒体、登录和数据处理由外部平台控制。

## 其他平台

个人版没有开启 X、Facebook、微博和小红书的官方授权自动读取。X 另有下述第三方镜像，BestBlogs 的手动索引线索需回原站确认。授权适配器和合成测试的使用范围见[维护说明](Providers.md)。使用外部平台前请自行确认来源授权和展示范围。

## 个人版其他来源

- [BestBlogs 条款第 6 节](https://www.bestblogs.dev/en/terms)限制自动抓取及大规模再分发。使用[官方访客 v3](https://www.bestblogs.dev/en/docs/api/endpoints)的 `preview/access` 和 `preview/content`，检查 GUEST、catalog:read、remaining、resetAt，不抓取聚合页面。VIDEO 按中文、14 天、至多 20 项请求，只展示匹配 AI 的作者、原标题、时间和 B 站 BV 原链。点击才到[视频原站示例](https://www.bilibili.com/video/BV1VbSszPEBy)。摘要与分析不进入 App。TWITTER 手动取近 30 天至多 20 条公共索引，在本机用索引标题及摘要粗筛，要求姓名、账号、内容 ID、链接一致，只展示账号、时间和链接。索引无法验证原文、是否转发或是否仍有效，不能用于人物动态。配额由服务方决定，可能按出口共享。
- [TWiT 订阅](https://twit.tv/subscribe)提供个人播放器源。使用 [Hands-On AI](https://feeds.twit.tv/hoai_video_hd.xml) 和 [Intelligent Machines](https://feeds.twit.tv/twig_video_hd.xml)原 RSS 及节目给出的播放链接，详情标注权属与[许可](https://twit.tv/about/license)，不改剪音视频、不拉节目封面、不向外提供索引。按[服务条款](https://twit.tv/terms-of-service)和[开发者指引](https://twit.tv/about/developer-guidelines)，对外制作索引、分发、改作或商业使用须先另行确认并取得必要许可，个人订阅测试不等于已获该许可。
- [IT之家](https://www.ithome.com/rss/)、[爱范儿](https://www.ifanr.com/feed)、[OpenAI](https://openai.com/news/rss.xml)、[DeepMind](https://deepmind.google/blog/rss.xml)、[Google AI](https://blog.google/technology/ai/rss/)延用原站订阅，用于个人资讯。若向外提供，须分别核对标题、摘要、图片、存储周期和模型处理权。自定义来源仅由使用者输入并确认，需要确保地址、作者授权与内容合规。
