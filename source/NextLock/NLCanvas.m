#import "NLCanvas.h"
#import "NLAssets.h"
#import "NLLookArt.h"

@implementation NLAnchors
- (id)copyWithZone:(NSZone *)zone {
    NLAnchors *a = [NLAnchors new];
    a.time = self.time; a.date = self.date; a.widgets = self.widgets; a.screen = self.screen; a.safeTop = self.safeTop;
    a.timeFont = self.timeFont; a.dateFont = self.dateFont; a.timeColor = self.timeColor; a.dateColor = self.dateColor;
    return a;
}
static BOOL NLNear(CGRect a, CGRect b) {
    if (CGRectIsNull(a) || CGRectIsNull(b)) return CGRectIsNull(a) == CGRectIsNull(b);
    return fabs(a.origin.x - b.origin.x) < 0.3 && fabs(a.origin.y - b.origin.y) < 0.3 && fabs(a.size.width - b.size.width) < 0.3 && fabs(a.size.height - b.size.height) < 0.3;
}
static BOOL NLSame(id a, id b) { return a == b || [a isEqual:b]; }
- (BOOL)isEqual:(NLAnchors *)o {
    return [o isKindOfClass:NLAnchors.class] && NLNear(self.time, o.time) && NLNear(self.date, o.date) && NLNear(self.widgets, o.widgets) && NLNear(self.screen, o.screen)
        && fabs(self.safeTop - o.safeTop) < 0.3 && NLSame(self.timeFont, o.timeFont) && NLSame(self.dateFont, o.dateFont) && NLSame(self.timeColor, o.timeColor) && NLSame(self.dateColor, o.dateColor);
}
- (NSUInteger)hash { return (NSUInteger)(self.time.origin.y * 10); }

+ (instancetype)estimateForScreen:(CGSize)s safeTop:(CGFloat)top {
    NLAnchors *a = [NLAnchors new];
    CGFloat short_ = MIN(s.width, s.height), y = MAX(top, 20) + 26;
    CGFloat size = short_ * 0.235;
    a.dateFont = [UIFont systemFontOfSize:22 weight:UIFontWeightSemibold];
    a.timeFont = [UIFont systemFontOfSize:size weight:UIFontWeightSemibold];
    a.date = CGRectMake((s.width - 240) / 2, y, 240, 27);
    a.time = CGRectMake((s.width - size * 2.35) / 2, y + 24, size * 2.35, size * 1.2);
    a.widgets = CGRectNull;
    a.screen = (CGRect){CGPointZero, s};
    a.safeTop = top;
    a.timeColor = a.dateColor = UIColor.whiteColor;
    return a;
}
- (NSDictionary *)dictionary {
    CGPoint o = self.screen.origin;
    NSString *(^r)(CGRect) = ^(CGRect rect) { return CGRectIsNull(rect) ? @"" : NSStringFromCGRect(CGRectOffset(rect, -o.x, -o.y)); };
    return @{@"time": r(self.time), @"date": r(self.date), @"widgets": r(self.widgets), @"screen": NSStringFromCGSize(self.screen.size), @"safeTop": @(self.safeTop),
             @"timeFont": self.timeFont.fontName ?: @"", @"timeSize": @(self.timeFont.pointSize), @"dateSize": @(self.dateFont.pointSize),
             @"timeColor": NLHex(self.timeColor ?: UIColor.whiteColor), @"dateColor": NLHex(self.dateColor ?: UIColor.whiteColor)};
}
+ (instancetype)fromDictionary:(NSDictionary *)d screen:(CGSize)size {
    if (![d isKindOfClass:NSDictionary.class] || !CGSizeEqualToSize(CGSizeFromString(d[@"screen"] ?: @""), size)) return nil;
    NLAnchors *a = [self estimateForScreen:size safeTop:[d[@"safeTop"] doubleValue]];
    if ([d[@"time"] length]) a.time = CGRectFromString(d[@"time"]);
    if ([d[@"date"] length]) a.date = CGRectFromString(d[@"date"]);
    if ([d[@"widgets"] length]) a.widgets = CGRectFromString(d[@"widgets"]);
    CGFloat t = [d[@"timeSize"] doubleValue], s = [d[@"dateSize"] doubleValue];
    // Private system faces (names starting with a dot) can't be made by name.
    UIFont *named = [d[@"timeFont"] length] && ![d[@"timeFont"] hasPrefix:@"."] && t > 8 ? [UIFont fontWithName:d[@"timeFont"] size:t] : nil;
    if (named) a.timeFont = named; else if (t > 8) a.timeFont = [UIFont systemFontOfSize:t weight:UIFontWeightSemibold];
    if (s > 6) a.dateFont = [UIFont systemFontOfSize:s weight:UIFontWeightSemibold];
    a.timeColor = NLColor(d[@"timeColor"]) ?: UIColor.whiteColor;
    a.dateColor = NLColor(d[@"dateColor"]) ?: UIColor.whiteColor;
    return a;
}
@end

#pragma mark - Battery

@interface NLBatteryView : UIView
@property(nonatomic) BOOL showsIcon, showsPercent, charging;
@property(nonatomic) CGFloat level, pointSize;
@property(nonatomic, strong) UIColor *color;
@end
@implementation NLBatteryView
- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) { self.opaque = NO; self.backgroundColor = UIColor.clearColor; self.contentMode = UIViewContentModeRedraw; _level = 1; _pointSize = 17; _color = UIColor.whiteColor; }
    return self;
}
- (NSAttributedString *)text {
    UIFont *font = [UIFont monospacedDigitSystemFontOfSize:self.pointSize weight:UIFontWeightSemibold];
    return [[NSAttributedString alloc] initWithString:[NSString stringWithFormat:@"%ld%%", (long)lrint(self.level * 100)] attributes:@{NSFontAttributeName: font, NSForegroundColorAttributeName: self.color}];
}
- (CGSize)iconSize { return CGSizeMake(self.pointSize * 1.9, self.pointSize * 0.92); }
- (CGSize)sizeThatFits:(__unused CGSize)size {
    CGSize text = self.showsPercent ? self.text.size : CGSizeZero, icon = self.showsIcon ? self.iconSize : CGSizeZero;
    CGFloat gap = self.showsIcon && self.showsPercent ? self.pointSize * 0.4 : 0;
    return CGSizeMake(ceil(text.width + icon.width + gap) + 2, ceil(MAX(text.height, icon.height)) + 2);
}
- (void)drawRect:(__unused CGRect)rect {
    CGFloat x = 1, middle = CGRectGetMidY(self.bounds);
    if (self.showsIcon) {
        CGSize s = self.iconSize;
        CGFloat line = MAX(1, self.pointSize * 0.075), cap = self.pointSize * 0.12;
        CGRect body = CGRectInset(CGRectMake(x, middle - s.height / 2, s.width - cap - line, s.height), line / 2, line / 2);
        UIBezierPath *outline = [UIBezierPath bezierPathWithRoundedRect:body cornerRadius:s.height * 0.3];
        outline.lineWidth = line;
        [[self.color colorWithAlphaComponent:CGColorGetAlpha(self.color.CGColor) * 0.55] setStroke];
        [outline stroke];
        [self.color setFill];
        CGRect nub = CGRectMake(CGRectGetMaxX(body) + line, middle - s.height * 0.17, cap, s.height * 0.34);
        [[UIBezierPath bezierPathWithRoundedRect:nub byRoundingCorners:UIRectCornerTopRight | UIRectCornerBottomRight cornerRadii:CGSizeMake(cap, cap)] fill];
        CGRect inside = CGRectInset(body, line * 1.6, line * 1.6);
        inside.size.width = MAX(inside.size.width * self.level, MIN(inside.size.width, s.height * 0.16));
        [[UIBezierPath bezierPathWithRoundedRect:inside cornerRadius:MIN(s.height * 0.18, inside.size.width / 2)] fill];
        if (self.charging) {
            UIImage *bolt = [[UIImage systemImageNamed:@"bolt.fill" withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:self.pointSize * 0.82 weight:UIImageSymbolWeightBold]] imageWithTintColor:self.color renderingMode:UIImageRenderingModeAlwaysOriginal];
            CGRect place = CGRectMake(CGRectGetMidX(body) - bolt.size.width / 2, middle - bolt.size.height / 2, bolt.size.width, bolt.size.height);
            // A gap around the bolt keeps it readable on a full battery.
            CGContextRef c = UIGraphicsGetCurrentContext();
            CGContextSetBlendMode(c, kCGBlendModeDestinationOut);
            for (int i = 0; i < 8; i++) [bolt drawInRect:CGRectOffset(place, cos(i * M_PI_4) * line * 1.1, sin(i * M_PI_4) * line * 1.1) blendMode:kCGBlendModeDestinationOut alpha:1];
            CGContextSetBlendMode(c, kCGBlendModeNormal);
            [bolt drawInRect:place];
        }
        x += s.width + self.pointSize * 0.4;
    }
    if (self.showsPercent) { NSAttributedString *t = self.text; [t drawAtPoint:CGPointMake(x, middle - t.size.height / 2)]; }
}
@end

#pragma mark - Photo

@interface NLPhotoView : UIView
@property(nonatomic, strong) UIImageView *picture;
@property(nonatomic, strong) UIImage *photo;
@property(nonatomic) BOOL sticker;
@end
@implementation NLPhotoView { UIView *_rim; NSString *_outlineKey; }
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    _rim = [UIView new]; _picture = [UIImageView new];
    for (UIView *v in @[_rim, _picture]) { v.layer.cornerCurve = kCACornerCurveContinuous; v.layer.allowsEdgeAntialiasing = YES; [self addSubview:v]; }   // clean edges when tilted
    return self;
}
// A sticker's border follows its own shape: its silhouette in the border color, spread in a circle behind it.
- (UIImage *)outlined:(CGSize)size width:(CGFloat)w color:(UIColor *)color {
    CGSize full = CGSizeMake(size.width + w * 2, size.height + w * 2);
    UIGraphicsImageRendererFormat *f = [UIGraphicsImageRendererFormat preferredFormat];
    f.opaque = NO; f.preferredRange = UIGraphicsImageRendererFormatRangeStandard;
    f.scale = MIN(UIScreen.mainScreen.scale, 760 / MAX(1, MAX(full.width, full.height)));
    CGRect small = {CGPointZero, size};
    UIImage *shape = [[[UIGraphicsImageRenderer alloc] initWithSize:size format:f] imageWithActions:^(UIGraphicsImageRendererContext *c) {
        [self.photo drawInRect:small];
        CGContextSetBlendMode(c.CGContext, kCGBlendModeSourceIn);
        [[color colorWithAlphaComponent:1] setFill]; CGContextFillRect(c.CGContext, small);
    }];
    UIImage *spread = [[[UIGraphicsImageRenderer alloc] initWithSize:full format:f] imageWithActions:^(__unused UIGraphicsImageRendererContext *c) {
        int steps = (int)MAX(16, MIN(48, w * f.scale * 2));
        for (int i = 0; i < steps; i++) { CGFloat t = i * 2 * M_PI / steps; [shape drawAtPoint:CGPointMake(w + cos(t) * w, w + sin(t) * w)]; }
        if (w > 6) for (int i = 0; i < 16; i++) { CGFloat t = i * M_PI / 8; [shape drawAtPoint:CGPointMake(w + cos(t) * w / 2, w + sin(t) * w / 2)]; }
    }];
    return [[[UIGraphicsImageRenderer alloc] initWithSize:full format:f] imageWithActions:^(__unused UIGraphicsImageRendererContext *c) {
        [spread drawAtPoint:CGPointZero blendMode:kCGBlendModeNormal alpha:CGColorGetAlpha(color.CGColor)];
        [self.photo drawInRect:CGRectOffset(small, w, w)];
    }];
}
- (void)arrange:(NLPhoto *)p {
    CGRect box = {CGPointZero, p.size};
    BOOL whole = p.mode == 2 || (p.mode == 0 && self.sticker);
    CGSize s = self.photo.size;
    if (whole && s.width > 0 && s.height > 0) {   // fit the frame to the photo, so corners round the photo itself
        CGFloat k = MIN(p.size.width / s.width, p.size.height / s.height);
        CGSize fit = CGSizeMake(s.width * k, s.height * k);
        box = CGRectMake((p.size.width - fit.width) / 2, (p.size.height - fit.height) / 2, fit.width, fit.height);
    }
    CGFloat radius = self.sticker ? 0 : MIN(box.size.width, box.size.height) * p.corner / 100;
    CGFloat border = MIN(p.border, MIN(box.size.width, box.size.height) / 2 - 3);
    if (border < 0.25) border = 0;
    _rim.hidden = self.sticker || border == 0;
    self.picture.clipsToBounds = !self.sticker;
    if (self.sticker) {
        NSString *key = border > 0 ? [NSString stringWithFormat:@"%p %.1f %.1f %.1f %@", self.photo, box.size.width, box.size.height, border, NLHex(p.borderColor)] : nil;
        if (!key) { self.picture.image = self.photo; _outlineKey = nil; }
        else if (![key isEqualToString:_outlineKey]) { self.picture.image = [self outlined:box.size width:border color:p.borderColor]; _outlineKey = key; }
        self.picture.layer.cornerRadius = 0;
        self.picture.frame = CGRectInset(box, -border, -border);
        self.picture.contentMode = UIViewContentModeScaleToFill;
    } else {
        if (self.picture.image != self.photo) self.picture.image = self.photo;
        _outlineKey = nil;
        _rim.frame = box; _rim.backgroundColor = p.borderColor; _rim.layer.cornerRadius = radius;
        self.picture.frame = CGRectInset(box, border, border);
        self.picture.layer.cornerRadius = MAX(0, radius - border);
        self.picture.contentMode = p.mode == 1 || (whole && border == 0) ? UIViewContentModeScaleToFill : UIViewContentModeScaleAspectFill;
    }
    CALayer *l = self.layer;
    l.shadowOpacity = p.shadow ? 0.35f : 0;
    l.shadowRadius = 9; l.shadowOffset = CGSizeMake(0, 5); l.shadowColor = UIColor.blackColor.CGColor;
    // A path keeps the shadow cheap. Stickers need their real outline, so they are flattened instead.
    l.shadowPath = p.shadow && !self.sticker ? [UIBezierPath bezierPathWithRoundedRect:box cornerRadius:radius].CGPath : NULL;
    l.shouldRasterize = p.shadow && self.sticker;
    l.rasterizationScale = UIScreen.mainScreen.scale;
}
@end

#pragma mark - Canvas

@implementation NLCanvas {
    UIView *_box[NLElementCount];
    CGPoint _base[NLElementCount];
    BOOL _shown[NLElementCount];
    CGRect _reach[NLElementCount];   // where the centre may go
    UILabel *_timeLabel, *_dateLabel;
    UIImageView *_icon;
    NLBatteryView *_battery;
    NSDate *_now;
    NSDateFormatter *_hour, *_minute, *_second, *_period, *_day;
    NSString *_separator, *_timeText, *_dateText;
    NSUInteger _photoTurn;
    UIImageView *_art[2];            // the 3D time and date
    NLLookArt *_wanted[2];
    CGFloat _artSize[2];             // the font size of the picture on show
    NSUInteger _artTurn[2];
}

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.userInteractionEnabled = NO;
    self.backgroundColor = UIColor.clearColor;
    self.accessibilityElementsHidden = YES;   // VoiceOver keeps reading Apple's clock
    _timeAlpha = _dateAlpha = 1;
    _now = NSDate.date;
    for (int i = NLElementPhoto1; i <= NLElementPhoto4; i++) _box[i] = [NLPhotoView new];
    for (int i = 0; i < NLElementPhoto1; i++) _box[i] = [UIView new];
    _timeLabel = [UILabel new]; _dateLabel = [UILabel new];
    for (UILabel *l in @[_timeLabel, _dateLabel]) { l.textAlignment = NSTextAlignmentCenter; l.numberOfLines = 0; l.backgroundColor = UIColor.clearColor; }
    [_box[NLElementTime] addSubview:_timeLabel];
    [_box[NLElementDate] addSubview:_dateLabel];
    for (int i = 0; i < 2; i++) { _art[i] = [UIImageView new]; _art[i].contentMode = UIViewContentModeCenter; _art[i].hidden = YES; [_box[i] addSubview:_art[i]]; }
    _icon = [UIImageView new]; _icon.contentMode = UIViewContentModeScaleAspectFit;
    [_box[NLElementIcon] addSubview:_icon];
    _battery = [NLBatteryView new];
    [_box[NLElementBattery] addSubview:_battery];
    // Photos at the back, then small items, date and time in front.
    for (int i = NLElementPhoto1; i <= NLElementPhoto4; i++) [self addSubview:_box[i]];
    for (int i = NLElementBattery; i >= 0; i--) [self addSubview:_box[i]];
    for (int i = 0; i < NLElementCount; i++) _box[i].hidden = YES;
    return self;
}

#pragma mark Text

- (void)prepareFormatters {
    NSLocale *locale = NSLocale.autoupdatingCurrentLocale;
    NSDateFormatter *(^make)(NSString *) = ^(NSString *format) { NSDateFormatter *f = [NSDateFormatter new]; f.locale = locale; f.dateFormat = format; return f; };
    NSString *system = [NSDateFormatter dateFormatFromTemplate:@"jmm" options:0 locale:locale] ?: @"HH:mm";
    BOOL twelve = [system containsString:@"a"] || [system containsString:@"h"] || [system containsString:@"K"];
    if ([_config.timeMode isEqualToString:@"12"]) twelve = YES;
    else if ([_config.timeMode isEqualToString:@"24"]) twelve = NO;
    BOOL two = twelve ? _config.leadingZero : (_config.leadingZero || ![system containsString:@"H"] || [system containsString:@"HH"]);
    _hour = make(twelve ? (two ? @"hh" : @"h") : (two ? @"HH" : @"H"));
    _minute = make(@"mm"); _second = make(@"ss");
    _period = twelve && _config.showAMPM ? make(@"a") : nil;
    _separator = [system containsString:@"."] && ![system containsString:@":"] ? @"." : @":";
    NSString *format = _config.dateFormat;
    if ([format isEqualToString:@"custom"]) format = _config.customDateFormat;
    else if ([format isEqualToString:@"system"]) format = [NSDateFormatter dateFormatFromTemplate:@"EEEEMMMMd" options:0 locale:locale];
    _day = make(format.length ? format : @"EEEE, MMMM d");
}

- (BOOL)needsSeconds { return _config.time.enabled && _config.showSeconds; }

- (NSDictionary *)attributes:(NLText *)t font:(UIFont *)font color:(UIColor *)color {
    NSMutableParagraphStyle *p = [NSMutableParagraphStyle new];
    p.alignment = NSTextAlignmentCenter;
    if (t.look) color = UIColor.whiteColor;   // a 3D style brings its own colors and edges
    NSMutableDictionary *a = [@{NSFontAttributeName: font, NSForegroundColorAttributeName: color, NSParagraphStyleAttributeName: p} mutableCopy];
    if (t.tracking != 0) a[NSKernAttributeName] = @(t.tracking);
    if (t.look) return a;
    if (t.outline == 1) { a[NSStrokeWidthAttributeName] = @(-t.outlineWidth); a[NSStrokeColorAttributeName] = t.outlineColor; }
    if (t.outline == 2) { a[NSStrokeWidthAttributeName] = @(t.outlineWidth); a[NSStrokeColorAttributeName] = color; }
    return a;
}
// The last letter's extra tracking would push the text off centre.
static void NLTrimTracking(NSMutableAttributedString *s, NSUInteger end) { if (end > 0) [s removeAttribute:NSKernAttributeName range:NSMakeRange(end - 1, 1)]; }

- (NSAttributedString *)timeStringAtSize:(CGFloat)size date:(NSDate *)now {
    NLText *t = _config.time;
    BOOL seconds = _config.showSeconds && !self.dimmed;
    UIFont *font = NLResolveFont(t, _anchors.timeFont, size, _config.showSeconds);
    UIColor *color = t.color ?: _anchors.timeColor ?: UIColor.whiteColor;
    NSMutableAttributedString *(^part)(NSString *, UIColor *, UIFont *) = ^(NSString *text, UIColor *c, UIFont *f) { return [[NSMutableAttributedString alloc] initWithString:text ?: @"" attributes:[self attributes:t font:f color:c]]; };
    NSString *joint = _config.stacked ? @"\n" : _separator;
    UIColor *later = _config.minuteColor ?: color;
    NSMutableAttributedString *s = part([_hour stringFromDate:now], color, font);
    if (_config.stacked) NLTrimTracking(s, s.length);
    [s appendAttributedString:part(joint, color, font)];
    [s appendAttributedString:part([_minute stringFromDate:now], later, font)];
    if (seconds) { if (_config.stacked) NLTrimTracking(s, s.length); [s appendAttributedString:part(joint, later, font)]; [s appendAttributedString:part([_second stringFromDate:now], later, font)]; }
    NLTrimTracking(s, s.length);
    if (_period) [s appendAttributedString:part([_config.stacked ? @"\n" : @" " stringByAppendingString:[_period stringFromDate:now]], later, NLResolveFont(t, _anchors.timeFont, size * 0.32, NO))];
    if (_config.stacked) {
        NSMutableParagraphStyle *p = [NSMutableParagraphStyle new];
        p.alignment = NSTextAlignmentCenter;
        p.maximumLineHeight = p.minimumLineHeight = font.lineHeight * _config.lineSpacing;
        [s addAttribute:NSParagraphStyleAttributeName value:p range:NSMakeRange(0, s.length)];
    }
    return s;
}
- (NSAttributedString *)dateStringAtSize:(CGFloat)size {
    NLText *t = _config.date;
    NSString *text = [_day stringFromDate:_now] ?: @"";
    if (_config.dateCase == 1) text = text.localizedUppercaseString;
    else if (_config.dateCase == 2) text = text.localizedLowercaseString;
    NSMutableAttributedString *s = [[NSMutableAttributedString alloc] initWithString:text attributes:[self attributes:t font:NLResolveFont(t, _anchors.dateFont, size, NO) color:t.color ?: _anchors.dateColor ?: UIColor.whiteColor]];
    NLTrimTracking(s, s.length);
    return s;
}

static CGSize NLMeasure(NSAttributedString *s) {
    CGRect r = [s boundingRectWithSize:CGSizeMake(CGFLOAT_MAX, CGFLOAT_MAX) options:NSStringDrawingUsesLineFragmentOrigin context:nil];
    // Script fonts can draw wider than they advance.
    CGRect ink = [s boundingRectWithSize:CGSizeMake(CGFLOAT_MAX, CGFLOAT_MAX) options:NSStringDrawingUsesLineFragmentOrigin | NSStringDrawingUsesDeviceMetrics context:nil];
    CGFloat w = r.size.width, reach = MAX(w / 2 - CGRectGetMinX(ink), CGRectGetMaxX(ink) - w / 2) * 2;
    return CGSizeMake(ceil(isfinite(reach) && reach > w && reach < w * 3 ? reach : w), ceil(r.size.height));
}
static CGFloat NLRadians(CGFloat degrees) { return degrees * M_PI / 180; }

// A size that fits the screen. The time is measured as 22:48, so it keeps one size all day.
- (CGFloat)fit:(NLElement)e size:(CGFloat)size {
    CGSize screen = _anchors.screen.size;
    if (!_config.keepOnScreen || screen.width < 1) return size;
    static NSDate *wide;
    if (!wide) { NSDateComponents *d = [NSDateComponents new]; d.year = 2026; d.month = 9; d.day = 23; d.hour = 22; d.minute = 48; d.second = 48; wide = [NSCalendar.currentCalendar dateFromComponents:d]; }
    CGFloat degrees = e == NLElementTime ? _config.time.rotation : _config.date.rotation;
    NLLookOptions look = NLLookOptionsFor(e == NLElementTime ? _config.time : _config.date);
    CGFloat solid = NLLookReach(&look) * 2;   // the sides of 3D letters stay on the screen too
    for (int i = 0; i < 6; i++) {   // letter spacing doesn't scale, so one step isn't exact
        CGSize box = NLMeasure(e == NLElementTime ? [self timeStringAtSize:size date:wide] : [self dateStringAtSize:size]);
        box.width += solid * size; box.height += solid * size;
        CGSize turned = CGRectApplyAffineTransform((CGRect){CGPointZero, box}, CGAffineTransformMakeRotation(NLRadians(degrees))).size;
        CGFloat k = MIN((screen.width - 16) / MAX(turned.width, 1), (screen.height - 80) / MAX(turned.height, 1));
        if (k >= 0.998 || size < 5) break;
        size *= k;
    }
    return size;
}
- (CGFloat)largestScaleOf:(NLElement)e {
    if (e > NLElementDate || !_shown[e]) return 0;
    CGFloat base = e == NLElementTime ? (_anchors.timeFont.pointSize ?: 90) : (_anchors.dateFont.pointSize ?: 22);
    return MAX(0.25, MIN(4, [self fit:e size:base * 4] / base));
}

- (CGSize)showText:(NLElement)e in:(UILabel *)label style:(NLText *)t size:(CGFloat)size {
    size = [self fit:e size:size];
    NSAttributedString *s = e == NLElementTime ? [self timeStringAtSize:size date:_now] : [self dateStringAtSize:size];
    CGSize box = NLMeasure(s);
    label.hidden = t.look != 0; _art[e].hidden = t.look == 0;
    if (t.look) { [self showArt:e string:s box:box size:size style:t]; return box; }
    _wanted[e] = nil; _art[e].image = nil; _artTurn[e]++;
    if (![label.attributedText isEqualToAttributedString:s]) label.attributedText = s;
    // Script and slanted fonts draw outside their measured box, so the label gets room around it.
    CGFloat room = ceil(size * 0.35);
    label.bounds = CGRectMake(0, 0, box.width + room * 2, box.height + room * 2);
    label.center = CGPointMake(box.width / 2, box.height / 2);
    CALayer *l = label.layer;
    l.shadowOpacity = t.shadow ? (float)t.shadowOpacity : 0;
    l.shadowRadius = t.shadowRadius; l.shadowOffset = t.shadowOffset; l.shadowColor = t.shadowColor.CGColor;
    l.shouldRasterize = t.shadow; l.rasterizationScale = UIScreen.mainScreen.scale;
    return box;
}

#pragma mark 3D styles

- (void)put:(UIImage *)image art:(NLLookArt *)art on:(NLElement)e {
    if (!image) return;
    _art[e].transform = CGAffineTransformIdentity;
    _art[e].bounds = (CGRect){CGPointZero, art.picture};
    _art[e].image = image; _artSize[e] = art.size;
}
// A picture is drawn once and then only shown. Something quick appears at once; the sharp one follows a moment later.
- (void)showArt:(NLElement)e string:(NSAttributedString *)s box:(CGSize)box size:(CGFloat)size style:(NLText *)t {
    _art[e].center = CGPointMake(box.width / 2, box.height / 2);
    BOOL seconds = e == NLElementTime && self.needsSeconds && !self.dimmed;
    CGFloat scale = UIScreen.mainScreen.scale;
    NLLookArt *art = [NLLookArt art:s box:box size:size style:t scale:seconds ? MIN(2, scale) : scale], *before = _wanted[e];
    if ([art isEqual:before]) return;
    _wanted[e] = art;
    NSUInteger turn = ++_artTurn[e];
    UIImage *ready = art.cached;
    if (ready) [self put:ready art:art on:e];
    else {
        BOOL shown = _art[e].image != nil;
        if (shown && [art isJustResized:before] && _artSize[e] > 0) {   // pinching or the size slider
            CGFloat k = size / _artSize[e]; _art[e].transform = CGAffineTransformMakeScale(k, k);
        } else if (!shown || !seconds) [self put:[art draw:0.5] art:art on:e];
        __weak NLCanvas *weakSelf = self;
        void (^sharp)(void) = ^{
            NLCanvas *me = weakSelf; if (!me || me->_artTurn[e] != turn) return;
            [art prepare:^(UIImage *image) { NLCanvas *still = weakSelf; if (still && still->_artTurn[e] == turn) [still put:image art:art on:e]; }];
        };
        if (seconds) sharp(); else dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 90 * NSEC_PER_MSEC), dispatch_get_main_queue(), sharp);
    }
    if (e == NLElementTime && !seconds) [self prepareNextMinute:turn size:size];
}
// The next minute is drawn ahead, so the change itself costs nothing.
- (void)prepareNextMinute:(NSUInteger)turn size:(CGFloat)size {
    __weak NLCanvas *weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 2 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        NLCanvas *me = weakSelf;
        if (!me || me->_artTurn[NLElementTime] != turn || !me.window || me.dimmed || !me->_config.time.look) return;
        NSAttributedString *s = [me timeStringAtSize:size date:[me->_now dateByAddingTimeInterval:60]];
        NLLookArt *next = [NLLookArt art:s box:NLMeasure(s) size:size style:me->_config.time scale:UIScreen.mainScreen.scale];
        if (!next.cached) [next prepare:nil];
    });
}

#pragma mark Placement

- (CGPoint)wanted:(NLElement)e {
    switch (e) {
        case NLElementTime: return _config.time.offset;
        case NLElementDate: return _config.date.offset;
        case NLElementIcon: return _config.iconOffset;
        case NLElementBattery: return _config.batteryOffset;
        default: return _config.photos[e - NLElementPhoto1].offset;
    }
}
- (void)place:(NLElement)e size:(CGSize)size base:(CGPoint)base rotation:(CGFloat)degrees alpha:(CGFloat)alpha {
    UIView *box = _box[e];
    _base[e] = base;
    CGPoint o = [self wanted:e], c = CGPointMake(base.x + o.x, base.y + o.y);
    CGRect s = _anchors.screen;
    _reach[e] = s;
    if (_config.keepOnScreen && s.size.width > 0) {
        CGSize turned = CGRectApplyAffineTransform((CGRect){CGPointZero, size}, CGAffineTransformMakeRotation(NLRadians(degrees))).size;
        BOOL text = e <= NLElementBattery;
        // Text stays fully visible, clear of the notch or Dynamic Island. Photos may run off an edge but never disappear.
        CGFloat mx = text ? turned.width / 2 + 4 : 44 - turned.width / 2, my = text ? turned.height / 2 + 4 : 44 - turned.height / 2;
        CGFloat top = CGRectGetMinY(s) + my + (text ? MAX(0, _anchors.safeTop - 8) : 0);
        CGFloat left = CGRectGetMinX(s) + mx, right = MAX(left, CGRectGetMaxX(s) - mx), bottom = MAX(top, CGRectGetMaxY(s) - my);
        c.x = MAX(left, MIN(right, c.x));
        c.y = MAX(top, MIN(bottom, c.y));
        _reach[e] = CGRectMake(left, top, right - left, bottom - top);
    }
    box.transform = CGAffineTransformIdentity;
    box.bounds = (CGRect){CGPointZero, size};
    box.center = c;
    box.transform = CGAffineTransformMakeRotation(NLRadians(degrees));
    box.alpha = alpha;
    box.hidden = NO;
    _shown[e] = YES;
}
- (void)hide:(NLElement)e { _box[e].hidden = YES; _shown[e] = NO; }

static CGPoint NLBeside(CGRect a, CGSize s, NSInteger place, CGFloat gap) {
    switch (place) {
        case NLPlaceLeft: return CGPointMake(CGRectGetMinX(a) - gap - s.width / 2, CGRectGetMidY(a));
        case NLPlaceRight: return CGPointMake(CGRectGetMaxX(a) + gap + s.width / 2, CGRectGetMidY(a));
        case NLPlaceAbove: return CGPointMake(CGRectGetMidX(a), CGRectGetMinY(a) - gap - s.height / 2);
        default: return CGPointMake(CGRectGetMidX(a), CGRectGetMaxY(a) + gap + s.height / 2);
    }
}

- (void)arrange {
    if (!_config || !_anchors) return;
    NLConfig *c = _config; NLAnchors *a = _anchors;
    CGRect time = a.time, date = a.date;
    if (c.time.enabled) {
        CGSize s = [self showText:NLElementTime in:_timeLabel style:c.time size:(a.timeFont.pointSize ?: 90) * c.time.scale];
        // Bigger clocks grow downwards, away from the date and the Dynamic Island.
        CGFloat y = s.height > a.time.size.height ? CGRectGetMinY(a.time) + s.height / 2 : CGRectGetMidY(a.time);
        [self place:NLElementTime size:s base:CGPointMake(CGRectGetMidX(a.time), y) rotation:c.time.rotation alpha:c.time.opacity * self.timeAlpha];
        time = _box[NLElementTime].frame;
    } else [self hide:NLElementTime];
    if (c.date.enabled) {
        CGSize s = [self showText:NLElementDate in:_dateLabel style:c.date size:(a.dateFont.pointSize ?: 22) * c.date.scale];
        [self place:NLElementDate size:s base:CGPointMake(CGRectGetMidX(a.date), CGRectGetMidY(a.date)) rotation:c.date.rotation alpha:c.date.opacity * self.dateAlpha];
        date = _box[NLElementDate].frame;
    } else [self hide:NLElementDate];

    CGRect (^target)(NSInteger) = ^(NSInteger attach) { return attach == NLAttachTime ? time : (attach == NLAttachDate ? date : a.time); };
    if (c.iconEnabled) {
        CGSize s = CGSizeMake(c.iconSize, c.iconSize);
        UIImage *symbol = [UIImage systemImageNamed:c.iconName] ?: [UIImage systemImageNamed:@"star.fill"];
        _icon.image = [symbol imageByApplyingSymbolConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:c.iconSize]];
        _icon.tintColor = c.iconColor;
        _icon.frame = (CGRect){CGPointZero, s};
        [self place:NLElementIcon size:s base:NLBeside(target(c.iconAttach), s, c.iconPlace, 8) rotation:c.iconRotation alpha:self.timeAlpha];
    } else [self hide:NLElementIcon];

    if (c.batteryIcon || c.batteryPercent) {
        _battery.showsIcon = c.batteryIcon; _battery.showsPercent = c.batteryPercent;
        _battery.pointSize = c.batterySize; _battery.color = c.batteryColor;
        CGSize s = [_battery sizeThatFits:CGSizeZero];
        _battery.frame = (CGRect){CGPointZero, s};
        [_battery setNeedsDisplay];
        // Under the clock, or under the widget row when there is one.
        CGFloat y = CGRectGetMaxY(a.time) + 6;
        if (!CGRectIsNull(a.widgets)) y = MAX(y, CGRectGetMaxY(a.widgets) + 12);
        [self place:NLElementBattery size:s base:CGPointMake(CGRectGetMidX(a.time), y + s.height / 2) rotation:c.batteryRotation alpha:self.timeAlpha];
    } else [self hide:NLElementBattery];

    for (int i = 0; i < 4; i++) {
        NLElement e = NLElementPhoto1 + i;
        NLPhoto *p = c.photos[i];
        NLPhotoView *v = (NLPhotoView *)_box[e];
        if (!p.enabled || !v.photo) { [self hide:e]; continue; }
        [v arrange:p];
        [self place:e size:p.size base:NLBeside(target(p.attach), p.size, p.place, 12) rotation:p.rotation alpha:p.opacity * self.timeAlpha];
    }
}

- (void)loadPhotos {
    NSUInteger turn = ++_photoTurn;
    __weak NLCanvas *weakSelf = self;
    for (int i = 0; i < 4; i++) {
        NLPhotoView *v = (NLPhotoView *)_box[NLElementPhoto1 + i];
        if (!_config.photos[i].enabled) { v.photo = nil; v.picture.image = nil; continue; }
        __block BOOL now = YES;
        NLLoadPhoto(i + 1, _config.photos[i].size, ^(UIImage *image, BOOL sticker) {
            NLCanvas *me = weakSelf;
            if (!me || me->_photoTurn != turn) return;
            v.photo = image; v.sticker = sticker;
            if (now) return;
            [UIView performWithoutAnimation:^{ [me arrange]; }];
            if (me.photosLoaded) me.photosLoaded();
        });
        now = NO;
    }
}

#pragma mark Input

- (void)showConfig:(NLConfig *)config anchors:(NLAnchors *)anchors {
    BOOL newConfig = config != _config;
    if (!newConfig && [anchors isEqual:_anchors]) return;
    _config = config; _anchors = [anchors copy];
    [UIView performWithoutAnimation:^{
        if (newConfig) { [self prepareFormatters]; [self loadPhotos]; }
        [self arrange];
    }];
}
- (void)showDate:(NSDate *)date {
    if (!date || !_hour) return;
    _now = date;
    if (!_config.time.enabled && !_config.date.enabled) return;
    NSString *t = [NSString stringWithFormat:@"%@%@%@", [_hour stringFromDate:date], [_minute stringFromDate:date], self.needsSeconds && !self.dimmed ? [_second stringFromDate:date] : @""];
    NSString *d = [_day stringFromDate:date];
    if ([t isEqualToString:_timeText] && [d isEqualToString:_dateText]) return;
    _timeText = t; _dateText = d;
    [UIView performWithoutAnimation:^{ [self arrange]; }];
}
- (void)showBattery:(CGFloat)level charging:(BOOL)charging {
    level = MAX(0, MIN(1, level));
    if (fabs(_battery.level - level) < 0.001 && _battery.charging == charging) return;
    _battery.level = level; _battery.charging = charging;
    if (_shown[NLElementBattery]) [UIView performWithoutAnimation:^{ [self arrange]; }];
}
- (void)setDimmed:(BOOL)dimmed { if (_dimmed == dimmed) return; _dimmed = dimmed; if (self.needsSeconds) { _timeText = nil; [self showDate:_now]; } }
- (void)setTimeAlpha:(CGFloat)alpha { if (_timeAlpha == alpha) return; _timeAlpha = alpha; [self fade]; }
- (void)setDateAlpha:(CGFloat)alpha { if (_dateAlpha == alpha) return; _dateAlpha = alpha; [self fade]; }
- (void)fade {   // runs inside Apple's own animation, so it is not wrapped
    _box[NLElementTime].alpha = _config.time.opacity * _timeAlpha;
    _box[NLElementDate].alpha = _config.date.opacity * _dateAlpha;
    _box[NLElementIcon].alpha = _box[NLElementBattery].alpha = _timeAlpha;
    for (int i = 0; i < 4 && _config; i++) _box[NLElementPhoto1 + i].alpha = _config.photos[i].opacity * _timeAlpha;
}

#pragma mark Arrange screen

- (CGRect)frameOf:(NLElement)e { return e >= 0 && e < NLElementCount && _shown[e] ? _box[e].frame : CGRectNull; }
- (CGPoint)offsetOf:(NLElement)e { return CGPointMake(_box[e].center.x - _base[e].x, _box[e].center.y - _base[e].y); }
- (CGRect)offsetRangeOf:(NLElement)e { return e < NLElementCount && _shown[e] ? CGRectOffset(_reach[e], -_base[e].x, -_base[e].y) : CGRectNull; }
- (void)rearrange { [UIView performWithoutAnimation:^{ [self arrange]; }]; }
- (void)move:(NLElement)e to:(CGPoint)o {
    switch (e) {
        case NLElementTime: _config.time.offset = o; break;
        case NLElementDate: _config.date.offset = o; break;
        case NLElementIcon: _config.iconOffset = o; break;
        case NLElementBattery: _config.batteryOffset = o; break;
        default: _config.photos[e - NLElementPhoto1].offset = o;
    }
    [self rearrange];
}
- (CGFloat)sizeOf:(NLElement)e {
    switch (e) {
        case NLElementTime: return _config.time.scale;
        case NLElementDate: return _config.date.scale;
        case NLElementIcon: return _config.iconSize;
        case NLElementBattery: return _config.batterySize;
        default: return _config.photos[e - NLElementPhoto1].size.width;
    }
}
- (void)resize:(NLElement)e to:(CGFloat)size {
    switch (e) {
        case NLElementTime: case NLElementDate: {
            NLText *t = e == NLElementTime ? _config.time : _config.date;
            t.scale = MAX(0.2, MIN([self largestScaleOf:e] ?: 4, size)); break;
        }
        case NLElementIcon: _config.iconSize = MAX(8, MIN(200, size)); break;
        case NLElementBattery: _config.batterySize = MAX(8, MIN(80, size)); break;
        default: {
            NLPhoto *p = _config.photos[e - NLElementPhoto1];
            CGFloat k = MAX(20, MIN(1000, size)) / MAX(p.size.width, 1);
            p.size = CGSizeMake(p.size.width * k, MAX(20, MIN(1000, p.size.height * k)));
        }
    }
    [self rearrange];
}
- (CGFloat)rotationOf:(NLElement)e {
    if (e == NLElementTime) return _config.time.rotation;
    if (e == NLElementDate) return _config.date.rotation;
    if (e == NLElementIcon) return _config.iconRotation;
    if (e == NLElementBattery) return _config.batteryRotation;
    return e < NLElementCount ? _config.photos[e - NLElementPhoto1].rotation : 0;
}
- (void)rotate:(NLElement)e to:(CGFloat)degrees {
    degrees = remainder(degrees, 360);
    if (e == NLElementTime) _config.time.rotation = degrees;
    else if (e == NLElementDate) _config.date.rotation = degrees;
    else if (e == NLElementIcon) _config.iconRotation = degrees;
    else if (e == NLElementBattery) _config.batteryRotation = degrees;
    else if (e < NLElementCount) _config.photos[e - NLElementPhoto1].rotation = degrees;
    [self rearrange];
}
- (NLElement)elementAt:(CGPoint)point {
    NLElement best = NLElementCount; CGFloat bestDistance = CGFLOAT_MAX;
    for (NSInteger e = 0; e < NLElementCount; e++) {
        if (!_shown[e]) continue;
        CGRect r = CGRectInset(_box[e].frame, -14, -14);
        if (!CGRectContainsPoint(r, point)) continue;
        // Small items win over a big one behind them.
        CGFloat d = r.size.width * r.size.height;
        if (d < bestDistance) { best = e; bestDistance = d; }
    }
    return best;
}
@end
