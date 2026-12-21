#import "NNPrefs.h"

static CFStringRef const NNDomain = CFSTR("com.nextsolution.unlockvibrate");

NSNumber *NNGet(NSString *key, NSNumber *fallback) {
    CFPreferencesAppSynchronize(NNDomain);
    id value = CFBridgingRelease(CFPreferencesCopyAppValue((__bridge CFStringRef)key, NNDomain));
    return [value isKindOfClass:NSNumber.class] ? value : fallback;
}
void NNPost(NSString *name) {
    CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(), (__bridge CFStringRef)name, NULL, NULL, true);
}
void NNSet(NSString *key, NSNumber *value) {
    CFPreferencesSetAppValue((__bridge CFStringRef)key, (__bridge CFPropertyListRef)value, NNDomain);
    CFPreferencesAppSynchronize(NNDomain);
    NNPost(@"com.nextsolution.unlockvibrate/preferences.changed");
}
NSBundle *NNBundle(void) { return [NSBundle bundleForClass:NNPageView.class]; }

UILabel *NNLabel(NSString *text, CGFloat size, UIFontWeight weight) {
    UILabel *label = [UILabel new];
    label.text = text;
    label.font = [UIFont systemFontOfSize:size weight:weight];
    label.textColor = UIColor.labelColor;
    label.numberOfLines = 0;
    return label;
}
UILabel *NNCaption(NSString *text) {
    UILabel *label = NNLabel(text, 13, UIFontWeightRegular);
    label.textColor = UIColor.secondaryLabelColor;
    return label;
}
UIStackView *NNRow(NSArray<UIView *> *views) {
    UIStackView *row = [[UIStackView alloc] initWithArrangedSubviews:views];
    row.axis = UILayoutConstraintAxisHorizontal;
    row.alignment = UIStackViewAlignmentCenter;
    row.spacing = 10;
    return row;
}
UIStackView *NNColumns(NSArray<UIView *> *views) {
    UIStackView *row = NNRow(views);
    row.spacing = 8;
    row.distribution = UIStackViewDistributionFillEqually;
    row.alignment = UIStackViewAlignmentFill;
    return row;
}
UIView *NNInset(UIView *view, UIEdgeInsets insets) {
    UIView *box = [UIView new];
    view.translatesAutoresizingMaskIntoConstraints = NO;
    [box addSubview:view];
    [NSLayoutConstraint activateConstraints:@[
        [view.topAnchor constraintEqualToAnchor:box.topAnchor constant:insets.top],
        [view.bottomAnchor constraintEqualToAnchor:box.bottomAnchor constant:-insets.bottom],
        [view.leadingAnchor constraintEqualToAnchor:box.leadingAnchor constant:insets.left],
        [view.trailingAnchor constraintEqualToAnchor:box.trailingAnchor constant:-insets.right]
    ]];
    return box;
}
UIView *NNGroup(NSArray<UIView *> *rows) {
    UIStackView *stack = [UIStackView new];
    stack.axis = UILayoutConstraintAxisVertical;
    for (UIView *row in rows) {
        if (row != rows.firstObject) {
            UIView *line = [UIView new];
            line.backgroundColor = UIColor.separatorColor;
            [line.heightAnchor constraintEqualToConstant:1.0 / UIScreen.mainScreen.scale].active = YES;
            [stack addArrangedSubview:NNInset(line, UIEdgeInsetsMake(0, 16, 0, 0))];
        }
        [stack addArrangedSubview:row];
    }
    UIView *card = NNInset(stack, UIEdgeInsetsZero);
    card.backgroundColor = UIColor.secondarySystemGroupedBackgroundColor;
    card.layer.cornerRadius = 14;
    card.layer.cornerCurve = kCACornerCurveContinuous;
    card.clipsToBounds = YES;
    return card;
}

static UIButton *NNWideButton(NSString *title, UIColor *fill, UIColor *text, void (^action)(void)) {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
    [button setTitle:title forState:UIControlStateNormal];
    [button setTitleColor:text forState:UIControlStateNormal];
    button.titleLabel.font = [UIFont systemFontOfSize:17 weight:UIFontWeightSemibold];
    button.backgroundColor = fill;
    button.layer.cornerRadius = 14;
    button.layer.cornerCurve = kCACornerCurveContinuous;
    [button.heightAnchor constraintEqualToConstant:50].active = YES;
    [button addAction:[UIAction actionWithHandler:^(__unused UIAction *a) { action(); }] forControlEvents:UIControlEventTouchUpInside];
    return button;
}
UIButton *NNPrimaryButton(NSString *title, void (^action)(void)) {
    return NNWideButton(title, UIColor.systemBlueColor, UIColor.whiteColor, action);
}
UIButton *NNSecondaryButton(NSString *title, void (^action)(void)) {
    return NNWideButton(title, UIColor.tertiarySystemFillColor, UIColor.labelColor, action);
}

#pragma mark - Slider row

@implementation NNSliderRow {
    NSString *_key, *_suffix;
    NSNumber *_fallback;
    NNSliderFormat _format;
    UISlider *_slider;
    UILabel *_value;
}
- (instancetype)initWithTitle:(NSString *)title key:(NSString *)key fallback:(NSNumber *)fallback
                          min:(float)min max:(float)max format:(NNSliderFormat)format suffix:(NSString *)suffix {
    if (!(self = [super initWithFrame:CGRectZero])) return nil;
    _key = [key copy]; _fallback = fallback; _format = format; _suffix = [suffix copy] ?: @"";
    UILabel *name = NNLabel(title, 14, UIFontWeightRegular);
    name.numberOfLines = 1;
    name.adjustsFontSizeToFitWidth = YES;
    name.minimumScaleFactor = 0.8;
    [name.widthAnchor constraintEqualToConstant:112].active = YES;
    _slider = [UISlider new];
    _slider.minimumValue = min;
    _slider.maximumValue = max;
    _slider.accessibilityLabel = title;
    [_slider addTarget:self action:@selector(moved) forControlEvents:UIControlEventValueChanged];
    [_slider addTarget:self action:@selector(commit) forControlEvents:UIControlEventTouchUpInside | UIControlEventTouchUpOutside | UIControlEventTouchCancel];
    _value = NNLabel(@"", 12, UIFontWeightRegular);
    _value.textColor = UIColor.secondaryLabelColor;
    _value.textAlignment = NSTextAlignmentRight;
    [_value.widthAnchor constraintEqualToConstant:46].active = YES;
    UIView *row = NNInset(NNRow(@[name, _slider, _value]), UIEdgeInsetsMake(0, 14, 0, 14));
    row.translatesAutoresizingMaskIntoConstraints = NO;
    [self addSubview:row];
    [NSLayoutConstraint activateConstraints:@[
        [row.leadingAnchor constraintEqualToAnchor:self.leadingAnchor], [row.trailingAnchor constraintEqualToAnchor:self.trailingAnchor],
        [row.topAnchor constraintEqualToAnchor:self.topAnchor], [row.bottomAnchor constraintEqualToAnchor:self.bottomAnchor],
        [self.heightAnchor constraintGreaterThanOrEqualToConstant:44]
    ]];
    [self refresh];
    return self;
}
- (void)show {
    float v = _slider.value;
    NSString *text = _format == NNSliderPercent ? [NSString stringWithFormat:@"%.0f%%", v * 100]
        : _format == NNSliderDecimal ? [NSString stringWithFormat:@"%.2f", v] : [NSString stringWithFormat:@"%.0f", v];
    _value.text = [text stringByAppendingString:_suffix];
}
- (void)refresh { _slider.value = NNGet(_key, _fallback).floatValue; [self show]; }
- (void)moved { [self show]; if (!_slider.tracking) [self commit]; }
- (void)commit {
    float v = _slider.value;
    NNSet(_key, _format == NNSliderInteger ? @((NSInteger)lroundf(v)) : @(roundf(v * 100) / 100));
    if (self.changed) self.changed();
}
@end

#pragma mark - Switch row

@implementation NNSwitchRow {
    NSString *_key;
    BOOL _fallback;
    UISwitch *_toggle;
}
- (instancetype)initWithTitle:(NSString *)title key:(NSString *)key fallback:(BOOL)fallback {
    if (!(self = [super initWithFrame:CGRectZero])) return nil;
    _key = [key copy]; _fallback = fallback;
    _toggle = [UISwitch new];
    _toggle.accessibilityLabel = title;
    [_toggle addTarget:self action:@selector(flipped) forControlEvents:UIControlEventValueChanged];
    [_toggle setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [_toggle setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    UIView *row = NNInset(NNRow(@[NNLabel(title, 17, UIFontWeightRegular), _toggle]), UIEdgeInsetsMake(6, 16, 6, 14));
    row.translatesAutoresizingMaskIntoConstraints = NO;
    [self addSubview:row];
    [NSLayoutConstraint activateConstraints:@[
        [row.leadingAnchor constraintEqualToAnchor:self.leadingAnchor], [row.trailingAnchor constraintEqualToAnchor:self.trailingAnchor],
        [row.topAnchor constraintEqualToAnchor:self.topAnchor], [row.bottomAnchor constraintEqualToAnchor:self.bottomAnchor],
        [self.heightAnchor constraintGreaterThanOrEqualToConstant:50]
    ]];
    [self refresh];
    return self;
}
- (void)refresh { _toggle.on = NNGet(_key, @(_fallback)).boolValue; }
- (void)flipped { NNSet(_key, @(_toggle.on)); if (self.changed) self.changed(); }
@end

#pragma mark - Link row

@implementation NNLinkRow { UILabel *_value; }
- (instancetype)initWithTitle:(NSString *)title action:(void (^)(void))action {
    if (!(self = [super initWithFrame:CGRectZero])) return nil;
    UILabel *name = NNLabel(title, 17, UIFontWeightRegular);
    [name setContentHuggingPriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];
    _value = NNLabel(@"", 14, UIFontWeightRegular);
    _value.textColor = UIColor.secondaryLabelColor;
    _value.numberOfLines = 1;
    _value.textAlignment = NSTextAlignmentRight;
    UIImageView *chevron = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"chevron.right"
        withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:13 weight:UIImageSymbolWeightSemibold]]];
    chevron.tintColor = UIColor.tertiaryLabelColor;
    [chevron setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [chevron setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    UIView *row = NNInset(NNRow(@[name, _value, chevron]), UIEdgeInsetsMake(6, 16, 6, 14));
    row.userInteractionEnabled = NO;
    row.translatesAutoresizingMaskIntoConstraints = NO;
    [self addSubview:row];
    [NSLayoutConstraint activateConstraints:@[
        [row.leadingAnchor constraintEqualToAnchor:self.leadingAnchor], [row.trailingAnchor constraintEqualToAnchor:self.trailingAnchor],
        [row.topAnchor constraintEqualToAnchor:self.topAnchor], [row.bottomAnchor constraintEqualToAnchor:self.bottomAnchor],
        [self.heightAnchor constraintGreaterThanOrEqualToConstant:48]
    ]];
    self.isAccessibilityElement = YES;
    self.accessibilityLabel = title;
    self.accessibilityTraits = UIAccessibilityTraitButton;
    [self addAction:[UIAction actionWithHandler:^(__unused UIAction *a) { action(); }] forControlEvents:UIControlEventTouchUpInside];
    return self;
}
- (NSString *)value { return _value.text; }
- (void)setValue:(NSString *)value { _value.text = value; self.accessibilityValue = value; }
- (void)setHighlighted:(BOOL)highlighted {
    [super setHighlighted:highlighted];
    self.backgroundColor = highlighted ? UIColor.systemFillColor : UIColor.clearColor;
}
@end

#pragma mark - Choice button

@implementation NNChoice { UIColor *_plainFill; }
+ (instancetype)choice:(NSString *)title image:(UIImage *)image height:(CGFloat)height action:(void (^)(void))action {
    NNChoice *button = [self buttonWithType:UIButtonTypeCustom];
    UIButtonConfiguration *look = [UIButtonConfiguration plainButtonConfiguration];
    look.attributedTitle = [[NSAttributedString alloc] initWithString:title attributes:@{
        NSFontAttributeName: [UIFont systemFontOfSize:image ? 12 : 13 weight:UIFontWeightSemibold],
        NSForegroundColorAttributeName: UIColor.labelColor }];
    look.titleLineBreakMode = NSLineBreakByTruncatingTail;
    look.contentInsets = NSDirectionalEdgeInsetsMake(4, 2, 4, 2);
    if (image) { look.image = image; look.imagePlacement = NSDirectionalRectEdgeTop; look.imagePadding = 8; }
    button.configuration = look;
    button.titleLabel.adjustsFontSizeToFitWidth = YES;
    button.titleLabel.minimumScaleFactor = 0.7;
    button.layer.cornerRadius = 11;
    button.layer.cornerCurve = kCACornerCurveContinuous;
    button.clipsToBounds = YES;
    [button.heightAnchor constraintEqualToConstant:height].active = YES;
    [button addAction:[UIAction actionWithHandler:^(__unused UIAction *a) { action(); }] forControlEvents:UIControlEventTouchUpInside];
    button.accessibilityLabel = title;
    button.chosen = NO;
    return button;
}
- (void)setBackgroundColor:(UIColor *)color { _plainFill = color; [self paint]; }
- (void)setChosen:(BOOL)chosen { _chosen = chosen; [self paint]; }
- (void)paint {
    UIColor *fill = _plainFill ?: UIColor.secondarySystemGroupedBackgroundColor;
    [super setBackgroundColor:(_chosen && !_plainFill) ? [UIColor.systemBlueColor colorWithAlphaComponent:0.18] : fill];
    self.layer.borderWidth = _chosen ? 2.0 : 1.0;
    self.layer.borderColor = (_chosen ? UIColor.systemBlueColor : UIColor.separatorColor).CGColor;
    self.accessibilityTraits = UIAccessibilityTraitButton | (_chosen ? UIAccessibilityTraitSelected : 0);
}
- (void)traitCollectionDidChange:(UITraitCollection *)previous { [super traitCollectionDidChange:previous]; [self paint]; }
@end

#pragma mark - Page

@implementation NNPageView
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.backgroundColor = UIColor.systemGroupedBackgroundColor;
    self.alwaysBounceVertical = YES;
    _stack = [UIStackView new];
    _stack.axis = UILayoutConstraintAxisVertical;
    _stack.spacing = 18;
    _stack.translatesAutoresizingMaskIntoConstraints = NO;
    [self addSubview:_stack];
    NSLayoutConstraint *width = [_stack.widthAnchor constraintEqualToAnchor:self.frameLayoutGuide.widthAnchor constant:-32];
    width.priority = UILayoutPriorityRequired - 1;
    [NSLayoutConstraint activateConstraints:@[
        [_stack.topAnchor constraintEqualToAnchor:self.contentLayoutGuide.topAnchor constant:14],
        [_stack.bottomAnchor constraintEqualToAnchor:self.contentLayoutGuide.bottomAnchor constant:-32],
        [_stack.centerXAnchor constraintEqualToAnchor:self.frameLayoutGuide.centerXAnchor],
        [_stack.leadingAnchor constraintGreaterThanOrEqualToAnchor:self.contentLayoutGuide.leadingAnchor],
        [_stack.widthAnchor constraintLessThanOrEqualToConstant:640], width
    ]];
    return self;
}
- (void)addSection:(NSString *)title views:(NSArray<UIView *> *)views {
    UIStackView *section = [UIStackView new];
    section.axis = UILayoutConstraintAxisVertical;
    section.spacing = 9;
    if (title.length) {
        UILabel *heading = NNLabel(title, 16, UIFontWeightSemibold);
        heading.accessibilityTraits = UIAccessibilityTraitHeader;
        [section addArrangedSubview:NNInset(heading, UIEdgeInsetsMake(0, 2, 0, 2))];
    }
    for (UIView *view in views) [section addArrangedSubview:view];
    [_stack addArrangedSubview:section];
}
static void NNRefreshTree(UIView *view) {
    if ([view isKindOfClass:NNSliderRow.class]) { [(NNSliderRow *)view refresh]; return; }
    if ([view isKindOfClass:NNSwitchRow.class]) { [(NNSwitchRow *)view refresh]; return; }
    for (UIView *child in view.subviews) NNRefreshTree(child);
}
- (void)refreshRows { NNRefreshTree(_stack); }
@end

@implementation NNPageController
- (void)loadView { _page = [NNPageView new]; self.view = _page; }
- (void)viewDidLoad {
    [super viewDidLoad];
    self.navigationItem.largeTitleDisplayMode = UINavigationItemLargeTitleDisplayModeNever;
    [self build];
}
- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self.page refreshRows];
    [self refresh];
}
- (void)build {}
- (void)refresh {}
@end
