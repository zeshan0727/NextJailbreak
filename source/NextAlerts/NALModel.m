#import "NAL.h"

NSString *const NALDomain = @"com.nextsolution.nextalerts";
NSString *const NALReloadName = @"com.nextsolution.nextalerts/reload";

#pragma mark - Settings

@implementation NALConfig
+ (NSDictionary *)defaults {
    static NSDictionary *d;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        d = @{@"enabled": @YES, @"sample": @NO, @"codes": @YES, @"amounts": @YES, @"haptics": @YES, @"still": @YES, @"summary": @YES,
              @"style": @0, @"color": @0, @"fill": @0, @"letters": @0, @"ink": @0, @"anchor": @0, @"arrive": @1,
              @"content": @0, @"group": @0, @"order": @0, @"age": @0, @"after": @0, @"hold": @4, @"maxShown": @8, @"aod": @0, @"charge": @1,
              @"top": @0.345, @"bottom": @0.865, @"corner": @26, @"scale": @1, @"gap": @10, @"accent": @"#F0B45A"};
    });
    return d;
}
+ (id)read:(NSString *)key {
    id v = CFBridgingRelease(CFPreferencesCopyAppValue((__bridge CFStringRef)key, (__bridge CFStringRef)NALDomain));
    id standard = self.defaults[key];
    if (!v || (standard && [standard isKindOfClass:NSString.class] != [v isKindOfClass:NSString.class])) return standard;
    return v;
}
+ (void)write:(id)value key:(NSString *)key {
    CFPreferencesSetAppValue((__bridge CFStringRef)key, (__bridge CFPropertyListRef)value, (__bridge CFStringRef)NALDomain);
    CFPreferencesAppSynchronize((__bridge CFStringRef)NALDomain);
}
+ (instancetype)current {
    CFPreferencesAppSynchronize((__bridge CFStringRef)NALDomain);
    NALConfig *c = [self new];
    for (NSString *key in self.defaults) {
        id v = [self read:key];
        if ([key isEqualToString:@"accent"]) c.accent = NALHex(v) ?: NALHex(self.defaults[key]);
        else [c setValue:v forKey:key];
    }
    c.style = MAX(0, MIN(5, c.style)); c.fill = MAX(0, MIN(3, c.fill)); c.charge = MAX(0, MIN(2, c.charge));
    c.scale = MAX(0.75, MIN(1.4, c.scale));
    c.top = MAX(0.05, MIN(0.75, c.top));
    c.bottom = MAX(c.top + 0.2, MIN(1, c.bottom));
    c.maxShown = MAX(1, MIN(14, c.maxShown));
    return c;
}
- (UIColor *)paper { return self.ink == 1 ? [UIColor colorWithWhite:0.06 alpha:1] : UIColor.whiteColor; }
- (UIColor *)paperOpposite { return self.ink == 1 ? UIColor.whiteColor : [UIColor colorWithWhite:0.06 alpha:1]; }
@end

#pragma mark - Colour, type, time

UIColor *NALHex(NSString *hex) {
    if (![hex isKindOfClass:NSString.class]) return nil;
    NSString *s = [hex stringByReplacingOccurrencesOfString:@"#" withString:@""];
    unsigned int v = 0;
    if (s.length < 6 || ![[NSScanner scannerWithString:[s substringToIndex:6]] scanHexInt:&v]) return nil;
    return [UIColor colorWithRed:((v >> 16) & 255) / 255.0 green:((v >> 8) & 255) / 255.0 blue:(v & 255) / 255.0 alpha:1];
}
static void NALParts(UIColor *c, CGFloat *p) { if (![c getRed:p green:p + 1 blue:p + 2 alpha:p + 3]) { CGFloat w = 0, a = 1; [c getWhite:&w alpha:&a]; p[0] = p[1] = p[2] = w; p[3] = a; } }
UIColor *NALMix(UIColor *a, UIColor *b, CGFloat t) {
    CGFloat x[4], y[4];
    NALParts(a, x); NALParts(b, y);
    return [UIColor colorWithRed:x[0] + (y[0] - x[0]) * t green:x[1] + (y[1] - x[1]) * t blue:x[2] + (y[2] - x[2]) * t alpha:1];
}
static CGFloat NALLight(UIColor *c) {
    CGFloat p[4]; NALParts(c, p);
    CGFloat (^l)(CGFloat) = ^CGFloat(CGFloat v) { v = MAX(0, MIN(1, v)); return v <= 0.03928 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4); };
    return 0.2126 * l(p[0]) + 0.7152 * l(p[1]) + 0.0722 * l(p[2]);
}
UIColor *NALInkOn(UIColor *tone) { return NALLight(tone) > 0.2 ? NALMix(tone, UIColor.blackColor, 0.86) : UIColor.whiteColor; }

UIColor *NALColorOfIcon(UIImage *icon) {
    UIColor *plain = [UIColor colorWithRed:0.80 green:0.84 blue:0.89 alpha:1];
    if (!icon.CGImage) return plain;
    enum { N = 14 };
    uint8_t px[N * N * 4] = {0};
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx = CGBitmapContextCreate(px, N, N, 8, N * 4, space, (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(space);
    if (!ctx) return plain;
    CGContextDrawImage(ctx, CGRectMake(0, 0, N, N), icon.CGImage);
    CGContextRelease(ctx);
    double sum[3] = {0}, weight = 0;
    for (int i = 0; i < N * N; i++) {
        double r = px[i * 4] / 255.0, g = px[i * 4 + 1] / 255.0, b = px[i * 4 + 2] / 255.0, a = px[i * 4 + 3] / 255.0;
        double hi = MAX(r, MAX(g, b)), lo = MIN(r, MIN(g, b)), w = a * (hi - lo) * (hi - lo);
        sum[0] += r * w; sum[1] += g * w; sum[2] += b * w; weight += w;
    }
    if (weight < 1.2) return plain;                      // a grey, black or white icon
    CGFloat h, s, v, a;
    [[UIColor colorWithRed:sum[0] / weight green:sum[1] / weight blue:sum[2] / weight alpha:1] getHue:&h saturation:&s brightness:&v alpha:&a];
    return [UIColor colorWithHue:h saturation:MIN(0.56, s * 0.72) brightness:MAX(0.88, MIN(0.96, v)) alpha:1];
}

UIFont *NALFont(CGFloat size, UIFontWeight weight, NALConfig *c, BOOL big) {
    size = round(size * (c ? c.scale : 1) * 2) / 2;
    if (big && c.letters != 1) {
        if (@available(iOS 16.0, *)) return [UIFont systemFontOfSize:size weight:weight width:c.letters == 0 ? UIFontWidthCondensed : UIFontWidthExpanded];
    }
    return [UIFont systemFontOfSize:size weight:weight];
}
NSString *NALClock(NSDate *date) {
    static NSDateFormatter *time, *day;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        time = [NSDateFormatter new]; time.dateStyle = NSDateFormatterNoStyle; time.timeStyle = NSDateFormatterShortStyle; time.locale = NSLocale.autoupdatingCurrentLocale;
        day = [NSDateFormatter new]; day.locale = NSLocale.autoupdatingCurrentLocale; [day setLocalizedDateFormatFromTemplate:@"d MMM"];
    });
    if (!date) return @"";
    return [NSCalendar.currentCalendar isDateInToday:date] ? [time stringFromDate:date] : [day stringFromDate:date];
}
NSString *NALAgo(NSDate *date) {
    NSInteger m = MAX(0, -date.timeIntervalSinceNow / 60);
    if (m < 1) return @"now";
    if (m < 60) return [NSString stringWithFormat:@"%ld min ago", (long)m];
    if (m < 60 * 24) return [NSString stringWithFormat:@"%ld h ago", (long)(m / 60)];
    return NALClock(date);
}

#pragma mark - Items

@implementation NALAct
+ (instancetype)title:(NSString *)title does:(NALDo)what { NALAct *a = [self new]; a.title = title; a.what = what; return a; }
- (BOOL)has:(NSString *)words { return [[NSString stringWithFormat:@"%@ %@", self.name ?: @"", self.title ?: @""] rangeOfString:words options:NSRegularExpressionSearch | NSCaseInsensitiveSearch].location != NSNotFound; }
- (BOOL)snoozes { return [self has:@"snooz"]; }
- (BOOL)stops { return !self.snoozes && [self has:@"dismiss|stop"]; }
@end

static NSString *NALClean(NSString *s, NSUInteger max) {
    if (![s isKindOfClass:NSString.class]) return @"";
    s = [[s componentsSeparatedByCharactersInSet:NSCharacterSet.newlineCharacterSet] componentsJoinedByString:@" "];
    s = [s stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
    if (s.length <= max) return s;
    NSRange r = [s rangeOfComposedCharacterSequencesForRange:NSMakeRange(0, max)];
    return [[s substringWithRange:r] stringByAppendingString:@"…"];
}
static NSRegularExpression *NALPattern(NSString *p) { return [NSRegularExpression regularExpressionWithPattern:p options:NSRegularExpressionCaseInsensitive error:nil]; }

@implementation NALItem
- (void)readText {
    static NSRegularExpression *word, *digits, *money;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        word = NALPattern(@"\\b(code|otp|passcode|pin|verification|verify|one[- ]time)\\b|رمز|كود");
        digits = NALPattern(@"(?<![0-9.,*xX/])([0-9]{3}[- ][0-9]{3}|[0-9]{4,8})(?![0-9]|[.,/][0-9])");
        NSString *unit = @"QAR|QR|USD|AED|SAR|KWD|BHD|OMR|GBP|EUR|PKR|INR", *number = @"[0-9][0-9,]*(?:\\.[0-9]{1,3})?";
        money = NALPattern([NSString stringWithFormat:@"\\b(%@|Rs\\.?)\\s?(%@)|([$£€₹])\\s?(%@)|(%@)\\s?(%@)\\b", unit, number, number, number, unit]);
    });
    self.title = NALClean(self.title, 80); self.body = NALClean(self.body, 320);
    self.code = self.amount = nil;
    NSString *text = self.body.length ? self.body : self.title;
    NSRange all = NSMakeRange(0, text.length);
    NSTextCheckingResult *near = [word firstMatchInString:text options:0 range:all];
    if (near) {
        NSTextCheckingResult *best = nil; NSUInteger far = NSUIntegerMax;
        for (NSTextCheckingResult *m in [digits matchesInString:text options:0 range:all]) {
            NSUInteger d = m.range.location > near.range.location ? m.range.location - near.range.location : (near.range.location - m.range.location) + 8;
            if (d < far) { far = d; best = m; }
        }
        if (best) {
            NSString *raw = [text substringWithRange:best.range];
            self.code = [[raw componentsSeparatedByCharactersInSet:NSCharacterSet.decimalDigitCharacterSet.invertedSet] componentsJoinedByString:@""];
        }
    }
    NSTextCheckingResult *m = self.code ? nil : [money firstMatchInString:text options:0 range:all];
    if (m) {
        NSString *(^at)(NSUInteger) = ^NSString *(NSUInteger i) { NSRange r = [m rangeAtIndex:i]; return r.location == NSNotFound ? nil : [text substringWithRange:r]; };
        if (at(3)) self.amount = [at(3) stringByAppendingString:at(4)];
        else self.amount = [NSString stringWithFormat:@"%@ %@", at(2) ?: at(5), (at(1) ?: at(6)).uppercaseString];
    }
}
+ (NSArray<NALItem *> *)samples {
    static NSArray *rows;
    if (!rows) rows = @[
        @[@"MobileSMS", @"Messages", @"Sara", @"Are we still on for dinner tonight?", @9, @"message.fill", @"#34C759", @1],
        @[@"MobileSMS", @"Messages", @"Sara", @"I can book a table for eight", @11, @"message.fill", @"#34C759", @1],
        @[@"Signin", @"Sign-in", @"Sign-in", @"481920 is your verification code", @3, @"lock.fill", @"#FFB800", @0],
        @[@"Bank", @"Bank", @"Card purchase", @"QAR 184.00 paid at Corner Market", @26, @"creditcard.fill", @"#5E7CFF", @0],
        @[@"Parcel", @"Parcel", @"6 stops away", @"Your parcel arrives around 10:20", @17, @"shippingbox.fill", @"#C98B4E", @0],
        @[@"Calendar", @"Calendar", @"Budget review", @"Starts in 19 minutes, Room 4", @1, @"calendar", @"#FF5B45", @0],
        @[@"MobileSMS", @"Messages", @"Omar", @"Can you check page two first?", @46, @"message.fill", @"#34C759", @1],
        @[@"Mail", @"Mail", @"Four newsletters", @"Arrived overnight", @193, @"envelope.fill", @"#2F9BFF", @0],
        @[@"Store", @"Store", @"6 apps updated", @"Everything is up to date", @89, @"bag.fill", @"#9A6BFF", @0]];
    NSMutableArray *out = [NSMutableArray array];
    [rows enumerateObjectsUsingBlock:^(NSArray *r, NSUInteger i, __unused BOOL *stop) {
        NALItem *n = [NALItem new];
        n.key = [NSString stringWithFormat:@"sample.%lu", (unsigned long)i]; n.section = r[0]; n.app = r[1]; n.title = r[2]; n.body = r[3];
        n.date = [NSDate dateWithTimeIntervalSinceNow:-60 * [r[4] doubleValue]]; n.messaging = [r[7] boolValue]; n.level = 1;
        UIColor *base = NALHex(r[6]);
        n.icon = [[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(60, 60)] imageWithActions:^(UIGraphicsImageRendererContext *c) {
            [base setFill]; UIRectFill(CGRectMake(0, 0, 60, 60));
            UIImage *glyph = [[UIImage systemImageNamed:r[5] withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:28 weight:UIImageSymbolWeightSemibold]] imageWithTintColor:UIColor.whiteColor renderingMode:UIImageRenderingModeAlwaysOriginal];
            [glyph drawAtPoint:CGPointMake(30 - glyph.size.width / 2, 30 - glyph.size.height / 2)];
        }];
        n.color = NALColorOfIcon(n.icon);
        if (i == 7) n.summary = @"Four newsletters came in overnight, nothing urgent";
        if (n.messaging) { NALAct *reply = [NALAct title:@"Reply" does:NALDoRun]; reply.typed = YES; n.acts = @[reply, [NALAct title:@"Mark as Read" does:NALDoRun]]; }
        [n readText];
        [out addObject:n];
    }];
    return out;
}
@end

@implementation NALGroup
- (NALItem *)lead { return self.items.firstObject; }
+ (NSArray<NALGroup *> *)groupsFrom:(NSArray<NALItem *> *)items config:(NALConfig *)c shown:(BOOL)shown {
    items = [items sortedArrayUsingComparator:^NSComparisonResult(NALItem *a, NALItem *b) { return [b.date compare:a.date]; }];
    NSMutableDictionary<NSString *, NSMutableArray *> *sorted = [NSMutableDictionary dictionary];
    NSMutableArray<NSString *> *order = [NSMutableArray array];
    for (NALItem *n in items) {
        // While the text is hidden, senders are not split up: that would give away who wrote.
        NSString *key = n.clock || n.keep ? n.key : !shown || c.group == 1 ? n.section : c.group == 2 || n.code ? n.key : [NSString stringWithFormat:@"%@|%@", n.section, n.messaging || n.title.length ? n.title : @""];
        if (!sorted[key]) { sorted[key] = [NSMutableArray array]; [order addObject:key]; }
        [sorted[key] addObject:n];
    }
    NSMutableArray<NALGroup *> *out = [NSMutableArray array];
    for (NSString *key in order) { NALGroup *g = [NALGroup new]; g.key = key; g.items = sorted[key]; [out addObject:g]; }
    if (c.order == 1) {
        double (^score)(NALGroup *) = ^double(NALGroup *g) {
            NALItem *n = g.lead; double age = -n.date.timeIntervalSinceNow / 3600;
            return n.level * 2 + (n.messaging ? 1.5 : 0) + (n.code && age < 0.2 ? 4 : 0) + (n.amount ? 0.6 : 0) - MIN(age, 24) * 0.15;
        };
        [out sortUsingComparator:^NSComparisonResult(NALGroup *a, NALGroup *b) { double x = score(a), y = score(b); return x > y ? NSOrderedAscending : x < y ? NSOrderedDescending : NSOrderedSame; }];
    } else if (c.order == 2) {
        [out sortUsingComparator:^NSComparisonResult(NALGroup *a, NALGroup *b) { NSComparisonResult r = [a.lead.app localizedCaseInsensitiveCompare:b.lead.app]; return r != NSOrderedSame ? r : [b.lead.date compare:a.lead.date]; }];
    }
    // Alarms and timers always come first.
    NSPredicate *clock = [NSPredicate predicateWithBlock:^BOOL(NALGroup *g, __unused id b) { return g.lead.clock; }];
    return [[out filteredArrayUsingPredicate:clock] arrayByAddingObjectsFromArray:[out filteredArrayUsingPredicate:[NSCompoundPredicate notPredicateWithSubpredicate:clock]]];
}
- (NSArray<NALAct *> *)buttons:(NALConfig *)c shown:(BOOL)shown copied:(BOOL)copied {
    NALItem *n = self.lead; NSMutableArray<NALAct *> *out = [NSMutableArray array];
    if (n.clock) {   // never "Clear": that leaves a snoozed alarm running
        [out addObject:[NALAct title:@"Stop" does:NALDoStop]];
        for (NALAct *a in n.acts) if (a.snoozes) { [out addObject:a]; break; }
        for (NALAct *a in n.acts) if (!a.snoozes && !a.stops && out.count < 3) [out addObject:a];   // a timer's Repeat
        return out;
    }
    NALAct *clear = n.keep ? nil : [NALAct title:self.items.count > 1 ? [NSString stringWithFormat:@"Clear %lu", (unsigned long)self.items.count] : @"Clear" does:NALDoClear];
    NALAct *view = [NALAct title:@"View" does:NALDoView], *typed = nil;
    for (NALAct *a in n.acts) if (a.typed && !typed) typed = a;
    if (!shown) [out addObject:view];
    else if ([self code:c shown:YES]) [out addObject:[NALAct title:copied ? @"Copied" : @"Copy code" does:NALDoCopy]];
    else if (typed) [out addObject:[NALAct title:typed.title.length < 12 ? typed.title : @"Reply" does:NALDoView]];   // its full view holds the other buttons too
    else if (n.acts.count == 1 || (n.acts.count == 2 && n.acts[0].title.length + n.acts[1].title.length < 15)) [out addObjectsFromArray:n.acts];
    else if (n.acts.count) { [out addObject:n.acts[0]]; view.title = @"More"; [out addObject:view]; }
    else if (n.messaging || self.items.count > 1 || n.body.length > 90) [out addObject:view];
    [out addObject:[NALAct title:@"Open" does:NALDoOpen]];
    if (clear) [out addObject:clear];
    return out;
}
- (UIColor *)tone:(NALConfig *)c {
    if (c.color == 1) return c.accent;
    if (c.color == 2) return c.paper;
    return self.lead.color ?: c.accent;
}
- (NSString *)countLine { return self.items.count == 1 ? @"1 new" : [NSString stringWithFormat:@"%lu new", (unsigned long)self.items.count]; }
- (NSString *)code:(NALConfig *)c shown:(BOOL)shown { return shown && c.codes ? self.lead.code : nil; }
static NSString *NALSpaced(NSString *code) {
    if (code.length != 6 && code.length != 8) return code;
    NSUInteger half = code.length / 2;
    return [NSString stringWithFormat:@"%@ %@", [code substringToIndex:half], [code substringFromIndex:half]];
}
- (NSString *)who:(BOOL)shown { return shown && self.lead.title.length ? self.lead.title : self.lead.app; }
- (NSString *)hiddenText { return self.items.count > 1 ? [NSString stringWithFormat:@"%lu notifications", (unsigned long)self.items.count] : self.lead.hiddenLine.length ? self.lead.hiddenLine : @"Notification"; }
- (NSString *)body:(NALConfig *)c { return c.summary && self.lead.summary.length ? [@"AI · " stringByAppendingString:self.lead.summary] : self.lead.body; }
- (NSString *)big:(NALConfig *)c shown:(BOOL)shown {
    if (!shown) return self.lead.app;
    NSString *code = [self code:c shown:YES];
    if (code) return NALSpaced(code);
    if (c.amounts && self.lead.amount) return self.lead.amount;
    return self.lead.title.length ? self.lead.title : self.lead.app;
}
- (NSString *)sub:(NALConfig *)c shown:(BOOL)shown {
    if (!shown) return [self hiddenText];
    return self.lead.body.length ? [self body:c] : self.lead.app;
}
- (NSString *)message:(NALConfig *)c shown:(BOOL)shown {
    if (!shown) return [self hiddenText];
    NSString *code = [self code:c shown:YES];
    if (code) return NALSpaced(code);
    return self.lead.body.length ? [self body:c] : self.lead.title;
}
@end
