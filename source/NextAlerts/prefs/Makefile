ARCHS = arm64 arm64e
TARGET = iphone:clang:16.5:15.0
THEOS_PACKAGE_SCHEME ?= roothide

include $(THEOS)/makefiles/common.mk

BUNDLE_NAME = NextAlertsPrefs
NextAlertsPrefs_FILES = NAPrefs.m ../NALModel.m ../NALStage.m ../NALStyles.m ../NALStyles2.m ../NALStyles3.m ../NALPile.c
NextAlertsPrefs_CFLAGS = -fobjc-arc -Wno-deprecated-declarations -Wno-nullability-completeness -Wno-unused-function
NextAlertsPrefs_FRAMEWORKS = CoreFoundation CoreGraphics Foundation QuartzCore UIKit
NextAlertsPrefs_PRIVATE_FRAMEWORKS = Preferences
NextAlertsPrefs_INSTALL_PATH = /Library/PreferenceBundles

include $(THEOS_MAKE_PATH)/bundle.mk
