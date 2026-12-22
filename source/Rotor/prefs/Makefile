ARCHS = arm64 arm64e
TARGET = iphone:clang:16.5:15.0
THEOS_PACKAGE_SCHEME ?= roothide

include $(THEOS)/makefiles/common.mk

BUNDLE_NAME = RotorPrefs
RotorPrefs_FILES = RTPrefs.m
RotorPrefs_CFLAGS = -fobjc-arc
RotorPrefs_FRAMEWORKS = CoreFoundation Foundation UIKit
RotorPrefs_PRIVATE_FRAMEWORKS = Preferences
RotorPrefs_INSTALL_PATH = /Library/PreferenceBundles

include $(THEOS_MAKE_PATH)/bundle.mk
