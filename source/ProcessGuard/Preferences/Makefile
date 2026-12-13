include $(THEOS)/makefiles/common.mk
BUNDLE_NAME = ProcessGuardPrefs
ProcessGuardPrefs_FILES = PGRootListController.m
ProcessGuardPrefs_FRAMEWORKS = UIKit Foundation
ProcessGuardPrefs_INSTALL_PATH = /Library/PreferenceBundles
ProcessGuardPrefs_RESOURCE_DIRS = Resources
ProcessGuardPrefs_CFLAGS = -fobjc-arc -Wno-deprecated-declarations
ProcessGuardPrefs_LDFLAGS = -Wl,-undefined,dynamic_lookup -Wl,-segalign,4000
include $(THEOS_MAKE_PATH)/bundle.mk
