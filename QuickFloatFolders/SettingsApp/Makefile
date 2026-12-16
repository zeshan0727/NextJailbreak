include $(THEOS)/makefiles/common.mk
APPLICATION_NAME = QuickFloat
QuickFloat_FILES = main.m
QuickFloat_FRAMEWORKS = UIKit Foundation Security
QuickFloat_CFLAGS = -fobjc-arc -Wno-deprecated-declarations
QuickFloat_CODESIGN_FLAGS = -S$(CURDIR)/entitlements.plist
QuickFloat_INSTALL_PATH = /Applications
include $(THEOS_MAKE_PATH)/application.mk
