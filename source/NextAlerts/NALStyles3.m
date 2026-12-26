// Bullet: one line each, straight from the left edge. Touch one and it opens into a card.
#import "NAL.h"

static NSString *const kMoreKey = @"\1more";
static NALGroup *NALFind(NSArray<NALGroup *> *groups, NSString *key) { for (NALGroup *g in groups) if ([g.key isEqualToString:key]) return g; return nil; }
typedef NS_ENUM(NSInteger, NALBeadMode) { NALBeadLine, NALBeadShort, NALBeadOpen, NALBeadDrop };

@interface NALBead : NALPlate
@property(nonatomic) NALBeadMode mode;
@property(nonatomic, strong) UIButton *go, *away, *shut;
@end
@implementation NALBead {
    UIImageView *_icon; UILabel *_title, *_sub, *_app, *_time, *_big, *_body; NSString *_line, *_short; CGFloat _corner; UIColor *_tone; NALConfig *_config;
}
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    _icon = [UIImageView new]; _icon.clipsToBounds = YES; _icon.layer.cornerRadius = 16; _icon.contentMode = UIViewContentModeScaleAspectFill;
    _title = [UILabel new]; _sub = [UILabel new]; _app = [UILabel new]; _time = [UILabel new]; _big = [UILabel new]; _body = [UILabel new];
    _big.adjustsFontSizeToFitWidth = YES; _big.minimumScaleFactor = 0.6; _body.numberOfLines = 3;
    _go = NALButton(); _away = NALButton(); _shut = NALButton(); _shut.accessibilityLabel = @"Close";
    [_shut setImage:[UIImage systemImageNamed:@"chevron.left" withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:16 weight:UIImageSymbolWeightBold]] forState:UIControlStateNormal];
    for (UIView *v in @[_icon, _title, _sub, _app, _time, _big, _body, _go, _away, _shut]) [self addSubview:v];
    return self;
}
- (void)fill:(NALGroup *)g stage:(NALStage *)stage {
    NALConfig *c = stage.config; BOOL shown = stage.shown; _config = c; _corner = c.corner; _tone = [g tone:c];
    [self dress];
    UIColor *ink = self.ink, *ground = c.fill == 0 ? _tone : NALInkOn(ink);
    _icon.image = g.lead.icon; _icon.tintColor = nil;
    _title.font = NALFont(20, UIFontWeightBold, c, YES); _sub.font = NALFont(16, UIFontWeightMedium, c, NO);
    _app.font = _time.font = NALFont(16, UIFontWeightSemibold, c, NO); _big.font = NALFont(32, UIFontWeightBold, c, YES); _body.font = NALFont(17, UIFontWeightMedium, c, NO);
    for (UILabel *l in @[_title, _sub, _app, _time, _big, _body]) l.textColor = ink;
    _line = [g big:c shown:shown]; _short = shown && g.lead.messaging ? [g who:YES] : g.lead.app;
    _sub.text = shown ? [g sub:c shown:YES] : g.countLine;
    _app.text = g.items.count > 1 ? [NSString stringWithFormat:@"%@  %lu", g.lead.app, (unsigned long)g.items.count] : g.lead.app; _time.text = NALClock(g.lead.date);
    _big.text = _line; _body.text = [g sub:c shown:shown];
    BOOL code = [g code:c shown:shown] != nil;
    NALDress(_go, code ? ([stage.copied isEqualToString:g.key] ? @"Copied" : @"Copy code") : @"Open", ink, ground, c);
    NALDress(_away, g.items.count > 1 ? [NSString stringWithFormat:@"Clear %lu", (unsigned long)g.items.count] : @"Clear", nil, ink, c);
    NALDress(_shut, nil, nil, ink, c); _shut.tintColor = ink;
    self.isAccessibilityElement = self.mode != NALBeadOpen; self.accessibilityLabel = [NSString stringWithFormat:@"%@, %@", _line, _sub.text]; self.accessibilityTraits = UIAccessibilityTraitButton;
    [self setNeedsLayout];
}
- (void)fillMore:(NSUInteger)count stage:(NALStage *)stage {
    NALConfig *c = stage.config; _config = c; _corner = c.corner; _tone = c.color == 0 ? [UIColor colorWithWhite:0.93 alpha:1] : [stage.groups.firstObject tone:c];
    [self dress];
    _icon.image = [UIImage systemImageNamed:@"ellipsis.circle.fill"]; _icon.tintColor = self.ink;
    _title.font = NALFont(20, UIFontWeightBold, c, YES); _title.textColor = self.ink; _sub.text = nil;
    _line = _short = [NSString stringWithFormat:@"%lu more", (unsigned long)count]; self.isAccessibilityElement = YES; self.accessibilityLabel = _line;
    [self setNeedsLayout];
}
// Flat on the left while it sits at the edge, round all over once it is a card or a drop.
- (void)dress {
    BOOL free = self.mode == NALBeadOpen || self.mode == NALBeadDrop;
    [self paint:_tone config:_config corner:self.mode == NALBeadOpen ? _corner : self.bounds.size.height / 2];
    self.layer.maskedCorners = free ? (kCALayerMinXMinYCorner | kCALayerMinXMaxYCorner | kCALayerMaxXMinYCorner | kCALayerMaxXMaxYCorner) : (kCALayerMaxXMinYCorner | kCALayerMaxXMaxYCorner);
}
static CGFloat NALWide(NSString *s, UIFont *f) { return s.length && f ? ceil([s sizeWithAttributes:@{NSFontAttributeName: f}].width) + 1 : 0; }
- (CGFloat)widthFor:(NALBeadMode)mode max:(CGFloat)max {
    CGFloat w = 54 + NALWide(mode == NALBeadShort ? _short : _line, _title.font) + 18;
    if (mode == NALBeadLine && _sub.text.length) w += 9 + NALWide(_sub.text, _sub.font);
    return MIN(max, w);
}
- (CGFloat)openHeight:(CGFloat)w {
    return 14 + 32 + 10 + ceil(_big.font.lineHeight) + 2 + MIN(ceil([_body sizeThatFits:CGSizeMake(w - 36, CGFLOAT_MAX)].height), ceil(_body.font.lineHeight * 3)) + 16 + 44 + 16;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = self.bounds.size.width, h = self.bounds.size.height; BOOL open = self.mode == NALBeadOpen, drop = self.mode == NALBeadDrop;
    _title.text = self.mode == NALBeadShort ? _short : _line;
    _icon.frame = open ? CGRectMake(16, 14, 32, 32) : drop ? CGRectMake((w - 32) / 2, (h - 32) / 2, 32, 32) : CGRectMake(12, (h - 32) / 2, 32, 32);
    if (!open) {
        CGFloat tw = MIN(NALWide(_title.text, _title.font), MAX(0, w - 54 - 16));
        _title.frame = CGRectMake(54, 0, tw, h); _sub.frame = CGRectMake(54 + tw + 9, 0, MAX(0, w - 54 - tw - 9 - 16), h);
    } else {
        CGFloat time = NALWide(_time.text, _time.font), big = ceil(_big.font.lineHeight), y = 56;
        _time.frame = CGRectMake(w - 18 - time, 14, time, 32); _app.frame = CGRectMake(58, 14, MAX(0, w - 58 - 18 - time - 8), 32);
        _big.frame = CGRectMake(18, y, w - 36, big); _body.frame = CGRectMake(18, y + big + 2, w - 36, MAX(0, h - y - big - 2 - 16 - 44 - 16));
        CGFloat by = h - 16 - 44, away = MIN(110, w * 0.26);
        _shut.frame = CGRectMake(w - 16 - 44, by, 44, 44); _away.frame = CGRectMake(w - 16 - 44 - 8 - away, by, away, 44); _go.frame = CGRectMake(16, by, w - 32 - 44 - 16 - away, 44);
        _go.layer.cornerRadius = _away.layer.cornerRadius = _shut.layer.cornerRadius = 22;
    }
    _title.alpha = open || drop ? 0 : 1; _sub.alpha = self.mode == NALBeadLine ? 1 : 0;
    for (UIView *v in @[_app, _time, _big, _body, _go, _away, _shut]) v.alpha = open ? 1 : 0;
}
@end

@interface NALBullet : NALStage
- (void)expand:(NSString *)key;
@end
@implementation NALBullet { NSMutableDictionary<NSString *, NALBead *> *_beads; NSString *_open; NSUInteger _skip, _step; }
- (NALBead *)beadFor:(NSString *)key {
    if (!_beads) _beads = [NSMutableDictionary dictionary];
    NALBead *b = _beads[key];
    if (b) return b;
    b = [NALBead new]; _beads[key] = b; [self addSubview:b];
    if ([key isEqualToString:kMoreKey]) NALSetKey(b, key); else [self holdOn:b key:key];
    [self tapOn:b target:self action:@selector(tapped:)];
    [b.go addTarget:self action:@selector(goTap:) forControlEvents:UIControlEventTouchUpInside];
    [b.away addTarget:self action:@selector(awayTap:) forControlEvents:UIControlEventTouchUpInside];
    [b.shut addTarget:self action:@selector(shutTap) forControlEvents:UIControlEventTouchUpInside];
    return b;
}
- (void)expand:(NSString *)key { _open = key; [self tick]; [self update:YES]; }
- (void)shutTap { [self expand:nil]; }
- (void)goTap:(UIButton *)b { NALGroup *g = NALFind(self.groups, NALKeyOf(b.superview)); [self does:[g code:self.config shown:self.shown] ? NALDoCopy : NALDoOpen group:g]; }
- (void)awayTap:(UIButton *)b { [self does:NALDoClear group:NALFind(self.groups, NALKeyOf(b.superview))]; }
- (void)tapped:(UITapGestureRecognizer *)r {
    NSString *key = NALKeyOf(r.view);
    if ([key isEqualToString:kMoreKey]) { _skip += MAX((NSUInteger)1, _step); [self tick]; [self update:YES]; return; }
    if ([key isEqualToString:_open]) { [self does:NALDoOpen group:NALFind(self.groups, key)]; return; }
    [self expand:key];
}
// A cleared bullet turns into a drop and falls away.
- (void)drop:(NALBead *)b animated:(BOOL)animated {
    if (!animated || [self quietMotion] || !self.window) { [b removeFromSuperview]; return; }
    b.userInteractionEnabled = NO; [self sendSubviewToBack:b];
    CGFloat y = CGRectGetMidY(b.frame), far = MAX(60, self.bounds.size.height - y);
    [UIView animateWithDuration:0.24 delay:0 options:UIViewAnimationOptionCurveEaseOut animations:^{ b.mode = NALBeadDrop; b.frame = CGRectMake(24, y - 23, 46, 46); [b dress]; [b layoutIfNeeded]; } completion:^(__unused BOOL a) {
        [UIView animateWithDuration:0.42 delay:0 options:UIViewAnimationOptionCurveEaseIn animations:^{ b.transform = CGAffineTransformMakeTranslation(0, far); b.alpha = 0; } completion:^(__unused BOOL z) { [b removeFromSuperview]; }];
    }];
}
- (void)update:(BOOL)animated {
    NALConfig *c = self.config;
    CGFloat W = self.bounds.size.width, H = self.bounds.size.height, G = MAX(4, c.gap), h = MAX(44, round(46 * c.scale)), cardW = W - 28, openH = 0;
    if (W < 100) return;
    NALGroup *open = NALFind(self.groups, _open);
    if (!open) _open = nil;
    if (open) { NALBead *b = [self beadFor:open.key]; [b fill:open stage:self]; openH = MIN(H, [b openHeight:cardW]); }
    NSMutableArray<NALGroup *> *others = [self.groups mutableCopy]; if (open) [others removeObject:open];
    NSUInteger cap = (NSUInteger)MAX(0, floor((H - (open ? openH + G : 0) + G) / (h + G))), show = others.count, more = 0;
    if (show > cap) { show = cap > 0 ? cap - 1 : 0; more = others.count - show; }
    _step = show;
    if (more && others.count) { NSUInteger s = _skip % others.count; if (s) others = [[[others subarrayWithRange:NSMakeRange(s, others.count - s)] arrayByAddingObjectsFromArray:[others subarrayWithRange:NSMakeRange(0, s)]] mutableCopy]; } else _skip = 0;
    NSMutableArray<NSString *> *keys = [NSMutableArray array];
    NSArray<NALGroup *> *picked = [others subarrayWithRange:NSMakeRange(0, show)];
    for (NALGroup *g in self.groups) if (g == open || [picked containsObject:g]) [keys addObject:g.key];
    if (more && cap > 0) [keys addObject:kMoreKey];

    CGFloat used = 0; for (NSString *k in keys) used += ([k isEqualToString:_open] ? openH : h) + G;
    used = MAX(0, used - G);
    CGFloat y = c.anchor == 0 ? 0 : MAX(0, c.anchor == 1 ? (H - used) / 2 : H - used);
    for (NSString *key in _beads.allKeys) if (![keys containsObject:key]) {
        NALBead *b = _beads[key]; [_beads removeObjectForKey:key];
        if (NALFind(self.groups, key) || [key isEqualToString:kMoreKey]) [b removeFromSuperview]; else [self drop:b animated:animated];
    }
    for (NSString *key in keys) {
        BOOL isNew = _beads[key] == nil || CGRectIsEmpty(_beads[key].bounds), isOpen = [key isEqualToString:_open]; NALBead *b = [self beadFor:key];
        NALBeadMode mode = isOpen ? NALBeadOpen : open ? NALBeadShort : NALBeadLine;
        if ([key isEqualToString:kMoreKey]) [b fillMore:more stage:self]; else [b fill:NALFind(self.groups, key) stage:self];
        CGRect f = isOpen ? CGRectMake(14, y, cardW, openH) : CGRectMake(0, y, [b widthFor:mode max:W - 24], h);
        y += f.size.height + G;
        void (^set)(void) = ^{ b.mode = mode; b.frame = f; [b dress]; [b layoutIfNeeded]; };
        if (!isNew) { if (isOpen) [self bringSubviewToFront:b]; [self move:animated block:set]; continue; }
        [UIView performWithoutAnimation:set];
        if (animated && c.arrive != 3 && [self.fresh containsObject:key] && ![self quietMotion]) {   // slides in from the edge
            b.transform = CGAffineTransformMakeTranslation(-f.size.width - 20, 0);
            [UIView animateWithDuration:0.6 delay:0 usingSpringWithDamping:0.72 initialSpringVelocity:0 options:UIViewAnimationOptionAllowUserInteraction animations:^{ b.transform = CGAffineTransformIdentity; } completion:nil];
        }
    }
}
@end
