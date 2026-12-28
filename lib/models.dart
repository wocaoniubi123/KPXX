/// 卡片里可点的分类标签：key = 打开列表要用的 slug（huangguo 是拼音 slug，
/// porna 是关键词，空串 = 只展示不可点，如 JSON 接口只给了名字没给链接）
/// value = 显示名
typedef ArticleTag = MapEntry<String, String>;

/// 数据模型（自用最小集合）
class Article {
  final String title;
  final String url; // 站内相对路径如 /archives/273630/
  final String cover;
  final String meta; // 卡片标题下面那行（本站只放时间；黄果没有就是空串）

  /// 封面右下角角标：一般是视频时长（1:00:39 / 3:34）；
  /// 黄果短剧按站点习惯显示**集数**（更新至5集 / 全集5集）。没有就空。
  final String badge;

  /// 卡片上的小字简介（黄果有，其它站一般空）
  final String desc;

  /// 卡片上的分类标签（可点 → 该标签的列表页）
  final List<ArticleTag> tags;

  /// 封面宽高比（宽/高）。null = 按站点默认（竖屏站 3:4、横屏站 16:9）。
  /// Pektino 这类**横竖混排**的站：每条视频按自己的比例显示
  /// （从 mp4 直链的分辨率里拿到，如 /avc1/1920x1080/ → 16:9、2160x3840 → 9:16）。
  final double? coverAspect;

  Article({
    required this.title,
    required this.url,
    required this.cover,
    required this.meta,
    this.badge = '',
    this.desc = '',
    this.tags = const [],
    this.coverAspect,
  });
}

/// 文章里的一个视频。
/// 一篇文章可能有多个视频（如"主题大赛"类合集文），每个视频自己带序号和标题。
class ArticleVideo {
  /// 展示名：就近抓到的标题；抓不到用"视频 N"
  final String label;

  /// 集数/序号：从"视频一："这类文字解析；解析不到用出现顺序（1 起）
  final int ordinal;

  /// 播放源，按优先级排列（h264 主源在前，h265 兜底），可能为空。
  /// 合集类条目这里是空的——真正取源要按需去 [lazyUrl]。
  final List<String> sources;

  /// 合集类（正文只有子文章链接）专用：这一集要去哪个子文章页面取源。
  /// 自带视频的条目为 null，逻辑完全不变。
  final String? lazyUrl;

  /// ★ 2026-10-11（**新增 · 可选** ✅）：这一集播放时**额外要带的请求头**（默认 null ⇒ 所有站点零变化 ✅）。
  ///
  /// 用途：取流**需要 cookie / 额外头**的站点（柚子短剧 ✅ —— 取 `master.m3u8` 必须带
  ///   `Cookie: eden_play_<videoId>=…`，不带 ⇒ **403** ✅ 实测）。
  /// ⚠️ 值常带**时效** ⇒ 由站点在 `detail()` 里现取现填 ✅；播放器**每次 `open` 现读** ✅
  ///   （不在 `initState` 缓存 ☑️）⇒ "刷新源拿到新凭证 ⇒ 下一轮 open 带新头" ✅。
  /// ⚠️ 合并位置：播放器把它**并到** UA/Referer 之后（同名键以这里为准 ✅）。
  final Map<String, String>? headers;

  ArticleVideo({
    required this.label,
    required this.ordinal,
    required this.sources,
    this.lazyUrl,
    this.headers,
  });
}

class ArticleDetail {
  final String title;
  final String time; // 2026-09-01T14:57:00+00:00
  final List<String> categories; // 分类 slug
  final List<String> images; // 正文图（详情页当"剧照"展示）
  final String intro; // 简介（文章页 meta description），可能为空

  /// 文章里的视频，按集数排序（可能为空 = 无视频）
  final List<ArticleVideo> videos;

  /// 标签（站点 /tag/xxx/ 那类），可点击跳转到该标签的列表
  final List<MapEntry<String, String>> tags; // slug => 名称

  /// 相关推荐（详情页尾部推荐区），显示在「剧照」下方
  final List<Article> related;

  /// 视频时长（站点有就显示在详情页标题下面，如 3:34 / 1:00:39），没有就空
  final String duration;

  final String seriesPrefix; // 系列前缀（如"良子重生绑定系统"），非系列文章为空

  /// ★ 2026-10-06（**通用槽位**）：详情页标题下面那行**站点自定的元信息** ——
  ///   例：野果短剧的「连载中 · 播放 38W · 追剧 36931」（由**站点文件**拼好传进来 ✅）。
  ///   空串 = 不显示 ✅ ⇒ 现有站点默认空 ⇒ **行为零变化** ✅。
  final String metaLine;

  /// ★ 2026-12-29（新增 · 可选 · 黄果短剧「短剧剧评」用）：
  ///   图文文章正文的块 —— **按站点正文原顺序**（段落 / 小标题 / 图片）。
  ///   非空且没有视频 ⇒ 详情页走「文章浏览」版式：标题 + 时间 + 正文图文全宽显示，
  ///   **不显示播放器 / 选集 / 剧照横条** ✅
  ///   默认空数组 ⇒ 其它站点零变化 ✅
  final List<ArticleBlock> blocks;

  ArticleDetail({
    required this.title,
    required this.time,
    required this.categories,
    required this.images,
    required this.intro,
    required this.videos,
    this.tags = const [],
    this.related = const [],
    this.duration = '',
    required this.seriesPrefix,
    this.metaLine = '',
    this.blocks = const [],
  });
}

/// 图文文章正文的一块（按站点正文原顺序）
class ArticleBlock {
  /// 'text' = 段落 · 'heading' = 小标题 · 'image' = 图片
  final String kind;

  /// 文字块的内容（image 时为空串）
  final String text;

  /// 图片块的地址（text 时为空串）
  final String url;

  const ArticleBlock.text(this.text) : kind = 'text', url = '';
  const ArticleBlock.heading(this.text) : kind = 'heading', url = '';
  const ArticleBlock.image(this.url) : kind = 'image', text = '';
}
