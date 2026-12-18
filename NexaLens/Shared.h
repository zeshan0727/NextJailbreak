#pragma once
#import <Foundation/Foundation.h>
#import <Security/Security.h>
#define NL_PREFS_DOMAIN CFSTR("com.nextsolution.nexalens")
static inline id NLGet(NSString *key,id fallback){CFPreferencesAppSynchronize(NL_PREFS_DOMAIN);return CFBridgingRelease(CFPreferencesCopyAppValue((__bridge CFStringRef)key,NL_PREFS_DOMAIN)) ?: fallback;}
static inline void NLSet(NSString *key,id v){CFPreferencesSetAppValue((__bridge CFStringRef)key,(__bridge CFPropertyListRef)v,NL_PREFS_DOMAIN);CFPreferencesAppSynchronize(NL_PREFS_DOMAIN);}
static inline NSMutableDictionary *NLQuery(NSString *account){return [@{(__bridge id)kSecClass:(__bridge id)kSecClassGenericPassword,(__bridge id)kSecAttrService:@"com.nextsolution.nexalens.api",(__bridge id)kSecAttrAccount:account,(__bridge id)kSecAttrAccessGroup:@"com.nextsolution.nexalens.shared"} mutableCopy];}
static inline NSString *NLRead(NSString *account,OSStatus *status){NSMutableDictionary*q=NLQuery(account);q[(__bridge id)kSecReturnData]=@YES;q[(__bridge id)kSecMatchLimit]=(__bridge id)kSecMatchLimitOne;CFTypeRef r=NULL;OSStatus s=SecItemCopyMatching((__bridge CFDictionaryRef)q,&r);if(status)*status=s;NSData*d=CFBridgingRelease(r);return s==errSecSuccess&&[d isKindOfClass:NSData.class]?[[NSString alloc]initWithData:d encoding:NSUTF8StringEncoding]:nil;}
static inline OSStatus NLWrite(NSString*account,NSString*value){NSMutableDictionary*q=NLQuery(account);if(!value.length){OSStatus s=SecItemDelete((__bridge CFDictionaryRef)q);return s==errSecItemNotFound?errSecSuccess:s;}NSDictionary*a=@{(__bridge id)kSecValueData:[value dataUsingEncoding:NSUTF8StringEncoding],(__bridge id)kSecAttrAccessible:(__bridge id)kSecAttrAccessibleWhenUnlockedThisDeviceOnly};OSStatus s=SecItemUpdate((__bridge CFDictionaryRef)q,(__bridge CFDictionaryRef)a);if(s==errSecItemNotFound){[q addEntriesFromDictionary:a];s=SecItemAdd((__bridge CFDictionaryRef)q,NULL);}return s;}
// Test 10 stores the Anthropic key and model under new Keychain accounts so a previously saved
// OpenAI key is never sent to the Anthropic endpoint. Legacy items are only removed on request.
#define NL_DEFAULT_MODEL @"claude-sonnet-5-5"
static inline NSString *NLKey(OSStatus *s){return NLRead(@"anthropic-key",s);}
static inline OSStatus NLSave(NSString*k){return NLWrite(@"anthropic-key",k);}
static inline NSString *NLModel(void){NSString*m=NLRead(@"anthropic-model",NULL);return m.length?m:NL_DEFAULT_MODEL;}
static inline BOOL NLModelSaved(void){return NLRead(@"anthropic-model",NULL).length>0;}
static inline OSStatus NLSaveModel(NSString*m){return NLWrite(@"anthropic-model",m);}
static inline OSStatus NLRemoveLegacyOpenAI(void){OSStatus a=NLWrite(@"api-key",@""),b=NLWrite(@"api-model",@"");return a!=errSecSuccess?a:b;}
static inline BOOL NLLegacyOpenAIPresent(void){return NLRead(@"api-key",NULL).length>0;}
