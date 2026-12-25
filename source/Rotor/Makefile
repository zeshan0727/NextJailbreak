ARCHS = arm64 arm64e
TARGET = iphone:clang:16.5:15.0
THEOS_PACKAGE_SCHEME ?= roothide
INSTALL_TARGET_PROCESSES = SpringBoard

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = Rotor
Rotor_FILES = Tweak.m RTTheme.m RTPaper.m RTData.m RTSystem.m RTViews.m RTDial.m RTShelves.m RTBoards.m RTHeads.m RTTop.m RTStock.m RTMenu.m RTFace.m RTHome.m
Rotor_CFLAGS = -fobjc-arc -Wno-deprecated-declarations -Wno-nullability-completeness
Rotor_FRAMEWORKS = AVFoundation CoreFoundation CoreGraphics CoreMedia CoreTelephony CoreVideo EventKit Foundation LocalAuthentication MediaPlayer Network QuartzCore UIKit
Rotor_LIBRARIES = substrate sqlite3

include $(THEOS_MAKE_PATH)/tweak.mk
SUBPROJECTS += prefs
include $(THEOS_MAKE_PATH)/aggregate.mk
