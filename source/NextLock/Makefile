ARCHS = arm64 arm64e
TARGET = iphone:clang:16.5:15.0
THEOS_PACKAGE_SCHEME ?= roothide
INSTALL_TARGET_PROCESSES = SpringBoard

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = NextLock
NextLock_FILES = Tweak.m NLConfig.m NLAssets.m NLCanvas.m NLLookArt.m NLLook.c
NLLook.c_CFLAGS = -O3
NextLock_CFLAGS = -fobjc-arc -Wno-deprecated-declarations -Wno-nullability-completeness -Wno-unused-function
NextLock_FRAMEWORKS = CoreFoundation CoreGraphics CoreText Foundation ImageIO QuartzCore UIKit
NextLock_LIBRARIES = substrate

include $(THEOS_MAKE_PATH)/tweak.mk
SUBPROJECTS += prefs
include $(THEOS_MAKE_PATH)/aggregate.mk
