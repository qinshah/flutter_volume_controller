import {
  FlutterPlugin, FlutterPluginBinding,
  EventChannel, EventSink,
  BinaryMessenger,
} from '@ohos/flutter_ohos';
import { VolumeFactory } from '../volume/VolumeFactory';
import { audio } from '@kit.AudioKit';
import { BusinessError } from '@ohos.base';

const TAG = 'FlutterVolumeControllerPlugin';
const volumeGroupId = audio.DEFAULT_VOLUME_GROUP_ID;

export default class FlutterVolumeControllerPlugin implements FlutterPlugin {
  private eventChannel: EventChannel | undefined;
  private volumeManager: audio.AudioVolumeManager| undefined;
  private minVolume: number = 0;
  private volumeRange: number = 0;
  private eventSink: EventSink | null = null;
  private volumeChangeCallback: ((event: audio.StreamVolumeEvent) => void) | null = null;

  getUniqueClassName(): string {
    return "FlutterVolumeControllerPlugin";
  }

  onAttachedToEngine(binding: FlutterPluginBinding): void {
    binding.getPlatformViewRegistry().registerViewFactory(
      'AVVolumePanel',
      new VolumeFactory(binding.getBinaryMessenger())
    );

    this.volumeManager = audio.getAudioManager().getVolumeManager();
    this.minVolume = this.volumeManager.getMinVolumeByStream(volumeGroupId);
    this.volumeRange = this.volumeManager.getMaxVolumeByStream(volumeGroupId) - this.minVolume;

    this.eventChannel = new EventChannel(binding.getBinaryMessenger(), 'com.yosemiteyss.flutter_volume_controller/event');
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

  private onVolumeChange(event: audio.StreamVolumeEvent): void {
    const percentVolume = this.systemVolumeToPercent(event.volume);
    console.log(TAG + 'Volume changed: ' + percentVolume);
    this.eventSink?.success(percentVolume.toString());
  }

  private onListen(args: Object, events: EventSink): void {
    this.eventSink = events;
    const record = args as Record<string, Object>;
    const emitOnStart = record['emitOnStart'] as boolean ?? true;

    this.volumeChangeCallback = (event: audio.StreamVolumeEvent) => {
      this.onVolumeChange(event);
    };

    this.volumeManager!.on('streamVolumeChange', audio.StreamUsage.STREAM_USAGE_MUSIC, this.volumeChangeCallback);

    if (emitOnStart) {
      const currentVolume = this.volumeManager!.getVolumeByStream(volumeGroupId);
      events.success(this.systemVolumeToPercent(currentVolume).toString());
    }
  }

  private onCancel(): void {
    if (this.volumeChangeCallback) {
      try {
        this.volumeManager!.off('streamVolumeChange', this.volumeChangeCallback);
      } catch (e) {
        console.error(TAG, 'Failed to remove volume listener: ' + e);
      }
      this.volumeChangeCallback = null;
    }
    this.eventSink = null;
  }
}
