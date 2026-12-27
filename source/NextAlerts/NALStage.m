#import "NAL.h"
#import <objc/runtime.h>

static char kKey;
NSString *NALKeyOf(UIView *view) { return objc_getAssociatedObject(view, &kKey); }
void NALSetKey(UIView *view, NSString *key) { objc_setAssociatedObject(view, &kKey, key, OBJC_ASSOCIATION_COPY_NONATOMIC); }

#pragma mark - Plate

@implementation NALPlate {
    UIVisualEffectView *_glass;
}
- (void)paint:(UIColor *)tone config:(NALConfig *)c corner:(CGFloat)corner {
    CALayer *l = self.layer;
    l.cornerRadius = corner;
    l.cornerCurve = corner * 2 >= MIN(self.bounds.size.width, self.bounds.size.height) - 0.5 ? kCACornerCurveCircular : kCACornerCurveContinuous;
    self.clipsToBounds = YES;
    BOOL glass = c.fill == 1;
    if (glass && !_glass) {
        _glass = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemThinMaterialDark]];
        _glass.userInteractionEnabled = NO;
        [self insertSubview:_glass atIndex:0];
    } else if (!glass && _glass) { [_glass removeFromSuperview]; _glass = nil; }
    _glass.frame = self.bounds;
    _glass.contentView.backgroundColor = [tone colorWithAlphaComponent:0.18];
    l.borderWidth = c.fill == 2 ? 2 : 0;
    l.borderColor = tone.CGColor;
    self.backgroundColor = c.fill == 0 ? tone : UIColor.clearColor;
    _ink = c.fill == 0 ? NALInkOn(tone) : glass ? UIColor.whiteColor : c.paper;
    _soft = [_ink colorWithAlphaComponent:0.82];
}
- (void)layoutSubviews { [super layoutSubviews]; _glass.frame = self.bounds; }
@end

#pragma mark - Buttons

UIButton *NALButton(void) {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeCustom];
    b.layer.cornerCurve = kCACornerCurveCircular;
    b.titleLabel.adjustsFontSizeToFitWidth = YES; b.titleLabel.minimumScaleFactor = 0.7;
    return b;
}
// fill nil: an outlined button.
void NALDress(UIButton *b, NSString *title, UIColor *fill, UIColor *ink, NALConfig *c) {
    b.titleLabel.font = NALFont(16, UIFontWeightSemibold, c, NO);
    [b setTitle:title forState:UIControlStateNormal];
    [b setTitleColor:ink forState:UIControlStateNormal];
    [b setTitleColor:[ink colorWithAlphaComponent:0.5] forState:UIControlStateHighlighted];
    b.backgroundColor = fill ?: UIColor.clearColor;
    b.layer.borderWidth = fill ? 0 : 1.5; b.layer.borderColor = [ink colorWithAlphaComponent:0.75].CGColor;
}
static CGFloat NALButtonWidth(UIButton *b) { return MAX(64, ceil([[b titleForState:UIControlStateNormal] sizeWithAttributes:@{NSFontAttributeName: b.titleLabel.font}].width) + 34); }

@implementation NALBar { NSMutableArray<UIButton *> *_buttons; NSArray<NALAct *> *_acts; __weak NALStage *_stage; NALGroup *_group; }
- (void)fill:(NALGroup *)g stage:(NALStage *)stage first:(UIColor *)fill on:(UIColor *)on line:(UIColor *)line {
    _stage = stage; _group = g; _acts = [g buttons:stage.config shown:stage.shown copied:[stage.copied isEqualToString:g.key]];
    if (!_buttons) _buttons = [NSMutableArray array];
    while (_buttons.count < _acts.count) { UIButton *b = NALButton(); b.tag = _buttons.count; b.titleEdgeInsets = UIEdgeInsetsMake(0, 8, 0, 8); [b addTarget:self action:@selector(tap:) forControlEvents:UIControlEventTouchUpInside]; [self addSubview:b]; [_buttons addObject:b]; }
    for (NSUInteger i = 0; i < _buttons.count; i++) {
        _buttons[i].hidden = i >= _acts.count;
        if (i < _acts.count) NALDress(_buttons[i], _acts[i].title, i ? nil : fill, i ? line : on, stage.config);
    }
    [self setNeedsLayout];
}
- (void)tap:(UIButton *)b { if ((NSUInteger)b.tag >= _acts.count) return; NALAct *a = _acts[b.tag]; _stage.pressed = a; [_stage does:a.what group:_group]; _stage.pressed = nil; }
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat W = self.bounds.size.width, h = self.bounds.size.height, gap = 8, sum = 0, x = 0; NSUInteger n = _acts.count;
    if (!n) return;
    CGFloat room = W - gap * (n - 1), w[8] = {0};
    for (NSUInteger i = 0; i < n && i < 8; i++) { w[i] = NALButtonWidth(_buttons[i]); sum += w[i]; }
    if (sum > room) for (NSUInteger i = 0; i < n; i++) w[i] *= room / sum;   // titles shrink to fit
    else if (_wide) w[0] += room - sum;
    for (NSUInteger i = 0; i < n; i++) { _buttons[i].frame = CGRectMake(x, 0, floor(w[i]), h); _buttons[i].layer.cornerRadius = h / 2; x += floor(w[i]) + gap; }
}
- (UIView *)hitTest:(CGPoint)p withEvent:(UIEvent *)e { UIView *v = [super hitTest:p withEvent:e]; return v == self ? nil : v; }
@end

#pragma mark - Head

@implementation NALHead {
    UIImageView *_icon; UILabel *_who, *_time, *_text;
    NALBar *_bar;
}
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    _lines = 3; _textSize = 34;
    _icon = [UIImageView new]; _icon.clipsToBounds = YES; _icon.layer.cornerRadius = 8; _icon.layer.cornerCurve = kCACornerCurveContinuous; _icon.contentMode = UIViewContentModeScaleAspectFill;
    _who = [UILabel new]; _time = [UILabel new]; _text = [UILabel new];
    _bar = [NALBar new];
    for (UIView *v in @[_icon, _who, _time, _text, _bar]) [self addSubview:v];
    return self;
}
- (void)fill:(NALGroup *)g stage:(NALStage *)stage ink:(UIColor *)ink on:(UIColor *)ground {
    NALConfig *c = stage.config; BOOL shown = stage.shown;
    _icon.image = g.lead.icon; _icon.hidden = !g.lead.icon;
    _who.font = _time.font = NALFont(17, UIFontWeightSemibold, c, NO);
    _who.textColor = ink; _time.textColor = [ink colorWithAlphaComponent:0.82];
    _who.text = g.items.count > 1 ? [NSString stringWithFormat:@"%@  %lu", [g who:shown], (unsigned long)g.items.count] : [g who:shown];
    _time.text = NALClock(g.lead.date);
    _text.font = NALFont(_textSize, UIFontWeightBold, c, YES);
    _text.numberOfLines = _lines; _text.lineBreakMode = NSLineBreakByTruncatingTail;
    _text.textColor = ink; _text.text = [g message:c shown:shown];
    [_bar fill:g stage:stage first:ink on:ground line:ink];
    [self setNeedsLayout];
}
- (CGFloat)place:(CGFloat)w set:(BOOL)set {
    CGFloat side = 30, row = MAX(side, ceil(_who.font.lineHeight)), x = _icon.hidden ? 0 : side + 10;
    CGSize time = [_time sizeThatFits:CGSizeMake(w, row)];
    CGSize text = [_text sizeThatFits:CGSizeMake(w, CGFLOAT_MAX)];
    CGFloat ty = row + 8, by = ty + MIN(ceil(text.height), ceil(_text.font.lineHeight * _lines)) + 14, h = 44;
    if (set) {
        _icon.frame = CGRectMake(0, (row - side) / 2, side, side);
        _time.frame = CGRectMake(w - ceil(time.width), 0, ceil(time.width), row);
        _who.frame = CGRectMake(x, 0, MAX(0, w - x - ceil(time.width) - 12), row);
        _text.frame = CGRectMake(0, ty, w, by - 14 - ty);
        _bar.frame = CGRectMake(0, by, w, h); [_bar setNeedsLayout]; [_bar layoutIfNeeded];
    }
    return by + h;
}
- (CGFloat)heightForWidth:(CGFloat)width { return [self place:width set:NO]; }
- (void)layoutSubviews { [super layoutSubviews]; [self place:self.bounds.size.width set:YES]; }
- (UIView *)hitTest:(CGPoint)p withEvent:(UIEvent *)e { UIView *v = [super hitTest:p withEvent:e]; return v == self ? nil : v; }
@end

#pragma mark - Stage

@implementation NALStage
+ (instancetype)stageForStyle:(NALStyle)style {
    NSString *name = @[@"NALTiles", @"NALDayline", @"NALSentence", @"NALPebbles", @"NALFan", @"NALBullet"][MAX(0, MIN(5, style))];
    return [NSClassFromString(name) new];
}
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    _groups = @[]; _fresh = NSSet.set;
    return self;
}
- (void)update:(__unused BOOL)animated {}
- (void)stop {}
// Empty places belong to the Lock Screen: swipes there keep working.
- (UIView *)hitTest:(CGPoint)p withEvent:(UIEvent *)e { UIView *v = [super hitTest:p withEvent:e]; return v == self ? nil : v; }
@end

@implementation NALStage (Parts)
- (BOOL)quietMotion { return UIAccessibilityIsReduceMotionEnabled() || (self.config.still && NSProcessInfo.processInfo.lowPowerModeEnabled); }
- (void)move:(BOOL)animated block:(void (^)(void))block {
    if (!animated || [self quietMotion]) { [UIView performWithoutAnimation:block]; return; }
    [UIView animateWithDuration:0.46 delay:0 usingSpringWithDamping:0.86 initialSpringVelocity:0 options:UIViewAnimationOptionAllowUserInteraction | UIViewAnimationOptionBeginFromCurrentState animations:block completion:nil];
}
- (void)arrive:(UIView *)view key:(NSString *)key animated:(BOOL)animated {
    if (!animated || !key || ![self.fresh containsObject:key] || self.config.arrive == 3 || [self quietMotion]) return;
    CGFloat alpha = view.alpha;
    CGAffineTransform at = view.transform;
    view.alpha = 0;
    if (self.config.arrive == 0) view.transform = CGAffineTransformScale(at, 0.6, 0.6);
    if (self.config.arrive == 1) view.transform = CGAffineTransformConcat(at, CGAffineTransformMakeTranslation(0, -90));
    [UIView animateWithDuration:0.55 delay:0 usingSpringWithDamping:0.74 initialSpringVelocity:0 options:UIViewAnimationOptionAllowUserInteraction animations:^{ view.alpha = alpha; view.transform = at; } completion:nil];
}
- (void)tick {
    if (!self.config.haptics) return;
    static UISelectionFeedbackGenerator *g;
    if (!g) g = [UISelectionFeedbackGenerator new];
    [g selectionChanged];
}
- (NALGroup *)pickedGroup {
    for (NALGroup *g in self.groups) if ([g.key isEqualToString:self.picked]) return g;
    return self.groups.firstObject;
}
- (void)does:(NALDo)what group:(NALGroup *)g {
    if (!g || what == NALDoNothing) return;
    [self tick];
    if (what == NALDoCopy) { self.copied = g.key; [self update:NO]; }
    if (what == NALDoClear && (g.lead.clock || g.lead.keep)) what = NALDoView;   // iOS does not allow clearing this one
    if (what == NALDoClear) {   // the next one takes its place
        NSUInteger i = [self.groups indexOfObject:g];
        if (i != NSNotFound && self.groups.count > 1 && [self.pickedGroup.key isEqualToString:g.key]) self.picked = self.groups[i + 1 < self.groups.count ? i + 1 : i - 1].key;
    }
    [self.delegate stage:self does:what group:g];
}
- (NALGroup *)groupOf:(UIView *)view {
    NSString *key = NALKeyOf(view);
    for (NALGroup *g in self.groups) if ([g.key isEqualToString:key]) return g;
    return nil;
}
- (void)held:(UILongPressGestureRecognizer *)r { if (r.state == UIGestureRecognizerStateBegan) [self does:(NALDo)self.config.hold group:[self groupOf:r.view]]; }
- (void)holdOn:(UIView *)view key:(NSString *)key {
    NALSetKey(view, key);
    for (UIGestureRecognizer *r in view.gestureRecognizers) if ([r isKindOfClass:UILongPressGestureRecognizer.class]) return;
    [view addGestureRecognizer:[[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(held:)]];
}
- (void)tapOn:(UIView *)view target:(id)target action:(SEL)action {
    view.userInteractionEnabled = YES;
    [view addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:target action:action]];
}
@end
