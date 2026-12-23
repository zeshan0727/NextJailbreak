// Shelves, the second home style: one shelf for each section. A shelf moves sideways by itself, the stack moves up and down, and neither ends.
// A folder opens as a drawer under its shelf. Nothing here runs while the screen is still.
#import "Rotor.h"

static CGFloat kPitch = 86, kLead = 0;       // set with the theme: rounded shelves are a little narrower
static const CGFloat kRow = 108, kDrawer = 118, kKeyWide = 58, kKeyTall = 50; // one app's place (above), a shelf, an open folder, a key
static NSInteger RTWrap(NSInteger a, NSInteger n) { return n ? ((a % n) + n) % n : 0; }

@interface RTGlide : NSObject                  // one direction of movement: a spring that comes to rest on a whole place
@property(nonatomic) CGFloat at, v, to;
@property(nonatomic) BOOL held;
@property(nonatomic) NSInteger notch;
@end
@implementation RTGlide
- (BOOL)move:(CGFloat)dt {                     // NO when it rests
    if (_held || (_at == _to && !_v)) return NO; int n = MAX(1, (int)ceil(dt / .006)); CGFloat h = dt / n;
    for (int i = 0; i < n; i++) { _v += (130 * (_to - _at) - 19 * _v) * h; _at += _v * h; }
    if (fabs(_to - _at) < .15 && fabs(_v) < 3) { _at = _to; _v = 0; } return YES;
}
- (void)let:(CGFloat)step { _held = NO; _v = MAX(-4200, MIN(4200, _v)); _to = round((_at + _v * .3) / step) * step; }
- (void)rest:(CGFloat)step { _held = NO; _v = 0; _at = _to = round(_at / step) * step; }
@end

@interface RTPlace : NSObject                  // an app, a folder, or with neither the Add button
@property(nonatomic, strong) RTApp *app;
@property(nonatomic, strong) RTSection *folder, *section;
@end
@implementation RTPlace @end

@interface RTShelf : NSObject
@property(nonatomic, copy) NSString *key, *name;
@property(nonatomic, strong) NSArray *places;  // RTPlace, or NSNull for an empty place
@property(nonatomic, strong) RTGlide *glide;
@property(nonatomic, strong) NSArray<UIColor *> *wash;
@property(nonatomic, strong) UIColor *teeth, *on, *line;
@end
@implementation RTShelf
- (RTPlace *)place:(NSInteger)i { id x = self.places.count ? self.places[RTWrap(i, self.places.count)] : nil; return [x isKindOfClass:RTPlace.class] ? x : nil; }
@end

#pragma mark - Key

@interface RTKeyTile : UIView
@property(nonatomic, strong) RTPlace *place;
@property(nonatomic) NSInteger index;
- (instancetype)initDark:(BOOL)dark;
- (void)setOn:(UIColor *)color;                // the text on its shelf
- (void)show:(RTPlace *)p editing:(BOOL)editing;
@end
@implementation RTKeyTile { BOOL _dark; CGFloat _low; UIView *_cap; RTHole *_hole; NSArray<RTHole *> *_minis; UILabel *_name, *_badge; UIImageView *_lock; UIColor *_front; }
- (instancetype)initDark:(BOOL)dark {          // dark: inside an open folder
    if ((self = [super initWithFrame:CGRectMake(0, 0, kPitch, kKeyTall + 18)])) {
        BOOL smooth = RTSmooth(); UIColor *back = dark ? RTWheel : RTKeyBack; _dark = dark; _low = smooth ? 0 : 2.5; _front = dark ? RTInk : RTKeyFront; _index = NSNotFound; self.userInteractionEnabled = NO; CGFloat x = (kPitch - kKeyWide) / 2;
        _cap = [[UIView alloc] initWithFrame:CGRectMake(x, 0, kKeyWide, kKeyTall)]; _cap.backgroundColor = back; _cap.layer.cornerRadius = smooth ? 17 : 12; _cap.clipsToBounds = YES; if (smooth && !dark && RTKeyLine()) { _cap.layer.borderWidth = 1.5; _cap.layer.borderColor = RTKeyLine().CGColor; } UIView *lip = [[UIView alloc] initWithFrame:CGRectMake(0, kKeyTall - 5, kKeyWide, 5)]; lip.backgroundColor = dark ? RTBlend(RTWheel, RTInk, .42) : RTKeyLip; lip.hidden = smooth; [_cap addSubview:lip]; [self addSubview:_cap];
        _hole = [[RTHole alloc] initWithSize:kKeyTall back:UIColor.clearColor tint:_front]; [self addSubview:_hole];
        _name = [[UILabel alloc] initWithFrame:CGRectMake(2, kKeyTall + 2, kPitch - 4, 16)]; _name.font = RTFont(12, UIFontWeightBold); _name.textColor = RTText; _name.textAlignment = NSTextAlignmentCenter; _name.adjustsFontSizeToFitWidth = YES; _name.minimumScaleFactor = .82; _name.lineBreakMode = NSLineBreakByTruncatingTail; [self addSubview:_name];
        _badge = [UILabel new]; _badge.font = RTFont(12, UIFontWeightBold); _badge.textColor = RTEdge; _badge.textAlignment = NSTextAlignmentCenter; _badge.layer.borderWidth = 2; _badge.layer.borderColor = RTEdge.CGColor; _badge.layer.cornerRadius = 10.5; _badge.clipsToBounds = YES; _badge.hidden = YES; [self addSubview:_badge];
        _lock = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"lock.fill" withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:9 weight:UIImageSymbolWeightBold]]]; _lock.frame = CGRectMake(x + kKeyWide - 13, kKeyTall - 14, 18, 18); _lock.contentMode = UIViewContentModeCenter; _lock.backgroundColor = RTPale(.2); _lock.tintColor = RTEdge; _lock.layer.cornerRadius = 9; _lock.layer.borderWidth = 2; _lock.layer.borderColor = RTEdge.CGColor; _lock.hidden = YES; [self addSubview:_lock];
        self.isAccessibilityElement = YES; self.accessibilityTraits = UIAccessibilityTraitButton;
    }
    return self;
}
- (void)setOn:(UIColor *)c { if (!_dark) _name.textColor = c; }
- (void)show:(RTPlace *)p editing:(BOOL)editing {
    _place = p; RTApp *app = p.app; RTSection *folder = p.folder; RTData *d = RTData.shared; for (RTHole *m in _minis) m.hidden = YES; CGPoint middle = CGPointMake(kPitch / 2, kKeyTall / 2 - _low);
    BOOL real = app && d.icons != RTIconsLine && [RTHole icon:app.bid]; _cap.hidden = real; _hole.center = real ? CGPointMake(kPitch / 2, kKeyTall / 2) : middle; _hole.hidden = folder != nil;      // the app's own icon needs no key under it
    if (folder) {
        if (!_minis) { NSMutableArray *all = [NSMutableArray new]; for (int i = 0; i < 4; i++) { RTHole *m = [[RTHole alloc] initWithSize:21 back:UIColor.clearColor tint:RTMini]; m.center = CGPointMake(middle.x + (i % 2 ? 11 : -11), middle.y + (i > 1 ? 10 : -10)); [self addSubview:m]; [all addObject:m]; } _minis = all; }
        NSArray<RTApp *> *apps = [d appsIn:folder]; for (NSUInteger i = 0; i < 4 && i < apps.count; i++) { _minis[i].hidden = NO; [_minis[i] showApp:apps[i]]; }
    } else if (app) [_hole showApp:app]; else [_hole showSymbol:@"plus"];
    _name.text = folder ? folder.name : app ? app.name : @"Add"; _name.hidden = ![d on:@"showNames"]; self.accessibilityLabel = folder ? [folder.name stringByAppendingString:@", folder"] : _name.text;
    BOOL minus = editing && app; NSString *mark = minus ? @"−" : app && !editing ? [d badge:app.bid] : nil; _badge.hidden = !mark;
    if (mark) { _badge.text = mark; _badge.backgroundColor = minus ? RTHot : UIColor.whiteColor; CGFloat w = MAX(21, ceil([_badge sizeThatFits:CGSizeMake(60, 21)].width) + 10); _badge.frame = CGRectMake(kPitch / 2 + kKeyWide / 2 + 6 - w, -6, w, 21); [self bringSubviewToFront:_badge]; }
    _lock.hidden = editing || !app || ![d isLocked:app.bid]; [self bringSubviewToFront:_lock];
}
- (void)press:(BOOL)down { [UIView animateWithDuration:.1 delay:0 options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionAllowUserInteraction animations:^{ CGAffineTransform t = down ? CGAffineTransformMakeTranslation(0, 3) : CGAffineTransformIdentity; for (UIView *v in [@[self->_cap, self->_hole] arrayByAddingObjectsFromArray:self->_minis ?: @[]]) v.transform = t; self->_cap.alpha = self->_hole.alpha = down ? .75 : 1; } completion:nil]; }
- (BOOL)minusAt:(CGPoint)p { return hypot(p.x - CGRectGetMidX(_badge.frame), p.y - CGRectGetMidY(_badge.frame)) < 24; }      // larger than the red button looks
@end

#pragma mark - New apps

@implementation RTFresh { RTWash *_face; UILabel *_title, *_about; UIScrollView *_row; NSArray<RTKeyTile *> *_tiles; NSArray<RTApp *> *_apps; }
- (instancetype)initWithFrame:(CGRect)f {
    if ((self = [super initWithFrame:f])) {
        if (!RTData.shared.shelves) kPitch = 82; UIColor *on = RTShelfOn(1, 6), *line = RTShelfLine(1);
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
@end

#pragma mark - One shelf on screen

@interface RTRack : UIView
@property(nonatomic, strong) RTShelf *shelf;
@property(nonatomic) NSInteger index;
@property(nonatomic, strong) NSMutableArray<RTKeyTile *> *tiles;
- (instancetype)initDark:(BOOL)dark;
@end
@implementation RTRack { UIView *_clip, *_teeth; RTWash *_face; BOOL _smooth; UILabel *_title; BOOL _dark; }
- (instancetype)initDark:(BOOL)dark {
    if ((self = [super initWithFrame:CGRectMake(0, 0, 430, kRow)])) {
        _dark = dark; _smooth = RTSmooth(); _index = NSNotFound; self.clipsToBounds = YES; self.userInteractionEnabled = NO; _tiles = [NSMutableArray new]; _clip = [UIView new]; _clip.clipsToBounds = YES; _clip.layer.cornerRadius = _smooth ? 20 : 0; [self addSubview:_clip]; _face = [RTWash new]; [_clip addSubview:_face]; _teeth = [[UIView alloc] initWithFrame:CGRectMake(-18, 0, 466, 7)]; _teeth.hidden = dark || _smooth; [_clip addSubview:_teeth];
        _title = [[UILabel alloc] initWithFrame:CGRectMake(_smooth ? 22 : 14, _smooth && !dark ? 9 : 10, 300, 17)]; _title.font = RTFont(dark ? 14 : 13, UIFontWeightHeavy); _title.textColor = RTWheel; [_clip addSubview:_title];
        for (int i = 0; i < 7; i++) { RTKeyTile *t = [[RTKeyTile alloc] initDark:dark]; t.hidden = YES; [_clip addSubview:t]; [_tiles addObject:t]; }
    }
    return self;
}
+ (UIColor *)teeth:(UIColor *)c {              // one tooth and one gap, repeated
    UIGraphicsImageRenderer *r = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(18, 7)]; return [UIColor colorWithPatternImage:[r imageWithActions:^(UIGraphicsImageRendererContext *x) { [c setFill]; UIRectFill(CGRectMake(0, 0, 9, 7)); }]];
}
- (void)clear { for (RTKeyTile *t in _tiles) t.index = NSNotFound; }
- (void)setShelf:(RTShelf *)s {
    _shelf = s; [self clear]; _title.text = s.name; if (_dark) { _face.colors = @[RTSolid]; return; } _face.colors = s.wash; _title.textColor = s.on; for (RTKeyTile *t in _tiles) t.on = s.on; _clip.layer.borderWidth = s.line ? 1.5 : 0; _clip.layer.borderColor = s.line.CGColor; if (!_smooth) { if (!s.teeth) s.teeth = [RTRack teeth:s.wash[0]]; _teeth.backgroundColor = s.teeth; }
}
- (void)poseEditing:(BOOL)editing {
    CGFloat h = self.bounds.size.height, at = _shelf.glide.at, y = _dark ? 38 : MAX(26, h * .5 - 23); CGRect clip = _smooth ? CGRectMake(8, _dark ? 0 : 3, 414, _dark ? h : h - 6) : self.bounds; _clip.frame = clip; _clip.bounds = clip; _face.frame = _smooth || _dark ? clip : CGRectMake(0, 7, 430, h - 10);      // what is on the shelf keeps the row's own coordinates _teeth.frame = CGRectMake(-18 - fmod(fmod(at, 18) + 18, 18) + 18, 0, 466, 7);
    NSInteger first = (NSInteger)floor(at / kPitch), n = _tiles.count;
    for (NSInteger k = 0; k < n; k++) {
        RTKeyTile *t = _tiles[k]; NSInteger i = first + RTWrap(k - first, n); CGFloat x = kLead + i * kPitch - at; RTPlace *p = x < 430 ? [_shelf place:i] : nil; if (!p) { t.hidden = YES; t.index = NSNotFound; t.place = nil; continue; }
        if (t.index != i || t.place != p) { t.index = i; [t show:p editing:editing]; } t.hidden = NO; t.center = CGPointMake(x + kPitch / 2, y + t.bounds.size.height / 2);
    }
}
@end

#pragma mark - The stack

@implementation RTShelves {
    UIView *_view, *_drawer; RTRack *_low, *_inner; NSMutableArray<RTRack *> *_racks; NSArray<RTShelf *> *_loop; RTShelf *_pinned; NSMutableDictionary<NSString *, RTGlide *> *_glides; RTGlide *_stack; CGFloat _row, _start; BOOL _fixed, _editing;
    CADisplayLink *_link; CFTimeInterval _lastTime, _lastHaptic; UISelectionFeedbackGenerator *_tick; UIImpactFeedbackGenerator *_thud;
    RTRack *_touched; RTKeyTile *_pressed; CGPoint _down; CGFloat _grab, _from; CFTimeInterval _lastMove; int _axis; BOOL _caught, _drawerUp; NSUInteger _press; NSString *_openKey;
}
- (instancetype)initWithFrame:(CGRect)f {
    if ((self = [super initWithFrame:f])) {
        BOOL smooth = RTSmooth(); kPitch = smooth ? 82 : 86; kLead = smooth ? 10 : 0; _tick = [UISelectionFeedbackGenerator new]; _thud = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleMedium]; self.multipleTouchEnabled = NO; self.exclusiveTouch = YES; self.clipsToBounds = YES; _racks = [NSMutableArray new]; _glides = [NSMutableDictionary new]; _stack = [RTGlide new];
        _view = [UIView new]; _view.clipsToBounds = YES; _view.userInteractionEnabled = NO; [self addSubview:_view]; _low = [[RTRack alloc] initDark:NO]; [self addSubview:_low];
        _drawer = [UIView new]; _drawer.clipsToBounds = YES; _drawer.hidden = YES; _drawer.backgroundColor = smooth ? UIColor.clearColor : RTBase; [self addSubview:_drawer]; _inner = [[RTRack alloc] initDark:YES]; _inner.frame = CGRectMake(0, 0, 430, kDrawer); [_drawer addSubview:_inner];
        __weak typeof(self) me = self; UIButton *close = RTButton(@"Close", nil, 14, RTWheel, ^{ [me closeFolder:YES]; }); close.frame = CGRectMake(344, 0, 72, 38); close.tag = 1; [_drawer addSubview:close];
    }
    return self;
}
- (void)didMoveToWindow { [super didMoveToWindow]; if (self.window) return; [self stop]; [self settle]; [self closeFolder:NO]; }
- (void)layoutSubviews { [super layoutSubviews]; if (_loop && fabs(self.bounds.size.height - CGRectGetMaxY(_low.frame)) > 1) [self reload]; }
- (void)setEditing:(BOOL)v { if (_editing == v) return; _editing = v; for (RTRack *r in [_racks arrayByAddingObjectsFromArray:@[_low, _inner]]) [r clear]; [self pose]; }
- (BOOL)editing { return _editing; }
- (BOOL)folderOpen { return _openKey != nil; }
- (void)settle { _press++; [self press:nil]; _touched.shelf.glide.held = NO; _touched = nil; _axis = 0; for (RTGlide *g in _glides.allValues) [g rest:kPitch]; [_stack rest:_row ?: kRow]; }

#pragma mark Content

- (RTGlide *)glide:(NSString *)key { RTGlide *g = _glides[key]; if (!g) _glides[key] = g = [RTGlide new]; return g; }
- (RTShelf *)shelf:(NSString *)key name:(NSString *)name places:(NSArray<RTPlace *> *)places section:(RTSection *)n {
    RTShelf *s = [RTShelf new]; s.key = key; s.name = name; s.glide = [self glide:key]; NSMutableArray *all = [places mutableCopy]; if (!all.count) { RTPlace *add = [RTPlace new]; add.section = n; [all addObject:add]; }
    while (all.count < 5) [all addObject:NSNull.null]; s.places = all; return s;      // a short shelf gets empty places, so an app is never on screen twice
}
- (NSArray<RTPlace *> *)placesIn:(RTSection *)n { NSMutableArray *out = [NSMutableArray new]; for (RTApp *a in [RTData.shared appsIn:n]) { RTPlace *p = [RTPlace new]; p.app = a; p.section = n; [out addObject:p]; } return out; }
- (void)reload {
    RTData *d = RTData.shared; CGFloat tall = self.bounds.size.height; if (tall < 200 || !d.sections) return; NSMutableArray<RTShelf *> *loop = [NSMutableArray new]; _pinned = nil;
    for (NSString *key in d.shelfKeys) {
        RTShelf *s = nil; if ([key isEqual:RTFolderShelf]) { NSMutableArray *all = [NSMutableArray new]; for (RTSection *n in d.shownSections) if (n.folder) { RTPlace *p = [RTPlace new]; p.folder = p.section = n; [all addObject:p]; } s = [self shelf:key name:@"Folders" places:all section:nil]; }
        else { RTSection *n = [d section:key]; s = [self shelf:key name:n.name places:[self placesIn:n] section:n]; } if ([key isEqual:d.fixedShelf]) _pinned = s; else [loop addObject:s];
    }
    NSInteger all = loop.count; for (NSInteger i = 0; i < all; i++) { loop[i].wash = RTShelfWash(i, all); loop[i].on = RTShelfOn(i, all); loop[i].line = RTShelfLine(i); } _pinned.wash = RTShelfWash(-1, all); _pinned.on = RTShelfOn(-1, all); _pinned.line = RTShelfLine(-1);
    NSInteger low = _pinned ? 1 : 0, rows = MAX(2, MIN(lround(tall / kRow), (NSInteger)floor(tall / 98))), seen = rows - low, count = loop.count; _fixed = count < seen; _row = _fixed ? MIN(132, tall / MAX(1, count + low)) : tall / rows; _start = _fixed ? tall - (count + low) * _row : 0; if (_fixed) { _stack.at = _stack.to = _stack.v = 0; } else if (!_stack.held && !_stack.v) [_stack rest:_row];
    _loop = loop; _low.hidden = !_pinned; _low.frame = CGRectMake(0, tall - _row, 430, _row); if (_pinned) _low.shelf = _pinned; _view.frame = CGRectMake(0, 0, 430, tall - low * _row); NSInteger want = _fixed ? count : seen + 1;
    while ((NSInteger)_racks.count < want) { RTRack *r = [[RTRack alloc] initDark:NO]; [_view addSubview:r]; [_racks addObject:r]; } while ((NSInteger)_racks.count > want) { [_racks.lastObject removeFromSuperview]; [_racks removeLastObject]; }
    for (RTRack *r in _racks) r.index = NSNotFound;
    if (_openKey) { RTSection *n = [d section:_openKey]; if (n.folder && n.on) _inner.shelf = [self shelf:[@"in " stringByAppendingString:n.key] name:n.name places:[self placesIn:n] section:n]; else [self closeFolder:NO]; }
    [self pose];
}

#pragma mark Drawing and motion

- (void)pose {
    NSInteger n = _racks.count, first = _fixed || !_row ? 0 : (NSInteger)floor(_stack.at / _row);
    for (NSInteger k = 0; k < n; k++) {
        RTRack *r = _racks[k]; NSInteger i = first + RTWrap(k - first, n); RTShelf *s = _loop.count ? _loop[RTWrap(i, _loop.count)] : nil; r.hidden = !s; if (!s) continue; if (r.index != i || r.shelf != s) { r.index = i; r.shelf = s; }
        r.frame = CGRectMake(0, _start + i * _row - _stack.at, 430, _row); [r poseEditing:_editing];
    }
    if (_pinned) [_low poseEditing:_editing]; if (_openKey) [_inner poseEditing:_editing];
}
- (void)start { if (_link || !self.window) return; _link = [CADisplayLink displayLinkWithTarget:self selector:@selector(step:)]; _link.preferredFrameRateRange = CAFrameRateRangeMake(80, 120, 120); _lastTime = 0; [_link addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes]; }
- (void)stop { [_link invalidate]; _link = nil; }
- (void)step:(CADisplayLink *)link {
    CFTimeInterval dt = _lastTime ? MIN(.032, link.timestamp - _lastTime) : 1 / 120.0; _lastTime = link.timestamp; BOOL busy = NO;
    for (RTGlide *g in _glides.allValues) if ([g move:dt]) { busy = YES; [self feel:g step:kPitch]; } if ([_stack move:dt]) { busy = YES; [self feel:_stack step:_row]; }
    [self pose]; if (!busy) [self stop];
}
- (void)feel:(RTGlide *)g step:(CGFloat)step { NSInteger n = lround(g.at / step); if (n == g.notch) return; g.notch = n; CFTimeInterval now = CACurrentMediaTime(); if (now - _lastHaptic > .03) { _lastHaptic = now; [_tick selectionChanged]; } }
- (void)move:(NSInteger)places shelf:(NSInteger)i { RTShelf *s = i < 0 ? _pinned : i < (NSInteger)_loop.count ? _loop[i] : nil; if (!s) return; [s.glide rest:kPitch]; s.glide.to += places * kPitch; [self start]; }
- (void)climb:(NSInteger)rows { if (_fixed) return; [_stack rest:_row]; _stack.to += rows * _row; [self start]; }

#pragma mark Folders

- (void)openFolder:(RTSection *)n on:(RTRack *)r {
    [self closeFolder:NO]; _openKey = n.key; [self glide:[@"in " stringByAppendingString:n.key]].at = 0; [_glides[[@"in " stringByAppendingString:n.key]] rest:kPitch]; _inner.shelf = [self shelf:[@"in " stringByAppendingString:n.key] name:n.name places:[self placesIn:n] section:n];
    CGRect from = [r convertRect:r.bounds toView:self]; CGFloat below = CGRectGetMaxY(from), above = CGRectGetMinY(from); _drawerUp = below + kDrawer > self.bounds.size.height; CGFloat y = _drawerUp ? above : below; UIView *close = [_drawer viewWithTag:1];
    _drawer.hidden = NO; _drawer.frame = CGRectMake(0, y, 430, 0); CGFloat top = _drawerUp ? -kDrawer : 0; _inner.frame = CGRectMake(0, top, 430, kDrawer - 3); close.frame = CGRectMake(344, top, 72, 38); [self pose]; [_thud impactOccurred];
    [UIView animateWithDuration:.42 / RTData.shared.folderSpeed delay:0 usingSpringWithDamping:.84 initialSpringVelocity:0 options:UIViewAnimationOptionAllowUserInteraction | UIViewAnimationOptionBeginFromCurrentState animations:^{ self->_drawer.frame = CGRectMake(0, self->_drawerUp ? y - kDrawer : y, 430, kDrawer); self->_inner.frame = CGRectMake(0, 0, 430, kDrawer - 3); close.frame = CGRectMake(344, 0, 72, 38); } completion:nil];
    UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification, _inner);
}
- (void)openFolder { for (RTRack *r in _racks) for (RTKeyTile *t in r.tiles) if (!r.hidden && !t.hidden && t.place.folder && r.frame.origin.y >= -1 && CGRectGetMaxY(r.frame) <= _view.bounds.size.height + 1) { [self openFolder:t.place.folder on:r]; return; } }
- (void)closeFolder:(BOOL)animated {
    if (!_openKey) return; if (_touched == _inner) { _press++; [self press:nil]; _touched = nil; _axis = 0; } _openKey = nil; UIView *close = [_drawer viewWithTag:1]; CGRect f = _drawer.frame; CGFloat top = _drawerUp ? -kDrawer : 0; f.origin.y = _drawerUp ? CGRectGetMaxY(f) : f.origin.y; f.size.height = 0;
    if (!animated || !self.window) { [_drawer.layer removeAllAnimations]; _drawer.hidden = YES; return; } [_tick selectionChanged];
    [UIView animateWithDuration:.26 / RTData.shared.folderSpeed delay:0 options:UIViewAnimationOptionCurveEaseInOut | UIViewAnimationOptionAllowUserInteraction | UIViewAnimationOptionBeginFromCurrentState animations:^{ self->_drawer.frame = f; self->_inner.frame = CGRectMake(0, top, 430, kDrawer - 3); close.frame = CGRectMake(344, top, 72, 38); } completion:^(BOOL done) { if (!self->_openKey) self->_drawer.hidden = YES; }];
}

#pragma mark Touch

- (RTRack *)rackAt:(CGPoint)p {
    if (_openKey && CGRectContainsPoint(_drawer.frame, p)) return _inner; if (_pinned && CGRectContainsPoint(_low.frame, p)) return _low;
    for (RTRack *r in _racks) if (!r.hidden && CGRectContainsPoint(r.frame, p) && CGRectContainsPoint(_view.frame, p)) return r; return nil;
}
- (RTKeyTile *)tileAt:(CGPoint)p on:(RTRack *)r { CGPoint q = [r convertPoint:p fromView:self]; for (RTKeyTile *t in r.tiles) if (!t.hidden && t.place && fabs(q.x - t.center.x) < kPitch / 2 && q.y > t.frame.origin.y - 12) return t; return nil; }
- (void)press:(RTKeyTile *)t { if (_pressed == t) return; [_pressed press:NO]; _pressed = t; [t press:YES]; }
- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)e {
    UITouch *touch = touches.anyObject; CGPoint p = [touch locationInView:self]; RTRack *r = [self rackAt:p]; _axis = 0; _down = p; _touched = r; _lastMove = touch.timestamp; [_tick prepare]; if (!r) return;
    RTGlide *g = r.shelf.glide; _caught = fabs(g.v) > 60 || fabs(_stack.v) > 60; g.held = YES; g.v = 0; if (r != _low && r != _inner) { _stack.held = YES; _stack.v = 0; }
    [self press:_caught ? nil : [self tileAt:p on:r]]; NSUInteger mine = ++_press; RTKeyTile *t = _pressed; if (!t.place.app || _editing) return;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ if (mine != self->_press || self->_axis || self->_pressed != t) return; self->_press++; [self press:nil]; self->_caught = YES; [self->_thud impactOccurred]; if (self.hold) self.hold(); });
}
- (void)touchesMoved:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)e {
    UITouch *touch = touches.anyObject; CGPoint p = [touch locationInView:self]; RTRack *r = _touched; if (!r) return; CGFloat dx = p.x - _down.x, dy = p.y - _down.y;
    if (!_axis) {
        if (hypot(dx, dy) < 8) return; BOOL side = fabs(dx) > fabs(dy) || r == _low || r == _inner || _fixed; _axis = side ? 1 : 2; _press++; [self press:nil];
        if (!side) { [self closeFolder:YES]; [r.shelf.glide let:kPitch]; } else if (_stack.held) [_stack let:_row]; _grab = side ? p.x : p.y; _from = side ? r.shelf.glide.at : _stack.at; [self start]; return;
    }
    RTGlide *g = _axis == 1 ? r.shelf.glide : _stack; CGFloat next = _from - ((_axis == 1 ? p.x : p.y) - _grab); CFTimeInterval dt = touch.timestamp - _lastMove; if (dt > .001) { g.v = g.v * .35 + .65 * (next - g.at) / dt; _lastMove = touch.timestamp; }
    g.held = YES; g.at = next; [self feel:g step:_axis == 1 ? kPitch : _row]; if (!_link) [self pose];
}
- (void)letGo:(CFTimeInterval)time {
    RTRack *r = _touched; _touched = nil; RTGlide *g = r.shelf.glide; if (!_axis || time - _lastMove > .09) { g.v = 0; if (_stack.held) _stack.v = 0; } if (g.held) [g let:kPitch]; if (_stack.held) [_stack let:_row]; _axis = 0; [self start];
}
- (void)touchesEnded:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)e {
    _press++; RTRack *r = _touched; if (!r) { [self closeFolder:YES]; return; } RTKeyTile *t = _pressed; [self press:nil]; BOOL tap = !_axis && !_caught; [self letGo:touches.anyObject.timestamp]; RTPlace *p = t.place; if (!tap || !p) return; [_tick selectionChanged];
    if (p.folder) { if ([_openKey isEqual:p.folder.key]) [self closeFolder:YES]; else [self openFolder:p.folder on:r]; }
    else if (!p.app) { if (self.add) self.add(); } else if (_editing) { if (self.remove && [t minusAt:[t convertPoint:_down fromView:self]]) self.remove(p.app, p.section); }
    else { if (self.open) self.open(p.app); if (_openKey) dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(.8 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ [self closeFolder:YES]; }); }
}
- (void)touchesCancelled:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)e { _press++; [self press:nil]; if (_touched) [self letGo:0]; }
@end
