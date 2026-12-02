/* 模拟目录网络失败，使用独立偏好库验证缓存与内置目录两级回退。 */
import { describe, it, expect, afterEach } from '@ohos/hypium';
import { abilityDelegatorRegistry } from '@kit.TestKit';
import { preferences } from '@kit.ArkData';
import { common } from '@kit.AbilityKit';
import { DiscoverCatalog } from '../../../main/ets/model/Discover';
import { DiscoverCatalogService } from '../../../main/ets/service/DiscoverCatalogService';
import { DiscoverService } from '../../../main/ets/service/DiscoverService';
import { HttpClient, HttpOptions, HttpResponse } from '../../../main/ets/service/HttpClient';
import { PreferencesConstants } from '../../../main/ets/common/constants/PreferencesConstants';
import { TestContext } from './TestContext';

const STORE_NAME: string = 'discover-catalog-fallback-test';

interface CachedFeedRecord {
  title: string;
  feedUrl: string;
  siteUrl: string;
  category: string;
  tags: string[];
  popularity: number;
}

class FailingCatalogClient extends HttpClient {
  async getText(url: string, options: HttpOptions = new HttpOptions()): Promise<HttpResponse> {
    throw new Error('simulated catalog network failure');
  }
}

function catalogJson(): string {
  const feeds: CachedFeedRecord[] = [];
  for (let i = 0; i < 30; i += 1) {
    feeds.push({
      title: 'Cached source ' + i,
      feedUrl: 'https://cached.example/feed/' + i,
      siteUrl: 'https://cached.example',
      category: 'tech',
      tags: ['tech'],
      popularity: 50
    });
  }
  return JSON.stringify({ version: 1, feeds: feeds });
}

export default function discoverCatalogFallbackTest() {
  describe('DiscoverCatalogFallback', () => {
    afterEach(() => {
      DiscoverService.setCatalog([]);
      DiscoverService.setDeletedSources([]);
    });

    it('keeps_cached_catalog_after_forced_refresh_failure', 0, async () => {
      const injected: common.UIAbilityContext | undefined = TestContext.value;
      const context: common.Context = injected !== undefined
        ? injected : abilityDelegatorRegistry.getAbilityDelegator().getAppContext();
      const store: preferences.Preferences = await preferences.getPreferences(context, STORE_NAME);
      store.putSync(PreferencesConstants.KEY_DISCOVER_CATALOG, catalogJson());
      store.putSync(PreferencesConstants.KEY_DISCOVER_CATALOG_AT, Date.now());
      await store.flush();
      DiscoverService.setCatalog([]);
      const service: DiscoverCatalogService = new DiscoverCatalogService(new FailingCatalogClient(), STORE_NAME);
      await service.open(context);
      expect(service.ready).assertTrue();
      expect(DiscoverService.all()[0].title).assertEqual('Cached source 0');
      await service.refresh(true);
      expect(service.refreshFailed).assertTrue();
      expect(DiscoverService.all().length).assertEqual(30);
      expect(DiscoverService.all()[0].title).assertEqual('Cached source 0');
    });

    it('keeps_builtin_catalog_when_no_cache_and_network_fails', 0, async () => {
      const injected: common.UIAbilityContext | undefined = TestContext.value;
      const context: common.Context = injected !== undefined
        ? injected : abilityDelegatorRegistry.getAbilityDelegator().getAppContext();
      const store: preferences.Preferences = await preferences.getPreferences(context, STORE_NAME);
      store.putSync(PreferencesConstants.KEY_DISCOVER_CATALOG, '');
      store.putSync(PreferencesConstants.KEY_DISCOVER_CATALOG_AT, 0);
      await store.flush();
      DiscoverService.setCatalog([]);
      const service: DiscoverCatalogService = new DiscoverCatalogService(new FailingCatalogClient(), STORE_NAME);
      await service.open(context);
      expect(service.ready).assertTrue();
      expect(service.refreshFailed).assertTrue();
      expect(DiscoverService.all().length).assertEqual(DiscoverCatalog.FEEDS.length);
      expect(DiscoverService.all()[0].title).assertEqual(DiscoverCatalog.FEEDS[0].title);
    });
  });
}
