import { describe, it, expect, afterEach } from '@ohos/hypium';
import { preferences } from '@kit.ArkData';
import { DiscoverCatalog, DiscoverCategory, DiscoverFeed } from '../../../main/ets/model/Discover';
import { FeedSource } from '../../../main/ets/model/Feed';
import { DiscoverCatalogService } from '../../../main/ets/service/DiscoverCatalogService';
import { DiscoverService, matchingDiscoverSubscriptionIds } from '../../../main/ets/service/DiscoverService';
import { DiscoverDeletedStorage, DiscoverDeletedPreferences, decodeDeletedSources } from '../../../main/ets/service/DiscoverDeletedStorage';
import { TestContext } from './TestContext';

class DiscoverDeletionMemoryStore implements DiscoverDeletedStorage {
  encoded: string = '[]';
  failRead: boolean = false;
  failSave: boolean = false;
  saveCount: number = 0;
  async read(): Promise<string[]> {
    if (this.failRead) { throw new Error('read fixture'); }
    return decodeDeletedSources(this.encoded);
  }
  async save(keys: string[]): Promise<void> {
    this.saveCount++;
    if (this.failSave) { throw new Error('save fixture'); }
    this.encoded = JSON.stringify(keys);
  }
}

class DiscoverDeletionDelayedStore implements DiscoverDeletedStorage {
  complete: () => void = (): void => {};
  saves: number = 0;
  async read(): Promise<string[]> { return []; }
  async save(keys: string[]): Promise<void> {
    this.saves++;
    await new Promise<void>((resolve: () => void): void => { this.complete = resolve; });
  }
}

function deletionCatalog(): DiscoverFeed[] {
  return [
    new DiscoverFeed('Upper', 'https://example.com/Feed', 'https://example.com', 'tech', ['tech'], 90),
    new DiscoverFeed('Lower', 'https://example.com/feed', 'https://example.com', 'tech', ['tech'], 80),
    new DiscoverFeed('Other', 'https://other.example/rss', 'https://other.example', 'tech', ['tech'], 70)
  ];
}

export default function discoverDeletionTest() {
  describe('DiscoverDeletion', () => {
    afterEach(() => {
      DiscoverService.setDeletedSources([]);
      DiscoverService.setCatalog(DiscoverCatalog.FEEDS);
    });

    it('normalizes_keys_without_folding_paths_or_nested_query_urls', 0, () => {
      const keys: string[] = decodeDeletedSources('["https://www.Example.com/Feed/", "example.com/Feed", "", "example.com/feed", "example.com/rss?url=https://Other.com/Case"]');
      expect(keys.length).assertEqual(3);
      expect(keys[0]).assertEqual('example.com/Feed');
      expect(keys[1]).assertEqual('example.com/feed');
      expect(keys[2]).assertEqual('example.com/rss?url=https://Other.com/Case');
      expect(decodeDeletedSources('["example.com:443/Feed"]')[0]).assertEqual('example.com:443/Feed');
    });

    it('deletion_filters_all_search_hot_recommendations_and_survives_reload', 0, async () => {
      const store: DiscoverDeletionMemoryStore = new DiscoverDeletionMemoryStore();
      const service: DiscoverCatalogService = new DiscoverCatalogService();
      DiscoverService.setCatalog(deletionCatalog());
      expect(await service.loadDeletedSources(store)).assertTrue();
      expect(await service.removeSource('https://www.example.com/Feed/')).assertTrue();
      expect(DiscoverService.all().length).assertEqual(2);
      expect(DiscoverService.filter(DiscoverCategory.ALL, 'Upper').length).assertEqual(0);
      expect(DiscoverService.filter(DiscoverCategory.HOT, '').length).assertEqual(2);
      const existing: FeedSource[] = [new FeedSource('seed', 'Tech', 'https://seed.example/rss', '', '')];
      const sections = DiscoverService.sections('all', '', existing, 6);
      expect(sections.recommended.every((feed: DiscoverFeed): boolean => feed.title !== 'Upper')).assertTrue();
      expect(sections.catalog.every((feed: DiscoverFeed): boolean => feed.title !== 'Upper')).assertTrue();
      DiscoverService.setCatalog(deletionCatalog());
      expect(DiscoverService.all().length).assertEqual(2);
      DiscoverService.setDeletedSources([]);
      const restarted: DiscoverCatalogService = new DiscoverCatalogService();
      expect(restarted.ready).assertFalse();
      expect(await restarted.loadDeletedSources(store)).assertTrue();
      expect(DiscoverService.isDeleted('https://example.com/Feed')).assertTrue();
      expect(DiscoverService.isDeleted('https://example.com/feed')).assertFalse();
      expect(await restarted.removeSource(DiscoverCatalog.FEEDS[0].feedUrl)).assertTrue();
      DiscoverService.setCatalog([]);
      expect(DiscoverService.isDeleted('https://example.com/Feed')).assertTrue();
      expect(DiscoverService.all().length).assertEqual(DiscoverCatalog.FEEDS.length - 1);
    });

    it('storage_failure_keeps_visible_catalog_and_revision_then_retry_succeeds', 0, async () => {
      const store: DiscoverDeletionMemoryStore = new DiscoverDeletionMemoryStore();
      const service: DiscoverCatalogService = new DiscoverCatalogService();
      DiscoverService.setCatalog(deletionCatalog());
      await service.loadDeletedSources(store);
      const revision: number = service.revision;
      store.failSave = true;
      expect(await service.removeSource('https://example.com/Feed')).assertFalse();
      expect(service.revision).assertEqual(revision);
      expect(DiscoverService.all().length).assertEqual(3);
      expect(service.removing).assertFalse();
      store.failSave = false;
      expect(await service.removeSource('https://example.com/Feed')).assertTrue();
      expect(DiscoverService.all().length).assertEqual(2);
      expect(service.revision > revision).assertTrue();
      expect(await service.removeSource('https://example.com/Feed')).assertTrue();
      expect(store.saveCount).assertEqual(2);
    });

    it('restores_hidden_sources_only_after_save_succeeds', 0, async () => {
      const store: DiscoverDeletionMemoryStore = new DiscoverDeletionMemoryStore();
      const service: DiscoverCatalogService = new DiscoverCatalogService();
      DiscoverService.setCatalog(deletionCatalog());
      await service.loadDeletedSources(store);
      await service.removeSource('https://example.com/Feed');
      expect(service.hiddenCount).assertEqual(1);
      store.failSave = true;
      expect(await service.restoreHiddenSources()).assertFalse();
      expect(service.hiddenCount).assertEqual(1);
      expect(DiscoverService.isDeleted('https://example.com/Feed')).assertTrue();
      store.failSave = false;
      expect(await service.restoreHiddenSources()).assertTrue();
      expect(service.hiddenCount).assertEqual(0);
      expect(DiscoverService.isDeleted('https://example.com/Feed')).assertFalse();
      const reopened: DiscoverCatalogService = new DiscoverCatalogService();
      await reopened.loadDeletedSources(store);
      expect(reopened.hiddenCount).assertEqual(0);
    });

    it('unreadable_or_corrupt_deletions_never_mark_catalog_ready', 0, async () => {
      const store: DiscoverDeletionMemoryStore = new DiscoverDeletionMemoryStore();
      const service: DiscoverCatalogService = new DiscoverCatalogService();
      store.failRead = true;
      expect(await service.loadDeletedSources(store)).assertFalse();
      expect(service.ready).assertFalse();
      expect(service.loadFailed).assertTrue();
      expect(await service.removeSource('https://example.com/Feed')).assertFalse();
      store.failRead = false;
      store.encoded = '[42]';
      expect(await service.loadDeletedSources(store)).assertFalse();
      store.encoded = '[]';
      expect(await service.loadDeletedSources(store)).assertTrue();
      expect(service.ready).assertTrue();
      expect(service.loadFailed).assertFalse();
    });

    it('duplicate_click_does_not_queue_two_writes_or_publish_before_save', 0, async () => {
      const store: DiscoverDeletionDelayedStore = new DiscoverDeletionDelayedStore();
      const service: DiscoverCatalogService = new DiscoverCatalogService();
      await service.loadDeletedSources(store);
      const first: Promise<boolean> = service.removeSource('https://example.com/Feed');
      expect(service.removing).assertTrue();
      expect(DiscoverService.isDeleted('https://example.com/Feed')).assertFalse();
      expect(await service.removeSource('https://example.com/Feed')).assertFalse();
      expect(store.saves).assertEqual(1);
      store.complete();
      expect(await first).assertTrue();
      expect(DiscoverService.isDeleted('https://example.com/Feed')).assertTrue();
    });

    it('matches_all_normalized_subscriptions_but_not_same_site_or_case_variant', 0, () => {
      const feeds: FeedSource[] = [
        new FeedSource('one', 'Upper', 'https://example.com/Feed', '', ''),
        new FeedSource('two', 'Duplicate', 'http://www.example.com/Feed/', '', ''),
        new FeedSource('three', 'Lower', 'https://example.com/feed', '', ''),
        new FeedSource('four', 'Other', 'https://example.com/other', '', ''),
        new FeedSource('port', 'Other server', 'https://example.com:8443/Feed', '', '')
      ];
      const ids: string[] = matchingDiscoverSubscriptionIds('https://example.com/Feed', feeds);
      expect(ids.join(',')).assertEqual('one,two');
      expect(matchingDiscoverSubscriptionIds('https://example.com:8443/Feed', feeds).join(',')).assertEqual('port');
      expect(matchingDiscoverSubscriptionIds('https://missing.example/rss', feeds).length).assertEqual(0);
    });

    it('deleting_nondefault_port_does_not_hide_default_port_and_survives_restart', 0, async () => {
      const store: DiscoverDeletionMemoryStore = new DiscoverDeletionMemoryStore();
      const service: DiscoverCatalogService = new DiscoverCatalogService();
      await service.loadDeletedSources(store);
      await service.removeSource('http://example.com:443/Feed');
      expect(DiscoverService.isDeleted('http://example.com:443/Feed')).assertTrue();
      expect(DiscoverService.isDeleted('https://example.com/Feed')).assertFalse();
      const restarted: DiscoverCatalogService = new DiscoverCatalogService();
      await restarted.loadDeletedSources(store);
      expect(DiscoverService.isDeleted('http://example.com:443/Feed')).assertTrue();
      expect(DiscoverService.isDeleted('https://example.com/Feed')).assertFalse();
    });

    it('preferences_roundtrip_uses_isolated_store_and_preserves_case', 0, async () => {
      const context = TestContext.value;
      if (context === undefined) { throw new Error('Missing TestContext'); }
      const store: preferences.Preferences = await preferences.getPreferences(context, 'discover_delete_qa');
      try {
        await store.clear();
        await store.flush();
        const adapter: DiscoverDeletedPreferences = new DiscoverDeletedPreferences(store);
        await adapter.save(['example.com/Feed']);
        const second: preferences.Preferences = await preferences.getPreferences(context, 'discover_delete_qa');
        const reopened: DiscoverDeletedPreferences = new DiscoverDeletedPreferences(second);
        expect((await reopened.read())[0]).assertEqual('example.com/Feed');
      } finally {
        await store.clear();
        await store.flush();
      }
    });
  });
}
