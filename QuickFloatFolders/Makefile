ARCHS = arm64 arm64e
TARGET = iphone:clang:latest:15.0
THEOS_PACKAGE_SCHEME = roothide
INSTALL_TARGET_PROCESSES = SpringBoard Preferences
include $(THEOS)/makefiles/common.mk
TWEAK_NAME = QuickFloatFolders QuickFloatKeyboardRelay
QuickFloatFolders_FILES = Tweak.xm
QuickFloatFolders_CFLAGS = -fobjc-arc -Wno-deprecated-declarations
QuickFloatFolders_FRAMEWORKS = UIKit Foundation MediaPlayer AVFoundation QuartzCore
QuickFloatFolders_LDFLAGS = -Wl,-segalign,4000
QuickFloatKeyboardRelay_FILES = KeyboardRelay.m
QuickFloatKeyboardRelay_CFLAGS = -fobjc-arc -Wno-deprecated-declarations
QuickFloatKeyboardRelay_FRAMEWORKS = UIKit Foundation
QuickFloatKeyboardRelay_LDFLAGS = -Wl,-segalign,4000
include $(THEOS_MAKE_PATH)/tweak.mk
SUBPROJECTS += SettingsApp Prefs
include $(THEOS_MAKE_PATH)/aggregate.mk
