// Every color comes from one accent, so a theme is a single choice.
#import "Rotor.h"

static UIColor *gColors[8];
static BOOL gClear;

NSArray<NSArray<NSString *> *> *RTThemes(void) { return @[@[@"amber", @"Amber", @"ffb02e"], @[@"sky", @"Sky", @"79c6ff"], @[@"mint", @"Mint", @"6fe3b4"], @[@"coral", @"Coral", @"ff8a70"], @[@"violet", @"Violet", @"b69cff"], @[@"lime", @"Lime", @"c8ea4a"], @[@"rose", @"Rose", @"ff8fc0"], @[@"sand", @"Sand", @"e9d3ab"], @[@"mono", @"Mono", @"f1f1f1"]]; }
UIColor *RTFromHex(NSString *hex) { unsigned v = 0xffb02e; if (hex.length == 6) [[NSScanner scannerWithString:hex] scanHexInt:&v]; return RTHex((int)v); }
NSString *RTToHex(UIColor *c) { CGFloat r = 0, g = 0, b = 0, a; [c getRed:&r green:&g blue:&b alpha:&a]; int (^n)(CGFloat) = ^(CGFloat x) { return (int)lround(MAX(0, MIN(1, x)) * 255); }; return [NSString stringWithFormat:@"%02x%02x%02x", n(r), n(g), n(b)]; }
static CGFloat RTLight(UIColor *c) { CGFloat v[3] = {0}, a; [c getRed:&v[0] green:&v[1] blue:&v[2] alpha:&a]; for (int i = 0; i < 3; i++) v[i] = v[i] <= .03928 ? v[i] / 12.92 : pow((v[i] + .055) / 1.055, 2.4); return .2126 * v[0] + .7152 * v[1] + .0722 * v[2]; }

NSString *RTLook(void) { return [NSString stringWithFormat:@"%@ %@ %@ %@", RTPref(@"theme"), RTPref(@"customColor"), RTPref(@"background"), RTPref(@"homeStyle")]; }
void RTLoadTheme(void) {
    NSString *name = RTString(RTPref(@"theme")) ?: @"amber", *hex = @"ffb02e", *ground = RTString(RTPref(@"background")) ?: @"tinted";
    for (NSArray *t in RTThemes()) if ([t[0] isEqual:name]) hex = t[2];
    if ([name isEqual:@"custom"]) hex = RTString(RTPref(@"customColor")) ?: hex;
    UIColor *accent = RTFromHex(hex); CGFloat r, g, b, a, h = 0, s = 0, v = 0;
    for (int i = 0; i < 20 && RTLight(accent) < .34; i++) { [accent getRed:&r green:&g blue:&b alpha:&a]; accent = [UIColor colorWithRed:r + (1 - r) * .1 green:g + (1 - g) * .1 blue:b + (1 - b) * .1 alpha:1]; }     // dark picks get lighter until text on the dial is readable
    [accent getHue:&h saturation:&s brightness:&v alpha:&a]; UIColor *(^shade)(CGFloat, CGFloat, CGFloat) = ^(CGFloat ss, CGFloat bb, CGFloat aa) { return [UIColor colorWithHue:h saturation:MIN(1, ss) brightness:bb alpha:aa]; };
    gClear = [ground isEqual:@"wallpaper"]; BOOL black = [ground isEqual:@"black"], red = s > .35 && (h < .055 || h > .94);
    gColors[0] = accent; gColors[1] = shade(MIN(s, .75), .09, 1); gColors[2] = gClear ? [UIColor colorWithWhite:0 alpha:.5] : black ? UIColor.blackColor : shade(MIN(s, .67), .07, 1);
    gColors[3] = shade(MIN(s * .8, .62), black ? .13 : .165, gClear ? .88 : 1); gColors[4] = shade(MIN(s * .75, .6), .30, 1); gColors[5] = shade(s * .2, .985, 1); gColors[6] = shade(s * .36, gClear ? .9 : .79, 1); gColors[7] = red ? RTHex(0xffe14d) : RTHex(0xff5c3d);
}
UIColor *RTBlend(UIColor *x, UIColor *y, CGFloat p) { CGFloat a[4] = {0}, b[4] = {0}; [x getRed:&a[0] green:&a[1] blue:&a[2] alpha:&a[3]]; [y getRed:&b[0] green:&b[1] blue:&b[2] alpha:&b[3]]; return [UIColor colorWithRed:a[0] + (b[0] - a[0]) * p green:a[1] + (b[1] - a[1]) * p blue:a[2] + (b[2] - a[2]) * p alpha:1]; }
UIColor *RTPale(CGFloat white) { return RTBlend(RTWheel, [UIColor colorWithRed:1 green:1 blue:1 alpha:1], white); }
UIColor *RTTint(NSInteger i) { if (!gColors[0]) RTLoadTheme(); return gColors[i]; }
