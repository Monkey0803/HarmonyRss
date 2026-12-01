import { preferences } from '@kit.ArkData';
import { PreferencesConstants } from '../common/constants/PreferencesConstants';
import { normalizeFeedKey } from './DiscoverService';

export interface DiscoverDeletedStorage {
  read(): Promise<string[]>;
  save(keys: string[]): Promise<void>;
}

/** 损坏的记录不可当成空记录，否则已删除源会无声恢复。 */
export function decodeDeletedSources(text: string): string[] {
  const entries: string[] = JSON.parse(text);
  if (!Array.isArray(entries) || !entries.every((entry: string): boolean => typeof entry === 'string')) {
    throw new Error('Invalid deleted discover sources');
  }
  const keys: Set<string> = new Set<string>();
  entries.forEach((entry: string): void => {
    if (entry.trim().length === 0) {
      return;
    }
    // 已保存的无 scheme 键直接保留，避免给 :443 等端口补 scheme 后改变其身份。
    const key: string = /^https?:\/\//i.test(entry.trim()) ? normalizeFeedKey(entry.trim()) : entry.trim();
    if (key.length > 0) {
      keys.add(key);
    }
  });
  return Array.from(keys);
}

export class DiscoverDeletedPreferences implements DiscoverDeletedStorage {
  private store: preferences.Preferences;

  constructor(store: preferences.Preferences) {
    this.store = store;
  }

  async read(): Promise<string[]> {
    const stored: preferences.ValueType = this.store.getSync(PreferencesConstants.KEY_DISCOVER_DELETED, '[]');
    if (typeof stored !== 'string') {
      throw new Error('Invalid deleted discover preference');
    }
    return decodeDeletedSources(stored);
  }

  async save(keys: string[]): Promise<void> {
    const previous: preferences.ValueType = this.store.getSync(PreferencesConstants.KEY_DISCOVER_DELETED, '[]');
    this.store.putSync(PreferencesConstants.KEY_DISCOVER_DELETED, JSON.stringify(keys));
    try {
      await this.store.flush();
    } catch (err) {
      // flush 失败时恢复内存偏好，避免其它模块随后 flush 时带入未确认的删除。
      this.store.putSync(PreferencesConstants.KEY_DISCOVER_DELETED, previous);
      throw new Error('Cannot save deleted discover sources');
    }
  }
}
