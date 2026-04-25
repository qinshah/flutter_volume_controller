import {
  FlutterPlugin,
  FlutterPluginBinding,
  EventChannel,
  EventSink,
  MethodChannel,
  MethodCall,
  MethodResult,
  MethodCallHandler,
  Log,
} from "@ohos/flutter_ohos";
import { VolumeFactory } from "../volume/VolumeFactory";
import { audio } from "@kit.AudioKit";

const TAG = "FlutterVolumeControllerPlugin";
const VIEW_INITIALIZED = TAG + "viewInitialized";
const VOLUME = TAG + "volume";
const SHOW_SYSTEM_UI = TAG + "showSystemUI";
const volumeGroupId = audio.DEFAULT_VOLUME_GROUP_ID;
AppStorage.setOrCreate(VOLUME, 1.0);
AppStorage.setOrCreate(SHOW_SYSTEM_UI, true);
AppStorage.setOrCreate(VIEW_INITIALIZED, false);

export default class FlutterVolumeControllerPlugin implements FlutterPlugin, MethodCallHandler {
  private eventChannel: EventChannel | undefined;
  private methodChannel: MethodChannel | undefined;
  private volumeManager: audio.AudioVolumeManager = audio.getAudioManager().getVolumeManager();
  private minVolume: number = 0;
  private volumeRange: number = 1;
  private eventSink: EventSink | null = null;
  private volumeChangeCallback: Callback<audio.StreamVolumeEvent> | null = null;
  private unmuteVolume: number = 10.0;
  systemVolumeLink: SubscribedAbstractProperty<number> = AppStorage.link(VOLUME);
  showUILink: SubscribedAbstractProperty<boolean> = AppStorage.link(SHOW_SYSTEM_UI);

  getUniqueClassName(): string {
    return TAG;
  }

  onAttachedToEngine(binding: FlutterPluginBinding): void {
    Log.i(TAG, "正在附加到引擎");
    binding
      .getPlatformViewRegistry()
      .registerViewFactory("AVVolumePanel", new VolumeFactory(binding.getBinaryMessenger()));
    this.minVolume = this.volumeManager.getMinVolumeByStream(volumeGroupId);
    this.volumeRange = this.volumeManager.getMaxVolumeByStream(volumeGroupId) - this.minVolume;
    Log.i(TAG, `音量范围: 最小=${this.minVolume}, 最大=${this.minVolume + this.volumeRange}`);
    // 初始化系统音量
    this.setSystemVolume(this.volumeManager.getVolumeByStream(volumeGroupId));
    // this.systemVolumeLink = AppStorage.link(VOLUME);
    // this.showUILink = AppStorage.link(SHOW_SYSTEM_UI);

    // 初始化MethodChannel
    this.methodChannel = new MethodChannel(
      binding.getBinaryMessenger(),
      "com.yosemiteyss.flutter_volume_controller/method",
    );
    this.methodChannel.setMethodCallHandler(this);
    Log.i(TAG, "MethodChannel初始化完成");

    // 初始化EventChannel
    this.eventChannel = new EventChannel(
      binding.getBinaryMessenger(),
      "com.yosemiteyss.flutter_volume_controller/event",
    );
    this.eventChannel.setStreamHandler({
      onListen: (args: Object, events: EventSink) => this.onListen(args, events),
      onCancel: () => this.onCancel(),
    });
    Log.i(TAG, "EventChannel初始化完成");
  }

  onDetachedFromEngine(binding: FlutterPluginBinding): void {
    Log.i(TAG, "正在从引擎分离");
    this.onCancel();
  }

  private systemVolumeToPercent(systemVolume: number): number {
    const percent = (systemVolume - this.minVolume) / this.volumeRange;
    return percent;
  }

  private percentToSystemVolume(percent: number): number {
    // 由于鸿蒙只支持整数音量级别
    // 而系统又自动向上取整，如0.01被设为1
    // 所以这里进行四舍五入优化
    const systemVolume = Math.round(this.minVolume + percent * this.volumeRange);
    return systemVolume;
  }

  private onVolumeChange(event: audio.StreamVolumeEvent): void {
    Log.i(TAG, `音量变化事件: 音量=${event.volume.toPrecision(5)}`);
    if (event.volume > this.minVolume) {
      this.unmuteVolume = event.volume;
      Log.d(TAG, `更新取消静音音量为 ${this.unmuteVolume}`);
    }
    const percentVolume = this.systemVolumeToPercent(event.volume);
    Log.i(TAG, `音量已更改: ${percentVolume}`);
    this.eventSink?.success(percentVolume.toString());
    Log.d(TAG, "已向Flutter发送音量变化事件");
  }

  private onCancel(): void {
    Log.i(TAG, "取消音量监听器");
    if (this.volumeChangeCallback) {
      try {
        this.volumeManager.off("streamVolumeChange", this.volumeChangeCallback);
        Log.i(TAG, "音量变化监听器已移除");
      } catch (e) {
        Log.e(TAG, "移除音量监听器失败: " + e);
      }
      this.volumeChangeCallback = null;
    }
    this.eventSink = null;
    Log.d(TAG, "事件接收器已清除");
  }

  private onListen(args: Object, events: EventSink): void {
    Log.i(TAG, "开始监听音量变化");
    this.eventSink = events;
    const record = args as Record<string, Object>;
    const emitOnStart = (record["emitOnStart"] as boolean) ?? true;
    Log.d(TAG, `启动时发送: ${emitOnStart}`);

    this.volumeChangeCallback = (event: audio.StreamVolumeEvent) => {
      this.onVolumeChange(event);
    };

    this.volumeManager.on(
      "streamVolumeChange",
      audio.StreamUsage.STREAM_USAGE_MUSIC,
      this.volumeChangeCallback,
    );
    Log.i(TAG, "音量变化监听器已注册");

    if (emitOnStart) {
      const currentVolume = this.volumeManager.getVolumeByStream(volumeGroupId);
      const percentVolume = this.systemVolumeToPercent(currentVolume);
      events.success(percentVolume.toString());
      Log.i(TAG, `已发送初始音量: ${percentVolume}`);
    }
  }

  onMethodCall(call: MethodCall, result: MethodResult): void {
    try {
      switch (call.method) {
        case "getVolume":
          Log.d(TAG, `getVolume：——————————————————————————————————`);
          const percentVolume = this.getPercentVolume().toString();
          Log.d(TAG, `获取到百分比音量${percentVolume}`);
          result.success(percentVolume);
          Log.d(TAG, `getVolume：——————————————————————————————————`);
          break;
        case "setVolume":
          Log.d(TAG, `setVolume：——————————————————————————————————`);
          if (!AppStorage.get(VIEW_INITIALIZED)) {
            result.error(
              "viewNotInitialized",
              "Volume view not initialized",
              "在创建OhosView前无法设置音量",
            );
            Log.e(TAG, "音量视图未初始化");
            // break;
          }
          this.handleSetVolume(call, result);
          Log.d(TAG, `setVolume：——————————————————————————————————`);
          break;
        case "updateShowSystemUI":
          Log.d(TAG, `updateShowSystemUI：——————————————————————————————————`);
          if (!AppStorage.get(VIEW_INITIALIZED)) {
            result.error(
              "viewNotInitialized",
              "Volume view not initialized",
              "在创建OhosView前无法更新系统UI显示",
            );
            Log.e(TAG, "音量视图未初始化");
            // break;
          }
          this.handleUpdateShowSystemUI(call, result);
          Log.d(TAG, `updateShowSystemUI：——————————————————————————————————`);
          break;
        case "raiseVolume":
          Log.d(TAG, `raiseVolume：——————————————————————————————————`);
          this.handleRaiseVolume(call, result);
          Log.d(TAG, `raiseVolume：——————————————————————————————————`);
          break;
        case "lowerVolume":
          Log.d(TAG, `lowerVolume：——————————————————————————————————`);
          this.handleLowerVolume(call, result);
          Log.d(TAG, `lowerVolume：——————————————————————————————————`);
          break;
        case "getMute":
          Log.d(TAG, `getMute：——————————————————————————————————`);
          const isMuted = this.getMute();
          Log.i(TAG, `获取静音状态: ${isMuted}`);
          result.success(isMuted);
          Log.d(TAG, `getMute：——————————————————————————————————`);
          break;
        case "setMute":
          Log.d(TAG, `setMute：——————————————————————————————————`);
          this.handleSetMute(call, result);
          Log.d(TAG, `setMute：——————————————————————————————————`);
          break;
        case "toggleMute":
          Log.d(TAG, `toggleMute：——————————————————————————————————`);
          this.handleToggleMute(call, result);
          Log.d(TAG, `toggleMute：——————————————————————————————————`);
          break;
        default:
          Log.d(TAG, `default：——————————————————————————————————`);
          Log.w(TAG, `方法未实现: ${call.method}`);
          result.notImplemented();
          Log.d(TAG, `default：——————————————————————————————————`);
          break;
      }
    } catch (e) {
      Log.e(TAG, `方法调用错误: ${e}`);
      // result.error(err.code, err.message, err.data);
    }
  }

  private getPercentVolume(): number {
    const systemVolume = this.volumeManager.getVolumeByStream(volumeGroupId);
    return this.systemVolumeToPercent(systemVolume);
  }

  private handleSetVolume(call: MethodCall, result: MethodResult): void {
    const volume: number = call.argument("volume");
    const showUI = call.argument("showSystemUI") as boolean;
    const targetVolume = this.percentToSystemVolume(volume);
    this.setSystemVolume(targetVolume);
    this.setShowUI(showUI);
    result.success(null);
  }

  private setSystemVolume(systemVolume: number) {
    if (systemVolume === this.systemVolumeLink.get()) {
      Log.i(TAG, `系统音量一致(${systemVolume})，跳过设置`);
      return;
    }
    this.systemVolumeLink.set(systemVolume);
    Log.i(TAG, `已设置系统音量: ${systemVolume}`);
  }

  private setShowUI(showUI: boolean) {
    if (showUI === this.showUILink.get()) {
      Log.i(TAG, `音量条显隐一致(${showUI})，跳过设置`);
      return;
    }
    this.showUILink.set(showUI);
    Log.i(TAG, `已设置音量条显隐: ${showUI}`);
  }

  private handleRaiseVolume(call: MethodCall, result: MethodResult): void {
    const step = call.argument("step") as number | null;
    const showUI = (call.argument("showSystemUI") as boolean) ?? true;
    Log.i(TAG, `增加音量: 步长=${step}, 显示UI=${showUI}`);
    const currentVolume = this.volumeManager.getVolumeByStream(volumeGroupId);
    const currentPercent = this.systemVolumeToPercent(currentVolume);
    const stepValue = step ?? 0.15;
    const newPercent = Math.min(1.0, currentPercent + stepValue);
    const targetVolume = this.percentToSystemVolume(newPercent);
    Log.d(TAG, `当前音量: ${currentPercent}, 新音量: ${newPercent}`);
    this.setSystemVolume(targetVolume);
    this.setShowUI(showUI);
    result.success(null);
  }

  private handleLowerVolume(call: MethodCall, result: MethodResult): void {
    const step = call.argument("step") as number | null;
    const showUI = (call.argument("showSystemUI") as boolean) ?? true;
    Log.i(TAG, `降低音量: 步长=${step}, 显示UI=${showUI}`);
    const currentVolume = this.volumeManager.getVolumeByStream(volumeGroupId);
    const currentPercent = this.systemVolumeToPercent(currentVolume);
    const stepValue = step ?? 0.15;
    const newPercent = Math.max(0.0, currentPercent - stepValue);
    const targetVolume = this.percentToSystemVolume(newPercent);
    Log.d(TAG, `当前音量: ${currentPercent}, 新音量: ${newPercent}`);
    this.setSystemVolume(targetVolume);
    this.setShowUI(showUI);
    result.success(null);
  }

  private getMute(): boolean {
    const systemVolume = this.volumeManager.getVolumeByStream(volumeGroupId);
    const isMuted = systemVolume <= this.minVolume;
    Log.d(
      TAG,
      `获取静音状态: 系统音量=${systemVolume}, 最小音量=${this.minVolume}, 是否静音=${isMuted}`,
    );
    return isMuted;
  }

  private handleSetMute(call: MethodCall, result: MethodResult): void {
    const mute = call.argument("isMuted") as boolean;
    const showUI = (call.argument("showSystemUI") as boolean) ?? true;
    Log.i(TAG, `设置静音: ${mute}, 显示UI: ${showUI}`);

    mute ? this.mute(showUI) : this.unmute(showUI);
    result.success(null);
  }

  private mute(showUI: boolean) {
    if (this.getMute()) {
      Log.d(TAG, "已经静音，跳过操作");
      return;
    }
    this.setSystemVolume(this.minVolume);
    this.setShowUI(showUI);
  }

  private unmute(showUI: boolean) {
    if (!this.getMute()) {
      Log.d(TAG, "未静音，跳过操作");
      return;
    }
    Log.d(TAG, `将设置系统音量到: ${this.unmuteVolume} 以取消静音`);
    this.setSystemVolume(this.unmuteVolume);
    this.setShowUI(showUI);
  }

  private handleToggleMute(call: MethodCall, result: MethodResult): void {
    const showUI = (call.argument("showSystemUI") as boolean) ?? true;
    const currentMute = this.getMute();
    const newMute = !currentMute;
    Log.i(TAG, `切换静音: 当前=${currentMute}, 新状态=${newMute}, 显示UI=${showUI}`);
    newMute ? this.mute(showUI) : this.unmute(showUI);
    result.success(null);
  }

  private handleUpdateShowSystemUI(call: MethodCall, result: MethodResult): void {
    const isShown = call.argument("showSystemUI") as boolean;
    this.setShowUI(isShown);
    result.success(null);
  }
}
