ARCHS = arm64
include $(THEOS)/makefiles/common.mk
TOOL_NAME = encore-rhfix
encore-rhfix_FILES = main.m Look.c
encore-rhfix_CFLAGS = -fobjc-arc -Wall
encore-rhfix_INSTALL_PATH = /usr/bin
encore-rhfix_CODESIGN_FLAGS = -Sentitlements.plist
include $(THEOS_MAKE_PATH)/tool.mk
