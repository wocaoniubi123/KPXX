// wordpress —— **本站专属**的一切 ✓
//
// ⚠️ 用户 2026-10-03 决策：取消全站共享，站点相关的一切改成站点独立专属 ✓；底座保持公用 ✓。
// 由 `tools/mover3.js` 从 `api.dart` 的 `Api` 里**原样搬**出（**不重写逻辑** ✓ 行为不变 ✓），
// 仅做等价替换：`_fetchText(`→`_f.text(`、`_secClock(`→`secClock(` 等 ✓；入口方法改名为公开 ✓。
// ⚠️ import 由脚本按**代码里实际用到的符号**推导 ✓（不是手写的 ✓）。

import 'package:html/dom.dart';

// ⚠️ 本站只用 `Color`（SiteEntry.color ✓），**不要** import flutter/material ✗
// —— material 会同时导出 `Element`/`Text`/`Key`，与 html/dom、encrypt 撞名 ✗（2026-10-03 analyze 报的 7 条错误就是这个 ✓）
// `Color` 本来就定义在 dart:ui ✓ Flutter 只是转发 ✓
import 'dart:ui' show Color;
import '../sites.dart';
import 'dart:convert';
import '../base/site_ui.dart';
import 'package:html/parser.dart' as hp;
import '../base/fetch.dart';
import '../base/fmt.dart';
import '../models.dart';
// ★ 诊断打印：`debugPrint` 在 foundation 里 ✓（**不能**引 material ✗ 见上）；开关在 settings ✓
import 'package:flutter/foundation.dart' show debugPrint;
import '../settings.dart';

/// wordpress 本站专属实现（取数走公用底座 [SiteFetcher] ✓）
class WpSite extends SiteUi {
  WpSite(this._f);

  final SiteFetcher _f;

  /// 一块 dplayer 的播放源（h264 主源在前，h265 兜底）；配置坏就返回空
  List<String> _dplayerSources(Element dp) {
    final sources = <String>[];
    try {
      final cfg = jsonDecode(dp.attributes['data-config']!) as Map<String, dynamic>;
      final video = cfg['video'];
      final h265 = cfg['video_h265'];
      if (video is Map<String, dynamic>) {
        final u = (video['url'] as String?) ?? '';
        if (u.isNotEmpty) sources.add(u);
      }
      if (h265 is Map<String, dynamic>) {
        final u = (h265['url'] as String?) ?? '';
        if (u.isNotEmpty) sources.add(u);
      }
    } catch (_) {
      // 配置坏：视为无源
    }
    // 看：一块 dplayer 的 data-config 解析出几条源（0 条 = 配置坏/字段改名 ⇒ 详情页会出现没源的视频）。
    if (AppSettings.i.logConsole) debugPrint('[SRC] ${_f.site.name} dplayer 解析出 ${sources.length} 条源');
    return sources;

  }

  /// 站内相对路径（把 `https://host/xxx` 剥成 `/xxx`；本来就是相对路径的原样返回）✓
  /// ⚠️ 2026-10-03 从 `api.dart` 上移：**麻豆社与 wordpress 系都要用** ✗，
  /// 而各站已拆成独立文件 → 跨文件调不到 ✗，所以上移并公开 ✓。
  /// 把绝对地址归一化成站内相对路径（详情页只认 /archives/xxx/ 这种）
  String _toRelPath(String href) {
    // ★ 2026-11-13（用户报「91吃瓜 多视频的链接提取失败」）：**只对 91吃瓜 去掉 href 里的空白** ✅
    //   🛢️ 实测（真站 `91cg1.com` 合集帖 `/archives/127712/`，2026-11-13）：
    //     · 子文章链接原文 `<a href="/archives/126499/ " …>` —— **斜杠后面多一个空格**
    //     · 带空格请求会被编成 `…/archives/126499/%20`
    //       ⇒ 站点回 **HTTP 404 / 128,822 字节**（App 日志里那两行 404 就是它）
    //       ⇒ 同一地址 trim 后 **HTTP 200 / 192,798 字节**（页面里有播放器，m3u8 可取）
    //     · 浏览器会自动吃掉 href 末尾空白，所以网页点进去能播；App 原样请求 ⇒ 404
    //       ⇒ 合集帖「按需取源」拿到 0 条 ⇒ 报"这一集已失效" + 自动重试 1/5
    //   ⚠️ 用户 2026-11-13 明确：**只针对 91吃瓜**；其它 WordPress 站（51吃瓜/每日大赛/
    //      911爆料网/51fans）逐字不变 ✅
    if (_f.site.name == '91吃瓜') href = href.trim();
    if (!href.startsWith('http')) return href;
    final i = href.indexOf('/archives/');
    if (i >= 0) return href.substring(i);
    // 其它形态的绝对地址（如麻豆社的 https://host/xxx.html）：剥掉 scheme+host
    // 只留路径——_fetchText 会自己拼 "https://$host$path"，不剥就会拼出
    // "https://hosthttps://host/xxx.html" 这种废地址。
    final u = Uri.tryParse(href);
    if (u != null && u.path.isNotEmpty) {
      return u.query.isEmpty ? u.path : '${u.path}?${u.query}';
    }
    return href;
  }

  /// 搜索（原 `Api.search` 的 case body 原样搬来 ✓）
// 看：站点搜索解析出几条 —— 0 条就是搜索结果的卡片选择器变了（或关键词被站点当成不存在）。
@override
  Future<List<Article>> search(String keyword,
      {int page = 1, List<MapEntry<String, String>>? extra}) async {
    final sw = Stopwatch()..start();
    // ★ 2026-10-28（用户实测"搜「存在感：零」51吃瓜就失败感叹号"）：**按站点名过滤关键词** ——
    //   🛢️ 根因（本机实测 + 拿到站方 JS 原文）：
    //     · 51吃瓜 对**含符号/空格的关键词**直接返回 **HTTP 410 Gone**（不是超时、不是没结果）；
    //       实测：`/search/存在感：零/` = 410、`/search/存在感 零/` = 410（各种分隔符 %+ - _ 全 410）；
    //       而过滤后的 `/search/存在感零/` = 200 且有 29 条结果 ✅
    //     · 站方自己的过滤函数在 `usr/themes/Mirages/js/7.10.0/search.js` 里，原文：
    //       ```js
    //       const sanitizeSearchKeyword = (k) => {
    //         let out = '', cn = 0, en = 0;
    //         for (const ch of String(k ?? '')) {
    //           if (/[\u4e00-\u9fa5]/.test(ch)) { if (cn < 20) { out += ch; cn++; } }
    //           else if (/[a-zA-Z0-9]/.test(ch)) { if (en < 30) { out += ch; en++; } }
    //         }
    //         return out;   // 其余字符（符号/空格/全角冒号）全部丢弃
    //       };
    //       const buildSearchUrl = (k) => `/search/${encodeURIComponent(sanitizeSearchKeyword(k))}/`;
    //       ```
    //       ⇒ 这就是用户看到的"网站里直接搜索会把符号去掉"（截图 URL = `/search/存在感零/`）✅
    //   🛢️ **为什么只对本站生效**（不一律加）：本机把 5 个 WP 站全测了一遍 ——
    //     每日大赛 / 91吃瓜 / 911爆料网 **对同样的 `%EF%BC%9A` 照样 200**（不过滤符号）
    //     ⇒ 这是 51吃瓜 **独有** 的规则 ⇒ 一律加会改动其它 4 站的行为（违反站点独立口径）☠
    //   ✅ 判据用站名（与同文件 `dropAdImages = _f.site.name == '91吃瓜'` 同一套既有模式 ✅）
    final bool sanitizeKw = _f.site.name == '51吃瓜';
    final kwText = sanitizeKw ? _sanitize51Keyword(keyword) : keyword;
    // 过滤后为空 ⇒ 全是符号、站点必然搜不到 ⇒ 直接返空，不发这次请求（省一次 410）
    if (kwText.isEmpty) {
      if (AppSettings.i.logConsole) {
        debugPrint('[LIST] ${_f.site.name} 入口=search kwLen=${keyword.length} '
            '⇒ 过滤后为空（全符号）⇒ 直接返回空，未发请求');
      }
      return const [];
    }
    final kw = Uri.encodeComponent(kwText);
    final path = page <= 1 ? '/search/$kw/' : '/search/$kw/$page/';
    final res = parseArticles(await _f.text(path));
    if (AppSettings.i.logConsole) debugPrint('[LIST] ${_f.site.name} 入口=search 页=$page kwLen=${keyword.length} 解析出 ${res.length} 条 ms=${sw.elapsedMilliseconds}');
    return res;
  }

  /// 51吃瓜 的关键词过滤 —— **逐字照搬站方 `sanitizeSearchKeyword`**（原 JS 见 [search] 的注释）
  ///
  /// 规则：**只保留中文（最多 20 个）+ 字母数字（最多 30 个）**，其余字符全部丢弃。
  /// ⚠️ 不要"优化"成别的写法（比如只去掉冒号）：站方是按"字符类别白名单"打的，
  ///   任何非中文/非字母数字的字符都会让它 410（实测 `%` `+` `-` `_` 空格全 410）✅
  String _sanitize51Keyword(String k) {
    final out = StringBuffer();
    var cn = 0, en = 0;
    for (final r in k.runes) {
      final ch = String.fromCharCode(r);
      if (RegExp(r'[\u4e00-\u9fa5]').hasMatch(ch)) {
        if (cn < 20) {
          out.write(ch);
          cn++;
        }
      } else if (RegExp(r'[a-zA-Z0-9]').hasMatch(ch)) {
        if (en < 30) {
          out.write(ch);
          en++;
        }
      }
    }
    return out.toString();
  }

  /// 标签列表页（原 `Api.tag` 的 case body 原样搬来 ✓）
// 看：标签页解析出几条 —— 0 条就是该标签没有内容或卡片选择器变了。
@override
  Future<List<Article>> tag(String slug, {required int page}) async {
    final sw = Stopwatch()..start();
    final path = page <= 1 ? '/tag/$slug/' : '/tag/$slug/page/$page/';
    final res = parseArticles(await _f.text(path));
    if (AppSettings.i.logConsole) debugPrint('[LIST] ${_f.site.name} 入口=tag slug=$slug 页=$page 解析出 ${res.length} 条 ms=${sw.elapsedMilliseconds}');
    return res;
  }

  /// 首页最新列表（原 `Api.home` 的 case body 原样搬来 ✓）
// 看：首页最新列表解析出几条 —— 0 条就是首页结构变了或域名给的是空壳页。
@override
  Future<List<Article>> home({required int page, String first = ''}) async {
    final sw = Stopwatch()..start();
    final path = page <= 1 ? '/' : '/page/$page/';
    final res = parseArticles(await _f.text(path));
    if (AppSettings.i.logConsole) debugPrint('[LIST] ${_f.site.name} 入口=home 页=$page 解析出 ${res.length} 条 ms=${sw.elapsedMilliseconds}');
    return res;
  }

  /// 「分类」tab 的列表（原 `Api.category` 的 case body 原样搬来 ✓）
  /// k 以 `/` 开头 = 站内路径型（如 51fans1 的 `/order/hot/` ✓）；否则是分类 slug ✓
// 看：分类页取回来的 HTML 到底解析出几条 —— 0 条就是选择器变了或域名给的是空壳页。
@override
  Future<List<Article>> category(String key,
          {required int page,
          String? k,
          String? theme,
          String? duration,
          String? sort,
          List<MapEntry<String, String>>? extra,
          Future<List<Article>> Function({int page})? home}) async {
    final sw = Stopwatch()..start();
    // 并集里 kk 是可空具名参数 ✗ → 绑定回原语义 ✓（原位置参数 = 子分类 key）
    final kk = k ?? key;
    final path = kk.startsWith('/')
        // 51fans1 的 /order/hot/ 这类：页 2 = /order/hot/2/
        ? (page <= 1 ? kk : '$k$page/')
        : (page <= 1 ? '/category/$k/' : '/category/$k/$page/');
    final res = parseArticles(await _f.text(path));
    // ★【常驻诊断】列表解析结果：站名 + key + 页 + 条数 + 耗时 ✓
    if (AppSettings.i.logConsole) debugPrint('[LIST] ${_f.site.name} k=$key 页=$page 解析出 ${res.length} 条 ms=${sw.elapsedMilliseconds}');
    return res;
  }
  /// 列表页 / 搜索页通用的文章卡片解析。
  /// 先按 WordPress 模板（article[itemscope]）找，找不到再按 51fans1（.xqbj-list-rows）。
  List<Article> parseArticles(String html) {
    final doc = hp.parse(html);
    final out = <Article>[];

    for (final el in doc.querySelectorAll('article[itemscope]')) {
      final cls = el.className;
      // 广告卡与站外推广卡
      // 注意：分类页的链接是相对路径（/archives/xxx/），但**搜索页是绝对地址**
      // （https://host/archives/xxx/）——只认相对路径会把搜索结果全丢掉。
      final a = el.querySelector('a[href*="/archives/"]');
      if (a == null || cls.contains('ad-item')) continue;
      final titleEl = el.querySelector('.post-card-title');
      final title = titleEl?.text.trim() ?? '';
      if (title.isEmpty) continue;
      // 封面：post-card 内的 loadBannerDirect('url', ...
      String cover = '';
      for (final s in el.querySelectorAll('script')) {
        final m = RegExp("loadBannerDirect\\('([^']+)'").firstMatch(s.text);
        if (m != null) {
          cover = m.group(1)!;
          break;
        }
      }
      // ★ 2026-12-29（用户报「91吃瓜 网站更新了新 UI，现在没有封面了」）：**91吃瓜 新版把
      //   loadBannerDirect 改成 双引号 + 斜杠转义** —— 只对 91吃瓜 生效，其余 WP 站不动 ✅
      //   🛢️ 实测（`www.91cg1.com/`，2026-12-29）：首页 / 分类页 / 第 2 页 / 搜索页 4 个列表页
      //   里的 loadBannerDirect 调用**全是双引号**（单引号 0 处），且 URL 里的 `/` 写成 `\/`：
      //   ```html
      //   loadBannerDirect("https:\/\/pic.biacea.cn\/upload_01\/xiao\/20261223\/2026122320160279724.jpeg", "", document.querySelector('#post-card-133492'), …)
      //   ```
      //   上面那条单引号正则只认 `loadBannerDirect('…'` ⇒ 20 张真卡片一张封面都取不到 ⇒ 全空白。
      //   z-bg-loader-url / x-bg-loader-url / img[data-src] 在 91吃瓜 新页面里实测也是 0 处。
      if (cover.isEmpty && _f.site.name == '91吃瓜') {
        for (final s in el.querySelectorAll('script')) {
          final m = RegExp('loadBannerDirect\\("([^"]+)"').firstMatch(s.text);
          if (m != null) {
            cover = m.group(1)!.replaceAll(r'\/', '/');
            break;
          }
        }
      }
      // ★ 2026-10-27（用户实测"51吃瓜封面改版了"）：**站点已改成懒加载属性**
      //   🛢️ 实测原文（`/category/wpcz/`，2026-10-27）：
      //   ```html
      //   <div class="blog-background"
      //        z-bg-loader-url="https://pic.gyezbp.cn/upload_01/xiao/20261027/2026102717442632524.jpeg"
      //        data-no-loading="1"></div>
      //   ```
      //   ⇒ 旧的两种写法**都已失效**：`loadBannerDirect(...)` 全页只剩 1 处（那是 JS 函数定义本身，
      //     不再是每张卡的调用）；`img[data-src]` 实测 **0 次**。
      if (cover.isEmpty) {
        final bg = el.querySelector('[z-bg-loader-url]');
        cover = (bg?.attributes['z-bg-loader-url'] ?? '').replaceAll('`', '').trim();
      }
      // ★ 2026-11-01（用户实测"51吃瓜又改版了，有些卡片封面获取不到"）：**属性名多了一个 `x-` 变体**
      //   🛢️ 本机实测（`51cg1.com` 首页，2026-11-01，按 `<article>` 正确分组后统计）：
      //     25 张真文章卡的封面属性分布 =
      //       只有 `z-bg-loader-url` : 23 张 ✅（上面那层已覆盖）
      //       只有 `x-bg-loader-url` : **2 张** ❌（旧代码取不到 ⇒ 就是用户看到的空白封面）
      //       两种都有 : 0 张   两种都无 : 0 张
      //     ⚠️ 那 2 张正是**置顶/热门位**（`id=post-card-280726`、`280466`），原文：
      //     ```html
      //     <div class="blog-background"
      //          x-bg-loader-url="https://pic.gyezbp.cn/upload_01/xiao/20261030/2026103021530984834.jpeg"
      //          data-no-loading="1"></div>
      //     ```
      //   ✅ 兜底顺序：`x-bg-loader-url`（新变体）→ `z-bg-loader-url`（原）→ `img[data-src]`（更老）
      //     ⚠️ 两值**不会互相污染**：实测 25 张卡里**没有一张同时带两种**，
      //        且这 2 张的 x-bg 值都在真封面目录 `upload_01/xiao/` 下（不是广告图目录 `hc237/`），
      //        两张图实测 HTTP 200 / 91KB & 68KB ⇒ 是合法封面 ✅
      if (cover.isEmpty) {
        final xbg = el.querySelector('[x-bg-loader-url]');
        cover = (xbg?.attributes['x-bg-loader-url'] ?? '').replaceAll('`', '').trim();
      }
      // 更老的兜底（结构变化时仍有站可能给 data-src）
      if (cover.isEmpty) {
        final img = el.querySelector('img[data-src]');
        cover = img?.attributes['data-src'] ?? '';
      }
      final info = el.querySelector('.post-card-info');
      out.add(Article(
        title: title,
        url: _toRelPath(a.attributes['href'] ?? ''),
        cover: cover,
        // 卡片标题下面只显示时间：这行原来是"作者 • 日期 • 分类"，作者和分类都不要
        meta: metaDate(info?.text ?? ''),
      ));
    }

    // 51fans1：div.xqbj-list-rows（封面地址在 z-image-loader-url，值偶尔带一个反引号）
    if (out.isEmpty) {
      for (final el in doc.querySelectorAll('div.xqbj-list-rows')) {
        final a = el.querySelector('a[href*="/archives/"]');
        if (a == null) continue;
        final title = (el.querySelector('.xqbj-list-rows-image-title')?.text ?? '')
            .replaceAll(RegExp(r'\s+'), ' ')
            .trim();
        if (title.isEmpty) continue;
        final img = el.querySelector('img[z-image-loader-url]');
        final cover = (img?.attributes['z-image-loader-url'] ?? '')
            .replaceAll('`', '')
            .trim();
        // 时间：移动端文案更全（"9月29日"），桌面端只有时刻（"19:00"）→ 优先移动端
        var meta = (el
                    .querySelector('.xqbj-list-rows-bottom-tags-text.is-mobile')
                    ?.text ??
                '')
            .trim();
        if (meta.isEmpty || metaDate(meta).isEmpty) {
          final desk = (el
                      .querySelector('.xqbj-list-rows-bottom-tags-text.is-desktop')
                      ?.text ??
                  '')
              .trim();
          if (desk.isNotEmpty) meta = desk;
        }
        out.add(Article(
          title: title,
          url: _toRelPath(a.attributes['href'] ?? ''),
          cover: cover,
          meta: metaDate(meta),
        ));
      }
    }

    // ★ 2026-10-12（**追加式第三分支** —— 只在上面两支都没解析到时才走 ⇒ 对另外 4 站**零影响** ✅）：
    //   51fans1 **搜索页**用的还是同一套 `div.xqbj-list-rows`，但**标题更稳的来源是条目的
    //   `/archives/` 链接的 `title` 属性** ✅ —— 依据（本机实测 🛢️，2026-10-12）：
    //   · 把上面 A/B 两支**逐字复刻**跑同一份 `/search/黑料/` HTML：A=0、B 原始 4 个 / **收到 3 个**
    //     （另 1 个条目没有 `/archives/` 链接 = 作者卡之类 ⇒ 正确跳过 ✅），
    //     所以 51fans 现在**不是 0 条**（这条要更正 ☑️）；
    //   · 搜索页每条是这个形状（原文）：
    //     `<div class="xqbj-list-rows"><div class="xqbj-list-rows-image">
    //        <a href="/archives/184460/" title="极品福利姬 鱼子酱 性爱黑料合集 …">
    //          <div class="xqbj-list-rows-image-title text-line-ellipsis-2">…性爱<span class="highword">黑料</span>合集…</div>
    //          …<img data-image-preview="true" z-image-loader-url="`https://…jpeg`">…`
    //     ⇒ 标题取 `a[title]`（**命中词被 `<span class="highword">` 拆开**也不怕 ✅）、
    //       封面再兜一层 `img[data-src]`（除 `z-image-loader-url` 之外 ✅）。
    //   · ⚠️ 官网浏览器里能滚出 ~38 条，但**服务端 HTML 只给 ~4 条**（其余由主题 JS 追加；
    //     `/search/<kw>/2/`、`/search/<kw>/page/2/` 实测都不通 ⇒ **没有 SSR 分页** ✅）
    //     ⇒ 想对齐 38 条要另找它的加载接口（**本分支不做**，先保证"能出结果" ✅）。
    if (out.isEmpty) {
      for (final el in doc.querySelectorAll('div.xqbj-list-rows')) {
        final a = el.querySelector('a[href*="/archives/"][title]') ??
            el.querySelector('a[href*="/archives/"]');
        if (a == null) continue;
        final attrTitle =
            (a.attributes['title'] ?? '').replaceAll(RegExp(r'\s+'), ' ').trim();
        final textTitle =
            (el.querySelector('.xqbj-list-rows-image-title')?.text ?? '')
                .replaceAll(RegExp(r'\s+'), ' ')
                .trim();
        final title = attrTitle.isNotEmpty ? attrTitle : textTitle;
        if (title.isEmpty) continue;
        final img = el.querySelector('img[z-image-loader-url]') ??
            el.querySelector('img[data-src]');
        final cover = (img?.attributes['z-image-loader-url'] ??
                img?.attributes['data-src'] ??
                '')
            .replaceAll('`', '')
            .trim();
        // 时间口径与上面 B 支**完全一致**（移动端文案更全 ⇒ 优先）
        var meta = (el
                    .querySelector('.xqbj-list-rows-bottom-tags-text.is-mobile')
                    ?.text ??
                '')
            .trim();
        if (meta.isEmpty || metaDate(meta).isEmpty) {
          final desk = (el
                      .querySelector('.xqbj-list-rows-bottom-tags-text.is-desktop')
                      ?.text ??
                  '')
              .trim();
          if (desk.isNotEmpty) meta = desk;
        }
        out.add(Article(
          title: title,
          url: _toRelPath(a.attributes['href'] ?? ''),
          cover: cover,
          meta: metaDate(meta),
        ));
      }
    }

    // 去重（同页重复卡片）
    final seen = <String>{};
    return [
      for (final a in out)
        if (seen.add(a.url)) a
    ];
  }

  /// WordPress 系详情页
// 看：详情页解析出的视频/图/相关推荐条数 —— 视频=0 是播放器选择器或 data-config 变了。
@override
  Future<ArticleDetail> detail(String url) async {
    final sw = Stopwatch()..start();
    final html = await _f.text(url);
    final doc = hp.parse(html);

    // 标题：WP 模板是 .post-title，51fans1 是 .novel-title h1
    var title = doc.querySelector('.post-title')?.text.trim() ?? '';
    if (title.isEmpty) {
      title = doc.querySelector('.novel-title h1')?.text.trim() ?? '';
    }

    // 简介：文章页 meta description（实测就是本篇的剧情摘要）
    final intro =
        (doc.querySelector('meta[name="description"]')?.attributes['content'] ?? '')
            .replaceAll(RegExp(r'\s+'), ' ')
            .trim();

    String time = '';
    final timeMeta = doc.querySelector('meta[itemprop="datePublished"]');
    if (timeMeta != null) {
      time = timeMeta.attributes['content'] ?? '';
    }
    if (time.isEmpty) {
      // 51fans1：.novel-info 里"2026-08-08 11:39:00发布"
      time = metaDate(doc.querySelector('.novel-info')?.text ?? '');
    }

    final categories = <String>[];
    for (final a in doc.querySelectorAll('a[href^="/category/"]')) {
      final href = a.attributes['href'] ?? '';
      final segs = Uri.parse('https://x$href').pathSegments;
      // pathSegments: ['category', 'wpcz', '']
      for (final s in segs) {
        if (s.isNotEmpty && s != 'category') {
          if (!categories.contains(s)) categories.add(s);
          break;
        }
      }
    }

    // 正文剧照：
    // - WP 系只认 data-xkrkllgl（推广图/主题图都不在这里）
    // - 51fans1 是 .defaultimg 里 img[data-image-preview][z-image-loader-url]
    // ★ 2026-10-27（用户要求）：**91吃瓜 排除站方外宣图**（只对本站生效 ✓）
    //   🛢️ 实测（`91cg1.com/archives/126223/`，2026-10-27）：正文 20 张图里有
    //   ```
    //   [0] alt=91吃瓜外宣图 1   https://pic.hdhwqx.cn/.../2026102711434029404.jpeg
    //   [8] alt=91吃瓜外宣图 2   https://pic.hdhwqx.cn/.../2026102711434741431.jpeg
    //   ```
    //   这两张是站点自己的"回家的路"宣传长图（免翻墙入口/永久入口/App下载…），不是文章剧照。
    //   ⇒ 按 `alt`/`title` 含「外宣图」剔除；**其它 4 个 WP 站不受影响**（判据是站名）✅
    final bool dropAdImages = _f.site.name == '91吃瓜';
    bool isZhanAd(Element img) {
      final t = '${img.attributes['alt'] ?? ''} ${img.attributes['title'] ?? ''}';
      return t.contains('外宣图');
    }

    final images = <String>[];
    for (final img in doc.querySelectorAll('.post-content img')) {
      if (dropAdImages && isZhanAd(img)) continue;
      final src = img.attributes['data-xkrkllgl'] ?? '';
      if (src.startsWith('http') && !images.contains(src)) images.add(src);
    }
    if (images.isEmpty) {
      for (final img in doc.querySelectorAll('img[data-image-preview]')) {
        if (dropAdImages && isZhanAd(img)) continue;
        final src =
            (img.attributes['z-image-loader-url'] ?? '').replaceAll('`', '').trim();
        if (src.startsWith('http') && !images.contains(src)) images.add(src);
      }
    }
    // ★ 2026-10-27（用户实测"51吃瓜剧照显示不出来"）：**站点已改版，上面两层都失效**
    //   🛢️ 实测（`/archives/280368/`，2026-10-27）：
    //   `data-xkrkllgl` / `data-image-preview` / `data-src` / `defaultimg` 在整页里**各 0 次**；
    //   正文图改成这样（`z-image-loader-url` 共 25 处）：
    //   ```html
    //   <p><img alt="鱼神 2watermarked2" title="…" data-xuid="1"
    //        z-image-loader-url="https://pic.gyezbp.cn/upload_01/xiao/20261027/…jpeg"></p>
    //   ```
    //   ⇒ 新增这一层：正文里所有带 `z-image-loader-url` 的 img
    if (images.isEmpty) {
      for (final img in doc.querySelectorAll('.post-content img[z-image-loader-url]')) {
        if (dropAdImages && isZhanAd(img)) continue;
        final src =
            (img.attributes['z-image-loader-url'] ?? '').replaceAll('`', '').trim();
        if (src.startsWith('http') && !images.contains(src)) images.add(src);
      }
    }
    // 结构变化兜底：整篇都没有上面的标记时才退回 data-src/src（排除推广图）
    if (images.isEmpty) {
      for (final img in doc.querySelectorAll('.post-content img')) {
        if (dropAdImages && isZhanAd(img)) continue;
        final src = img.attributes['data-src'] ?? (img.attributes['src'] ?? '');
        if (!src.startsWith('http') || src.contains('/hc237/')) continue;
        if (!images.contains(src)) images.add(src);
      }
    }

    // 视频：正文里可能有多块 div.dplayer[data-config]（合集类文章一篇挂多个视频），
    // 全部收下来，按集数排序。每块前面通常先是一行 "视频一："、再是标题（blockquote），
    // 就近往上取最多两条短文本，用它们做序号和展示名。
    // 注意：video_h265 可能是对象（有 H265 源）也可能是空数组（无），必须类型容错。
    final videos = <ArticleVideo>[];
    var order = 0;
    for (final dp in doc.querySelectorAll('.dplayer[data-config]')) {
      order++;
      final sources = _dplayerSources(dp);
      // 就近往上找最多两条短文本（空行跳过，长正文不算）
      final texts = <String>[];
      for (var e = dp.previousElementSibling;
          e != null && texts.length < 2;
          e = e.previousElementSibling) {
        final t = e.text.trim().replaceAll(RegExp(r'\s+'), ' ');
        if (t.isEmpty || t.length > 60) continue;
        texts.add(t);
      }
      final parsed = texts.map(videoOrdinal).firstWhere((v) => v > 0, orElse: () => 0);
      final ordinal = parsed > 0 ? parsed : order;
      // 只有确实出现了"视频X："编号，才把邻近文字当标题，
      // 否则（普通单视频文章）附近的短段落会被误当标题
      final label = parsed > 0 && texts.isNotEmpty ? texts.first : '';
      videos.add(ArticleVideo(
        label: label.isEmpty ? '视频 $ordinal' : label,
        ordinal: ordinal,
        sources: sources,
      ));
    }
    // 合集文章（如 51吃瓜 /archives/277245/）：正文里没有播放器，只有一串
    // "👉点我查看详情帖"链接，真正的视频在那些子文章里 → 逐个抓回来取源，
    // 拼成本篇的"篇内视频"，选集里就能切。并发抓，不然 5 篇串行要十几秒。
    if (videos.isEmpty) {
      final subs = <MapEntry<String, String>>[]; // url -> 链接文字
      // 结构规律（不看链接文字，2026-09-30 拿 4 篇样本对齐出来的）：
      // 正文里真·子文章链接的**直接父元素是 <p>**；
      // 而"吃瓜爆料"推广在 th、上一篇/下一篇在 span.prev/span.next、
      // "相关文章"在 div.link-list（hot-news 侧栏）、版权那行是 p.content-copyright
      // （href 就是本页，被 "href == url" 排除）→ 一条父级判断就够，不用认字。
      final contentEl = doc.querySelector('.post-content');
      for (final a in contentEl?.querySelectorAll('a[href*="/archives/"]') ??
          const <Element>[]) {
        // 两道结构判定：直接父级是 <p>，且这个 <p> 是 .post-content 的直接子元素。
        // （只判第一道会把"内容标签页部件"里那个 <p><a> 也收进来，实测踩过）
        final parent = a.parent;
        if (parent == null || parent.localName != 'p') continue;
        if (parent.parent != contentEl) continue;
        final href = _toRelPath(a.attributes['href'] ?? '');
        final t = a.text.replaceAll(RegExp(r'\s+'), ' ').trim();
        if (href.isEmpty || t.isEmpty || href == url) continue;
        if (subs.any((e) => e.key == href)) continue;
        subs.add(MapEntry(href, t));
        if (subs.length >= 20) break;
      }
      // ⚠️ 这里**不预抓**子文章：只把「标题 + 地址」放进选集，用户点到哪一集
      // 才去抓那一篇的源（`videoSourcesAt`）——详情页首屏就只有 1 个请求，
      // 跟普通文章一样快；顺带好处是播放地址永远是新鲜的（auth_key 不会放旧）。
      if (subs.isNotEmpty) {
        var o = 0;
        for (final e in subs) {
          o++;
          videos.add(ArticleVideo(
            label: cleanSubTitle(e.value),
            ordinal: o,
            sources: const [],
            lazyUrl: e.key,
          ));
        }
      }
    }

    videos.sort((a, b) => a.ordinal.compareTo(b.ordinal));

    // 标签：正文/侧栏里指向 /tag/xxx/ 的链接（名称取链接文字）
    final tags = <MapEntry<String, String>>[];
    for (final a in doc.querySelectorAll('a[href*="/tag/"]')) {
      final href = a.attributes['href'] ?? '';
      final t = a.text.trim();
      if (href.isEmpty || t.isEmpty || t.length > 20) continue;
      final slug = href.split('/tag/').last.replaceAll('/', '');
      if (slug.isEmpty) continue;
      if (!tags.any((e) => e.key == slug)) tags.add(MapEntry(slug, t));
      if (tags.length >= 30) break;
    }

    // 相关推荐：尾部「热门新闻」区（显示在剧照下方）。
    // 站点可以关掉（51吃瓜 用户要求不显示）。
    // class 实际是 hot-news-section / hot-news-box / hot-news-content——并没有单独的
    // .hot-news 元素，原来的 .hot-news 选择器一条都匹配不到（区块不显示）。
    // 每条 = 一句话标题（p）+「相关文章」链接（无封面图）。
    final related = <Article>[];
    for (final el in _f.site.showRelated
        ? doc.querySelectorAll('.hot-news-content')
        : const <Element>[]) {
      final a = el.querySelector('a[href*="/archives/"]');
      if (a == null) continue;
      final href = a.attributes['href'] ?? '';
      final t = (el.querySelector('p')?.text ?? '')
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();
      if (href.isEmpty || t.isEmpty || href == url) continue;
      if (related.any((x) => x.url == _toRelPath(href))) continue;
      related.add(Article(
        title: t,
        url: _toRelPath(href),
        cover: '',
        meta: '',
      ));
      if (related.length >= 12) break;
    }

    final det = ArticleDetail(
      title: title,
      time: time,
      categories: categories,
      images: images,
      intro: intro,
      videos: videos,
      tags: tags,
      related: related,
      seriesPrefix: seriesPrefix(title),
    );
    // ★【常驻诊断】详情解析结果：站名 + path(截 80) + 视频/图/相关条数 + 耗时 ✓（**不打完整 URL** ☠）
    if (AppSettings.i.logConsole) debugPrint('[DETAIL] ${_f.site.name} path=${url.length <= 80 ? url : url.substring(0, 80)} 视频=${det.videos.length} 图=${det.images.length} 相关=${det.related.length} ms=${sw.elapsedMilliseconds}');
    return det;
  }
}

// ===== 本站档案（2026-10-03 从 lib/sites.dart 的 kSites 下放 ✓）=====

/// 本站档案：51吃瓜
const SiteEntry kSite01 = SiteEntry(
    name: '51吃瓜',
    template: SiteTemplate.wordpress,
    iconUrl: '/favicon.ico',
    // ★ 2026-10-12：**内置图标**（用户提供了本站 favicon.ico 90x90 ⇒ 转 128x128 PNG ✅）
    //   —— 站点图标一律只走内置资源、不联网取（`main.dart`/`site_admin.dart` 已无 `FetchedImage` ✅）
    assetIcon: 'assets/site_icons/51chigua.png',
    // 用户要求：51吃瓜 详情页不显示「相关推荐」（它那个热闻区是纯文字链）
    showRelated: false,
    // 固定用这个：2026-09-29 实测 /category/wpcz/ 返回 200 + 25 篇文章（真站）
    hosts: ['51cg1.com'],
    // 顺序 = 站点导航原顺序（27 个，2026-09-30 实测首页导航）
    // ★ 2026-11-01（用户要求"检查 51 站点有没有新增分类或减少分类"）：**站点新增了「瓜友点播」**
    //   🛢️ 实测（`51cg1.com` 首页导航，2026-11-01）：
    //     · 站点 `/category/` 链接共 **28 个**，代码登记 27 个 ⇒ **新发现 1 个：`qghj` = 瓜友点播**；
    //     · 无"代码有、站点已删"的分类（27 个全部仍存在 ✅）；无名称变更 ✅
    //     · 导航位置：在「吃瓜榜单(mrdg)」之后、「热门大瓜(rdsj)」之前 —— 照站点原顺序插入 ✅
    //     · 探活：`/category/qghj/` = **HTTP 200 / 25 张卡**；`/category/qghj/2/` = **HTTP 200** ✅
    categories: [
      SiteTab('wpcz', '今日吃瓜'),
      SiteTab('xsxy', '学生校园'),
      SiteTab('whhl', '网红黑料'),
      SiteTab('rdsj', '热门大瓜'),
      SiteTab('mrdg', '吃瓜榜单'),
      SiteTab('qghj', '瓜友点播'), // ★ 2026-11-01 新增（站点本次新增的分类）
      SiteTab('bkdg', '必看大瓜'),
      SiteTab('cbdj', 'AI成人短剧'),
      SiteTab('ysyl', '成人视频'),
      SiteTab('mrds', '每日大赛'),
      SiteTab('lldd', '伦理道德'),
      SiteTab('gcjq', '国产视频'),
      SiteTab('thjx', '探花精选'),
      SiteTab('whhj', '网黄合集'),
      SiteTab('snsn', '骚男骚女'),
      SiteTab('whmx', '明星爆料'),
      SiteTab('hwcg', '海外吃瓜'),
      SiteTab('rrcg', '人人吃瓜'),
      SiteTab('ldcg', '领导干部'),
      SiteTab('jpll', '软萌甜妹'),
      SiteTab('sjb', '竞技吃瓜'),
      SiteTab('qubk', '吃瓜看戏'),
      SiteTab('dcbq', '擦边撩骚'),
      SiteTab('zzs', '性爱技巧'),
      SiteTab('cgxw', '吃瓜新闻'),
      SiteTab('yczq', '原创博主'),
      SiteTab('51djc', '51剧场'),
      SiteTab('51hd', '往期活动'),
    ],
    color: Color(0xFFFF6B6B),
  );

/// 本站档案：每日大赛
const SiteEntry kSite02 = SiteEntry(
    name: '每日大赛',
    template: SiteTemplate.wordpress,
    iconUrl: '/favicon.ico',
    assetIcon: 'assets/site_icons/mrds.png', // ★ 2026-10-12 内置图标（抓一次、零网络 ✅）
    hosts: ['www.mrds66.com'],
    categories: [
      SiteTab('mrds', '每日大赛'),
      SiteTab('ztds', '主题大赛'),
      SiteTab('rstt', '热搜吃瓜'),
      SiteTab('xazd', '校园学生'),
      SiteTab('blyp', '必撸大赛'),
      SiteTab('fctg', '反差泄密'),
      SiteTab('mhds', '网红黑料'),
      SiteTab('lqdp', '猎奇重口'),
      SiteTab('jdsj', 'AV看片'),
      SiteTab('mxwh', '明星大赛'),
      SiteTab('smdh', '动漫之家'),
      SiteTab('dypd', '影视国漫'),
      SiteTab('mtds', 'cos写真'),
      SiteTab('ysds', '声控ASMR'),
      SiteTab('czds', '寸止挑战'),
      SiteTab('hjds', '混剪PMV'),
      SiteTab('tgds', '原创投稿'),
      SiteTab('omjp', '欧美精品'),
      SiteTab('qwcs', '全网参赛'),
      SiteTab('aijc', 'AI剧场'),
    ],
    color: Color(0xFF7C4DFF),
  );

/// 本站档案：91吃瓜
const SiteEntry kSite03 = SiteEntry(
    name: '91吃瓜',
    template: SiteTemplate.wordpress,
    iconUrl: '/favicon.ico',
    assetIcon: 'assets/site_icons/91chigua.png', // ★ 2026-10-12 内置图标（抓一次、零网络 ✅）
    // 2026-09-29 实测：/category/zxcghl/ 会 302 到 www.91cg1.com 后返回 30 篇文章（同模板站）
    hosts: ['91cg1.com', 'www.91cg1.com'],
    // ★ 2026-12-29（用户：「网站分类变了你就修啊」）：**照 91cg1.com 新 UI 导航原顺序重新登记** ✅
    //   🛢️ 实测（`www.91cg1.com/` 首页 `#navbar` + `#menu-menu-1`，2026-12-29 存页分析）：
    //     · 新增 4 个：`stjx`（ST精选）、`wish`（求瓜心愿墙）、`contribution`（投稿中心）、`xyjj`（校园禁忌）
    //     · 删除 1 个：`xsjlb`（师生专栏）—— 实测 HTTP 404，站点已下架
    //     · 改名 1 个：`sstp` 站方现在叫「实时监控」（原登记「实时偷拍」）
    //     · 其余 21 个 slug 全在，`/category/<slug>/` 实测 200 ✅
    //   ⚠️ 只有 2 个新分类是**文章列表**，进了 tab：
    //        `stjx` → 30 条、`xyjj` → 30 条（封面 30/30 都能取到）✅
    //      另外 2 个是**站方功能页、不是文章列表**，没进 tab（加进来只会是空列表）：
    //        `wish`（求瓜心愿墙）→ 页面是心愿记录卡 `<article class="record-card">`，0 张 `post-card`；
    //        `contribution`（投稿中心）→ 纯入口/表单页，0 张文章卡。
    //      `91严选` 那组是静态页/外链（/app1.html 等），同样不是分类、不进 tab。
    //   ⚠️ 站方把分类分了组（午夜影院 / 91吃瓜TOP榜 / 91热瓜追踪 / 91瓜友爆料 / 91特辑 / 私密精选），
    //      App 这里继续**平铺 tab**（与旧版、51吃瓜 同一形态）；顺序 = 站点导航顺序：
    //      直达 6 个 → 午夜影院 4 个 → TOP榜 2 个 → 热瓜追踪 4 个 → 瓜友爆料 3 个 → 91特辑 3 个 → 私密精选 2 个
    categories: [
      SiteTab('zxcghl', '今日吃瓜'),
      SiteTab('dydj', 'AI短剧'),
      SiteTab('stjx', 'ST精选'), // ★ 2026-12-29 新增
      SiteTab('mrds', '每日大赛'),
      SiteTab('sstp', '实时监控'), // ★ 2026-12-29 改名（原「实时偷拍」）
      SiteTab('rsdg', '最高点击'),
      // 午夜影院
      SiteTab('lpsd', '深夜撸片'),
      SiteTab('hjll', '海角乱伦'),
      SiteTab('91th', '91探花'),
      SiteTab('crdm', '成人动漫'),
      // 91吃瓜TOP榜
      SiteTab('zdtop', '91周榜'),
      SiteTab('ydtop', '91月榜'),
      // 91热瓜追踪
      SiteTab('bcdg', '必吃大瓜'),
      SiteTab('whhl', '网红黑料'),
      SiteTab('mxhl', '明星黑料'),
      SiteTab('qwys', '社会奇闻'),
      // 91瓜友爆料
      SiteTab('xyjj', '校园禁忌'), // ★ 2026-12-29 新增
      SiteTab('fclv', '反差靓女'),
      SiteTab('tgqg', '投稿求瓜'),
      // 91特辑
      SiteTab('gcwh', '网黄合集'),
      SiteTab('aikj', '明星AI'),
      SiteTab('sports-live', '体育直播'), // 2026-12-29：站方把它从顶部移到了「91特辑」组后面
      // 私密精选
      SiteTab('zptp', '自拍偷拍'),
      SiteTab('lqzk', '猎奇重口'),
    ],
    color: Color(0xFF2F80ED),
  );

/// 本站档案：911爆料网
const SiteEntry kSite04 = SiteEntry(
    name: '911爆料网',
    template: SiteTemplate.wordpress,
    iconUrl: '/favicon-v4.ico',
    assetIcon: 'assets/site_icons/911bl.png', // ★ 2026-10-12 内置图标（抓一次、零网络 ✅）
    // 2026-09-29 实测：/category/jrgb/ 会跳到 CloudFront 域名后返回 52 篇文章（同模板站）
    hosts: ['911bl.com', 'd3gn4v6ng8b20o.cloudfront.net'],
    categories: [
      SiteTab('jrgb', '今日大瓜'),
      SiteTab('aidj', 'AI短剧'),
      SiteTab('shijiebei', '优先投放区'),
      SiteTab('mrds', '每日大赛'),
      SiteTab('hjsq', '海角社区'),
      SiteTab('crfys', '午夜剧场'),
      SiteTab('dmhv', '动漫天堂'),
      SiteTab('sgpjs', '水果派解说'),
      SiteTab('rmgb', '独家爆料'),
      SiteTab('rlph', '黑料排行'),
      SiteTab('ssdbl', '热点吃瓜'),
      SiteTab('xyss', '校园吃瓜'),
      SiteTab('bgzq', '反差爆料'),
      SiteTab('whbl', '网红黑料'),
      SiteTab('mxhl', '明星吃瓜'),
      SiteTab('blqw', '猎奇吃瓜'),
      SiteTab('tksm', '偷窥泄密'),
      SiteTab('zksr', 'SM专区'),
      SiteTab('ntll', '男男女女'),
      SiteTab('thjx', '探花经典'),
      SiteTab('fljq', '福利视频'),
      SiteTab('crlz', '网黄专辑'),
      SiteTab('slec', '影视床戏'),
      SiteTab('kpzj', '看片专辑'),
      SiteTab('mjmsjb', '世界杯黑料'),
      SiteTab('zqbb', '世界杯宝贝'),
    ],
    color: Color(0xFF27AE60),
  );

/// 本站档案：51fans
const SiteEntry kSite05 = SiteEntry(
    name: '51fans',
    template: SiteTemplate.wordpress, // 同 WordPress 系（/category/{slug}/ + DPlayer），解析器兼容其卡片结构
    iconUrl: '/favicon.ico',
    assetIcon: 'assets/site_icons/51fans.png', // ★ 2026-10-12 内置图标（抓一次、零网络 ✅）
    hosts: ['51fans1.com'],
    // 顺序 = 站点导航（#navbar 里的「全部分类」组）原顺序，别自己排：
    // 51fans首页、51fans热门、今日更新、我的订阅、网黄精选、国产专栏、原创投稿、
    // 主题合集、AI短剧、成人综艺、探花大神、乱伦禁忌、吃瓜黑料、AV鉴赏、里番动漫、官方公告板
    // （首页/我的订阅不放 tab：一个是首页、一个要登录）
    categories: [
      SiteTab('/order/hot/', '热门'),
      SiteTab('/order/today/', '今日更新'),
      SiteTab('txwh', '网黄精选'),
      SiteTab('txfc', '国产专栏'),
      SiteTab('txyc', '原创投稿'),
      SiteTab('ztds', '主题合集'),
      SiteTab('aidj', 'AI短剧'),
      SiteTab('txzy', '成人综艺'),
      SiteTab('thtp', '探花大神'),
      SiteTab('txll', '乱伦禁忌'),
      SiteTab('txhl', '吃瓜黑料'),
      SiteTab('txav', 'AV鉴赏'),
      SiteTab('txdm', '里番动漫'),
      SiteTab('yczm', '官方公告板'),
    ],
    color: Color(0xFFE91E63),
  );
