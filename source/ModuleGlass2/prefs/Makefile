TARGET := iphone:clang:16.5:15.0
ARCHS = arm64 arm64e

include $(THEOS)/makefiles/common.mk

BUNDLE_NAME = ModuleGlassPrefs
ModuleGlassPrefs_FILES = MGRootListController.m
ModuleGlassPrefs_INSTALL_PATH = /Library/PreferenceBundles
ModuleGlassPrefs_CFLAGS = -fobjc-arc
ModuleGlassPrefs_FRAMEWORKS = Foundation UIKit CoreFoundation QuartzCore PhotosUI
ModuleGlassPrefs_PRIVATE_FRAMEWORKS = Preferences

include $(THEOS_MAKE_PATH)/bundle.mk
