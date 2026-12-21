ARCHS = arm64 arm64e
TARGET = iphone:clang:16.5:16.0
THEOS_PACKAGE_SCHEME = roothide

include $(THEOS)/makefiles/common.mk

BUNDLE_NAME = NextNotifyPrefs
NextNotifyPrefs_FILES = NNPrefs.m NNPreview.m NNPages.m NGController.m
NextNotifyPrefs_CFLAGS = -fobjc-arc -Wno-deprecated-declarations -Wno-nullability-completeness -Wno-unused-function
NextNotifyPrefs_FRAMEWORKS = CoreFoundation Foundation PhotosUI QuartzCore UIKit
NextNotifyPrefs_PRIVATE_FRAMEWORKS = Preferences
NextNotifyPrefs_INSTALL_PATH = /Library/PreferenceBundles

include $(THEOS_MAKE_PATH)/bundle.mk
