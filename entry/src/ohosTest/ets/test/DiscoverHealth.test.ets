import { describe, it, expect } from '@ohos/hypium';
import { FeedFetcher, FeedFetchResult, parseFeedBody, resolveFeedAddress } from '../../../main/ets/service/FeedService';
import { DiscoverHealthService, DiscoverHealthState } from '../../../main/ets/service/DiscoverHealthService';
import { FeedError, FeedFetchError } from '../../../main/ets/common/constants/RssConstants';

const HEALTH_RSS: string = '<rss version="2.0"><channel><title>Empty</title><link>https://example.com</link></channel></rss>';

class HealthPendingRequest {
  address: string;
  finish: (result: FeedFetchResult) => void;
  fail: (err: Error) => void;
  constructor(address: string, finish: (result: FeedFetchResult) => void, fail: (err: Error) => void) {
    this.address = address;
    this.finish = finish;
    this.fail = fail;
  }
}

class HealthControlledFetcher implements FeedFetcher {
  pending: HealthPendingRequest[] = [];
  calls: string[] = [];
  fetchFeed(address: string): Promise<FeedFetchResult> {
    this.calls.push(address);
    return new Promise<FeedFetchResult>((resolve: (result: FeedFetchResult) => void, reject: (err: Error) => void): void => {
      this.pending.push(new HealthPendingRequest(address, resolve, reject));
    });
  }
  failNext(): void {
    this.pending.shift()?.fail(new Error('fixture'));
  }
  finishNext(body: string = HEALTH_RSS): void {
    const request: HealthPendingRequest | undefined = this.pending.shift();
    if (request !== undefined) {
      request.finish(new FeedFetchResult(false, parseFeedBody(body), body, '', ''));
    }
  }
}

class HealthErrorFetcher implements FeedFetcher {
  code: FeedError;
  status: number;
  constructor(code: FeedError, status: number = 403) { this.code = code; this.status = status; }
  async fetchFeed(address: string): Promise<FeedFetchResult> {
    throw new FeedFetchError(this.code, 'fixture', this.code === FeedError.HTTP_ERROR ? this.status : 0);
  }
}

class HealthBodyFetcher implements FeedFetcher {
  body: string;
  failCandidates: boolean;
  constructor(body: string, failCandidates: boolean = false) {
    this.body = body;
    this.failCandidates = failCandidates;
  }
  async fetchFeed(address: string): Promise<FeedFetchResult> {
    if (this.failCandidates && address !== 'https://example.com') {
      throw new FeedFetchError(FeedError.TIMEOUT, 'candidate timeout');
    }
    return new FeedFetchResult(false, parseFeedBody(this.body), this.body, '', '');
  }
}

async function healthTick(): Promise<void> {
  await new Promise<void>((resolve: () => void): void => { setTimeout(resolve, 0); });
}

export default function discoverHealthTest() {
  describe('DiscoverHealth', () => {
    it('parses_rss_atom_json_and_accepts_empty_feed', 0, () => {
      expect(parseFeedBody(HEALTH_RSS)?.articles.length).assertEqual(0);
      expect(parseFeedBody('<feed xmlns="http://www.w3.org/2005/Atom"><title>Atom</title></feed>')?.title)
        .assertEqual('Atom');
      expect(parseFeedBody('{"version":"https://jsonfeed.org/version/1.1","title":"JSON","items":[]}')?.title)
        .assertEqual('JSON');
      expect(parseFeedBody('<html><title>Web page</title></html>') === undefined).assertTrue();
      expect(parseFeedBody('<?xml version="1.0"?><rss><channel><title>GitHub</title><description><![CDATA[<!DOCTYPE html><html><body>Post</body></html>]]></description></channel></rss>')?.title)
        .assertEqual('GitHub');
      expect(parseFeedBody('<html><body><rss><channel><title>Fake</title></channel></rss></body></html>') === undefined)
        .assertTrue();
      expect(parseFeedBody('') === undefined).assertTrue();
      expect(parseFeedBody('{broken') === undefined).assertTrue();
      expect(parseFeedBody('<?xml version="1.0"?><!--feed--><!DOCTYPE rss SYSTEM "https://example.com/rss.dtd"><rss><channel><title>DTD</title></channel></rss>')?.title)
        .assertEqual('DTD');
      expect(parseFeedBody('<!DOCTYPE rdf:RDF [<!ENTITY label "Example">]><rdf:RDF xmlns:rdf="http://www.w3.org/1999/02/22-rdf-syntax-ns#"><channel><title>RDF</title></channel></rdf:RDF>')?.title)
        .assertEqual('RDF');
    });

    it('manual_only_deduplicates_and_limits_concurrency', 0, async () => {
      const fetcher: HealthControlledFetcher = new HealthControlledFetcher();
      const service: DiscoverHealthService = new DiscoverHealthService(fetcher);
      expect(fetcher.calls.length).assertEqual(0);
      service.start(['https://example.com/a', 'https://www.example.com/a/',
        'https://example.com/b', 'https://example.com/c']);
      expect(service.total).assertEqual(3);
      expect(fetcher.calls.length).assertEqual(2);
      fetcher.finishNext();
      await healthTick();
      expect(fetcher.calls.length).assertEqual(3);
      expect(service.result('https://example.com/a').state).assertEqual(DiscoverHealthState.AVAILABLE);
      fetcher.finishNext();
      fetcher.finishNext();
      await healthTick();
      expect(service.completed).assertEqual(3);
      expect(service.running).assertFalse();
      expect(service.result('https://example.com/a').checkedAt > 0).assertTrue();
    });

    it('stop_restart_ignores_old_results_and_keeps_global_limit', 0, async () => {
      const fetcher: HealthControlledFetcher = new HealthControlledFetcher();
      const service: DiscoverHealthService = new DiscoverHealthService(fetcher);
      service.start(['https://example.com/a', 'https://example.com/b', 'https://example.com/c']);
      service.stop();
      service.start(['https://example.com/a']);
      expect(fetcher.calls.length).assertEqual(2);
      fetcher.finishNext();
      await healthTick();
      expect(fetcher.calls.length).assertEqual(3);
      expect(service.result('https://example.com/a').state).assertEqual(DiscoverHealthState.CHECKING);
      expect(service.completed).assertEqual(0);
      fetcher.finishNext();
      fetcher.finishNext();
      await healthTick();
      expect(service.completed).assertEqual(1);
      expect(service.running).assertFalse();
      expect(fetcher.calls.indexOf('https://example.com/c')).assertEqual(-1);
    });

    it('discovers_html_and_stops_candidate_requests', 0, async () => {
      const fetcher: HealthControlledFetcher = new HealthControlledFetcher();
      const resolved = resolveFeedAddress('https://example.com', fetcher);
      fetcher.finishNext('<html><link rel="alternate" type="application/rss+xml" href="/rss" /></html>');
      await healthTick();
      expect(fetcher.calls[1]).assertEqual('https://example.com/rss');
      fetcher.finishNext();
      expect((await resolved).length).assertEqual(1);
      const service: DiscoverHealthService = new DiscoverHealthService(fetcher);
      service.start(['https://example.com']);
      service.stop();
      fetcher.finishNext('<html><title>Site</title></html>');
      await healthTick();
      expect(fetcher.calls.length).assertEqual(3);
      expect(service.result('https://example.com').state).assertEqual(DiscoverHealthState.UNKNOWN);
    });

    it('preserves_error_types_and_retry_recovers', 0, async () => {
      const codes: FeedError[] = [FeedError.TIMEOUT, FeedError.NETWORK_ERROR, FeedError.HTTP_ERROR,
        FeedError.EMPTY_RESPONSE];
      for (let i = 0; i < codes.length; i += 1) {
        const service: DiscoverHealthService = new DiscoverHealthService(new HealthErrorFetcher(codes[i]));
        service.start(['https://example.com']);
        await healthTick();
        expect(service.result('https://example.com').error).assertEqual(codes[i]);
        expect(service.result('https://example.com').state).assertEqual(DiscoverHealthState.FAILED);
      }
      const statuses: number[] = [403, 404, 429, 500, 503];
      for (let i = 0; i < statuses.length; i += 1) {
        const rejected: DiscoverHealthService = new DiscoverHealthService(
          new HealthErrorFetcher(FeedError.HTTP_ERROR, statuses[i]));
        rejected.start(['https://example.com']);
        await healthTick();
        expect(rejected.result('https://example.com').httpStatus).assertEqual(statuses[i]);
      }
      const fetcher: HealthControlledFetcher = new HealthControlledFetcher();
      const service: DiscoverHealthService = new DiscoverHealthService(fetcher);
      service.start(['https://example.com']);
      fetcher.failNext();
      await healthTick();
      expect(service.result('https://example.com').state).assertEqual(DiscoverHealthState.FAILED);
      service.start(['https://example.com']);
      expect(fetcher.calls.length).assertEqual(2);
      fetcher.finishNext();
      await healthTick();
      expect(service.result('https://example.com').state).assertEqual(DiscoverHealthState.AVAILABLE);
    });
    it('invalid_document_fails_without_hiding_source_and_declared_timeout_is_preserved', 0, async () => {
      const invalid: DiscoverHealthService = new DiscoverHealthService(new HealthBodyFetcher('<html>No feed</html>'));
      invalid.start(['https://example.com']);
      await healthTick();
      expect(invalid.result('https://example.com').error).assertEqual(FeedError.NOT_A_FEED);
      expect(invalid.total).assertEqual(1);
      const declared: DiscoverHealthService = new DiscoverHealthService(new HealthBodyFetcher(
        '<html><link rel="alternate" type="application/rss+xml" href="/rss" /></html>', true));
      declared.start(['https://example.com']);
      await healthTick();
      expect(declared.result('https://example.com').error).assertEqual(FeedError.TIMEOUT);
    });

    it('empty_batch_has_no_requests_and_reentry_reuses_results', 0, async () => {
      const fetcher: HealthControlledFetcher = new HealthControlledFetcher();
      const service: DiscoverHealthService = new DiscoverHealthService(fetcher);
      service.start([]);
      expect(service.running).assertFalse();
      expect(fetcher.calls.length).assertEqual(0);
      service.start(['https://example.com']);
      fetcher.finishNext();
      await healthTick();
      service.stop();
      expect(service.result('https://example.com').state).assertEqual(DiscoverHealthState.AVAILABLE);
      expect(fetcher.calls.length).assertEqual(1);
    });
  });
}
