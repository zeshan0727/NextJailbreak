#import "NAL.h"
#import <objc/message.h>
#import <objc/runtime.h>

static char kKey;
NSString *NALKeyOf(UIView *view) { return objc_getAssociatedObject(view, &kKey); }
void NALSetKey(UIView *view, NSString *key) { objc_setAssociatedObject(view, &kKey, key, OBJC_ASSOCIATION_COPY_NONATOMIC); }

#pragma mark - Motion

static const CAFrameRateRange kFast = {80, 120, 120};   // ProMotion while something moves
// Lets UIKit's own animations use the fast screen as well, where this iOS offers it.
static void NALFast(void (^block)(void)) {
    static int can = -1; SEL sel = NSSelectorFromString(@"_modifyAnimationsWithPreferredFrameRateRange:updateReason:animations:");
    if (can < 0) {
        NSMethodSignature *s = [UIView respondsToSelector:sel] ? [UIView methodSignatureForSelector:sel] : nil;
        can = s.numberOfArguments == 5 && strstr([s getArgumentTypeAtIndex:2], "CAFrameRateRange") && [s getArgumentTypeAtIndex:3][0] == 'I';
    }
    if (can) ((void (*)(id, SEL, CAFrameRateRange, unsigned int, id))objc_msgSend)(UIView.class, sel, kFast, 0x110001, block); else block();
}
static CASpringAnimation *NALSpring(NSString *path, id from, id to, CGFloat stiffness, CGFloat damping) {
    CASpringAnimation *a = [CASpringAnimation animationWithKeyPath:path];
    a.fromValue = from; a.toValue = to; a.stiffness = stiffness; a.damping = damping; a.duration = a.settlingDuration; a.preferredFrameRateRange = kFast;
    return a;
}
// Works beside the layer's real transform, so a layout change in between can't be thrown off.
void NALPress(CALayer *layer, BOOL down) {
    if (UIAccessibilityIsReduceMotionEnabled()) return;
    if (down) {
        CABasicAnimation *a = [CABasicAnimation animationWithKeyPath:@"transform.scale"];
        a.fromValue = @1; a.toValue = @0.965; a.duration = 0.11; a.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseOut];
        a.fillMode = kCAFillModeForwards; a.removedOnCompletion = NO; a.preferredFrameRateRange = kFast;
        [layer addAnimation:a forKey:@"nal.press"];
    } else if ([layer animationForKey:@"nal.press"]) {
        NSNumber *now = [layer.presentationLayer valueForKeyPath:@"transform.scale"] ?: @0.965;
        [layer addAnimation:NALSpring(@"transform.scale", now, @1, 420, 24) forKey:@"nal.press"];
    }
}
void NALSay(UILabel *label, NSString *text) {
    if (label.text == text || [label.text isEqualToString:text]) return;
    if (label.window && label.text.length && UIView.areAnimationsEnabled) {
        CATransition *t = [CATransition animation]; t.type = kCATransitionFade; t.duration = 0.2;
        [label.layer addAnimation:t forKey:@"nal.text"];
    }
    label.text = text;
}

void NALMove(BOOL animated, void (^block)(void)) {
    if (!animated || UIAccessibilityIsReduceMotionEnabled() || (NALConfig.current.still && NSProcessInfo.processInfo.lowPowerModeEnabled)) { [UIView performWithoutAnimation:block]; return; }
    [UIView animateWithDuration:0.52 delay:0 usingSpringWithDamping:0.88 initialSpringVelocity:0 options:UIViewAnimationOptionAllowUserInteraction | UIViewAnimationOptionBeginFromCurrentState animations:^{ NALFast(block); } completion:nil];
}
CGFloat NALGive(CGFloat d, CGFloat max) { return d * max / (fabs(d) + max); }
BOOL NALBehind(UIView *mine, UIGestureRecognizer *r) { return [r isKindOfClass:UIPanGestureRecognizer.class] && ![r isKindOfClass:UIScreenEdgePanGestureRecognizer.class] && r.view != mine && [mine isDescendantOfView:r.view]; }
void NALHoldPages(UIView *mine) {
    for (UIView *v = mine.superview; v; v = v.superview) if ([v isKindOfClass:UIScrollView.class]) { UIGestureRecognizer *p = ((UIScrollView *)v).panGestureRecognizer; if (p.enabled) { p.enabled = NO; p.enabled = YES; } }
}

// Holding a finger anywhere on the Lock Screen opens the wallpaper editor. That handler sits behind us and sees our touches too.
// This one is quicker, and the ones behind have to wait for it to fail, so a hold on a notification stays ours.
@interface NALPressGuard : UILongPressGestureRecognizer <UIGestureRecognizerDelegate> @end
static __weak UITouch *gFinger;
BOOL NALTouched(void) { UITouch *t = gFinger; return t && t.phase != UITouchPhaseEnded && t.phase != UITouchPhaseCancelled; }
@implementation NALPressGuard
- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event { gFinger = touches.anyObject; [super touchesBegan:touches withEvent:event]; }
- (BOOL)behind:(UIGestureRecognizer *)r {
    return r != self && r.view && r.view != self.view && [self.view isDescendantOfView:r.view] && ([r isKindOfClass:UILongPressGestureRecognizer.class] || [NSStringFromClass(r.class) containsString:@"Press"]);
}
- (BOOL)gestureRecognizer:(__unused UIGestureRecognizer *)a shouldBeRequiredToFailByGestureRecognizer:(UIGestureRecognizer *)b { return [self behind:b]; }
- (BOOL)gestureRecognizer:(__unused UIGestureRecognizer *)a shouldRecognizeSimultaneouslyWithGestureRecognizer:(UIGestureRecognizer *)b { return ![self behind:b]; }
- (void)fired {
    if (self.state != UIGestureRecognizerStateBegan) return;
    for (UIView *v = self.view.superview; v; v = v.superview) for (UIGestureRecognizer *r in v.gestureRecognizers) if (r.enabled && [self behind:r]) { r.enabled = NO; r.enabled = YES; }   // lets go of this touch only
}
@end
void NALOwnHold(UIView *view) {
    NALPressGuard *g = [NALPressGuard new]; [g addTarget:g action:@selector(fired)]; g.minimumPressDuration = 0.25; g.delegate = g;
    g.cancelsTouchesInView = NO; g.delaysTouchesEnded = NO; [view addGestureRecognizer:g];
}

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
- (void)touchesBegan:(NSSet<UITouch *> *)t withEvent:(UIEvent *)e { [super touchesBegan:t withEvent:e]; if (self.gestureRecognizers.count) NALPress(self.layer, YES); }
- (void)touchesEnded:(NSSet<UITouch *> *)t withEvent:(UIEvent *)e { [super touchesEnded:t withEvent:e]; NALPress(self.layer, NO); }
- (void)touchesCancelled:(NSSet<UITouch *> *)t withEvent:(UIEvent *)e { [super touchesCancelled:t withEvent:e]; NALPress(self.layer, NO); }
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
    NALSay(_who, g.items.count > 1 ? [NSString stringWithFormat:@"%@  %lu", [g who:shown], (unsigned long)g.items.count] : [g who:shown]);
    NALSay(_time, NALClock(g.lead.date));
    _text.font = NALFont(_textSize, UIFontWeightBold, c, YES);
    _text.numberOfLines = _lines; _text.lineBreakMode = NSLineBreakByTruncatingTail;
    _text.textColor = ink; NALSay(_text, [g message:c shown:shown]);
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
- (NSArray<NALItem *> *)all { if (_all) return _all; NSMutableArray *a = [NSMutableArray array]; for (NALGroup *g in self.groups) [a addObjectsFromArray:g.items]; return a; }
+ (instancetype)stageForStyle:(NALStyle)style {
    NSString *name = @[@"NALTiles", @"NALDayline", @"NALSentence", @"NALPebbles", @"NALFan", @"NALBullet"][MAX(0, MIN(5, style))];
    return [NSClassFromString(name) new];
}
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    _groups = @[]; _fresh = NSSet.set; NALOwnHold(self);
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
    [UIView animateWithDuration:0.52 delay:0 usingSpringWithDamping:0.88 initialSpringVelocity:0 options:UIViewAnimationOptionAllowUserInteraction | UIViewAnimationOptionBeginFromCurrentState animations:^{ NALFast(block); } completion:nil];
}
- (void)arrive:(UIView *)view key:(NSString *)key animated:(BOOL)animated {
    if (!animated || !key || ![self.fresh containsObject:key] || self.config.arrive == 3 || [self quietMotion]) return;
    CGFloat alpha = view.alpha;
    CGAffineTransform at = view.transform;
    view.alpha = 0;
    if (self.config.arrive == 0) view.transform = CGAffineTransformScale(at, 0.6, 0.6);
    if (self.config.arrive == 1) view.transform = CGAffineTransformConcat(at, CGAffineTransformMakeTranslation(0, -90));
    [UIView animateWithDuration:0.55 delay:0 usingSpringWithDamping:0.74 initialSpringVelocity:0 options:UIViewAnimationOptionAllowUserInteraction animations:^{ NALFast(^{ view.alpha = alpha; view.transform = at; }); } completion:nil];
}
// Parts rise into place one after the other. Added on top, so nothing in the layout itself changes.
- (void)wake {
    if ([self quietMotion] || self.config.arrive == 3 || self.hidden) return;
    NSArray<UIView *> *parts = [self.subviews sortedArrayUsingComparator:^NSComparisonResult(UIView *a, UIView *b) { CGFloat x = CGRectGetMinY(a.frame), y = CGRectGetMinY(b.frame); return x < y ? NSOrderedAscending : x > y ? NSOrderedDescending : NSOrderedSame; }];
    CFTimeInterval now = CACurrentMediaTime(); NSUInteger i = 0;
    for (UIView *v in parts) {
        if (v.hidden || v.alpha < 0.02) continue;
        CFTimeInterval at = [v.layer convertTime:now fromLayer:nil] + MIN(0.24, 0.028 * i++);
        CASpringAnimation *rise = NALSpring(@"transform.translation.y", @22, @0, 190, 23); rise.additive = YES; rise.beginTime = at; rise.fillMode = kCAFillModeBackwards;
        CABasicAnimation *fade = [CABasicAnimation animationWithKeyPath:@"opacity"]; fade.fromValue = @0; fade.toValue = @(v.alpha); fade.duration = 0.26; fade.beginTime = at; fade.fillMode = kCAFillModeBackwards; fade.preferredFrameRateRange = kFast;
        [v.layer addAnimation:rise forKey:@"nal.rise"]; [v.layer addAnimation:fade forKey:@"nal.fade"];
    }
}
- (void)rest {}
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
    if (what == NALDoOff && g.lead.clock) what = NALDoView;                       // an alarm is not an app to silence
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
