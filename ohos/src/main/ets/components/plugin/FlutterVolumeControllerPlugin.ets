import {
  FlutterPlugin,
  FlutterPluginBinding,
} from '@ohos/flutter_ohos';
import { VolumeFactory } from '../volume/VolumeFactory';

const TAG = 'FlutterVolumeControllerPlugin';

export default class FlutterVolumeControllerPlugin implements FlutterPlugin {
  getUniqueClassName(): string {
    return "FlutterVolumeControllerPlugin";
  }

  onAttachedToEngine(binding: FlutterPluginBinding): void {
    binding.getPlatformViewRegistry().registerViewFactory(
      'FlutterVolumeController_AVVolumePanel',
      new VolumeFactory(binding.getBinaryMessenger())
    );
  }

  onDetachedFromEngine(binding: FlutterPluginBinding): void {
  }
}
