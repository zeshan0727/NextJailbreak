ARCHS = arm64 arm64e
TARGET = iphone:clang:latest:16.0
THEOS_PACKAGE_SCHEME = roothide
include $(THEOS)/makefiles/common.mk
TWEAK_NAME = NextWatch
NextWatch_FILES = Tweak.m
NextWatch_CFLAGS = -fobjc-arc -fblocks
NextWatch_FRAMEWORKS = Foundation UIKit CoreBluetooth
NextWatch_LDFLAGS = -Wl,-segalign,4000
include $(THEOS_MAKE_PATH)/tweak.mk
SUBPROJECTS += Monitor
include $(THEOS_MAKE_PATH)/aggregate.mk
