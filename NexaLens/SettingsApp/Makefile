include $(THEOS)/makefiles/common.mk
APPLICATION_NAME = NexaLensSettings
NexaLensSettings_FILES = main.m
NexaLensSettings_CFLAGS = -fobjc-arc -Wno-deprecated-declarations
NexaLensSettings_FRAMEWORKS = UIKit Foundation Security
NexaLensSettings_CODESIGN_FLAGS = -S$(CURDIR)/entitlements.plist
NexaLensSettings_INSTALL_PATH = /Applications
include $(THEOS_MAKE_PATH)/application.mk
