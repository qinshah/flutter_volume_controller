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

export default class FlutterVolumeControllerPlugin implements FlutterPlugin, MethodCallHandler {
  private eventChannel: EventChannel | undefined;
  private methodChannel: MethodChannel | undefined;
  private volumeManager: audio.AudioVolumeManager = audio.getAudioManager().getVolumeManager();
  private minVolume: number = 0;
  private volumeRange: number = 1;
  private eventSink: EventSink | null = null;
  private volumeChangeCallback: Callback<audio.StreamVolumeEvent> | null = null;
  private unmuteVolume: number = 10.0;
  volumeLink: SubscribedAbstractProperty<number> = AppStorage.link(VOLUME);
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
    // 初始化值
    AppStorage.setOrCreate(VOLUME, this.volumeManager.getVolumeByStream(volumeGroupId));
    AppStorage.setOrCreate(SHOW_SYSTEM_UI, true);
    this.volumeLink = AppStorage.link(VOLUME);
    this.showUILink = AppStorage.link(SHOW_SYSTEM_UI);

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
    Log.d(TAG, `系统音量 ${systemVolume} 转换为百分比 ${percent}`);
    return percent;
  }

  private percentToSystemVolume(percent: number): number {
    const systemVolume = this.minVolume + percent * this.volumeRange;
    Log.d(TAG, `百分比 ${percent} 转换为系统音量 ${systemVolume}`);
    // 由于鸿蒙只支持整数音量级别
    // 而系统又自动向上取整，如0.01被设为1
    // 所以这里进行四舍五入优化
    return Math.round(systemVolume);
  }

  private onVolumeChange(event: audio.StreamVolumeEvent): void {
    Log.i(TAG, `音量变化事件: 音量=${event.volume.toPrecision(5)}`);
    if (event.volume > this.minVolume) {
      this.unmuteVolume = event.volume;
      Log.d(TAG, `更新取消静音音量为 ${this.unmuteVolume}`);
    }
    const percentVolume = this.systemVolumeToPercent(event.volume);
    Log.i(TAG, `音量已更改: ${percentVolume}`);
    // 更新音量
    this.volumeLink.set(event.volume);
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
    Log.i(TAG, `方法调用: ${call.method}`);
    try {
      switch (call.method) {
        case "getVolume":
          const volume = this.getPercentVolume();
          Log.i(TAG, `获取音量: ${volume}`);
          result.success(volume.toString());
          break;
        case "setVolume":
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
          break;
        case "updateShowSystemUI":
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
          break;
        case "raiseVolume":
          this.handleRaiseVolume(call, result);
          break;
        case "lowerVolume":
          this.handleLowerVolume(call, result);
          break;
        case "getMute":
          const isMuted = this.getMute();
          Log.i(TAG, `获取静音状态: ${isMuted}`);
          result.success(isMuted);
          break;
        case "setMute":
          this.handleSetMute(call, result);
          break;
        case "toggleMute":
          this.handleToggleMute(call, result);
          break;
        default:
          Log.w(TAG, `方法未实现: ${call.method}`);
          result.notImplemented();
          break;
      }
    } catch (e) {
      Log.e(TAG, `方法调用错误: ${e}`);
      // result.error(err.code, err.message, err.data);
    }
  }

  private getPercentVolume(): number {
    const systemVolume = this.volumeManager.getVolumeByStream(volumeGroupId);
    Log.d(TAG, `获取系统音量: ${systemVolume}`);
    return this.systemVolumeToPercent(systemVolume);
  }

  private handleSetVolume(call: MethodCall, result: MethodResult): void {
    const volume: number = call.argument("volume");
    const showUI = call.argument("showSystemUI") as boolean;
    const targetVolume = this.percentToSystemVolume(volume);
    // 更新系统音量
    Log.i(TAG, `设置系统音量: ${targetVolume}, 显示UI: ${showUI}`);
    this.volumeLink.set(targetVolume);
    this.showUILink.set(showUI);
    Log.d(TAG, `已更新音量: ${targetVolume}, 显示系统UI=${showUI}`);
    result.success(null);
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
    // 更新存储
    this.volumeLink.set(targetVolume);
    this.showUILink.set(showUI);
    Log.d(TAG, `已更新存储: 音量=${targetVolume}, 显示系统UI=${showUI}`);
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
    // 更新存储
    this.volumeLink.set(targetVolume);
    this.showUILink.set(showUI);
    Log.d(TAG, `已更新存储: 音量=${targetVolume}, 显示系统UI=${showUI}`);
    // 设置系统音量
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
    // 更新存储
    this.volumeLink.set(this.minVolume);
    this.showUILink.set(showUI);
    Log.d(TAG, `已更新存储: 音量=${this.minVolume}, 显示系统UI=${showUI}`);
  }

  private unmute(showUI: boolean) {
    if (!this.getMute()) {
      Log.d(TAG, "未静音，跳过操作");
      return;
    }
    Log.d(TAG, `取消静音到音量: ${this.unmuteVolume}`);
    this.volumeLink.set(this.unmuteVolume);
    this.showUILink.set(showUI);
    Log.d(TAG, `已更新存储: 音量=${this.unmuteVolume}, 显示系统UI=${showUI}`);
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
    Log.i(TAG, `更新系统UI显示: ${isShown}`);
    // 更新存储
    this.showUILink.set(isShown);
    Log.d(TAG, `已更新存储: 显示系统UI=${isShown}`);
    result.success(null);
  }
}
