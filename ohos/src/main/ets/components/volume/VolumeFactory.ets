import {
  PlatformViewFactory,
  BinaryMessenger,
  StandardMessageCodec,
  PlatformView,
  MethodCall,
  MethodCallHandler,
  MethodChannel,
  MethodResult,
  EventChannel,
  EventSink,
} from '@ohos/flutter_ohos';
import common from '@ohos.app.ability.common';
import { Params } from '@ohos/flutter_ohos/src/main/ets/plugin/platform/PlatformView';
import { audio, AVVolumePanel, AVVolumePanelParameter } from '@kit.AudioKit';
import { BusinessError } from '@ohos.base';

const volumeGroupId = audio.DEFAULT_VOLUME_GROUP_ID;

const TAG = 'FlutterVolumeController:';

@Component
struct VolumeComponent {
  @ObjectLink params: Params;
  view: VolumeView = this.params.platformView as VolumeView;
  @State volume: number = 0
  @State visible: boolean = true

  aboutToAppear(): void {
    this.view.component = this
    this.volume = this.view.volumeManager.getMaxVolumeByStream(volumeGroupId) - this.view.minVolume;
  }

  build() {
    AVVolumePanel({
      volumeLevel: this.volume,
      volumeParameter: this.visible ? undefined : {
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

export class VolumeView extends PlatformView implements MethodCallHandler {
  private methodChannel: MethodChannel;
  private eventChannel: EventChannel;
  volumeManager: audio.AudioVolumeManager;
  minVolume: number;
  volumeRange: number;
  previousVolume: number = 0.0;
  isMuted: boolean = false;
  eventSink: EventSink | null = null;
  volumeChangeCallback: ((event: audio.StreamVolumeEvent) => void) | null = null;
  component: VolumeComponent | undefined

  constructor(viewId: number, binaryMessenger: BinaryMessenger) {
    super();
    console.warn(TAG + 'VolumeView created, viewId: ' + viewId);
    this.methodChannel = new MethodChannel(binaryMessenger, 'com.yosemiteyss.flutter_volume_controller/method');
    this.methodChannel.setMethodCallHandler(this);
    this.eventChannel = new EventChannel(binaryMessenger, 'com.yosemiteyss.flutter_volume_controller/event');
    this.eventChannel.setStreamHandler({
      onListen: (args: Object, events: EventSink) => this.onListen(args, events),
      onCancel: () => this.onCancel()
    });
    this.volumeManager = audio.getAudioManager().getVolumeManager();
    this.minVolume = this.volumeManager.getMinVolumeByStream(volumeGroupId);
    this.volumeRange = this.volumeManager.getMaxVolumeByStream(volumeGroupId) - this.minVolume;
  }

  systemVolumeToPercent(systemVolume: number): number {
    return (systemVolume - this.minVolume) / this.volumeRange;
  }

  percentToSystemVolume(percent: number): number {
    return this.minVolume + percent * this.volumeRange;
  }

  onVolumeChange(event: audio.StreamVolumeEvent): void {
    const percentVolume = this.systemVolumeToPercent(event.volume);
    console.log(TAG + 'Volume changed: ' + percentVolume);
    this.component!.volume = event.volume;
    this.eventSink?.success(percentVolume.toString());
  }

  onListen(args: Object, events: EventSink): void {
    this.eventSink = events;
    const record = args as Record<string, Object>;
    const emitOnStart = record['emitOnStart'] as boolean ?? true;

    this.volumeChangeCallback = (event: audio.StreamVolumeEvent) => {
      this.onVolumeChange(event);
    };

    this.volumeManager.on('streamVolumeChange', audio.StreamUsage.STREAM_USAGE_MUSIC, this.volumeChangeCallback);

    if (emitOnStart) {
      const currentVolume = this.volumeManager.getVolumeByStream(volumeGroupId);
      events.success(this.systemVolumeToPercent(currentVolume).toString());
    }
  }

  onCancel(): void {
    if (this.volumeChangeCallback) {
      try {
        this.volumeManager.off('streamVolumeChange', this.volumeChangeCallback);
      } catch (e) {
        console.error(TAG, 'Failed to remove volume listener: ' + e);
      }
      this.volumeChangeCallback = null;
    }
    this.eventSink = null;
  }

  onMethodCall(call: MethodCall, result: MethodResult): void {
    try {
      switch (call.method) {
        case 'getVolume':
          this.handleGetVolume(call, result);
          break;
        case 'setVolume':
          this.handleSetVolume(call, result);
          break;
        case 'raiseVolume':
          this.handleRaiseVolume(call, result);
          break;
        case 'lowerVolume':
          this.handleLowerVolume(call, result);
          break;
        case 'getMute':
          this.handleGetMute(call, result);
          break;
        case 'setMute':
          this.handleSetMute(call, result);
          break;
        case 'toggleMute':
          this.handleToggleMute(call, result);
          break;
        case 'updateShowSystemUI':
          this.handleUpdateShowSystemUI(call, result);
          break;
        case 'setPanelVisible':
          this.handleSetPanelVisible(call, result);
          break;
        case 'setAndroidAudioStream':
        case 'getAndroidAudioStream':
        case 'setIOSAudioSessionCategory':
        case 'getIOSAudioSessionCategory':
          result.success(null);
          break;
        default:
          result.notImplemented();
          break;
      }
    } catch (e) {
      let err = e as BusinessError;
      result.error(err.code.toString(), err.message, err.data);
    }
  }

  private handleGetVolume(call: MethodCall, result: MethodResult): void {
    const systemVolume = this.volumeManager.getVolumeByStream(volumeGroupId);
    result.success(this.systemVolumeToPercent(systemVolume).toString());
  }

  private handleSetVolume(call: MethodCall, result: MethodResult): void {
    const volume: number = call.argument('volume');
    const showUI = call.argument('showSystemUI') as boolean;
    const targetVolume = this.percentToSystemVolume(volume);
    this.component!.volume = targetVolume;
    this.component!.visible = showUI;
    result.success(null);
  }

  private handleRaiseVolume(call: MethodCall, result: MethodResult): void {
    const step = call.argument('step') as number | null;
    const showUI = call.argument('showSystemUI') as boolean ?? this.component!.visible;
    const currentVolume = this.volumeManager.getVolumeByStream(volumeGroupId);
    const currentPercent = this.systemVolumeToPercent(currentVolume);
    const stepValue = step ?? 0.15;
    const newPercent = Math.min(1.0, currentPercent + stepValue);
    const targetVolume = this.percentToSystemVolume(newPercent);
    this.component!.volume = targetVolume;
    this.component!.visible = showUI;
    result.success(null);
  }

  private handleLowerVolume(call: MethodCall, result: MethodResult): void {
    const step = call.argument('step') as number | null;
    const showUI = call.argument('showSystemUI') as boolean ?? this.component!.visible;
    const currentVolume = this.volumeManager.getVolumeByStream(volumeGroupId);
    const currentPercent = this.systemVolumeToPercent(currentVolume);
    const stepValue = step ?? 0.15;
    const newPercent = Math.max(0.0, currentPercent - stepValue);
    const targetVolume = this.percentToSystemVolume(newPercent);
    this.component!.volume = targetVolume;
    this.component!.visible = showUI;
    result.success(null);
  }

  private handleGetMute(call: MethodCall, result: MethodResult): void {
    const currentVolume = this.volumeManager.getVolumeByStream(volumeGroupId);
    result.success(currentVolume <= this.minVolume);
  }

  private handleSetMute(call: MethodCall, result: MethodResult): void {
    const isMuted = call.argument('isMuted') as boolean;
    const showUI = call.argument('showSystemUI') as boolean ?? this.component!.visible;

    if (isMuted) {
      if (!this.isMuted) {
        this.previousVolume = this.volumeManager.getVolumeByStream(volumeGroupId);
        this.component!.volume = this.minVolume;
      }
    } else {
      if (this.isMuted && this.previousVolume > this.minVolume) {
        this.component!.volume = this.previousVolume;
      }
    }
    this.isMuted = isMuted;
    this.component!.visible = showUI;
    result.success(null);
  }

  private handleToggleMute(call: MethodCall, result: MethodResult): void {
    const showUI = call.argument('showSystemUI') as boolean ?? this.component!.visible;
    const currentVolume = this.volumeManager.getVolumeByStream(volumeGroupId);

    if (this.isMuted || currentVolume <= this.minVolume) {
      if (this.previousVolume > this.minVolume) {
        this.component!.volume = this.previousVolume;
      } else {
        this.component!.volume = this.percentToSystemVolume(0.15);
      }
      this.isMuted = false;
    } else {
      this.previousVolume = currentVolume;
      this.component!.volume = this.minVolume;
      this.isMuted = true;
    }
    this.component!.visible = showUI;
    result.success(null);
  }

  private handleUpdateShowSystemUI(call: MethodCall, result: MethodResult): void {
    const isShown = call.argument('showSystemUI') as boolean;
    this.component!.visible = isShown;
    result.success(null);
  }

  private handleSetPanelVisible(call: MethodCall, result: MethodResult): void {
    const visible: boolean = call.argument('visible');
    this.component!.visible = visible;
    console.log(TAG + 'Panel visibility: ' + visible);
    result.success(true);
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
