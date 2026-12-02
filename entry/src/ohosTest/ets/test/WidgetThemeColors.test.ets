import { describe, it, expect } from '@ohos/hypium';
import { WidgetThemeColors } from '../../../main/ets/model/WidgetThemeColors';
import { ThemeColorMath } from '../../../main/ets/common/utils/ThemeColorMath';
import { DEFAULT_THEME_COLOR } from '../../../main/ets/common/constants/SettingsConstants';

export default function widgetThemeColorsTest() {
  describe('WidgetThemeColors', () => {
    it('both_modes_are_readable_for_custom_colors', 0, () => {
      const colors: string[] = ['#102033', '#CAD0F9', '#FFFFFF', '#000000', '#FF0000'];
      for (let i: number = 0; i < colors.length; i += 1) {
        const data: WidgetThemeColors = new WidgetThemeColors(colors[i], false);
        expect(ThemeColorMath.contrast(data.themeAccentLight, '#FFFFFF') >= 4.4).assertTrue();
        expect(ThemeColorMath.contrast(data.themeAccentDark, '#1E2128') >= 4.4).assertTrue();
      }
    });

    it('card_pair_is_independent_of_app_color_mode', 0, () => {
      const lightApp: WidgetThemeColors = new WidgetThemeColors('#102033', false);
      const darkApp: WidgetThemeColors = new WidgetThemeColors('#102033', true);
      expect(lightApp.themeAccentLight).assertEqual(darkApp.themeAccentLight);
      expect(lightApp.themeAccentDark).assertEqual(darkApp.themeAccentDark);
      expect(lightApp.themeAccentLight === lightApp.themeAccentDark).assertFalse();
    });

    it('keeps_legacy_field_for_existing_renderers', 0, () => {
      const light: WidgetThemeColors = new WidgetThemeColors(DEFAULT_THEME_COLOR, false);
      const dark: WidgetThemeColors = new WidgetThemeColors(DEFAULT_THEME_COLOR, true);
      expect(light.themeAccent).assertEqual('#0A59F7');
      expect(dark.themeAccent).assertEqual('#3F7CFF');
    });

    it('invalid_color_falls_back_to_default_pair', 0, () => {
      const invalid: WidgetThemeColors = new WidgetThemeColors('not-a-color', false);
      const fallback: WidgetThemeColors = new WidgetThemeColors(DEFAULT_THEME_COLOR, false);
      expect(invalid.themeAccentLight).assertEqual(fallback.themeAccentLight);
      expect(invalid.themeAccentDark).assertEqual(fallback.themeAccentDark);
    });
  });
}
