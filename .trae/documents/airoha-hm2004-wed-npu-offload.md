# H3C HM2004-DU 移植无线 WED + NPU offload 计划

## 1. 目标

为 AN7581 平台的 `h3c_hm2004-du` 启用：

- **WED v1（TX 卸载）**：Airoha EN7581 WED/WDMA 引擎接管 MT7916 的无线发送 DMA。
- **NPU RX offload**：98K NPU 固件接管 MT7916 的无线接收（RX-only），并与 PPE 流表联动完成双向硬件加速。
- **5G 上行吞吐修复**：QDMA 拥塞阈值、PPE LAN fast-path、WED v1 IRQ 掩码等 czghzh 已验证的补丁。

范围：仅 hm2004 引入 NPU 固件包与 MT7916 NPU DTS；内核/WED/mt76 为 target 级共享改动。

## 2. 现状分析

### 2.1 三个仓库的关系（已核对）

| 项目 | main（当前） | refer/ponwrt-qwe-qaq | refer/ponwrt-czghzh |
| --- | --- | --- | --- |
| 公共 an7581 补丁 | 基准 | 与 main **逐字节相同** | 与 main **逐字节相同** |
| WED/NPU 内核补丁 | 无 | 990-01 ~ 995 | 990-01 ~ 995 |
| 5G 吞吐修复 | 无 | 无 | 947(lan/wan) + 996 |
| mt76 | openwrt/mt76 2026-10-28 | Sirherobrine23/mt76 2026-11-26 + 130~134 | 同左（134 更完整） |
| WED DTS | 无 | an7581.dtsi 增加 wed0/wed1 | 同左 |
| MT7916 NPU DTS | 无 | `an7581-npu-mt7916-wlan.dtsi` | 各板内联，无公共 dtsi |
| 98K 固件包 | 无 | `airoha-en7581-mt7916-npu-firmware` | 同左（文件一致） |
| hm2004 NPU 使能 | 无 | 加了 DTS 引用，**漏加固件包** | **未加 DTS**，也没加固件包 |

### 2.2 关键事实

- main 内核为 `6.18.60`（`target/linux/generic/kernel-6.18`），992 补丁正是针对 6.18.60 的适配。
- main 的 `an7581.dtsi` 已具备 `npu` 节点、`npu_binary`、`qdma0_buf/qdma1_buf`、`eth.airoha,npu`。
- hm2004 DTS 已有 `&npu { status = "okay"; }`，pcie1 的 `wifi@0,0` 已带 `airoha,npu`/`airoha,eth`；pcie0 为可选第二无线节点。
- hm2004 DRAM 512 MiB（0x80000000~0x9fffffff），`KERNEL_LOADADDR=0x8a000000`。qwe 的 NPU 预留区（0x94000000/0x95000000）在 DRAM 内且避开内核解压区，可直接复用。
- main 缺少 `CONFIG_NET_AIROHA_SOC_WED` / `CONFIG_NET_MEDIATEK_WED_COMMON`，也没有 WED 节点与 98K 固件包。
- `refer/` 是未跟踪目录；不得修改，只作为来源。

### 2.3 选择策略（关键决策）

- **内核补丁采用 czghzh 版本**：czghzh 的 991/994/995 行号基于与 main 相同的公共补丁集；qwe 的 991 行号被其 FTTR 补丁（931~938，main 不需要）整体推移（ppe.c 偏移约 288 行），无法直接应用到 main。
- **mt76 补丁采用 czghzh 的 134**：cz 版 134 依赖 cz 版 994 提供的 `hostadpt_buf[]` 与 `airoha_npu_is_mt7916_rx_only()`，且明确支持双 PCIe MT7916D + WED v1 TX-only；qwe 版 134 依赖其单 ring 的 994，二者必须成对。故 990-01/990-02/992/993（两库一致）用任一来源，991/994/995/134 用 czghzh。
- **DTS 采用 qwe 风格**：保留 main 现有 `qdma0_buf/qdma1_buf`（cz 把全局 qdma 预留区删了，hm2004 并没有补回，风险更大），只新增 WED 节点与公共 `an7581-npu-mt7916-wlan.dtsi`。
- **固件包只给 hm2004**：DEVICE_PACKAGES 增加 `airoha-en7581-mt7916-npu-firmware`；zn515xg/hg5585f 本次不动。

## 3. 变更清单

### 3.1 内核补丁（复制自 refer/ponwrt-czghzh）

目标目录：`target/linux/airoha/patches-6.18/`

| 文件 | 作用 |
| --- | --- |
| `947-net-airoha-initialize-lan-sram-congestion.patch` | AN7581 QDMA0 SRAM 动态拥塞阈值初始化 |
| `947-net-airoha-initialize-wan-sram-congestion.patch` | QDMA1 WAN 拥塞阈值初始化（补丁名按字典序 LAN 先于 WAN） |
| `990-01-net-ethernet-share-mtk-wed-ops-and-private-header.patch` | 抽出 `mtk_wed_ops` 为公共对象，供 airoha WED 复用 |
| `990-02-net-airoha-add-AN7581-WED-support.patch` | 新增 `airoha_wed.c`、WED/WDMA 驱动、`airoha,wed` 绑定 |
| `991-net-airoha-ppe-direct-cpu-programming-for-AN7581.patch` | WED/NPU 旁路 CPU 后 PPE 直接编程与初始化状态机 |
| `992-net-airoha-wed-fix-6.18.60-adaptations.patch` | 6.18.60 API 适配 |
| `993-net-airoha-npu-wlan-offload-compat.patch` | NPU WLAN 芯片枚举、PPE reason 回调扩展 |
| `994-net-airoha-npu-mt7916-98k-rx-compat.patch` | 98K MT7916 RX-only 固件、hostadpt 描述符/缓冲池 |
| `995-net-airoha-npu-fix-mailbox-doorbell-ordering.patch` | mailbox CTRL(3) 先于 CTRL(2) 门铃，避免 100ms 超时 |
| `996-net-airoha-fix-an7581-wlan-rx-ppe-fastpath-and-qdma-cngst.patch` | 关闭 AN7581 IB2_FAST_PATH、非 16K SRAM 阈值、PCE_MC、WED v1 IRQ 掩码 |

注意事项：

- 全部按文件名排序应用：947-lan → 947-wan → 990-01 … 996。
- 这些补丁是 czghzh 在“公共补丁集 = main”的树上产出的，预期零冲突；若 `make target/linux/prepare` 报 hunk 偏移，只允许机械性调整行号，不改逻辑。
- 不引入 czghzh 的 931/932/941/951（IPv6 PPPoE、桥 FDB、TTL 等）及 `04_wifi`/`sysctl.conf` 改动，它们不属于本次 WED/NPU 范围。

### 3.2 DTS

1) `target/linux/airoha/dts/an7581.dtsi`

- 在 `eth` 节点之前新增 `wed0`、`wed1`（qwe 的原文，地址 `0x1fa02000/0x1fa03000` + WDMA `0x1fa06000/0x1fa06400`，GIC 67~74）。
- 在 `eth` 节点内新增：

```dts
airoha,wed = <&wed0>, <&wed1>;
```

- **保留** 现有 `qdma0_buf: qdma0-buf@87000000`、`qdma1_buf: qdma1-buf@89000000` 及 `eth.memory-region`，不采用 czghzh 删除全局预留区的做法。

2) 新增 `target/linux/airoha/dts/an7581-npu-mt7916-wlan.dtsi`

从 `refer/ponwrt-qwe-qaq/target/linux/airoha/dts/an7581-npu-mt7916-wlan.dtsi` 原样复制：预留 `npu_pkt@94000000`（16 MiB）、`npu_ba@95000000`（2 MiB），并把 `&npu` 的 `memory-region` 设为 binary/pkt/ba、`firmware-name` 指向 98K 固件、打上 `airoha,npu-mt7916-rx`。

3) `target/linux/airoha/dts/an7581-h3c-hm2004-du.dts`

- 在 `#include "an7581.dtsi"` 之后加：

```dts
#include "an7581-npu-mt7916-wlan.dtsi"
```

- 其余（`&npu status=okay`、pcie1 `airoha,npu/airoha,eth`）保持现状。

### 3.3 内核配置 `target/linux/airoha/an7581/config-6.18`

按字母序加入：

```
CONFIG_NET_AIROHA_SOC_WED=y
CONFIG_NET_MEDIATEK_WED_COMMON=y
```

（`CONFIG_NET_AIROHA=y`、`CONFIG_NET_AIROHA_NPU=y`、`CONFIG_PCI=y` 已存在。）

### 3.4 98K 固件包

- 复制整个目录：`refer/ponwrt-qwe-qaq/package/firmware/airoha-en7581-mt7916-npu-firmware/` → `package/firmware/airoha-en7581-mt7916-npu-firmware/`。
- 内容：`Makefile` + `files/en7581_MT7916_npu_rv32.bin`（98260 B）+ `files/en7581_MT7916_npu_data.bin`（2940 B）。两参考仓库该包完全一致。
- 包 `DEPENDS:=@TARGET_airoha_an7581`，安装到 `/lib/firmware/airoha/`。

### 3.5 镜像 `target/linux/airoha/image/an7581.mk`

在 `Device/h3c_hm2004-du` 的 `DEVICE_PACKAGES` 中追加：

```
airoha-en7581-mt7916-npu-firmware
```

放在 `kmod-mt7915e kmod-mt7916-firmware` 之后、`wpad-openssl` 之前。

### 3.6 mt76（`package/kernel/mt76/Makefile` + patches）

1) 源头切到参考仓库使用的 fork（与两参考一致）：

```
PKG_SOURCE_URL:=https://github.com/Sirherobrine23/mt76
PKG_SOURCE_DATE:=2026-11-26
PKG_SOURCE_VERSION:=21c0868e12ee8a40705c83cae12d189aafad6a18
PKG_MIRROR_HASH:=skip
```

2) 模块参数：

```make
ifneq ($(CONFIG_TARGET_mediatek_filogic)$(CONFIG_TARGET_mediatek_mt7622)$(CONFIG_TARGET_airoha_an7581),)
  MODPARAMS.mt7915e:=wed_enable=Y npu_enable=1
endif
```

3) `CONFIG_PACKAGE_kmod-mt7915e` 块内追加：

```make
  ifdef CONFIG_TARGET_airoha_an7581
    PKG_MAKE_FLAGS += CONFIG_MT7915_NPU=y
    PKG_MAKE_FLAGS += CONFIG_MT76_NPU=y
    NOSTDINC_FLAGS += -DCONFIG_MT7915_NPU
    NOSTDINC_FLAGS += -DCONFIG_MT76_NPU
  endif
```

4) 新增补丁（源：`refer/ponwrt-czghzh/package/kernel/mt76/patches/`，其中 130~133 与 qwe 一致，134 用 cz 版）：

- `130-mt76-ppe-check-wcid.patch`：`mtk_wed_device_ppe_check()` 增加 wcid。
- `131-mt76-npu-pcie-base.patch`：接受 PonWrt 的 pcie0/pcie1 host bridge 基址 0x1fc00000/0x1fc20000，NPU 不可用时保持 probe。
- `132-mt76-mt7915-npu-enable-param.patch`：`npu_enable` 模块参数。
- `133-mt76-mt7915-fix-npu-rx-init-order-and-hif1-ofs.patch`：NPU RX 初始化顺序与 hif1 offset。
- `134-mt76-mt7915-adapt-npu-rx-for-airoha-98k.patch`：双 PCIe MT7916D、WED v1 TX-only、hostadpt 描述符/缓冲、BA 窗口同步、98K 描述符位域（依赖 994）。

## 4. 实施顺序

1. 复制 3.1 的 10 个内核补丁。
2. 修改 `an7581.dtsi`，新增 `an7581-npu-mt7916-wlan.dtsi`，修改 hm2004 DTS。
3. 修改 `config-6.18`。
4. 复制固件包、修改 hm2004 的 `DEVICE_PACKAGES`。
5. 修改 mt76 Makefile 并复制 5 个补丁。
6. 验证（见下）。

## 5. 验证

### 5.1 补丁/构建静态验证

```sh
cp configs/an7581.config .config
make defconfig
make target/linux/prepare V=s          # 应无 FAILED/rej
make package/kernel/mt76/prepare V=s   # fork 拉取 + 130~134 全部应用
```

检查：

- `build_dir/target-*/linux-airoha_an7581/linux-6.18.60/.rej` 不存在。
- `build_dir/target-*/linux-airoha_an7581/linux-6.18.60/drivers/net/ethernet/airoha/airoha_wed.c` 存在。
- mt76 源码中 `mt7915/npu.c`、`mt7915/npu.h` 存在，`npu_enable` 参数可见。

### 5.2 镜像与 DTB

```sh
make -j"$(nproc)"
```

- 产物：`bin/targets/airoha/an7581/*h3c*hm2004*`。
- 检查 rootfs 含 `/lib/firmware/airoha/en7581_MT7916_npu_{rv32,data}.bin`（可从 `build_dir/target-*/root-airoha/` 或临时 `make package/.../install` 产物确认）。
- DTB 检查：

```sh
dtc -I dtb -O dts build_dir/target-*/linux-airoha_an7581/image-an7581-h3c-hm2004-du.dtb \
  | grep -E -A6 'wed@|npu-pkt|npu-ba|npu@'
```

应看到 wed0/wed1、预留 pkt/ba、npu 的 `firmware-name`/`memory-region`。

### 5.3 运行时验证（真机）

- `dmesg | grep -Ei 'airoha.*wed|wed.*(attach|start)|npu|mt7915'`
  - 期望：NPU 加载 `MT7916` 98K 固件成功；WED attach/start；mt7915e probe 无 `-EOPNOTSUPP` 致命错误。
- `ls -l /lib/firmware/airoha/` 确认两个 bin。
- `cat /proc/meminfo` 观察 Ptot 减少约 18 MiB（pkt 16M + ba 2M，另有 hostadpt DMA）。
- 无线关联后：`cat /sys/kernel/debug/airoha_ppe/*`（如存在）确认 flow bind；`ethtool -S <lan>`、`/proc/net/nf_flowtable` 观察 offload 计数。
- 吞吐：有线→5G 下行、5G→有线 上行分别 iperf3，确认上行不再卡在约 350 Mbps。
- A/B 对照：`echo 0 > /sys/module/mt7915e/parameters/npu_enable` 或模块参数 `npu_enable=0`，对比 NPU 关闭时行为，确认差异来自 NPU/WED。

## 6. 风险与回退

- **mt76 fork 依赖**：`PKG_MIRROR_HASH:=skip`，fork 不可用则 `make` 直接失败（与参考仓库一致）。构建前先 `git ls-remote` 确认 commit 可用。
- **mt76 版本整体前移**：从 2026-10-28 提到 2026-11-26，会影响所有含 mt76 的 target（本仓库主要是 airoha）。若其他机型回归，需评估是否将该 fork 仅用于 airoha（本次不展开）。
- **NPU 预留内存**：hm2004 的 MemTotal 减少约 18 MiB；0x94000000 起不冲突内核解压区/UBI。
- **WED v1 只卸载 TX**：RX 依赖 98K NPU；若固件加载失败，134/131 会让 mt7915e 继续以纯 CPU/WED TX 路径工作。可用 `npu_enable=0` 逐项回退。
- **回退方式**：撤销本次新增补丁/DTS/config/mt76 改动即可；`refer/` 不参与 git，无污染。

## 7. 假设

- hm2004 的无线芯片为 MT7916D DBDC，接在 pcie1（带 eeprom 与 `airoha,npu`）；pcie0 为可选第二接口，本次不单独给 NPU。
- czghzh 的 994+134 组合与其固件包、DTS 参数（`airoha,npu-mt7916-rx`）在本板可复用；无板级私有寄存器差异。
- 本次不引入 czghzh 的 `04_wifi`、sysctl、mem8192/mem16384、FTTR 相关补丁。
