/*
 * ShareViewModel.ets — 统一分享面板的状态与编排（@ObservedV2）。
 *
 * 面板 / 入口只读这里的 context、templates、busy、lastResult；具体投递全部交给 ShareService，
 * 模板持久化交给 ShareTemplates。所有分享动作都要求宿主传入 UIAbilityContext —— 不缓存窗口上下文，
 * 避免 Ability 重建后拿到失效对象。
 *
 * 「稍后读」是 INTERNAL 目标：这里只返回结果并给出提示，真正的 toggleSaved 由调用方处理
 * （ShareViewModel 不依赖 FeedViewModel，避免编排层循环依赖）。
 */

import { Article } from '../model/Feed';
import { common } from '@kit.AbilityKit';
import { ShareContext, ShareResult, ShareTarget, ShareTemplate } from '../model/Share';
import { ShareTargetId, targets as listTargets } from '../service/ShareTargets';
import { shareService } from '../service/ShareService';
import { shareTemplates, render as renderTemplate } from '../service/ShareTemplates';
import { articleActions } from '../service/ArticleActions';

@ObservedV2
export class ShareViewModel {
  /** 当前分享上下文（面板关闭时是空上下文）。 */
  @Trace context: ShareContext = ShareContext.empty();
  /** 模板列表（按 sort 升序；无自定义模板时是默认模板）。 */
  @Trace templates: ShareTemplate[] = [];
  /** 正在执行目标 / 导出，防连点重复拉起。 */
  @Trace busy: boolean = false;
  /** 最近一次动作结果（宿主据此 Toast）。 */
  @Trace lastResult: ShareResult = new ShareResult(false);

  private generation: number = 0;
  private templateGeneration: number = 0;

  /** 管理页刷新不改变当前上下文，晚到的旧初始化不能覆盖新会话。 */
  async init(ability: common.UIAbilityContext): Promise<void> {
    const generation: number = this.generation;
    await shareTemplates.open(ability);
    if (generation === this.generation) {
      await this.reloadTemplates();
    }
  }

  /** 文章标签读取也属于本次打开：从请求开始即参与代次判断。 */
  async openArticle(ability: common.UIAbilityContext, article: Article): Promise<boolean> {
    return await this.prepareOpen(ability, shareService.articleContext(article));
  }

  async open(ability: common.UIAbilityContext, ctx: ShareContext): Promise<boolean> {
    return await this.prepareOpen(ability, Promise.resolve(ctx));
  }

  private async prepareOpen(ability: common.UIAbilityContext, pending: Promise<ShareContext>): Promise<boolean> {
    const generation: number = ++this.generation;
    this.context = ShareContext.empty();
    this.busy = false;
    this.lastResult = new ShareResult(false);
    const ctx: ShareContext = await pending;
    if (generation !== this.generation) {
      return false;
    }
    this.context = ctx;
    await shareTemplates.open(ability);
    if (generation !== this.generation) {
      return false;
    }
    await this.reloadTemplates();
    return generation === this.generation;
  }

  close(): void {
    this.generation += 1;
    this.templateGeneration += 1;
    this.context = ShareContext.empty();
    this.busy = false;
    this.lastResult = new ShareResult(false);
  }

  /** 固定顺序的目标列表。 */
  targets(): ShareTarget[] {
    return listTargets();
  }

  /** 目标是否可用（缺链接时置灰）。 */
  targetEnabled(target: ShareTarget): boolean {
    return !(target.requiresUrl && this.context.url.length === 0);
  }

  /** 目标不可用的原因 key；可用时返回空串。 */
  disabledReasonKey(target: ShareTarget): string {
    return this.targetEnabled(target) ? '' : 'share_disabled_no_url';
  }

  /** 所有投递路径共用 busy 与会话保护；旧请求不能解锁新请求或驱动新面板反馈。 */
  private async perform(id: string, operation: () => Promise<ShareResult>): Promise<ShareResult> {
    if (this.busy) {
      return new ShareResult(false, id, false, 'share_toast_busy');
    }
    const generation: number = this.generation;
    this.busy = true;
    let result: ShareResult;
    try {
      result = await operation();
    } catch (err) {
      result = new ShareResult(false, id, false, 'toast_action_failed');
    } finally {
      if (generation === this.generation) {
        this.busy = false;
      }
    }
    if (generation !== this.generation) {
      return new ShareResult(false, id, false, '', true);
    }
    this.lastResult = result;
    return result;
  }

  async runTarget(id: string, ability: common.UIAbilityContext): Promise<ShareResult> {
    const ctx: ShareContext = this.context;
    return await this.perform(id, async (): Promise<ShareResult> => {
      const result: ShareResult = await shareService.execute(id, ctx, ability);
      return id === ShareTargetId.SAVED
        ? new ShareResult(result.ok, id, result.fallbackCopied, 'share_toast_saved') : result;
    });
  }

  async runTemplate(id: string, copy: boolean, ability: common.UIAbilityContext): Promise<ShareResult> {
    const ctx: ShareContext = this.context;
    return await this.perform(id, async (): Promise<ShareResult> => {
      const template: ShareTemplate | undefined = this.templates.find((item: ShareTemplate): boolean => item.id === id);
      if (template === undefined) {
        return new ShareResult(false, id, false, 'share_toast_nothing_to_share');
      }
      const text: string = renderTemplate(template, ctx);
      if (text.trim().length === 0) {
        return new ShareResult(false, id, false, 'share_toast_nothing_to_share');
      }
      const ok: boolean = copy ? await articleActions.copyText(text) :
        await articleActions.shareText(ability, ctx.title, text);
      return new ShareResult(ok, id, false, ok
        ? (copy ? 'share_toast_copied' : 'share_toast_shared')
        : (copy ? 'share_toast_copy_failed' : 'share_toast_share_failed'));
    });
  }

  async exportThisArticle(ability: common.UIAbilityContext): Promise<ShareResult> {
    const ctx: ShareContext = this.context;
    return await this.perform('exportArticle', async (): Promise<ShareResult> =>
      await shareService.exportArticleHighlights(ctx.articleId, ctx.title, ctx.url, ctx.feedTitle, ability));
  }

  async exportAll(ability: common.UIAbilityContext): Promise<ShareResult> {
    return await this.perform('exportAll', async (): Promise<ShareResult> =>
      await shareService.exportAllHighlights(ability));
  }

  /** 重新读取模板（设置页增删改后调用）。 */
  async reloadTemplates(): Promise<void> {
    const request: number = ++this.templateGeneration;
    const generation: number = this.generation;
    const templates: ShareTemplate[] = await shareTemplates.list();
    if (request === this.templateGeneration && generation === this.generation) {
      this.templates = templates;
    }
  }
}

/** 全局唯一实例。 */
export const shareViewModel: ShareViewModel = new ShareViewModel();
