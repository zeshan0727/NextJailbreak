// Bullet: one line each, straight from the left edge. Touch one and it opens into a card.
// Swipe right opens, swipe left clears (or closes an open card), swipe down asks to clear all.
#import "NAL.h"

static NSString *const kMoreKey = @"\1more";
static NALGroup *NALFind(NSArray<NALGroup *> *groups, NSString *key) { for (NALGroup *g in groups) if ([g.key isEqualToString:key]) return g; return nil; }
typedef NS_ENUM(NSInteger, NALBeadMode) { NALBeadLine, NALBeadShort, NALBeadOpen, NALBeadDrop };

@interface NALBead : NALPlate
@property(nonatomic) NALBeadMode mode;
@property(nonatomic) BOOL away;                         // swiped off to the left
@property(nonatomic) CGFloat reach;                     // half the gap, so a finger between two bullets still counts
@property(nonatomic, strong) UIButton *shut;
@property(nonatomic, strong) NALBar *bar;
@end
@implementation NALBead {
    UIImageView *_icon; UILabel *_title, *_sub, *_app, *_time, *_big, *_body; NSString *_line, *_short; CGFloat _corner; UIColor *_tone; NALConfig *_config;
}
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    _icon = [UIImageView new]; _icon.clipsToBounds = YES; _icon.layer.cornerRadius = 16; _icon.contentMode = UIViewContentModeScaleAspectFill;
    _title = [UILabel new]; _sub = [UILabel new]; _app = [UILabel new]; _time = [UILabel new]; _big = [UILabel new]; _body = [UILabel new];
    _big.adjustsFontSizeToFitWidth = YES; _big.minimumScaleFactor = 0.6; _body.numberOfLines = 3;
    _bar = [NALBar new]; _bar.wide = YES; _shut = NALButton(); _shut.accessibilityLabel = @"Close";
    [_shut setImage:[UIImage systemImageNamed:@"chevron.left" withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:16 weight:UIImageSymbolWeightBold]] forState:UIControlStateNormal];
    for (UIView *v in @[_icon, _title, _sub, _app, _time, _big, _body, _bar, _shut]) [self addSubview:v];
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
    NALSay(_sub, shown ? [g sub:c shown:YES] : g.countLine);
    _app.text = g.items.count > 1 ? [NSString stringWithFormat:@"%@  %lu", g.lead.app, (unsigned long)g.items.count] : g.lead.app; _time.text = NALClock(g.lead.date);
    _big.text = _line; _body.text = [g sub:c shown:shown];
    [_bar fill:g stage:stage first:ink on:ground line:ink];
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
- (BOOL)pointInside:(CGPoint)p withEvent:(__unused UIEvent *)e { return CGRectContainsPoint(CGRectInset(self.bounds, 0, -_reach), p); }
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
    NALSay(_title, self.mode == NALBeadShort ? _short : _line);
    _icon.frame = open ? CGRectMake(16, 14, 32, 32) : drop ? CGRectMake((w - 32) / 2, (h - 32) / 2, 32, 32) : CGRectMake(12, (h - 32) / 2, 32, 32);
    if (!open) {
        CGFloat tw = MIN(NALWide(_title.text, _title.font), MAX(0, w - 54 - 16));
        _title.frame = CGRectMake(54, 0, tw, h); _sub.frame = CGRectMake(54 + tw + 9, 0, MAX(0, w - 54 - tw - 9 - 16), h);
    } else {
        CGFloat time = NALWide(_time.text, _time.font), big = ceil(_big.font.lineHeight), y = 56;
        _time.frame = CGRectMake(w - 18 - time, 14, time, 32); _app.frame = CGRectMake(58, 14, MAX(0, w - 58 - 18 - time - 8), 32);
        _big.frame = CGRectMake(18, y, w - 36, big); _body.frame = CGRectMake(18, y + big + 2, w - 36, MAX(0, h - y - big - 2 - 16 - 44 - 16));
        CGFloat by = h - 16 - 44;
        _shut.frame = CGRectMake(w - 16 - 44, by, 44, 44); _shut.layer.cornerRadius = 22;
        _bar.frame = CGRectMake(16, by, w - 32 - 44 - 8, 44); [_bar setNeedsLayout]; [_bar layoutIfNeeded];
    }
    _title.alpha = open || drop ? 0 : 1; _sub.alpha = self.mode == NALBeadLine ? 1 : 0;
    for (UIView *v in @[_app, _time, _big, _body, _bar, _shut]) v.alpha = open ? 1 : 0;
}
@end

// "Clear all?" Nothing is cleared before this has been answered.
@interface NALAsk : NALPlate
@property(nonatomic, strong) UIButton *yes, *no;
@end
@implementation NALAsk { UILabel *_title, *_note; }
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    _title = [UILabel new]; _note = [UILabel new]; _yes = NALButton(); _no = NALButton();
    for (UILabel *l in @[_title, _note]) { l.adjustsFontSizeToFitWidth = YES; l.minimumScaleFactor = 0.6; }
    for (UIView *v in @[_title, _note, _yes, _no]) [self addSubview:v];
    return self;
}
- (void)fill:(NSUInteger)count note:(NSString *)note tone:(UIColor *)tone config:(NALConfig *)c {
    [self paint:tone config:c corner:c.corner];
    UIColor *ink = self.ink;
    _title.font = NALFont(28, UIFontWeightBold, c, YES); _note.font = NALFont(17, UIFontWeightMedium, c, NO); _title.textColor = _note.textColor = ink;
    _title.text = count == 1 ? @"Clear 1 notification?" : [NSString stringWithFormat:@"Clear all %lu notifications?", (unsigned long)count]; _note.text = note;
    NALDress(_yes, @"Clear all", ink, c.fill == 0 ? tone : NALInkOn(ink), c); NALDress(_no, @"Keep", nil, ink, c);
    [self setNeedsLayout];
}
- (CGFloat)height { return 18 + ceil(_title.font.lineHeight) + 3 + ceil(_note.font.lineHeight) + 16 + 44 + 16; }
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = self.bounds.size.width, a = ceil(_title.font.lineHeight), b = ceil(_note.font.lineHeight), y = 18 + a + 3 + b + 16, keep = 104;
    _title.frame = CGRectMake(18, 18, w - 36, a); _note.frame = CGRectMake(18, 18 + a + 3, w - 36, b);
    _yes.frame = CGRectMake(16, y, w - 32 - 8 - keep, 44); _no.frame = CGRectMake(w - 16 - keep, y, keep, 44);
    _yes.layer.cornerRadius = _no.layer.cornerRadius = 22;
}
@end

static CGFloat NALGive(CGFloat d, CGFloat max) { return d * max / (fabs(d) + max); }   // resists more the further it is pulled
static BOOL NALStays(NALGroup *g) { return g.lead.clock || g.lead.keep; }               // iOS does not allow clearing it
typedef NS_ENUM(NSInteger, NALWay) { NALWayNone, NALWaySide, NALWayDown };

@interface NALBullet : NALStage <UIGestureRecognizerDelegate>
- (void)expand:(NSString *)key;
- (void)askAll;
@end
@implementation NALBullet {
    NSMutableDictionary<NSString *, NALBead *> *_beads; NSString *_open; NSUInteger _skip, _step;
    BOOL _asking, _past; NALAsk *_ask; NALWay _way; CGFloat _base;
}
- (NALBead *)beadFor:(NSString *)key {
    if (!_beads) _beads = [NSMutableDictionary dictionary];
    NALBead *b = _beads[key];
    if (b) return b;
    b = [NALBead new]; _beads[key] = b; [self addSubview:b];
    if ([key isEqualToString:kMoreKey]) NALSetKey(b, key); else [self holdOn:b key:key];
    [self tapOn:b target:self action:@selector(tapped:)]; [self swipeOn:b];
    [b.shut addTarget:self action:@selector(shutTap) forControlEvents:UIControlEventTouchUpInside];
    return b;
}
- (void)expand:(NSString *)key { _open = key; _asking = NO; [self tick]; [self update:YES]; }
- (void)shutTap { [self expand:nil]; }
- (void)tapped:(UITapGestureRecognizer *)r {
    NSString *key = NALKeyOf(r.view);
    if (_asking) { [self keepAll]; return; }
    if ([key isEqualToString:kMoreKey]) { [self nextOnes]; return; }
    if ([key isEqualToString:_open]) { [self does:NALDoOpen group:NALFind(self.groups, key)]; return; }
    [self expand:key];
}
- (void)nextOnes { _skip += MAX((NSUInteger)1, _step); [self tick]; [self update:YES]; }

// Clear all, with a question first. Alarms stay: only Stop ends them.
- (NSUInteger)clearable { NSUInteger n = 0; for (NALItem *i in self.all) if (!i.clock && !i.keep) n++; return n; }
- (void)askAll { if (![self clearable]) return; _asking = YES; _open = nil; [self tick]; [self update:YES]; }
- (void)keepAll { _asking = NO; [self tick]; [self update:YES]; }
- (void)clearAll {
    _asking = NO; [self tick];
    [self.delegate stage:self does:NALDoClearAll group:nil];
    if (_ask) [self update:YES];
}
- (void)rest { if (_asking) { _asking = NO; [self update:NO]; } }

// Swipes. They belong to the bullets alone: one that starts on a bullet never reaches the camera, Today View or Search,
// and one that starts anywhere else never reaches us.
- (void)swipeOn:(UIView *)v {
    UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(swiped:)];
    pan.maximumNumberOfTouches = 1; pan.delegate = self; [v addGestureRecognizer:pan];
}
- (NALWay)wayOf:(UIPanGestureRecognizer *)r {
    CGPoint v = [r velocityInView:self]; if (CGPointEqualToPoint(v, CGPointZero)) v = [r translationInView:self];
    return fabs(v.x) > fabs(v.y) ? NALWaySide : v.y > 0 ? NALWayDown : NALWayNone;   // upwards stays with iOS
}
- (BOOL)gestureRecognizerShouldBegin:(UIGestureRecognizer *)r { return ![r isKindOfClass:UIPanGestureRecognizer.class] || [self wayOf:(UIPanGestureRecognizer *)r] != NALWayNone; }
- (BOOL)gestureRecognizer:(__unused UIGestureRecognizer *)a shouldBeRequiredToFailByGestureRecognizer:(UIGestureRecognizer *)b {
    return [b isKindOfClass:UIPanGestureRecognizer.class] && ![b isKindOfClass:UIScreenEdgePanGestureRecognizer.class] && b.view != self && [self isDescendantOfView:b.view];
}
- (void)holdPages {   // the pages behind let go of this touch
    for (UIView *v = self.superview; v; v = v.superview) if ([v isKindOfClass:UIScrollView.class]) { UIGestureRecognizer *p = ((UIScrollView *)v).panGestureRecognizer; if (p.enabled) { p.enabled = NO; p.enabled = YES; } }
}
- (void)swiped:(UIPanGestureRecognizer *)r {
    UIView *v = r.view; NSString *key = v == _ask ? nil : NALKeyOf(v); NALGroup *g = NALFind(self.groups, key); UIGestureRecognizerState at = r.state;
    if (at == UIGestureRecognizerStateBegan) { _way = [self wayOf:r]; _base = v.bounds.size.width; _past = NO; [self holdPages]; }
    if (_way == NALWayNone) return;
    BOOL more = [key isEqualToString:kMoreKey], open = !_asking && key && [key isEqualToString:_open], list = !_asking && !open && (g || more), stays = g && NALStays(g), down = _way == NALWayDown;
    CGPoint t = [r translationInView:self], s = [r velocityInView:self]; CGFloat d = down ? t.y : t.x, speed = down ? s.y : s.x;
    BOOL can = down ? list && d > 0 && [self clearable] : d < 0 ? !more : list;           // does this direction do anything here?
    CGFloat far = down ? 80 : d < 0 && list ? MIN(96, _base * 0.45) : 48;
    if (at == UIGestureRecognizerStateBegan || at == UIGestureRecognizerStateChanged) {
        BOOL past = can && fabs(d) > far;
        if (past != _past) { _past = past; if (past) [self tick]; }                        // felt: letting go now does it
        if (down) { CGFloat y = NALGive(MAX(0, d), can ? 110 : 14); for (UIView *b in list ? _beads.allValues : @[v]) b.transform = CGAffineTransformMakeTranslation(0, y); return; }
        v.transform = CGAffineTransformIdentity;
        if (v != _ask) { CGRect f = v.frame; f.size.width = _base + (d > 0 && list ? NALGive(d, 130) : 0); v.frame = f; }   // pulled open from the edge
        if (d < 0 || !list) v.transform = CGAffineTransformMakeTranslation(!can ? NALGive(d, 14) : open || !list || stays ? NALGive(d, 80) : d, 0);
        v.alpha = past && d < 0 && list && !stays ? 0.55 : 1;
        return;
    }
    _way = NALWayNone;
    BOOL go = at == UIGestureRecognizerStateEnded && can && (fabs(d) > far || (fabs(d) > 16 && fabs(speed) > 650)) && speed * d > -200 * fabs(d);   // flung back: changed their mind
    if (!go) [self update:YES];
    else if (down) [self askAll];
    else if (_asking) [self keepAll];
    else if (d > 0) { if (more) [self nextOnes]; else [self expand:key]; }
    else if (open) [self expand:nil];
    else if (stays) [self expand:key];                                                     // an alarm can't be cleared: show Stop and Snooze
    else {
        NALBead *b = (NALBead *)v; b.away = YES;
        [self does:NALDoClear group:g];
        if (_beads[key] == b) { b.away = NO; [self update:YES]; }                          // iOS kept it
    }
}
// A cleared bullet turns into a drop and falls away. One that was swiped leaves to the left.
- (void)drop:(NALBead *)b animated:(BOOL)animated {
    if (!animated || [self quietMotion] || !self.window) { [b removeFromSuperview]; return; }
    b.userInteractionEnabled = NO;
    if (b.away) {
        [UIView animateWithDuration:0.26 delay:0 options:UIViewAnimationOptionCurveEaseOut | UIViewAnimationOptionBeginFromCurrentState animations:^{ b.transform = CGAffineTransformMakeTranslation(-b.bounds.size.width - 24, 0); b.alpha = 0; } completion:^(__unused BOOL a) { [b removeFromSuperview]; }];
        return;
    }
    BOOL round = b.mode == NALBeadDrop; CGFloat x = round ? CGRectGetMinX(b.frame) : 24;
    if (!round) [self sendSubviewToBack:b];
    CGFloat y = CGRectGetMidY(b.frame), far = MAX(60, self.bounds.size.height - y);
    [UIView animateWithDuration:round ? 0.02 + x / 1600 : 0.24 delay:0 options:UIViewAnimationOptionCurveEaseOut animations:^{ b.mode = NALBeadDrop; b.frame = CGRectMake(x, y - 23, 46, 46); [b dress]; [b layoutIfNeeded]; } completion:^(__unused BOOL a) {
        [UIView animateWithDuration:0.42 delay:0 options:UIViewAnimationOptionCurveEaseIn animations:^{ b.transform = CGAffineTransformMakeTranslation(0, far); b.alpha = 0; } completion:^(__unused BOOL z) { [b removeFromSuperview]; }];
    }];
}
// Puts one bullet in its place, new or already there.
- (void)put:(NSString *)key mode:(NALBeadMode)mode more:(NSUInteger)more frame:(CGRect (^)(NALBead *b))frame animated:(BOOL)animated {
    NALConfig *c = self.config; BOOL isNew = _beads[key] == nil || CGRectIsEmpty(_beads[key].bounds); NALBead *b = [self beadFor:key];
    if ([key isEqualToString:kMoreKey]) [b fillMore:more stage:self]; else [b fill:NALFind(self.groups, key) stage:self];
    b.reach = MIN(8, MAX(4, c.gap) / 2);
    CGRect f = frame(b);
    void (^set)(void) = ^{ b.transform = CGAffineTransformIdentity; b.alpha = 1; b.mode = mode; b.frame = f; [b dress]; [b layoutIfNeeded]; };
    if (!isNew) { if (mode == NALBeadOpen) [self bringSubviewToFront:b]; [self move:animated block:set]; return; }
    [UIView performWithoutAnimation:set];
    if (!animated || [self quietMotion]) return;
    if (c.arrive != 3 && [self.fresh containsObject:key] && mode != NALBeadDrop) {   // slides in from the edge
        b.transform = CGAffineTransformMakeTranslation(-f.size.width - 20, 0);
        [UIView animateWithDuration:0.6 delay:0 usingSpringWithDamping:0.72 initialSpringVelocity:0 options:UIViewAnimationOptionAllowUserInteraction animations:^{ b.transform = CGAffineTransformIdentity; } completion:nil];
    } else if (mode == NALBeadDrop) { b.alpha = 0; [self move:YES block:^{ b.alpha = 1; }]; }
}
- (void)trim:(NSArray<NSString *> *)keys animated:(BOOL)animated {
    for (NSString *key in _beads.allKeys) if (![keys containsObject:key]) {
        NALBead *b = _beads[key]; [_beads removeObjectForKey:key];
        if (NALFind(self.groups, key) || [key isEqualToString:kMoreKey]) [b removeFromSuperview]; else [self drop:b animated:animated];
    }
}
// Everything that would go gathers in a row above the question. An alarm keeps its line.
- (void)layAsk:(BOOL)animated {
    NALConfig *c = self.config; CGFloat W = self.bounds.size.width, H = self.bounds.size.height, G = MAX(4, c.gap), h = MAX(44, round(46 * c.scale)), D = 46, L = 14;
    NSMutableArray<NSString *> *go = [NSMutableArray array], *stay = [NSMutableArray array]; BOOL clock = NO;
    for (NALGroup *g in self.groups) { [NALStays(g) ? stay : go addObject:g.key]; clock |= g.lead.clock; }
    BOOL isNew = _ask == nil;
    if (isNew) {
        _ask = [NALAsk new]; [self addSubview:_ask]; [self swipeOn:_ask];
        [_ask.yes addTarget:self action:@selector(clearAll) forControlEvents:UIControlEventTouchUpInside]; [_ask.no addTarget:self action:@selector(keepAll) forControlEvents:UIControlEventTouchUpInside];
    }
    [_ask fill:[self clearable] note:clock ? @"Your alarm stays until you press Stop." : @"You can't bring them back." tone:c.color == 0 ? [UIColor colorWithWhite:0.93 alpha:1] : [self.groups.firstObject tone:c] config:c];
    CGFloat tall = _ask.height;
    BOOL row = H >= tall + G + D; if (!row) [go removeAllObjects];
    NSUInteger room = (NSUInteger)MAX(0, floor((H - tall - (row ? D + G : 0)) / (h + G)));
    if (stay.count > room) [stay removeObjectsInRange:NSMakeRange(room, stay.count - room)];
    [self trim:[stay arrayByAddingObjectsFromArray:go] animated:animated];
    CGFloat used = stay.count * (h + G) + (go.count ? D + G : 0) + tall;
    __block CGFloat y = c.anchor == 0 ? 0 : MAX(0, c.anchor == 1 ? (H - used) / 2 : H - used);
    for (NSString *key in stay) { [self put:key mode:NALBeadLine more:0 frame:^(NALBead *b) { return CGRectMake(0, y, [b widthFor:NALBeadLine max:W - 24], h); } animated:animated]; y += h + G; }
    CGFloat step = go.count > 1 ? MIN(D + 6, (W - L * 2 - D) / (go.count - 1)) : 0; __block CGFloat x = L;
    for (NSString *key in go) { [self put:key mode:NALBeadDrop more:0 frame:^(__unused NALBead *b) { return CGRectMake(x, y, D, D); } animated:animated]; [self bringSubviewToFront:_beads[key]]; x += step; }
    if (go.count) y += D + G;
    NALAsk *ask = _ask; CGRect f = CGRectMake(L, y, W - L * 2, tall);
    void (^set)(void) = ^{ ask.transform = CGAffineTransformIdentity; ask.alpha = 1; ask.frame = f; [ask layoutIfNeeded]; };
    if (isNew) [UIView performWithoutAnimation:^{ set(); ask.alpha = 0; ask.transform = CGAffineTransformMakeTranslation(0, 36); }];
    [self move:animated block:set];
}
- (void)update:(BOOL)animated {
    NALConfig *c = self.config;
    CGFloat W = self.bounds.size.width, H = self.bounds.size.height, G = MAX(4, c.gap), h = MAX(44, round(46 * c.scale)), cardW = W - 28, openH = 0;
    if (W < 100) return;
    if (_asking && ![self clearable]) _asking = NO;
    if (_asking) { [self layAsk:animated]; return; }
    if (_ask) { NALAsk *ask = _ask; _ask = nil; ask.userInteractionEnabled = NO; if (!animated) [ask removeFromSuperview]; else [UIView animateWithDuration:0.2 animations:^{ ask.alpha = 0; ask.transform = CGAffineTransformMakeTranslation(0, 24); } completion:^(__unused BOOL z) { [ask removeFromSuperview]; }]; }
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
    __block CGFloat y = c.anchor == 0 ? 0 : MAX(0, c.anchor == 1 ? (H - used) / 2 : H - used);
    [self trim:keys animated:animated];
    for (NSString *key in keys) {
        BOOL isOpen = [key isEqualToString:_open]; NALBeadMode mode = isOpen ? NALBeadOpen : open ? NALBeadShort : NALBeadLine;
        __block CGFloat tall = 0;
        [self put:key mode:mode more:more frame:^(NALBead *b) { CGRect f = isOpen ? CGRectMake(14, y, cardW, openH) : CGRectMake(0, y, [b widthFor:mode max:W - 24], h); tall = f.size.height; return f; } animated:animated];
        y += tall + G;
    }
}
@end
