# GlassBar — 美团 / 大众点评 底部标签栏玻璃质感插件
#
# 用法:
#   make package            # 生成 .deb（rootless，适用于越狱设备）
#   make package FINALPACKAGE=1
#
# 如果想给 rootful 越狱用，删掉 THEOS_PACKAGE_SCHEME 一行并改为:
#   ARCHS = arm64 arm64e
# 且 control 中 Architecture 改为 iphoneos-arm

ARCHS = arm64 arm64e
TARGET = iphone:clang:latest:14.0
THEOS_PACKAGE_SCHEME = rootless

# 调试模式：设为 1 会在 NSLog 输出探测到的标签栏类名等信息
# make clean && make package GB_DEBUG_LOG=1
GB_DEBUG_LOG ?= 0

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = GlassBar

GlassBar_FILES = Tweak.xm GlassSettings.xm
GlassBar_CFLAGS = -fobjc-arc -fobjc-weak -DGB_DEBUG_LOG=$(GB_DEBUG_LOG)
GlassBar_INSTALL_PATH = /usr/lib

include $(THEOS_MAKE_PATH)/tweak.mk
