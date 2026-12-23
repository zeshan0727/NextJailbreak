// clang -DRT_HAVOC -DRT_VERSION='"0"' -DRTL_PUBLIC_KEY='"…"' : the tweak's own check on a license from the server's test
#import <Foundation/Foundation.h>
#import "../RTLicense.h"
int main(int n, char **v) { @autoreleasepool {
    NSArray<NSString *> *l = [[NSString stringWithContentsOfFile:@(v[1]) encoding:NSUTF8StringEncoding error:nil] componentsSeparatedByString:@"\n"]; NSString *key = l[0], *device = l[1], *text = l[2], *sig = l[3], *other = @"NJ-0000-0000-0000-0000-0000-0000";
    #define EXPECT(what, want) if ((what) != (want)) { printf("FAIL %s\n", #what); return 1; }
    EXPECT(key.length > 0, YES); EXPECT(RTLSigned(text, sig, device), YES);
    EXPECT(RTLSigned(text, sig, other), NO); EXPECT(RTLSigned([text stringByReplacingOccurrencesOfString:device withString:other], sig, other), NO);
    EXPECT(RTLSigned([text stringByReplacingOccurrencesOfString:@"rotor" withString:@"other"], sig, device), NO); EXPECT(RTLSigned([text stringByAppendingString:@"0"], sig, device), NO);
    EXPECT(RTLSigned(text, @"", device), NO); EXPECT(RTLSigned(text, [@"AAAA" stringByAppendingString:[sig substringFromIndex:4]], device), NO); EXPECT(RTLSigned(nil, nil, device), NO); EXPECT(RTLSigned((id)@3, (id)@{}, device), NO); EXPECT(RTLSigned(text, sig, nil), NO);
    puts("tweak ok: accepts the server's license, refuses another iPhone, another tweak, a changed text or signature"); return 0;
} }
