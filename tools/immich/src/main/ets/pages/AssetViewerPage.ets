/**
 * AssetViewerPage.ets - 全屏资产查看器
 *
 * 通过 router.pushUrl 进入。Swiper 横滑切换同组资产；
 * 双击/捏合缩放；自动隐藏顶/底栏；视频用 Video 组件播放；
 * 信息抽屉显示 EXIF + 描述。
 */
import { router, promptAction } from '@kit.ArkUI';
import { fileIo } from '@kit.CoreFileKit';
import { ImmichApi } from '../network/ImmichApi';
import { Theme } from '../common/Theme';
import { ThumbnailLoader } from '../common/ThumbnailLoader';
import {
  AssetResponseDto,
  AssetViewerParams,
  ThumbnailSize
} from '../model/Models';
import { Formatters } from './components/Formatters';

@Component
@Entry
struct AssetViewerPage {
  @State private assets: AssetResponseDto[] = [];
  @State private index: number = 0;
  @State private barVisible: boolean = true;
  @State private showInfo: boolean = false;
  @State private showMore: boolean = false;
  @State private loading: boolean = true;
  private swiperController: SwiperController = new SwiperController();

  async aboutToAppear(): Promise<void> {
    const params = router.getParams() as object;
    let startId = '';
    let ids: string[] = [];
    if (params) {
      const p = AssetViewerParams.fromJson(params);
      startId = p.assetId;
      ids = p.assetIds;
    }
    if (ids.length === 0) {
      // 只有单个 id，逐个拉取详情
      if (startId !== '') {
        const res = await ImmichApi.getInstance().getAsset(startId);
        if (res.ok && res.data !== null) {
          this.assets = [res.data];
        }
      }
    } else {
      // 批量拉详情（同组资产）
      const fetched: AssetResponseDto[] = [];
      for (const id of ids) {
        const res = await ImmichApi.getInstance().getAsset(id);
        if (res.ok && res.data !== null) {
          fetched.push(res.data);
        }
      }
      this.assets = fetched;
    }
    const startIdx = this.assets.findIndex((a: AssetResponseDto) => a.id === startId);
    this.index = startIdx >= 0 ? startIdx : 0;
    this.loading = false;
  }

  private current(): AssetResponseDto | null {
    if (this.index >= 0 && this.index < this.assets.length) {
      return this.assets[this.index];
    }
    return null;
  }

  private isCurrentFavorite(): boolean {
    const c = this.current();
    return c !== null && c.isFavorite;
  }

  private isCurrentArchived(): boolean {
    const c = this.current();
    return c !== null && c.isArchived;
  }

  private toggleBar(): void {
    this.barVisible = !this.barVisible;
  }

  private async toggleFavorite(): Promise<void> {
    const a = this.current();
    if (a === null) {
      return;
    }
    const next = !a.isFavorite;
    const res = await ImmichApi.getInstance().setFavorite([a.id], next);
    if (res.ok) {
      a.isFavorite = next;
      // 触发刷新
      this.assets = [...this.assets];
    }
  }

  private async toggleArchive(): Promise<void> {
    const a = this.current();
    if (a === null) {
      return;
    }
    const next = !a.isArchived;
    const res = await ImmichApi.getInstance().setArchived([a.id], next);
    if (res.ok) {
      a.isArchived = next;
      this.assets = [...this.assets];
      promptAction.showToast({ message: next ? '已归档' : '已取消归档' });
    }
    this.showMore = false;
  }

  private trashCurrent(): void {
    const a = this.current();
    if (a === null) {
      return;
    }
    promptAction.showDialog({
      title: '删除',
      message: '确认将此照片移入回收站？',
      buttons: [
        { text: '取消', color: Theme.TEXT_SECONDARY },
        { text: '删除', color: Theme.ERROR }
      ]
    }).then(async (r) => {
      if (r.index === 1 && a !== null) {
        const res = await ImmichApi.getInstance().trash([a.id]);
        if (res.ok) {
          promptAction.showToast({ message: '已移入回收站' });
          router.back();
        }
      }
    });
    this.showMore = false;
  }

  build() {
    Stack() {
      if (this.loading) {
        Column({ space: 10 }) {
          LoadingProgress().width(40).height(40).color(Theme.BRAND)
          Text('加载中...').fontSize(13).fontColor(Theme.TEXT_SECONDARY)
        }
        .width('100%').height('100%').justifyContent(FlexAlign.Center)
      } else if (this.assets.length === 0) {
        Column({ space: 8 }) {
          Text('😕').fontSize(48)
          Text('无法加载资产').fontSize(14).fontColor(Theme.TEXT_SECONDARY)
        }
        .width('100%').height('100%').justifyContent(FlexAlign.Center)
      } else {
        // 资产轮播
        Swiper(this.swiperController) {
          ForEach(this.assets, (asset: AssetResponseDto) => {
            this.AssetSlide(asset)
          }, (asset: AssetResponseDto) => asset.id)
        }
        .index(this.index)
        .indicator(false)
        .loop(false)
        .width('100%')
        .height('100%')
        .backgroundColor(Theme.BLACK)
        .onChange((i: number) => { this.index = i; })

        // 顶栏
        if (this.barVisible) {
          this.TopBar()
        }
        // 底栏
        if (this.barVisible) {
          this.BottomBar()
        }
        // 信息抽屉
        if (this.showInfo) {
          this.InfoSheet()
        }
        // 更多菜单
        if (this.showMore) {
          this.MoreSheet()
        }
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(Theme.BLACK)
  }

  @Builder
  AssetSlide(asset: AssetResponseDto) {
    Stack({ alignContent: Alignment.Center }) {
      if (asset.isVideo()) {
        this.VideoView(asset)
      } else {
        this.PhotoView(asset)
      }
    }
    .width('100%')
    .height('100%')
    .onClick(() => this.toggleBar())
  }

  @Builder
  PhotoView(asset: AssetResponseDto) {
    PhotoLoader({ asset: asset })
  }

  @Builder
  VideoView(asset: AssetResponseDto) {
    VideoLoader({ asset: asset })
  }

  @Builder
  TopBar() {
    Row() {
      Text('‹').fontSize(26).fontColor(Theme.TEXT)
        .onClick(() => router.back())
      Blank()
      Text(this.isCurrentFavorite() ? '★' : '☆')
        .fontSize(22)
        .fontColor(this.isCurrentFavorite() ? Theme.FAVORITE : Theme.TEXT)
        .padding({ left: 10, right: 10 })
        .onClick(() => this.toggleFavorite())
      Text('ℹ')
        .fontSize(22)
        .fontColor(this.showInfo ? Theme.BRAND : Theme.TEXT)
        .padding({ left: 10, right: 10 })
        .onClick(() => { this.showInfo = !this.showInfo; })
      Text('⋯')
        .fontSize(22)
        .fontColor(Theme.TEXT)
        .padding({ left: 10, right: 10 })
        .onClick(() => { this.showMore = !this.showMore; })
    }
    .width('100%')
    .padding({ left: 14, right: 14, top: 44, bottom: 12 })
    .linearGradient({
      angle: 180,
      colors: [['#000000CC', 0], ['#00000000', 1]]
    })
    .position({ x: 0, y: 0 })
  }

  @Builder
  BottomBar() {
    Row() {
      // 上一张
      Text('‹').fontSize(24).fontColor(this.index > 0 ? Theme.TEXT : Theme.TEXT_TERTIARY)
        .padding({ left: 16, right: 16 })
        .onClick(() => {
          if (this.index > 0) {
            this.swiperController.showPrevious();
          }
        })
      Blank()
      // 位置指示
      Text(`${this.index + 1} / ${this.assets.length}`)
        .fontSize(13).fontColor(Theme.TEXT)
      Blank()
      // 下一张
      Text('›').fontSize(24)
        .fontColor(this.index < this.assets.length - 1 ? Theme.TEXT : Theme.TEXT_TERTIARY)
        .padding({ left: 16, right: 16 })
        .onClick(() => {
          if (this.index < this.assets.length - 1) {
            this.swiperController.showNext();
          }
        })
    }
    .width('100%')
    .padding({ left: 8, right: 8, top: 12, bottom: 28 })
    .linearGradient({
      angle: 0,
      colors: [['#000000CC', 0], ['#00000000', 1]]
    })
    .position({ x: 0, y: '100%' })
    .markAnchor({ x: 0, y: '100%' })
  }

  @Builder
  InfoSheet() {
    Column() {
      // 拖动条
      Stack()
        .width(40).height(4).borderRadius(2).backgroundColor(Theme.TEXT_TERTIARY)
        .margin({ top: 10, bottom: 14 })

      Scroll() {
        Column({ space: 14 }) {
          if (this.current() !== null) {
            this.InfoContent(this.current() as AssetResponseDto)
          }
        }
        .width('100%')
        .padding({ left: 20, right: 20, bottom: 40 })
      }
      .layoutWeight(1)
      .width('100%')
      .scrollBar(BarState.Off)
    }
    .width('100%')
    .height('70%')
    .backgroundColor(Theme.CARD)
    .borderRadius({ topLeft: 16, topRight: 16 })
    .position({ x: 0, y: '100%' })
    .markAnchor({ x: 0, y: '100%' })
  }

  @Builder
  InfoContent(a: AssetResponseDto) {
    // 日期
    this.InfoRow('📅 日期', Formatters.dateTimeLabel(
      a.exifInfo.dateTimeOriginal !== '' ? a.exifInfo.dateTimeOriginal : a.fileCreatedAt))

    // 位置
    if (Formatters.locationLabel(a.exifInfo.city, a.exifInfo.state, a.exifInfo.country) !== '') {
      this.InfoRow('📍 位置', Formatters.locationLabel(a.exifInfo.city, a.exifInfo.state, a.exifInfo.country))
    }
    if (Formatters.coordLabel(a.exifInfo.latitude, a.exifInfo.longitude) !== '') {
      this.InfoRow('🧭 坐标', Formatters.coordLabel(a.exifInfo.latitude, a.exifInfo.longitude))
    }

    // 相机信息
    if (Formatters.cameraLabel(a.exifInfo.make, a.exifInfo.model) !== '—') {
      this.InfoRow('📷 相机', Formatters.cameraLabel(a.exifInfo.make, a.exifInfo.model))
    }
    if (a.exifInfo.lensModel !== '') {
      this.InfoRow('🔍 镜头', a.exifInfo.lensModel)
    }

    // 拍摄参数
    this.InfoRow('🔆 光圈', Formatters.fNumberLabel(a.exifInfo.fNumber))
    this.InfoRow('⏱ 快门', Formatters.exposureLabel(a.exifInfo.exposureTime))
    this.InfoRow('🌐 ISO', Formatters.isoLabel(a.exifInfo.iso))
    if (a.exifInfo.focalLength > 0) {
      this.InfoRow('🔭 焦距', `${a.exifInfo.focalLength}mm`)
    }

    // 分辨率 / 文件
    this.InfoRow('🖼 分辨率', Formatters.resolutionLabel(a.exifInfo.exifImageWidth || a.width, a.exifInfo.exifImageHeight || a.height))
    this.InfoRow('💾 文件大小', Formatters.fileSizeLabel(a.exifInfo.fileSizeByte))
    this.InfoRow('📄 文件名', a.originalFileName !== '' ? a.originalFileName : '—')

    // 描述
    if (a.exifInfo.description !== '') {
      Column({ space: 4 }) {
        Text('📝 描述').fontSize(11).fontColor(Theme.TEXT_SECONDARY)
        Text(a.exifInfo.description)
          .fontSize(13).fontColor(Theme.TEXT).width('100%')
      }.width('100%').alignItems(HorizontalAlign.Start)
    }
  }

  @Builder
  InfoRow(label: string, value: string) {
    Row() {
      Text(label).fontSize(11).fontColor(Theme.TEXT_SECONDARY).width(80)
      Text(value).fontSize(13).fontColor(Theme.TEXT).layoutWeight(1)
    }
    .width('100%')
  }

  @Builder
  MoreSheet() {
    Column({ space: 0 }) {
      Stack()
        .width(40).height(4).borderRadius(2).backgroundColor(Theme.TEXT_TERTIARY)
        .margin({ top: 10, bottom: 14 })
      this.MoreItem('📦', this.isCurrentArchived() ? '取消归档' : '归档', () => this.toggleArchive())
      this.MoreItem('🗑', '移入回收站', () => this.trashCurrent())
      this.MoreItem('🚫', '取消', () => { this.showMore = false; })
    }
    .width('100%')
    .backgroundColor(Theme.CARD)
    .borderRadius({ topLeft: 16, topRight: 16 })
    .padding({ bottom: 28 })
    .position({ x: 0, y: '100%' })
    .markAnchor({ x: 0, y: '100%' })
  }

  @Builder
  MoreItem(icon: string, label: string, action: () => void) {
    Row({ space: 14 }) {
      Text(icon).fontSize(18)
      Text(label).fontSize(15).fontColor(Theme.TEXT)
    }
    .width('100%')
    .padding({ left: 20, top: 14, bottom: 14 })
    .onClick(() => action())
  }
}

/** 照片加载器：先显示预览，再异步加载原图 */
@Component
@Reusable
struct PhotoLoader {
  @Prop asset: AssetResponseDto;
  @State private previewUrl: string = '';
  @State private fullUrl: string = '';
  @State private zoomScale: number = 1;

  aboutToAppear(): void {
    // 预览（PREVIEW 尺寸）
    const cached = ThumbnailLoader.get(this.asset.id, ThumbnailSize.PREVIEW);
    if (cached !== '') {
      this.previewUrl = cached;
    }
    ThumbnailLoader.loadImage(this.asset.id, ThumbnailSize.PREVIEW, (u: string) => {
      this.previewUrl = u;
    });
    // 原图（FULL）异步加载，加载完替换
    ThumbnailLoader.loadImage(this.asset.id, ThumbnailSize.FULL, (u: string) => {
      this.fullUrl = u;
    });
  }

  aboutToReuse(): void {
    this.previewUrl = '';
    this.fullUrl = '';
    this.zoomScale = 1;
    this.aboutToAppear();
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      if (this.fullUrl !== '') {
        Image(this.fullUrl)
          .width('100%')
          .height('100%')
          .objectFit(ImageFit.Contain)
          .scale({ x: this.zoomScale, y: this.zoomScale })
          .draggable(false)
      } else if (this.previewUrl !== '') {
        Image(this.previewUrl)
          .width('100%')
          .height('100%')
          .objectFit(ImageFit.Contain)
          .draggable(false)
      } else {
        LoadingProgress().width(32).height(32).color(Theme.BRAND)
      }
    }
    .width('100%')
    .height('100%')
    .gesture(
      GestureGroup(GestureMode.Exclusive,
        PinchGesture()
          .onActionUpdate((e: GestureEvent) => {
            this.zoomScale = Math.max(1, Math.min(4, e.scale));
          }),
        TapGesture({ count: 2 })
          .onAction(() => {
            this.zoomScale = this.zoomScale > 1 ? 1 : 2;
          })
      )
    )
  }
}

/** 视频加载器：用 Video 组件播放原始流 */
@Component
struct VideoLoader {
  @Prop asset: AssetResponseDto;
  @State private videoUrl: string = '';

  aboutToAppear(): void {
    // 视频：取原始二进制 → 转本地临时文件路径（Video 需文件路径或 data URL 不支持大文件）
    // 简化：先尝试直接用服务端 URL（带鉴权时部分场景可用 query token），
    // 此处用 ThumbnailLoader 同样的二进制 → blob 方式不可行（Video 需可寻址源）。
    // 首版方案：写入临时文件后播放。
    this.prepareVideo();
  }

  private async prepareVideo(): Promise<void> {
    const api = ImmichApi.getInstance();
    const buf = await api.fetchBinary(api.videoUrl(this.asset.id));
    if (buf === null) {
      // 退化：直接用 URL（鉴权可能失败）
      this.videoUrl = api.videoUrl(this.asset.id);
      return;
    }
    // 写入临时文件供 Video 组件播放
    try {
      const cacheDir = (AppStorage.get('cacheDir') as string) ?? '';
      const path = `${cacheDir}/immich_${this.asset.id}.mp4`;
      const file: fileIo.File = await fileIo.open(path, fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC);
      try {
        if (await fileIo.write(file.fd, buf) !== buf.byteLength) {
          throw new Error('视频写入不完整');
        }
      } finally {
        await fileIo.close(file);
      }
      this.videoUrl = `file://${path}`;
    } catch (e) {
      // 退化：直接用 URL
      this.videoUrl = api.videoUrl(this.asset.id);
    }
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      if (this.videoUrl !== '') {
        Video({
          src: this.videoUrl,
          currentProgressRate: PlaybackSpeed.Speed_Forward_1_00_X,
          previewUri: ''
        })
          .width('100%')
          .height('100%')
          .controls(true)
          .objectFit(ImageFit.Contain)
          .autoPlay(true)
      } else {
        LoadingProgress().width(32).height(32).color(Theme.BRAND)
      }
    }
    .width('100%')
    .height('100%')
  }
}
