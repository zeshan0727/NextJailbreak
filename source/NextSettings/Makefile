ARCHS = arm64 arm64e
TARGET = iphone:clang:16.5:15.0
THEOS_PACKAGE_SCHEME ?= roothide

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = NextSettings
NextSettings_FILES = Tweak.m NXPaint.m NXSkin.m NXHome.m
NextSettings_CFLAGS = -fobjc-arc -Wno-deprecated-declarations -Wno-nullability-completeness -Wno-unused-function
NextSettings_FRAMEWORKS = CoreFoundation CoreGraphics Foundation QuartzCore UIKit
NextSettings_LIBRARIES = substrate

include $(THEOS_MAKE_PATH)/tweak.mk
SUBPROJECTS += prefs
include $(THEOS_MAKE_PATH)/aggregate.mk
