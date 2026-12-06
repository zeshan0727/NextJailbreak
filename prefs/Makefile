include $(THEOS)/makefiles/common.mk
BUNDLE_NAME = ScreenshotFramePrefs
ScreenshotFramePrefs_FILES = SFRootController.m
ScreenshotFramePrefs_CFLAGS = -fobjc-arc -Wno-deprecated-declarations
ScreenshotFramePrefs_FRAMEWORKS = UIKit QuartzCore
ScreenshotFramePrefs_LDFLAGS = -Wl,-undefined,dynamic_lookup -Wl,-segalign,4000
ScreenshotFramePrefs_INSTALL_PATH = /Library/PreferenceBundles
ScreenshotFramePrefs_RESOURCE_DIRS = Resources
include $(THEOS_MAKE_PATH)/bundle.mk
