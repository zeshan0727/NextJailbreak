// The home screen: puts the pieces together and moves between home, all apps and search.
#import "Rotor.h"

typedef NS_ENUM(NSInteger, RTMode) { RTModeHome, RTModeAll, RTModeSearch };

@interface RTPass : UIView                     // a layer that lets touches through where it is empty
@end
@implementation RTPass
- (UIView *)hitTest:(CGPoint)p withEvent:(UIEvent *)e { UIView *v = [super hitTest:p withEvent:e]; return v == self ? nil : v; }
@end

@interface RTOutside : UIView                  // everything around an open folder: a touch there closes it and does nothing else
@property(nonatomic, copy) BOOL (^inside)(CGPoint p);
@property(nonatomic, copy) void (^touched)(void);
@end
@implementation RTOutside
- (BOOL)pointInside:(CGPoint)p withEvent:(UIEvent *)e { return [super pointInside:p withEvent:e] && !(self.inside && self.inside(p)); }
- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)e { if (self.touched) self.touched(); }
- (void)touchesMoved:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)e {}
- (void)touchesEnded:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)e {}
- (void)touchesCancelled:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)e {}
- (BOOL)accessibilityActivate { if (self.touched) self.touched(); return YES; }
@end

@interface RTRow : UIControl
@property(nonatomic, strong) RTApp *app;
@end
@implementation RTRow { RTHole *_hole; UILabel *_name, *_kind; }
- (instancetype)initWithFrame:(CGRect)f {
    if ((self = [super initWithFrame:CGRectMake(14, 0, 402, 52)])) {
        _hole = [[RTHole alloc] initWithSize:40 back:RTPanel tint:RTWheel]; _hole.center = CGPointMake(30, 26); _name = [[UILabel alloc] initWithFrame:CGRectMake(64, 0, 240, 52)]; _name.font = RTFont(19, UIFontWeightSemibold); _name.textColor = RTText;
        _kind = [[UILabel alloc] initWithFrame:CGRectMake(300, 0, 92, 52)]; _kind.font = RTFont(14, UIFontWeightMedium); _kind.textColor = RTDim; _kind.textAlignment = NSTextAlignmentRight; for (UIView *v in @[_hole, _name, _kind]) [self addSubview:v];
    }
    return self;
}
- (void)setApp:(RTApp *)app { _app = app; [_hole showApp:app]; _name.text = app.name; _kind.text = [app.bid hasPrefix:@"cmd:"] ? @"command" : [RTData.shared isFavorite:app.bid] ? @"favorite" : nil; self.accessibilityLabel = app.name; }
- (void)setHighlighted:(BOOL)h { [super setHighlighted:h]; self.alpha = h ? .55 : 1; }
@end

@interface RTSlide : UIView                    // the letters on their shelf: slide along them
@property(nonatomic, copy) void (^moved)(CGFloat part);
@end
@implementation RTSlide
- (void)at:(UITouch *)t { if (self.moved) self.moved(MAX(0, MIN(1, ([t locationInView:self].x - 22) / (self.bounds.size.width - 44)))); }
- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)e { [self at:touches.anyObject]; }
- (void)touchesMoved:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)e { [self at:touches.anyObject]; }
@end

@interface RTHome () <UITableViewDataSource, UITableViewDelegate, UITextFieldDelegate>
@end

@implementation RTHome {
    RTPass *_stage, *_home, *_all, *_search, *_wheel; CGSize _size; CGFloat _height, _scale; BOOL _left; RTMode _mode, _back;
    RTDial *_dial; RTCore *_core; RTFeed *_feed; NSArray<RTGauge *> *_gauges; NSString *_picked; UIButton *_event, *_gearButton; CGFloat _top; RTStats _stats; BOOL _hasStats, _torch; NSString *_clock, *_date;
    UIView *_hub, *_hubLine; UIButton *_hubTop, *_hubBottom;
    BOOL _shelf, _own; UIView<RTStack> *_shelves; UIView<RTTop> *_reels; UIView *_ground; RTOutside *_outside; RTStatus *_status; UIView *_keys; RTWash *_band, *_sky; UIButton *_veil, *_keyGear; RTSlide *_slide; NSUInteger _ticks, _toolPage, _toolTurn;      // every home style but the rings; _own: the four that lay out their own top
    UITableView *_table; UIView *_tableBox; UILabel *_big; NSMutableArray<UILabel *> *_ring; NSArray<UIButton *> *_filters; NSArray<NSString *> *_letters; NSArray<RTApp *> *_rows; NSString *_letter; NSInteger _filter; CGFloat _headTall; RTFresh *_fresh; NSArray<NSString *> *_groups; UIView *_toast, *_sheet; RTMenu *_menu; __weak UITableViewCell *_asked; UISelectionFeedbackGenerator *_tick;
    UITextField *_field; UIView *_bar, *_hero; RTHole *_heroHole; UILabel *_heroName, *_count; UIButton *_heroOpen, *_heroStar, *_close; NSArray<RTRow *> *_results; NSArray<RTApp *> *_found, *_commands; CGFloat _keyboard;
}

#pragma mark - Build

- (void)loadView { UIView *v = [[UIView alloc] initWithFrame:UIScreen.mainScreen.bounds]; v.backgroundColor = RTBack; v.clipsToBounds = YES; self.view = v; if (!RTPageWash()) return; RTWash *w = [[RTWash alloc] initWithFrame:v.bounds]; w.down = YES; w.colors = RTPageWash(); w.userInteractionEnabled = NO; w.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight; [v addSubview:w]; }
- (UIStatusBarStyle)preferredStatusBarStyle { return UIStatusBarStyleLightContent; }

- (void)viewDidLoad {
    [super viewDidLoad]; __weak typeof(self) me = self; _tick = [UISelectionFeedbackGenerator new];
    RTPass *(^layer)(UIView *) = ^(UIView *in) { RTPass *p = [RTPass new]; p.frame = in.bounds; p.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight; [in addSubview:p]; return p; };
    _stage = [RTPass new]; _stage.tag = RTStageTag; [self.view addSubview:_stage]; if (RTLightPage()) { _sky = [RTWash new]; _sky.down = YES; _sky.colors = @[RTWheel, [RTWheel colorWithAlphaComponent:0]]; _sky.userInteractionEnabled = NO; _sky.hidden = YES; [_stage addSubview:_sky]; }      // Apple's status bar is white
    _home = layer(_stage); _all = layer(_stage); _wheel = layer(_stage); _search = layer(_stage);

    _shelf = RTData.shared.shelves; if (_shelf) { [self buildShelf]; } else {
    _core = [[RTCore alloc] initWithFrame:CGRectZero]; [_home addSubview:_core];
    _core.tapped = ^{ [me coreTapped]; }; _core.tool = ^(NSString *key) { [me run:key]; }; _core.held = ^{ [me copyLog]; };
    _gauges = @[]; [self makeGauges];
    _event = RTButton(nil, nil, 15, RTText, ^{ [RTData.shared open:@"com.apple.mobilecal"]; }); [_home addSubview:_event];
    _gearButton = RTButton(nil, @"gearshape.fill", 21, RTWheel, ^{ [me run:@"settings"]; }); _gearButton.bounds = CGRectMake(0, 0, 44, 44); _gearButton.layer.cornerRadius = 22; _gearButton.backgroundColor = RTPanel; _gearButton.imageEdgeInsets = UIEdgeInsetsZero; _gearButton.accessibilityLabel = @"Rotor settings"; [_home addSubview:_gearButton];

    _dial = [[RTDial alloc] initWithFrame:CGRectZero]; [_wheel addSubview:_dial];
    _dial.open = ^(RTApp *a) { [RTData.shared open:a.bid]; };
    _dial.add = ^{ [me run:@"settings"]; };
    _dial.remove = ^(RTApp *a, RTSection *n) { [RTData.shared remove:a.bid from:n]; [RTData.shared tidy:n]; };
    _dial.hold = ^{ [me edit:YES]; }; _dial.menu = ^BOOL(RTApp *a, RTSection *n, UIView *lift, CGRect key, UIView *from) { return [me menuOf:a in:n lift:lift key:key from:from]; }; _dial.unhold = ^{ [me closeMenu]; }; _dial.flick = ^BOOL(RTApp *a, CGRect key, UIView *from) { return [me flick:a key:key from:from]; };
    _dial.turned = ^(CGFloat a) { [me turned:a]; };
    _dial.folder = ^(BOOL open) { [me labelHub]; };
    _dial.scrub = ^(CGFloat p) { [me scrub:p]; }; _dial.folded = ^(BOOL open, BOOL moving) { [me folder:open animated:moving]; };

    _hub = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 152, 152)]; _hub.backgroundColor = RTInk; _hub.layer.cornerRadius = 76; _hub.clipsToBounds = YES; [_wheel addSubview:_hub];
    _hubTop = RTButton(@"All apps", @"list.bullet", 16, RTWheel, ^{ [me hubTapped]; }); _hubBottom = RTButton(@"Search", @"magnifyingglass", 16, RTWheel, ^{ [me show:RTModeSearch]; }); _hubLine = [UIView new]; _hubLine.backgroundColor = RTWheel;
    for (UIView *v in @[_hubTop, _hubBottom, _hubLine]) [_hub addSubview:v];
    }

    _tableBox = [UIView new]; [_all addSubview:_tableBox]; _table = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStylePlain]; _table.backgroundColor = UIColor.clearColor; _table.separatorStyle = UITableViewCellSeparatorStyleNone; _table.rowHeight = 54; _table.dataSource = self; _table.delegate = self; _table.showsVerticalScrollIndicator = NO; _table.scrollsToTop = NO;
    _table.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever; [_table registerClass:RTAppCell.class forCellReuseIdentifier:@"a"]; [_tableBox addSubview:_table]; [_table addGestureRecognizer:[[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(rowHeld:)]];
    _big = [UILabel new]; _big.font = RTMono(100, UIFontWeightHeavy); _big.textColor = RTWheel; [_all addSubview:_big];
    _ring = [NSMutableArray new]; NSMutableArray *filters = [NSMutableArray new];
    for (NSString *t in @[@"A to Z", @"New", @"Recent", @"My apps"]) { NSInteger i = filters.count; UIButton *b = RTButton(t, nil, 14, [self on:NO], ^{ [me filter:i]; }); b.bounds = CGRectMake(0, 0, 68, 68); b.layer.cornerRadius = 34; b.layer.borderWidth = 2; b.layer.borderColor = [self on:NO].CGColor; if (_shelf) b.layer.cornerRadius = RTSmooth() ? 15 : 10; [filters addObject:b]; [_band ?: _wheel addSubview:b]; }
    _filters = filters;
    [self buildSearch];

    _all.alpha = _search.alpha = 0; _all.hidden = _search.hidden = YES; for (UIView *v in _filters) v.hidden = YES;
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(keyboard:) name:UIKeyboardWillChangeFrameNotification object:nil]; [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(keyboard:) name:UIKeyboardWillHideNotification object:nil];
    [self clock];
}
- (void)buildShelf {
    __weak typeof(self) me = self; [RTSystem lookAtNetwork]; NSString *style = RTData.shared.style; BOOL flaps = [style isEqual:@"flaps"]; _own = ![style isEqual:@"shelves"];
    if (flaps) { _ground = [UIView new]; _ground.userInteractionEnabled = NO; _ground.layer.cornerRadius = 28; _ground.layer.cornerCurve = kCACornerCurveContinuous; _ground.layer.maskedCorners = kCALayerMinXMinYCorner | kCALayerMaxXMinYCorner; [_home addSubview:_ground]; }
    _shelves = _own ? RTMakeBoard(style, CGRectMake(0, 306, 430, 540)) : [[RTShelves alloc] initWithFrame:CGRectMake(0, 306, 430, 540)]; [_home addSubview:_shelves]; _reels = _own ? RTMakeHead(style) : [[RTReels alloc] initWithFrame:CGRectMake(0, 60, 430, 240)]; [_home addSubview:_reels]; if (flaps) _shelves.tone = ^(UIColor *c) { [me toned:c]; };
    _shelves.open = ^(RTApp *a) { [RTData.shared open:a.bid]; }; _shelves.add = ^{ [me run:@"settings"]; }; _shelves.remove = ^(RTApp *a, RTSection *n) { [RTData.shared remove:a.bid from:n]; [RTData.shared tidy:n]; }; _shelves.hint = ^(NSString *t) { [me say:t]; }; _shelves.rename = ^(RTSection *f) { [me nameFolder:f]; }; _shelves.hold = ^{ [me edit:YES]; }; _shelves.folded = ^(BOOL open, BOOL moving) { [me folder:open animated:moving]; };
    _shelves.menu = ^BOOL(RTApp *a, RTSection *n, UIView *lift, CGRect key, UIView *from) { return [me menuOf:a in:n lift:lift key:key from:from]; }; _shelves.unhold = ^{ [me closeMenu]; }; _shelves.flick = ^BOOL(RTApp *a, CGRect key, UIView *from) { return [me flick:a key:key from:from]; };
    _reels.tapped = ^{ [me coreTapped]; }; _reels.held = ^{ [me copyLog]; }; _reels.tool = ^(NSString *key) { [me run:key]; }; _reels.line = ^{ [me lineTapped]; };
    _veil = RTButton(nil, nil, 15, RTText, ^{ [me closeFeed]; }); _veil.backgroundColor = [UIColor colorWithWhite:0 alpha:.5]; _veil.hidden = YES; _veil.accessibilityLabel = @"Close the list"; [_home addSubview:_veil];
    _band = [RTWash new]; _band.hidden = YES; _band.alpha = 0; _band.colors = RTShelfWash(0, 6); if (RTSmooth()) { _band.layer.cornerRadius = 20; UIColor *line = RTShelfLine(0); _band.layer.borderWidth = line ? 1.5 : 0; _band.layer.borderColor = line.CGColor; } [_wheel addSubview:_band]; _slide = [RTSlide new]; _slide.moved = ^(CGFloat p) { [me scrub:p]; }; [_band addSubview:_slide];
    _keys = [UIView new]; [_wheel addSubview:_keys]; _keyGear = RTKeyCap(nil, @"gearshape.fill", 20, !flaps, ^{ [me run:@"settings"]; }); _keyGear.imageEdgeInsets = UIEdgeInsetsZero; _keyGear.accessibilityLabel = @"Rotor settings";
    _hubTop = RTKeyCap(@"All apps", @"list.bullet", 17, !flaps, ^{ [me hubTapped]; }); _hubBottom = RTKeyCap(@"Search", @"magnifyingglass", 17, !flaps, ^{ [me show:RTModeSearch]; }); for (UIView *v in @[_keyGear, _hubTop, _hubBottom]) [_keys addSubview:v];
}
- (void)toned:(UIColor *)c { _ground.backgroundColor = c; [_reels tone:c]; }      // the flaps: the ground takes the color of the section
- (void)buildSearch {
    __weak typeof(self) me = self;
    _count = [UILabel new]; _count.font = RTFont(16, UIFontWeightMedium); _count.textColor = RTDim; _close = RTButton(@"Close", nil, 16, RTWheel, ^{ [me show:me.backMode]; });
    NSMutableArray *rows = [NSMutableArray new]; for (int i = 0; i < 6; i++) { RTRow *r = [RTRow new]; [r addTarget:self action:@selector(rowTapped:) forControlEvents:UIControlEventTouchUpInside]; [r addGestureRecognizer:[[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(foundHeld:)]]; [rows addObject:r]; [_search addSubview:r]; } _results = rows;
    _hero = [[UIView alloc] initWithFrame:CGRectMake(10, 0, 410, 132)]; _hero.backgroundColor = RTWheel; _hero.layer.cornerRadius = 24;
    _heroHole = [[RTHole alloc] initWithSize:60 back:RTInk tint:RTWheel]; _heroHole.center = CGPointMake(42, 42); _heroName = [[UILabel alloc] initWithFrame:CGRectMake(86, 12, 312, 60)]; _heroName.font = RTFont(28, UIFontWeightBold); _heroName.textColor = RTInk; _heroName.adjustsFontSizeToFitWidth = YES; _heroName.minimumScaleFactor = .6;
    _heroOpen = RTButton(@"Open", nil, 17, RTWheel, ^{ [me openFirst]; }); _heroOpen.backgroundColor = RTInk; _heroOpen.layer.cornerRadius = 23; _heroStar = RTButton(@"Star", nil, 16, RTInk, ^{ [me starFirst]; }); _heroStar.layer.cornerRadius = 23; _heroStar.layer.borderWidth = 2; _heroStar.layer.borderColor = RTInk.CGColor;
    UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(openFirst)]; [_hero addGestureRecognizer:tap]; [_hero addGestureRecognizer:[[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(foundHeld:)]]; for (UIView *v in @[_heroHole, _heroName, _heroOpen, _heroStar]) [_hero addSubview:v];
    _bar = [[UIView alloc] initWithFrame:CGRectMake(10, 0, 410, 54)]; _bar.backgroundColor = RTPanel; _bar.layer.cornerRadius = 27; _bar.layer.borderWidth = 2; _bar.layer.borderColor = RTWheel.CGColor;
    UILabel *prompt = [[UILabel alloc] initWithFrame:CGRectMake(20, 0, 40, 54)]; prompt.text = @"~ ›"; prompt.font = RTMono(19, UIFontWeightHeavy); prompt.textColor = RTWheel; [_bar addSubview:prompt];
    _field = [[UITextField alloc] initWithFrame:CGRectMake(66, 0, 334, 54)]; _field.font = RTMono(19, UIFontWeightBold); _field.textColor = RTText; _field.tintColor = RTWheel; _field.keyboardAppearance = RTLightPage() ? UIKeyboardAppearanceLight : UIKeyboardAppearanceDark; _field.autocorrectionType = UITextAutocorrectionTypeNo; _field.autocapitalizationType = UITextAutocapitalizationTypeNone; _field.spellCheckingType = UITextSpellCheckingTypeNo; _field.returnKeyType = UIReturnKeyGo; _field.clearButtonMode = UITextFieldViewModeWhileEditing; _field.delegate = self; _field.accessibilityLabel = @"Search apps or run a command";
    _field.attributedPlaceholder = [[NSAttributedString alloc] initWithString:@"app or command" attributes:@{ NSForegroundColorAttributeName: RTDim }]; [_field addTarget:self action:@selector(typed) forControlEvents:UIControlEventEditingChanged]; [_bar addSubview:_field];
    for (UIView *v in @[_count, _close, _hero, _bar]) [_search addSubview:v];
    NSMutableArray *commands = [NSMutableArray new];
    for (NSArray *c in @[@[@"respring", @"Respring"], @[@"uicache", @"uicache"], @[@"torch", @"Torch"], @[@"hand", @"Switch hand"], @[@"theme", @"Next theme"], @[@"icons", @"Change icons"], @[@"settings", @"Rotor settings"], @[@"style", @"Next home style"], @[@"stock", @"Stock home screen"], @[@"log", @"Copy log"]]) { RTApp *a = [RTApp new]; a.bid = [@"cmd:" stringByAppendingString:c[0]]; a.name = c[1]; a.symbol = @"terminal.fill"; [commands addObject:a]; }
    _commands = commands;
}
- (RTMode)backMode { return _back; }
- (UIColor *)on:(BOOL)letters { return _shelf ? RTShelfOn(0, 6) : RTRingOn(letters ? 2 : 1); }      // the text on what carries the letters and the three filters

#pragma mark - Layout
// Everything is placed on a stage 430 points wide, measured up from the dial, then scaled to the phone.

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews]; if (CGSizeEqualToSize(_size, self.view.bounds.size) && _left == RTData.shared.leftHand) return;
    [self place];
}
- (void)place {
    _size = self.view.bounds.size; if (_size.width < 10) return;
    _left = RTData.shared.leftHand; BOOL L = _left; _scale = MIN(_size.width / 430, _size.height / 760); _height = _size.height / _scale; _stage.transform = CGAffineTransformIdentity; _stage.bounds = CGRectMake(0, 0, 430, _height); _stage.center = CGPointMake(_size.width / 2, _size.height / 2); _stage.transform = CGAffineTransformMakeScale(_scale, _scale); [_stage layoutIfNeeded];
    CGPoint hub = CGPointMake(L ? 52 : 378, _height - 74); CGFloat dy = sqrt(519.4 * 519.4 - 214 * 214), top = MAX(24, self.view.safeAreaInsets.top / _scale) + 1; if (self.view.safeAreaInsets.top < 1) top = _height > 800 ? 60 : 24; _top = top; _sky.frame = CGRectMake(0, 0, 430, top + 12);

    if (_shelf) { [self placeShelf]; RTGlassMoved(); return; }
    CGPoint gear = CGPointMake(L ? 266 : 164, hub.y - dy); CGFloat al = atan2(gear.y - hub.y, gear.x - hub.x) * 180 / M_PI, pitch = 7.5;      // set so the teeth mesh
    _core.phase = al + 180 - pitch / 4 - pitch * (.5 - (al - .75) / 3); _core.center = gear;
    _dial.left = L; _dial.hub = hub; [_dial reload]; _hub.center = hub;
    CGFloat in = L ? 24 : 0, w = 128; _hubTop.frame = CGRectMake(in, 8, w, 68); _hubBottom.frame = CGRectMake(in, 77, w, 46); _hubLine.frame = CGRectMake(0, 75, 152, 2);

    CGFloat space = gear.y - 155 - top - 8; [_feed removeFromSuperview]; BOOL reminders = _feed.showsReminders; _feed = nil;
    BOOL small = space <= 92;      // iPhones with a Home button
    { _feed = [[RTFeed alloc] initWithFrame:CGRectMake(14, top, 402, small ? 270 : MIN(space, 260)) compact:small]; _feed.showsReminders = reminders; [_home addSubview:_feed]; __weak typeof(self) me = self; _feed.picked = ^(RTNote *n, BOOL reminder) { [me picked:n reminder:reminder]; }; }
    [self placeGauges]; _event.frame = CGRectMake(L ? 320 : 22, hub.y - 314, 88, 48); _event.contentHorizontalAlignment = L ? UIControlContentHorizontalAlignmentRight : UIControlContentHorizontalAlignmentLeft; _event.titleLabel.textAlignment = L ? NSTextAlignmentRight : NSTextAlignmentLeft;

    _gearButton.center = CGPointMake(L ? 388 : 42, hub.y - 226);      // in the corner the dial leaves free
    [self placeTable]; _big.frame = CGRectMake(L ? 288 : 20, hub.y - 366, 122, 96); _big.textAlignment = L ? NSTextAlignmentRight : NSTextAlignmentLeft;
    for (NSUInteger i = 0; i < 4; i++) _filters[i].center = [_dial point:191 + 20.5 * i radius:212];
    [self placeRing]; [self placeSearch]; [self showOptions];
}
- (void)placeStack {      // the shelves start under the numbers, a little lower with the speed strip
    BOOL speed = [RTData.shared on:@"showSpeed"];
    if (_own) { CGFloat room = _height - 86 - _top; _reels.showsSpeed = speed; _reels.frame = CGRectMake(0, _top, 430, room); _ground.frame = CGRectMake(0, _top - 10, 430, _height - _top + 60); CGRect f = CGRectOffset([_reels fit:room], 0, _top); if (CGRectEqualToRect(f, _shelves.frame)) return; [_shelves closeFolder:NO]; _shelves.frame = f; [_shelves reload]; return; }
    CGFloat head = speed ? 274 : 246; _reels.showsSpeed = speed; _reels.frame = CGRectMake(0, _top, 430, head - 6); CGRect f = CGRectMake(0, _top + head, 430, _height - 86 - _top - head); if (CGRectEqualToRect(f, _shelves.frame)) return; [_shelves closeFolder:NO]; _shelves.frame = f; [_shelves reload];
}
- (void)placeShelf {      // counted from the bottom up for the thumb: keys, shelves, then the rolling numbers
    CGFloat end = _height - 86; BOOL small = _height < 830; [self placeStack]; [_shelves reload]; _veil.frame = CGRectMake(0, 0, 430, _height);
    BOOL reminders = _feed.showsReminders; [_feed removeFromSuperview]; _feed = [[RTFeed alloc] initWithFrame:CGRectMake(14, _top, 402, small ? 300 : 380) compact:YES]; _feed.showsReminders = reminders; _feed.hidden = _veil.hidden = YES; [_home addSubview:_feed]; __weak typeof(self) me = self; _feed.picked = ^(RTNote *n, BOOL reminder) { [me picked:n reminder:reminder]; }; _feed.opened = ^(BOOL open) { [me feedOpen:open]; };
    NSInteger px = lround(UIScreen.mainScreen.nativeBounds.size.height); CGRect island = CGRectZero; if ([@[@2796, @2556, @2868, @2622] containsObject:@(px)]) { CGFloat k = 1 / _scale; island = CGRectMake(215 - 63 * k, (px == 2868 || px == 2622 ? 14 : 11.3) * k, 126 * k, 37 * k); }      // iPhones with a Dynamic Island
    [_status removeFromSuperview]; _status = [[RTStatus alloc] initWithFrame:CGRectMake(0, 0, 430, _top) island:island]; [_stage insertSubview:_status belowSubview:_search]; [self island];
    _keys.frame = CGRectMake(14, _height - 80, 402, 56); { CGFloat side = RTSmooth() ? 8 : 0; _band.frame = CGRectMake(side, end - 116, 430 - 2 * side, RTSmooth() ? 112 : 116); _band.bounds = CGRectMake(side, 0, _band.bounds.size.width, _band.bounds.size.height); } _slide.frame = CGRectMake(0, 52, 430, 64); for (NSUInteger i = 0; i < 4; i++) { _filters[i].frame = CGRectMake(16 + i * 101, 10, 95, 38); }
    [self placeTable]; [self placeRing]; [self placeSearch]; [self showOptions];
}
- (void)placeTable {
    CGFloat y = _top, h = _shelf ? _height - 86 - 116 - 4 - y : _height - 74 - 376 + 8 - y;
    _tableBox.frame = CGRectMake(0, y, 430, h); _table.frame = _tableBox.bounds; _table.contentInset = UIEdgeInsetsMake(0, 0, h - 54, 0);
    CAGradientLayer *fade = [CAGradientLayer layer]; fade.frame = _tableBox.bounds; fade.colors = @[(id)UIColor.blackColor.CGColor, (id)UIColor.blackColor.CGColor, (id)UIColor.clearColor.CGColor]; fade.locations = @[@0, @.86, @1]; _tableBox.layer.mask = fade;
}
- (void)makeGauges {      // the chosen indicators, keeping the ones already there with their lines
    if (_shelf) return; NSArray<NSString *> *keys = RTData.shared.indicators; if ([[_gauges valueForKey:@"key"] isEqual:keys]) return; NSMutableArray *now = [NSMutableArray new];
    for (NSString *k in keys) {
        RTGauge *g = nil; for (RTGauge *old in _gauges) if ([old.key isEqual:k]) g = old;
        if (!g) { g = [[RTGauge alloc] initWithKey:k title:[RTMeter key:k].name]; [g addTarget:self action:@selector(gaugeTapped:) forControlEvents:UIControlEventTouchUpInside]; [_home addSubview:g]; if (_hasStats) [g show:[RTReading of:k from:_stats]]; }
        [now addObject:g];
    }
    for (RTGauge *old in _gauges) if (![now containsObject:old]) [old removeFromSuperview]; _gauges = now; if (_picked && ![keys containsObject:_picked]) { _picked = nil; [self face]; }
}
- (void)placeGauges { CGFloat y = _height - 74 - 622; for (RTGauge *g in _gauges) if (!g.hidden) { g.frame = CGRectMake(_left ? 10 : 326, y, 94, 58); y += 60; } }
- (void)showOptions {
    RTData *d = RTData.shared; _sky.hidden = [d on:@"hideStatusBar"]; if (_shelf) { [self shelfOptions]; return; } _feed.hidden = ![d on:@"showFeed"]; BOOL gauges = [d on:@"showGauges"];
    [self makeGauges]; for (RTGauge *g in _gauges) g.hidden = !gauges || [d.missing containsObject:g.key]; [self placeGauges];
    _gearButton.hidden = ![d on:@"showSettings"]; RTNote *e = [d on:@"showEvent"] ? d.nextEvent : nil; _event.hidden = !e;
    if (e) { static NSDateFormatter *f; if (!f) { f = [NSDateFormatter new]; f.dateFormat = @"HH:mm"; } NSMutableAttributedString *t = [[NSMutableAttributedString alloc] initWithString:[[f stringFromDate:e.date] stringByAppendingString:@"\n"] attributes:@{ NSFontAttributeName: RTMono(14, UIFontWeightBold), NSForegroundColorAttributeName: RTWheel }]; [t appendAttributedString:[[NSAttributedString alloc] initWithString:e.text ?: @"" attributes:@{ NSFontAttributeName: RTFont(15, UIFontWeightSemibold), NSForegroundColorAttributeName: RTText }]]; [_event setAttributedTitle:t forState:UIControlStateNormal]; }
}
- (void)folder:(BOOL)open animated:(BOOL)moving {      // the folder stays sharp and on top, everything around it blurs
    NSTimeInterval time = moving ? .3 / RTData.shared.folderSpeed : 0; __weak typeof(self) me = self;
    if (_shelf) { for (UIView *v in @[_reels, _wheel]) RTHaze(v, open, time); RTHaze(_status, open, time); if (open) [_home insertSubview:_shelves aboveSubview:_reels]; else dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(time * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ [me lowerShelves]; }); } else RTHaze(_home, open, time);
    if (!open) { _outside.hidden = YES; return; }
    if (!_outside) { _outside = [[RTOutside alloc] initWithFrame:_stage.bounds]; _outside.isAccessibilityElement = YES; _outside.accessibilityLabel = @"Close folder"; _outside.accessibilityTraits = UIAccessibilityTraitButton; _outside.inside = ^BOOL(CGPoint p) { return [me inFolder:p]; }; _outside.touched = ^{ [me leaveFolder]; }; }
    _outside.frame = _stage.bounds; _outside.hidden = NO; [_stage insertSubview:_outside belowSubview:_search];
}
- (void)lowerShelves { if (_shelf && !_shelves.folderOpen) [_home insertSubview:_shelves belowSubview:_reels]; }
- (BOOL)inFolder:(CGPoint)p { if (_shelf) return CGRectContainsPoint(_shelves.folderFrame, [_shelves convertPoint:p fromView:_outside]); CGPoint c = [_wheel convertPoint:p fromView:_outside]; return hypot(c.x - _dial.hub.x, c.y - _dial.hub.y) < 374; }      // the wheel is the folder on the rings
- (void)leaveFolder { if (_shelf) [_shelves closeFolder:YES]; else [_dial closeFolder:YES]; }
- (void)turned:(CGFloat)a { _core.gearAngle = a * -2.5; }

#pragma mark - The shelves' top

- (void)shelfOptions {
    RTData *d = RTData.shared; BOOL gear = [d on:@"showSettings"]; CGFloat x = gear ? 64 : 0, w = (402 - x - 8) / 2; _keyGear.hidden = !gear; _keyGear.frame = CGRectMake(0, 0, 56, 56); _hubTop.frame = CGRectMake(x, 0, w, 56); _hubBottom.frame = CGRectMake(x + w + 8, 0, w, 56);
    NSMutableArray *keys = [NSMutableArray new]; if ([d on:@"showGauges"]) for (NSString *k in d.indicators) if (![d.missing containsObject:k]) [keys addObject:k]; [_reels setKeys:keys]; [self placeStack]; _status.hidden = ![d on:@"hideStatusBar"]; [self shelfLines]; [self shelfStatus];
}
- (void)shelfLines {      // what rolls through the line: notifications, reminders, the next event, and what the status bar has no room for
    RTData *d = RTData.shared; NSMutableArray *out = [NSMutableArray new]; NSUInteger count = 0; static NSDateFormatter *hour; if (!hour) { hour = [NSDateFormatter new]; hour.dateFormat = @"HH:mm"; } BOOL feed = [d on:@"showFeed"];
    if (feed) {
        for (RTNote *n in d.notes) { count++; if (out.count < 12) [out addObject:@[n.title ?: @"", [d isLocked:n.bid] ? @"New notification" : n.text ?: @""]]; }
        NSUInteger left = 6; for (RTNote *n in d.reminders) if (!n.done) { count++; if (left) { left--; [out addObject:@[n.date ? [hour stringFromDate:n.date] : @"Reminder", n.text ?: @""]]; } }
    }
    RTNote *e = [d on:@"showEvent"] ? d.nextEvent : nil; if (e) [out addObject:@[[hour stringFromDate:e.date], e.text ?: @""]];
    BOOL own = !_status.hidden; NSString *battery = _hasStats && !isnan(_stats.battery) ? [NSString stringWithFormat:@"%@ %.0f%%", [RTSystem power:_stats], _stats.battery * 100] : @""; if (!own) [out addObject:@[_date ?: @"", battery]]; else if (_status.crowded) [out addObject:@[battery, RTSystem.onWiFi ? @"on Wi-Fi" : RTSystem.onMobile ? RTSystem.mobile ?: @"" : @"no internet"]];
    if (!out.count) [out addObject:@[_date ?: @"", feed ? @"Nothing new" : @""]]; [_reels setLines:out count:count hidden:!feed && !e && own && !_status.crowded];
}
- (void)shelfStatus {
    if (_status.hidden) return; RTData *d = RTData.shared; double signal = _stats.signal, wifi = -1; if (_hasStats) [_status battery:_stats.battery plugged:_stats.plugged charging:_stats.charging watts:_stats.amps > 0 ? _stats.watts : 0];
    if (d.sample) wifi = .8; else if (RTSystem.onWiFi) wifi = isnan(signal) || !signal ? 1 : signal < 0 ? MAX(.1, MIN(1, (signal + 90) / 42)) : signal / 3;
    NSInteger day = [NSCalendar.currentCalendar component:NSCalendarUnitDay fromDate:NSDate.date]; RTAir sample = { 3, 2, 0, NO }; [_status air:d.sample ? sample : RTReadAir() wifi:wifi mobile:d.sample ? @"5G" : RTSystem.onMobile ? RTSystem.mobile ?: @"SIM" : nil day:day];
}
- (void)island {      // it grows for calls, recordings and music: the ring and the waves make room
    if (!_status) return; CGRect core, all; BOOL was = _status.crowded; CGFloat k = 1 / _scale; CGRect rest = CGRectMake(215 - 63 * k, 0, 126 * k, 37 * k); UIWindow *w = self.view.window;
    if (!RTData.shared.sample && w && RTIslandFrame(&core, &all)) { core = [_stage convertRect:core fromView:w]; all = [_stage convertRect:all fromView:w]; if (core.size.width > rest.size.width + 8 || core.size.height > rest.size.height + 8 || all.size.width > rest.size.width + 12) { [_status fit:core from:CGRectGetMinX(all) to:CGRectGetMaxX(all) animated:!_status.hidden]; if (was != _status.crowded) [self shelfLines]; return; } }
    [_status rest]; if (was != _status.crowded) [self shelfLines];
}
- (void)lineTapped { if (![RTData.shared on:@"showFeed"]) return; [_tick selectionChanged]; [_reels setTools:nil]; _feed.hidden = NO; _feed.open = YES; }
- (void)feedOpen:(BOOL)open { _feed.hidden = !open; BOOL was = _veil.hidden; _veil.hidden = !open; if (open && was) { _veil.alpha = _feed.alpha = 0; [UIView animateWithDuration:.18 delay:0 options:UIViewAnimationOptionAllowUserInteraction animations:^{ self->_veil.alpha = self->_feed.alpha = 1; } completion:nil]; } }
- (void)closeFeed { if (_shelf && _feed.open) _feed.open = NO; }

#pragma mark - Modes

- (void)show:(RTMode)mode {
    if (mode == _mode) return;
    if (mode == RTModeSearch) _back = _mode; else if (_mode == RTModeSearch) [_field resignFirstResponder];
    _mode = mode; [self hideTools]; if (self.editingApps) [self edit:NO]; [self closeSheet]; [self closeFeed]; if (mode != RTModeHome) { [_dial closeFolder:NO]; [_shelves closeFolder:NO]; }
    BOOL all = mode == RTModeAll, search = mode == RTModeSearch; UIView *on = all ? _all : search ? _search : _home;
    if (all) { _filter = 0; [self loadRows]; [_table setContentOffset:CGPointZero animated:NO]; [RTData.shared reloadApps]; }
    if (search) { _field.text = @""; [self typed]; [self placeSearch]; [self focus:YES]; }
    for (UIView *v in _filters) v.hidden = !all; for (UIView *v in _ring) v.hidden = !all; _dial.letters = all; [self labelHub]; on.hidden = NO; if (all) _band.hidden = NO;
    [UIView animateWithDuration:.32 delay:0 usingSpringWithDamping:.9 initialSpringVelocity:0 options:UIViewAnimationOptionAllowUserInteraction | UIViewAnimationOptionBeginFromCurrentState animations:^{
        for (UIView *v in @[self->_home, self->_all, self->_search]) v.alpha = v == on; self->_band.alpha = all; self->_wheel.transform = search ? CGAffineTransformMakeTranslation(0, 480) : CGAffineTransformIdentity;
    } completion:^(BOOL done) { for (UIView *v in @[self->_home, self->_all, self->_search]) v.hidden = v.alpha < .01; self->_band.hidden = self->_band.alpha < .01; }];
}
- (void)goHome { [self show:RTModeHome]; [self hideTools]; if (_shelf) [self closeFeed]; else _feed.open = NO; if (self.editingApps) [self edit:NO]; [self closeSheet]; [self closeMenu]; [_dial closeFolder:YES]; [_shelves closeFolder:YES]; }
- (void)homeSwipe { if (self.resting && _shelf) [_shelves first]; else [self goHome]; }
- (BOOL)resting { return _mode == RTModeHome && !self.editingApps && !_dial.folderOpen && !_shelves.folderOpen && !_reels.showsTools && !_core.showsTools && !_feed.open && !_sheet && !_menu; }
- (BOOL)editingApps { return _dial.editing || _shelves.editing; }
- (void)hideTools { _core.showsTools = NO; if (_reels.showsTools) [_reels setTools:nil]; }
- (void)focus:(BOOL)again {      // the home screen window isn't always the key window
    if ([_field becomeFirstResponder] && self.view.window.isKeyWindow) return;
    [self.view.window makeKeyWindow]; [_field becomeFirstResponder]; if (!again) { RTLog(@"search field focus: %d, key window: %d", _field.isFirstResponder, self.view.window.isKeyWindow); return; }
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(.25 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ if (self->_mode == RTModeSearch && !self->_field.isFirstResponder) [self focus:NO]; });
}
- (void)hubTapped { if (self.editingApps) [self edit:NO]; else if (_dial.folderOpen) [_dial closeFolder:YES]; else [self show:_mode == RTModeAll ? RTModeHome : RTModeAll]; }
- (void)edit:(BOOL)on { if (on && !self.editingApps) [self say:_shelf ? @"Drag to move, tap − to remove" : @"Tap − to remove"]; _dial.editing = _shelves.editing = on; [self labelHub]; }
- (void)labelHub {
    BOOL editing = self.editingApps; NSString *t = editing ? @"Done" : _dial.folderOpen ? @"Close" : _mode == RTModeAll ? @"Home" : @"All apps", *s = editing ? @"checkmark" : _dial.folderOpen ? @"xmark" : _mode == RTModeAll ? @"house.fill" : @"list.bullet";
    [_hubTop setTitle:t forState:UIControlStateNormal]; [_hubTop setImage:[UIImage systemImageNamed:s withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:16 weight:UIImageSymbolWeightBold]] forState:UIControlStateNormal];
}

#pragma mark - Clock, gauges, tools

- (void)clock {
    static NSDateFormatter *hour, *day; if (!hour) { hour = [NSDateFormatter new]; hour.dateFormat = @"HH:mm"; day = [NSDateFormatter new]; [day setLocalizedDateFormatFromTemplate:@"EEEdMMM"]; }
    _clock = [hour stringFromDate:NSDate.date]; _date = [day stringFromDate:NSDate.date]; if (_shelf) { [_reels beat]; if ([_shelves respondsToSelector:@selector(beat)]) [_shelves beat]; } else [self face];
}
- (void)face {
    RTStats s = _stats; NSString *k = _picked;
    if (!k) { [_core top:_date main:_clock sub:!_hasStats || isnan(s.battery) ? @"Rotor" : [NSString stringWithFormat:@"%@ %.0f%%", [RTSystem power:s], s.battery * 100] fill:_hasStats ? s.battery : 0 hot:_hasStats && s.battery < .15 && !s.charging]; return; }
    RTReading *r = [RTReading of:k from:s]; [_core top:r.title main:r.value sub:r.detail fill:r.part hot:r.hot];
}
- (void)tick {
    [self clock]; __weak typeof(self) me = self; NSArray *keys = [RTData.shared on:@"showGauges"] ? RTData.shared.indicators : @[]; if (_shelf && _reels.showsSpeed) keys = [keys arrayByAddingObject:@"down"]; if (_shelf && _ticks++ % 5 == 0) [RTSystem lookAtNetwork]; if (_shelf && !_status.hidden) { keys = [keys arrayByAddingObject:@"wifi"]; [self island]; }
    [RTSystem sample:keys done:^(RTStats s) { [me stats:s]; }];
}
- (void)stats:(RTStats)s {
    BOOL first = !_hasStats; _stats = s; _hasStats = YES; if (first) [self showOptions];
    if (_shelf) { [_reels stats:s]; if (_reels.showsSpeed) _reels.network = RTData.shared.sample ? @"Home WiFi" : RTNetworkName(); [self shelfLines]; [self shelfStatus]; return; }
    for (RTGauge *g in _gauges) [g show:[RTReading of:g.key from:s]]; [self face];
}
- (void)gaugeTapped:(RTGauge *)g { [_tick selectionChanged]; _core.showsTools = NO; _picked = [_picked isEqual:g.key] ? nil : g.key; for (RTGauge *o in _gauges) o.selected = [o.key isEqual:_picked]; [self face]; }
- (void)coreTapped {      // what is behind the clock opens for its owner only
    [_tick selectionChanged]; RTData *d = RTData.shared; if (!_shelf && _picked) { _picked = nil; for (RTGauge *o in _gauges) o.selected = NO; [self face]; return; } if (d.sample || ![d on:@"safeFace"]) { [self showSafe]; return; }
    __weak typeof(self) me = self; [d check:@"the safe" then:^(BOOL ok) { if (ok) [me showSafe]; else if (RTData.shared.denied) RTData.shared.denied(); }];
}
- (void)showSafe { if (_mode != RTModeHome || _menu || _sheet) return; _toolPage = 0; [self loadTools]; if (!_shelf) _core.showsTools = YES; }
- (NSArray *)toolFor:(NSString *)key {         // nil: an app that is gone, or a shortcut this iPhone doesn't have
    RTData *d = RTData.shared; if ([key hasPrefix:@"app:"]) { RTApp *a = [d safeApp:[key substringFromIndex:4]]; return a ? @[key, a.name, @NO, a] : nil; }
    if ([key hasPrefix:@"run:"]) return @[key, [key substringFromIndex:4], @NO]; if ([key hasPrefix:@"url:"]) return @[key, [[key substringFromIndex:4] componentsSeparatedByString:@"|"].firstObject, @NO];
    if ([key isEqual:@"torch"]) return @[key, @"Torch", @(_torch)]; if ([key isEqual:@"icons"]) return @[key, @[@"Line icons", @"Round icons", @"Original icons"][d.icons], @(d.icons != RTIconsLine)]; if ([key isEqual:@"style"]) return @[key, d.nextStyle[1], @NO]; if ([key isEqual:@"hand"]) return _shelf ? nil : @[key, d.leftHand ? @"Right hand" : @"Left hand", @NO];
    for (NSArray<NSString *> *t in RTData.tools) if ([t[0] isEqual:key]) return @[key, t[1], [RTSystem state:key] ?: @NO]; return nil;
}
- (void)loadTools {
    NSMutableArray *all = [NSMutableArray new]; for (NSString *k in RTData.shared.safeKeys) { NSArray *t = [self toolFor:k]; if (t) [all addObject:t]; } NSUInteger room = _shelf ? 7 : 6; NSMutableArray *page = all;
    if (all.count > room) { NSUInteger per = room - 1, pages = (all.count + per - 1) / per, at = _toolPage % pages; page = [[all subarrayWithRange:NSMakeRange(at * per, MIN(per, all.count - at * per))] mutableCopy]; [page addObject:@[@"more", [NSString stringWithFormat:@"More %lu/%lu", (unsigned long)at + 1, (unsigned long)pages], @NO]]; }
    NSUInteger mine = ++_toolTurn; dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 20 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{ if (self->_toolTurn == mine && !RTData.shared.sample) [self hideTools]; });      // forgotten open
    if (_shelf) { [page addObject:@[@"close", @"Close", @YES]]; [_reels setTools:page]; } else [_core setTools:page];
}
- (void)shutSafe { _toolTurn++; [self hideTools]; [_status still]; }
- (void)run:(NSString *)key {
    RTData *d = RTData.shared; __weak typeof(self) me = self; [_tick selectionChanged];
    if ([key isEqual:@"close"]) { [self hideTools]; return; } if ([key isEqual:@"more"]) { _toolPage++; [self loadTools]; return; }
    if ([key hasPrefix:@"app:"]) { [self hideTools]; [d openSafe:[key substringFromIndex:4]]; [self homeSoon]; return; }
    if ([key hasPrefix:@"run:"] || [key hasPrefix:@"url:"]) {
        [self hideTools]; NSString *rest = [key substringFromIndex:4], *address = rest; if ([key hasPrefix:@"run:"]) address = [@"shortcuts://run-shortcut?name=" stringByAppendingString:[rest stringByAddingPercentEncodingWithAllowedCharacters:NSCharacterSet.alphanumericCharacterSet] ?: @""]; else { NSRange cut = [rest rangeOfString:@"|"]; if (cut.location != NSNotFound) address = [rest substringFromIndex:NSMaxRange(cut)]; }
        [RTSystem openAddress:address failed:^{ [me say:@"It didn't open"]; }]; return;
    }
    if ([@[@"dark", @"power", @"wifi", @"bluetooth", @"airplane", @"rotation"] containsObject:key]) { if (![RTSystem flip:key]) { [self say:@"Not on this iOS"]; return; } dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ if (self->_reels.showsTools || self->_core.showsTools) [me loadTools]; }); return; }
    if ([key isEqual:@"lock"] || [key isEqual:@"shot"]) { [self hideTools]; dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(.45 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ if (![RTSystem flip:key]) [me say:@"Not on this iOS"]; }); return; }
    if (_mode != RTModeHome) [self show:RTModeHome];
    if ([key isEqual:@"respring"]) [RTSystem respring];
    else if ([key isEqual:@"uicache"]) { [self hideTools]; [self say:@"Running uicache"]; [RTSystem uicache:^(NSString *r) { [me say:r]; }]; }
    else if ([key isEqual:@"torch"]) { _torch = [RTSystem toggleTorch]; [self loadTools]; }
    else if ([key isEqual:@"hand"]) { d.leftHand = !d.leftHand; [self refresh]; [self loadTools]; }
    else if ([key isEqual:@"icons"]) { d.icons = (d.icons + 1) % 3; [self refresh]; [self loadTools]; }
    else if ([key isEqual:@"theme"]) { NSMutableArray *ids = [NSMutableArray new]; for (NSArray *t in [RTStyles() arrayByAddingObjectsFromArray:RTThemes()]) [ids addObject:t[0]]; NSUInteger at = [ids indexOfObject:RTThemeNow()]; RTSetPref(@"themeAuto", nil); RTSetPref(@"theme", ids[at == NSNotFound ? 0 : (at + 1) % ids.count]); [self tellReload]; }
    else if ([key isEqual:@"settings"]) { [self hideTools]; [RTSystem openAddress:@"prefs:root=Rotor" failed:^{ RTLog(@"settings page didn't open"); [RTData.shared open:@"com.apple.Preferences"]; }]; }
    else if ([key isEqual:@"style"]) { [self hideTools]; d.style = d.nextStyle[0]; [self tellReload]; }
    else if ([key isEqual:@"stock"]) { [self hideTools]; d.enabled = NO; [self tellReload]; }
    else if ([key isEqual:@"log"]) [self copyLog];
}
- (void)tellReload { CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(), CFSTR(RT_RELOAD), NULL, NULL, YES); }
- (void)say:(NSString *)text { [_core flash:text]; [_reels flash:text]; }
- (void)toast:(NSString *)text { [self toast:text symbol:@"lock.fill"]; }
- (void)toast:(NSString *)text symbol:(NSString *)symbol {     // one message at a time
    if (_toast) { if ([symbol isEqual:@"lock.fill"]) return; [_toast removeFromSuperview]; _toast = nil; }
    UILabel *l = [UILabel new]; l.text = text; l.font = RTFont(17, UIFontWeightBold); l.textColor = RTInk; [l sizeToFit]; UIImageView *i = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:symbol withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:16 weight:UIImageSymbolWeightBold]]]; i.tintColor = RTInk; BOOL bad = ![symbol isEqual:@"checkmark"]; l.lineBreakMode = NSLineBreakByTruncatingTail; if (l.bounds.size.width > 330) l.bounds = CGRectMake(0, 0, 330, l.bounds.size.height);
    CGFloat w = l.bounds.size.width + i.bounds.size.width + 50; UIView *t = [[UIView alloc] initWithFrame:CGRectMake((430 - w) / 2, _height * .5 - 25, w, 50)]; t.backgroundColor = bad ? RTHot : RTWheel; t.layer.cornerRadius = 25; t.layer.borderWidth = bad ? 0 : 2; t.layer.borderColor = RTInk.CGColor; t.userInteractionEnabled = NO; i.center = CGPointMake(20 + i.bounds.size.width / 2, 25); l.center = CGPointMake(w - 20 - l.bounds.size.width / 2, 25); [t addSubview:i]; [t addSubview:l]; [_stage addSubview:t]; _toast = t;
    [[UINotificationFeedbackGenerator new] notificationOccurred:bad ? UINotificationFeedbackTypeError : UINotificationFeedbackTypeSuccess]; UIAccessibilityPostNotification(UIAccessibilityAnnouncementNotification, text); t.alpha = 0; t.transform = CGAffineTransformMakeScale(.85, .85);
    [UIView animateWithDuration:.28 delay:0 usingSpringWithDamping:.7 initialSpringVelocity:0 options:0 animations:^{ t.alpha = 1; t.transform = CGAffineTransformIdentity; } completion:nil];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ [UIView animateWithDuration:.3 animations:^{ t.alpha = 0; } completion:^(BOOL g) { [t removeFromSuperview]; if (self->_toast == t) self->_toast = nil; }]; });
}
- (void)copyLog { UIPasteboard.generalPasteboard.string = [NSString stringWithFormat:@"Rotor %s, iOS %@\n%@", RT_VERSION, UIDevice.currentDevice.systemVersion, RTLogText()]; [_tick selectionChanged]; [self say:@"Log copied"]; }
- (void)picked:(RTNote *)n reminder:(BOOL)reminder { if (reminder && n.source) { [_tick selectionChanged]; [RTData.shared finish:n]; return; } if (_shelf) [self closeFeed]; else _feed.open = NO; [RTData.shared open:n.bid]; }

#pragma mark - All apps

static BOOL RTMine(RTApp *a) { NSString *b = a.bid.lowercaseString; return [b containsString:@"nextsolution"] || [b containsString:@"nextjailbreak"] || [b containsString:@"zeshan"] || [a.name hasPrefix:@"Nex"]; }
static NSString *RTDay(NSDate *d, NSString *format) { NSDateFormatter *f = [NSDateFormatter new]; f.locale = [NSLocale localeWithLocaleIdentifier:@"en_GB"]; f.dateFormat = format; return [f stringFromDate:d]; }
static NSString *RTInstalled(NSDate *d) {
    if (!d) return @"Install date not known"; NSCalendar *c = NSCalendar.currentCalendar; if ([c isDateInToday:d]) return [@"Installed today, " stringByAppendingString:[NSDateFormatter localizedStringFromDate:d dateStyle:NSDateFormatterNoStyle timeStyle:NSDateFormatterShortStyle]]; if ([c isDateInYesterday:d]) return @"Installed yesterday";
    return [@"Installed " stringByAppendingString:RTDay(d, -d.timeIntervalSinceNow < 6 * 86400 ? @"EEEE" : [c isDate:d equalToDate:NSDate.date toUnitGranularity:NSCalendarUnitYear] ? @"d MMMM" : @"d MMMM yyyy")];
}
- (void)groupRows:(NSArray<RTApp *> *)rows {      // the New tab has a title above the first app of each group
    if (_filter != 1) { _groups = nil; return; } NSMutableArray *all = [NSMutableArray new]; NSString *last = nil;
    for (RTApp *a in rows) { NSString *g = !a.added ? @"Date not known" : [NSCalendar.currentCalendar isDateInToday:a.added] ? @"Today" : -a.added.timeIntervalSinceNow < 7 * 86400 ? @"This week" : @"Earlier"; [all addObject:[g isEqual:last] ? @"" : g]; last = g; } _groups = all;
}
- (void)placeFresh {      // A to Z starts with the apps of the last seven days
    NSArray<RTApp *> *apps = _filter == 0 ? RTData.shared.fresh : nil; __weak typeof(self) me = self; if (!apps.count) { if (_table.tableHeaderView) _table.tableHeaderView = nil; _headTall = 0; return; }
    if (!_fresh) { _fresh = [[RTFresh alloc] initWithFrame:CGRectMake(0, 0, 430, 120)]; _fresh.picked = ^(RTApp *a) { [me openRow:a]; }; }
    [_fresh show:apps]; if (_table.tableHeaderView != _fresh) _table.tableHeaderView = _fresh; _headTall = 120;
}
- (void)loadRows {
    RTData *d = RTData.shared; NSMutableArray *rows = [NSMutableArray new];
    if (_filter == 1) [rows addObjectsFromArray:d.installed]; else if (_filter == 2) { for (NSString *b in d.recents) if ([d app:b]) [rows addObject:[d app:b]]; } else for (RTApp *a in d.apps) if (_filter == 0 || RTMine(a)) [rows addObject:a];
    [self placeFresh]; [self groupRows:rows];
    _rows = [rows copy]; NSArray *letters = [NSOrderedSet orderedSetWithArray:[d.apps valueForKey:@"letter"]].array;
    if (![letters isEqualToArray:_letters]) {
        _letters = letters; for (UILabel *l in _ring) [l removeFromSuperview]; [_ring removeAllObjects];
        for (NSString *t in letters) { UILabel *l = [[UILabel alloc] initWithFrame:CGRectMake(0, 0, 38, 38)]; l.text = t; l.textAlignment = NSTextAlignmentCenter; l.layer.cornerRadius = 19; l.clipsToBounds = YES; l.hidden = _mode != RTModeAll; [_ring addObject:l]; if (_shelf) { l.layer.cornerRadius = 10; l.userInteractionEnabled = NO; [_slide addSubview:l]; } else [_wheel insertSubview:l aboveSubview:_dial]; }
    }
    if (![_letters containsObject:_letter ?: @""]) _letter = _letters.firstObject;
    [_table reloadData]; [self placeRing]; for (NSUInteger i = 0; i < 4; i++) { BOOL on = (NSInteger)i == _filter; UIColor *c = [self on:NO]; _filters[i].backgroundColor = on ? c : UIColor.clearColor; [_filters[i] setTitleColor:on ? RTMarkOn(c) : c forState:UIControlStateNormal]; }
}
- (void)placeRing {
    UIColor *ink = [self on:YES], *mark = RTMarkOn(ink);
    NSInteger n = _ring.count, at = [_letters indexOfObject:_letter ?: @""]; _big.text = _filter == 0 && _letter ? _letter : @"";
    if (_shelf) {      // one row; the chosen letter stands above the others as a key
        _big.text = @""; for (NSInteger i = 0; i < n; i++) { BOOL on = i == at && _filter == 0; UILabel *l = _ring[i]; l.center = CGPointMake(22 + (n > 1 ? 386.0 * i / (n - 1) : 193), on ? 21 : 48); l.backgroundColor = on ? ink : UIColor.clearColor; l.textColor = on ? mark : ink; l.font = RTMono(on ? 24 : 14, UIFontWeightHeavy); l.layer.zPosition = on; } return;
    }
    for (NSInteger i = 0; i < n; i++) {
        NSInteger d = i - at; BOOL on = d == 0 && _filter == 0; UILabel *l = _ring[i]; l.center = [_dial point:188 + (n > 1 ? 74.0 * i / (n - 1) : 37) + (d ? (d > 0 ? 1.8 : -1.8) : 0) radius:322];
        l.backgroundColor = on ? ink : UIColor.clearColor; l.textColor = on ? mark : ink; l.font = RTMono(on ? 24 : labs(d) < 2 ? 19 : 16, UIFontWeightHeavy); l.layer.zPosition = on;
    }
}
- (void)filter:(NSInteger)i { [_tick selectionChanged]; _filter = i; _letter = _letters.firstObject; [self loadRows]; [_table setContentOffset:CGPointZero animated:NO]; }
- (void)scrub:(CGFloat)p {
    if (!_letters.count) return; NSString *l = _letters[lround(p * (_letters.count - 1))]; if ([l isEqualToString:_letter] && _filter == 0) return;
    if (_filter) { _filter = 0; [self loadRows]; }
    _letter = l; [_tick selectionChanged]; [self placeRing];
    NSUInteger row = [_rows indexOfObjectPassingTest:^BOOL(RTApp *a, NSUInteger i, BOOL *stop) { return [a.letter isEqualToString:l]; }]; if (row != NSNotFound) [_table setContentOffset:CGPointMake(0, row ? _headTall + row * 54.0 : 0) animated:NO];
}
- (void)scrollViewDidScroll:(UIScrollView *)s {
    if (s != _table || _filter || !_rows.count || !(s.dragging || s.decelerating)) return;
    NSInteger row = MAX(0, MIN((NSInteger)_rows.count - 1, (NSInteger)((s.contentOffset.y + 8 - _headTall) / 54))); NSString *l = _rows[row].letter; if (![l isEqualToString:_letter]) { _letter = l; [self placeRing]; }
}
- (NSInteger)tableView:(UITableView *)t numberOfRowsInSection:(NSInteger)s { return _rows.count; }
- (NSString *)groupAt:(NSInteger)row { return row < (NSInteger)_groups.count && _groups[row].length ? _groups[row] : nil; }
- (CGFloat)tableView:(UITableView *)t heightForRowAtIndexPath:(NSIndexPath *)p { return [self groupAt:p.row] ? 86 : 54; }
- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)p {
    RTAppCell *c = [t dequeueReusableCellWithIdentifier:@"a" forIndexPath:p]; c.backgroundColor = UIColor.clearColor; if (p.row >= (NSInteger)_rows.count) return c; RTApp *a = _rows[p.row]; BOOL head = _filter == 0 && (p.row == 0 || ![_rows[p.row - 1].letter isEqualToString:a.letter]);
    [c showApp:a head:head ? a.letter : nil]; [c setGroup:[self groupAt:p.row] note:_filter == 1 ? RTInstalled(a.added) : nil fresh:_filter == 1 && [RTData.shared isUnopened:a]]; NSString *bid = a.bid; c.starred = ^{ [RTData.shared toggleFavorite:bid]; }; return c;
}
- (void)tableView:(UITableView *)t didSelectRowAtIndexPath:(NSIndexPath *)p {
    if (p.row >= (NSInteger)_rows.count) return;
    [self openRow:_rows[p.row]];
}
- (void)openRow:(RTApp *)a { [_tick selectionChanged]; [RTData.shared open:a.bid]; [self homeSoon]; }
#pragma mark Holding an app, or swiping it up

- (BOOL)menuOf:(RTApp *)a in:(RTSection *)n lift:(UIView *)lift key:(CGRect)key from:(UIView *)from {      // n: the shelf or ring it is on, nil in All apps and search. a: nil when n is a folder that is held itself
    if (_menu || _sheet || RTData.shared.sample || [a.bid hasPrefix:@"cmd:"] || !self.view.window) return NO; __weak typeof(self) me = self; NSString *bid = a.bid; UIView *host = self.view.superview ?: self.view; NSMutableArray<RTAction *> *all = a ? [RTIconActions(bid, host, [host convertRect:key fromView:from]) mutableCopy] : [NSMutableArray new];
    for (RTAction *x in all) if (x.group < 2) { void (^run)(void) = x.run; BOOL opens = !x.group; x.run = ^{ [RTData.shared prove:bid then:^(BOOL ok) { if (!ok) { if (RTData.shared.denied) RTData.shared.denied(); return; } if (opens) [RTData.shared used:bid]; run(); }]; }; }
    if (a) [all addObject:[RTAction title:@"Move to the safe" symbol:@"lock.fill" group:2 run:^{ [RTData.shared setSafe:YES bid:bid]; if (n) [RTData.shared tidy:n]; [me toast:RTData.shared.shelves ? @"In the safe, behind the clock" : @"In the safe, in the middle of the dial" symbol:@"lock.fill"]; }]];
    if (!a) {
        if (!n.folder) return NO; NSString *mark = n.mark; [all addObject:[RTAction title:@"Rename" symbol:@"pencil" group:0 run:^{ RTSection *f = [RTData.shared folderAt:mark]; if (f) [me nameFolder:f]; }]]; [all addObject:[RTAction title:@"Move apps" symbol:@"arrow.up.and.down.and.arrow.left.and.right" group:2 run:^{ [me edit:YES]; }]];
        RTAction *open = [RTAction title:@"Ungroup" symbol:@"square.grid.2x2" group:2 run:^{ RTSection *f = [RTData.shared folderAt:mark]; if (f) [RTData.shared ungroup:f]; }]; open.hot = YES; [all addObject:open];
    } else if (n) {
        if (_shelf) [all addObject:[RTAction title:@"Move apps" symbol:@"arrow.up.and.down.and.arrow.left.and.right" group:2 run:^{ [me edit:YES]; }]];
        RTAction *off = [RTAction title:n.folder ? @"Remove from folder" : _own ? @"Remove from section" : _shelf ? @"Remove from shelf" : @"Remove from ring" symbol:@"minus.circle" group:2 run:^{ [RTData.shared remove:bid from:n]; [RTData.shared tidy:n]; }]; off.hot = YES; [all addObject:off];
    } else if (_mode == RTModeAll && a.kind != RTKindSystem) { RTAction *gone = [RTAction title:@"Delete app" symbol:@"trash" group:2 run:^{ [me warn]; [me askAbout:a]; }]; gone.hot = YES; [all addObject:gone]; }
    if (!all.count) return NO; [[UIImpactFeedbackGenerator new] impactOccurred]; CGPoint middle = [_stage convertPoint:lift.center fromView:from]; lift.center = middle;
    RTMenu *m = [[RTMenu alloc] initWithFrame:CGRectMake(0, 0, 430, _height) actions:all key:[_stage convertRect:key fromView:from] lift:lift bottom:_height - MAX(_mode == RTModeSearch ? _keyboard + 8 : 0, 24)]; m.center = _stage.center; m.transform = _stage.transform; m.closed = ^{ [me closeMenu]; };
    [self.view addSubview:m]; _menu = m; RTSoften(_stage, YES); [m open]; return YES;
}
- (void)closeMenu { RTMenu *m = _menu; if (!m) return; _menu = nil; RTSoften(_stage, NO); [m close]; }
- (BOOL)flick:(RTApp *)a key:(CGRect)key from:(UIView *)from {
    if (_menu || _sheet || RTData.shared.sample || ![RTData.shared on:@"flickUp"]) return NO; UIView *host = self.view.superview ?: self.view; void (^go)(void) = RTIconSwipeUp(a.bid, host, [host convertRect:key fromView:from]); if (!go) return NO;
    [RTData.shared prove:a.bid then:^(BOOL ok) { if (ok) go(); else if (RTData.shared.denied) RTData.shared.denied(); }]; return YES;
}
- (UIView *)copyOf:(UIView *)v key:(CGRect *)key {      // a row, on a plate of its own
    CGRect r = CGRectInset([_stage convertRect:v.bounds fromView:v], 4, 0); *key = r; UIView *box = [[UIView alloc] initWithFrame:r], *in = [v snapshotViewAfterScreenUpdates:NO]; box.backgroundColor = v == _hero ? UIColor.clearColor : RTSolid; box.layer.cornerRadius = v == _hero ? 24 : 16; in.frame = CGRectMake(-4, 0, r.size.width + 8, r.size.height); UIView *cut = [[UIView alloc] initWithFrame:box.bounds]; cut.clipsToBounds = YES; cut.layer.cornerRadius = box.layer.cornerRadius; if (in) [cut addSubview:in]; [box addSubview:cut]; return box;
}
- (void)foundHeld:(UILongPressGestureRecognizer *)g {      // in search
    if (g.state != UIGestureRecognizerStateBegan) return; RTApp *a = g.view == _hero ? _found.firstObject : ((RTRow *)g.view).app; if (!a) return; CGRect key; UIView *lift = [self copyOf:g.view key:&key]; [self menuOf:a in:nil lift:lift key:key from:_stage];
}

#pragma mark Deleting an app
// Only in All apps, from the menu of a held row.

- (void)warn { _asked.backgroundColor = [RTHot colorWithAlphaComponent:.2]; }
- (void)hold:(RTApp *)a row:(UIView *)row key:(CGRect)key { UIView *lift = nil; if (row) lift = [self copyOf:row key:&key]; else { RTHole *h = [[RTHole alloc] initWithSize:50 back:RTKeyBack tint:RTKeyFront]; [h showApp:a]; h.center = CGPointMake(CGRectGetMidX(key), CGRectGetMidY(key)); lift = h; } if (![self menuOf:a in:nil lift:lift key:key from:_stage]) { [[UIImpactFeedbackGenerator new] impactOccurred]; [self warn]; [self askAbout:a]; } }

- (void)rowHeld:(UILongPressGestureRecognizer *)g {
    if (g.state != UIGestureRecognizerStateBegan || _sheet || _menu) return; _asked = nil; NSIndexPath *p = [_table indexPathForRowAtPoint:[g locationInView:_table]]; if (!p) { RTApp *a = _headTall > 0 ? [_fresh appAt:g] : nil; if (a) [self hold:a row:nil key:[_stage convertRect:[_fresh keyAt:g] fromView:_fresh]]; return; } if (p.row >= (NSInteger)_rows.count) return;
    _asked = [_table cellForRowAtIndexPath:p]; [self hold:_rows[p.row] row:_asked key:[_stage convertRect:_asked.bounds fromView:_asked]];
}
- (void)askAbout:(RTApp *)a {
    BOOL can = a.kind == RTKindNormal; __weak typeof(self) me = self; NSString *bid = a.bid, *title = can ? [NSString stringWithFormat:@"Delete %@?", a.name] : [a.name stringByAppendingString:a.kind == RTKindSystem ? @" stays" : @" is a package"];
    NSString *text = can ? @"The app and everything saved in it are removed from this iPhone." : a.kind == RTKindSystem ? @"It is part of iOS, so it can’t be deleted." : @"It was installed with a package manager. Remove it there, for example in Sileo.";
    UIView *shade = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 430, _height)]; shade.backgroundColor = [UIColor colorWithWhite:0 alpha:.55]; [shade addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(closeSheet)]];
    UILabel *head = [UILabel new], *body = [UILabel new]; head.text = title; head.font = RTFont(22, UIFontWeightBold); head.textColor = RTText; body.text = text; body.font = RTFont(16, UIFontWeightRegular); body.textColor = RTDim; for (UILabel *l in @[head, body]) { l.numberOfLines = 0; l.textAlignment = NSTextAlignmentCenter; }
    CGFloat w = 366, a1 = ceil([head sizeThatFits:CGSizeMake(w, 200)].height), a2 = ceil([body sizeThatFits:CGSizeMake(w, 200)].height), y = 24; head.frame = CGRectMake(20, y, w, a1); y += a1 + 8; body.frame = CGRectMake(20, y, w, a2); y += a2 + 20;
    UIView *card = [[UIView alloc] initWithFrame:CGRectZero]; card.backgroundColor = RTSolid; card.layer.cornerRadius = 30; card.layer.borderWidth = 1.5; card.layer.borderColor = RTLine.CGColor; [card addSubview:head]; [card addSubview:body]; [card addGestureRecognizer:[UITapGestureRecognizer new]];
    if (can) { UIButton *go = RTButton(@"Delete app", nil, 17, RTInk, ^{ [me closeSheet]; [me eraseApp:bid]; }); go.backgroundColor = RTHot; go.layer.cornerRadius = 26; go.frame = CGRectMake(20, y, w, 52); [card addSubview:go]; y += 60; }
    UIButton *keep = RTButton(can ? @"Keep it" : @"OK", nil, 17, RTText, ^{ [me closeSheet]; }); keep.backgroundColor = RTLine; keep.layer.cornerRadius = 26; keep.frame = CGRectMake(20, y, w, 52); [card addSubview:keep]; y += 72;
    card.frame = CGRectMake(12, _height - y - 16, 406, y); [shade addSubview:card]; [_stage addSubview:shade]; _sheet = shade; shade.alpha = 0; card.transform = CGAffineTransformMakeTranslation(0, y + 30); UIAccessibilityPostNotification(UIAccessibilityScreenChangedNotification, head);
    [UIView animateWithDuration:.38 delay:0 usingSpringWithDamping:.82 initialSpringVelocity:0 options:UIViewAnimationOptionAllowUserInteraction animations:^{ shade.alpha = 1; card.transform = CGAffineTransformIdentity; } completion:nil];
}
- (void)nameFolder:(RTSection *)f {      // a small card above the keyboard
    if (_sheet || _menu || RTData.shared.sample || !f) return; __weak typeof(self) me = self; NSString *mark = f.mark; UIView *shade = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 430, _height)]; shade.backgroundColor = [UIColor colorWithWhite:0 alpha:.5]; [shade addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(closeSheet)]];
    UIView *card = [[UIView alloc] initWithFrame:CGRectMake(12, round(_height * .28), 406, 188)]; card.backgroundColor = RTSolid; card.layer.cornerRadius = 30; card.layer.borderWidth = 1.5; card.layer.borderColor = RTLine.CGColor; [card addGestureRecognizer:[UITapGestureRecognizer new]];
    UILabel *head = [[UILabel alloc] initWithFrame:CGRectMake(20, 16, 366, 28)]; head.text = @"Folder name"; head.font = RTFont(20, UIFontWeightBold); head.textColor = RTText; [card addSubview:head];
    UITextField *t = [[UITextField alloc] initWithFrame:CGRectMake(20, 52, 366, 52)]; t.text = f.name; t.font = RTFont(19, UIFontWeightSemibold); t.textColor = RTText; t.tintColor = RTWheel; t.backgroundColor = RTLine; t.layer.cornerRadius = 16; t.leftView = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 16, 10)]; t.leftViewMode = UITextFieldViewModeAlways; t.clearButtonMode = UITextFieldViewModeWhileEditing; t.returnKeyType = UIReturnKeyDone; t.autocapitalizationType = UITextAutocapitalizationTypeWords; t.autocorrectionType = UITextAutocorrectionTypeNo; t.keyboardAppearance = RTLightPage() ? UIKeyboardAppearanceLight : UIKeyboardAppearanceDark; t.accessibilityLabel = @"Folder name"; [card addSubview:t]; __weak UITextField *field = t;
    void (^save)(void) = ^{ NSString *name = field.text; RTSection *now = [RTData.shared folderAt:mark]; [me closeSheet]; if (now) [RTData.shared rename:now to:name]; }; [t addAction:[UIAction actionWithHandler:^(UIAction *x) { save(); }] forControlEvents:UIControlEventEditingDidEndOnExit];
    UIButton *no = RTButton(@"Cancel", nil, 17, RTText, ^{ [me closeSheet]; }), *yes = RTButton(@"Save", nil, 17, RTInk, save); no.backgroundColor = RTLine; yes.backgroundColor = RTWheel; no.layer.cornerRadius = yes.layer.cornerRadius = 25; no.frame = CGRectMake(20, 118, 178, 50); yes.frame = CGRectMake(208, 118, 178, 50); [card addSubview:no]; [card addSubview:yes];
    [shade addSubview:card]; [_stage addSubview:shade]; _sheet = shade; shade.alpha = 0; [UIView animateWithDuration:.2 animations:^{ shade.alpha = 1; }]; [t becomeFirstResponder]; [t selectAll:nil];
}
- (void)closeSheet { UIView *s = _sheet; if (!s) return; _sheet = nil; [s endEditing:YES]; _asked.backgroundColor = UIColor.clearColor; s.userInteractionEnabled = NO; [UIView animateWithDuration:.22 animations:^{ s.alpha = 0; s.subviews.lastObject.transform = CGAffineTransformMakeTranslation(0, 260); } completion:^(BOOL f) { [s removeFromSuperview]; }]; }
- (void)eraseApp:(NSString *)bid {
    NSString *name = [RTData.shared app:bid].name ?: @"App"; __weak typeof(self) me = self;
    [RTData.shared prove:bid then:^(BOOL ok) { if (!ok) { [me toast:@"Unauthorized"]; return; } [RTData.shared erase:bid then:^(BOOL gone) { [me toast:gone ? [name stringByAppendingString:@" deleted"] : [NSString stringWithFormat:@"%@ couldn’t be deleted", name] symbol:gone ? @"checkmark" : @"exclamationmark.triangle.fill"]; }]; }];
}
- (void)homeSoon { dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(.7 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ [self show:RTModeHome]; }); }

#pragma mark - Search

- (void)keyboard:(NSNotification *)n {
    if (_mode != RTModeSearch) { _keyboard = 0; return; }
    CGRect end = [self.view convertRect:[n.userInfo[UIKeyboardFrameEndUserInfoKey] CGRectValue] fromView:nil]; BOOL hiding = [n.name isEqualToString:UIKeyboardWillHideNotification];
    _keyboard = hiding ? 0 : MAX(0, (_size.height - end.origin.y) / _scale); double time = [n.userInfo[UIKeyboardAnimationDurationUserInfoKey] doubleValue]; NSUInteger curve = [n.userInfo[UIKeyboardAnimationCurveUserInfoKey] unsignedIntegerValue];
    [UIView animateWithDuration:time delay:0 options:curve << 16 | UIViewAnimationOptionBeginFromCurrentState animations:^{ [self placeSearch]; } completion:nil];
}
- (void)placeSearch {
    CGFloat top = _top ?: 60, bottom = _height - MAX(_keyboard, 34) - 8; _bar.frame = CGRectMake(10, bottom - 54, 410, 54); BOOL any = _found.count > 0; _hero.hidden = !any; CGFloat y = bottom - 54 - 8;
    if (any) { y -= 132; _hero.frame = CGRectMake(10, y, 410, 132); BOOL command = [_found[0].bid hasPrefix:@"cmd:"]; _heroStar.hidden = command; _heroOpen.frame = CGRectMake(12, 76, command ? 386 : 240, 46); _heroStar.frame = CGRectMake(260, 76, 138, 46); y -= 8; }
    _count.frame = CGRectMake(24, top, 260, 44); _close.frame = CGRectMake(340, top, 80, 44);
    for (NSUInteger i = 0; i < _results.count; i++) { RTRow *r = _results[i]; y -= 52; BOOL fits = i + 1 < _found.count && y >= top + 44; r.hidden = !fits; if (fits) { r.app = _found[i + 1]; r.frame = CGRectMake(14, y, 402, 52); } }
}
- (void)typed {
    RTData *d = RTData.shared; NSString *q = [_field.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet]; NSMutableArray *found = [NSMutableArray new];
    if (!q.length) { for (NSString *b in d.recents) if ([d app:b]) [found addObject:[d app:b]]; if (!found.count) [found addObjectsFromArray:[d appsIn:d.shownSections.firstObject]]; }
    else {
        NSStringCompareOptions o = NSCaseInsensitiveSearch | NSDiacriticInsensitiveSearch; NSMutableDictionary *rank = [NSMutableDictionary new];
        for (RTApp *a in [d.apps arrayByAddingObjectsFromArray:_commands]) {
            NSRange r = [a.name rangeOfString:q options:o]; if (r.location == NSNotFound) continue;
            NSUInteger recent = [d.recents indexOfObject:a.bid]; BOOL word = r.location == 0 || [a.name characterAtIndex:r.location - 1] == ' ';
            rank[a.bid] = @((r.location == 0 ? 0 : word ? 100 : 200) + (recent == NSNotFound ? 50 : recent) + ([d isFavorite:a.bid] ? 0 : 10)); [found addObject:a];
        }
        [found sortUsingComparator:^NSComparisonResult(RTApp *a, RTApp *b) { return [rank[a.bid] compare:rank[b.bid]] ?: [a.name localizedCaseInsensitiveCompare:b.name]; }];
    }
    _found = found; RTApp *first = found.firstObject; if (first) { [_heroHole showApp:first]; _heroName.text = first.name; [_heroOpen setTitle:[first.bid hasPrefix:@"cmd:"] ? @"Run" : @"Open" forState:UIControlStateNormal]; [_heroStar setTitle:[d isFavorite:first.bid] ? @"Unstar" : @"Star" forState:UIControlStateNormal]; }
    _count.text = !q.length ? @"Recent" : found.count == 1 ? @"1 match" : [NSString stringWithFormat:@"%lu matches", (unsigned long)found.count]; [self placeSearch];
}
- (void)choose:(RTApp *)a { if (!a) return; [_field resignFirstResponder]; if ([a.bid hasPrefix:@"cmd:"]) { [self run:[a.bid substringFromIndex:4]]; return; } [_tick selectionChanged]; [RTData.shared open:a.bid]; _back = RTModeHome; [self homeSoon]; }
- (void)rowTapped:(RTRow *)r { [self choose:r.app]; }
- (void)openFirst { [self choose:_found.firstObject]; }
- (void)starFirst { RTApp *a = _found.firstObject; if (a) { [_tick selectionChanged]; [RTData.shared toggleFavorite:a.bid]; [self typed]; } }
- (BOOL)textFieldShouldReturn:(UITextField *)f { [self openFirst]; return NO; }

#pragma mark - Changes

- (void)refresh {
    if (!self.isViewLoaded || _size.width < 10) return;
    if (_left != RTData.shared.leftHand) [self place]; else { [_dial reload]; [_shelves reload]; [self showOptions]; }
    [_feed reload]; if (_mode == RTModeAll) { CGPoint at = _table.contentOffset; [self loadRows]; _table.contentOffset = at; } else if (_mode == RTModeSearch) [self typed];
}
- (void)scene:(NSString *)name {
    if ([name isEqual:@"home"]) { [self goHome]; return; } if ([name isEqual:@"menu"]) { for (UIView *v in @[_shelves ?: _dial]) [v performSelector:@selector(showMenu)]; return; }
    if (_shelf && [name isEqual:@"social"]) { [_shelves climb:1]; [_shelves move:2 shelf:1]; [_shelves move:-2 shelf:2]; [_shelves move:1 shelf:-1]; return; } if (_shelf && [name isEqual:@"folder"]) { [_shelves openFolder]; return; } if (_shelf && [name isEqual:@"feed"]) { [self lineTapped]; return; }
    if (_own && [name isEqual:@"drag"]) { for (RTApp *a in RTData.shared.apps) { CGPoint p = [_shelves middleOf:a.bid]; if (p.x < 0) continue; [_shelves liftAt:p]; [_shelves dragTo:CGPointMake(200, _shelves.bounds.size.height / 2)]; break; } return; } if ([name isEqual:@"drag"]) { for (RTApp *a in RTData.shared.apps) { CGPoint p = [_shelves middleOf:a.bid]; if (p.x < 0 || p.y > 200) continue; [_shelves liftAt:p]; [_shelves dragTo:CGPointMake(180, 262)]; break; } return; } if ([name isEqual:@"fresh"]) { [self show:RTModeAll]; return; } if ([name isEqual:@"new"]) { [self show:RTModeAll]; [self filter:1]; return; }
    if ([name isEqual:@"all"]) { [self show:RTModeAll]; [self scrub:.5]; } else if ([name isEqual:@"search"]) { [self show:RTModeSearch]; _field.text = @"ne"; [self typed]; }
    else if ([name isEqual:@"social"]) { [_dial spin:1 ring:0]; [_dial spin:-3 ring:1]; [_dial spin:4 ring:2]; } else if ([name isEqual:@"last"]) [_dial spin:-2 ring:2]; else if ([name isEqual:@"folder"]) [_dial openFolder]; else if ([name isEqual:@"locked"]) [self toast:@"Unauthorized"]; else if ([name isEqual:@"tools"]) [self showSafe]; else if ([name isEqual:@"left"]) { RTData.shared.leftHand = YES; [self refresh]; [self coreTapped]; }
    else if ([name isEqual:@"gauge"]) { [self gaugeTapped:_gauges.lastObject]; _feed.showsReminders = YES; } else if ([name isEqual:@"feed"]) _feed.open = YES; else if ([name isEqual:@"edit"]) [self edit:YES];
}
@end
