ARCHS = arm64 arm64e
TARGET = iphone:clang:16.5:15.0
THEOS_PACKAGE_SCHEME ?= roothide

include $(THEOS)/makefiles/common.mk

BUNDLE_NAME = NextControlPrefs
NextControlPrefs_FILES = NCPrefs.m ../NCSystem.m ../NCKit.m ../NCFaces.m ../NCFaces2.m
NextControlPrefs_CFLAGS = -fobjc-arc -Wno-deprecated-declarations -Wno-nullability-completeness -Wno-unused-function
NextControlPrefs_FRAMEWORKS = AVFoundation CFNetwork CoreFoundation CoreGraphics CoreLocation Foundation QuartzCore UIKit
NextControlPrefs_PRIVATE_FRAMEWORKS = Preferences
NextControlPrefs_INSTALL_PATH = /Library/PreferenceBundles

include $(THEOS_MAKE_PATH)/bundle.mk
