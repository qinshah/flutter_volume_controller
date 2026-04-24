import {
  PlatformViewFactory, BinaryMessenger, StandardMessageCodec, PlatformView,
} from '@ohos/flutter_ohos';
import common from '@ohos.app.ability.common';
import { Params } from '@ohos/flutter_ohos/src/main/ets/plugin/platform/PlatformView';
import { AVVolumePanel, AVVolumePanelParameter } from '@kit.AudioKit';

const TAG = 'FlutterVolumeControllerPlugin';
const VOLUME = TAG + 'volume';
const SHOW_SYSTEM_UI = TAG + 'showSystemUI';

@Component
struct VolumeComponent {
  @Prop params: Params;
  @StorageLink(VOLUME) volume: number = 0
  @StorageLink(SHOW_SYSTEM_UI) showSystemUI: boolean = true

  build() {
    AVVolumePanel({
      volumeLevel: this.volume,
      volumeParameter: this.showSystemUI ? undefined : {
        position: {
          x: -1,
          y: -1
        }
      } as AVVolumePanelParameter
    })
  }
}

@Builder
function VolumeComponentBuilder(params: Params) {
  VolumeComponent({ params: params });
}

export class VolumeView extends PlatformView {
  constructor(viewId: number, binaryMessenger: BinaryMessenger) {
    super();
    console.warn(TAG + 'VolumeView created, viewId: ' + viewId);
  }

  getView(): WrappedBuilder<[Params]> {
    return new WrappedBuilder(VolumeComponentBuilder);
  }

  dispose(): void {
    console.warn(TAG + 'VolumeView disposed');
  }
}

export class VolumeFactory extends PlatformViewFactory {
  private binaryMessenger: BinaryMessenger;

  constructor(binaryMessenger: BinaryMessenger) {
    super(StandardMessageCodec.INSTANCE);
    this.binaryMessenger = binaryMessenger;
  }

  public create(context: common.Context, viewId: number, args: Object): PlatformView {
    return new VolumeView(viewId, this.binaryMessenger);
  }
}
