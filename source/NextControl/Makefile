ARCHS = arm64 arm64e
TARGET = iphone:clang:16.5:15.0
THEOS_PACKAGE_SCHEME ?= roothide
INSTALL_TARGET_PROCESSES = SpringBoard

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = NextControl
NextControl_FILES = Tweak.m NCSystem.m NCKit.m NCFaces.m NCFaces2.m
NextControl_CFLAGS = -fobjc-arc -Wno-deprecated-declarations -Wno-nullability-completeness -Wno-unused-function
NextControl_FRAMEWORKS = AVFoundation CFNetwork CoreFoundation CoreGraphics CoreLocation Foundation QuartzCore UIKit
NextControl_LIBRARIES = substrate

include $(THEOS_MAKE_PATH)/tweak.mk
SUBPROJECTS += prefs
include $(THEOS_MAKE_PATH)/aggregate.mk
