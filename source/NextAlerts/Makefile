ARCHS = arm64 arm64e
TARGET = iphone:clang:16.5:15.0
THEOS_PACKAGE_SCHEME ?= roothide
INSTALL_TARGET_PROCESSES = SpringBoard

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = NextAlerts
NextAlerts_FILES = Tweak.m NALModel.m NALStage.m NALStyles.m NALStyles2.m NALStyles3.m NALFull.m NALPile.c
NextAlerts_CFLAGS = -fobjc-arc -Wno-deprecated-declarations -Wno-nullability-completeness -Wno-unused-function
NextAlerts_FRAMEWORKS = CoreFoundation CoreGraphics Foundation QuartzCore UIKit
NextAlerts_LIBRARIES = substrate

include $(THEOS_MAKE_PATH)/tweak.mk
SUBPROJECTS += prefs
include $(THEOS_MAKE_PATH)/aggregate.mk
