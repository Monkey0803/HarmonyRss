/*
 * Discover.ets — 「发现与推荐」的领域模型与本地精选目录。
 *
 * 目录提供内置副本及在线更新；分类、标签、热度用于本地筛选与排序。
 * 各源仅在用户手动检测或点击订阅时抓取，检测与订阅共用地址解析能力。
 */

/** 发现页分类 / 主题的语义 id（与界面文案解耦，便于单测）。 */
export class DiscoverCategory {
  static readonly ALL: string = 'all';
  /** 本地热度榜（按 popularity 排序，不联网）。 */
  static readonly HOT: string = 'hot';
  static readonly TECH: string = 'tech';
  static readonly DESIGN: string = 'design';
  static readonly BUSINESS: string = 'business';
  static readonly SCIENCE: string = 'science';
  static readonly INDIE: string = 'indie';
  static readonly CN: string = 'cn';
  /** 界面展示顺序（all / hot 之外的主题）。 */
  static readonly TOPICS: string[] = [
    DiscoverCategory.TECH,
    DiscoverCategory.DESIGN,
    DiscoverCategory.BUSINESS,
    DiscoverCategory.SCIENCE,
    DiscoverCategory.INDIE,
    DiscoverCategory.CN
  ];
}

/** 一条精选订阅源。 */
export class DiscoverFeed {
  readonly title: string;
  readonly feedUrl: string;
  readonly siteUrl: string;
  /** 主分类（DiscoverCategory 的 id）。 */
  readonly category: string;
  /** 主题标签：既用于跨分类筛选，也用于「相似源」推荐。 */
  readonly tags: string[];
  /** 0–100 的本地热度（人工维护的固定值，不联网、不随使用变化）。 */
  readonly popularity: number;

  constructor(title: string, feedUrl: string, siteUrl: string,
    category: string, tags: string[], popularity: number) {
    this.title = title;
    this.feedUrl = feedUrl;
    this.siteUrl = siteUrl;
    this.category = category;
    this.tags = tags;
    this.popularity = popularity;
  }
}

/**
 * 内置精选目录。
 *
 * 说明：这里只收录公开、长期稳定提供 RSS / Atom / JSON Feed 的站点；
 * 目录地址固定，保证「发现」页离线可用；未手动检测或订阅前不抓取各源。
 */
export class DiscoverCatalog {
  static readonly FEEDS: DiscoverFeed[] = [
    // ---- 科技 ----
    new DiscoverFeed('The Verge', 'https://www.theverge.com/rss/index.xml',
      'https://www.theverge.com', DiscoverCategory.TECH, ['tech', 'news'], 96),
    new DiscoverFeed('Hacker News', 'https://news.ycombinator.com/rss',
      'https://news.ycombinator.com', DiscoverCategory.TECH, ['tech', 'community'], 95),
    new DiscoverFeed('Ars Technica', 'https://feeds.arstechnica.com/arstechnica/index',
      'https://arstechnica.com', DiscoverCategory.TECH, ['tech', 'research'], 90),
    new DiscoverFeed('TechCrunch', 'https://techcrunch.com/feed/',
      'https://techcrunch.com', DiscoverCategory.TECH, ['tech', 'startup'], 82),
    new DiscoverFeed('Wired', 'https://www.wired.com/feed/rss',
      'https://www.wired.com', DiscoverCategory.TECH, ['tech', 'culture'], 80),
    new DiscoverFeed('MIT Technology Review', 'https://www.technologyreview.com/feed/',
      'https://www.technologyreview.com', DiscoverCategory.TECH, ['tech', 'research'], 78),
    new DiscoverFeed('Hacker Noon', 'https://hackernoon.com/feed',
      'https://hackernoon.com', DiscoverCategory.TECH, ['tech', 'dev'], 60),
    // ---- 设计 ----
    new DiscoverFeed('Smashing Magazine', 'https://www.smashingmagazine.com/feed/',
      'https://www.smashingmagazine.com', DiscoverCategory.DESIGN, ['design', 'web'], 75),
    new DiscoverFeed('Nielsen Norman Group', 'https://www.nngroup.com/feed/rss/',
      'https://www.nngroup.com', DiscoverCategory.DESIGN, ['design', 'ux', 'research'], 72),
    new DiscoverFeed('UX Collective', 'https://uxdesign.cc/feed',
      'https://uxdesign.cc', DiscoverCategory.DESIGN, ['design', 'ux'], 70),
    new DiscoverFeed('A List Apart', 'https://alistapart.com/main/feed/',
      'https://alistapart.com', DiscoverCategory.DESIGN, ['design', 'web'], 65),
    // ---- 商业 ----
    new DiscoverFeed('Fast Company', 'https://www.fastcompany.com/rss',
      'https://www.fastcompany.com', DiscoverCategory.BUSINESS, ['business', 'culture'], 60),
    // ---- 科学 ----
    new DiscoverFeed('Nature', 'https://www.nature.com/nature.rss',
      'https://www.nature.com', DiscoverCategory.SCIENCE, ['science', 'research'], 85),
    new DiscoverFeed('Quanta Magazine', 'https://www.quantamagazine.org/feed/',
      'https://www.quantamagazine.org', DiscoverCategory.SCIENCE, ['science', 'research'], 78),
    new DiscoverFeed('ScienceDaily', 'https://www.sciencedaily.com/rss/all.xml',
      'https://www.sciencedaily.com', DiscoverCategory.SCIENCE, ['science'], 60),
    // ---- 独立博客 ----
    new DiscoverFeed('Daring Fireball', 'https://daringfireball.net/feeds/main',
      'https://daringfireball.net', DiscoverCategory.INDIE, ['indie', 'apple', 'tech'], 82),
    new DiscoverFeed('Simon Willison', 'https://simonwillison.net/atom/everything/',
      'https://simonwillison.net', DiscoverCategory.INDIE, ['indie', 'dev', 'ai'], 76),
    new DiscoverFeed('Julia Evans', 'https://jvns.ca/atom.xml',
      'https://jvns.ca', DiscoverCategory.INDIE, ['indie', 'dev'], 70),
    new DiscoverFeed('Kottke', 'https://feeds.kottke.org/main',
      'https://kottke.org', DiscoverCategory.INDIE, ['indie', 'culture'], 65),
    new DiscoverFeed('Brent Simmons', 'https://inessential.com/feed.json',
      'https://inessential.com', DiscoverCategory.INDIE, ['indie', 'apple', 'dev'], 58),
    // ---- 中文 ----
    new DiscoverFeed('少数派', 'https://sspai.com/feed',
      'https://sspai.com', DiscoverCategory.CN, ['cn', 'tech', 'productivity'], 88),
    new DiscoverFeed('阮一峰的网络日志', 'https://www.ruanyifeng.com/blog/atom.xml',
      'https://www.ruanyifeng.com', DiscoverCategory.CN, ['cn', 'dev', 'indie'], 85),
    new DiscoverFeed('肘子的 Swift 记事本', 'https://fatbobman.com/zh/rss.xml',
      'https://fatbobman.com/zh/', DiscoverCategory.CN, ['cn', 'tech', 'indie', 'apple', 'dev'], 70),
    new DiscoverFeed('V2EX', 'https://www.v2ex.com/index.xml',
      'https://www.v2ex.com', DiscoverCategory.CN, ['cn', 'tech', 'community'], 72),
    new DiscoverFeed('Hacker News 中文', 'https://hn.buzzing.cc/feed.xml',
      'https://hn.buzzing.cc', DiscoverCategory.CN, ['cn', 'tech', 'community'], 74),
    new DiscoverFeed('爱范儿', 'https://www.ifanr.com/feed',
      'https://www.ifanr.com', DiscoverCategory.CN, ['cn', 'tech'], 65),
    new DiscoverFeed('极客公园', 'https://www.geekpark.net/rss',
      'https://www.geekpark.net', DiscoverCategory.CN, ['cn', 'tech', 'startup'], 62),
    // ---- 新增精选源；线上目录与此内置副本同步维护 ----
    new DiscoverFeed('GitHub Blog', 'https://github.blog/feed/',
      'https://github.blog', DiscoverCategory.TECH, ['tech', 'dev'], 78),
    new DiscoverFeed('Cloudflare Blog', 'https://blog.cloudflare.com/rss/',
      'https://blog.cloudflare.com', DiscoverCategory.TECH, ['tech', 'web', 'dev'], 74),
    new DiscoverFeed('Mozilla Hacks', 'https://hacks.mozilla.org/feed/',
      'https://hacks.mozilla.org', DiscoverCategory.TECH, ['tech', 'web', 'dev'], 70),
    new DiscoverFeed('The GitHub Changelog', 'https://github.blog/changelog/feed/',
      'https://github.blog/changelog', DiscoverCategory.TECH, ['tech', 'dev'], 65),
    new DiscoverFeed('9to5Mac', 'https://9to5mac.com/feed/',
      'https://9to5mac.com', DiscoverCategory.TECH, ['tech', 'apple'], 68),
    new DiscoverFeed('MacRumors', 'https://feeds.macrumors.com/MacRumors-All',
      'https://www.macrumors.com', DiscoverCategory.TECH, ['tech', 'apple'], 70),
    new DiscoverFeed('Engadget', 'https://www.engadget.com/rss.xml',
      'https://www.engadget.com', DiscoverCategory.TECH, ['tech', 'news'], 75),
    new DiscoverFeed('BBC World', 'https://feeds.bbci.co.uk/news/world/rss.xml',
      'https://www.bbc.com/news/world', DiscoverCategory.BUSINESS, ['news'], 75),
    new DiscoverFeed('The Guardian World', 'https://www.theguardian.com/world/rss',
      'https://www.theguardian.com/world', DiscoverCategory.BUSINESS, ['news'], 72),
    new DiscoverFeed('NPR News', 'https://feeds.npr.org/1001/rss.xml',
      'https://www.npr.org', DiscoverCategory.BUSINESS, ['news'], 70),
    new DiscoverFeed('NASA', 'https://www.nasa.gov/feed/',
      'https://www.nasa.gov', DiscoverCategory.SCIENCE, ['science', 'research'], 73),
    new DiscoverFeed('ESA Science', 'https://www.esa.int/rss/science.rss',
      'https://www.esa.int', DiscoverCategory.SCIENCE, ['science', 'research'], 65),
    new DiscoverFeed('PLOS Blogs', 'https://theplosblog.plos.org/feed/',
      'https://theplosblog.plos.org', DiscoverCategory.SCIENCE, ['science', 'research'], 58),
    new DiscoverFeed('The Marginalian', 'https://www.themarginalian.org/feed/',
      'https://www.themarginalian.org', DiscoverCategory.INDIE, ['indie', 'culture'], 66)
  ];
}
