#pragma once
#import <os/log.h>

// For a tweak you own: use the installed dpkg package identifier as subsystem.
// Only public, non-sensitive diagnostic event names and numeric state are emitted.
// Do not include user data, notification bodies, credentials or private identifiers.
static inline os_log_t NLCTraceChannel(const char *packageID,const char *category) {
    return os_log_create(packageID,category);
}
#define NLC_TRACE(channel, eventName) os_log_with_type((channel),OS_LOG_TYPE_DEFAULT,"event=%{public}s",(eventName))
#define NLC_TRACE_STATE(channel, eventName, state) os_log_with_type((channel),OS_LOG_TYPE_DEFAULT,"event=%{public}s state=%lld",(eventName),(long long)(state))
#define NLC_TRACE_ERROR(channel, eventName, code) os_log_with_type((channel),OS_LOG_TYPE_ERROR,"event=%{public}s code=%lld",(eventName),(long long)(code))
