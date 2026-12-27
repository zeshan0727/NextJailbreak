ARCHS = arm64 arm64e
TARGET = iphone:clang:16.5:15.0
THEOS_PACKAGE_SCHEME ?= roothide

include $(THEOS)/makefiles/common.mk

BUNDLE_NAME = RotorPrefs
RotorPrefs_FILES = RTPrefs.m RTSettings.m ../RTTheme.m ../RTGlass.m ../RTData.m ../RTSystem.m ../RTViews.m ../RTDial.m ../RTShelves.m ../RTBoards.m ../RTHeads.m ../RTTop.m ../RTStock.m ../RTMenu.m ../RTHome.m
RotorPrefs_CFLAGS = -fobjc-arc -Wno-deprecated-declarations -Wno-nullability-completeness
RotorPrefs_FRAMEWORKS = AVFoundation CoreFoundation CoreGraphics CoreTelephony EventKit Foundation LocalAuthentication MediaPlayer Network QuartzCore UIKit
RotorPrefs_LIBRARIES = sqlite3
RotorPrefs_PRIVATE_FRAMEWORKS = Preferences
RotorPrefs_INSTALL_PATH = /Library/PreferenceBundles

include $(THEOS_MAKE_PATH)/bundle.mk
