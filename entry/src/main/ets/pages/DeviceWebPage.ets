import { webview } from '@kit.ArkWeb';
import BuildProfile from 'BuildProfile';
import { picker, fileIo as fs } from '@kit.CoreFileKit';
import { photoAccessHelper } from '@kit.MediaLibraryKit';
import { T, AppBar, PrimaryButton, GhostButton } from '../components/UI';
import { Ui } from '../common/Ui';
import { WebParam } from '../model/Route';
import { tr } from '../common/I18n';

/**
 * 应用内的网页容器：时钟自带的网页（配置主页等），以及应用里所有外部链接
 * （文档站、更新日志、全球在线设备地图、GitHub，入口统一走 Ui.openWeb）。
 *
 * 用途是兜底：固件更新得比 App 快，新功能 App 还没跟上时，用户仍能通过时钟自己的网页使用。
 * 内嵌 Web 默认不处理文件选择和下载，这里补上：
 *   - <input type="file">：图片走图库选择器，其他（例如 .cwf 表盘文件）走文件选择器
 *   - 下载（例如编辑器里保存分享表盘）：先下载到缓存，再让用户选择保存位置
 * 右上角「浏览器打开」交给系统浏览器，作为最后的兜底。
 */
@Entry
@Component
struct DeviceWebPage {
  @State url: string = '';
  @State title: string = tr('web_title_default');
  @State progress: number = 0;
  @State loading: boolean = true;
  @State failed: boolean = false;
  @State failHint: string = '';
  private controller: webview.WebviewController = new webview.WebviewController();
  private delegate: webview.WebDownloadDelegate = new webview.WebDownloadDelegate();

  private toast(msg: string): void {
    Ui.toast(this.getUIContext(), msg);
  }

  aboutToAppear(): void {
    // 只在 debug 构建里开 Web 调试（Chrome DevTools 经 hdc 连接），正式包不开
    try {
      webview.WebviewController.setWebDebuggingAccess(BuildProfile.DEBUG);
    } catch (e) {
      // 忽略
    }
    const p = Ui.params(this.getUIContext()) as WebParam;
    if (p !== undefined && p.url !== undefined) {
      this.url = p.url;
      if (p.title !== undefined && p.title.length > 0) {
        this.title = p.title;
      }
      if (p.failHint !== undefined) {
        this.failHint = p.failHint;
      }
    }
  }

  onBackPress(): boolean {
    // 网页里有上一页时先在网页内后退
    try {
      if (this.controller.accessBackward()) {
        this.controller.backward();
        return true;
      }
    } catch (e) {
      // Web 还没就绪
    }
    return false;
  }

  private openInBrowser(): void {
    Ui.openUrl(this.getUIContext(), this.url);
  }

  private reload(): void {
    this.failed = false;
    this.loading = true;
    try {
      this.controller.loadUrl(this.url);
    } catch (e) {
      this.failed = true;
    }
  }

  // ---- 下载：编辑器里「保存 / 分享」生成的文件 ----

  private setupDownload(): void {
    this.delegate.onBeforeDownload((item: webview.WebDownloadItem) => {
      const name: string = this.safeName(item.getSuggestedFileName());
      try {
        const dir: string = Ui.abilityContext(this.getUIContext()).cacheDir + '/downloads';
        if (!fs.accessSync(dir)) {
          fs.mkdirSync(dir);
        }
        item.start(`${dir}/${Date.now()}_${name}`);
      } catch (e) {
        this.toast(tr('web_download_unsupported'));
      }
    });
    this.delegate.onDownloadFinish((item: webview.WebDownloadItem) => {
      this.saveToUser(item.getFullPath(), this.safeName(item.getSuggestedFileName()));
    });
    this.delegate.onDownloadFailed(() => {
      this.toast(tr('web_download_failed'));
    });
    try {
      this.controller.setDownloadDelegate(this.delegate);
    } catch (e) {
      // 不支持时由浏览器兜底
    }
  }

  private safeName(name: string): string {
    const n: string = (name === undefined || name === null ? '' : name).replace(/[\\/:*?"<>|]/g, '_').trim();
    return n.length > 0 ? n : `clockface_${Date.now()}`;
  }

  /** 让用户选择保存位置，再把下载好的文件拷过去 */
  private async saveToUser(path: string, name: string): Promise<void> {
    try {
      const opts = new picker.DocumentSaveOptions();
      opts.newFileNames = [name];
      const uris: string[] = await new picker.DocumentViewPicker(Ui.abilityContext(this.getUIContext())).save(opts);
      if (uris.length === 0) {
        return;
      }
      const src: fs.File = await fs.open(path, fs.OpenMode.READ_ONLY);
      try {
        const dst: fs.File = await fs.open(uris[0], fs.OpenMode.WRITE_ONLY | fs.OpenMode.TRUNC);
        try {
          await fs.copyFile(src.fd, dst.fd);
        } finally {
          await fs.close(dst);
        }
      } finally {
        await fs.close(src);
      }
      this.toast(tr('web_saved', String(name)));
    } catch (e) {
      this.toast(tr('web_save_failed'));
    } finally {
      try {
        await fs.unlink(path);
      } catch (e) {
        // 忽略
      }
    }
  }

  // ---- 文件选择：导入 .cwf 表盘文件、选图片 ----

  private isImageOnly(accept: string[]): boolean {
    if (accept.length === 0) {
      return false;
    }
    for (let i = 0; i < accept.length; i++) {
      const a: string = accept[i].toLowerCase();
      const isImage: boolean = a.startsWith('image/') || ['.png', '.jpg', '.jpeg', '.gif', '.webp', '.bmp'].indexOf(a) >= 0;
      if (!isImage) {
        return false;
      }
    }
    return true;
  }

  private async pickFiles(param: FileSelectorParam, result: FileSelectorResult): Promise<void> {
    let uris: string[] = [];
    try {
      const multiple: boolean = param.getMode() === FileSelectorMode.FileOpenMultipleMode;
      const accept: string[] = [];
      const raw: string[] = param.getAcceptType();
      for (let i = 0; i < raw.length; i++) {
        // accept 里可能是 ".cwf,.json" 这样一整串
        const parts: string[] = raw[i].split(',');
        for (let k = 0; k < parts.length; k++) {
          if (parts[k].trim().length > 0) {
            accept.push(parts[k].trim());
          }
        }
      }
      if (this.isImageOnly(accept)) {
        const opts = new photoAccessHelper.PhotoSelectOptions();
        opts.MIMEType = photoAccessHelper.PhotoViewMIMETypes.IMAGE_TYPE;
        opts.maxSelectNumber = multiple ? 9 : 1;
        const r = await new photoAccessHelper.PhotoViewPicker().select(opts);
        uris = r.photoUris;
      } else {
        // 表盘文件后缀（.cwf）不一定在系统的类型表里，不加过滤，显示全部文件
        const opts = new picker.DocumentSelectOptions();
        opts.maxSelectNumber = multiple ? 9 : 1;
        uris = await new picker.DocumentViewPicker(Ui.abilityContext(this.getUIContext())).select(opts);
      }
    } catch (e) {
      uris = [];
    }
    // 取消时也要回传空列表，否则网页里的选择框会卡住
    result.handleFileList(uris);
  }

  build() {
    Column() {
      AppBar({
        title: this.title,
        actionText: tr('web_browser_short'),
        onBack: () => {
          if (!this.onBackPress()) {
            Ui.back(this.getUIContext());
          }
        },
        onAction: () => {
          this.openInBrowser();
        }
      })

      if (this.loading && !this.failed) {
        Progress({ value: this.progress, total: 100, type: ProgressType.Linear })
          .width('100%')
          .height(2)
          .color(T.accent)
          .backgroundColor(T.bg)
      }

      Stack() {
        Web({ src: this.url, controller: this.controller })
          .width('100%')
          .height('100%')
          .backgroundColor('#FFFFFF')
          .javaScriptAccess(true)
          .domStorageAccess(true)
          .onControllerAttached(() => {
            this.setupDownload();
          })
          .onLoadIntercept((e) => {
            // 网页链接都在这里打开；mailto:、tel: 等交给系统，免得显示错误页
            if (e === undefined || !e.data.isMainFrame()) {
              return false;
            }
            const url: string = e.data.getRequestUrl();
            if (/^(https?|about|data|blob|javascript):/i.test(url)) {
              return false;
            }
            Ui.openExternal(this.getUIContext(), url);
            return true;
          })
          .onPageBegin(() => {
            this.loading = true;
          })
          .onPageEnd(() => {
            this.loading = false;
          })
          .onProgressChange((e) => {
            if (e !== undefined) {
              this.progress = e.newProgress;
            }
          })
          .onErrorReceive((e) => {
            if (e !== undefined && e.request !== undefined && e.request.isMainFrame()) {
              this.failed = true;
              this.loading = false;
            }
          })
          .onShowFileSelector((e) => {
            if (e === undefined) {
              return false;
            }
            this.pickFiles(e.fileSelector, e.result);
            return true;
          })

        if (this.failed) {
          Column({ space: 14 }) {
            Text(this.failHint.length > 0 ? tr('web_load_failed') : tr('web_clock_failed')).fontSize(16).fontColor(T.text)
            Text(this.failHint.length > 0 ? this.failHint : tr('web_clock_failed_hint'))
              .fontSize(12)
              .fontColor(T.sub)
              .lineHeight(18)
              .textAlign(TextAlign.Center)
            PrimaryButton({ text: tr('common_retry'), onTap: () => {
              this.reload();
            } })
            GhostButton({ text: tr('web_open_browser'), onTap: () => {
              this.openInBrowser();
            } })
          }
          .width('100%')
          .height('100%')
          .padding(32)
          .justifyContent(FlexAlign.Center)
          .backgroundColor(T.bg)
        }
      }
      .width('100%')
      .layoutWeight(1)
    }
    .width('100%')
    .height('100%')
    .backgroundColor(T.bg)
  }
}
