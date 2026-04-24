import {
  PlatformViewFactory, BinaryMessenger, StandardMessageCodec, PlatformView, Log
} from "@ohos/flutter_ohos";
import common from "@ohos.app.ability.common";
import { Params } from "@ohos/flutter_ohos/src/main/ets/plugin/platform/PlatformView";
import { AVVolumePanel, AVVolumePanelParameter } from "@kit.AudioKit";

const TAG = "FlutterVolumeControllerPlugin";
const VIEW_INITIALIZED = TAG + "viewInitialized";
const VOLUME = TAG + "volume";
const SHOW_SYSTEM_UI = TAG + "showSystemUI";

@Component
struct VolumeComponent {
  @Prop params: Params;
  @StorageLink(VOLUME) volume: number = 0;
  @StorageLink(SHOW_SYSTEM_UI) showSystemUI: boolean = true;

  aboutToAppear(): void {
    AppStorage.setOrCreate(VIEW_INITIALIZED, true);
  }

  build() {
    AVVolumePanel({
      volumeLevel: this.volume,
      volumeParameter: this.showSystemUI
        ? undefined
        : ({
          position: {
            x: -1,
            y: -1,
          },
        } as AVVolumePanelParameter),
    });
  }
}

@Builder
function VolumeComponentBuilder(params: Params) {
  VolumeComponent({ params: params });
}

export class VolumeView extends PlatformView {
  constructor(viewId: number, binaryMessenger: BinaryMessenger) {
    super();
    Log.i(TAG, "VolumeView 创建, id: " + viewId);
  }

  getView(): WrappedBuilder<[Params]> {
    return new WrappedBuilder(VolumeComponentBuilder);
  }

  dispose(): void {
    Log.i(TAG, "VolumeView 释放");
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
