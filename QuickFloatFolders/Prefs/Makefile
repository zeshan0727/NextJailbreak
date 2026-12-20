TARGET := iphone:clang:16.5:15.0
ARCHS = arm64 arm64e
include $(THEOS)/makefiles/common.mk
BUNDLE_NAME = QuickFloatPrefs
QuickFloatPrefs_FILES = QFPrefsRootListController.m
QuickFloatPrefs_INSTALL_PATH = /Library/PreferenceBundles
QuickFloatPrefs_CFLAGS = -fobjc-arc -Wno-deprecated-declarations
QuickFloatPrefs_FRAMEWORKS = UIKit Foundation QuartzCore
QuickFloatPrefs_PRIVATE_FRAMEWORKS = Preferences
include $(THEOS_MAKE_PATH)/bundle.mk
