ARCHS = arm64 arm64e
TARGET = iphone:clang:16.5:15.0
THEOS_PACKAGE_SCHEME = roothide
include $(THEOS)/makefiles/common.mk

TWEAK_NAME = NextWatchLink
NextWatchLink_FILES = Tweak/Tweak.x
NextWatchLink_CFLAGS = -fobjc-arc
NextWatchLink_FRAMEWORKS = Foundation AudioToolbox
include $(THEOS_MAKE_PATH)/tweak.mk

BUNDLE_NAME = NextWatchLinkPrefs
NextWatchLinkPrefs_FILES = Prefs/Prefs.m
NextWatchLinkPrefs_CFLAGS = -fobjc-arc
NextWatchLinkPrefs_FRAMEWORKS = UIKit
NextWatchLinkPrefs_LDFLAGS = -undefined dynamic_lookup
NextWatchLinkPrefs_RESOURCE_DIRS = Prefs/Resources
NextWatchLinkPrefs_INSTALL_PATH = /Library/PreferenceBundles
include $(THEOS_MAKE_PATH)/bundle.mk
