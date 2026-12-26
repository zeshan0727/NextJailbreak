// Four more home styles: an endless track, a metro map, pads with a knob, and a board of split flaps.
// They share everything that isn't their own shape: the apps, folders, menus, dragging and the touches. Like the shelves, nothing runs while the screen is still.
#import "Rotor.h"
#import <MediaPlayer/MediaPlayer.h>

static NSInteger RTWrapped(NSInteger a, NSInteger n) { return n > 0 ? ((a % n) + n) % n : 0; }
static CGFloat RTBetween(CGFloat v, CGFloat low, CGFloat high) { return MAX(low, MIN(high, v)); }
static BOOL RTClear(UIColor *c) { return CGColorGetAlpha(c.CGColor) < .99; }
static UIColor *RTPlain(NSArray<UIColor *> *wash) { return wash.count > 1 && !RTClear(wash[0]) ? RTBlend(wash[0], wash.lastObject, .5) : wash[0]; }
static UIColor *RTDark(UIColor *c, CGFloat part) { return RTBlend(c, [UIColor colorWithRed:0 green:0 blue:0 alpha:1], part); }
static void RTStill(void (^change)(void)) { [CATransaction begin]; [CATransaction setDisableActions:YES]; change(); [CATransaction commit]; }

#pragma mark - A section, as these styles show it

@interface RTGroup : NSObject
@property(nonatomic, copy) NSString *key, *name;
@property(nonatomic, strong) RTSection *section;   // nil: the folders that are on no shelf
@property(nonatomic, strong) NSArray<RTPlace *> *places;
@property(nonatomic, strong) UIColor *trail, *wash, *on, *line;
@property(nonatomic) NSInteger from, count;        // its part of the track
@end
@implementation RTGroup
@end

#pragma mark - One app

typedef NS_ENUM(NSInteger, RTSeatLook) { RTSeatBelt, RTSeatStop, RTSeatPad, RTSeatFlap, RTSeatBin };

@interface RTSeat : UIView
@property(nonatomic, strong) RTPlace *place;
@property(nonatomic) NSInteger index;
@property(nonatomic) CGVector flow;            // the way the order runs here
@property(nonatomic) CGFloat reach;            // half the way to its neighbor
@property(nonatomic, weak) UIView *twin;       // the flaps draw the app; the seat only knows where it is
@property(nonatomic) BOOL away;                // it is in the hand right now
@property(nonatomic, readonly) CGRect plate;
- (instancetype)initWithLook:(RTSeatLook)look size:(CGSize)size;
- (void)paint:(UIColor *)back on:(UIColor *)on line:(UIColor *)line;
- (void)show:(RTPlace *)p editing:(BOOL)editing;
- (void)put:(CGPoint)p;                        // the point of the line or track it sits on
- (void)press:(BOOL)down;
- (void)bare;                                  // without its name, to be carried around
- (BOOL)minusAt:(CGPoint)p;
@end
@implementation RTSeat { RTSeatLook _look; UIView *_face, *_lip; RTHole *_hole; NSArray<RTHole *> *_minis; UILabel *_name, *_tag, *_badge; UIImageView *_lock; UIColor *_front, *_paint; CGFloat _real; CGPoint _middle; }
- (instancetype)initWithLook:(RTSeatLook)look size:(CGSize)z {
    if ((self = [super initWithFrame:(CGRect){ CGPointZero, z }])) {
        _look = look; _index = NSNotFound; _flow = CGVectorMake(1, 0); _reach = z.width / 2; self.userInteractionEnabled = NO; CGFloat w = z.width, h = z.height, glyph = 52, corner = 15;
        if (look == RTSeatBelt) { _plate = CGRectMake((w - 46) / 2, 4, 46, 46); _real = 48.0 / 52; _front = RTKeyFront; }
        else if (look == RTSeatStop) { _plate = CGRectMake((w - 50) / 2, 0, 50, 50); _real = 32.0 / 52; corner = 25; _front = RTText; }
        else if (look == RTSeatBin) { _plate = CGRectMake((w - 58) / 2, 0, 58, 52); _real = 1; _front = RTInk; }
        else { _plate = CGRectMake(0, 0, w, h - (look == RTSeatPad ? 4 : 0)); glyph = look == RTSeatPad ? 62 : MIN(92, h * .72); _real = (look == RTSeatPad ? 44 : MIN(56, h * .46)) / glyph; corner = 16; _front = RTText; }
        if (look == RTSeatPad) { _lip = [[UIView alloc] initWithFrame:CGRectMake(0, 12, w, h - 12)]; _lip.layer.cornerRadius = corner; [self addSubview:_lip]; }
        _face = [[UIView alloc] initWithFrame:_plate]; _face.layer.cornerRadius = corner; _face.hidden = look == RTSeatFlap; if (look != RTSeatStop) _face.layer.cornerCurve = kCACornerCurveContinuous; [self addSubview:_face];
        if (look == RTSeatBelt) { _face.backgroundColor = RTKeyBack; if (RTKeyLine()) { _face.layer.borderWidth = 1.5; _face.layer.borderColor = RTKeyLine().CGColor; } } else if (look == RTSeatBin) _face.backgroundColor = RTWheel;
        _middle = CGPointMake(CGRectGetMidX(_plate), CGRectGetMidY(_plate)); _hole = [[RTHole alloc] initWithSize:glyph back:UIColor.clearColor tint:_front]; [self addSubview:_hole];
        BOOL in = look == RTSeatPad || look == RTSeatFlap; CGFloat size = look == RTSeatFlap ? 14 : look == RTSeatBelt ? 11 : 12;
        _name = [[UILabel alloc] initWithFrame:in ? CGRectMake(4, CGRectGetMaxY(_plate) - (look == RTSeatFlap ? MAX(24, h * .24) : 25), w - 8, 18) : CGRectMake(1, CGRectGetMaxY(_plate) + 1, w - 2, 16)]; _name.font = RTFont(size, UIFontWeightBold); _name.textColor = RTText; _name.textAlignment = NSTextAlignmentCenter; _name.adjustsFontSizeToFitWidth = YES; _name.minimumScaleFactor = .8; _name.lineBreakMode = NSLineBreakByTruncatingTail; [self addSubview:_name];
        _badge = [UILabel new]; _badge.font = RTFont(12, UIFontWeightBold); _badge.textColor = RTEdge; _badge.textAlignment = NSTextAlignmentCenter; _badge.layer.borderWidth = 2; _badge.layer.borderColor = RTEdge.CGColor; _badge.layer.cornerRadius = 10.5; _badge.clipsToBounds = YES; [self addSubview:_badge];
        _lock = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"lock.fill" withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:9 weight:UIImageSymbolWeightBold]]]; _lock.frame = in ? CGRectMake(7, 7, 18, 18) : CGRectMake(CGRectGetMaxX(_plate) - 12, CGRectGetMaxY(_plate) - 14, 18, 18); _lock.contentMode = UIViewContentModeCenter; _lock.backgroundColor = RTPale(.2); _lock.tintColor = RTEdge; _lock.layer.cornerRadius = 9; _lock.layer.borderWidth = 2; _lock.layer.borderColor = RTEdge.CGColor; [self addSubview:_lock];
        self.isAccessibilityElement = YES; self.accessibilityTraits = UIAccessibilityTraitButton;
    }
    return self;
}
- (void)tint:(UIColor *)c { if ([c isEqual:_front]) return; _front = c; CGPoint at = _hole.center; CGFloat s = _hole.bounds.size.width; RTHole *new = [[RTHole alloc] initWithSize:s back:UIColor.clearColor tint:c]; new.center = at; new.hidden = _hole.hidden; [self insertSubview:new aboveSubview:_hole]; [_hole removeFromSuperview]; _hole = new; for (RTHole *m in _minis) [m removeFromSuperview]; _minis = nil; }
- (void)paint:(UIColor *)back on:(UIColor *)on line:(UIColor *)line {
    if (_look == RTSeatBelt) { _name.textColor = _tag.textColor = on; return; }
    if (_look == RTSeatStop) { _face.layer.borderWidth = 5; _face.layer.borderColor = back.CGColor; _face.backgroundColor = RTSolid; _paint = back; return; }      // filled in show: when there is something new
    if (_look == RTSeatPad) { _face.backgroundColor = back; _face.layer.borderWidth = line ? 1.5 : 0; _face.layer.borderColor = line.CGColor; _lip.backgroundColor = RTDark(back, .38); _lip.hidden = RTClear(back); _name.textColor = on; [self tint:on]; return; }
    if (_look == RTSeatFlap) { _name.textColor = on; [self tint:on]; }
}
- (void)put:(CGPoint)p { BOOL in = _look != RTSeatStop; self.center = in ? p : CGPointMake(p.x, p.y + self.bounds.size.height / 2 - 25); }
- (void)show:(RTPlace *)p editing:(BOOL)editing {
    _place = p; RTData *d = RTData.shared; RTApp *app = p.app; RTSection *folder = p.folder; BOOL title = p.title != nil, none = title || p.blank, in = _look == RTSeatPad || _look == RTSeatFlap, names = [d on:@"showNames"], real = app && d.icons != RTIconsLine && [RTHole icon:app.bid] != nil;
    for (RTHole *m in _minis) m.hidden = YES; _tag.hidden = !title; _hole.hidden = none || folder; _name.hidden = none || !names; _badge.hidden = _lock.hidden = YES; if (_look != RTSeatFlap) _face.hidden = title || (real && (_look == RTSeatBelt || _look == RTSeatBin)); _face.alpha = _lip.alpha = p.blank ? .35 : 1;
    if (title) {
        if (!_tag) { _tag = [[UILabel alloc] initWithFrame:CGRectInset(self.bounds, 4, 0)]; _tag.font = RTFont(17, UIFontWeightHeavy); _tag.textAlignment = NSTextAlignmentCenter; _tag.adjustsFontSizeToFitWidth = YES; _tag.minimumScaleFactor = .55; _tag.numberOfLines = 1; _tag.textColor = _name.textColor; [self addSubview:_tag]; }
        _tag.text = p.title; self.accessibilityLabel = p.title; return;
    }
    if (p.blank) { self.accessibilityLabel = @"Free place"; return; }
    NSString *mark = editing && app ? @"−" : app && !editing ? [d badge:app.bid] : nil; if (_look == RTSeatStop) { BOOL news = mark && !editing; _face.backgroundColor = news ? _paint : RTSolid; [self tint:news ? RTReadable(_paint) : RTText]; }
    CGPoint c = _middle; if (in) c.y = names ? (CGRectGetMinY(_name.frame) + 2) / 2 + 2 : _middle.y; _hole.center = c; CGFloat k = real ? _real : 1; _hole.transform = CGAffineTransformMakeScale(k, k);
    if (folder) {
        CGFloat s = _look == RTSeatFlap ? 27 : _look == RTSeatPad ? 21 : _look == RTSeatStop ? 16 : 19, gap = s * .56; if (!_minis) { NSMutableArray *all = [NSMutableArray new]; for (int i = 0; i < 4; i++) { RTHole *m = [[RTHole alloc] initWithSize:s back:UIColor.clearColor tint:_look == RTSeatBelt ? RTMini : _front]; [self insertSubview:m aboveSubview:_hole]; [all addObject:m]; } _minis = all; }
        NSArray<RTApp *> *apps = [d appsIn:folder]; for (NSUInteger i = 0; i < 4 && i < apps.count; i++) { _minis[i].hidden = NO; _minis[i].center = CGPointMake(c.x + (i % 2 ? gap : -gap), c.y + (i > 1 ? gap : -gap)); [_minis[i] showApp:apps[i]]; }
    } else if (app) [_hole showApp:app]; else [_hole showSymbol:@"plus"];
    _name.text = folder ? folder.name : app ? app.name : @"Add"; self.accessibilityLabel = folder ? [folder.name stringByAppendingString:@", folder"] : _name.text; _badge.hidden = !mark; _lock.hidden = editing || !app || ![d isLocked:app.bid];
    if (mark) { _badge.text = mark; _badge.backgroundColor = editing ? RTHot : UIColor.whiteColor; CGFloat w = MAX(21, ceil([_badge sizeThatFits:CGSizeMake(60, 21)].width) + 10); _badge.frame = CGRectMake(in ? self.bounds.size.width - w - 6 : CGRectGetMaxX(_plate) + (_look == RTSeatStop ? 2 : 7) - w, in ? 6 : -4, w, 21); [self bringSubviewToFront:_badge]; }
}
- (void)bare { _name.hidden = _look != RTSeatPad && _look != RTSeatFlap; if (_look != RTSeatFlap) return; _face.hidden = NO; _face.backgroundColor = RTSolid; }
- (void)press:(BOOL)down { UIView *v = self.twin ?: self; if (_away) return; BOOL pad = _look == RTSeatPad; [UIView animateWithDuration:.1 delay:0 options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionAllowUserInteraction animations:^{ v.alpha = down ? .6 : 1; if (pad) for (UIView *x in @[self->_face, self->_name]) x.transform = down ? CGAffineTransformMakeTranslation(0, 3) : CGAffineTransformIdentity; } completion:nil]; }
- (void)setAway:(BOOL)v { if (_away == v) return; _away = v; (self.twin ?: self).alpha = v ? .2 : 1; }
- (BOOL)minusAt:(CGPoint)p { if (self.twin) return _place.app && hypot(p.x - self.bounds.size.width + 17, p.y - 16) < 26; return !_badge.hidden && hypot(p.x - CGRectGetMidX(_badge.frame), p.y - CGRectGetMidY(_badge.frame)) < 24; }
@end

#pragma mark - An open folder

@interface RTBin : UIView
@property(nonatomic, strong) NSMutableArray<RTSeat *> *seats;
@property(nonatomic, copy) void (^close)(void), (^pen)(void);
@property(nonatomic, readonly) CGFloat most;   // how far it can be moved up
@property(nonatomic) CGFloat at;
- (void)show:(RTSection *)folder places:(NSArray<RTPlace *> *)places room:(CGSize)room editing:(BOOL)editing;
- (UIView *)sheet;
@end
@implementation RTBin { UILabel *_name; UIButton *_shut, *_pencil; UIView *_clip, *_sheet; }
- (instancetype)initWithFrame:(CGRect)f {
    if ((self = [super initWithFrame:f])) {
        self.backgroundColor = RTSolid; self.layer.cornerRadius = 26; self.layer.cornerCurve = kCACornerCurveContinuous; self.layer.borderWidth = 1.5; self.layer.borderColor = RTLine.CGColor; _seats = [NSMutableArray new]; __weak typeof(self) me = self;
        _name = [UILabel new]; _name.font = RTFont(17, UIFontWeightHeavy); _name.textColor = RTText; [self addSubview:_name]; _pencil = RTButton(nil, @"pencil", 15, RTWheel, ^{ if (me.pen) me.pen(); }); _pencil.contentHorizontalAlignment = UIControlContentHorizontalAlignmentRight; _pencil.accessibilityLabel = @"Rename folder"; _shut = RTButton(@"Close", nil, 15, RTWheel, ^{ if (me.close) me.close(); }); [self addSubview:_pencil]; [self addSubview:_shut];
        _clip = [UIView new]; _clip.clipsToBounds = YES; _clip.userInteractionEnabled = NO; [self addSubview:_clip]; _sheet = [UIView new]; [_clip addSubview:_sheet];
    }
    return self;
}
- (UIView *)sheet { return _sheet; }
- (void)show:(RTSection *)f places:(NSArray<RTPlace *> *)places room:(CGSize)room editing:(BOOL)editing {
    CGFloat w = 402, cell = (w - 24) / 4, tall = 80; NSInteger rows = (places.count + 3) / 4, fits = MAX(1, MIN(rows, (NSInteger)((room.height - 74) / tall))); CGFloat h = 48 + fits * tall + 10; CGAffineTransform t = self.transform; self.transform = CGAffineTransformIdentity; self.frame = CGRectMake(14, (room.height - h) / 2, w, h); self.transform = t;
    _name.text = f.name; CGFloat wide = MIN(250, ceil([_name sizeThatFits:CGSizeMake(400, 24)].width)); _name.frame = CGRectMake(18, 10, wide, 26); _pencil.frame = CGRectMake(6, 2, wide + 42, 42); _shut.frame = CGRectMake(w - 82, 2, 72, 42); _clip.frame = CGRectMake(12, 48, w - 24, fits * tall); _sheet.bounds = CGRectMake(0, 0, w - 24, rows * tall); _most = (rows - fits) * tall;
    while (_seats.count < places.count) { RTSeat *s = [[RTSeat alloc] initWithLook:RTSeatBin size:CGSizeMake(cell, 70)]; [_sheet addSubview:s]; [_seats addObject:s]; } while (_seats.count > places.count) { [_seats.lastObject removeFromSuperview]; [_seats removeLastObject]; }
    for (NSUInteger i = 0; i < places.count; i++) { RTSeat *s = _seats[i]; s.center = CGPointMake((i % 4 + .5) * cell, i / 4 * tall + 5 + 35); [s show:places[i] editing:editing]; } self.at = _at;
}
- (void)setAt:(CGFloat)v { _at = RTBetween(v, 0, _most); _sheet.center = CGPointMake(_sheet.bounds.size.width / 2, _sheet.bounds.size.height / 2 - _at); }
@end

#pragma mark - What the four have in common

@interface RTBoard : UIView <RTStack> {
@protected
    NSArray<RTGroup *> *_groups; RTGroup *_fixed;      // _fixed only where the style has a place for it; else it comes first
    UIView *_deck; NSMutableDictionary<NSString *, RTGlide *> *_glides; BOOL _quiet; CGPoint _down, _last; RTPlace *_held;
}
// What each style brings along
- (BOOL)keepsFixed;
- (void)fill;                                  // the sections have changed
- (void)pose;                                  // puts everything where the glides are
- (NSArray<RTSeat *> *)seats;
- (NSArray<RTGlide *> *)moving;
- (CGFloat)stepOf:(RTGlide *)g;
- (void)grabAt:(CGPoint)p;                     // a finger comes down
- (void)pullTo:(CGPoint)p from:(CGPoint)old time:(CGFloat)dt first:(BOOL)first;
- (void)takeBack;                              // the swipe was for the app, not for the board
- (BOOL)carry:(CGPoint)p time:(CGFloat)dt;     // while something is dragged: move on near the edges
- (BOOL)tapAt:(CGPoint)p;                      // where there is no app
- (void)refresh;                               // shows every seat again
@end

@implementation RTBoard {
    BOOL _editing, _moved, _caught, _asking, _inBin, _outside, _stale, _after; CADisplayLink *_link; CFTimeInterval _lastTime, _lastHaptic, _lastMove, _began, _spotSince; UISelectionFeedbackGenerator *_tick; UIImpactFeedbackGenerator *_thud; NSUInteger _press;
    RTSeat *_pressed, *_target; RTApp *_first; CGRect _firstKey; NSString *_openKey; RTBin *_bin;
    RTSection *_origin, *_into; RTPlace *_onto; NSString *_spot; UIView *_float, *_bar, *_halo; CGPoint _finger, _grip;
}
@synthesize menu = _menu, flick = _flick, unhold = _unhold, open = _open, add = _add, remove = _remove, hold = _hold, hint = _hint, rename = _rename, folded = _folded;

- (instancetype)initWithFrame:(CGRect)f {
    if ((self = [super initWithFrame:f])) {
        _tick = [UISelectionFeedbackGenerator new]; _thud = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleMedium]; self.multipleTouchEnabled = NO; self.exclusiveTouch = YES; _glides = [NSMutableDictionary new]; _deck = [[UIView alloc] initWithFrame:self.bounds]; _deck.userInteractionEnabled = NO; [self addSubview:_deck];
        _bar = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 5, 50)]; _bar.layer.cornerRadius = 2.5; _bar.backgroundColor = RTWheel; _bar.layer.borderWidth = 1; _bar.layer.borderColor = RTBase.CGColor; _bar.hidden = YES; _bar.layer.zPosition = 40; [self addSubview:_bar]; _halo = [UIView new]; _halo.layer.borderWidth = 3.5; _halo.layer.borderColor = RTWheel.CGColor; _halo.layer.cornerRadius = 22; _halo.hidden = YES; _halo.userInteractionEnabled = NO; _halo.layer.zPosition = 40; [self addSubview:_halo];
    }
    return self;
}
- (BOOL)keepsFixed { return NO; }
- (void)fill {}
- (void)pose {}
- (NSArray<RTSeat *> *)seats { return @[]; }
- (NSArray<RTGlide *> *)moving { return _glides.allValues; }
- (CGFloat)stepOf:(RTGlide *)g { return 1; }
- (void)grabAt:(CGPoint)p { for (RTGlide *g in self.moving) { g.held = YES; g.v = 0; } }
- (void)pullTo:(CGPoint)p from:(CGPoint)old time:(CGFloat)dt first:(BOOL)first {}
- (void)takeBack {}
- (BOOL)carry:(CGPoint)p time:(CGFloat)dt { return NO; }
- (BOOL)tapAt:(CGPoint)p { return NO; }
- (void)refresh { for (RTSeat *s in self.seats) s.index = NSNotFound; [self pose]; }

- (void)didMoveToWindow { [super didMoveToWindow]; if (self.window) return; [self drop:NO]; [self stop]; _press++; [self press:nil]; _asking = NO; for (RTGlide *g in self.moving) [g rest:[self stepOf:g]]; [self closeFolder:NO]; }
- (void)setFrame:(CGRect)f { [super setFrame:f]; _deck.frame = self.bounds; }
- (BOOL)editing { return _editing; }
- (void)setEditing:(BOOL)v { if (_editing == v) return; if (!v) [self drop:NO]; _editing = v; [self refresh]; if (_openKey) [self loadBin]; }
- (BOOL)folderOpen { return _openKey != nil; }
- (CGRect)folderFrame { return _bin.frame; }
- (BOOL)dragging { return _held != nil; }
- (void)tapped { [_tick selectionChanged]; }
- (void)thud { [_thud impactOccurred]; }

#pragma mark Content

- (RTGlide *)glide:(NSString *)key { RTGlide *g = _glides[key]; if (!g) _glides[key] = g = [RTGlide new]; return g; }
- (NSArray<RTPlace *> *)placesIn:(RTSection *)n {
    RTData *d = RTData.shared; NSMutableArray *out = [NSMutableArray new]; for (NSString *x in [d idsIn:n]) { RTPlace *p = [RTPlace new]; p.section = n; if (RTIsFolder(x)) p.folder = [d folderAt:x]; else p.app = [d app:x]; if (p.ident) [out addObject:p]; }
    if (!out.count && n) { RTPlace *p = [RTPlace new]; p.section = n; [out addObject:p]; } return out;
}
- (void)reload {
    if (_held) { _stale = YES; return; } _stale = NO; RTData *d = RTData.shared; if (self.bounds.size.height < 200 || !d.sections) return; NSMutableArray<RTGroup *> *all = [NSMutableArray new]; _fixed = nil;
    for (NSString *key in d.shelfKeys) {
        RTGroup *g = [RTGroup new]; BOOL loose = [key isEqual:RTFolderShelf]; g.key = key; g.section = loose ? nil : [d section:key]; g.name = loose ? @"Folders" : g.section.name; g.places = [self placesIn:g.section]; if (!g.places.count) continue;
        if (![key isEqual:d.fixedShelf]) [all addObject:g]; else if (self.keepsFixed) _fixed = g; else [all insertObject:g atIndex:0];
    }
    NSInteger n = all.count; for (NSInteger i = 0; i < n; i++) [self color:all[i] index:i of:n]; if (_fixed) [self color:_fixed index:-1 of:n]; _groups = all;
    [self fill]; [self refresh]; if (_openKey) { RTSection *f = [d section:_openKey]; if (f.folder && f.on) [self loadBin]; else [self closeFolder:NO]; }
}
- (void)color:(RTGroup *)g index:(NSInteger)i of:(NSInteger)n { g.trail = RTTrail(i, n); g.wash = RTPlain(RTShelfWash(i, n)); g.on = RTShelfOn(i, n); g.line = RTShelfLine(i); }

#pragma mark Motion

- (void)start { if (_link || !self.window) return; _link = [CADisplayLink displayLinkWithTarget:self selector:@selector(step:)]; _link.preferredFrameRateRange = CAFrameRateRangeMake(80, 120, 120); _lastTime = 0; [_link addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes]; }
- (void)stop { [_link invalidate]; _link = nil; _quiet = NO; }
- (void)step:(CADisplayLink *)link {
    CFTimeInterval dt = _lastTime ? MIN(.032, link.timestamp - _lastTime) : 1 / 120.0; _lastTime = link.timestamp; BOOL busy = NO; for (RTGlide *g in self.moving) if ([g move:dt]) { busy = YES; [self feel:g]; }
    if (_held) { [self carry:_finger time:dt]; [self aim:NO]; busy = YES; } [self pose]; if (!busy) [self stop];
}
- (void)feel:(RTGlide *)g { NSInteger n = lround(g.at / [self stepOf:g]); if (n == g.notch) return; g.notch = n; if (_quiet) return; CFTimeInterval now = CACurrentMediaTime(); if (now - _lastHaptic > .03) { _lastHaptic = now; [_tick selectionChanged]; } }
- (void)first { if (_held) return; _press++; _asking = NO; [self press:nil]; for (RTGlide *g in self.moving) { g.held = NO; g.v = 0; g.to = 0; } _quiet = YES; [self start]; }
- (void)climb:(NSInteger)rows {}
- (void)move:(NSInteger)places shelf:(NSInteger)i {}

#pragma mark Folders

- (void)loadBin { RTSection *f = [RTData.shared section:_openKey]; [_bin show:f places:[self placesIn:f] room:self.bounds.size editing:_editing]; }
- (void)openFolder:(RTSection *)f from:(CGPoint)p {
    [self closeFolder:NO]; _openKey = f.key; if (!_bin) { _bin = [[RTBin alloc] initWithFrame:CGRectZero]; __weak typeof(self) me = self; _bin.close = ^{ [me closeFolder:YES]; }; _bin.pen = ^{ [me nameTapped]; }; _bin.layer.zPosition = 20; [self addSubview:_bin]; } _bin.at = 0; _bin.hidden = NO; _bin.transform = CGAffineTransformIdentity; [self loadBin]; [_thud impactOccurred];
    CGPoint c = _bin.center; _bin.transform = CGAffineTransformScale(CGAffineTransformMakeTranslation(p.x - c.x, p.y - c.y), .15, .15); _bin.alpha = 0;
    [UIView animateWithDuration:.42 / RTData.shared.folderSpeed delay:0 usingSpringWithDamping:.82 initialSpringVelocity:0 options:UIViewAnimationOptionAllowUserInteraction animations:^{ self->_bin.transform = CGAffineTransformIdentity; self->_bin.alpha = 1; self->_deck.alpha = .8; } completion:nil]; [self haze:YES animated:YES]; UIAccessibilityPostNotification(UIAccessibilityScreenChangedNotification, _bin);
}
- (void)haze:(BOOL)on animated:(BOOL)moving { RTHaze(_deck, on, moving ? .3 / RTData.shared.folderSpeed : 0); if (self.folded) self.folded(on, moving); }
- (void)nameTapped { RTSection *f = [RTData.shared section:_openKey]; if (f && self.rename && !_held) self.rename(f); }
- (void)openFolder { for (RTSeat *s in self.seats) if (!s.hidden && s.place.folder) { [self openFolder:s.place.folder from:[self middle:s]]; return; } }
- (void)closeFolder:(BOOL)animated {
    if (!_openKey) return; _openKey = nil; [self haze:NO animated:animated && self.window]; if (!animated || !self.window) { [_bin.layer removeAllAnimations]; _bin.hidden = YES; _deck.alpha = 1; return; } [_tick selectionChanged];
    [UIView animateWithDuration:.24 / RTData.shared.folderSpeed delay:0 options:UIViewAnimationOptionCurveEaseIn | UIViewAnimationOptionAllowUserInteraction | UIViewAnimationOptionBeginFromCurrentState animations:^{ self->_bin.transform = CGAffineTransformMakeScale(.6, .6); self->_bin.alpha = 0; self->_deck.alpha = 1; } completion:^(BOOL done) { if (!self->_openKey) self->_bin.hidden = YES; }];
}

#pragma mark Finding

- (CGPoint)middle:(RTSeat *)s { return [s convertPoint:CGPointMake(CGRectGetMidX(s.plate), CGRectGetMidY(s.plate)) toView:self]; }
- (CGRect)keyOf:(RTSeat *)s { return [s convertRect:s.plate toView:self]; }
- (RTSeat *)seatAt:(CGPoint)p {
    BOOL bin = _openKey != nil; if (bin && !CGRectContainsPoint([self convertRect:_bin.sheet.superview.bounds fromView:_bin.sheet.superview], p)) return nil; RTSeat *best = nil; CGFloat near = 1e9;
    for (RTSeat *s in bin ? _bin.seats : self.seats) { if (s.hidden || !s.place) continue; CGPoint q = [s convertPoint:p fromView:self]; if (!CGRectContainsPoint(CGRectInset(s.bounds, 0, -3), q)) continue; CGPoint m = [self middle:s]; CGFloat d = hypot(p.x - m.x, p.y - m.y); if (d < near) { near = d; best = s; } } return best;
}
- (CGPoint)middleOf:(NSString *)ident { for (RTSeat *s in self.seats) if (!s.hidden && [s.place.ident isEqual:ident]) { CGPoint c = [self middle:s]; if (CGRectContainsPoint(self.bounds, c)) return c; } return CGPointMake(-1, -1); }
- (RTSeat *)copyOf:(RTSeat *)s {
    RTSeatLook look = _bin && [_bin.seats containsObject:s] ? RTSeatBin : [self look]; RTSeat *f = [[RTSeat alloc] initWithLook:look size:s.bounds.size]; RTGroup *g = nil; for (RTGroup *x in _fixed ? [_groups arrayByAddingObject:_fixed] : _groups) if (x.section == s.place.section) g = x; [self dress:f in:g fixed:g && g == _fixed]; [f show:s.place editing:NO]; [f bare]; return f;
}
- (RTSeatLook)look { return RTSeatBelt; }
- (void)dress:(RTSeat *)s in:(RTGroup *)g fixed:(BOOL)fixed { [s paint:g.trail ?: RTWheel on:g.on ?: RTText line:nil]; }
- (BOOL)askFor:(RTSeat *)s {
    RTPlace *p = s.place; if (!self.menu || _editing || !p.ident || (p.app && !p.section)) return NO; RTSeat *f = [self copyOf:s]; CGPoint c = [self middle:s]; f.center = CGPointMake(c.x + f.bounds.size.width / 2 - CGRectGetMidX(f.plate), c.y + f.bounds.size.height / 2 - CGRectGetMidY(f.plate)); return self.menu(p.app, p.folder ?: p.section, f, [self keyOf:s], self);
}
- (void)showMenu { for (RTSeat *s in self.seats) if (!s.hidden && s.place.app && [self askFor:s]) return; }

#pragma mark Dragging
// The app in the hand leaves a pale place behind. A bar shows between which two apps it would go; the middle of a folder takes it in, and the middle of an app, after a short rest, makes a folder of the two.

- (BOOL)liftAt:(CGPoint)p {
    if (_held) return NO; RTSeat *s = [self seatAt:p]; RTPlace *place = s.place; if (!place.ident) return NO; UIView *board = self.superview ?: self; CGPoint c = [self middle:s]; RTSeat *f = [self copyOf:s]; BOOL bin = _openKey != nil; [_thud impactOccurred]; if (!_editing && self.hold) self.hold();
    f.center = [self convertPoint:c toView:board]; f.layer.shadowOpacity = .35; f.layer.shadowRadius = 10; f.layer.shadowOffset = CGSizeMake(0, 7); f.layer.zPosition = 50; [board addSubview:f]; _float = f; _held = place; _origin = place.section; _into = nil; _onto = nil; _target = nil; _spot = nil; _grip = CGPointMake(c.x - p.x, c.y - p.y - 8); _finger = p; for (RTGlide *g in self.moving) if (g.held) { g.v = 0; [g let:[self stepOf:g]]; } if (bin) [self closeFolder:YES];
    [UIView animateWithDuration:.18 animations:^{ f.transform = CGAffineTransformScale(CGAffineTransformMakeRotation(-.05), 1.12, 1.12); }]; [self pose]; [self dragTo:p]; return YES;
}
- (void)dragTo:(CGPoint)p { if (!_held) return; _finger = p; CGPoint c = [self convertPoint:p toView:_float.superview]; _float.center = CGPointMake(c.x + _grip.x, c.y + _grip.y); [self aim:NO]; [self start]; }
- (void)aim:(BOOL)now {
    CGPoint p = CGPointMake(_finger.x + _grip.x, _finger.y + _grip.y); RTSeat *t = nil; CGFloat near = 1e9; for (RTSeat *s in self.seats) { if (s.hidden || !s.place || s.away) continue; CGPoint m = [self middle:s]; CGFloat d = hypot(p.x - m.x, p.y - m.y); if (d < near && d < MAX(62, s.reach * 1.5)) { near = d; t = s; } }
    RTPlace *o = t.place; BOOL app = _held.app != nil, middle = near < (o && o == _onto ? 28 : 19); CGPoint m = t ? [self middle:t] : CGPointZero; BOOL after = t && (p.x - m.x) * t.flow.dx + (p.y - m.y) * t.flow.dy > 0; RTSection *into = app && middle && o.folder && o.folder != _origin ? o.folder : nil; BOOL can = app && middle && o.app && o.section && !o.section.folder && ![o.ident isEqual:_held.ident];
    NSString *spot = t ? [NSString stringWithFormat:@"%@ %d %d", o.ident ?: o.section.key, can, after] : nil; CFTimeInterval time = CACurrentMediaTime(); if (spot != _spot && ![spot isEqual:_spot]) { _spot = spot; _spotSince = time; } RTPlace *onto = can && (o == _onto || time - _spotSince > .38) ? o : nil;
    if (into != _into) { _into = into; if (into) [_tick selectionChanged]; } if (onto != _onto) { _onto = onto; if (onto) { [_thud impactOccurred]; if (self.hint) self.hint(@"Let go to make a folder"); } }
    if (!t || (!o.section && app) || (can && !onto && !now)) t = nil; if (t != _target || after != _after) { _target = t; _after = after; if (t && !into && !onto) [_tick selectionChanged]; }
    BOOL ring = into || onto; _halo.hidden = !ring; if (ring) _halo.frame = CGRectInset([self keyOf:[self seatOf:o]], -7, -7); _bar.hidden = ring || !t || o.blank || (!o.ident && !o.title);
    if (!_bar.hidden) { CGFloat side = (o.title ? 1 : after ? 1 : -1) * t.reach; _bar.center = CGPointMake(m.x + t.flow.dx * side, m.y + t.flow.dy * side); _bar.transform = CGAffineTransformMakeRotation(atan2(t.flow.dy, t.flow.dx)); }
}
- (RTSeat *)seatOf:(RTPlace *)p { for (RTSeat *s in self.seats) if (s.place == p && !s.hidden) return s; return nil; }
- (void)drop:(BOOL)keep {
    if (!_held) return; if (keep) [self aim:YES]; RTPlace *p = _held, *o = _target.place, *onto = _onto; RTSection *from = _origin, *into = _into, *made = nil; UIView *f = _float; BOOL after = _after, inside = keep && (into || onto); RTData *d = RTData.shared; NSString *bid = p.ident; _held = nil; _onto = nil; _into = _origin = nil; _target = nil; _spot = nil; _float = nil; _stale = NO; _bar.hidden = _halo.hidden = YES; [_thud impactOccurred];
    if (keep && into) [d drop:bid from:from in:into order:nil]; else if (keep && onto) made = [d fold:bid onto:onto.app.bid from:from in:onto.section];
    else if (keep && o && !(o.ident && [o.ident isEqual:bid] && o.section == from)) {
        RTSection *to = o.section; NSArray *was = [d idsIn:to]; NSMutableArray *order = [was mutableCopy]; [order removeObject:bid]; NSUInteger at = o.title ? 0 : o.ident ? [order indexOfObject:o.ident] : order.count; if (at == NSNotFound) at = order.count; else if (o.ident && after) at++; [order insertObject:bid atIndex:MIN(at, order.count)]; if (to != from || ![order isEqual:was]) [d drop:bid from:from in:to order:order];
    }
    for (RTSeat *s in self.seats) s.away = NO; for (RTGlide *g in self.moving) g.to = round(g.to / [self stepOf:g]) * [self stepOf:g]; [self reload]; CGPoint c = [self middleOf:made ? made.mark : bid]; BOOL seen = c.x >= 0; CGPoint end = [self convertPoint:c toView:f.superview]; [self start];
    [UIView animateWithDuration:.22 delay:0 options:UIViewAnimationOptionCurveEaseOut animations:^{ f.transform = !seen || inside ? CGAffineTransformMakeScale(.3, .3) : CGAffineTransformIdentity; if (seen) f.center = end; f.alpha = seen ? .5 : 0; } completion:^(BOOL done) { [f removeFromSuperview]; if (made && !self->_held && !self->_openKey) for (RTSeat *s in self.seats) if (!s.hidden && s.place.folder == made) { [self openFolder:made from:[self middle:s]]; break; } }];
}
- (BOOL)isAway:(RTPlace *)p { return _held && p.ident && p.section == _origin && [p.ident isEqual:_held.ident]; }

#pragma mark Touch

- (void)press:(RTSeat *)s { if (_pressed == s) return; [_pressed press:NO]; _pressed = s; [s press:YES]; }
- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)e {
    UITouch *touch = touches.anyObject; CGPoint p = [touch locationInView:self]; _down = _last = p; _moved = _asking = _quiet = NO; _began = _lastMove = touch.timestamp; _first = nil; _firstKey = CGRectNull; [_tick prepare]; _inBin = _openKey && CGRectContainsPoint(_bin.frame, p); _outside = _openKey && !_inBin; NSUInteger mine = ++_press; if (_outside) return;
    _caught = NO; if (!_inBin) { for (RTGlide *g in self.moving) if (fabs(g.to - g.at) > .12 * [self stepOf:g] && fabs(g.v) > .7 * [self stepOf:g]) _caught = YES; [self grabAt:p]; } RTSeat *s = _caught ? nil : [self seatAt:p]; [self press:s]; _first = s.place.app; if (s) _firstKey = [self keyOf:s]; if (!s.place.ident || (_editing && s.place.app && [s minusAt:[s convertPoint:p fromView:self]])) return;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)((_editing ? .22 : .5) * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ if (mine != self->_press || self->_moved || self->_pressed != s) return; self->_press++; [self press:nil]; self->_caught = YES; if ([self askFor:s]) { self->_asking = YES; return; } if (![self liftAt:self->_down]) [self->_thud impactOccurred]; });
}
- (void)touchesMoved:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)e {
    UITouch *touch = touches.anyObject; CGPoint p = [touch locationInView:self]; if (_held) { [self dragTo:p]; return; }
    if (_asking) { if (hypot(p.x - _down.x, p.y - _down.y) < 12) return; _asking = NO; if (self.unhold) self.unhold(); if ([self liftAt:_down]) [self dragTo:p]; return; }      // the menu goes and the app comes along
    if (_outside) return; BOOL first = !_moved; if (first) { if (hypot(p.x - _down.x, p.y - _down.y) < 8) return; _moved = YES; _press++; [self press:nil]; _last = p; _lastMove = touch.timestamp; if (!_inBin) { [self pullTo:p from:_down time:0 first:YES]; [self start]; } return; }
    CGFloat dt = touch.timestamp - _lastMove; if (_inBin) _bin.at += _last.y - p.y; else { [self pullTo:p from:_last time:dt first:NO]; if (!_link) [self pose]; } _last = p; if (dt > .001) _lastMove = touch.timestamp;
}
- (void)letGo:(BOOL)flung { for (RTGlide *g in self.moving) { if (!flung) g.v = 0; if (g.held) [g let:[self stepOf:g]]; } [self start]; }
- (BOOL)flicked:(UITouch *)touch {      // a short, quick swipe up that starts on an app is for App Data, or another tweak that listens to it
    CGPoint p = [touch locationInView:self]; CGFloat up = _down.y - p.y; if (!_first || !_moved || _editing || !self.flick || touch.timestamp - _began > .32 || up < 16 || up > 86 || fabs(p.x - _down.x) > .7 * up || !self.flick(_first, _firstKey, self)) return NO; if (!_inBin) { for (RTGlide *g in self.moving) g.v = 0; [self takeBack]; for (RTGlide *g in self.moving) g.held = NO; [self start]; } return YES;
}
- (void)touchesEnded:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)e {
    UITouch *touch = touches.anyObject; _press++; if (_held) { [self dragTo:[touch locationInView:self]]; [self drop:YES]; return; } if (_outside) { _outside = NO; [self closeFolder:YES]; return; } if (!_asking && [self flicked:touch]) return; _asking = NO; RTSeat *s = _pressed; [self press:nil]; BOOL tap = !_moved && !_caught; if (!_inBin) [self letGo:_moved && touch.timestamp - _lastMove < .09]; if (!tap) return; RTPlace *p = s.place;
    if (!p || p.blank || p.title) { if (!_inBin && [self tapAt:_down]) [_tick selectionChanged]; return; } [_tick selectionChanged];
    if (p.folder) [self openFolder:p.folder from:[self middle:s]]; else if (!p.app) { if (self.add) self.add(); } else if (_editing) { if (self.remove && [s minusAt:[s convertPoint:_down fromView:self]]) self.remove(p.app, p.section); }
    else { if (self.open) self.open(p.app); if (_openKey) dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(.8 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ [self closeFolder:YES]; }); }
}
- (void)touchesCancelled:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)e { _press++; _asking = _outside = NO; [self press:nil]; if (_held) [self drop:NO]; else [self letGo:NO]; }
@end

#pragma mark - Track
// One belt that enters at the top right, winds down the screen and leaves at the bottom. Apps keep upright; the sections are stretches of it in their own color.

static const CGFloat kLink = 82, kTurn = 63, kHalf = 38, kLeftX = 109, kRightX = 321, kOutX = 470, kEnds = 40, kFirst = 82;      // a place on the belt, its bends, half its width, where it bends, and where the first place rests
static const CGFloat kArc = M_PI * 63;

@interface RTTrack : RTBoard
@end
@implementation RTTrack { NSInteger _runs; CGFloat _top, _long; NSArray *_slots; NSArray<RTGroup *> *_owners; NSMutableArray<RTSeat *> *_pool; NSMutableArray<CAShapeLayer *> *_belts, *_edges; CAShapeLayer *_rails[2]; NSArray<CALayer *> *_wheels; UIView *_ink; RTGlide *_run; CGFloat _from; NSString *_shape; }
- (instancetype)initWithFrame:(CGRect)f { if ((self = [super initWithFrame:f])) { _run = [RTGlide new]; _pool = [NSMutableArray new]; _belts = [NSMutableArray new]; _edges = [NSMutableArray new]; _ink = [[UIView alloc] initWithFrame:self.bounds]; [_deck addSubview:_ink]; } return self; }
- (NSArray<RTSeat *> *)seats { return _pool; }
- (NSArray<RTGlide *> *)moving { return @[_run]; }
- (CGFloat)stepOf:(RTGlide *)g { return kLink; }
- (UIBezierPath *)path:(CGFloat)d {            // d: this far beside the middle, outside in the left bends
    UIBezierPath *p = [UIBezierPath bezierPath]; [p moveToPoint:CGPointMake(kOutX, _top - d)];
    for (NSInteger i = 0; i < _runs; i++) { BOOL left = i % 2 == 0; CGFloat y = _top + i * 2 * kTurn, line = y + (left ? -d : d), x = left ? kLeftX : kRightX; if (i == _runs - 1) { [p addLineToPoint:CGPointMake(left ? -kEnds : kOutX, line)]; break; } [p addLineToPoint:CGPointMake(x, line)]; [p addArcWithCenter:CGPointMake(x, y + kTurn) radius:kTurn + (left ? d : -d) startAngle:-M_PI_2 endAngle:M_PI_2 clockwise:!left]; } return p;
}
- (CGFloat)runLong:(NSInteger)i { return i == 0 ? kOutX - kLeftX : i < _runs - 1 ? kRightX - kLeftX : i % 2 ? kOutX - kLeftX : kRightX + kEnds; }
- (CGPoint)at:(CGFloat)s way:(CGVector *)way {
    for (NSInteger i = 0; i < _runs; i++) {
        BOOL left = i % 2 == 0; CGFloat y = _top + i * 2 * kTurn, l = [self runLong:i]; if (s <= l || i == _runs - 1) { *way = CGVectorMake(left ? -1 : 1, 0); return CGPointMake(left ? (i ? kRightX : kOutX) - s : kLeftX + s, y); } s -= l;
        if (s <= kArc) { CGFloat a = s / kTurn, k = left ? -1 : 1; *way = CGVectorMake(k * cos(a), sin(a)); return CGPointMake((left ? kLeftX : kRightX) + k * kTurn * sin(a), y + kTurn - kTurn * cos(a)); } s -= kArc;
    } *way = CGVectorMake(1, 0); return CGPointZero;
}
- (CAShapeLayer *)stroke:(CGFloat)w { CAShapeLayer *l = [CAShapeLayer layer]; l.fillColor = nil; l.lineWidth = w; [_ink.layer addSublayer:l]; return l; }
- (void)fill {
    CGFloat h = self.bounds.size.height; _ink.frame = self.bounds; _runs = MAX(2, (NSInteger)floor((h - 92) / (2 * kTurn) + .02) + 1); _top = h - 46 - (_runs - 1) * 2 * kTurn; _long = (_runs - 1) * kArc; for (NSInteger i = 0; i < _runs; i++) _long += [self runLong:i];
    NSInteger count = 0, want = (NSInteger)ceil((_long + 2 * kLink) / kLink), n = _groups.count; for (RTGroup *g in _groups) count += g.places.count + 1; NSInteger more = MAX(0, want - count); NSMutableArray *slots = [NSMutableArray new], *owners = [NSMutableArray new];
    for (NSInteger i = 0; i < n; i++) {        // with few apps the belt gets empty stretches, so nothing is on screen twice
        RTGroup *g = _groups[i]; g.from = slots.count; RTPlace *name = [RTPlace new]; name.title = g.name; name.section = g.section; [slots addObject:name]; [slots addObjectsFromArray:g.places]; NSInteger empty = more / n + (i < more % n ? 1 : 0); while (empty-- > 0) [slots addObject:NSNull.null]; g.count = slots.count - g.from; while (owners.count < slots.count) [owners addObject:g];
    }
    _slots = slots; _owners = owners; NSInteger seats = (NSInteger)ceil((_long + 90) / kLink) + 1; while ((NSInteger)_pool.count < seats) { RTSeat *s = [[RTSeat alloc] initWithLook:RTSeatBelt size:CGSizeMake(kLink, 70)]; s.hidden = YES; [_deck addSubview:s]; [_pool addObject:s]; } while ((NSInteger)_pool.count > seats) { [_pool.lastObject removeFromSuperview]; [_pool removeLastObject]; }
    NSString *shape = [NSString stringWithFormat:@"%ld %g %ld", (long)_runs, _top, (long)n]; if (![shape isEqual:_shape]) [self draw:n]; _shape = shape;
    RTStill(^{ for (NSInteger i = 0; i < n * 2; i++) { RTGroup *g = self->_groups[i / 2]; BOOL line = g.line && !RTClear(g.line) && !RTClear(g.wash); self->_belts[i].strokeColor = g.wash.CGColor; self->_belts[i].lineWidth = 2 * kHalf - (line ? 3 : 0); self->_edges[i].strokeColor = line ? g.line.CGColor : nil; } });
}
- (void)draw:(NSInteger)n {
    for (CALayer *l in _ink.layer.sublayers.copy) [l removeFromSuperlayer]; [_belts removeAllObjects]; [_edges removeAllObjects]; UIBezierPath *middle = [self path:0];
    for (int i = 0; i < 2; i++) { _rails[i] = [self stroke:6]; _rails[i].path = [self path:i ? -kHalf - 5.5 : kHalf + 5.5].CGPath; _rails[i].strokeColor = RTLine.CGColor; _rails[i].lineDashPattern = @[@7, @7]; }
    for (NSInteger i = 0; i < n * 2; i++) { CAShapeLayer *e = [self stroke:2 * kHalf], *b = [self stroke:2 * kHalf]; e.path = b.path = middle.CGPath; [_edges addObject:e]; [_belts addObject:b]; }
    NSMutableArray *wheels = [NSMutableArray new]; for (NSInteger i = 0; i < _runs - 1; i++) {
        CALayer *w = [CALayer layer]; w.bounds = CGRectMake(0, 0, 44, 44); w.position = CGPointMake(i % 2 ? kRightX : kLeftX, _top + (2 * i + 1) * kTurn); CAShapeLayer *(^part)(CGFloat, CGFloat, CGFloat) = ^(CGFloat x, CGFloat y, CGFloat r) { CAShapeLayer *l = [CAShapeLayer layer]; l.path = [UIBezierPath bezierPathWithArcCenter:CGPointMake(x, y) radius:r startAngle:0 endAngle:2 * M_PI clockwise:YES].CGPath; [w addSublayer:l]; return l; };
        CAShapeLayer *teeth = part(22, 22, 17); teeth.fillColor = nil; teeth.lineWidth = 6; teeth.strokeColor = RTLine.CGColor; teeth.lineDashPattern = @[@(M_PI * 34 / 16), @(M_PI * 34 / 16)]; part(22, 22, 14.5).fillColor = RTLine.CGColor; part(22, 14, 3).fillColor = RTWheel.CGColor; [_ink.layer addSublayer:w]; [wheels addObject:w];
    } _wheels = wheels;
}
- (void)pose {
    NSInteger count = _slots.count, n = _pool.count; if (!count) { for (RTSeat *s in _pool) s.hidden = YES; return; } CGFloat at = _run.at; NSInteger first = (NSInteger)ceil((at - kFirst - 45) / kLink);
    for (NSInteger k = 0; k < n; k++) {
        RTSeat *s = _pool[k]; NSInteger i = first + RTWrapped(k - first, n), slot = RTWrapped(i, count); CGFloat x = i * kLink + kFirst - at; RTPlace *p = x < _long + 45 && _slots[slot] != NSNull.null ? _slots[slot] : nil; if (!p) { s.hidden = YES; s.place = nil; s.index = NSNotFound; continue; }
        if (s.index != i || s.place != p) { s.index = i; [self dress:s in:_owners[slot] fixed:NO]; [s show:p editing:self.editing]; } s.hidden = NO; CGVector way; CGPoint c = [self at:x way:&way]; s.flow = way; [s put:c]; s.away = [self isAway:p];
    }
    RTStill(^{
        CGFloat lap = count * kLink, all = self->_long; for (NSUInteger j = 0; j < self->_groups.count; j++) { RTGroup *g = self->_groups[j]; CGFloat x = fmod(fmod(g.from * kLink + kFirst - kLink / 2 - at, lap) + lap, lap); for (int two = 0; two < 2; two++) { CGFloat a = (x - two * lap + 3) / all, b = (x - two * lap + g.count * kLink - 3) / all, in = 1.5 / all; CAShapeLayer *l = self->_belts[2 * j + two], *e = self->_edges[2 * j + two]; BOOL off = b <= 0 || a >= 1; l.hidden = off; e.hidden = off || !e.strokeColor; if (off) continue; if (e.strokeColor) { e.strokeStart = MAX(0, a); e.strokeEnd = MIN(1, b); a += in; b -= in; } l.strokeStart = MAX(0, a); l.strokeEnd = MIN(1, b); } }
        for (int i = 0; i < 2; i++) self->_rails[i].lineDashPhase = fmod(at, 14); for (NSUInteger i = 0; i < self->_wheels.count; i++) self->_wheels[i].transform = CATransform3DMakeRotation(fmod(at / 22, 2 * M_PI) * (i % 2 ? -1 : 1), 0, 0, 1);
    });
}
- (void)grabAt:(CGPoint)p { _from = _run.to; [super grabAt:p]; }
- (void)pullTo:(CGPoint)p from:(CGPoint)old time:(CGFloat)dt first:(BOOL)first {      // along the belt, wherever the finger is
    if (first) return; CGFloat near = 1e9; CGVector way = { 0, 0 }; for (CGFloat s = 0; s < _long; s += 14) { CGVector w; CGPoint c = [self at:s way:&w]; CGFloat d = hypot(c.x - old.x, c.y - old.y); if (d < near) { near = d; way = w; } }
    CGFloat d = (p.x - old.x) * way.dx + (p.y - old.y) * way.dy; _run.at -= d; if (dt > .001) _run.v = _run.v * .35 - .65 * d / dt; [self feel:_run];
}
- (void)takeBack { _run.to = _from; }
- (BOOL)carry:(CGPoint)p time:(CGFloat)dt { BOOL in = p.y < _top + 40 && p.x > 392, out = p.y > _top + (_runs - 1) * 2 * kTurn - 40 && (_runs % 2 ? p.x < 38 : p.x > 392); if (in || out) [_run shift:(in ? -230 : 230) * dt]; return in || out; }
- (void)first { [super first]; CGFloat lap = _slots.count * kLink; _run.to = lap > 0 ? round(_run.at / lap) * lap : 0; }
- (void)climb:(NSInteger)rows { [_run rest:kLink]; _run.to += rows * 4 * kLink; [self start]; }
@end

#pragma mark - Lines
// A metro map. Every section is a line with a bend, and slides by itself. With more lines than fit, the map moves up and down without an end.
// The fixed shelf runs from top to bottom across all others, exactly between two of their stations.

static const CGFloat kStop = 80, kStopFirst = 106.5, kJog = 64, kCross = 380, kBase = 54;

@interface RTRail : NSObject
@property(nonatomic, strong) CAShapeLayer *line, *stops;
@property(nonatomic, strong) UILabel *name;
@property(nonatomic, strong) NSArray<RTSeat *> *seats;
@property(nonatomic, strong) RTGroup *group;
@property(nonatomic) NSInteger index;
@end
@implementation RTRail
@end

@interface RTLines : RTBoard
@end
@implementation RTLines { NSInteger _fit; CGFloat _pitch, _start; BOOL _still, _side; UIView *_ink, *_top; NSMutableArray<RTRail *> *_rows; RTRail *_cross; CAShapeLayer *_joints; RTGlide *_stack, *_active; CGFloat _from; }
- (instancetype)initWithFrame:(CGRect)f { if ((self = [super initWithFrame:f])) { _stack = [RTGlide new]; _rows = [NSMutableArray new]; _ink = [[UIView alloc] initWithFrame:self.bounds]; _top = [[UIView alloc] initWithFrame:self.bounds]; [_deck addSubview:_ink]; [_deck addSubview:_top]; } return self; }
- (BOOL)keepsFixed { return YES; }
- (RTSeatLook)look { return RTSeatStop; }
- (NSArray<RTSeat *> *)seats { NSMutableArray *all = [NSMutableArray new]; for (RTRail *r in _rows) [all addObjectsFromArray:r.seats]; if (_cross) [all addObjectsFromArray:_cross.seats]; return all; }
- (NSArray<RTGlide *> *)moving { return [_glides.allValues arrayByAddingObject:_stack]; }
- (RTGlide *)crossing { return [self glide:@"crossing"]; }
- (CGFloat)stepOf:(RTGlide *)g { return g == _stack || g == _glides[@"crossing"] ? MAX(1, _pitch) : kStop; }
- (CAShapeLayer *)shape { CAShapeLayer *l = [CAShapeLayer layer]; l.fillColor = nil; l.lineWidth = 13; l.lineJoin = kCALineJoinRound; [_ink.layer addSublayer:l]; return l; }
- (RTRail *)rail:(NSInteger)seats {
    RTRail *r = [RTRail new]; r.index = NSNotFound; r.line = [self shape]; r.stops = [self shape]; r.name = [UILabel new]; r.name.font = RTFont(14, UIFontWeightHeavy); r.name.textAlignment = NSTextAlignmentCenter; r.name.layer.cornerRadius = 7; r.name.clipsToBounds = YES; [_top addSubview:r.name];
    NSMutableArray *all = [NSMutableArray new]; for (NSInteger i = 0; i < seats; i++) { RTSeat *s = [[RTSeat alloc] initWithLook:RTSeatStop size:CGSizeMake(kStop, 68)]; s.hidden = YES; [_top addSubview:s]; [all addObject:s]; } r.seats = all; return r;
}
- (void)remove:(RTRail *)r { [r.line removeFromSuperlayer]; [r.stops removeFromSuperlayer]; [r.name removeFromSuperview]; for (RTSeat *s in r.seats) [s removeFromSuperview]; }
- (void)set:(RTRail *)r group:(RTGroup *)g {
    r.group = g; for (RTSeat *s in r.seats) { s.index = NSNotFound; s.place = nil; } RTStill(^{ r.line.strokeColor = g.trail.CGColor; r.stops.fillColor = RTReadable(g.trail).CGColor; }); r.name.text = g.name; r.name.backgroundColor = g.trail; r.name.textColor = RTReadable(g.trail); r.name.bounds = CGRectMake(0, 0, MIN(150, ceil([r.name sizeThatFits:CGSizeMake(200, 24)].width) + 20), 24);
}
- (void)fill {
    CGFloat h = self.bounds.size.height; _ink.frame = _top.frame = self.bounds; _fit = MAX(2, (NSInteger)floor((h - 160) / 112) + 1); _pitch = MIN(140, (h - 160) / (_fit - 1)); NSInteger count = _groups.count; _still = count <= _fit; _start = _still ? (_fit - count) / 2.0 : 0; if (_still) { _stack.at = _stack.to = _stack.v = 0; } else if (!_stack.held && !_stack.v) [_stack rest:_pitch];
    NSInteger want = _still ? count : _fit + 1; if (_fixed && !_cross) { _cross = [self rail:(NSInteger)ceil(h / 100) + 2]; [_joints removeFromSuperlayer]; _joints = nil; } if (!_fixed && _cross) { [self remove:_cross]; _cross = nil; }
    while ((NSInteger)_rows.count < want) [_rows addObject:[self rail:8]]; while ((NSInteger)_rows.count > want) { [self remove:_rows.lastObject]; [_rows removeLastObject]; } for (RTRail *r in _rows) r.index = NSNotFound; if (_cross) [self set:_cross group:_fixed];
    RTStill(^{ if (self->_cross) { [self->_ink.layer insertSublayer:self->_cross.stops atIndex:0]; [self->_ink.layer insertSublayer:self->_cross.line atIndex:0]; } if (!self->_joints) { self->_joints = [self shape]; self->_joints.lineWidth = 4; } self->_joints.fillColor = RTSolid.CGColor; self->_joints.strokeColor = RTText.CGColor; self->_joints.zPosition = 1; });
}
- (void)refresh { for (RTRail *r in _rows) r.index = NSNotFound; [super refresh]; }
- (CGFloat)bend:(CGFloat)row { return 206 - 150 * RTBetween(row / MAX(1, _fit - 1), -.2, 1.2); }      // the bends step to the left from line to line
- (CGFloat)rowY:(RTRail *)r { return kBase + (r.index + _start) * _pitch - _stack.at; }
- (void)pose {
    NSInteger n = _rows.count, count = _groups.count, first = _still || !_pitch ? 0 : (NSInteger)floor(_stack.at / _pitch); UIBezierPath *joints = [UIBezierPath bezierPath]; CGFloat h = self.bounds.size.height;
    for (NSInteger k = 0; k < n; k++) {
        RTRail *r = _rows[k]; NSInteger i = first + RTWrapped(k - first, n); RTGroup *g = _groups[RTWrapped(i, count)]; if (r.index != i || r.group != g) { r.index = i; [self set:r group:g]; } CGFloat y = [self rowY:r], row = (y - kBase) / _pitch, bend = [self bend:row], seen = row < 0 ? 1 + row * 1.6 : row > _fit - 1 ? 1 - (row - _fit + 1) * 1.6 : 1; seen = RTBetween(seen, 0, 1); BOOL off = seen < .02;
        UIBezierPath *line = [UIBezierPath bezierPath], *stops = [UIBezierPath bezierPath]; [line moveToPoint:CGPointMake(-10, y)]; [line addLineToPoint:CGPointMake(bend, y)]; [line addLineToPoint:CGPointMake(bend + kJog, y + kJog)]; [line addLineToPoint:CGPointMake(440, y + kJog)]; r.name.center = CGPointMake(16 + r.name.bounds.size.width / 2, y - 42); r.name.alpha = seen; r.name.hidden = off;
        NSInteger slots = MAX(8, (NSInteger)g.places.count), m = r.seats.count; CGFloat at = [self glide:g.key].at; NSInteger one = (NSInteger)ceil((at - kStopFirst + 10) / kStop);
        for (NSInteger q = 0; q < m; q++) {
            RTSeat *s = r.seats[q]; NSInteger j = one + RTWrapped(q - one, m), slot = RTWrapped(j, slots); CGFloat x = j * kStop + kStopFirst - at; RTPlace *p = !off && x < 566 && slot < (NSInteger)g.places.count ? g.places[slot] : nil; CGFloat flat = bend + 60, slope = kJog * M_SQRT2; CGPoint c = x < flat ? CGPointMake(x - 60, y) : x < flat + slope ? CGPointMake(bend + (x - flat) / M_SQRT2, y + (x - flat) / M_SQRT2) : CGPointMake(bend + kJog + x - flat - slope, y + kJog);
            if (!p) { s.hidden = YES; s.place = nil; s.index = NSNotFound; if (!off && x < 566) [stops appendPath:[UIBezierPath bezierPathWithArcCenter:c radius:3.5 startAngle:0 endAngle:2 * M_PI clockwise:YES]]; continue; }
            if (s.index != j || s.place != p) { s.index = j; [self dress:s in:g fixed:NO]; [s show:p editing:self.editing]; } s.hidden = NO; s.flow = x >= flat && x < flat + slope ? CGVectorMake(M_SQRT1_2, M_SQRT1_2) : CGVectorMake(1, 0); [s put:c]; BOOL away = [self isAway:p]; s.away = away; if (!away && seen < 1) s.alpha = seen; else if (!away && s.alpha < 1 && s.alpha != .6) s.alpha = 1;
        }
        if (_cross && !off) [joints appendPath:[UIBezierPath bezierPathWithArcCenter:CGPointMake(kCross, y + kJog) radius:8.5 startAngle:0 endAngle:2 * M_PI clockwise:YES]];
        RTStill(^{ r.line.path = line.CGPath; r.stops.path = stops.CGPath; r.line.opacity = r.stops.opacity = seen; r.line.hidden = r.stops.hidden = off; r.stops.lineWidth = 0; });
    }
    if (_cross) {
        UIBezierPath *line = [UIBezierPath bezierPath], *stops = [UIBezierPath bezierPath]; [line moveToPoint:CGPointMake(kCross, 10)]; [line addLineToPoint:CGPointMake(kCross, h - 6)]; CGFloat w = _cross.name.bounds.size.width; _cross.name.center = CGPointMake(MIN(kCross, 424 - w / 2), 12);
        NSInteger slots = MAX((NSInteger)ceil(h / _pitch) + 2, (NSInteger)_fixed.places.count), m = _cross.seats.count; CGFloat at = self.crossing.at, base = kBase + kJog + (_start - floor(_start)) * _pitch - _pitch / 2; if (base < 46) base += _pitch; NSInteger one = (NSInteger)ceil((at - base + 40) / _pitch);
        for (NSInteger q = 0; q < m; q++) {
            RTSeat *s = _cross.seats[q]; NSInteger j = one + RTWrapped(q - one, m), slot = RTWrapped(j, slots); CGFloat y = base + j * _pitch - at; BOOL in = y > 42 && y < h - 34; RTPlace *p = in && slot < (NSInteger)_fixed.places.count ? _fixed.places[slot] : nil; if (!p) { s.hidden = YES; s.place = nil; s.index = NSNotFound; if (in) [stops appendPath:[UIBezierPath bezierPathWithArcCenter:CGPointMake(kCross, y) radius:3.5 startAngle:0 endAngle:2 * M_PI clockwise:YES]]; continue; }
            if (s.index != j || s.place != p) { s.index = j; [self dress:s in:_fixed fixed:YES]; [s show:p editing:self.editing]; } s.hidden = NO; s.flow = CGVectorMake(0, 1); s.reach = _pitch / 2; [s put:CGPointMake(kCross, y)]; s.away = [self isAway:p];
        }
        RTRail *c = _cross; RTStill(^{ c.line.path = line.CGPath; c.stops.path = stops.CGPath; c.stops.lineWidth = 0; });
    }
    RTStill(^{ self->_joints.path = joints.CGPath; });
}
- (RTRail *)rowAt:(CGPoint)p { RTRail *best = nil; CGFloat near = 1e9; for (RTRail *r in _rows) { CGFloat y = [self rowY:r], bend = [self bend:(y - kBase) / _pitch], line = p.x < bend ? y : p.x > bend + kJog ? y + kJog : y + p.x - bend, d = fabs(line + 8 - p.y); if (r.line.opacity > .5 && d < near) { near = d; best = r; } } return best; }
- (void)grabAt:(CGPoint)p { _active = nil; [super grabAt:p]; }
- (void)pullTo:(CGPoint)p from:(CGPoint)old time:(CGFloat)dt first:(BOOL)first {
    if (first) { _side = fabs(p.x - old.x) > fabs(p.y - old.y); RTRail *r = _side ? [self rowAt:old] : nil; _active = r ? [self glide:r.group.key] : _side ? nil : _cross && fabs(old.x - kCross) < 32 ? self.crossing : _still ? nil : _stack; _from = _active.to; for (RTGlide *g in self.moving) if (g != _active) [g let:[self stepOf:g]]; return; }
    CGFloat d = _side ? p.x - old.x : p.y - old.y; _active.at -= d; if (dt > .001) _active.v = _active.v * .35 - .65 * d / dt; if (_active) [self feel:_active];
}
- (void)takeBack { _active.to = _from; }
- (BOOL)carry:(CGPoint)p time:(CGFloat)dt {
    CGFloat h = self.bounds.size.height; if (!_still && (p.y < 14 || p.y > h - 14)) { [_stack shift:(p.y < 14 ? -220 : 220) * dt]; return YES; } RTRail *r = p.x < 24 || p.x > 408 ? [self rowAt:p] : nil; if (!r || (NSInteger)r.group.places.count < 6) return NO; [[self glide:r.group.key] shift:(p.x < 24 ? -240 : 240) * dt]; return YES;
}
- (void)first {
    [super first]; void (^back)(RTGlide *, CGFloat) = ^(RTGlide *g, CGFloat lap) { g.to = lap > 0 ? round(g.at / lap) * lap : 0; }; if (!_still) back(_stack, _groups.count * _pitch); for (RTGroup *g in _groups) back([self glide:g.key], MAX(8, g.places.count) * kStop); if (_cross) back(self.crossing, MAX((NSInteger)ceil(self.bounds.size.height / _pitch) + 2, (NSInteger)_fixed.places.count) * _pitch);
}
- (void)climb:(NSInteger)rows { if (_still) return; [_stack rest:_pitch]; _stack.to += rows * _pitch; [self start]; }
- (void)move:(NSInteger)places shelf:(NSInteger)i { RTGlide *g = i < 0 ? (_cross ? self.crossing : nil) : i < (NSInteger)_groups.count ? [self glide:_groups[i].key] : nil; if (!g) return; CGFloat step = [self stepOf:g]; [g rest:step]; g.to += places * step; [self start]; }
@end

#pragma mark - Pads
// Four keys that never change on top, the section below them, and a knob that turns to the next one. Two faders set brightness and volume.

static const CGFloat kTurnOne = 100;           // the knob's way from one section to the next, in the glide's own measure

@interface RTPads : RTBoard
@end
@implementation RTPads {
    NSMutableArray<RTSeat *> *_top, *_keys; NSArray<NSArray *> *_pages; RTGlide *_knob; NSInteger _shown, _rows; CGFloat _ctrl, _radius, _tall; CGPoint _hub; UILabel *_name, *_count; UIView *_chip, *_dial; CALayer *_face; NSMutableArray<UIView *> *_dots; NSString *_shape; int _zone; CGFloat _from; CFTimeInterval _edgeSince;
    UIView *_faders[2], *_caps[2], *_fills[2], *_marks[2]; CGFloat _level[2]; MPVolumeView *_volume; UISlider *_slider;
}
- (instancetype)initWithFrame:(CGRect)f {
    if ((self = [super initWithFrame:f])) {
        _knob = [RTGlide new]; _top = [NSMutableArray new]; _keys = [NSMutableArray new]; _dots = [NSMutableArray new]; _shown = NSNotFound; _name = [UILabel new]; _name.font = RTFont(23, UIFontWeightHeavy); _name.textColor = RTText; _name.adjustsFontSizeToFitWidth = YES; _name.minimumScaleFactor = .7; _count = [UILabel new]; _count.font = [UIFont monospacedDigitSystemFontOfSize:14 weight:UIFontWeightSemibold]; _count.textColor = RTDim; _count.textAlignment = NSTextAlignmentRight; _chip = [UIView new]; _chip.layer.cornerRadius = 3; for (UIView *v in @[_name, _count, _chip]) [_deck addSubview:v];
        for (int i = 0; i < 2; i++) {
            UIView *box = _faders[i] = [UIView new], *slot = [UIView new], *fill = _fills[i] = [UIView new], *cap = _caps[i] = [UIView new], *mark = _marks[i] = [UIView new]; box.backgroundColor = RTPanel; box.layer.cornerRadius = 18; slot.backgroundColor = RTDark(RTBase, .3); slot.layer.cornerRadius = fill.layer.cornerRadius = 4; slot.tag = 7; cap.backgroundColor = RTBlend(RTSolid, RTText, .82); cap.layer.cornerRadius = 9; mark.layer.cornerRadius = 2; cap.layer.shadowOpacity = .35; cap.layer.shadowRadius = 3; cap.layer.shadowOffset = CGSizeMake(0, 3);
            UIImageView *sign = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:i ? @"speaker.wave.2.fill" : @"sun.max.fill" withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:19 weight:UIImageSymbolWeightBold]]]; sign.tintColor = RTText; sign.contentMode = UIViewContentModeCenter; sign.tag = 8; for (UIView *v in @[slot, fill, cap, sign]) [box addSubview:v]; [cap addSubview:mark]; [_deck addSubview:box]; box.isAccessibilityElement = YES; box.accessibilityLabel = i ? @"Volume" : @"Brightness";
        }
        _dial = [UIView new]; _dial.isAccessibilityElement = YES; _dial.accessibilityLabel = @"Section knob"; [_deck addSubview:_dial];
    }
    return self;
}
- (BOOL)keepsFixed { return YES; }
- (RTSeatLook)look { return RTSeatPad; }
- (NSArray<RTSeat *> *)seats { return [_top arrayByAddingObjectsFromArray:_keys]; }
- (NSArray<RTGlide *> *)moving { return @[_knob]; }
- (CGFloat)stepOf:(RTGlide *)g { return kTurnOne; }
- (void)dress:(RTSeat *)s in:(RTGroup *)g fixed:(BOOL)fixed { if (fixed || !g) [s paint:RTSolid on:RTText line:nil]; else [s paint:g.wash on:g.on line:g.line]; }
- (void)fill {
    CGFloat h = self.bounds.size.height, w = (402 - 30) / 4.0, y = 0; BOOL big = h >= 580; _ctrl = big ? 236 : 176; CGFloat first = big ? 88 : 72;
    NSMutableArray<RTGroup *> *all = [_groups mutableCopy]; NSArray<RTPlace *> *more = _fixed.places.count > 4 ? [_fixed.places subarrayWithRange:NSMakeRange(4, _fixed.places.count - 4)] : nil; RTGroup *rest = nil; if (more) { rest = [RTGroup new]; rest.key = _fixed.key; rest.name = _fixed.name; rest.section = _fixed.section; rest.places = more; rest.trail = _fixed.trail; rest.wash = _fixed.wash; rest.on = _fixed.on; rest.line = _fixed.line; [all insertObject:rest atIndex:0]; }      // Favorites beyond the first four get a page
    NSInteger top = _fixed ? 4 : 0; if (_fixed) y = first + 12; CGFloat title = y; y += 34; _rows = _fixed ? 2 : 3; _tall = MIN(94, floor((h - y - _ctrl - 14 - 12 * (_rows - 1)) / _rows)); NSInteger cells = _rows * 4;
    NSString *shape = [NSString stringWithFormat:@"%g %ld", h, (long)top]; if (![shape isEqual:_shape]) {
        _shape = shape; for (RTSeat *s in self.seats) [s removeFromSuperview]; [_top removeAllObjects]; [_keys removeAllObjects]; for (NSInteger i = 0; i < top; i++) { RTSeat *s = [[RTSeat alloc] initWithLook:RTSeatPad size:CGSizeMake(w, first)]; s.center = CGPointMake(14 + w / 2 + i * (w + 10), first / 2); s.reach = w / 2 + 5; [_deck addSubview:s]; [_top addObject:s]; }
        for (NSInteger i = 0; i < cells; i++) { RTSeat *s = [[RTSeat alloc] initWithLook:RTSeatPad size:CGSizeMake(w, _tall)]; s.center = CGPointMake(14 + w / 2 + i % 4 * (w + 10), y + _tall / 2 + i / 4 * (_tall + 12)); s.reach = w / 2 + 5; [_deck addSubview:s]; [_keys addObject:s]; }
        _chip.frame = CGRectMake(16, title + 3, 6, 22); _name.frame = CGRectMake(30, title, 270, 28); _count.frame = CGRectMake(304, title, 110, 28); [self placeControls:h - _ctrl big:big];
    }
    NSMutableArray *pages = [NSMutableArray new]; for (RTGroup *g in all) { NSInteger parts = MAX(1, ((NSInteger)g.places.count + cells - 1) / cells); for (NSInteger k = 0; k < parts; k++) [pages addObject:@[g, [g.places subarrayWithRange:NSMakeRange(k * cells, MIN(cells, (NSInteger)g.places.count - k * cells))], @(k), @(parts)]]; } _pages = pages; NSInteger n = pages.count; _shown = NSNotFound; _dial.hidden = n < 1;
    while ((NSInteger)_dots.count < n) { UIView *v = [UIView new]; [_deck insertSubview:v belowSubview:_dial]; [_dots addObject:v]; } while ((NSInteger)_dots.count > n) { [_dots.lastObject removeFromSuperview]; [_dots removeLastObject]; } CGFloat dot = MIN(16, 2 * M_PI * (_radius + 20) / MAX(1, n) * .55);
    for (NSInteger i = 0; i < n; i++) { UIView *v = _dots[i]; CGFloat a = 2 * M_PI * i / n; v.transform = CGAffineTransformIdentity; v.bounds = CGRectMake(0, 0, dot, dot); v.layer.cornerRadius = dot / 2; v.center = CGPointMake(_hub.x + (_radius + 20) * sin(a), _hub.y - (_radius + 20) * cos(a)); v.backgroundColor = ((RTGroup *)pages[i][0]).trail; }
    [self beat];
}
- (void)placeControls:(CGFloat)y big:(BOOL)big {
    CGFloat h = _ctrl - 10; for (int i = 0; i < 2; i++) { UIView *b = _faders[i]; b.frame = CGRectMake(14 + i * 86, y + 5, 74, h); [b viewWithTag:7].frame = CGRectMake(33, 18, 8, h - 70); [b viewWithTag:8].frame = CGRectMake(17, h - 42, 40, 30); _caps[i].bounds = CGRectMake(0, 0, 54, 32); _marks[i].frame = CGRectMake(9, 14, 36, 4); }
    _radius = big ? 84 : 62; _hub = CGPointMake(302, y + _ctrl / 2); CGFloat r = _radius; _dial.bounds = CGRectMake(0, 0, 2 * r, 2 * r); _dial.center = _hub; _dial.layer.cornerRadius = r; _dial.backgroundColor = RTBlend(RTBase, RTText, .16); _dial.layer.shadowOpacity = .4; _dial.layer.shadowRadius = 5; _dial.layer.shadowOffset = CGSizeMake(0, 6); _dial.layer.shadowPath = [UIBezierPath bezierPathWithOvalInRect:_dial.bounds].CGPath; [_face removeFromSuperlayer]; _face = [CALayer layer]; _face.frame = _dial.bounds; [_dial.layer addSublayer:_face];
    CAShapeLayer *ridge = [CAShapeLayer layer], *plate = [CAShapeLayer layer], *mark = [CAShapeLayer layer]; CGFloat rr = r - 7; ridge.path = [UIBezierPath bezierPathWithArcCenter:CGPointMake(r, r) radius:rr startAngle:0 endAngle:2 * M_PI clockwise:YES].CGPath; ridge.fillColor = nil; ridge.lineWidth = 9; ridge.strokeColor = RTLine.CGColor; ridge.lineDashPattern = @[@(2 * M_PI * rr / 120), @(2 * M_PI * rr / 120)]; plate.path = [UIBezierPath bezierPathWithOvalInRect:CGRectInset(_dial.bounds, 21, 21)].CGPath; plate.fillColor = RTBlend(RTBase, RTText, .24).CGColor; mark.path = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(r - 5, 25, 10, r * .42) cornerRadius:5].CGPath; mark.fillColor = RTWheel.CGColor; for (CALayer *l in @[ridge, plate, mark]) [_face addSublayer:l];
}
- (NSInteger)page { return RTWrapped(lround(_knob.at / kTurnOne), _pages.count); }
- (void)refresh { for (RTSeat *s in _top) s.index = NSNotFound; _shown = NSNotFound; [self pose]; }
- (void)pose {
    NSInteger n = _pages.count, page = self.page; for (NSUInteger i = 0; i < _top.count; i++) { RTSeat *s = _top[i]; RTPlace *p = i < _fixed.places.count ? _fixed.places[i] : nil; if (s.index == NSNotFound || !p) { if (!p) { p = [RTPlace new]; p.blank = YES; p.section = _fixed.section; } s.index = i; [self dress:s in:_fixed fixed:YES]; [s show:p editing:self.editing]; } s.away = [self isAway:s.place]; }
    if (!n) { for (RTSeat *s in _keys) s.hidden = YES; _name.text = @""; _count.text = @""; return; }
    if (page != _shown) {
        BOOL turned = _shown != NSNotFound && self.window; _shown = page; NSArray *now = _pages[page]; RTGroup *g = now[0]; NSArray<RTPlace *> *places = now[1]; NSInteger part = [now[2] integerValue], parts = [now[3] integerValue], count = 0; for (RTPlace *p in g.places) count += p.ident != nil; _name.text = g.name; _count.text = parts > 1 ? [NSString stringWithFormat:@"%ld of %ld", (long)part + 1, (long)parts] : count == 1 ? @"1 app" : [NSString stringWithFormat:@"%ld apps", (long)count]; _chip.backgroundColor = g.trail; for (int i = 0; i < 2; i++) _fills[i].backgroundColor = _marks[i].backgroundColor = g.trail; _dial.accessibilityValue = g.name;
        for (NSUInteger i = 0; i < _keys.count; i++) { RTSeat *s = _keys[i]; RTPlace *p = i < places.count ? places[i] : nil; if (!p) { p = [RTPlace new]; p.blank = YES; p.section = g.section; } s.hidden = NO; s.index = i; if (p.blank) [s paint:RTSolid on:RTText line:nil]; else [self dress:s in:g fixed:NO]; [s show:p editing:self.editing]; if (turned) { s.transform = CGAffineTransformMakeScale(.93, .93); [UIView animateWithDuration:.2 delay:.012 * i options:UIViewAnimationOptionAllowUserInteraction | UIViewAnimationOptionCurveEaseOut animations:^{ s.transform = CGAffineTransformIdentity; } completion:nil]; } }
        for (NSInteger i = 0; i < n; i++) { CGFloat k = i == page ? 1.3 : .75; _dots[i].transform = CGAffineTransformMakeScale(k, k); _dots[i].alpha = i == page ? 1 : .7; }
    }
    for (RTSeat *s in _keys) s.away = [self isAway:s.place]; RTStill(^{ self->_face.transform = CATransform3DMakeRotation(fmod(self->_knob.at / kTurnOne, n) * 2 * M_PI / n, 0, 0, 1); });
}

#pragma mark Faders

- (void)beat { if (_zone > 1 || !_caps[0].bounds.size.width) return; BOOL sample = RTData.shared.sample; _level[0] = sample ? .62 : UIScreen.mainScreen.brightness; _level[1] = sample ? .4 : AVAudioSession.sharedInstance.outputVolume; for (int i = 0; i < 2; i++) [self setFader:i]; }
- (void)setFader:(int)i { CGFloat h = _ctrl - 10, way = h - 70 - 16, y = 26 + (1 - _level[i]) * way; _caps[i].center = CGPointMake(37, y); _fills[i].frame = CGRectMake(33, y, 8, MAX(0, 18 + h - 70 - y)); _faders[i].accessibilityValue = [NSString stringWithFormat:@"%.0f percent", _level[i] * 100]; }
- (void)send:(int)i {      // the same way as in QuickFloat Folders
    if (RTData.shared.sample) return; if (!i) { UIScreen.mainScreen.brightness = _level[0]; return; }
    if (!_volume) { _volume = [[MPVolumeView alloc] initWithFrame:CGRectMake(-300, 0, 120, 32)]; _volume.alpha = .02; _volume.userInteractionEnabled = NO; _volume.accessibilityElementsHidden = YES; [self addSubview:_volume]; [_volume layoutIfNeeded]; for (UIView *v in _volume.subviews) if ([v isKindOfClass:UISlider.class]) _slider = (UISlider *)v; if (!_slider) RTLog(@"no volume slider"); }
    [_slider setValue:_level[1] animated:NO]; [_slider sendActionsForControlEvents:UIControlEventValueChanged];
}

#pragma mark Hand

- (void)grabAt:(CGPoint)p { _from = _knob.to; _zone = hypot(p.x - _hub.x, p.y - _hub.y) < _radius + 32 ? 1 : 0; for (int i = 0; i < 2; i++) if (CGRectContainsPoint(CGRectInset(_faders[i].frame, -5, -4), p)) _zone = 2 + i; if (_zone < 2) [super grabAt:p]; }
- (void)pullTo:(CGPoint)p from:(CGPoint)old time:(CGFloat)dt first:(BOOL)first {
    if (first) return; if (_zone > 1) { int i = _zone - 2; CGFloat was = _level[i]; _level[i] = RTBetween(was - (p.y - old.y) / (_ctrl - 10 - 86), 0, 1); [self setFader:i]; if (_level[i] != was) { [self send:i]; if ((_level[i] == 0 || _level[i] == 1)) [self tapped]; } return; }
    NSInteger n = MAX(1, _pages.count); CGFloat d = 0; if (_zone == 1) { d = atan2(p.y - _hub.y, p.x - _hub.x) - atan2(old.y - _hub.y, old.x - _hub.x); if (d > M_PI) d -= 2 * M_PI; if (d < -M_PI) d += 2 * M_PI; d = d / (2 * M_PI / n) * kTurnOne; } else d = -(p.x - old.x) / 2.4;      // the knob, or a swipe across the pads
    _knob.at += d; if (dt > .001) _knob.v = RTBetween(_knob.v * .35 + .65 * d / dt, -700, 700); [self feel:_knob];
}
- (void)letGo:(BOOL)flung { [super letGo:flung]; _zone = 0; }
- (void)takeBack { _knob.to = _from; }
- (BOOL)tapAt:(CGPoint)p {
    if (hypot(p.x - _hub.x, p.y - _hub.y) > _radius + 34) return NO; NSInteger n = _pages.count, to = NSNotFound; CGFloat near = 26; if (n < 2) return NO; for (NSInteger i = 0; i < n; i++) { CGFloat d = hypot(p.x - _dots[i].center.x, p.y - _dots[i].center.y); if (d < near) { near = d; to = i; } }
    NSInteger by = to == NSNotFound ? 1 : to - self.page; if (by > n / 2) by -= n; if (by < -n / 2) by += n; _knob.held = NO; _knob.to = (round(_knob.to / kTurnOne) + by) * kTurnOne; [self start]; return YES;
}
- (BOOL)carry:(CGPoint)p time:(CGFloat)dt { int side = p.x < 20 ? -1 : p.x > 410 ? 1 : 0; CFTimeInterval now = CACurrentMediaTime(); if (!side) { _edgeSince = now; return NO; } if (now - _edgeSince > .55) { _edgeSince = now + .35; _knob.to += side * kTurnOne; } return YES; }      // hold an app at the edge to turn the page
- (void)first { [super first]; CGFloat lap = _pages.count * kTurnOne; _knob.to = lap > 0 ? round(_knob.at / lap) * lap : 0; }
- (void)climb:(NSInteger)rows { [_knob rest:kTurnOne]; _knob.to += rows * kTurnOne; [self start]; }
@end

#pragma mark - Flaps
// A board of split flaps, twelve apps at a time. The finger turns them, one after the other, and the color behind changes with the section.

@implementation RTSplit { UIView *_halves[2][2], *_shades[2][2]; NSArray *_cards[2]; CGFloat _at; NSInteger _kept; }
- (instancetype)initWithFrame:(CGRect)f corner:(CGFloat)corner back:(UIColor *)back make:(UIView *(^)(CGRect))make {
    if ((self = [super initWithFrame:f])) {
        self.userInteractionEnabled = NO; _at = -1; _shows0 = _shows1 = NSNotFound; CGFloat w = f.size.width, h = f.size.height, half = h / 2 - 1;
        for (int k = 0; k < 2; k++) { NSMutableArray *copies = [NSMutableArray new]; for (int low = 0; low < 2; low++) {
            UIView *v = [UIView new]; v.layer.anchorPoint = CGPointMake(.5, low ? 0 : 1); v.bounds = CGRectMake(0, 0, w, half); v.layer.position = CGPointMake(w / 2, low ? h / 2 + 1 : h / 2 - 1); v.backgroundColor = back; v.clipsToBounds = YES; v.layer.cornerRadius = corner; v.layer.maskedCorners = low ? kCALayerMinXMaxYCorner | kCALayerMaxXMaxYCorner : kCALayerMinXMinYCorner | kCALayerMaxXMinYCorner;
            UIView *in = make(CGRectMake(0, 0, w, h)); in.center = CGPointMake(w / 2, low ? half - h / 2 : h / 2); [v addSubview:in]; [copies addObject:in]; UIView *shade = [[UIView alloc] initWithFrame:v.bounds]; shade.backgroundColor = UIColor.blackColor; shade.alpha = 0; [v addSubview:shade]; _halves[k][low] = v; _shades[k][low] = shade; [self addSubview:v]; v.hidden = k == 1; } _cards[k] = copies; }
    }
    return self;
}
- (NSArray *)card:(NSInteger)k { return _cards[k]; }
- (void)turn:(UIView *)v shade:(UIView *)s by:(CGFloat)a { CATransform3D t = CATransform3DIdentity; if (a) { t.m34 = -1 / 520.0; t = CATransform3DRotate(t, a, 1, 0, 0); } v.layer.transform = t; v.layer.zPosition = a ? 10 : 0; s.alpha = fabs(sin(a)) * .45; }
- (void)pose:(CGFloat)p from:(NSInteger)k {
    p = RTBetween(p, 0, 1); if (p == _at && k == _kept) return; _at = p; _kept = k; NSInteger o = 1 - k; UIView *__strong *a = _halves[k], *__strong *b = _halves[o];
    a[0].hidden = p >= .5; a[1].hidden = p >= 1; b[0].hidden = p <= 0; b[1].hidden = p < .5; [self turn:a[0] shade:_shades[k][0] by:p < .5 ? -p * M_PI : 0]; [self turn:a[1] shade:_shades[k][1] by:0]; [self turn:b[0] shade:_shades[o][0] by:0]; [self turn:b[1] shade:_shades[o][1] by:p >= .5 && p < 1 ? (1 - p) * M_PI : 0]; if (p < 1) [self sendSubviewToBack:a[1]]; if (p > 0) [self sendSubviewToBack:b[0]];
}
@end

UIColor *RTFlapBack(void) { return RTLightPage() ? [UIColor colorWithRed:1 green:1 blue:1 alpha:1] : RTDark(RTBase, .3); }
static UIColor *RTGroundOf(UIColor *c) { return RTClear(RTBack) ? [c colorWithAlphaComponent:.72] : c; }      // over the wallpaper it lets a little through

@interface RTFlaps : RTBoard
@end
static const CGFloat kPage = 300;              // how far the finger pulls for one page
@implementation RTFlaps { NSArray<NSArray *> *_pages; NSMutableArray<RTSplit *> *_tiles, *_letters; NSMutableArray<RTSeat *> *_spots; RTGlide *_turn; NSString *_shape; NSInteger _cells, _set; CGFloat _from, _headTall; CFTimeInterval _edgeSince; }
@synthesize tone = _tone;
- (instancetype)initWithFrame:(CGRect)f { if ((self = [super initWithFrame:f])) { _turn = [RTGlide new]; _tiles = [NSMutableArray new]; _letters = [NSMutableArray new]; _spots = [NSMutableArray new]; _set = NSNotFound; } return self; }
- (RTSeatLook)look { return RTSeatFlap; }
- (void)dress:(RTSeat *)s in:(RTGroup *)g fixed:(BOOL)fixed { [s paint:nil on:RTText line:nil]; }
- (NSArray<RTSeat *> *)seats { return _spots; }
- (NSArray<RTGlide *> *)moving { return @[_turn]; }
- (CGFloat)stepOf:(RTGlide *)g { return kPage; }
- (void)fill {
    CGFloat h = self.bounds.size.height, w = (402 - 30) / 4.0; BOOL big = h > 390; _headTall = big ? 52 : 42; CGFloat y = _headTall + 10, tall = MIN(136, floor((h - y - 20) / 3)); NSInteger longest = 8; for (RTGroup *g in _groups) longest = MAX(longest, (NSInteger)g.name.length); _cells = MIN(12, longest);
    NSMutableArray *pages = [NSMutableArray new]; for (RTGroup *g in _groups) { NSInteger parts = MAX(1, ((NSInteger)g.places.count + 11) / 12); for (NSInteger k = 0; k < parts; k++) [pages addObject:@[g, [g.places subarrayWithRange:NSMakeRange(k * 12, MIN(12, (NSInteger)g.places.count - k * 12))]]]; } _pages = pages; for (RTSplit *s in [_tiles arrayByAddingObjectsFromArray:_letters]) s.shows0 = s.shows1 = NSNotFound;
    NSString *shape = [NSString stringWithFormat:@"%g %ld", h, (long)_cells]; if ([shape isEqual:_shape]) return; _shape = shape; for (UIView *v in _deck.subviews.copy) [v removeFromSuperview]; [_tiles removeAllObjects]; [_letters removeAllObjects]; [_spots removeAllObjects]; UIColor *back = RTFlapBack(), *ink = RTText; CGFloat cell = (402 - (_cells - 1) * 6.0) / _cells, head = _headTall;
    for (NSInteger i = 0; i < _cells; i++) { RTSplit *s = [[RTSplit alloc] initWithFrame:CGRectMake(14 + i * (cell + 6), 0, cell, head) corner:8 back:back make:^UIView *(CGRect b) { UILabel *l = [[UILabel alloc] initWithFrame:b]; l.font = RTFont(MIN(head * .62, cell * .82), UIFontWeightHeavy); l.textAlignment = NSTextAlignmentCenter; l.textColor = RTWheel; return l; }]; [_deck addSubview:s]; [_letters addObject:s]; }
    for (NSInteger i = 0; i < 12; i++) {
        CGRect f = CGRectMake(14 + i % 4 * (w + 10), y + i / 4 * (tall + 10), w, tall); RTSplit *s = [[RTSplit alloc] initWithFrame:f corner:14 back:back make:^UIView *(CGRect b) { RTSeat *t = [[RTSeat alloc] initWithLook:RTSeatFlap size:b.size]; [t paint:nil on:ink line:nil]; t.isAccessibilityElement = NO; return t; }]; [_deck addSubview:s]; [_tiles addObject:s];
        RTSeat *spot = [[RTSeat alloc] initWithLook:RTSeatFlap size:f.size]; for (UIView *v in spot.subviews) v.hidden = YES; spot.center = CGPointMake(CGRectGetMidX(f), CGRectGetMidY(f)); spot.twin = s; spot.reach = w / 2 + 5; [_deck addSubview:spot]; [_spots addObject:spot];
    }
}
- (void)refresh { for (RTSplit *s in [_tiles arrayByAddingObjectsFromArray:_letters]) s.shows0 = s.shows1 = NSNotFound; _set = NSNotFound; [self pose]; }
- (void)load:(RTSplit *)s page:(NSInteger)page tile:(NSInteger)i letter:(BOOL)letter {
    NSInteger k = page & 1; if ((k ? s.shows1 : s.shows0) == page) return; if (k) s.shows1 = page; else s.shows0 = page; NSArray *now = _pages[RTWrapped(page, _pages.count)]; RTGroup *g = now[0]; NSArray<RTPlace *> *places = now[1];
    if (letter) { NSString *name = g.name.uppercaseString; NSRange r = i < (NSInteger)name.length ? [name rangeOfComposedCharacterSequenceAtIndex:i] : NSMakeRange(0, 0); NSString *t = r.length && (NSInteger)r.location == i ? [name substringWithRange:r] : @""; for (UILabel *l in [s card:k]) l.text = t; return; }
    RTPlace *p = i < (NSInteger)places.count ? places[i] : nil; if (!p) { p = [RTPlace new]; p.blank = YES; p.section = g.section; } for (RTSeat *t in [s card:k]) [t show:p editing:self.editing];
}
- (void)pose {
    NSInteger n = _pages.count; if (!n) { for (UIView *v in _deck.subviews) v.hidden = YES; _shape = nil; return; } CGFloat pos = n == 1 ? 0 : _turn.at / kPage; if (!_turn.held && fabs(pos - round(pos)) < .012) pos = round(pos); NSInteger page = (NSInteger)floor(pos); CGFloat g = pos - page;
    for (NSInteger i = 0; i < _cells + 12; i++) { BOOL letter = i < _cells; NSInteger t = letter ? i : i - _cells; RTSplit *s = letter ? _letters[t] : _tiles[t]; CGFloat late = letter ? (CGFloat)t / _cells * .8 : (t % 4 + t / 4) / 5.0; [self load:s page:page tile:t letter:letter]; if (g > 0) [self load:s page:page + 1 tile:t letter:letter]; [s pose:g * 1.6 - late * .6 from:page & 1]; }
    NSInteger near = lround(pos); if (near != _set) { _set = near; NSArray *now = _pages[RTWrapped(near, n)]; NSArray<RTPlace *> *places = now[1]; for (NSInteger i = 0; i < 12; i++) { RTPlace *p = i < (NSInteger)places.count ? places[i] : nil; if (!p) { p = [RTPlace new]; p.blank = YES; p.section = ((RTGroup *)now[0]).section; } _spots[i].place = p; _spots[i].accessibilityLabel = p.app.name ?: p.folder.name ?: p.blank ? @"Free place" : @"Add"; } }
    for (RTSeat *s in _spots) s.away = [self isAway:s.place];
    if (self.tone) { UIColor *a = ((RTGroup *)_pages[RTWrapped(page, n)][0]).trail, *b = ((RTGroup *)_pages[RTWrapped(page + 1, n)][0]).trail; self.tone(RTGroundOf(g > 0 ? RTBlend(a, b, RTBetween(g * 1.6 - .3, 0, 1)) : a)); }
}
- (void)grabAt:(CGPoint)p { _from = _turn.to; [super grabAt:p]; }
- (void)pullTo:(CGPoint)p from:(CGPoint)old time:(CGFloat)dt first:(BOOL)first { if (first || _pages.count < 2) return; CGFloat d = p.y - old.y; _turn.at = RTBetween(_turn.at + d, _from - kPage, _from + kPage); if (dt > .001) _turn.v = RTBetween(_turn.v * .35 + .65 * d / dt, -1500, 1500); }
- (void)letGo:(BOOL)flung { [super letGo:flung]; if (_pages.count < 2) { _turn.at = _turn.to = _turn.v = 0; return; } _turn.to = RTBetween(_turn.to, round(_from / kPage - 1) * kPage, round(_from / kPage + 1) * kPage); }      // one page for one pull
- (void)takeBack { _turn.to = _from; }
- (void)turnBy:(NSInteger)by { if (_pages.count < 2) return; _turn.held = NO; _turn.to = (round(_turn.to / kPage) + by) * kPage; [self start]; }
- (BOOL)tapAt:(CGPoint)p { if (p.y > _headTall + 6 || p.y < -6 || _pages.count < 2) return NO; [self turnBy:1]; return YES; }
- (BOOL)carry:(CGPoint)p time:(CGFloat)dt { int side = p.y < 22 ? -1 : p.y > self.bounds.size.height - 6 ? 1 : 0; CFTimeInterval now = CACurrentMediaTime(); if (!side) { _edgeSince = now; return NO; } if (now - _edgeSince > .55) { _edgeSince = now + .7; [self turnBy:side]; } return YES; }
- (void)first { [super first]; CGFloat lap = _pages.count * kPage; _turn.to = lap > 0 ? round(_turn.at / lap) * lap : 0; }
- (void)climb:(NSInteger)rows { [_turn rest:kPage]; [self turnBy:rows]; }
@end

UIView<RTStack> *RTMakeBoard(NSString *style, CGRect f) { Class c = [style isEqual:@"track"] ? RTTrack.class : [style isEqual:@"lines"] ? RTLines.class : [style isEqual:@"pads"] ? RTPads.class : RTFlaps.class; return [[c alloc] initWithFrame:f]; }
