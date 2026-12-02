import { describe, it, expect } from '@ohos/hypium';
import { preferences } from '@kit.ArkData';
import { common } from '@kit.AbilityKit';
import { WidgetFormStore } from '../../../main/ets/service/WidgetFormStore';
import { PreferencesConstants } from '../../../main/ets/common/constants/PreferencesConstants';
import { TestContext } from './TestContext';

export default function widgetFormStoreTest() {
  describe('WidgetFormStore', () => {
    it('registration_survives_cache_reload_and_is_idempotent', 0, async () => {
      const context: common.UIAbilityContext | undefined = TestContext.value;
      if (context === undefined) {
        throw new Error('TestAbility context is required');
      }
      const formId: string = 'widget-registration-test-' + Date.now().toString();
      try {
        await WidgetFormStore.add(context, formId);
        await WidgetFormStore.add(context, formId);
        await preferences.removePreferencesFromCache(context, PreferencesConstants.STORE_NAME);
        const ids: string[] = await WidgetFormStore.list(context);
        expect(ids.filter((id: string) => id === formId).length).assertEqual(1);
      } finally {
        await WidgetFormStore.remove(context, formId);
      }
    });

    it('removal_survives_cache_reload', 0, async () => {
      const context: common.UIAbilityContext | undefined = TestContext.value;
      if (context === undefined) {
        throw new Error('TestAbility context is required');
      }
      const formId: string = 'widget-removal-test-' + Date.now().toString();
      try {
        await WidgetFormStore.add(context, formId);
        await WidgetFormStore.remove(context, formId);
        await preferences.removePreferencesFromCache(context, PreferencesConstants.STORE_NAME);
        expect((await WidgetFormStore.list(context)).indexOf(formId)).assertEqual(-1);
      } finally {
        await WidgetFormStore.remove(context, formId);
      }
    });

    it('concurrent_registration_and_removal_preserve_other_ids', 0, async () => {
      const context: common.UIAbilityContext | undefined = TestContext.value;
      if (context === undefined) {
        throw new Error('TestAbility context is required');
      }
      const prefix: string = 'widget-concurrent-test-' + Date.now().toString();
      const first: string = prefix + '-A';
      const second: string = prefix + '-B';
      const third: string = prefix + '-C';
      try {
        await Promise.all([WidgetFormStore.add(context, first), WidgetFormStore.add(context, second)]);
        const registered: string[] = await WidgetFormStore.list(context);
        expect(registered.indexOf(first) >= 0).assertTrue();
        expect(registered.indexOf(second) >= 0).assertTrue();
        await Promise.all([WidgetFormStore.add(context, third), WidgetFormStore.remove(context, first)]);
        await preferences.removePreferencesFromCache(context, PreferencesConstants.STORE_NAME);
        const remaining: string[] = await WidgetFormStore.list(context);
        expect(remaining.indexOf(first)).assertEqual(-1);
        expect(remaining.indexOf(second) >= 0).assertTrue();
        expect(remaining.indexOf(third) >= 0).assertTrue();
      } finally {
        await WidgetFormStore.remove(context, first);
        await WidgetFormStore.remove(context, second);
        await WidgetFormStore.remove(context, third);
      }
    });

    it('blank_id_does_not_change_registration', 0, async () => {
      const context: common.UIAbilityContext | undefined = TestContext.value;
      if (context === undefined) {
        throw new Error('TestAbility context is required');
      }
      const before: string = JSON.stringify(await WidgetFormStore.list(context));
      await WidgetFormStore.add(context, '');
      expect(JSON.stringify(await WidgetFormStore.list(context))).assertEqual(before);
    });
  });
}
