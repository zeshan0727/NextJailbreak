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

// Use stable, developer-defined labels; never pass user-entered text.
#define NLC_TRACE_LAYOUT(channel, eventName, x, y, w, h, alpha, hidden) os_log_with_type((channel),OS_LOG_TYPE_DEFAULT,"event=%{public}s frame=%{public}.2f,%{public}.2f,%{public}.2f,%{public}.2f alpha=%{public}.3f hidden=%{public}d",(eventName),(double)(x),(double)(y),(double)(w),(double)(h),(double)(alpha),(int)(hidden))
#define NLC_TRACE_DURATION(channel, eventName, milliseconds) os_log_with_type((channel),OS_LOG_TYPE_DEFAULT,"event=%{public}s elapsed_ms=%{public}.2f",(eventName),(double)(milliseconds))

// Opt-in UIKit helper for development builds of apps/tweaks you own.
#if defined(__OBJC__) && __has_include(<UIKit/UIKit.h>)
#import <UIKit/UIKit.h>
static inline void NLCTraceView(os_log_t channel,const char *eventName,UIView *view){
    if(!view || !NSThread.isMainThread)return;
    CGRect f=view.frame;
    NLC_TRACE_LAYOUT(channel,eventName,f.origin.x,f.origin.y,f.size.width,f.size.height,view.alpha,view.hidden);
}
#endif
