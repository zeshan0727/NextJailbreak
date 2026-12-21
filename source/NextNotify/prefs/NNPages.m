#import "NNPrefs.h"
#import "../NNLicense.h"

#pragma mark - Hub

// Row for one module: icon, name, current setup, on/off switch, and a tap target
// that opens its page.
@interface NNModuleRow : UIControl
- (instancetype)initWithTitle:(NSString *)title symbol:(NSString *)symbol tint:(UIColor *)tint
                          key:(NSString *)key fallback:(BOOL)fallback open:(void (^)(void))open;
@property(nonatomic, copy) NSString *(^summary)(void);
@property(nonatomic, copy) void (^changed)(void);
- (void)refresh;
@end
@implementation NNModuleRow {
    NSString *_key, *_title;
    BOOL _fallback;
    UISwitch *_toggle;
    UILabel *_detail;
}
- (instancetype)initWithTitle:(NSString *)title symbol:(NSString *)symbol tint:(UIColor *)tint
                          key:(NSString *)key fallback:(BOOL)fallback open:(void (^)(void))open {
    if (!(self = [super initWithFrame:CGRectZero])) return nil;
    _key = [key copy]; _title = [title copy]; _fallback = fallback;
    UIImageView *tile = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:symbol
        withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:16 weight:UIImageSymbolWeightSemibold]]];
    tile.contentMode = UIViewContentModeCenter;
    tile.tintColor = UIColor.whiteColor;
    tile.backgroundColor = tint;
    tile.layer.cornerRadius = 8;
    tile.layer.cornerCurve = kCACornerCurveContinuous;
    [tile.widthAnchor constraintEqualToConstant:32].active = YES;
    [tile.heightAnchor constraintEqualToConstant:32].active = YES;
    _detail = NNCaption(@"");
    _detail.numberOfLines = 1;
    UIStackView *text = [[UIStackView alloc] initWithArrangedSubviews:@[NNLabel(title, 17, UIFontWeightRegular), _detail]];
    text.axis = UILayoutConstraintAxisVertical;
    text.spacing = 1;
    _toggle = [UISwitch new];
    _toggle.accessibilityLabel = title;
    [_toggle addTarget:self action:@selector(flipped) forControlEvents:UIControlEventValueChanged];
    [_toggle setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [_toggle setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    UIImageView *chevron = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"chevron.right"
        withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:13 weight:UIImageSymbolWeightSemibold]]];
    chevron.tintColor = UIColor.tertiaryLabelColor;
    [chevron setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [chevron setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    for (UIView *view in @[tile, text, chevron]) view.userInteractionEnabled = NO;
    UIStackView *row = NNRow(@[tile, text, _toggle, chevron]);
    row.spacing = 12;
    row.translatesAutoresizingMaskIntoConstraints = NO;
    [self addSubview:row];
    [NSLayoutConstraint activateConstraints:@[
        [row.leadingAnchor constraintEqualToAnchor:self.leadingAnchor constant:14], [row.trailingAnchor constraintEqualToAnchor:self.trailingAnchor constant:-14],
        [row.topAnchor constraintEqualToAnchor:self.topAnchor constant:10], [row.bottomAnchor constraintEqualToAnchor:self.bottomAnchor constant:-10],
        [self.heightAnchor constraintGreaterThanOrEqualToConstant:64]
    ]];
    [self addAction:[UIAction actionWithHandler:^(__unused UIAction *a) { open(); }] forControlEvents:UIControlEventTouchUpInside];
    return self;
}
// The stack would swallow taps between its views; only the switch keeps its own.
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    UIView *hit = [super hitTest:point withEvent:event];
    if (!hit) return nil;
    return CGRectContainsPoint(CGRectInset(_toggle.bounds, -6, -10), [self convertPoint:point toView:_toggle]) ? _toggle : self;
}
- (void)setHighlighted:(BOOL)highlighted {
    [super setHighlighted:highlighted];
    self.backgroundColor = highlighted ? UIColor.systemFillColor : UIColor.clearColor;
}
- (void)refresh {
    _toggle.on = NNGet(_key, @(_fallback)).boolValue;
    _detail.text = _toggle.on ? (self.summary ? self.summary() : @"On") : @"Off";
}
- (void)flipped { NNSet(_key, @(_toggle.on)); [self refresh]; if (self.changed) self.changed(); }
- (NSArray *)accessibilityCustomActions {
    __weak typeof(self) weak = self;
    return @[[[UIAccessibilityCustomAction alloc] initWithName:[NSString stringWithFormat:@"Open %@ settings", _title] actionHandler:^BOOL(__unused UIAccessibilityCustomAction *a) {
        [weak sendActionsForControlEvents:UIControlEventTouchUpInside]; return YES;
    }]];
}
@end

@interface NNHubController : PSListController
@end
@implementation NNHubController {
    NNPageView *_page;
    NNLivePreview *_preview;
    NSArray<NNModuleRow *> *_modules;
    int _licenseToken;
    BOOL _checking, _shownActive;
    NSString *_shownID;
}
- (id)specifiers {
    // The page is drawn by NNPageView; PSListController only hosts it.
    if (!_specifiers) _specifiers = [NSMutableArray arrayWithObject:[PSSpecifier emptyGroupSpecifier]];
    return _specifiers;
}
- (void)push:(UIViewController *)controller { [self.navigationController pushViewController:controller animated:YES]; }
- (void)viewDidLoad {
    [super viewDidLoad];
    self.navigationItem.title = @"Next Notify";
    self.navigationItem.largeTitleDisplayMode = UINavigationItemLargeTitleDisplayModeNever;
    _page = [[NNPageView alloc] initWithFrame:self.view.bounds];
    _page.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [self.view addSubview:_page];
    // Otherwise the bar watches the empty native table and never gets its background.
    [self setContentScrollView:_page forEdge:NSDirectionalRectEdgeTop];
    __weak typeof(self) weak = self;
    notify_register_dispatch(NNLChangedNotification, &_licenseToken, dispatch_get_main_queue(), ^(__unused int t) { [weak licenseChanged]; });
    notify_post(NNLCheckNotification);
    [self rebuild];
}
- (void)licenseChanged { // redraw only when something on the page is different
    NSString *identifier = NNLDeviceID();
    if (NNLStoredActive() != _shownActive || (identifier != _shownID && ![identifier isEqual:_shownID])) [self rebuild];
}
- (void)dealloc { notify_cancel(_licenseToken); }
- (void)say:(NSString *)title text:(NSString *)text {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title message:text preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}
- (void)buy {
    if (!NNLDeviceID().length) { [self say:@"Device ID not ready" text:@"Respring, then open Settings, Next Notify again."]; return; }
    [UIApplication.sharedApplication openURL:NNLPurchaseURL() options:@{} completionHandler:nil];
}
- (void)checkActivation {
    if (_checking) return;
    _checking = YES;
    __weak typeof(self) weak = self;
    NNLCheck(^(BOOL active, NSError *error) {
        typeof(self) me = weak;
        if (!me) return;
        me->_checking = NO;
        [me rebuild];
        if (error) [me say:@"Couldn't check activation" text:error.localizedDescription];
        else if (active) [me say:@"Next Notify is activated" text:@"Thank you! Everything is unlocked on this iPhone."];
        else [me say:@"Not activated yet" text:@"If you just paid, Next Notify activates automatically once PayPal confirms your payment. This can take a while."];
    });
}
- (void)copyDeviceID {
    NSString *device = NNLDeviceID();
    if (!device.length) { [self say:@"Device ID not ready" text:@"Respring, then open Settings, Next Notify again."]; return; }
    UIPasteboard.generalPasteboard.string = device;
    [self say:@"Device ID copied" text:device];
}
- (void)addActivation:(BOOL)active {
    __weak typeof(self) weak = self;
    NNLinkRow *status = [[NNLinkRow alloc] initWithTitle:@"Status" action:^{ [weak checkActivation]; }];
    status.value = active ? @"Activated" : @"Not activated";
    NNLinkRow *device = [[NNLinkRow alloc] initWithTitle:@"Copy Device ID" action:^{ [weak copyDeviceID]; }];
    NSMutableArray *views = [NSMutableArray new];
    if (!active) {
        UILabel *price = NNLabel(NNLPriceText, 30, UIFontWeightBold), *offer = NNCaption(@"One payment, one iPhone, for life. Unlocks Notify Island, Notify Glow and Floating Icons.");
        UIStackView *text = [[UIStackView alloc] initWithArrangedSubviews:@[price, offer]];
        text.axis = UILayoutConstraintAxisVertical;
        text.spacing = 4;
        [views addObject:NNGroup(@[NNInset(text, UIEdgeInsetsMake(14, 16, 14, 16)), status, device])];
        [views addObject:NNPrimaryButton([NSString stringWithFormat:@"Buy License - %@", NNLPriceText], ^{ [weak buy]; })];
        [views addObject:NNSecondaryButton(@"Check Activation", ^{ [weak checkActivation]; })];
    } else [views addObject:NNGroup(@[status, device])];
    NSString *identifier = NNLDeviceID();
    NSString *line = identifier.length ? [@"Device ID: " stringByAppendingString:identifier] : @"Device ID is not available yet. Respring, then open this page again.";
    if (!active) line = [line stringByAppendingString:@"\n\nPay with PayPal and Next Notify turns on by itself after the payment is confirmed. All settings appear here once this iPhone is activated."];
    [views addObject:NNInset(NNCaption(line), UIEdgeInsetsMake(0, 16, 0, 16))];
    [_page addSection:@"Activation" views:views];
}
- (void)rebuild {
    __weak typeof(self) weak = self;
    for (UIView *view in _page.stack.arrangedSubviews) [view removeFromSuperview];
    _modules = @[];
    BOOL active = _shownActive = NNLStoredActive();
    _shownID = NNLDeviceID();

    // Brand
    UIImageView *icon = [[UIImageView alloc] initWithImage:[UIImage imageNamed:@"brand" inBundle:NNBundle() compatibleWithTraitCollection:nil]];
    [icon.widthAnchor constraintEqualToConstant:58].active = YES;
    [icon.heightAnchor constraintEqualToConstant:58].active = YES;
    UILabel *name = NNLabel(@"Next Notify", 23, UIFontWeightBold), *by = NNLabel(@"BY NEXT JAILBREAK", 11, UIFontWeightBold),
            *version = NNLabel([NSString stringWithFormat:@"Version " NN_VERSION " · " NN_SCHEME " · %@", active ? @"Activated" : @"Not activated"], 12, UIFontWeightMedium);
    name.textColor = UIColor.whiteColor;
    by.textColor = [UIColor colorWithRed:.30 green:.87 blue:.83 alpha:1];
    version.textColor = [UIColor colorWithWhite:.72 alpha:1];
    UIStackView *text = [[UIStackView alloc] initWithArrangedSubviews:@[name, by, version]];
    text.axis = UILayoutConstraintAxisVertical;
    text.spacing = 3;
    UIStackView *brandRow = NNRow(@[icon, text]);
    brandRow.spacing = 14;
    UIView *brand = NNInset(brandRow, UIEdgeInsetsMake(14, 14, 14, 14));
    brand.backgroundColor = [UIColor colorWithRed:.055 green:.085 blue:.115 alpha:1];
    brand.layer.cornerRadius = 18;
    brand.layer.cornerCurve = kCACornerCurveContinuous;
    [_page.stack addArrangedSubview:brand];

    _preview = [NNLivePreview new];
    [_page.stack addArrangedSubview:_preview];

    if (!active) {
        [self addActivation:NO];
        [_page addSection:nil views:@[NNGroup(@[[[NNLinkRow alloc] initWithTitle:@"nextjailbreak.com" action:^{
            [UIApplication.sharedApplication openURL:[NSURL URLWithString:@"https://nextjailbreak.com/next-notify-tweak/"] options:@{} completionHandler:nil];
        }]])]];
        [_preview refresh];
        return;
    }

    // Modules
    NNModuleRow *island = [[NNModuleRow alloc] initWithTitle:@"Notify Island" symbol:@"capsule.fill" tint:[UIColor colorWithWhite:.25 alpha:1]
        key:@"NotificationIslandEnabled" fallback:YES open:^{ [weak push:[NNIslandController new]]; }];
    island.summary = ^{
        NSArray *shapes = @[@"Classic", @"Fluid", @"Capsule", @"Floating", @"Full Cover"], *looks = @[@"Black", @"Dark", @"Light", @"Glass"];
        return [NSString stringWithFormat:@"%@ shape, %@, %@ sec", shapes[MAX(0, MIN(4, NNGet(@"NotificationIslandShapeStyle", @1).integerValue))],
            looks[MAX(0, MIN(3, NNGet(@"NotificationIslandAppearanceMode", @0).integerValue))],
            @(NNGet(@"NotificationIslandDismissTime", NNGet(@"NotificationIslandDuration", @6)).integerValue)];
    };
    NNModuleRow *glow = [[NNModuleRow alloc] initWithTitle:@"Notify Glow" symbol:@"circle.circle" tint:[UIColor colorWithRed:.91 green:.22 blue:.43 alpha:1]
        key:@"NotificationGlowEnabled" fallback:YES open:^{ [weak push:[NNGlowController new]]; }];
    glow.summary = ^{
        return [NSString stringWithFormat:@"%@ effect, %@, %g sec", NNEffectNames()[MAX(0, MIN(14, NNGet(@"NotificationGlowStyle", @0).integerValue))],
            NNGet(@"NotificationGlowColorMode", @0).integerValue ? @"custom hue" : @"app color",
            round(NNGet(@"NotificationGlowDuration", @3).doubleValue * 10) / 10];
    };
    NNModuleRow *floating = [[NNModuleRow alloc] initWithTitle:@"Floating Icons" symbol:@"app.badge" tint:[UIColor colorWithRed:.18 green:.44 blue:.86 alpha:1]
        key:@"NotificationGlowFloatingEnabled" fallback:NO open:^{ [weak push:[NNFloatingController new]]; }];
    floating.summary = ^{
        return [NSString stringWithFormat:@"%@, %@", NNGet(@"NotificationGlowFloatingMotionMode", @0).integerValue ? @"Continuous drift" : @"Sensor only",
            NNGet(@"NotificationGlowFloatingAllApps", @NO).boolValue ? @"all apps" : @"selected apps"];
    };
    _modules = @[island, glow, floating];
    for (NNModuleRow *row in _modules) row.changed = ^{ [weak refresh]; };
    [_page addSection:@"Modules" views:@[NNGroup(_modules)]];

    NNSwitchRow *follow = [[NNSwitchRow alloc] initWithTitle:@"Glow follows the island card" key:@"NextNotifyGlowFollowsCard" fallback:YES];
    follow.changed = ^{ [weak refresh]; };
    [_page addSection:@"Working together" views:@[NNGroup(@[follow]),
        NNInset(NNCaption(@"The glow traces the card's own shape and size. With Notify Island off, it goes back to the camera cutout."), UIEdgeInsetsMake(0, 16, 0, 16))]];

    [_page.stack addArrangedSubview:NNPrimaryButton(@"Send test notification", ^{ NNPost(@"com.nextsolution.unlockvibrate/test-dynamic-island-suite"); })];
    [_page addSection:@"Tools" views:@[NNGroup(@[
        [[NNLinkRow alloc] initWithTitle:@"Testing Studio" action:^{ [weak push:NNGlowPage(@"Testing")]; }],
        [[NNLinkRow alloc] initWithTitle:@"Advanced & Recovery" action:^{ [weak push:NNGlowPage(@"Recovery")]; }],
        [[NNLinkRow alloc] initWithTitle:@"nextjailbreak.com" action:^{
            NSURL *url = [NSURL URLWithString:@"https://nextjailbreak.com/next-notify-tweak/"];
            [UIApplication.sharedApplication openURL:url options:@{} completionHandler:nil];
        }]
    ])]];
    [self addActivation:YES];
    [self refresh];
}
- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    // Keep the page above the empty native table, whatever order it was added in.
    if (self.view.subviews.lastObject != _page) [self.view bringSubviewToFront:_page];
}
- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [_page refreshRows];
    [self refresh];
}
- (void)refresh {
    for (NNModuleRow *row in _modules) [row refresh];
    [_preview refresh];
}
@end

#pragma mark - Notify Island

static UIImage *NNShapeIcon(NSInteger shape) {
    return [[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(46, 26)] imageWithActions:^(__unused UIGraphicsImageRendererContext *c) {
        [UIColor.labelColor setFill];
        UIBezierPath *p;
        if (shape == 0) {
            p = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(0, 9, 46, 17) cornerRadius:4];
            [p appendPath:[UIBezierPath bezierPathWithRoundedRect:CGRectMake(15, 0, 16, 14) cornerRadius:2.5]];
        } else if (shape == 1) {
            p = [UIBezierPath bezierPath];
            [p moveToPoint:CGPointMake(16, 0)]; [p addLineToPoint:CGPointMake(30, 0)];
            [p addCurveToPoint:CGPointMake(40, 8) controlPoint1:CGPointMake(33, 0) controlPoint2:CGPointMake(32, 8)];
            [p addCurveToPoint:CGPointMake(46, 14) controlPoint1:CGPointMake(44, 8) controlPoint2:CGPointMake(46, 11)];
            [p addLineToPoint:CGPointMake(46, 20)];
            [p addQuadCurveToPoint:CGPointMake(40, 26) controlPoint:CGPointMake(46, 26)];
            [p addLineToPoint:CGPointMake(6, 26)];
            [p addQuadCurveToPoint:CGPointMake(0, 20) controlPoint:CGPointMake(0, 26)];
            [p addLineToPoint:CGPointMake(0, 14)];
            [p addCurveToPoint:CGPointMake(6, 8) controlPoint1:CGPointMake(0, 11) controlPoint2:CGPointMake(2, 8)];
            [p addCurveToPoint:CGPointMake(16, 0) controlPoint1:CGPointMake(14, 8) controlPoint2:CGPointMake(13, 0)];
            [p closePath];
        } else if (shape == 2) p = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(0, 5, 46, 18) cornerRadius:9];
        else if (shape == 3) p = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(3, 5, 40, 18) cornerRadius:5];
        else p = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(0, 0, 46, 26) cornerRadius:6];
        [p fill];
    }];
}

@implementation NNIslandController {
    NNPhonePreview *_preview;
    UISlider *_position;
    UILabel *_positionText;
    NSArray<NNChoice *> *_places, *_shapes, *_looks;
}
- (void)build {
    self.title = @"Notify Island";
    __weak typeof(self) weak = self;
    [self.page.stack addArrangedSubview:NNGroup(@[[[NNSwitchRow alloc] initWithTitle:@"Enable Notify Island" key:@"NotificationIslandEnabled" fallback:YES]])];

    _preview = [NNPhonePreview new];
    _position = [UISlider new];
    _position.accessibilityLabel = @"Vertical position";
    [_position addTarget:self action:@selector(positionMoved) forControlEvents:UIControlEventValueChanged];
    [_position addTarget:self action:@selector(positionSaved) forControlEvents:UIControlEventTouchUpInside | UIControlEventTouchUpOutside | UIControlEventTouchCancel];
    _positionText = NNCaption(@"");
    _positionText.textAlignment = NSTextAlignmentRight;
    [_positionText.widthAnchor constraintEqualToConstant:52].active = YES;
    UILabel *positionName = NNLabel(@"Vertical position", 14, UIFontWeightRegular);
    [positionName.widthAnchor constraintEqualToConstant:112].active = YES;
    NSMutableArray *places = [NSMutableArray new], *shapes = [NSMutableArray new], *looks = [NSMutableArray new];
    [@[@"Island", @"Middle", @"Bottom"] enumerateObjectsUsingBlock:^(NSString *title, NSUInteger i, __unused BOOL *stop) {
        [places addObject:[NNChoice choice:title image:nil height:44 action:^{ [weak placeAt:i * .5]; }]];
    }];
    [@[@"Classic", @"Fluid", @"Capsule", @"Floating", @"Full Cover"] enumerateObjectsUsingBlock:^(NSString *title, NSUInteger i, __unused BOOL *stop) {
        [shapes addObject:[NNChoice choice:title image:NNShapeIcon(i) height:74 action:^{
            NNSet(@"NotificationIslandShapeStyle", @(i));
            if (i == 4) [weak placeAt:0]; // Full Cover belongs at the island
            [weak refresh];
        }]];
    }];
    _places = places; _shapes = shapes;
    [self.page addSection:@"Position and shape" views:@[_preview, NNRow(@[positionName, _position, _positionText]), NNColumns(places), NNColumns(shapes)]];

    [@[@"Black", @"Dark", @"Light", @"Glass"] enumerateObjectsUsingBlock:^(NSString *title, NSUInteger i, __unused BOOL *stop) {
        NNChoice *choice = [NNChoice choice:title image:nil height:44 action:^{ NNSet(@"NotificationIslandAppearanceMode", @(i)); [weak refresh]; }];
        UIButtonConfiguration *look = choice.configuration;
        look.attributedTitle = [[NSAttributedString alloc] initWithString:title attributes:@{
            NSFontAttributeName: [UIFont systemFontOfSize:13 weight:UIFontWeightSemibold],
            NSForegroundColorAttributeName: i == 2 ? UIColor.blackColor : UIColor.whiteColor }];
        choice.configuration = look;
        choice.backgroundColor = NNCardColor(i);
        [looks addObject:choice];
    }];
    _looks = looks;
    NNSliderRow *(^row)(NSString *, NSString *, NSNumber *, float, float, NNSliderFormat) =
        ^(NSString *title, NSString *key, NSNumber *fallback, float min, float max, NNSliderFormat format) {
            return [[NNSliderRow alloc] initWithTitle:title key:key fallback:fallback min:min max:max format:format suffix:nil];
        };
    [self.page addSection:@"Appearance" views:@[NNColumns(looks), NNGroup(@[
        row(@"Blur", @"NotificationIslandBlurStrength", @.55, .20, 1, NNSliderPercent),
        row(@"Opacity", @"NotificationIslandBackgroundOpacity", @.98, .55, 1, NNSliderPercent),
        row(@"Corner rounding", @"NotificationIslandCornerRadius", @32, 16, 40, NNSliderInteger),
        row(@"Side offset", @"NotificationIslandHorizontalOffset", @0, -140, 140, NNSliderInteger)
    ])]];
    [self.page addSection:@"Compact view" views:@[NNGroup(@[
        row(@"Width", @"NotificationIslandCompactWidth", @330, 190, 425, NNSliderInteger),
        row(@"Height", @"NotificationIslandCompactHeight", @68, 58, 110, NNSliderInteger),
        row(@"Content text", @"NotificationIslandCompactTextScale", NNGet(@"NotificationIslandTextScale", @1), .75, 1.50, NNSliderPercent)
    ])]];
    [self.page addSection:@"Expanded view" views:@[NNGroup(@[
        row(@"Width", @"NotificationIslandExpandedWidth", @405, 190, 425, NNSliderInteger),
        row(@"Height", @"NotificationIslandExpandedHeight", @150, 125, 240, NNSliderInteger),
        row(@"Text size", @"NotificationIslandTextScale", @1, .8, 1.35, NNSliderPercent)
    ])]];
    [self.page addSection:@"Behavior" views:@[NNGroup(@[
        [[NNSliderRow alloc] initWithTitle:@"Display duration" key:@"NotificationIslandDismissTime" fallback:NNGet(@"NotificationIslandDuration", @6)
            min:2 max:30 format:NNSliderInteger suffix:@" sec"],
        [[NNSwitchRow alloc] initWithTitle:@"Island animation" key:@"NotificationIslandAnimationEnabled" fallback:YES],
        [[NNSwitchRow alloc] initWithTitle:@"App notification actions" key:@"NotificationIslandNativeActions" fallback:YES],
        [[NNSwitchRow alloc] initWithTitle:@"Replace stock banner" key:@"NotificationIslandReplaceStockBanner" fallback:YES],
        [[NNSwitchRow alloc] initWithTitle:@"Landscape support" key:@"NotificationIslandLandscapeEnabled" fallback:YES]
    ]), NNInset(NNCaption(@"Hold or tap to expand, double-tap to dismiss, swipe down on the compact card to dismiss. Dismissing the card never clears the notification from history, and content stays hidden while locked."), UIEdgeInsetsMake(0, 16, 0, 16))]];
    [self.page.stack addArrangedSubview:NNPrimaryButton(@"Send test notification", ^{ NNPost(@"com.nextsolution.unlockvibrate/test-dynamic-island-suite"); })];
}
- (void)refresh {
    _position.value = MAX(0, MIN(1, NNGet(@"NotificationIslandVerticalPosition", @0).floatValue));
    _preview.shape = MAX(0, MIN(4, NNGet(@"NotificationIslandShapeStyle", @1).integerValue));
    _preview.mode = MAX(0, MIN(3, NNGet(@"NotificationIslandAppearanceMode", @0).integerValue));
    [_shapes enumerateObjectsUsingBlock:^(NNChoice *c, NSUInteger i, __unused BOOL *stop) { c.chosen = (NSInteger)i == self->_preview.shape; }];
    [_looks enumerateObjectsUsingBlock:^(NNChoice *c, NSUInteger i, __unused BOOL *stop) { c.chosen = (NSInteger)i == self->_preview.mode; }];
    [self showPosition];
}
- (void)showPosition {
    float v = _position.value;
    _preview.position = v;
    _positionText.text = v < .01 ? @"Island" : v > .99 ? @"Bottom" : fabsf(v - .5f) < .01 ? @"Middle" : [NSString stringWithFormat:@"%.0f%%", v * 100];
    [_places enumerateObjectsUsingBlock:^(NNChoice *c, NSUInteger i, __unused BOOL *stop) { c.chosen = fabs(v - i * .5) < .01; }];
}
- (void)positionMoved { [self showPosition]; if (!_position.tracking) [self positionSaved]; }
- (void)positionSaved { NNSet(@"NotificationIslandVerticalPosition", @(_position.value)); }
- (void)placeAt:(float)value { [_position setValue:value animated:YES]; [self showPosition]; [self positionSaved]; }
@end

#pragma mark - Notify Glow

@implementation NNGlowController {
    NSArray<NNChoice *> *_effects;
    UILabel *_current;
    NNLinkRow *_locked, *_motion, *_colors, *_timing, *_fire, *_icon;
}
- (void)build {
    self.title = @"Notify Glow";
    __weak typeof(self) weak = self;
    [self.page.stack addArrangedSubview:NNGroup(@[[[NNSwitchRow alloc] initWithTitle:@"Enable Notify Glow" key:@"NotificationGlowEnabled" fallback:YES]])];

    NSMutableArray *effects = [NSMutableArray new], *rows = [NSMutableArray new];
    [NNEffectNames() enumerateObjectsUsingBlock:^(NSString *title, NSUInteger i, __unused BOOL *stop) {
        [effects addObject:[NNChoice choice:title image:NNEffectThumbnail(i, NNGlowColor()) height:92 action:^{
            NNSet(@"NotificationGlowStyle", @(i));
            [weak refresh];
        }]];
    }];
    _effects = effects;
    for (NSUInteger i = 0; i < effects.count; i += 3) [rows addObject:NNColumns([effects subarrayWithRange:NSMakeRange(i, MIN(3, effects.count - i))])];
    UIStackView *grid = [[UIStackView alloc] initWithArrangedSubviews:rows];
    grid.axis = UILayoutConstraintAxisVertical;
    grid.spacing = 8;
    [self.page addSection:@"Unlocked effect" views:@[grid]];

    NNLinkRow *(^link)(NSString *, NSString *) = ^(NSString *title, NSString *page) {
        return [[NNLinkRow alloc] initWithTitle:title action:^{ [weak.navigationController pushViewController:NNGlowPage(page) animated:YES]; }];
    };
    _motion = link(@"Motion", @"Motion");
    _locked = link(@"Locked effect", @"Locked");
    _colors = link(@"Colors & Lighting", @"Lighting");
    _timing = link(@"Timing & Behavior", @"Timing");
    _fire = link(@"Burning Effects", @"Fire");
    _icon = link(@"Notification Icon", @"Icon");
    [self.page.stack addArrangedSubview:NNGroup(@[_motion, _locked, _colors, _timing, _fire, _icon, link(@"Screen & Applications", @"Apps")])];
    [self.page.stack addArrangedSubview:NNPrimaryButton(@"Preview selected effect", ^{ NNPost(@"com.nextsolution.notifyglow/test-selected"); })];
}
- (void)refresh {
    NSInteger style = NNGet(@"NotificationGlowStyle", @0).integerValue;
    UIColor *color = NNGlowColor();
    [_effects enumerateObjectsUsingBlock:^(NNChoice *c, NSUInteger i, __unused BOOL *stop) {
        c.chosen = (NSInteger)i == style;
        UIButtonConfiguration *look = c.configuration;
        look.image = NNEffectThumbnail(i, color);
        c.configuration = look;
    }];
    NSMutableArray *motion = [NSMutableArray new];
    for (NSArray *m in @[@[@"NotificationGlowPulse", @"Pulse", @YES], @[@"NotificationGlowRipple", @"Ripple", @YES], @[@"NotificationGlowEdgeChase", @"Chase", @YES]])
        if (NNGet(m[0], m[2]).boolValue) [motion addObject:m[1]];
    _motion.value = motion.count ? [motion componentsJoinedByString:@", "] : @"Off";
    // Stored values of the locked list differ from the unlocked one for 0-3.
    NSInteger locked = NNGet(@"NotificationGlowLockStyle", @0).integerValue;
    NSArray *first = @[@"Dot", @"Edges", @"Icon", @"Burning"];
    _locked.value = !NNGet(@"NotificationGlowLockEnabled", @YES).boolValue ? @"Off" : (locked >= 0 && locked < 4) ? first[locked] : NNEffectNames()[MAX(0, MIN(14, locked))];
    _colors.value = NNGet(@"NotificationGlowColorMode", @0).integerValue ? @"Custom hue" : @"App color";
    _timing.value = [NSString stringWithFormat:@"%g sec", round(NNGet(@"NotificationGlowDuration", @3).doubleValue * 10) / 10];
    _fire.value = @[@"Classic fire", @"Photo + fire", @"Photo + tint"][MAX(0, MIN(2, NNGet(@"NotificationGlowFireMode", @0).integerValue))];
    _icon.value = !NNGet(@"NotificationGlowShowIcon", @YES).boolValue ? @"Off" : @[@"App icon", @"SF Symbol", @"Custom photo"][MAX(0, MIN(2, NNGet(@"NotificationGlowIconMode", @0).integerValue))];
}
@end

#pragma mark - Floating Icons

@implementation NNFloatingController { UISegmentedControl *_mode; }
- (UIView *)illustration {
    UIView *view = [UIView new];
    view.backgroundColor = [UIColor colorWithRed:.106 green:.184 blue:.322 alpha:1];
    view.layer.cornerRadius = 18;
    view.layer.cornerCurve = kCACornerCurveContinuous;
    view.clipsToBounds = YES;
    [view.heightAnchor constraintEqualToConstant:150].active = YES;
    view.isAccessibilityElement = YES;
    view.accessibilityLabel = @"Floating icons: app icons and medicine pills drift around the screen";
    NSArray *items = @[@[@"message.fill", UIColor.systemGreenColor, @-.27, @-10, @-10], @[@"envelope.fill", UIColor.systemBlueColor, @.02, @22, @8], @[@"pills.fill", UIColor.systemOrangeColor, @.29, @-14, @-14]];
    BOOL still = UIAccessibilityIsReduceMotionEnabled();
    for (NSArray *item in items) {
        UIImageView *icon = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:item[0]
            withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:24 weight:UIImageSymbolWeightRegular]]];
        icon.tintColor = UIColor.whiteColor;
        icon.contentMode = UIViewContentModeCenter;
        icon.backgroundColor = item[1];
        icon.layer.cornerRadius = 13;
        icon.layer.cornerCurve = kCACornerCurveContinuous;
        icon.layer.shadowColor = [item[1] CGColor];
        icon.layer.shadowOpacity = .8;
        icon.layer.shadowRadius = 12;
        icon.layer.shadowOffset = CGSizeZero;
        icon.transform = CGAffineTransformMakeRotation([item[4] doubleValue] * M_PI / 180);
        icon.translatesAutoresizingMaskIntoConstraints = NO;
        [view addSubview:icon];
        [NSLayoutConstraint activateConstraints:@[
            [icon.widthAnchor constraintEqualToConstant:54], [icon.heightAnchor constraintEqualToConstant:54],
            [NSLayoutConstraint constraintWithItem:icon attribute:NSLayoutAttributeCenterX relatedBy:NSLayoutRelationEqual toItem:view attribute:NSLayoutAttributeCenterX multiplier:1 + 2 * [item[2] doubleValue] constant:0],
            [icon.centerYAnchor constraintEqualToAnchor:view.centerYAnchor constant:[item[3] doubleValue]]
        ]];
        if (still) continue;
        CABasicAnimation *drift = [CABasicAnimation animationWithKeyPath:@"transform.translation.y"];
        drift.fromValue = @-7; drift.toValue = @7;
        drift.duration = 1.9 + .35 * [items indexOfObject:item];
        drift.autoreverses = YES; drift.repeatCount = HUGE_VALF; drift.additive = YES;
        drift.removedOnCompletion = NO;
        drift.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
        [icon.layer addAnimation:drift forKey:@"nn.drift"];
    }
    return view;
}
- (void)build {
    self.title = @"Floating Icons";
    __weak typeof(self) weak = self;
    [self.page.stack addArrangedSubview:[self illustration]];
    _mode = [[UISegmentedControl alloc] initWithItems:@[@"Sensor only", @"Continuous drift"]];
    _mode.accessibilityLabel = @"Motion mode";
    [_mode addTarget:self action:@selector(modeChanged) forControlEvents:UIControlEventValueChanged];
    [self.page.stack addArrangedSubview:NNGroup(@[
        [[NNSwitchRow alloc] initWithTitle:@"Floating mode" key:@"NotificationGlowFloatingEnabled" fallback:NO],
        [[NNSwitchRow alloc] initWithTitle:@"MedTrack medicine pills" key:@"NotificationGlowFloatingMedicinePills" fallback:NO],
        [[NNSwitchRow alloc] initWithTitle:@"All apps" key:@"NotificationGlowFloatingAllApps" fallback:NO],
        [[NNLinkRow alloc] initWithTitle:@"Select floating apps" action:^{ [weak.navigationController pushViewController:NNFloatingAppsPicker() animated:YES]; }]
    ])];
    [self.page addSection:@"Motion mode" views:@[_mode]];
    NNSliderRow *(^row)(NSString *, NSString *, NSNumber *, float, float) = ^(NSString *title, NSString *key, NSNumber *fallback, float min, float max) {
        return [[NNSliderRow alloc] initWithTitle:title key:key fallback:fallback min:min max:max format:NNSliderDecimal suffix:nil];
    };
    [self.page addSection:@"Size and motion" views:@[NNGroup(@[
        [[NNSliderRow alloc] initWithTitle:@"Icon size" key:@"NotificationGlowFloatingSize" fallback:@52 min:28 max:84 format:NNSliderInteger suffix:@" pt"],
        row(@"Sensitivity", @"NotificationGlowFloatingSensitivity", @1, .2, 2),
        row(@"Bounce", @"NotificationGlowFloatingBounce", @.72, .05, .98),
        row(@"Glow", @"NotificationGlowFloatingGlow", @.65, 0, 1),
        row(@"Speed", @"NotificationGlowFloatingSpeed", @1, .25, 2),
        row(@"Smoothness", @"NotificationGlowFloatingSmoothness", @.65, 0, 1),
        row(@"Rotation", @"NotificationGlowFloatingRotation", @.75, 0, 1.5)
    ]), NNInset(NNCaption(@"One floating engine for app notifications and MedTrack medicines. Medicine pills use each medicine's saved appearance, and the settings above apply to both."), UIEdgeInsetsMake(0, 16, 0, 16))]];
    [self.page.stack addArrangedSubview:NNColumns(@[
        NNPrimaryButton(@"Test icons", ^{ NNPost(@"com.nextsolution.notifyglow/test-floating"); }),
        NNSecondaryButton(@"Stop preview", ^{ NNPost(@"com.nextsolution.notifyglow/stop-floating"); })
    ])];
}
- (void)refresh { _mode.selectedSegmentIndex = NNGet(@"NotificationGlowFloatingMotionMode", @0).integerValue ? 1 : 0; }
- (void)modeChanged { NNSet(@"NotificationGlowFloatingMotionMode", @(_mode.selectedSegmentIndex)); }
@end
