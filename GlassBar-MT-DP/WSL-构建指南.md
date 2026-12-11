# 在 Windows 上编译（WSL 路线，无需 macOS）

用 Windows 自带的 WSL（Ubuntu 子系统）安装 Theos 和补丁版 iOS SDK，
在本机编译出 `.deb`。全程免费、离线可用。

> 更省事的替代方案：见 README §3 的 GitHub Actions 路线（云端 macOS 编译）。

## 一、安装 WSL（PowerShell，管理员）

```powershell
wsl --install -d Ubuntu-24.04
```

装完按提示重启，设置 Ubuntu 用户名/密码。

## 二、进入 Ubuntu，安装依赖

```bash
sudo apt update
sudo apt install -y git make perl clang lld curl unzip xz-utils dpkg-dev libssl-dev libplist-dev
```

安装签名工具 ldid（Procursus 官方预编译 Linux 版）：

```bash
curl -L -o /tmp/ldid https://github.com/ProcursusTeam/ldid/releases/latest/download/ldid_linux_x86_64
sudo install -m 755 /tmp/ldid /usr/local/bin/ldid
```

> 如果上面链接失效：打开 https://github.com/ProcursusTeam/ldid/releases
> 找到 `ldid_linux_x86_64` 下载；或者从源码编译：
> `git clone https://github.com/ProcursusTeam/ldid && cd ldid && make -j$(nproc) && sudo make install`

## 三、安装 Theos 与 iOS SDK

```bash
# Theos
export THEOS=~/theos
git clone --recursive https://github.com/theos/theos.git $THEOS
echo 'export THEOS=~/theos' >> ~/.bashrc
echo 'export PATH=$THEOS/bin:$PATH' >> ~/.bashrc

# iOS SDK（补丁版，Linux 可用）。16.5 不存在就换 15.5 等其它版本
mkdir -p $THEOS/sdks
git clone --depth 1 --filter=blob:none --sparse https://github.com/theos/sdks /tmp/sdks
cd /tmp/sdks && git sparse-checkout set iPhoneOS16.5.sdk
mv iPhoneOS16.5.sdk $THEOS/sdks/
```

## 四、编译本项目

```bash
# 把 Windows 上的工程复制进 WSL（避免直接在 /mnt/c 上编译，会慢）
cp -r /mnt/c/Users/cunz/Downloads/GlassBar-MT-DP ~/GlassBar-MT-DP
cd ~/GlassBar-MT-DP

# 重新加载环境变量
source ~/.bashrc

# 编译（rootless，输出 packages/*.deb）
make clean && make package FINALPACKAGE=1

# 把产物拷回 Windows 下载目录
cp packages/*.deb /mnt/c/Users/cunz/Downloads/
```

## 五、常见问题

1. **`ldid` 报 "cannot find arm64..."**：检查 `$THEOS/sdks` 下 SDK 文件夹名，
   Makefile 的 `TARGET` 会自动挑最新的 SDK；如果 SDK 版本太老（< 14.0），
   把 Makefile 里的部署目标改小，如 `TARGET = iphone:clang:latest:14.0` → 保持即可。
2. **rootful 越狱设备**（unc0ver 等旧越狱）：删掉 Makefile 中
   `THEOS_PACKAGE_SCHEME = rootless` 一行，并把 control 的
   `Architecture` 改为 `iphoneos-arm`。
3. **clang 版本太新告警**：一般只是警告，不影响产物。
4. **编译慢**：首次需要下载 Theos 子模块和 SDK，耐心等待。
