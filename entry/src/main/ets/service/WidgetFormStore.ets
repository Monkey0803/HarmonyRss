/*
 * WidgetFormStore.ets — 记住已添加的桌面卡片 formId。
 *
 * 卡片提供方在 onAddForm / onRemoveForm 维护；主应用改主题色时按这些 id 定向
 * 调用 formProvider.updateForm，不必等 30 分钟周期刷新。
 * 只存 formId，不含用户数据，因此不进入备份白名单。
 */

import { preferences } from '@kit.ArkData';
import { common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { PreferencesConstants } from '../common/constants/PreferencesConstants';

/** 防止偏好库无限增长：正常用户不会同时挂这么多卡片。 */
const MAX_FORM_IDS: number = 50;

export class WidgetFormStore {
  /** 卡片刷新可能并发，串行执行完整读改写，避免登记相互覆盖。 */
  private static pendingWrite: Promise<void> = Promise.resolve();

  private static async read(context: common.Context): Promise<string[]> {
    try {
      const store: preferences.Preferences =
        await preferences.getPreferences(context, PreferencesConstants.STORE_NAME);
      const raw: string = store.getSync(PreferencesConstants.KEY_WIDGET_FORM_IDS, '[]') as string;
      const parsed: Object = JSON.parse(raw) as Object;
      if (!Array.isArray(parsed)) {
        return [];
      }
      const values: Object[] = parsed as Object[];
      const result: string[] = [];
      for (let i = 0; i < values.length && result.length < MAX_FORM_IDS; i += 1) {
        if (typeof values[i] === 'string' && (values[i] as string).length > 0 &&
          result.indexOf(values[i] as string) < 0) {
          result.push(values[i] as string);
        }
      }
      return result;
    } catch (err) {
      const error: BusinessError = err as BusinessError;
      console.error('WidgetFormStore.read failed: ' + error.code.toString());
      return [];
    }
  }

  private static async write(context: common.Context, ids: string[]): Promise<void> {
    try {
      const store: preferences.Preferences =
        await preferences.getPreferences(context, PreferencesConstants.STORE_NAME);
      store.putSync(PreferencesConstants.KEY_WIDGET_FORM_IDS, JSON.stringify(ids));
      await store.flush();
    } catch (err) {
      const error: BusinessError = err as BusinessError;
      console.error('WidgetFormStore.write failed: ' + error.code.toString());
    }
  }

  /** 登记一张新卡片。 */
  static async add(context: common.Context, formId: string): Promise<void> {
    await WidgetFormStore.update(context, formId, true);
  }

  /** 卡片被移除。 */
  static async remove(context: common.Context, formId: string): Promise<void> {
    await WidgetFormStore.update(context, formId, false);
  }

  private static async update(context: common.Context, formId: string, added: boolean): Promise<void> {
    if (formId.length === 0) {
      return;
    }
    const operation: Promise<void> = WidgetFormStore.pendingWrite.then(async () => {
      const ids: string[] = await WidgetFormStore.read(context);
      const index: number = ids.indexOf(formId);
      if (added) {
        if (index >= 0 || ids.length >= MAX_FORM_IDS) {
          return;
        }
        ids.push(formId);
      } else {
        if (index < 0) {
          return;
        }
        ids.splice(index, 1);
      }
      await WidgetFormStore.write(context, ids);
    });
    // 某次异常不阻塞后续卡片的登记和移除。
    WidgetFormStore.pendingWrite = operation.catch(() => {});
    await operation;
  }

  /** 当前所有卡片 id（拷贝）。 */
  static async list(context: common.Context): Promise<string[]> {
    await WidgetFormStore.pendingWrite;
    return WidgetFormStore.read(context);
  }
}
