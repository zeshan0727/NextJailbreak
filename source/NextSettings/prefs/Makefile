ARCHS = arm64 arm64e
TARGET = iphone:clang:16.5:15.0
THEOS_PACKAGE_SCHEME ?= roothide

include $(THEOS)/makefiles/common.mk

BUNDLE_NAME = NextSettingsPrefs
NextSettingsPrefs_FILES = NXPrefs.m
NextSettingsPrefs_CFLAGS = -fobjc-arc -Wno-deprecated-declarations -Wno-nullability-completeness
NextSettingsPrefs_FRAMEWORKS = CoreFoundation CoreGraphics Foundation UIKit
NextSettingsPrefs_PRIVATE_FRAMEWORKS = Preferences
NextSettingsPrefs_INSTALL_PATH = /Library/PreferenceBundles

include $(THEOS_MAKE_PATH)/bundle.mk
