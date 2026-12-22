ARCHS = arm64 arm64e
TARGET = iphone:clang:16.5:15.0
THEOS_PACKAGE_SCHEME ?= roothide

include $(THEOS)/makefiles/common.mk

BUNDLE_NAME = NextLockPrefs
NextLockPrefs_FILES = NLPrefs.m NLPages.m NLFonts.m NLLooks.m NLArrange.m ../NLConfig.m ../NLAssets.m ../NLCanvas.m ../NLLookArt.m ../NLLook.c
../NLLook.c_CFLAGS = -O3
NextLockPrefs_CFLAGS = -fobjc-arc -Wno-deprecated-declarations -Wno-nullability-completeness -Wno-unused-function
NextLockPrefs_FRAMEWORKS = CoreFoundation CoreGraphics CoreText Foundation ImageIO PhotosUI QuartzCore UIKit UniformTypeIdentifiers
NextLockPrefs_PRIVATE_FRAMEWORKS = Preferences
NextLockPrefs_INSTALL_PATH = /Library/PreferenceBundles

include $(THEOS_MAKE_PATH)/bundle.mk
