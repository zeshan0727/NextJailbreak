ARCHS = arm64 arm64e
TARGET = iphone:clang:16.5:15.0
THEOS_PACKAGE_SCHEME ?= roothide

include $(THEOS)/makefiles/common.mk

BUNDLE_NAME = NextTabsPrefs
NextTabsPrefs_FILES = NTPrefs.m
NextTabsPrefs_CFLAGS = -fobjc-arc -Wno-deprecated-declarations -Wno-nullability-completeness
NextTabsPrefs_FRAMEWORKS = CoreFoundation CoreGraphics Foundation UIKit
NextTabsPrefs_PRIVATE_FRAMEWORKS = Preferences
NextTabsPrefs_INSTALL_PATH = /Library/PreferenceBundles

include $(THEOS_MAKE_PATH)/bundle.mk
