// Shelves, the second home style: one shelf for each section. A shelf moves sideways by itself, the stack moves up and down, and neither ends.
// A folder opens as a drawer under its shelf. Nothing here runs while the screen is still.
#import "Rotor.h"

static CGFloat kPitch = 86, kLead = 0;       // set with the theme: rounded shelves are a little narrower
static const CGFloat kRow = 108, kDrawer = 118, kKeyWide = 58, kKeyTall = 50; // one app's place (above), a shelf, an open folder, a key
static NSInteger RTWrap(NSInteger a, NSInteger n) { return n ? ((a % n) + n) % n : 0; }

@implementation RTGlide
- (BOOL)move:(CGFloat)dt {                     // NO when it rests
    if (_held || (_at == _to && !_v)) return NO; int n = MAX(1, (int)ceil(dt / .006)); CGFloat h = dt / n;
    for (int i = 0; i < n; i++) { _v += (130 * (_to - _at) - 19 * _v) * h; _at += _v * h; }
    if (fabs(_to - _at) < .15 && fabs(_v) < 3) { _at = _to; _v = 0; } return YES;
}
- (void)let:(CGFloat)step { _held = NO; _v = MAX(-4200, MIN(4200, _v)); _to = round((_at + _v * .3) / step) * step; }
- (void)shift:(CGFloat)d { _at += d; _to += d; }      // the same picture at another place of an endless row
- (void)rest:(CGFloat)step { _held = NO; _v = 0; _at = _to = round(_at / step) * step; }
@end

@implementation RTPlace
- (NSString *)ident { return self.app ? self.app.bid : self.folder.mark; }
@end

@interface RTShelf : NSObject
@property(nonatomic, copy) NSString *key, *name;
@property(nonatomic, strong) NSArray *places;  // RTPlace, or NSNull for an empty place
@property(nonatomic, strong) RTGlide *glide;
@property(nonatomic, strong) NSArray<UIColor *> *wash;
@property(nonatomic, strong) UIColor *teeth, *on, *line;
@property(nonatomic, strong) RTSection *section;  // nil: the shelf with the folders
@property(nonatomic) BOOL live;                // it fills itself, so nothing is dropped on it or taken off
@property(nonatomic) BOOL still;               // all of it is on screen: it gives way a little and comes back
@end
@implementation RTShelf
- (RTPlace *)place:(NSInteger)i { id x = self.places.count ? self.places[RTWrap(i, self.places.count)] : nil; return [x isKindOfClass:RTPlace.class] ? x : nil; }
@end

#pragma mark - Key

void RTLift(UILabel *l) { int g = RTGlass(); if (g && g != RTGlassFrosted) { l.shadowColor = [RTHex(0x060828) colorWithAlphaComponent:.5]; l.shadowOffset = CGSizeMake(0, 1); } }      // white text on clear glass

@interface RTKeyTile : UIView
@property(nonatomic, strong) RTPlace *place;
@property(nonatomic) NSInteger index;
- (instancetype)initDark:(BOOL)dark;
- (void)setOn:(UIColor *)color;                // the text on its shelf
- (void)show:(RTPlace *)p editing:(BOOL)editing;
@property(nonatomic) BOOL framed;              // an app rests on it: together they would be a folder
@property(nonatomic) CGFloat headY;            // where the word above it goes; 0: nowhere
@property(nonatomic) BOOL plank;               // it stands on a glass shelf: its name is on the front edge, and the glass mirrors it
@end
@implementation RTKeyTile { UIView *_mirror; CALayer *_twin; UILabel *_head; UIView *_apart, *_dot; CAShapeLayer *_dash; UIColor *_onColor; BOOL _dark; CGFloat _low; UIView *_cap; RTHole *_hole; NSArray<RTHole *> *_minis; UILabel *_name, *_badge; UIImageView *_lock; UIColor *_front; UIView *_box; }
- (instancetype)initDark:(BOOL)dark {          // dark: inside an open folder
    if ((self = [super initWithFrame:CGRectMake(0, 0, kPitch, kKeyTall + 18)])) {
        BOOL smooth = RTSmooth(); UIColor *back = dark ? RTWheel : RTKeyBack; _dark = dark; _low = smooth ? 0 : 2.5; _front = dark ? RTInk : RTKeyFront; _index = NSNotFound; self.userInteractionEnabled = NO; CGFloat x = (kPitch - kKeyWide) / 2;
        _cap = [[UIView alloc] initWithFrame:CGRectMake(x, 0, kKeyWide, kKeyTall)]; _cap.backgroundColor = back; _cap.layer.cornerRadius = smooth ? 17 : 12; _cap.clipsToBounds = YES; if (smooth && !dark && RTKeyLine()) { _cap.layer.borderWidth = 1.5; _cap.layer.borderColor = RTKeyLine().CGColor; } UIView *lip = [[UIView alloc] initWithFrame:CGRectMake(0, kKeyTall - 5, kKeyWide, 5)]; lip.backgroundColor = dark ? RTBlend(RTWheel, RTInk, .42) : RTKeyLip; lip.hidden = smooth; [_cap addSubview:lip]; [self addSubview:_cap];
        _hole = [[RTHole alloc] initWithSize:kKeyTall back:UIColor.clearColor tint:_front]; [self addSubview:_hole];
        _name = [[UILabel alloc] initWithFrame:CGRectMake(2, kKeyTall + 2, kPitch - 4, 16)]; _name.font = RTFont(12, UIFontWeightBold); _name.textColor = dark ? RTPaneText() : RTText; if (!dark) RTLift(_name); _name.textAlignment = NSTextAlignmentCenter; _name.adjustsFontSizeToFitWidth = YES; _name.minimumScaleFactor = .82; _name.lineBreakMode = NSLineBreakByTruncatingTail; [self addSubview:_name];
        _badge = [UILabel new]; _badge.font = RTFont(12, UIFontWeightBold); _badge.textColor = RTEdge; _badge.textAlignment = NSTextAlignmentCenter; _badge.layer.borderWidth = 2; _badge.layer.borderColor = RTEdge.CGColor; _badge.layer.cornerRadius = 10.5; _badge.clipsToBounds = YES; _badge.hidden = YES; [self addSubview:_badge];
        _lock = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"lock.fill" withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:9 weight:UIImageSymbolWeightBold]]]; _lock.frame = CGRectMake(x + kKeyWide - 13, kKeyTall - 14, 18, 18); _lock.contentMode = UIViewContentModeCenter; _lock.backgroundColor = RTPale(.2); _lock.tintColor = RTEdge; _lock.layer.cornerRadius = 9; _lock.layer.borderWidth = 2; _lock.layer.borderColor = RTEdge.CGColor; _lock.hidden = YES; [self addSubview:_lock];
        self.isAccessibilityElement = YES; self.accessibilityTraits = UIAccessibilityTraitButton;
    }
    return self;
}
- (void)setPlank:(BOOL)v {
    if (_plank || !v) return; _plank = YES; self.bounds = CGRectMake(0, 0, kPitch, kKeyTall + 27); _name.frame = CGRectMake(2, kKeyTall + 10.5, kPitch - 4, 16); _name.textColor = RTHex(0x0b2a3a); _name.shadowColor = nil; _mirror = [[UIView alloc] initWithFrame:CGRectMake((kPitch - kKeyWide) / 2, kKeyTall, kKeyWide, 9)]; _mirror.clipsToBounds = YES; _mirror.alpha = .38; [self insertSubview:_mirror atIndex:0];
    _twin = [CALayer layer]; _twin.actions = @{ @"contents": NSNull.null, @"bounds": NSNull.null, @"position": NSNull.null, @"cornerRadius": NSNull.null, @"backgroundColor": NSNull.null }; _twin.masksToBounds = YES; _twin.contentsGravity = kCAGravityResizeAspectFill; _twin.transform = CATransform3DMakeScale(1, -1, 1); [_mirror.layer addSublayer:_twin];
}
- (void)setOn:(UIColor *)c { _onColor = c; if (!_dark && !_plank) _name.textColor = c; }
- (void)showGap:(BOOL)on {
    for (UIView *v in self.subviews) v.alpha = on ? 0 : v == _mirror ? .38 : 1; _box.hidden = YES; _dash.hidden = !on; if (!on) return; if (!_dash) { _dash = [CAShapeLayer layer]; _dash.path = [UIBezierPath bezierPathWithRoundedRect:CGRectInset(_cap.frame, 1.5, 1.5) cornerRadius:_cap.layer.cornerRadius - 1.5].CGPath; _dash.lineWidth = 2; _dash.lineDashPattern = @[@5, @4]; [self.layer addSublayer:_dash]; }
    UIColor *c = _dark ? RTText : _onColor ?: RTText; _dash.strokeColor = [c colorWithAlphaComponent:.6].CGColor; _dash.fillColor = [c colorWithAlphaComponent:.1].CGColor;
}
- (void)setFramed:(BOOL)on {
    if (_framed == on) return; _framed = on; if (on && !_box) { _box = [[UIView alloc] initWithFrame:CGRectMake(_cap.frame.origin.x - 9, -9, kKeyWide + 18, kKeyTall + 10)]; _box.backgroundColor = _cap.backgroundColor; _box.layer.cornerRadius = _cap.layer.cornerRadius + 6; _box.layer.borderWidth = 3; _box.layer.borderColor = RTWheel.CGColor; [self insertSubview:_box atIndex:0]; }
    _box.hidden = NO; _box.alpha = on ? 0 : 1; [UIView animateWithDuration:.18 delay:0 options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionAllowUserInteraction animations:^{ self->_box.alpha = on ? 1 : 0; self->_hole.transform = on ? CGAffineTransformScale(CGAffineTransformMakeTranslation(-14, -9), .55, .55) : CGAffineTransformIdentity; } completion:^(BOOL done) { if (!self->_framed) self->_box.hidden = YES; }];
}
- (void)setHeadY:(CGFloat)y {
    _headY = y; BOOL head = y < 0 && _place.head, apart = y < 0 && _place.apart; if (head && !_head) { _head = [UILabel new]; _head.font = RTFont(_dark ? 14 : 13, UIFontWeightHeavy); _head.textColor = RTPaneMark(); RTLift(_head); [self addSubview:_head]; } if (apart && !_apart) { _apart = [UIView new]; _apart.backgroundColor = [RTWheel colorWithAlphaComponent:.35]; _apart.layer.cornerRadius = 1; [self addSubview:_apart]; }
    _head.hidden = !head; _apart.hidden = !apart; if (head) { _head.text = _place.head; _head.frame = CGRectMake((kPitch - kKeyWide) / 2, y, 120, 17); } if (apart) _apart.frame = CGRectMake(-1, y + 3, 2, kKeyTall + (_plank ? -4 : 12) - y);
}
- (void)show:(RTPlace *)p editing:(BOOL)editing {
    _dot.hidden = YES; if (_headY) { _place = p; self.headY = _headY; }
    if (_framed) { _framed = NO; [_hole.layer removeAllAnimations]; _hole.transform = CGAffineTransformIdentity; }
    _place = p; [self showGap:p.gap]; if (p.gap) { self.accessibilityLabel = @"Free place"; return; } RTApp *app = p.app; RTSection *folder = p.folder; RTData *d = RTData.shared; for (RTHole *m in _minis) m.hidden = YES; CGPoint middle = CGPointMake(kPitch / 2, kKeyTall / 2 - _low);
    BOOL real = app && d.icons != RTIconsLine && [RTHole icon:app.bid]; _cap.hidden = real; _hole.center = real ? CGPointMake(kPitch / 2, kKeyTall / 2) : middle; _hole.hidden = folder != nil;      // the app's own icon needs no key under it
    if (_plank) { CGFloat w = real ? kKeyTall : kKeyWide; _twin.bounds = CGRectMake(0, 0, w, kKeyTall); _twin.position = CGPointMake(kKeyWide / 2, kKeyTall / 2); _twin.cornerRadius = !real ? 17 : d.icons == RTIconsRound ? kKeyTall / 2 : kKeyTall * .23; _twin.contents = real ? (__bridge id)[RTHole icon:app.bid].CGImage : nil; _twin.backgroundColor = real ? nil : RTKeyBack.CGColor; }
    if (folder) {
        if (!_minis) { NSMutableArray *all = [NSMutableArray new]; for (int i = 0; i < 4; i++) { RTHole *m = [[RTHole alloc] initWithSize:21 back:UIColor.clearColor tint:RTMini]; m.center = CGPointMake(middle.x + (i % 2 ? 11 : -11), middle.y + (i > 1 ? 10 : -10)); [self addSubview:m]; [all addObject:m]; } _minis = all; }
        NSArray<RTApp *> *apps = [d appsIn:folder]; for (NSUInteger i = 0; i < 4 && i < apps.count; i++) { _minis[i].hidden = NO; [_minis[i] showApp:apps[i]]; }
    } else if (app) [_hole showApp:app]; else [_hole showSymbol:@"plus"];
    _name.text = folder ? folder.name : app ? app.name : @"Add"; _name.hidden = ![d on:@"showNames"]; self.accessibilityLabel = folder ? [folder.name stringByAppendingString:@", folder"] : _name.text;
    BOOL minus = editing && app; NSString *mark = minus ? @"−" : app && !editing ? [d badge:app.bid] : nil; _badge.hidden = !mark;
    if (mark) { _badge.text = mark; _badge.backgroundColor = minus ? RTHot : UIColor.whiteColor; CGFloat w = MAX(21, ceil([_badge sizeThatFits:CGSizeMake(60, 21)].width) + 10); _badge.frame = CGRectMake(kPitch / 2 + kKeyWide / 2 + 6 - w, -6, w, 21); [self bringSubviewToFront:_badge]; }
    _lock.hidden = editing || !app || ![d isLocked:app.bid]; [self bringSubviewToFront:_lock];
    if (p.fresh) { self.accessibilityLabel = [app.name stringByAppendingString:@", new"]; if (!_dot) { _dot = [[UIView alloc] initWithFrame:CGRectMake(kPitch / 2 + kKeyWide / 2 - 11, -4, 14, 14)]; _dot.backgroundColor = RTHex(0xff3b30); _dot.layer.cornerRadius = 7; _dot.layer.borderWidth = 2; _dot.layer.borderColor = UIColor.whiteColor.CGColor; [self addSubview:_dot]; } _dot.hidden = !_badge.hidden; [self bringSubviewToFront:_dot]; }
}
- (void)press:(BOOL)down { [UIView animateWithDuration:.1 delay:0 options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionAllowUserInteraction animations:^{ CGAffineTransform t = down ? CGAffineTransformMakeTranslation(0, 3) : CGAffineTransformIdentity; for (UIView *v in [@[self->_cap, self->_hole] arrayByAddingObjectsFromArray:self->_minis ?: @[]]) v.transform = t; self->_cap.alpha = self->_hole.alpha = down ? .75 : 1; } completion:nil]; }
- (BOOL)minusAt:(CGPoint)p { return hypot(p.x - CGRectGetMidX(_badge.frame), p.y - CGRectGetMidY(_badge.frame)) < 24; }      // larger than the red button looks
@end

#pragma mark - New apps

@implementation RTFresh { RTWash *_face; UILabel *_title, *_about; UIScrollView *_row; NSArray<RTKeyTile *> *_tiles; NSArray<RTApp *> *_apps; }
- (instancetype)initWithFrame:(CGRect)f {
    if ((self = [super initWithFrame:f])) {
        if (![RTData.shared.style isEqual:@"shelves"]) kPitch = 82; UIColor *on = RTShelfOn(1, 6), *line = RTShelfLine(1);
        _face = [[RTWash alloc] initWithFrame:CGRectMake(8, 3, 414, 108)]; _face.colors = RTShelfWash(1, 6); _face.layer.cornerRadius = RTSmooth() ? 20 : 12; _face.clipsToBounds = YES; _face.layer.borderWidth = line ? 1.5 : 0; _face.layer.borderColor = line.CGColor; [self addSubview:_face];
        _title = [[UILabel alloc] initWithFrame:CGRectMake(14, 6, 120, 17)]; _title.text = @"New"; _title.font = RTFont(14, UIFontWeightBold); _title.textColor = on; _about = [[UILabel alloc] initWithFrame:CGRectMake(180, 6, 220, 17)]; _about.text = @"Installed this week"; _about.font = RTFont(13, UIFontWeightSemibold); _about.textAlignment = NSTextAlignmentRight; _about.textColor = [on colorWithAlphaComponent:.8]; [_face addSubview:_title]; [_face addSubview:_about];
        _row = [[UIScrollView alloc] initWithFrame:CGRectMake(0, 22, 414, 84)]; _row.showsHorizontalScrollIndicator = NO; _row.scrollsToTop = NO; _row.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever; [_face addSubview:_row];
        [_row addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(tap:)]];
    }
    return self;
}
- (void)show:(NSArray<RTApp *> *)apps {
    _apps = apps; for (UIView *v in _tiles) [v removeFromSuperview]; NSMutableArray *all = [NSMutableArray new]; UIColor *on = RTShelfOn(1, 6); CGFloat lead = MAX(0, (414 - 5 * kPitch) / 2);
    for (RTApp *a in apps) {
        RTPlace *p = [RTPlace new]; p.app = a; RTKeyTile *t = [[RTKeyTile alloc] initDark:NO]; t.on = on; [t show:p editing:NO]; t.frame = CGRectMake(lead + all.count * kPitch, 6, kPitch, kKeyTall + 18); [_row addSubview:t]; [all addObject:t];
        BOOL unopened = [RTData.shared isUnopened:a]; if (unopened && ![RTData.shared badge:a.bid]) { UIView *dot = [[UIView alloc] initWithFrame:CGRectMake(kPitch / 2 + kKeyWide / 2 - 9, -4, 13, 13)]; dot.backgroundColor = RTHex(0xff3b30); dot.layer.cornerRadius = 6.5; dot.layer.borderWidth = 2; dot.layer.borderColor = UIColor.whiteColor.CGColor; [t addSubview:dot]; }
        t.accessibilityLabel = unopened ? [a.name stringByAppendingString:@", new"] : a.name;
    }
    _tiles = all; _row.contentSize = CGSizeMake(lead * 2 + all.count * kPitch, 84);
}
- (RTKeyTile *)tileAt:(UIGestureRecognizer *)g { CGPoint p = [g locationInView:_row]; for (RTKeyTile *t in _tiles) if (CGRectContainsPoint(CGRectInset(t.frame, 0, -8), p)) return t; return nil; }
- (void)tap:(UITapGestureRecognizer *)g { RTKeyTile *t = [self tileAt:g]; if (!t) return; [t press:YES]; dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(.16 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ [t press:NO]; }); if (self.picked) self.picked(t.place.app); }
- (RTApp *)appAt:(UIGestureRecognizer *)g { return [self tileAt:g].place.app; }
- (CGRect)keyAt:(UIGestureRecognizer *)g { RTKeyTile *t = [self tileAt:g]; return t ? [t convertRect:CGRectMake((kPitch - kKeyWide) / 2, 0, kKeyWide, kKeyTall) toView:self] : CGRectNull; }
@end

#pragma mark - One shelf on screen

@interface RTRack : UIView
@property(nonatomic, strong) RTShelf *shelf;
@property(nonatomic) NSInteger index;
@property(nonatomic, strong) NSMutableArray<RTKeyTile *> *tiles;
@property(nonatomic) BOOL lit;                 // a dragged app is over it
- (instancetype)initDark:(BOOL)dark;
- (BOOL)onTitle:(CGPoint)p;
@end
@implementation RTRack { RTPane *_pane; UIImageView *_plank; UIView *_clip, *_teeth; RTWash *_face; BOOL _smooth; UILabel *_title; BOOL _dark; }
- (instancetype)initDark:(BOOL)dark {
    if ((self = [super initWithFrame:CGRectMake(0, 0, 430, kRow)])) {
        _dark = dark; _smooth = RTSmooth(); _index = NSNotFound; self.clipsToBounds = YES; self.userInteractionEnabled = NO; _tiles = [NSMutableArray new]; _clip = [UIView new]; _clip.clipsToBounds = YES; _clip.layer.cornerRadius = _smooth ? 20 : 0; [self addSubview:_clip]; _face = [RTWash new]; [_clip addSubview:_face]; _teeth = [[UIView alloc] initWithFrame:CGRectMake(-18, 0, 466, 7)]; _teeth.hidden = dark || _smooth; [_clip addSubview:_teeth];
        _title = [[UILabel alloc] initWithFrame:CGRectMake(_smooth ? 22 : 14, _smooth && !dark ? 9 : 10, 300, 17)]; _title.font = RTFont(dark ? 14 : 13, UIFontWeightHeavy); _title.textColor = RTPaneMark(); [_clip addSubview:_title];
        if (RTGlass()) { _face.hidden = YES; if (!dark) RTLift(_title); if (!dark && RTGlass() == RTGlassPlanks) { _plank = [[UIImageView alloc] initWithImage:RTPlank()]; [_clip insertSubview:_plank atIndex:0]; _clip.layer.cornerRadius = 0; _title.frame = CGRectMake(22, 3, 300, 17); } else { _pane = [[RTPane alloc] initWithRadius:20 small:NO tint:nil]; _pane.solid = dark; [_clip insertSubview:_pane atIndex:0]; } }
        for (int i = 0; i < 7; i++) { RTKeyTile *t = [[RTKeyTile alloc] initDark:dark]; t.plank = _plank != nil; t.hidden = YES; [_clip addSubview:t]; [_tiles addObject:t]; }
    }
    return self;
}
+ (UIColor *)teeth:(UIColor *)c {              // one tooth and one gap, repeated
    UIGraphicsImageRenderer *r = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(18, 7)]; return [UIColor colorWithPatternImage:[r imageWithActions:^(UIGraphicsImageRendererContext *x) { [c setFill]; UIRectFill(CGRectMake(0, 0, 9, 7)); }]];
}
- (void)clear { for (RTKeyTile *t in _tiles) t.index = NSNotFound; }
- (void)edge { UIColor *line = _lit ? RTWheel : _dark ? nil : _shelf.line; _clip.layer.borderWidth = _lit ? 3 : line ? 1.5 : 0; _clip.layer.borderColor = line.CGColor; }
- (void)setLit:(BOOL)v { if (_lit == v) return; _lit = v; [self edge]; }
- (BOOL)onTitle:(CGPoint)p { return !_dark && p.y < 24 && p.x < CGRectGetMinX(_title.frame) + MAX(56, [_title sizeThatFits:_title.bounds.size].width + 14); }
- (void)setShelf:(RTShelf *)s {
    _shelf = s; [self clear]; _title.text = s.name; _title.hidden = s.live; if (_dark) { _face.colors = @[RTSolid]; return; } if (RTGlass()) _pane.tint = RTGlass() == RTGlassStained && !s.live ? s.wash : nil; else _face.colors = s.wash; _title.textColor = s.on; for (RTKeyTile *t in _tiles) t.on = s.on; [self edge]; if (!_smooth) { if (!s.teeth) s.teeth = [RTRack teeth:s.wash[0]]; _teeth.backgroundColor = s.teeth; }
}
- (void)poseEditing:(BOOL)editing {
    CGFloat h = self.bounds.size.height, at = _shelf.glide.at, y = _dark ? 38 : _plank ? MAX(20, h * .5 - 31) : MAX(26, h * .5 - 23); CGRect clip = _plank ? CGRectMake(0, 0, 430, h) : _smooth ? CGRectMake(8, _dark ? 0 : 3, 414, _dark ? h : h - 6) : self.bounds; _clip.frame = clip; _clip.bounds = clip; _face.frame = _smooth || _dark ? clip : CGRectMake(0, 7, 430, h - 10); _plank.frame = CGRectMake(0, y + 36, 430, 52); if (_pane) { if (!CGRectEqualToRect(_pane.frame, clip)) _pane.frame = clip; [_pane place]; }      // what is on the shelf keeps the row's own coordinates
    _teeth.frame = CGRectMake(-18 - fmod(fmod(at, 18) + 18, 18) + 18, 0, 466, 7);
    NSInteger first = (NSInteger)floor(at / kPitch), n = _tiles.count;
    for (NSInteger k = 0; k < n; k++) {
        RTKeyTile *t = _tiles[k]; NSInteger i = first + RTWrap(k - first, n); CGFloat x = kLead + i * kPitch - at; RTPlace *p = x < 430 ? [_shelf place:i] : nil; if (!p) { t.hidden = YES; t.index = NSNotFound; t.place = nil; continue; }
        if (t.index != i || t.place != p) { t.index = i; [t show:p editing:editing && !_shelf.live]; } if (_shelf.live || t.headY) t.headY = _shelf.live ? CGRectGetMinY(_title.frame) - y : 0; t.hidden = NO; t.center = CGPointMake(x + kPitch / 2, y + t.bounds.size.height / 2);
    }
}
@end

#pragma mark - The stack

@implementation RTShelves {
    UIView *_view, *_drawer; RTRack *_low, *_inner; NSMutableArray<RTRack *> *_racks; NSArray<RTShelf *> *_loop; RTShelf *_pinned; NSMutableDictionary<NSString *, RTGlide *> *_glides; RTGlide *_stack; CGFloat _row, _start; BOOL _fixed, _editing;
    CADisplayLink *_link; CFTimeInterval _lastTime, _lastHaptic; UISelectionFeedbackGenerator *_tick; UIImpactFeedbackGenerator *_thud;
    RTPlace *_held, *_onto; RTShelf *_spotShelf; NSInteger _spot; CFTimeInterval _spotSince; BOOL _waits; RTShelf *_to, *_from1; RTSection *_origin, *_into; NSInteger _gap, _slot, _firstGap; RTShelf *_moving; UIView *_float; CGPoint _finger, _grip; RTGlide *_pull; CFTimeInterval _edgeSince; int _edge; BOOL _stale;      // dragging: what is in the hand, the shelf with the open place, and that place in the list and on screen
    RTRack *_touched; RTKeyTile *_pressed; CGPoint _down; CGFloat _grab, _from; CFTimeInterval _lastMove; int _axis; BOOL _caught, _drawerUp, _asking, _quiet; RTApp *_first; CGRect _firstKey; CFTimeInterval _began; NSUInteger _press; NSString *_openKey; NSArray<NSString *> *_liveIDs;
}
- (instancetype)initWithFrame:(CGRect)f {
    if ((self = [super initWithFrame:f])) {
        BOOL smooth = RTSmooth(); kPitch = smooth ? 82 : 86; kLead = smooth ? 10 : 0; _tick = [UISelectionFeedbackGenerator new]; _thud = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleMedium]; self.multipleTouchEnabled = NO; self.exclusiveTouch = YES; self.clipsToBounds = YES; _racks = [NSMutableArray new]; _glides = [NSMutableDictionary new]; _stack = [RTGlide new];
        _view = [UIView new]; _view.clipsToBounds = YES; _view.userInteractionEnabled = NO; [self addSubview:_view]; _low = [[RTRack alloc] initDark:NO]; [self addSubview:_low];
        _drawer = [UIView new]; _drawer.clipsToBounds = YES; _drawer.hidden = YES; _drawer.backgroundColor = smooth ? UIColor.clearColor : RTBase; [self addSubview:_drawer]; _inner = [[RTRack alloc] initDark:YES]; _inner.frame = CGRectMake(0, 0, 430, kDrawer); [_drawer addSubview:_inner];
        __weak typeof(self) me = self; UIButton *close = RTButton(@"Close", nil, 14, RTPaneMark(), ^{ [me closeFolder:YES]; }); close.tag = 1; [_drawer addSubview:close]; UIButton *pen = RTButton(nil, @"pencil", 14, RTPaneMark(), ^{ [me nameTapped]; }); pen.tag = 2; pen.contentHorizontalAlignment = UIControlContentHorizontalAlignmentRight; pen.accessibilityLabel = @"Rename folder"; [_drawer addSubview:pen]; [self head:0];
    }
    return self;
}
- (void)head:(CGFloat)y { CGFloat w = _inner.shelf ? MIN(290, [_inner.shelf.name sizeWithAttributes:@{ NSFontAttributeName: RTFont(14, UIFontWeightHeavy) }].width) : 60; [_drawer viewWithTag:1].frame = CGRectMake(344, y, 72, 38); [_drawer viewWithTag:2].frame = CGRectMake(0, y, w + 50, 38); }      // Close, and the folder's name with a pencil
- (void)nameTapped { RTSection *f = [RTData.shared section:_openKey]; if (f && self.rename && !self.dragging) self.rename(f); }
- (void)didMoveToWindow { [super didMoveToWindow]; if (self.window) return; [self drop:NO]; [self stop]; [self settle]; [self closeFolder:NO]; }
- (void)layoutSubviews { [super layoutSubviews]; if (_loop && fabs(self.bounds.size.height - CGRectGetMaxY(_low.frame)) > 1) [self reload]; }
- (void)setEditing:(BOOL)v { if (_editing == v) return; if (!v) [self drop:NO]; _editing = v; for (RTRack *r in [_racks arrayByAddingObjectsFromArray:@[_low, _inner]]) [r clear]; [self pose]; }
- (BOOL)editing { return _editing; }
- (BOOL)folderOpen { return _openKey != nil; }
- (CGRect)folderFrame { return _drawer.frame; }
- (void)settle { _press++; [self press:nil]; _touched.shelf.glide.held = NO; _touched = nil; _axis = 0; for (RTGlide *g in _glides.allValues) [g rest:kPitch]; [_stack rest:_row ?: kRow]; }

#pragma mark Content

- (RTGlide *)glide:(NSString *)key { RTGlide *g = _glides[key]; if (!g) _glides[key] = g = [RTGlide new]; return g; }
- (RTShelf *)shelf:(NSString *)key name:(NSString *)name places:(NSArray<RTPlace *> *)places section:(RTSection *)n {
    RTShelf *s = [RTShelf new]; s.key = key; s.name = name; s.section = n; s.glide = [self glide:key]; NSMutableArray *all = [places mutableCopy]; if (!all.count && n) { RTPlace *add = [RTPlace new]; add.section = n; [all addObject:add]; }
    while (all.count < 5) [all addObject:NSNull.null]; s.places = all; return s;      // a short shelf gets empty places, so an app is never on screen twice
}
- (NSArray<RTPlace *> *)placesIn:(RTSection *)n { RTData *d = RTData.shared; NSMutableArray *out = [NSMutableArray new]; for (NSString *x in [d idsIn:n]) { RTPlace *p = [RTPlace new]; p.section = n; if (RTIsFolder(x)) p.folder = [d folderAt:x]; else p.app = [d app:x]; [out addObject:p]; } return out; }      // nil: the Folders shelf
- (RTShelf *)liveShelf {      // new apps until they are opened, then the ones opened last; nil when there is nothing to show
    RTData *d = RTData.shared; NSMutableArray<RTPlace *> *all = [NSMutableArray new]; for (RTApp *a in d.fresh) if ([d isUnopened:a]) { RTPlace *p = [RTPlace new]; p.app = a; p.fresh = YES; if (!all.count) p.head = @"New"; [all addObject:p]; }
    NSUInteger n = all.count; for (NSString *b in d.recents) { if ((NSInteger)(all.count - n) >= d.liveRecents) break; RTApp *a = [d app:b]; if (!a || [d isUnopened:a]) continue; RTPlace *p = [RTPlace new]; p.app = a; if (all.count == n) { p.head = @"Recent"; p.apart = n > 0; } [all addObject:p]; } if (!all.count) return nil;
    RTShelf *s = [self shelf:RTLiveShelf name:@"New and recent" places:all section:nil]; s.live = YES; s.still = all.count <= 5; NSArray *ids = [all valueForKey:@"ident"]; if (![ids isEqual:_liveIDs] && !s.glide.held) s.glide.at = s.glide.to = s.glide.v = 0; _liveIDs = ids; return s;      // what changed comes first
}
- (void)reload {
    if (self.dragging) { _stale = YES; return; } _stale = NO;      // what is in the hand stays there; the news comes after it
    RTData *d = RTData.shared; CGFloat tall = self.bounds.size.height; if (tall < 200 || !d.sections) return; NSMutableArray<RTShelf *> *loop = [NSMutableArray new]; _pinned = nil;
    for (NSString *key in d.shelfKeys) {
        RTShelf *s = nil; if ([key isEqual:RTLiveShelf]) { s = [self liveShelf]; if (s) [loop addObject:s]; continue; } if ([key isEqual:RTFolderShelf]) s = [self shelf:key name:@"Folders" places:[self placesIn:nil] section:nil];
        else { RTSection *n = [d section:key]; s = [self shelf:key name:n.name places:[self placesIn:n] section:n]; } if ([key isEqual:d.fixedShelf]) _pinned = s; else [loop addObject:s];
    }
    NSInteger all = 0, i = 0; for (RTShelf *s in loop) all += !s.live; for (RTShelf *s in loop) { if (s.live && RTGlass()) { s.on = RTShelfOn(0, 1); continue; } if (s.live) { s.wash = RTLightPage() ? @[RTBlend(UIColor.whiteColor, RTSolid, .3), RTBlend(UIColor.whiteColor, RTSolid, .7)] : @[RTSolid]; s.on = RTText; s.line = [RTWheel colorWithAlphaComponent:.55]; continue; } s.wash = RTShelfWash(i, all); s.on = RTShelfOn(i, all); s.line = RTGlass() ? nil : RTShelfLine(i); i++; }      // the others keep the colors they have without it
    _pinned.wash = RTShelfWash(-1, all); _pinned.on = RTShelfOn(-1, all); _pinned.line = RTGlass() ? nil : RTShelfLine(-1);
    NSInteger low = _pinned ? 1 : 0, rows = MAX(2, MIN(lround(tall / kRow), (NSInteger)floor(tall / 98))), seen = rows - low, count = loop.count; _fixed = count < seen; _row = _fixed ? MIN(132, tall / MAX(1, count + low)) : tall / rows; _start = _fixed ? tall - (count + low) * _row : 0; if (_fixed) { _stack.at = _stack.to = _stack.v = 0; } else if (!_stack.held && !_stack.v) [_stack rest:_row];
    _loop = loop; _low.hidden = !_pinned; _low.frame = CGRectMake(0, tall - _row, 430, _row); if (_pinned) _low.shelf = _pinned; _view.frame = CGRectMake(0, 0, 430, tall - low * _row); NSInteger want = _fixed ? count : seen + 1;
    while ((NSInteger)_racks.count < want) { RTRack *r = [[RTRack alloc] initDark:NO]; [_view addSubview:r]; [_racks addObject:r]; } while ((NSInteger)_racks.count > want) { [_racks.lastObject removeFromSuperview]; [_racks removeLastObject]; }
    for (RTRack *r in _racks) r.index = NSNotFound;
    if (_openKey) { RTSection *n = [d section:_openKey]; if (n.folder && n.on) _inner.shelf = [self shelf:[@"in " stringByAppendingString:n.key] name:n.name places:[self placesIn:n] section:n]; else [self closeFolder:NO]; if (_openKey) [self head:0]; }
    [self pose];
}

#pragma mark Drawing and motion

- (void)pose {
    RTShelf *lit = _held && _spotShelf && !_spotShelf.live && (_spotShelf.section || _held.folder) ? _spotShelf : _to;
    NSInteger n = _racks.count, first = _fixed || !_row ? 0 : (NSInteger)floor(_stack.at / _row);
    for (NSInteger k = 0; k < n; k++) {
        RTRack *r = _racks[k]; NSInteger i = first + RTWrap(k - first, n); RTShelf *s = _loop.count ? _loop[RTWrap(i, _loop.count)] : nil; r.hidden = !s; if (!s) continue; if (r.index != i || r.shelf != s) { r.index = i; r.shelf = s; }
        r.frame = CGRectMake(0, _start + i * _row - _stack.at, 430, _row); r.alpha = _moving && s == _moving ? .18 : 1; r.lit = lit && s == lit; [r poseEditing:_editing];
    }
    if (_pinned) { _low.lit = lit && lit == _pinned; [_low poseEditing:_editing]; } if (_openKey) { _inner.lit = lit && lit == _inner.shelf; [_inner poseEditing:_editing]; }
    for (RTRack *r in [_racks arrayByAddingObjectsFromArray:@[_low, _inner]]) for (RTKeyTile *t in r.tiles) { t.framed = _onto && t.place == _onto && !t.hidden; BOOL big = _into && t.place.folder == _into && !t.hidden; if (big != (t.transform.a > 1.1)) [UIView animateWithDuration:.16 delay:0 options:UIViewAnimationOptionBeginFromCurrentState animations:^{ t.transform = big ? CGAffineTransformMakeScale(1.22, 1.22) : CGAffineTransformIdentity; } completion:nil]; }
}
- (void)start { if (_link || !self.window) return; _link = [CADisplayLink displayLinkWithTarget:self selector:@selector(step:)]; _link.preferredFrameRateRange = CAFrameRateRangeMake(80, 120, 120); _lastTime = 0; [_link addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes]; }
- (void)stop { [_link invalidate]; _link = nil; _quiet = NO; }
- (void)step:(CADisplayLink *)link {
    CFTimeInterval dt = _lastTime ? MIN(.032, link.timestamp - _lastTime) : 1 / 120.0; _lastTime = link.timestamp; BOOL busy = NO;
    for (RTGlide *g in _glides.allValues) if ([g move:dt]) { busy = YES; [self feel:g step:kPitch]; } if ([_stack move:dt]) { busy = YES; [self feel:_stack step:_row]; } if (self.dragging && [self carry:dt]) busy = YES;
    [self pose]; if (!busy) [self stop];
}
- (void)feel:(RTGlide *)g step:(CGFloat)step { NSInteger n = lround(g.at / step); if (n == g.notch) return; g.notch = n; if (_quiet) return; CFTimeInterval now = CACurrentMediaTime(); if (now - _lastHaptic > .03) { _lastHaptic = now; [_tick selectionChanged]; } }
- (void)move:(NSInteger)places shelf:(NSInteger)i { RTShelf *s = i < 0 ? _pinned : i < (NSInteger)_loop.count ? _loop[i] : nil; if (!s || self.dragging) return; [s.glide rest:kPitch]; s.glide.to += places * kPitch; [self start]; }
- (void)first {      // the first shelf on top and every shelf at its first app, as they are set up. Each goes the short way round
    if (self.dragging) return; _press++; _asking = NO; [self press:nil]; if (_touched) [self letGo:0]; void (^back)(RTGlide *, CGFloat) = ^(RTGlide *g, CGFloat lap) { g.held = NO; g.v = 0; g.to = lap > 0 ? round(g.at / lap) * lap : 0; };
    if (!_fixed) back(_stack, _loop.count * _row); for (RTShelf *s in _pinned ? [_loop arrayByAddingObject:_pinned] : _loop) back(s.glide, s.places.count * kPitch); _quiet = YES; [self start];
}
- (void)climb:(NSInteger)rows { if (_fixed) return; [_stack rest:_row]; _stack.to += rows * _row; [self start]; }

#pragma mark Folders

- (void)openFolder:(RTSection *)n on:(RTRack *)r {
    [self closeFolder:NO]; _openKey = n.key; [self glide:[@"in " stringByAppendingString:n.key]].at = 0; [_glides[[@"in " stringByAppendingString:n.key]] rest:kPitch]; _inner.shelf = [self shelf:[@"in " stringByAppendingString:n.key] name:n.name places:[self placesIn:n] section:n];
    CGRect from = [r convertRect:r.bounds toView:self]; CGFloat below = CGRectGetMaxY(from), above = CGRectGetMinY(from); _drawerUp = below + kDrawer > self.bounds.size.height; CGFloat y = _drawerUp ? above : below; 
    _drawer.hidden = NO; _drawer.frame = CGRectMake(0, y, 430, 0); CGFloat top = _drawerUp ? -kDrawer : 0; _inner.frame = CGRectMake(0, top, 430, kDrawer - 3); [self head:top]; [self pose]; [_thud impactOccurred];
    [UIView animateWithDuration:.42 / RTData.shared.folderSpeed delay:0 usingSpringWithDamping:.84 initialSpringVelocity:0 options:UIViewAnimationOptionAllowUserInteraction | UIViewAnimationOptionBeginFromCurrentState animations:^{ self->_drawer.frame = CGRectMake(0, self->_drawerUp ? y - kDrawer : y, 430, kDrawer); self->_inner.frame = CGRectMake(0, 0, 430, kDrawer - 3); [self head:0]; } completion:nil]; [self haze:YES animated:YES];
    UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification, _inner);
}
- (void)haze:(BOOL)on animated:(BOOL)moving { for (UIView *v in @[_view, _low]) RTHaze(v, on, moving ? .3 / RTData.shared.folderSpeed : 0); if (self.folded) self.folded(on, moving); }      // everything but the folder
- (void)openFolder { for (RTRack *r in _racks) for (RTKeyTile *t in r.tiles) if (!r.hidden && !t.hidden && t.place.folder && r.frame.origin.y >= -1 && CGRectGetMaxY(r.frame) <= _view.bounds.size.height + 1) { [self openFolder:t.place.folder on:r]; return; } }
- (void)closeFolder:(BOOL)animated {
    if (!_openKey) return; if (_to && _to == _inner.shelf) _to = nil; if (_touched == _inner && !self.dragging) { _press++; [self press:nil]; _touched = nil; _axis = 0; } _openKey = nil; CGRect f = _drawer.frame; CGFloat top = _drawerUp ? -kDrawer : 0; f.origin.y = _drawerUp ? CGRectGetMaxY(f) : f.origin.y; f.size.height = 0; [self haze:NO animated:animated && self.window];
    if (!animated || !self.window) { [_drawer.layer removeAllAnimations]; _drawer.hidden = YES; return; } [_tick selectionChanged];
    [UIView animateWithDuration:.26 / RTData.shared.folderSpeed delay:0 options:UIViewAnimationOptionCurveEaseInOut | UIViewAnimationOptionAllowUserInteraction | UIViewAnimationOptionBeginFromCurrentState animations:^{ self->_drawer.frame = f; self->_inner.frame = CGRectMake(0, top, 430, kDrawer - 3); [self head:top]; } completion:^(BOOL done) { if (!self->_openKey) self->_drawer.hidden = YES; }];
}

#pragma mark Dragging
// The dragged app is out of its shelf and a free place moves through the lists instead. A row has no end, so when a list gets longer or shorter
// its glide moves to the place that shows the same apps under the finger.

- (BOOL)nameAt:(CGPoint)p on:(RTRack *)r { return r && r != _low && r != _inner && _loop.count > 1 && [r onTitle:[r convertPoint:p fromView:self]]; }      // the shelf at the bottom keeps its place
- (void)pull:(RTGlide *)g { if (g == _pull) return; if (_pull) { [_pull let:_pull == _stack ? _row : kPitch]; if (_pull.at != _pull.to) _pull.v = .01; } _pull = g; }      // the row that an edge keeps moving; when it changes, the last one comes to rest
- (BOOL)dragging { return _held || _moving; }
- (NSArray<RTPlace *> *)restOf:(RTShelf *)s { NSMutableArray<RTPlace *> *all = [[self placesIn:s.section] mutableCopy]; if (_held && (s.section == _origin || s == _to)) for (NSInteger i = (NSInteger)all.count - 1; i >= 0; i--) if ([all[i].ident isEqual:_held.ident]) [all removeObjectAtIndex:i]; return all; }
- (void)refill:(RTShelf *)s gap:(NSInteger)gap shift:(NSInteger)by {      // gap < 0: no free place
    NSMutableDictionary<NSString *, NSNumber *> *was = [NSMutableDictionary new]; NSMutableArray<RTRack *> *racks = [NSMutableArray new]; for (RTRack *r in [_racks arrayByAddingObjectsFromArray:@[_low, _inner]]) if (r.shelf == s && !r.hidden) [racks addObject:r];
    for (RTKeyTile *t in racks.firstObject.tiles) if (!t.hidden && t.place.ident) was[t.place.ident] = @(t.center.x);
    NSMutableArray *all = [[self restOf:s] mutableCopy]; if (gap >= 0) { RTPlace *p = [RTPlace new]; p.gap = YES; p.section = s.section; [all insertObject:p atIndex:MIN((NSUInteger)gap, all.count)]; }
    if (!all.count && s.section) { RTPlace *add = [RTPlace new]; add.section = s.section; [all addObject:add]; } while (all.count < 5) [all addObject:NSNull.null]; s.places = all; [s.glide shift:by * kPitch]; for (RTRack *r in racks) [r clear]; [self pose];
    for (RTRack *r in racks) for (RTKeyTile *t in r.tiles) { NSNumber *x = !t.hidden && t.place.ident ? was[t.place.ident] : nil; CGFloat d = x ? x.doubleValue - t.center.x : 0; if (fabs(d) < 2 || fabs(d) > 1.6 * kPitch) continue; t.transform = CGAffineTransformMakeTranslation(d, 0); [UIView animateWithDuration:.2 delay:0 options:UIViewAnimationOptionCurveEaseOut | UIViewAnimationOptionBeginFromCurrentState animations:^{ t.transform = CGAffineTransformIdentity; } completion:nil]; }      // the others make room
}
- (void)leave { RTShelf *s = _to; if (!s) return; NSInteger by = _gap - _slot; _to = nil; [self refill:s gap:-1 shift:by]; }
- (void)open:(RTShelf *)s at:(NSInteger)g {      // g: the place on screen under the finger
    if (s != _to) {
        [self leave]; NSInteger real = [self restOf:s].count; _to = s; NSInteger now = [self restOf:s].count, count = MAX(5, real), q = RTWrap(g, count); if (q > now) { g -= q - now; q = now; }
        if (now < real) { NSUInteger i = [[RTData.shared idsIn:s.section] indexOfObject:_held.ident]; if (i != NSNotFound && (NSInteger)i < q) q--; }      // it is in Favorites already
        [self refill:s gap:q shift:q - g]; _gap = _slot = q; [_tick selectionChanged]; return;
    }
    if (g == _slot) return; NSInteger n = [self restOf:s].count, want;
    if (n + 1 >= 5) { want = _gap + g - _slot; if (want > n) want -= n; else if (want < 0) want += n; want = MAX(0, MIN(n, want)); } else { want = RTWrap(_gap + g - _slot, 5); if (want > n) { g -= want - n; want = n; if (g == _slot) return; } }
    [self refill:s gap:want shift:want - g]; _gap = _slot = want; [_tick selectionChanged];
}
- (BOOL)liftAt:(CGPoint)p {
    if (self.dragging) return NO; RTRack *r = [self rackAt:p]; RTKeyTile *t = r ? [self tileAt:p on:r] : nil; RTPlace *place = t.place; RTShelf *s = r.shelf; UIView *board = self.superview ?: self; if (!s) return NO;
    BOOL name = [self nameAt:p on:r]; if (!name && place.ident && !s.live) {
        if (place.folder) [self closeFolder:NO];
        NSInteger g = t.index, q = RTWrap(g, s.places.count); CGPoint c = [r convertPoint:t.center toView:self]; [_stack rest:_row]; s.glide.held = NO; [_thud impactOccurred]; if (!_editing && self.hold) self.hold();
        RTKeyTile *f = [[RTKeyTile alloc] initDark:r == _inner]; [f setOn:UIColor.clearColor]; [f show:place editing:NO]; f.center = [self convertPoint:c toView:board]; f.layer.shadowOpacity = .35; f.layer.shadowRadius = 9; f.layer.shadowOffset = CGSizeMake(0, 7); f.layer.zPosition = 50; [board addSubview:f]; _float = f;
        _grip = CGPointMake(c.x - p.x, c.y - p.y - 8); _held = place; _onto = nil; _spotShelf = nil; _waits = NO; _origin = s.section; _to = s; _gap = _slot = _firstGap = q; _from1 = s; _finger = p; [self refill:s gap:q shift:q - g];
        [UIView animateWithDuration:.18 animations:^{ f.transform = CGAffineTransformScale(CGAffineTransformMakeRotation(-.05), 1.2, 1.2); }]; [self dragTo:p]; return YES;
    }
    if (name) {
        [self closeFolder:NO]; [_thud impactOccurred]; if (!_editing && self.hold) self.hold(); [_stack rest:_row]; s.glide.held = NO; NSInteger i = r.index; UIView *f = [r snapshotViewAfterScreenUpdates:YES] ?: [UIView new]; f.frame = [r convertRect:r.bounds toView:board]; f.layer.shadowOpacity = .35; f.layer.shadowRadius = 12; f.layer.shadowOffset = CGSizeMake(0, 6); f.layer.zPosition = 50; [board addSubview:f]; _float = f; _grip = CGPointMake(0, CGRectGetMidY([r convertRect:r.bounds toView:self]) - p.y);
        _moving = s; _gap = _slot = _firstGap = RTWrap(i, _loop.count); [_stack shift:(_gap - i) * _row]; _finger = p; [self pose]; [UIView animateWithDuration:.18 animations:^{ f.transform = CGAffineTransformMakeScale(1.03, 1.03); }]; [self dragTo:p]; return YES;
    }
    return NO;
}
- (void)dragTo:(CGPoint)p {
    if (!self.dragging) return; _finger = p; UIView *board = _float.superview; CGPoint c = [self convertPoint:p toView:board]; _float.center = CGPointMake(_moving ? _float.center.x : c.x + _grip.x, c.y + _grip.y); [self aim];
    CGFloat h = _view.bounds.size.height; int edge = 0; if (!_fixed && p.y < 26 && p.y > -70) edge = -2; else if (!_fixed && p.y > h - 20 && p.y < h + (_pinned ? 6 : 40)) edge = 2; else if (_held && _to && [self restOf:_to].count > 4 && [self rackAt:p].shelf == _to) edge = p.x < 34 ? -1 : p.x > 396 ? 1 : 0;
    if (edge != _edge) { [self pull:nil]; _edge = edge; _edgeSince = CACurrentMediaTime(); } [self start];
}
- (void)aim { [self aim:NO]; }
// What is under the finger. The middle of a folder takes the app in; the middle of an app, after a short rest, makes a folder of the two; anywhere else the others make room.
// They wait a moment for that, so that the middle can be reached at all. now: the finger lets go, nothing waits any more.
- (void)aim:(BOOL)now {
    CGPoint p = _finger; BOOL running = _edge && CACurrentMediaTime() - _edgeSince > .35; _waits = NO;
    if (_moving) {
        if (_fixed) { NSInteger want = MAX(0, MIN((NSInteger)_loop.count - 1, (NSInteger)floor((p.y - _start) / _row))); if (want != _gap) [self slide:want slot:want]; return; }
        NSInteger g = (NSInteger)floor((MAX(0, MIN(_view.bounds.size.height - 1, p.y)) + _stack.at) / _row), n = _loop.count - 1; if (g == _slot) return; NSInteger want = _gap + g - _slot; if (want > n) want -= n; else if (want < 0) want += n; [self slide:MAX(0, MIN(n, want)) slot:g]; return;
    }
    if (_openKey && !CGRectContainsPoint(CGRectInset(_drawer.frame, 0, -14), p)) [self closeFolder:YES];
    RTRack *r = CGRectContainsPoint(self.bounds, p) ? [self rackAt:p] : nil; RTShelf *s = r.shelf; RTKeyTile *t = r ? [self tileAt:p on:r] : nil; RTPlace *over = t.place; BOOL app = _held.app != nil, takes = s && !s.live && (s.section || !app), quick = now || running || self.eager; CGFloat x = [r convertPoint:p fromView:self].x;
    BOOL middle = t && fabs(x - t.center.x) < (over && over == _onto ? 27 : 18); NSInteger g = s ? (NSInteger)floor((x - kLead + s.glide.at) / kPitch) : 0;
    RTSection *into = app && over.folder && (middle || !s.section) ? over.folder : nil; if (into == _origin) into = nil; BOOL can = app && middle && over.app && s.section && r != _inner && !running && ![over.ident isEqual:_held.ident];
    NSInteger spot = g * 4 + (into ? 2 : can ? 1 : 0); CFTimeInterval time = CACurrentMediaTime(); if (s != _spotShelf || spot != _spot) { _spotShelf = s; _spot = spot; _spotSince = time; } CFTimeInterval rests = time - _spotSince;
    if (into != _into) { _into = into; if (into) [_tick selectionChanged]; } RTPlace *onto = can && (over == _onto || rests > .38) ? over : nil; if (onto != _onto) { _onto = onto; if (onto) { [_thud impactOccurred]; if (self.hint) self.hint(@"Let go to make a folder"); } }
    if ((abs(_edge) == 2 && running) || !takes) { [self leave]; [self pose]; return; } if (into || onto) { [self pose]; return; }
    if (!quick && (s != _to || g != _slot) && over && !over.gap && (can || rests < .16)) { _waits = YES; [self pose]; return; } [self open:s at:g]; [self pose];
}
- (void)slide:(NSInteger)want slot:(NSInteger)g {      // a whole shelf changes places with its neighbors
    NSMutableDictionary<NSString *, NSNumber *> *was = [NSMutableDictionary new]; for (RTRack *r in _racks) if (!r.hidden) was[r.shelf.key] = @(r.center.y); NSMutableArray *all = [_loop mutableCopy]; [all removeObject:_moving]; [all insertObject:_moving atIndex:want]; _loop = all; if (!_fixed) [_stack shift:(want - g) * _row]; _gap = _slot = want; for (RTRack *r in _racks) r.index = NSNotFound; [self pose]; [_tick selectionChanged];
    for (RTRack *r in _racks) { NSNumber *y = r.hidden || r.shelf == _moving ? nil : was[r.shelf.key]; CGFloat d = y ? y.doubleValue - r.center.y : 0; if (fabs(d) < 2 || fabs(d) > 1.6 * _row) continue; CABasicAnimation *a = [CABasicAnimation animationWithKeyPath:@"transform.translation.y"]; a.fromValue = @(d); a.toValue = @0; a.duration = .22; a.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseOut]; [r.layer addAnimation:a forKey:@"room"]; }
}
- (BOOL)carry:(CGFloat)dt {      // near an edge the shelf, or the whole stack, moves along
    BOOL running = _edge && CACurrentMediaTime() - _edgeSince > .35; if (running) { CGFloat v = (_edge < 0 ? -1 : 1) * (abs(_edge) == 2 ? 230 : 260); RTGlide *g = abs(_edge) == 2 ? _stack : _to.glide; [self pull:g]; if (g) { g.held = YES; g.at += v * dt; g.v = 0; g.to = g.at; } }
    [self aim]; return _edge != 0 || _waits;
}
- (CGPoint)middleOf:(NSString *)bid { for (RTRack *r in [@[_inner, _low] arrayByAddingObjectsFromArray:_racks]) if (!r.hidden && !r.shelf.live && (r != _inner || _openKey) && (r != _low || _pinned)) for (RTKeyTile *t in r.tiles) if (!t.hidden && [t.place.ident isEqual:bid]) { CGPoint c = [r convertPoint:CGPointMake(t.center.x, t.center.y - 8) toView:self]; if (c.x > 20 && c.x < 410 && c.y > 0 && c.y < self.bounds.size.height) return c; } return CGPointMake(-1, -1); }
- (void)drop:(BOOL)keep {
    if (!self.dragging) return; _edge = 0; if (keep) [self aim:YES]; [self pull:nil]; UIView *f = _float; _float = nil; _touched = nil; _axis = 0; RTData *d = RTData.shared; [_thud impactOccurred]; CGPoint end = CGPointMake(-1, -1); BOOL inside = keep && (_into || _onto); RTSection *made = nil;
    if (_moving) {
        NSMutableArray *order = [[_loop valueForKey:@"key"] mutableCopy]; RTShelf *s = _moving; BOOL moved = keep && _gap != _firstGap; if (!keep && _gap != _firstGap) [self slide:_firstGap slot:_slot]; _moving = nil; if (moved) { if (_pinned) [order addObject:_pinned.key]; d.shelfKeys = order; } [self reload];
        for (RTRack *r in _racks) if (!r.hidden && [r.shelf.key isEqual:s.key]) end = [self convertPoint:CGPointMake(215, _start + r.index * _row - _stack.to + _row / 2) toView:f.superview];
    } else {
        RTPlace *p = _held; RTSection *from = _origin, *into = _into; RTShelf *to = _to; RTPlace *onto = keep && !_into ? _onto : nil; NSInteger gap = _gap; NSString *bid = p.ident; NSMutableArray *order = nil; if (keep && to) { order = [[[self restOf:to] valueForKey:@"ident"] mutableCopy]; [order insertObject:bid atIndex:MIN((NSUInteger)gap, order.count)]; }
        if (!keep && to) { if (to != _from1) [self leave]; } _held = _onto = nil; _spotShelf = nil; _waits = NO; _origin = _into = nil; _to = nil; _stale = NO;
        if (keep && into) { [d drop:bid from:from in:into order:nil]; for (RTRack *r in [_racks arrayByAddingObject:_low]) for (RTKeyTile *t in r.tiles) if (!t.hidden && !r.hidden && t.place.folder == into) end = [r convertPoint:t.center toView:f.superview]; }
        else if (onto) made = [d fold:bid onto:onto.app.bid from:from in:onto.section];
        else if (keep && to) { BOOL same = to.section == from && [order isEqual:[d idsIn:from]]; if (!same) [d drop:bid from:from in:to.section order:order]; }
        [self reload]; [self pose]; if (!into || !keep) { CGPoint c = [self middleOf:made ? made.mark : bid]; if (c.x >= 0) end = [self convertPoint:CGPointMake(c.x, c.y + 8) toView:f.superview]; } _from1 = nil;
    }
    [self start]; BOOL seen = end.x >= 0; [UIView animateWithDuration:.22 delay:0 options:UIViewAnimationOptionCurveEaseOut animations:^{ f.transform = !seen || inside ? CGAffineTransformMakeScale(.3, .3) : CGAffineTransformIdentity; if (seen) f.center = end; f.alpha = seen ? .6 : 0; } completion:^(BOOL done) { [f removeFromSuperview]; if (made) [self showFolder:made]; }];
}

- (void)showFolder:(RTSection *)f {      // the new folder opens, so its name can be changed
    if (self.dragging || _touched || _openKey) return; for (RTRack *r in [@[_low] arrayByAddingObjectsFromArray:_racks]) for (RTKeyTile *t in r.tiles) if (!r.hidden && !t.hidden && t.place.folder == f) { [self openFolder:f on:r]; return; }
}

#pragma mark Touch

- (RTRack *)rackAt:(CGPoint)p {
    if (_openKey && CGRectContainsPoint(_drawer.frame, p)) return _inner; if (_pinned && CGRectContainsPoint(_low.frame, p)) return _low;
    for (RTRack *r in _racks) if (!r.hidden && CGRectContainsPoint(r.frame, p) && CGRectContainsPoint(_view.frame, p)) return r; return nil;
}
- (RTKeyTile *)tileAt:(CGPoint)p on:(RTRack *)r { CGPoint q = [r convertPoint:p fromView:self]; for (RTKeyTile *t in r.tiles) if (!t.hidden && t.place && fabs(q.x - t.center.x) < kPitch / 2 && q.y > t.frame.origin.y - 12) return t; return nil; }
- (CGRect)keyOf:(RTKeyTile *)t { return [t.superview convertRect:CGRectMake(t.center.x - kKeyWide / 2, t.center.y - t.bounds.size.height / 2, kKeyWide, kKeyTall) toView:self]; }
- (BOOL)askFor:(RTKeyTile *)t on:(RTRack *)r {      // a held app: its menu
    RTPlace *p = t.place; if (!self.menu || _editing || !p.ident || (p.app && !r.shelf.section && !r.shelf.live)) return NO; CGRect key = [self keyOf:t]; RTKeyTile *f = [[RTKeyTile alloc] initDark:r == _inner]; [f setOn:UIColor.clearColor]; [f show:t.place editing:NO]; f.center = CGPointMake(CGRectGetMidX(key), key.origin.y + f.bounds.size.height / 2);
    return self.menu(p.app, p.folder ?: p.section ?: r.shelf.section, f, key, self);
}
- (void)showMenu { for (RTRack *r in @[_low, _racks.firstObject]) for (RTKeyTile *t in r.tiles) if (!r.hidden && !t.hidden && t.place.app && [self askFor:t on:r]) return; }      // for the test
- (void)press:(RTKeyTile *)t { if (_pressed == t) return; [_pressed press:NO]; _pressed = t; [t press:YES]; }
- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)e {
    UITouch *touch = touches.anyObject; CGPoint p = [touch locationInView:self]; RTRack *r = [self rackAt:p]; _axis = 0; _down = p; _touched = r; _lastMove = touch.timestamp; [_tick prepare]; if (!r) return;
    RTGlide *g = r.shelf.glide; _caught = fabs(g.v) > 60 || fabs(_stack.v) > 60; g.held = YES; g.v = 0; if (r != _low && r != _inner) { _stack.held = YES; _stack.v = 0; }
    [self press:_caught ? nil : [self tileAt:p on:r]]; _asking = _quiet = NO; _began = touch.timestamp; _first = _pressed.place.app; _firstKey = _pressed ? [self keyOf:_pressed] : CGRectNull; NSUInteger mine = ++_press; RTKeyTile *t = _pressed; BOOL name = !_caught && [self nameAt:p on:r]; if (!t.place.ident && !name) return; if (!name && _editing && t.place.app && [t minusAt:[t convertPoint:p fromView:self]]) return;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)((_editing ? .22 : .5) * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ if (mine != self->_press || self->_axis || self->_pressed != t) return; self->_press++; [self press:nil]; self->_caught = YES; if (!name && [self askFor:t on:r]) { self->_asking = YES; return; } if (![self liftAt:self->_down]) [self->_thud impactOccurred]; });
}
- (void)touchesMoved:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)e {
    UITouch *touch = touches.anyObject; CGPoint p = [touch locationInView:self]; if (self.dragging) { [self dragTo:p]; return; }
    if (_asking) { if (hypot(p.x - _down.x, p.y - _down.y) < 12) return; _asking = NO; if (self.unhold) self.unhold(); if ([self liftAt:_down]) [self dragTo:p]; return; }      // the menu goes and the app comes along
    RTRack *r = _touched; if (!r) return; CGFloat dx = p.x - _down.x, dy = p.y - _down.y;
    if (!_axis) {
        if (hypot(dx, dy) < 8) return; BOOL side = fabs(dx) > fabs(dy) || r == _low || r == _inner || _fixed; _axis = side ? 1 : 2; _press++; [self press:nil];
        if (!side) { [self closeFolder:YES]; [r.shelf.glide let:kPitch]; } else if (_stack.held) [_stack let:_row]; _grab = side ? p.x : p.y; _from = side ? r.shelf.glide.at : _stack.at; [self start]; return;
    }
    RTGlide *g = _axis == 1 ? r.shelf.glide : _stack; CGFloat next = _from - ((_axis == 1 ? p.x : p.y) - _grab); if (_axis == 1 && r.shelf.still) next *= .3; CFTimeInterval dt = touch.timestamp - _lastMove; if (dt > .001) { g.v = g.v * .35 + .65 * (next - g.at) / dt; _lastMove = touch.timestamp; }
    g.held = YES; g.at = next; [self feel:g step:_axis == 1 ? kPitch : _row]; if (!_link) [self pose];
}
- (void)letGo:(CFTimeInterval)time {
    RTRack *r = _touched; _touched = nil; RTGlide *g = r.shelf.glide; if (!_axis || time - _lastMove > .09) { g.v = 0; if (_stack.held) _stack.v = 0; } if (g.held) [g let:kPitch]; if (r.shelf.still) g.to = 0; if (_stack.held) [_stack let:_row]; _axis = 0; [self start];
}
- (BOOL)flicked:(UITouch *)touch {      // a short, quick swipe up that starts on an app and ends about where its shelf ends. A longer one moves the shelves
    CGPoint p = [touch locationInView:self]; CGFloat up = _down.y - p.y; RTRack *r = _touched; if (!r || !_first || !_axis || _asking || _editing || !self.flick || touch.timestamp - _began > .32 || up < 16 || up > .8 * _row || fabs(p.x - _down.x) > .7 * up) return NO;
    if (!self.flick(_first, _firstKey, self)) return NO; BOOL side = _axis == 1; RTGlide *g = side ? r.shelf.glide : _stack; [self letGo:_lastMove + 1]; g.to = round(_from / (side ? kPitch : _row)) * (side ? kPitch : _row); [self start]; return YES;
}
- (void)touchesEnded:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)e {
    _press++; if (self.dragging) { [self dragTo:[touches.anyObject locationInView:self]]; [self drop:YES]; return; } if ([self flicked:touches.anyObject]) return; _asking = NO; RTRack *r = _touched; if (!r) { [self closeFolder:YES]; return; } RTKeyTile *t = _pressed; [self press:nil]; BOOL tap = !_axis && !_caught; [self letGo:touches.anyObject.timestamp]; RTPlace *p = t.place; if (!tap || !p) return; [_tick selectionChanged];
    if (p.folder) { if ([_openKey isEqual:p.folder.key]) [self closeFolder:YES]; else [self openFolder:p.folder on:r]; }
    else if (!p.app) { if (self.add) self.add(); } else if (_editing) { if (self.remove && p.section && [t minusAt:[t convertPoint:_down fromView:self]]) self.remove(p.app, p.section); }
    else { if (self.open) self.open(p.app); if (_openKey) dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(.8 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ [self closeFolder:YES]; }); }
}
- (void)touchesCancelled:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)e { _press++; _asking = NO; [self press:nil]; if (self.dragging) [self drop:NO]; else if (_touched) [self letGo:0]; }
@end
