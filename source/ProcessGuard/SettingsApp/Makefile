include $(THEOS)/makefiles/common.mk
APPLICATION_NAME = ProcessGuardSettings
ProcessGuardSettings_FILES = main.m
ProcessGuardSettings_FRAMEWORKS = UIKit Foundation
ProcessGuardSettings_CFLAGS = -fobjc-arc -Wno-deprecated-declarations
ProcessGuardSettings_LDFLAGS = -Wl,-segalign,4000
ProcessGuardSettings_RESOURCE_DIRS = Resources
ProcessGuardSettings_INSTALL_PATH = /Applications
ProcessGuardSettings_CODESIGN_FLAGS = -Sentitlements.plist
include $(THEOS_MAKE_PATH)/application.mk
