import { ThemeColorMath, ThemeColorRoles } from '../common/utils/ThemeColorMath';

/** 一次下发两种配色，卡片按自己的系统资源模式显示，不依赖提供方常驻。 */
export class WidgetThemeColors {
  readonly themeAccentLight: string;
  readonly themeAccentDark: string;
  /** 保留旧字段，兼容尚未重建的旧版卡片。 */
  readonly themeAccent: string;

  constructor(color: string, legacyDark: boolean) {
    const light: ThemeColorRoles = ThemeColorMath.roles(color, false);
    const dark: ThemeColorRoles = ThemeColorMath.roles(color, true);
    this.themeAccentLight = light.accent;
    this.themeAccentDark = dark.accent;
    this.themeAccent = legacyDark ? dark.accent : light.accent;
  }
}
