// Full-size Lock Screen you can edit by hand: drag to move, pinch to resize, twist to turn.
#import "NLPrefs.h"

@interface NLArrangeController () <UIGestureRecognizerDelegate>
@end
@implementation NLArrangeController {
    NLCanvas *_canvas; NLConfig *_config; UIView *_guide, *_ring, *_bar; UILabel *_name, *_hint; CAShapeLayer *_dash;
    CGPoint _from; CGFloat _size, _turn; BOOL _snapped; NLAnchors *_anchors; UIStackView *_keys;
}
- (UIStatusBarStyle)preferredStatusBarStyle { return UIStatusBarStyleLightContent; }
- (BOOL)prefersHomeIndicatorAutoHidden { return YES; }
- (UIInterfaceOrientationMask)supportedInterfaceOrientations { return UIInterfaceOrientationMaskPortrait; }
- (UILabel *)zone:(NSString *)text rect:(CGRect)r {
    UILabel *l = [[UILabel alloc] initWithFrame:r];
    l.text = text; l.textAlignment = NSTextAlignmentCenter; l.numberOfLines = 0;
    l.font = [UIFont systemFontOfSize:13 weight:UIFontWeightMedium]; l.textColor = [UIColor colorWithWhite:1 alpha:0.6];
    CAShapeLayer *s = [CAShapeLayer layer]; s.frame = l.bounds; s.path = [UIBezierPath bezierPathWithRoundedRect:l.bounds cornerRadius:18].CGPath;
    s.fillColor = nil; s.strokeColor = [UIColor colorWithWhite:1 alpha:0.3].CGColor; s.lineDashPattern = @[@5, @5]; [l.layer addSublayer:s];
    return l;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = UIColor.blackColor;
    NLBackdrop *b = [[NLBackdrop alloc] initWithFrame:self.view.bounds]; b.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight; [self.view addSubview:b];
    _canvas = [[NLCanvas alloc] initWithFrame:self.view.bounds];
    [self.view addSubview:_canvas];
    _guide = [UIView new]; _guide.backgroundColor = [UIColor colorWithRed:1 green:0.85 blue:0.35 alpha:1]; _guide.hidden = YES; [self.view addSubview:_guide];
    _ring = [UIView new]; _ring.userInteractionEnabled = NO; _dash = [CAShapeLayer layer]; _dash.fillColor = nil; _dash.strokeColor = UIColor.whiteColor.CGColor; _dash.lineWidth = 1.5; _dash.lineDashPattern = @[@6, @4]; [_ring.layer addSublayer:_dash]; [self.view addSubview:_ring];

    _bar = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemThickMaterialDark]];
    _bar.overrideUserInterfaceStyle = UIUserInterfaceStyleDark; _bar.layer.cornerRadius = 26; _bar.layer.cornerCurve = kCACornerCurveContinuous; _bar.clipsToBounds = YES;
    UIView *inside = ((UIVisualEffectView *)_bar).contentView;
    _name = [UILabel new]; _name.font = [UIFont systemFontOfSize:17 weight:UIFontWeightSemibold]; _name.textColor = UIColor.whiteColor;
    _hint = [UILabel new]; _hint.font = [UIFont systemFontOfSize:13]; _hint.textColor = [UIColor colorWithWhite:1 alpha:0.75]; _hint.numberOfLines = 0;
    UIButton *done = [UIButton buttonWithType:UIButtonTypeSystem]; [done setTitle:@"Done" forState:UIControlStateNormal]; done.titleLabel.font = [UIFont systemFontOfSize:17 weight:UIFontWeightSemibold]; done.tintColor = UIColor.whiteColor;
    [done addTarget:self action:@selector(done) forControlEvents:UIControlEventTouchUpInside];
    [done setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [done.heightAnchor constraintGreaterThanOrEqualToConstant:44].active = YES;
    UIStackView *top = [[UIStackView alloc] initWithArrangedSubviews:@[_name, done]];
    NSArray *actions = @[@[@"arrow.left", @"Move left", @1], @[@"arrow.up", @"Move up", @2], @[@"arrow.down", @"Move down", @3], @[@"arrow.right", @"Move right", @4], @[@"minus.magnifyingglass", @"Smaller", @5], @[@"plus.magnifyingglass", @"Bigger", @6], @[@"align.horizontal.center", @"Center left to right", @7], @[@"arrow.counterclockwise", @"Back to default", @8]];
    _keys = [UIStackView new]; _keys.distribution = UIStackViewDistributionFillEqually;
    for (NSArray *x in actions) {
        UIButton *k = [UIButton buttonWithType:UIButtonTypeSystem]; k.tag = [x[2] integerValue]; k.accessibilityLabel = x[1]; k.tintColor = UIColor.whiteColor;
        [k setImage:[UIImage systemImageNamed:x[0] withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:17 weight:UIImageSymbolWeightMedium]] forState:UIControlStateNormal];
        [k addTarget:self action:@selector(nudge:) forControlEvents:UIControlEventTouchUpInside];
        [k.heightAnchor constraintEqualToConstant:44].active = YES; [_keys addArrangedSubview:k];
    }
    UIStackView *all = [[UIStackView alloc] initWithArrangedSubviews:@[top, _hint, _keys]]; all.axis = UILayoutConstraintAxisVertical; all.spacing = 2;
    all.translatesAutoresizingMaskIntoConstraints = _bar.translatesAutoresizingMaskIntoConstraints = NO;
    [inside addSubview:all]; [self.view addSubview:_bar];
    [NSLayoutConstraint activateConstraints:@[
        [_bar.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:12], [_bar.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-12],
        [_bar.bottomAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.bottomAnchor constant:-6],
        [all.leadingAnchor constraintEqualToAnchor:inside.leadingAnchor constant:18], [all.trailingAnchor constraintEqualToAnchor:inside.trailingAnchor constant:-18],
        [all.topAnchor constraintEqualToAnchor:inside.topAnchor constant:6], [all.bottomAnchor constraintEqualToAnchor:inside.bottomAnchor constant:-6]]];

    UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(pan:)]; pan.maximumNumberOfTouches = 2;
    UIPinchGestureRecognizer *pinch = [[UIPinchGestureRecognizer alloc] initWithTarget:self action:@selector(pinch:)];
    UIRotationGestureRecognizer *turn = [[UIRotationGestureRecognizer alloc] initWithTarget:self action:@selector(turn:)];
    UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(tap:)];
    for (UIGestureRecognizer *g in @[pan, pinch, turn, tap]) { g.delegate = self; [self.view addGestureRecognizer:g]; }
}
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)g shouldReceiveTouch:(UITouch *)touch { return ![touch.view isDescendantOfView:_bar] && g != nil; }
- (BOOL)gestureRecognizer:(__unused UIGestureRecognizer *)a shouldRecognizeSimultaneouslyWithGestureRecognizer:(__unused UIGestureRecognizer *)b { return YES; }

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    if (_anchors || self.view.bounds.size.width < 1) return;
    CGSize s = self.view.bounds.size;
    _canvas.frame = self.view.bounds;
    _anchors = NLPreviewAnchors(s, self.view.window.safeAreaInsets.top ?: self.view.safeAreaInsets.top);
    // Areas other things use, so a clock placed there is a choice and not a surprise.
    CGRect widgets = CGRectIsNull(_anchors.widgets) ? CGRectMake(28, CGRectGetMaxY(_anchors.time) + 8, s.width - 56, 72) : _anchors.widgets;
    [self.view insertSubview:[self zone:CGRectIsNull(_anchors.widgets) ? @"Widgets go here, if you add any" : @"Your widgets" rect:widgets] belowSubview:_canvas];
    [self.view insertSubview:[self zone:@"Notifications and the music player can cover this area" rect:CGRectMake(16, s.height * 0.6, s.width - 32, s.height * 0.4 - 190)] belowSubview:_canvas];
    [self reload];
}
- (void)reload {
    _config = [NLConfig configWithValues:NLPreviewValues()];
    [_canvas showConfig:_config anchors:_anchors];
    [_canvas showDate:NSDate.date]; [_canvas showBattery:0.84 charging:NO];
    if (CGRectIsNull([_canvas frameOf:self.selected]) || ![self movable:self.selected]) {
        self.selected = NLElementCount;
        for (int e = 0; e < NLElementCount; e++) if ([self movable:e]) { self.selected = e; break; }
    }
    [self mark];
    // Photos arrive a moment later.
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 400 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{ [self mark]; });
}
- (BOOL)movable:(NLElement)e {
    if (CGRectIsNull([_canvas frameOf:e])) return NO;
    if (e == NLElementTime) return [NLRead(@"customTimeEnabled") boolValue];
    if (e == NLElementDate) return [NLRead(@"customDateEnabled") boolValue];
    return YES;
}
- (NSString *)title:(NLElement)e {
    if (e >= NLElementCount) return @"Nothing to arrange yet";
    return e >= NLElementPhoto1 ? [NSString stringWithFormat:@"Frame %ld", (long)(e - NLElementPhoto1 + 1)] : @[@"Time", @"Date", @"Icon", @"Battery"][e];
}
- (void)mark {
    BOOL any = self.selected < NLElementCount;
    CGRect r = [_canvas frameOf:self.selected];
    _ring.hidden = CGRectIsNull(r); _keys.hidden = !any;
    _name.text = [self title:self.selected];
    if (!any) { _hint.text = @"Turn on Custom Time, Custom Date, a photo, the icon or the battery first."; return; }
    if (CGRectIsNull(r)) return;
    CGPoint o = [_canvas offsetOf:self.selected];
    CGFloat size = [_canvas sizeOf:self.selected];
    NSString *how = self.selected <= NLElementDate ? [NSString stringWithFormat:@"%.0f%%", size * 100] : [NSString stringWithFormat:@"%.0f pt", size];
    _hint.text = [NSString stringWithFormat:@"Size %@   Left/right %+.0f   Up/down %+.0f\nDrag to move, pinch to resize, twist to tilt.", how, o.x, o.y];
    [CATransaction begin]; [CATransaction setDisableActions:YES];
    _ring.frame = CGRectInset(r, -6, -4); _dash.frame = _ring.bounds; _dash.path = [UIBezierPath bezierPathWithRoundedRect:_ring.bounds cornerRadius:12].CGPath;
    [CATransaction commit];
}
- (void)pick:(CGPoint)p {
    NLElement e = [_canvas elementAt:p];
    if (e < NLElementCount && ![self movable:e]) { _hint.text = [NSString stringWithFormat:@"This is Apple's %@. Turn on Custom %@ to move it.", e == NLElementTime ? @"time" : @"date", e == NLElementTime ? @"Time" : @"Date"]; return; }
    if (e < NLElementCount && e != self.selected) { self.selected = e; [self mark]; }
}
- (void)tap:(UITapGestureRecognizer *)g { [self pick:[g locationInView:_canvas]]; }
- (void)pan:(UIPanGestureRecognizer *)g {
    if (g.state == UIGestureRecognizerStateBegan) {
        if (g.numberOfTouches < 2) { CGPoint p = [g locationInView:_canvas], t = [g translationInView:_canvas]; [self pick:CGPointMake(p.x - t.x, p.y - t.y)]; }
        _from = self.selected < NLElementCount ? [_canvas offsetOf:self.selected] : CGPointZero;
    }
    if (self.selected >= NLElementCount) return;
    CGPoint t = [g translationInView:_canvas], to = CGPointMake(_from.x + t.x, _from.y + t.y);
    [_canvas move:self.selected to:to];
    CGRect r = [_canvas frameOf:self.selected];
    CGFloat away = CGRectGetMidX(self.view.bounds) - CGRectGetMidX(r);
    BOOL snap = fabs(away) < 7 && g.state != UIGestureRecognizerStateEnded;
    if (fabs(away) < 7) { [_canvas move:self.selected to:CGPointMake(to.x + away, to.y)]; }
    if (snap && !_snapped) [[UISelectionFeedbackGenerator new] selectionChanged];
    _snapped = snap;
    _guide.hidden = !snap; _guide.frame = CGRectMake(CGRectGetMidX(self.view.bounds) - 0.5, 0, 1, self.view.bounds.size.height);
    [self mark];
    [self saveIfDone:g];
}
- (void)pinch:(UIPinchGestureRecognizer *)g {
    if (self.selected >= NLElementCount) return;
    if (g.state == UIGestureRecognizerStateBegan) _size = [_canvas sizeOf:self.selected];
    [_canvas resize:self.selected to:_size * g.scale];
    [self mark]; [self saveIfDone:g];
}
- (void)turn:(UIRotationGestureRecognizer *)g {
    if (self.selected >= NLElementCount) return;
    if (g.state == UIGestureRecognizerStateBegan) _turn = [_canvas rotationOf:self.selected];
    CGFloat to = remainder(_turn + g.rotation * 180 / M_PI, 360);
    if (fabs(to) < 4) to = 0;   // easy to get straight again
    [_canvas rotate:self.selected to:to];
    [self mark]; [self saveIfDone:g];
}
- (void)saveIfDone:(UIGestureRecognizer *)g { if (g.state == UIGestureRecognizerStateEnded || g.state == UIGestureRecognizerStateCancelled) [self save]; }
- (void)save {
    NLElement e = self.selected;
    if (e >= NLElementCount) return;
    CGPoint o = [_canvas offsetOf:e]; CGFloat size = [_canvas sizeOf:e];   // what is really shown, after Keep On Screen
    [_canvas move:e to:o];
    NLWrite(NLOffsetKey(e, NO), @(round(o.x * 2) / 2)); NLWrite(NLOffsetKey(e, YES), @(round(o.y * 2) / 2));
    switch (e) {
        case NLElementTime: NLWrite(@"timeScale", @(size)); NLWrite(@"timeRotation", @(round([_canvas rotationOf:e]))); break;
        case NLElementDate: NLWrite(@"dateScale", @(size)); NLWrite(@"dateRotation", @(round([_canvas rotationOf:e]))); break;
        case NLElementIcon: NLWrite(@"iconSize", @(size)); NLWrite(@"iconRotation", @(round([_canvas rotationOf:e]))); break;
        case NLElementBattery: NLWrite(@"batterySize", @(size)); NLWrite(@"batteryRotation", @(round([_canvas rotationOf:e]))); break;
        default: {
            NSInteger n = e - NLElementPhoto1 + 1; CGSize s = _config.photos[n - 1].size; NSString *p = [NSString stringWithFormat:@"photoFrame%ld", (long)n];
            NLWrite(n == 1 ? @"photoFrameWidth" : [p stringByAppendingString:@"Width"], @(round(s.width)));
            NLWrite(n == 1 ? @"photoFrameHeight" : [p stringByAppendingString:@"Height"], @(round(s.height)));
            NLWrite([p stringByAppendingString:@"Rotation"], @(round([_canvas rotationOf:e])));
        }
    }
    NLNotify(NLReloadName);
}
- (void)nudge:(UIButton *)b {
    NLElement e = self.selected;
    if (e >= NLElementCount) return;
    CGPoint o = [_canvas offsetOf:e]; CGFloat size = [_canvas sizeOf:e], step = e <= NLElementDate ? 0.02 : 1;
    switch (b.tag) {
        case 1: o.x -= 1; break; case 2: o.y -= 1; break; case 3: o.y += 1; break; case 4: o.x += 1; break;
        case 5: [_canvas resize:e to:size - step]; break; case 6: [_canvas resize:e to:size + step]; break;
        case 7: o.x += CGRectGetMidX(self.view.bounds) - CGRectGetMidX([_canvas frameOf:e]); break;
        case 8: {
            o = CGPointZero; [_canvas rotate:e to:0];
            NSString *key = e == NLElementTime ? @"timeScale" : (e == NLElementDate ? @"dateScale" : (e == NLElementIcon ? @"iconSize" : (e == NLElementBattery ? @"batterySize" : nil)));
            [_canvas resize:e to:key ? [NLDefaults()[key] doubleValue] : 140];
        }
    }
    if (b.tag != 5 && b.tag != 6) [_canvas move:e to:o];
    [self mark]; [self save];
}
- (void)done { [self save]; [NSNotificationCenter.defaultCenter postNotificationName:NLChanged object:nil]; [self dismissViewControllerAnimated:YES completion:nil]; }
@end
