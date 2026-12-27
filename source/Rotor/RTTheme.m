// Classic themes come from one accent. The others bring their own colors for the page, each shelf or ring, the keys and the numbers.
#import "Rotor.h"

enum { tWheel, tInk, tBack, tPanel, tLine, tText, tDim, tHot, tKey, tFront, tOn, tDigit, tFade, tLabel, tSecond, tEdge, tSolid, tBase, tMini, tKeyLip, tLip, tCount };
static UIColor *gColors[tCount], *gKeyLine, *gTop, *gLow; static BOOL gClassic, gSmooth, gLight; static int gGlass; static NSArray<NSArray<UIColor *> *> *gShelves; static NSArray<UIColor *> *gLines, *gReels, *gButton, *gPage;

NSArray<NSArray<NSString *> *> *RTThemes(void) { return @[@[@"amber", @"Amber", @"ffb02e"], @[@"sky", @"Sky", @"79c6ff"], @[@"mint", @"Mint", @"6fe3b4"], @[@"coral", @"Coral", @"ff8a70"], @[@"violet", @"Violet", @"b69cff"], @[@"lime", @"Lime", @"c8ea4a"], @[@"rose", @"Rose", @"ff8fc0"], @[@"sand", @"Sand", @"e9d3ab"], @[@"mono", @"Mono", @"f1f1f1"]]; }
NSArray<NSArray<NSString *> *> *RTStyles(void) { return @[@[@"sunset", @"Sunset"], @[@"frosted", @"Frosted"], @[@"crystal", @"Crystal"], @[@"stained", @"Stained"], @[@"planks", @"Glass shelf"], @[@"neon", @"Neon"], @[@"pastel", @"Pastel"], @[@"carbon", @"Carbon"], @[@"daylight", @"Daylight"]]; }

#pragma mark - Color math

UIColor *RTFromHex(NSString *hex) {            // rrggbb, or rrggbbaa
    unsigned long long v = 0xffb02e; BOOL clear = hex.length == 8; if (clear || hex.length == 6) [[NSScanner scannerWithString:hex] scanHexLongLong:&v]; CGFloat a = clear ? (v & 255) / 255.0 : 1; if (clear) v >>= 8; return [UIColor colorWithRed:(v >> 16 & 255) / 255.0 green:(v >> 8 & 255) / 255.0 blue:(v & 255) / 255.0 alpha:a];
}
NSString *RTToHex(UIColor *c) { CGFloat r = 0, g = 0, b = 0, a; [c getRed:&r green:&g blue:&b alpha:&a]; int (^n)(CGFloat) = ^(CGFloat x) { return (int)lround(MAX(0, MIN(1, x)) * 255); }; return [NSString stringWithFormat:@"%02x%02x%02x", n(r), n(g), n(b)]; }
static CGFloat RTLight(UIColor *c) { CGFloat v[3] = {0}, a; [c getRed:&v[0] green:&v[1] blue:&v[2] alpha:&a]; for (int i = 0; i < 3; i++) v[i] = v[i] <= .03928 ? v[i] / 12.92 : pow((v[i] + .055) / 1.055, 2.4); return .2126 * v[0] + .7152 * v[1] + .0722 * v[2]; }
static CGFloat RTContrast(UIColor *x, UIColor *y) { CGFloat a = RTLight(x) + .05, b = RTLight(y) + .05; return MAX(a, b) / MIN(a, b); }
static UIColor *RTAwayFrom(UIColor *c, UIColor *ground, UIColor *toward, CGFloat want) { for (int i = 0; i < 16 && RTContrast(c, ground) < want; i++) c = RTBlend(c, toward, .1); return c; }
static BOOL RTSeeThrough(UIColor *c) { return CGColorGetAlpha(c.CGColor) < .99; }
UIColor *RTBlend(UIColor *x, UIColor *y, CGFloat p) { CGFloat a[4] = {0}, b[4] = {0}; [x getRed:&a[0] green:&a[1] blue:&a[2] alpha:&a[3]]; [y getRed:&b[0] green:&b[1] blue:&b[2] alpha:&b[3]]; return [UIColor colorWithRed:a[0] + (b[0] - a[0]) * p green:a[1] + (b[1] - a[1]) * p blue:a[2] + (b[2] - a[2]) * p alpha:1]; }
UIColor *RTPale(CGFloat white) { return RTBlend(RTWheel, [UIColor colorWithRed:1 green:1 blue:1 alpha:1], white); }
UIColor *RTReadable(UIColor *on) { return RTLight(on) > .3 ? RTHex(0x14131a) : [UIColor colorWithRed:1 green:1 blue:1 alpha:1]; }
UIColor *RTTint(NSInteger i) { if (!gColors[0]) RTLoadTheme(); return gColors[i]; }
static void RTReady(void) { if (!gColors[0]) RTLoadTheme(); }

#pragma mark - Which theme

NSDictionary *RTMyColors(void) {               // what the user mixed: hex colors and the shape
    NSMutableDictionary *all = [@{ @"top": @"00d0a6", @"low": @"6b4dff", @"back": @"0b1020", @"keys": @"ffffff", @"round": @YES } mutableCopy]; NSDictionary *own = RTPref(@"myColors"); if ([own isKindOfClass:NSDictionary.class]) [all addEntriesFromDictionary:own]; return all;
}
static NSArray<NSString *> *RTPaper(void) { NSArray *p = RTPref(@"paper"); return [p isKindOfClass:NSArray.class] && p.count == 3 ? p : nil; }      // two colors of the wallpaper and a page color, found by RTPaper.m
NSString *RTThemeNow(void) {
    NSString *mode = RTString(RTPref(@"themeAuto")); if ([mode isEqual:@"wallpaper"] && RTPaper()) return @"paper";
    if ([mode isEqual:@"time"]) { NSInteger h = [NSCalendar.currentCalendar component:NSCalendarUnitHour fromDate:NSDate.date]; return h < 5 || h >= 20 ? @"carbon" : h < 10 ? @"pastel" : h < 16 ? @"daylight" : @"sunset"; }
    NSString *t = RTString(RTPref(@"theme")) ?: @"amber"; return [t isEqual:@"glass"] ? @"crystal" : t;      // up to 1.3 there was one Glass, without real glass
}
NSString *RTLook(void) {
    NSString *now = RTThemeNow(); NSDictionary *own = [now isEqual:@"mine"] ? RTMyColors() : nil; NSString *more = own ? [NSString stringWithFormat:@"%@ %@ %@ %@ %@", own[@"top"], own[@"low"], own[@"back"], own[@"keys"], own[@"round"]] : [now isEqual:@"paper"] ? [RTPaper() componentsJoinedByString:@" "] : @"";
    return [NSString stringWithFormat:@"%@ %@ %@ %@ %@", now, RTPref(@"customColor"), RTPref(@"background"), RTPref(@"homeStyle"), more];
}

#pragma mark - The styles

static NSDictionary *RTStyle(NSString *name) {
    static NSDictionary *all; static dispatch_once_t once; dispatch_once(&once, ^{ all = @{
        @"sunset": @{ @"shelves": @[@[@"fa753f", @"f5515f"], @[@"f5515f", @"dc4399"], @[@"dc4399", @"a14ad6"], @[@"a14ad6", @"6a5cf0"], @[@"6a5cf0", @"3f86f5"], @[@"3f86f5", @"1fa6d8"]], @"wheel": @"ff8f6b", @"second": @"c78bff", @"ink": @"1b0b22", @"page": @[@"2a0f2e", @"120a1f"], @"base": @"1c0d25", @"text": @"ffffff", @"dim": @"d9b3cf", @"panel": @"3a1a3f", @"line": @"5b2f5e", @"key": @"ffffff33", @"front": @"ffffff", @"on": @"ffffff", @"digit": @"ffffff", @"fade": @"200d28", @"button": @[@"ff7a59", @"e0479e"], @"label": @"ffffff", @"reels": @[@"ff7a59", @"e0479e"] },
        @"frosted": @{ @"shelves": @[@[@"ffffffc2", @"ffffff8f"]], @"lines": @[@"ffffffe6"], @"wheel": @"b9ceff", @"second": @"ffc3e6", @"clear": @"0a10304d", @"ink": @"0c1533", @"base": @"1b2350", @"text": @"ffffff", @"dim": @"ffffffd9", @"panel": @"ffffff30", @"solid": @"2a3566", @"line": @"ffffff47", @"fade": @"0a103080", @"key": @"ffffffd0", @"front": @"101a44", @"on": @"101a44", @"digit": @"101a44", @"button": @[@"ffffffc8"], @"label": @"101a44", @"reels": @[@"ffffffb8", @"ffffffa6"] },
        @"crystal": @{ @"shelves": @[@[@"ffffff38", @"ffffff24"]], @"lines": @[@"ffffff80"], @"wheel": @"bff1ff", @"second": @"ffc3e6", @"clear": @"0a103047", @"ink": @"0c1533", @"base": @"141c44", @"text": @"ffffff", @"dim": @"ffffffd9", @"panel": @"ffffff30", @"solid": @"26346f", @"line": @"ffffff47", @"fade": @"0a103080", @"key": @"ffffff42", @"front": @"ffffff", @"on": @"ffffff", @"digit": @"ffffff", @"button": @[@"ffffff42"], @"label": @"ffffff", @"reels": @[@"ffffff4d", @"ffffff33"], @"keyLine": @"ffffff59" },
        @"stained": @{ @"shelves": @[@[@"1fa2ffbd", @"2b6bffa8"], @[@"12d6b8bd", @"0a9f9aa8"], @[@"5fc93abd", @"1f8f45a8"], @[@"ffa62ebd", @"dd6417a8"], @[@"f0518cbd", @"b52a86a8"], @[@"b06bffbd", @"6f3df0a8"]], @"wheel": @"9fdcff", @"second": @"ffb3d9", @"clear": @"0a103042", @"ink": @"0c1533", @"base": @"171c48", @"text": @"ffffff", @"dim": @"ffffffd9", @"panel": @"ffffff30", @"solid": @"2a2f6e", @"line": @"ffffff47", @"fade": @"0a103080", @"key": @"ffffff47", @"front": @"ffffff", @"on": @"ffffff", @"digit": @"ffffff", @"button": @[@"f0518cc8", @"b52a86b8"], @"label": @"ffffff", @"reels": @[@"2b8effc4", @"9058f8c4", @"10b8a6c4", @"d8458fc4"], @"keyLine": @"ffffff59" },
        @"planks": @{ @"shelves": @[@[@"dffff840", @"dffff826"]], @"lines": @[@"c9fff299"], @"wheel": @"c9fff2", @"second": @"ffd6a8", @"clear": @"0a103047", @"ink": @"0c1533", @"base": @"10183c", @"text": @"ffffff", @"dim": @"ffffffd9", @"panel": @"ffffff30", @"solid": @"1f2b5c", @"line": @"ffffff47", @"fade": @"0a103080", @"key": @"ffffff47", @"front": @"ffffff", @"on": @"ffffff", @"digit": @"ffffff", @"button": @[@"0e124666"], @"label": @"ffffff", @"reels": @[@"0e12465c"], @"keyLine": @"d6fff780" },
        @"neon": @{ @"shelves": @[@[@"0d0e17"]], @"lines": @[@"ff3d9a", @"ffd23d", @"5b8cff", @"b45cff", @"ff7a3d", @"21f0d0"], @"wheel": @"21f0d0", @"second": @"ffd23d", @"ink": @"07070d", @"page": @[@"07070d"], @"base": @"07070d", @"text": @"f4f7ff", @"dim": @"9aa3bd", @"panel": @"141522", @"line": @"2a2c40", @"key": @"11121d", @"front": @"f4f7ff", @"on": @"f4f7ff", @"digit": @"eafffb", @"fade": @"07070d", @"button": @[@"11121d"], @"label": @"21f0d0", @"reels": @[@"0fae98", @"b8246c"], @"keyLine": @"21f0d0" },
        @"pastel": @{ @"light": @YES, @"shelves": @[@[@"ffd1e3"], @[@"cfe6ff"], @[@"d6f5dd"], @[@"ffe9bf"], @[@"e3d8ff"], @[@"ffdccf"]], @"wheel": @"ee4a85", @"second": @"8a68f5", @"ink": @"23202b", @"page": @[@"fbf7f2"], @"base": @"fbf7f2", @"text": @"23202b", @"dim": @"6f6978", @"panel": @"efe8e0", @"line": @"ddd3c9", @"key": @"ffffff", @"front": @"23202b", @"on": @"23202b", @"digit": @"23202b", @"fade": @"fbf7f2", @"button": @[@"23202b"], @"label": @"ffffff", @"reels": @[@"ffd1e3", @"cfe6ff"] },
        @"carbon": @{ @"shelves": @[@[@"1b1d21"]], @"wheel": @"c8f250", @"second": @"8d95a3", @"ink": @"0c0d0f", @"page": @[@"0c0d0f"], @"base": @"0c0d0f", @"text": @"f2f4f7", @"dim": @"98a0ae", @"panel": @"1b1d21", @"line": @"30343c", @"key": @"2a2d33", @"front": @"f2f4f7", @"on": @"f2f4f7", @"digit": @"f2f4f7", @"fade": @"0c0d0f", @"button": @[@"c8f250"], @"label": @"0c0d0f", @"reels": @[@"23262b"] },
        @"daylight": @{ @"light": @YES, @"shelves": @[@[@"7fd0ff", @"8fe3f5"], @[@"8fe3ee", @"9fe8c8"], @[@"a5ebbd", @"d5ee9c"], @[@"ffe08a", @"ffcf7a"], @[@"ffc488", @"ffae95"], @[@"bcb8ff", @"a9cbff"]], @"wheel": @"0a84d6", @"second": @"e0701c", @"ink": @"0b2433", @"page": @[@"e6f4ff", @"fffaf0"], @"base": @"f1f8fd", @"text": @"12303f", @"dim": @"52697a", @"panel": @"d9ecf9", @"line": @"bcd6e8", @"key": @"ffffff", @"front": @"12303f", @"on": @"12303f", @"digit": @"12303f", @"fade": @"ebf5fc", @"button": @[@"0a84d6"], @"label": @"ffffff", @"reels": @[@"9fdcff", @"ffd98f"] } }; }); return all[name];
}
static UIColor *RTMixed(CGFloat p) { return RTBlend(gTop, gLow, MAX(0, MIN(1, p))); }
static NSArray<UIColor *> *RTList(NSArray<NSString *> *hex) { NSMutableArray *out = [NSMutableArray new]; for (NSString *h in hex) [out addObject:RTFromHex(h)]; return out.count ? out : nil; }

static void RTMix(UIColor *top, UIColor *low, UIColor *back, UIColor *keys, BOOL round) {      // a whole theme from two or four colors; keys nil: chosen here
    UIColor *white = [UIColor colorWithRed:1 green:1 blue:1 alpha:1]; gTop = top; gLow = low; gSmooth = round; gLight = RTLight(back) > .3; UIColor *text = gLight ? RTHex(0x1b1a22) : white, *middle = RTMixed(.5), *on = RTReadable(middle); BOOL pale = [on isEqual:white];
    gColors[tWheel] = RTAwayFrom(top, back, text, 3); gColors[tInk] = RTReadable(gColors[tWheel]); gColors[tBack] = gColors[tBase] = gColors[tFade] = back; gColors[tPanel] = gColors[tSolid] = RTBlend(back, text, .12); gColors[tLine] = RTBlend(back, text, .26); gColors[tText] = text; gColors[tDim] = RTBlend(back, text, .68);
    gColors[tKey] = keys ?: pale ? [white colorWithAlphaComponent:.22] : white; gColors[tFront] = keys ? RTReadable(keys) : on; gColors[tOn] = on; gColors[tDigit] = nil; gColors[tLabel] = RTReadable(RTMixed(.3)); gColors[tSecond] = RTAwayFrom(RTMixed(.8), gColors[tPanel], text, 2.4);
    gColors[tMini] = keys && RTContrast(gColors[tWheel], keys) < 2 ? gColors[tFront] : keys ? gColors[tWheel] : gColors[tFront]; gColors[tKeyLip] = RTBlend(keys ?: white, UIColor.blackColor, .3); gColors[tLip] = RTBlend(RTMixed(.3), UIColor.blackColor, .4); gButton = round ? @[RTMixed(0), RTMixed(.6)] : @[RTMixed(.3)]; gReels = @[RTMixed(0), RTMixed(.4)];
}

#pragma mark - Loading

static int RTGlassOf(NSString *name) { NSUInteger i = [@[@"", @"frosted", @"crystal", @"stained", @"planks"] indexOfObject:name]; return i == NSNotFound ? 0 : (int)i; }
static void RTClassic(NSString *name, NSString *ground) {
    NSString *hex = @"ffb02e"; for (NSArray *t in RTThemes()) if ([t[0] isEqual:name]) hex = t[2]; if ([name isEqual:@"custom"]) hex = RTString(RTPref(@"customColor")) ?: hex;
    UIColor *accent = RTFromHex(hex); CGFloat r, g, b, a, h = 0, s = 0, v = 0;
    for (int i = 0; i < 20 && RTLight(accent) < .34; i++) { [accent getRed:&r green:&g blue:&b alpha:&a]; accent = [UIColor colorWithRed:r + (1 - r) * .1 green:g + (1 - g) * .1 blue:b + (1 - b) * .1 alpha:1]; }     // dark picks get lighter until text on the dial is readable
    [accent getHue:&h saturation:&s brightness:&v alpha:&a]; UIColor *(^shade)(CGFloat, CGFloat, CGFloat) = ^(CGFloat ss, CGFloat bb, CGFloat aa) { return [UIColor colorWithHue:h saturation:MIN(1, ss) brightness:bb alpha:aa]; };
    BOOL clear = [ground isEqual:@"wallpaper"], black = [ground isEqual:@"black"], red = s > .35 && (h < .055 || h > .94);
    gColors[tWheel] = accent; gColors[tInk] = shade(MIN(s, .75), .09, 1); gColors[tBack] = clear ? [UIColor colorWithWhite:0 alpha:.5] : black ? UIColor.blackColor : shade(MIN(s, .67), .07, 1);
    gColors[tPanel] = shade(MIN(s * .8, .62), black ? .13 : .165, clear ? .88 : 1); gColors[tLine] = shade(MIN(s * .75, .6), .30, 1); gColors[tText] = shade(s * .2, .985, 1); gColors[tDim] = shade(s * .36, clear ? .9 : .79, 1); gColors[tHot] = red ? RTHex(0xffe14d) : RTHex(0xff5c3d);
    UIColor *ink = gColors[tInk]; for (int i = 0; i < 6; i++) { static const int same[6] = { tKey, tOn, tDigit, tFade, tLabel, tEdge }; gColors[same[i]] = ink; } gColors[tFront] = gColors[tText]; gColors[tSecond] = RTPale(.4); gColors[tSolid] = [gColors[tPanel] colorWithAlphaComponent:1]; gColors[tBase] = clear ? ink : gColors[tBack]; gColors[tMini] = accent; gColors[tKeyLip] = RTBlend(ink, accent, .3); gColors[tLip] = RTBlend(accent, ink, .4); gReels = @[accent, RTPale(.2)]; gButton = @[accent];
}
void RTLoadTheme(void) {
    NSString *name = RTThemeNow(), *ground = RTString(RTPref(@"background")) ?: @"tinted"; NSDictionary *s = RTStyle(name); BOOL mine = [name isEqual:@"mine"], paper = [name isEqual:@"paper"]; for (int i = 1; i < tCount; i++) gColors[i] = nil;
    gKeyLine = gTop = gLow = nil; gShelves = nil; gLines = gPage = gReels = gButton = nil; gSmooth = gLight = NO; gClassic = !s && !mine && !paper; gGlass = RTGlassOf(name); if (gClassic) { RTClassic(name, ground); return; }
    if (s) {
        gSmooth = YES; gLight = [s[@"light"] boolValue]; NSMutableArray *all = [NSMutableArray new]; for (NSArray *w in s[@"shelves"]) [all addObject:RTList(w)]; gShelves = all; gLines = RTList(s[@"lines"]); gPage = RTList(s[@"page"]); gReels = RTList(s[@"reels"]); gButton = RTList(s[@"button"]); if (s[@"keyLine"]) gKeyLine = RTFromHex(s[@"keyLine"]);
        NSArray *names = @[@"wheel", @"ink", @"", @"panel", @"line", @"text", @"dim", @"", @"key", @"front", @"on", @"digit", @"fade", @"label", @"second", @"", @"solid", @"base"]; for (NSUInteger i = 0; i < names.count; i++) if (s[names[i]]) gColors[i] = RTFromHex(s[names[i]]); gColors[tBack] = RTFromHex(s[@"clear"] ?: s[@"base"]); if (!gColors[tSolid]) gColors[tSolid] = gColors[tPanel]; gColors[tMini] = RTSeeThrough(gColors[tKey]) ? gColors[tFront] : gColors[tWheel];      // the accent can vanish on a shelf that shines through
    } else if (mine) { NSDictionary *c = RTMyColors(); RTMix(RTFromHex(c[@"top"]), RTFromHex(c[@"low"]), RTFromHex(c[@"back"]), RTFromHex(c[@"keys"]), [c[@"round"] boolValue]); }
    else { NSArray<NSString *> *c = RTPaper(); RTMix(RTFromHex(c[0]), RTFromHex(c[1]), RTFromHex(c[2]), nil, YES); }
    if (![ground isEqual:@"tinted"]) {         // black, or the wallpaper under a dark veil: a light theme gets light text here
        BOOL black = [ground isEqual:@"black"]; gPage = nil; if (gLight) { gLight = NO; gColors[tText] = RTHex(0xf4f4f6); gColors[tDim] = RTHex(0xb2b0ba); gColors[tPanel] = gColors[tSolid] = RTHex(0x1c1b20); gColors[tLine] = RTHex(0x38373f); }
        gColors[tBack] = black ? UIColor.blackColor : [UIColor colorWithWhite:0 alpha:.42]; gColors[tBase] = black ? UIColor.blackColor : RTHex(0x0e0e12); if (!RTSeeThrough(gColors[tFade])) gColors[tFade] = gColors[tBase]; if (!black && !RTSeeThrough(gColors[tPanel])) gColors[tPanel] = [gColors[tPanel] colorWithAlphaComponent:.88]; gColors[tWheel] = RTAwayFrom(gColors[tWheel], UIColor.blackColor, gColors[tText], 4);
        gColors[tSecond] = RTAwayFrom(gColors[tSecond], UIColor.blackColor, gColors[tText], 4); if (!s) gColors[tInk] = RTReadable(gColors[tWheel]);
    }
    CGFloat h = 0, sat = 0, v, a; [gColors[tWheel] getHue:&h saturation:&sat brightness:&v alpha:&a]; gColors[tHot] = gLight ? RTHex(0xd92d20) : sat > .35 && (h < .055 || h > .94) ? RTHex(0xffe14d) : RTHex(0xff5c3d); gColors[tEdge] = RTHex(0x14131a);
}

#pragma mark - Asking for colors

BOOL RTSmooth(void) { RTReady(); return gSmooth; }
BOOL RTLightPage(void) { RTReady(); return gLight; }
int RTGlass(void) { RTReady(); return gGlass; }
UIColor *RTPaneText(void) { return RTGlass() == RTGlassFrosted ? RTTint(tOn) : RTText; }
UIColor *RTPaneMark(void) { int g = RTGlass(); return g == RTGlassFrosted ? RTHex(0x1b4fd8) : g == RTGlassStained ? RTText : RTWheel; }
NSArray<UIColor *> *RTPageWash(void) { RTReady(); return gPage.count > 1 ? gPage : nil; }
NSArray<UIColor *> *RTButtonWash(void) { RTReady(); return gButton; }
UIColor *RTKeyLine(void) { RTReady(); return gKeyLine; }
UIColor *RTReelColor(NSInteger i) { RTReady(); return gReels[i % gReels.count]; }
UIColor *RTDigitOn(UIColor *c) { return c == RTHot ? (gClassic ? RTInk : RTReadable(c)) : gColors[tDigit] ?: RTReadable(c); }
UIColor *RTFadeAt(CGFloat a) { UIColor *c = RTTint(tFade); return [c colorWithAlphaComponent:CGColorGetAlpha(c.CGColor) * a]; }
UIColor *RTMarkOn(UIColor *on) { return gClassic ? RTWheel : RTReadable(on); }
NSArray<UIColor *> *RTShelfWash(NSInteger i, NSInteger count) {      // the shelf that stays at the bottom comes last
    RTReady(); if (gClassic) { static const CGFloat pale[3] = { .2, .4, 0 }; return @[RTPale(i < 0 ? .4 : count % 3 == 1 && count > 1 && i == count - 1 ? 0 : pale[i % 3])]; }      // the last and the first shelf meet, so they differ too
    if (gTop) { CGFloat n = MAX(1, count), at = i < 0 ? count : i; if (!gSmooth) return @[RTMixed(at / n)]; return i < 0 ? @[RTMixed(1), RTMixed(1)] : @[RTMixed(at / n), RTMixed((at + 1) / n)]; }
    NSInteger n = gShelves.count; if (n > 1 && i > 0 && i == count - 1 && i % n == 0) i = 2; return i < 0 ? gShelves.lastObject : gShelves[i % n];
}
UIColor *RTTrail(NSInteger i, NSInteger count) {
    RTReady(); UIColor *line = RTShelfLine(i); if (line && !RTSeeThrough(line)) return line; NSArray<UIColor *> *w = RTShelfWash(i, count); UIColor *c = w[0];
    if (!gClassic && !gTop && (gShelves.count < 2 || RTSeeThrough(c))) { NSInteger k = i < 0 ? 2 : i % 3; c = k == 0 ? RTWheel : k == 1 ? RTSecond : RTBlend(RTWheel, RTText, .6); }      // all shelves look the same there
    else if (w.count > 1) c = RTBlend(w[0], w.lastObject, .5);
    if (gLight) { CGFloat h, s, v, a; if ([c getHue:&h saturation:&s brightness:&v alpha:&a]) c = [UIColor colorWithHue:h saturation:MIN(.85, s * 2.1 + .06) brightness:v * .93 alpha:1]; }      // pale shelves are too faint for a thin line
    return RTAwayFrom(c, RTBase, RTText, gLight ? 1.7 : 2.2);
}
static UIColor *RTOnWash(NSArray<UIColor *> *w) { return gTop ? RTReadable(RTBlend(w[0], w.lastObject, .5)) : RTTint(tOn); }
UIColor *RTShelfOn(NSInteger i, NSInteger count) { return RTOnWash(RTShelfWash(i, count)); }
UIColor *RTShelfLine(NSInteger i) { RTReady(); NSInteger n = gLines.count; return !n ? nil : i < 0 || n == 1 ? gLines.lastObject : gLines[i % (n - 1)]; }
NSArray<UIColor *> *RTRingWash(NSInteger k) {  // 2 is the outer ring
    RTReady(); if (gClassic) return @[RTPale(k == 2 ? 0 : k == 1 ? .2 : .4)]; if (gTop) { CGFloat at = (2 - k) * .4; return @[RTMixed(at), RTMixed(at + .2)]; } return gShelves[(2 - k) * 2 % gShelves.count];
}
UIColor *RTRingOn(NSInteger k) { return RTOnWash(RTRingWash(k)); }
UIColor *RTRingLine(NSInteger k) { RTReady(); return gClassic ? RTInk : gLines ? RTShelfLine(2 - k) : RTBase; }
UIColor *RTRingTeeth(void) { return gClassic ? RTWheel : gLines ? RTRingLine(2) : RTRingWash(2)[0]; }
NSArray<UIColor *> *RTSwatch(NSString *key) {  // page, three shelves and the numbers, for a small picture of a style
    NSDictionary *s = RTStyle(key); if (s) { NSMutableArray *out = [@[RTFromHex(s[@"base"])] mutableCopy]; NSArray *w = s[@"shelves"], *l = s[@"lines"]; for (NSUInteger i = 0; i < 3; i++) [out addObject:RTFromHex(l.count > 1 ? l[i] : [w[i % w.count] firstObject])]; [out addObject:RTFromHex([key isEqual:@"carbon"] ? s[@"wheel"] : [s[@"reels"] firstObject])]; return out; }
    NSDictionary *c = RTMyColors(); UIColor *top = RTFromHex(c[@"top"]), *low = RTFromHex(c[@"low"]); return @[RTFromHex(c[@"back"]), top, RTBlend(top, low, .5), low, top];
}
