import {
  FlutterPlugin,
  FlutterPluginBinding,
  EventChannel,
  EventSink,
  MethodChannel,
  MethodCall,
  MethodResult,
  MethodCallHandler,
} from '@ohos/flutter_ohos';
import { VolumeFactory } from '../volume/VolumeFactory';
import { audio } from '@kit.AudioKit';
import { BusinessError } from '@ohos.base';

const TAG = 'FlutterVolumeControllerPlugin';
const VOLUME = TAG + 'volume';
const SHOW_SYSTEM_UI = TAG +'showSystemUI';
const volumeGroupId = audio.DEFAULT_VOLUME_GROUP_ID;

export default class FlutterVolumeControllerPlugin implements FlutterPlugin, MethodCallHandler {
  private eventChannel: EventChannel | undefined;
  private methodChannel: MethodChannel | undefined;
  private volumeManager: audio.AudioVolumeManager = audio.getAudioManager().getVolumeManager()
  private minVolume: number = 0;
  private volumeRange: number = 1;
  private eventSink: EventSink | null = null;
  private volumeChangeCallback: ((event: audio.StreamVolumeEvent) => void) | null = null;
  private previousVolume: number = 0.0;
  private isMuted: boolean = false;

  getUniqueClassName(): string {
    return "FlutterVolumeControllerPlugin";
  }

  onAttachedToEngine(binding: FlutterPluginBinding): void {
    binding.getPlatformViewRegistry().registerViewFactory(
      'AVVolumePanel',
      new VolumeFactory(binding.getBinaryMessenger())
    );
    this.minVolume = this.volumeManager.getMinVolumeByStream(volumeGroupId);
    this.volumeRange = this.volumeManager.getMaxVolumeByStream(volumeGroupId) - this.minVolume;

    // Initialize MethodChannel
    this.methodChannel =
      new MethodChannel(binding.getBinaryMessenger(), 'com.yosemiteyss.flutter_volume_controller/method');
    this.methodChannel.setMethodCallHandler(this);

    // Initialize EventChannel
    this.eventChannel =
      new EventChannel(binding.getBinaryMessenger(), 'com.yosemiteyss.flutter_volume_controller/event');
    this.eventChannel.setStreamHandler({
      onListen: (args: Object, events: EventSink) => this.onListen(args, events),
      onCancel: () => this.onCancel()
    });
  }

  onDetachedFromEngine(binding: FlutterPluginBinding): void {
    this.onCancel();
  }

  private systemVolumeToPercent(systemVolume: number): number {
    return (systemVolume - this.minVolume) / this.volumeRange;
  }

  private percentToSystemVolume(percent: number): number {
    return this.minVolume + percent * this.volumeRange;
  }

  private onVolumeChange(event: audio.StreamVolumeEvent): void {
    const percentVolume = this.systemVolumeToPercent(event.volume);
    console.log(TAG + 'Volume changed: ' + percentVolume);
    // Update storage with new volume
    AppStorage.setOrCreate(VOLUME, event.volume);
    this.eventSink?.success(percentVolume.toString());
  }

  private onListen(args: Object, events: EventSink): void {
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

  private onCancel(): void {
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
    // Update storage
    AppStorage.setOrCreate(VOLUME, targetVolume);
    AppStorage.setOrCreate(SHOW_SYSTEM_UI, showUI);
    // Set system volume
    result.success(null);
  }

  private handleRaiseVolume(call: MethodCall, result: MethodResult): void {
    const step = call.argument('step') as number | null;
    const showUI = call.argument('showSystemUI') as boolean ?? true;
    const currentVolume = this.volumeManager.getVolumeByStream(volumeGroupId);
    const currentPercent = this.systemVolumeToPercent(currentVolume);
    const stepValue = step ?? 0.15;
    const newPercent = Math.min(1.0, currentPercent + stepValue);
    const targetVolume = this.percentToSystemVolume(newPercent);
    // Update storage
    AppStorage.setOrCreate(VOLUME, targetVolume);
    AppStorage.setOrCreate(SHOW_SYSTEM_UI, showUI);
    result.success(null);
  }

  private handleLowerVolume(call: MethodCall, result: MethodResult): void {
    const step = call.argument('step') as number | null;
    const showUI = call.argument('showSystemUI') as boolean ?? true;
    const currentVolume = this.volumeManager.getVolumeByStream(volumeGroupId);
    const currentPercent = this.systemVolumeToPercent(currentVolume);
    const stepValue = step ?? 0.15;
    const newPercent = Math.max(0.0, currentPercent - stepValue);
    const targetVolume = this.percentToSystemVolume(newPercent);
    // Update storage
    AppStorage.setOrCreate(VOLUME, targetVolume);
    AppStorage.setOrCreate(SHOW_SYSTEM_UI, showUI);
    // Set system volume
    result.success(null);
  }

  private handleGetMute(call: MethodCall, result: MethodResult): void {
    const currentVolume = this.volumeManager.getVolumeByStream(volumeGroupId);
    result.success(currentVolume <= this.minVolume);
  }

  private handleSetMute(call: MethodCall, result: MethodResult): void {
    const isMuted = call.argument('isMuted') as boolean;
    const showUI = call.argument('showSystemUI') as boolean ?? true;

    if (isMuted) {
      if (!this.isMuted) {
        this.previousVolume = this.volumeManager.getVolumeByStream(volumeGroupId);
        // Update storage
        AppStorage.setOrCreate(VOLUME, this.minVolume);
        AppStorage.setOrCreate(SHOW_SYSTEM_UI, showUI);
      }
    } else {
      if (this.isMuted && this.previousVolume > this.minVolume) {
        // Update storage
        AppStorage.setOrCreate(VOLUME, this.previousVolume);
        AppStorage.setOrCreate(SHOW_SYSTEM_UI, showUI);
      }
    }
    this.isMuted = isMuted;
    result.success(null);
  }

  private handleToggleMute(call: MethodCall, result: MethodResult): void {
    const showUI = call.argument('showSystemUI') as boolean ?? true;
    const currentVolume = this.volumeManager.getVolumeByStream(volumeGroupId);

    if (this.isMuted || currentVolume <= this.minVolume) {
      let targetVolume: number;
      if (this.previousVolume > this.minVolume) {
        targetVolume = this.previousVolume;
      } else {
        targetVolume = this.percentToSystemVolume(0.15);
      }
      // Update storage
      AppStorage.setOrCreate(VOLUME, targetVolume);
      AppStorage.setOrCreate(SHOW_SYSTEM_UI, showUI);
      this.isMuted = false;
    } else {
      this.previousVolume = currentVolume;
      // Update storage
      AppStorage.setOrCreate(VOLUME, this.minVolume);
      AppStorage.setOrCreate(SHOW_SYSTEM_UI, showUI);
      this.isMuted = true;
    }
    result.success(null);
  }

  private handleUpdateShowSystemUI(call: MethodCall, result: MethodResult): void {
    const isShown = call.argument('showSystemUI') as boolean;
    // Update storage
    AppStorage.setOrCreate(SHOW_SYSTEM_UI, isShown);
    result.success(null);
  }

  private handleSetPanelVisible(call: MethodCall, result: MethodResult): void {
    const visible: boolean = call.argument('visible');
    // Update storage
    AppStorage.setOrCreate(SHOW_SYSTEM_UI, visible);
    console.log(TAG + 'Panel visibility: ' + visible);
    result.success(true);
  }
}
