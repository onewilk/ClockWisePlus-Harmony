import { connection } from '@kit.NetworkKit';
import { wifiManager } from '@kit.ConnectivityKit';

/**
 * 网络绑定。
 *
 * 场景：配网时本机连上时钟发出的热点（-Clock-），该热点没有外网，
 * 系统可能仍把蜂窝网络作为默认出口，导致访问 http://192.168.4.1 失败。
 * connection.setAppNet 可以把本进程的 socket 固定到指定网络（只需 INTERNET 权限），
 * 这样即使热点无外网也能正常访问设备。
 *
 * 用完必须 unbind：热点断开后进程仍绑在那个已经不存在的网络上，之后所有请求都会失败。
 * unbind 恢复的是绑定前 getAppNet 拿到的句柄（未绑定时 netId 为 0），而不是「当前默认网络」，
 * 否则会把应用又钉死在家里的 WiFi 上，换到蜂窝网络后同样失效。
 */
export class NetBinding {
  private static saved: connection.NetHandle | null = null;
  private static bound: boolean = false;

  static readonly AP_KEYWORD: string = '-Clock-';

  static async isOnClockAp(): Promise<boolean> {
    const ssid: string = await NetBinding.currentSsid();
    return ssid.indexOf(NetBinding.AP_KEYWORD) >= 0;
  }

  static async currentSsid(): Promise<string> {
    try {
      const info = await wifiManager.getLinkedInfo();
      const s: string = info.ssid === undefined || info.ssid === null ? '' : info.ssid;
      // 部分系统版本会带上引号
      return s.replace(/^"(.*)"$/, '$1');
    } catch (e) {
      return '';
    }
  }

  private static async isWifi(net: connection.NetHandle): Promise<boolean> {
    const caps = await connection.getNetCapabilities(net);
    for (let k = 0; k < caps.bearerTypes.length; k++) {
      if (caps.bearerTypes[k] === connection.NetBearType.BEARER_WIFI) {
        return true;
      }
    }
    return false;
  }

  private static async ipv4Of(net: connection.NetHandle): Promise<string> {
    const props = await connection.getConnectionProperties(net);
    for (let k = 0; k < props.linkAddresses.length; k++) {
      const addr = props.linkAddresses[k].address;
      if ((addr.family === undefined || addr.family === 1) && addr.address.indexOf(':') < 0) {
        return addr.address;
      }
    }
    return '';
  }

  /**
   * 把本应用绑定到 WiFi 网络。
   * @param preferPrefix 例如 '192.168.4.'，优先匹配该网段
   * @returns 绑定到的 IP，失败返回空串
   */
  static async bindWifi(preferPrefix: string = ''): Promise<string> {
    try {
      const nets: connection.NetHandle[] = await connection.getAllNets();
      let target: connection.NetHandle | null = null;
      let targetIp: string = '';
      for (let i = 0; i < nets.length; i++) {
        if (!(await NetBinding.isWifi(nets[i]))) {
          continue;
        }
        const ip: string = await NetBinding.ipv4Of(nets[i]);
        if (ip.length === 0) {
          continue;
        }
        if (preferPrefix.length === 0 || ip.startsWith(preferPrefix)) {
          target = nets[i];
          targetIp = ip;
          break;
        }
        if (target === null) {
          target = nets[i];
          targetIp = ip;
        }
      }
      if (target === null) {
        return '';
      }
      if (!NetBinding.bound) {
        NetBinding.saved = await connection.getAppNet();
      }
      await connection.setAppNet(target);
      NetBinding.bound = true;
      return targetIp;
    } catch (e) {
      return '';
    }
  }

  /** 恢复绑定前的网络出口。没绑定过时什么也不做，可以放心重复调用。 */
  static async unbind(): Promise<void> {
    if (!NetBinding.bound) {
      return;
    }
    NetBinding.bound = false;
    const saved: connection.NetHandle | null = NetBinding.saved;
    NetBinding.saved = null;
    try {
      if (saved !== null) {
        await connection.setAppNet(saved);
        return;
      }
    } catch (e) {
      // 个别版本不接受 netId 0，退回绑定默认网络
    }
    try {
      const def: connection.NetHandle = await connection.getDefaultNet();
      if (def.netId !== 0) {
        await connection.setAppNet(def);
      }
    } catch (e) {
      // 忽略
    }
  }
}
