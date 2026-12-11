# GlassBar — 美团 / 大众点评 玻璃标签栏插件

给 **美团**（`com.meituan.imeituan`）和 **大众点评**（`com.dianping.dpscope`）的底部标签栏
加上玻璃质感外观的 dylib 插件。功能思路参考闲鱼版 `FishGlass-Native.dylib`，代码为独立重写。

> 环境要求：越狱设备（rootless/rootful）或可侧载的设备（TrollStore 等），
> 编译需要 macOS 上的 Theos（Linux/WSL 也可以，但需要 iOS SDK）。

---

## 1. 原版 FishGlass-Native.dylib 是做什么的（静态分析结论）

对 `FishGlass-Native.dylib`（ARM64 Mach-O，Theos 编译，约 230 KB）的符号与字符串分析表明，
它是一个**纯外观类**的闲鱼美化插件：

| 组件 | 作用 |
| --- | --- |
| `FGGlassView` | 毛玻璃 `UIVisualEffectView` + 渐变高光 `CAGradientLayer`（sheen） |
| `FGSettingController` | 应用内设置面板：开关、样式、圆角、内缩滑杆、隐藏文字、隐藏/排序 Tab |
| `FGManager` / `FGNativeBridge` | 长按标签栏呼出设置、接管「卖闲置」中心按钮、Flutter 容器兼容 |
| 钩子点 | 闲鱼内部类 `FMTabBar` / `FMTabBarItem` / `PostTabBarItem` 的 `layoutSubviews`、`setTabBarItems:`、`layoutImageTitle`，全部为手工 `method_setImplementation` swizzle |
| 部署方式 | 引用路径 `@executable_path/Frameworks/FishGlass.dylib`，即以嵌入 Frameworks 的方式注入重签 IPA（无需 Substrate API） |

**没有任何网络请求、数据采集或业务逻辑钩子**——只改标签栏外观。

## 2. 本工程做了什么

在原版思路上的独立重写，针对美团/大众点评做了通用化：

- 不写死应用内部类名：运行时先按 `isKindOfClass:UITabBar` 精确探测，失败时按类名关键词启发式匹配；
- 玻璃层（毛玻璃 + 高光渐变，5 种样式）、圆角、左右内缩；
- 隐藏 Tab 文字、压暗自带背景（让玻璃透出）；
- 按标题隐藏/排序 Tab（视觉排序，不改变实际跳转行为）；
- 长按标签栏呼出设置面板，改动即时生效；
- 全手工 swizzle，**不依赖 Substrate hook API**，因此编译出的 `GlassBar.dylib`
  既能走越狱注入（deb），也能嵌入重签 IPA（与原版同样的部署方式）。

与原版的差异（v1 说明）：

1. 去掉「卖闲置」中心按钮逻辑（美团/点评没有该 Tab），以「隐藏/排序 Tab」替代；
2. 不注入应用自身设置页（原版用 `utPageName == "xyset"` 识别闲鱼设置页再插入口）；
3. 不处理 Flutter 容器（美团主标签栏为原生控件；如个别版本是 Flutter 渲染需另行适配，见 §5）。

## 3. 编译

### 没有 macOS 也能编译（推荐先看这里）

| 路线 | 说明 | 文档 |
| --- | --- | --- |
| GitHub Actions 云端编译 | 工程推到 GitHub，云端 macOS 自动编译出 `.deb`，公开仓库免费 | 仓库内 `.github/workflows/build.yml` |
| Windows WSL 本机编译 | Ubuntu 子系统装 Theos + 补丁版 iOS SDK | [WSL-构建指南.md](WSL-构建指南.md) |

#### 路线 A：GitHub Actions（最省事）

1. 注册 [GitHub](https://github.com) 账号，新建一个 **公开** 仓库（公开仓库构建免费；
   源码无密钥，公开无风险）；
2. 把本工程整个文件夹（含 `.github/workflows/build.yml`）上传到仓库
   （网页端 Add file → Upload files 拖拽即可）；
3. 上传即自动触发构建：仓库页 → **Actions** → 看到绿色对勾后，
   进入该次构建 → 底部 **Artifacts** 下载 `GlassBar-deb`；
4. 解压得到 `packages/*.deb`。

如果没自动触发，在 Actions 页点 `Build GlassBar` → **Run workflow**。

#### 路线 B：Windows WSL 本机编译

按 [WSL-构建指南.md](WSL-构建指南.md) 操作，全程本机完成。

### 路线 C：macOS 上编译

```bash
# 1. 安装 Theos（若未装）
bash -c "$(curl -fsSL https://raw.githubusercontent.com/theos/theos/master/bin/install-theos)"

# 2. 进入本目录编译（rootless，输出 .deb 到 packages/）
make clean && make package FINALPACKAGE=1

# 3. 调试版本（在 NSLog 输出探测到的标签栏类名等）
make clean && make package GB_DEBUG_LOG=1
```

- rootful 越狱：删除 `Makefile` 中 `THEOS_PACKAGE_SCHEME = rootless` 一行，
  并把 `control` 的 `Architecture` 改为 `iphoneos-arm`；
- 编译产物：`packages/com.example.glassbar_1.0.0_iphoneos-arm64.deb`（rootless 为 arm64 rootless 包）。

## 4. 安装

### 方式 A：越狱设备（deb）

把生成的 `.deb` 用 Sileo / Filza / `dpkg -i` 安装，然后在设置里重启 App。
插件带 `Filter` 限制，只在美团和大众点评进程内加载。

### 方式 B：嵌入 IPA（与原版 FishGlass 相同的部署方式，无越狱）

```bash
# 1. 编译出裸 dylib
make clean && make            # 产物 .theos/obj/debug/arm64/GlassBar.dylib

# 2. 解包 IPA，把 dylib 放进 Frameworks 并注入 load 命令
unzip Meituan.ipa -d Meituan
cp GlassBar.dylib Meituan/Payload/imeituan.app/Frameworks/GlassBar.dylib
insert_dylib "@executable_path/Frameworks/GlassBar.dylib" \
    Meituan/Payload/imeituan.app/imeituan --all-yes

# 3. 重签并打包
ldid -S Meituan/Payload/imeituan.app/Frameworks/GlassBar.dylib
ldid -S Meituan/Payload/imeituan.app/imeituan
zip -r GlassBar-Meituan.ipa Meituan/Payload
# 然后用 TrollStore 安装
```

> 注意：美团/点评有较强的完整性/风控检测，重签版本可能导致登录异常、风控验证
> 或账号被限制。仅建议在自己设备、自用账号上小规模验证。

## 5. 适配指南（如果玻璃效果没出现 / Tab 列表为空）

1. 用 `GB_DEBUG_LOG=1` 重新编译安装，在 Xcode 的 Console 或 `idevicesyslog` 里
   看 `[GlassBar] hooked tab bar class: ...`；
2. 如果没有该日志：说明标签栏不是 `UITabBar` 子类，且类名关键词没匹配上。
   用 FLEX / Frida 找到实际类名后，在 `Tweak.xm` 顶部修改：

   ```objc
   static NSString * const kGBExtraBarHints[] = { @"mt_tabbar", nil };
   ```

3. 如果玻璃出现了但「Tab 管理」列表为空：Tab 项视图不是 `UITabBarButton`
   也没有 `UILabel` 标题。用 FLEX 找到 Tab 项类名后修改：

   ```objc
   static NSString * const kGBExtraItemHints[] = { @"mt_tabitem", nil };
   ```

4. 如果某个版本标签栏是 Flutter 渲染的（参考闲鱼原版对 `FBFlutterViewContainer` /
   `FM3FlutterViewContainer` 的处理）：需要 hook Flutter 容器并在其上覆盖玻璃层，
   v1 未包含此逻辑，属于后续适配点。

## 6. 风险提示（务必阅读）

- 修改并注入第三方 App 违反其用户协议，也绕过苹果的签名与沙箱设计；
- 美团/大众点评风控可能把插件注入判定为异常环境，存在**账号受限/封禁风险**；
- 在中国大陆，以技术手段干扰他人网络产品/服务正常功能存在法律风险
  （如《反不正当竞争法》第十二条），本插件仅建议用于个人学习与自用设备；
- 本工程只做外观美化，请勿在此基础上扩展数据采集、自动下单、抢单等功能。

## 7. 已知限制

- Tab 排序是视觉层面的（按钮位置），点按行为仍由 App 内部索引决定；
- 隐藏文字会同时隐藏角标以外的一层文本标签，个别自定义标签栏可能把角标
  画在普通 UILabel 上，届时角标也会被隐藏；
- 只 hook 第一个探测到的标签栏类；App 内如果同时存在多个不同类的标签栏，
  其余的不生效（同类自动生效）。
