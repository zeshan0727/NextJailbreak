// The full view: one card with every message in it, all of the app's own buttons, and a line to type a reply.
// It is the same in all six styles and never hands over to Apple's own notification.
#import "NAL.h"

@interface NALField : UITextField @end
@implementation NALField
- (CGRect)textRectForBounds:(CGRect)b { return CGRectInset(b, 17, 0); }
- (CGRect)editingRectForBounds:(CGRect)b { return CGRectInset(b, 17, 0); }
@end

@interface NALFull () <UIGestureRecognizerDelegate, UITextFieldDelegate> @end
@implementation NALFull {
    NALPlate *_card; UIImageView *_icon; UILabel *_app, *_time, *_big; UIScrollView *_scroll; UIButton *_back, *_send; NALField *_field; UIPanGestureRecognizer *_pan;
    NSMutableArray<UILabel *> *_texts, *_times; NSMutableArray<UIButton *> *_mains, *_mores; NSMutableArray<NALPlate *> *_drops;
    NSArray<NALAct *> *_mainActs, *_moreActs; NSArray<NALGroup *> *_others; NALConfig *_config; NALGroup *_group; NALAct *_typing; NSString *_look;
    CGFloat _keys, _content, _downTo; BOOL _copied, _inField, _keyed, _failed; NSInteger _off;   // _off: 1 asked for directly, 2 from the full view
    __weak UIWindow *_before;
}
static NSMutableDictionary<NSString *, NSString *> *gDrafts;   // what was typed and not sent yet
static UILabel *NALLine(UIView *in) { UILabel *l = [UILabel new]; [in addSubview:l]; return l; }

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    NALOwnHold(self); _card = [NALPlate new]; [self addSubview:_card]; _keys = CGFLOAT_MAX;
    _icon = [UIImageView new]; _icon.clipsToBounds = YES; _icon.layer.cornerRadius = 16; _icon.contentMode = UIViewContentModeScaleAspectFill; [_card addSubview:_icon];
    _app = NALLine(_card); _time = NALLine(_card); _big = NALLine(_card); _big.adjustsFontSizeToFitWidth = YES; _big.minimumScaleFactor = 0.6;
    _scroll = [UIScrollView new]; _scroll.alwaysBounceVertical = YES; _scroll.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever; [_card addSubview:_scroll];
    _texts = [NSMutableArray array]; _times = [NSMutableArray array]; _mains = [NSMutableArray array]; _mores = [NSMutableArray array]; _drops = [NSMutableArray array];
    _back = NALButton(); _back.accessibilityLabel = @"Back"; [_back setImage:[UIImage systemImageNamed:@"chevron.left" withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:16 weight:UIImageSymbolWeightBold]] forState:UIControlStateNormal];
    [_back addTarget:self action:@selector(back) forControlEvents:UIControlEventTouchUpInside]; [_card addSubview:_back];
    _send = NALButton(); [_send addTarget:self action:@selector(sendTap) forControlEvents:UIControlEventTouchUpInside]; _send.hidden = YES; [_card addSubview:_send];
    _field = [NALField new]; _field.delegate = self; _field.hidden = YES; _field.returnKeyType = UIReturnKeySend; _field.enablesReturnKeyAutomatically = YES; _field.keyboardAppearance = UIKeyboardAppearanceDark; _field.accessibilityLabel = @"Reply"; [_card addSubview:_field];
    _pan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(swiped:)]; _pan.maximumNumberOfTouches = 1; _pan.delegate = self; [self addGestureRecognizer:_pan]; [_scroll.panGestureRecognizer requireGestureRecognizerToFail:_pan];
    for (NSNotificationName n in @[UIKeyboardWillChangeFrameNotification, UIKeyboardWillHideNotification]) [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(keys:) name:n object:nil];
    return self;
}
- (void)dealloc { [NSNotificationCenter.defaultCenter removeObserver:self]; }
- (BOOL)typing { return _typing != nil; }
- (NALGroup *)group { return _group; }

#pragma mark Content

- (void)readActs {
    NALItem *n = _group.lead; NSMutableArray<NALAct *> *main = [NSMutableArray array], *more = [NSMutableArray array];
    if (_off) { _mainActs = @[[NALAct title:_failed ? @"Try again" : @"Turn off" does:NALDoOffNow], [NALAct title:@"Keep" does:NALDoNothing]]; _moreActs = @[]; return; }
    if (n.clock) { _mainActs = [_group buttons:_config shown:YES copied:NO]; _moreActs = @[]; return; }
    for (NALAct *a in n.acts) if (a.typed && !main.count) [main addObject:a]; else [more addObject:a];
    if ([_group code:_config shown:YES]) { NALAct *copy = [NALAct title:_copied ? @"Copied" : @"Copy code" does:NALDoCopy]; if (main.count) [more insertObject:copy atIndex:0]; else [main addObject:copy]; }
    if (!main.count && more.count) { [main addObject:more[0]]; [more removeObjectAtIndex:0]; }
    [main addObject:[NALAct title:@"Open" does:NALDoOpen]];
    if (!n.keep) [main addObject:[NALAct title:_group.items.count > 1 ? [NSString stringWithFormat:@"Clear %lu", (unsigned long)_group.items.count] : @"Clear" does:NALDoClear]];
    if (more.count > 3) [more removeObjectsInRange:NSMakeRange(3, more.count - 3)];
    if (n.section.length) [more addObject:[NALAct title:@"Turn off" does:NALDoOff]];
    _mainActs = main; _moreActs = more;
}
- (void)dressButtons {
    UIColor *ink = _card.ink, *ground = _config.fill == 0 ? [_group tone:_config] : NALInkOn(ink);
    for (int k = 0; k < 2; k++) {
        NSMutableArray<UIButton *> *list = k ? _mores : _mains; NSArray<NALAct *> *acts = k ? _moreActs : _mainActs;
        while (list.count < acts.count) { UIButton *b = NALButton(); b.tag = list.count + (k ? 100 : 0); b.titleEdgeInsets = UIEdgeInsetsMake(0, 8, 0, 8); [b addTarget:self action:@selector(tap:) forControlEvents:UIControlEventTouchUpInside]; [_card addSubview:b]; [list addObject:b]; }
        for (NSUInteger i = 0; i < list.count; i++) { list[i].hidden = i >= acts.count || _typing; if (i < acts.count) NALDress(list[i], acts[i].title, !k && !i ? ink : nil, !k && !i ? ground : ink, _config); }
    }
    NALDress(_back, nil, nil, ink, _config); _back.tintColor = ink; NALDress(_send, @"Send", ink, ground, _config);
}
- (void)fill:(NALGroup *)g others:(NSArray<NALGroup *> *)others config:(NALConfig *)c animated:(BOOL)animated {
    NSMutableString *look = [NSMutableString stringWithFormat:@"%p %@ %d %ld %d", c, NSStringFromCGRect(self.bounds), _copied, (long)_off, _failed];
    for (NALItem *n in g.items) [look appendFormat:@"|%p", n];
    for (NALGroup *o in others) [look appendFormat:@"/%@", o.key];
    if ([look isEqualToString:_look]) return;
    BOOL first = _look == nil, other = _group && ![g.key isEqualToString:_group.key];
    if (other) { _off = 0; _failed = NO; }
    _look = look; _group = g; _others = others; _config = c; self.item = g.lead.key; self.key = g.key;
    [_card paint:[g tone:c] config:c corner:c.corner];
    UIColor *ink = _card.ink;
    _icon.image = g.lead.icon; _app.text = g.items.count > 1 ? [NSString stringWithFormat:@"%@  %lu", g.lead.app, (unsigned long)g.items.count] : g.lead.app; _time.text = NALClock(g.lead.date);
    _app.font = _time.font = NALFont(16, UIFontWeightSemibold, c, NO); _big.font = NALFont(32, UIFontWeightBold, c, YES); _app.textColor = _time.textColor = _big.textColor = ink;
    BOOL same = YES; for (NALItem *n in g.items) if (![n.title ?: @"" isEqualToString:g.lead.title ?: @""]) same = NO;
    _big.text = _off ? [NSString stringWithFormat:@"Turn off %@?", g.lead.app] : same && g.lead.title.length ? g.lead.title : g.lead.app;
    NSArray<NALItem *> *items = g.items.count > 40 ? [g.items subarrayWithRange:NSMakeRange(0, 40)] : g.items;
    if (_off) items = @[g.lead];
    while (_texts.count < items.count) { UILabel *t = NALLine(_scroll); t.numberOfLines = 0; [_texts addObject:t]; UILabel *at = NALLine(_scroll); at.textAlignment = NSTextAlignmentRight; [_times addObject:at]; }
    UIFont *plain = NALFont(18, UIFontWeightMedium, c, NO), *strong = NALFont(18, UIFontWeightBold, c, NO); NSMutableParagraphStyle *air = [NSMutableParagraphStyle new]; air.lineSpacing = 2;
    for (NSUInteger i = 0; i < _texts.count; i++) {
        BOOL on = i < items.count; _texts[i].hidden = !on; _times[i].hidden = !on || items.count < 2; if (!on) continue;
        NALItem *n = items[i]; NSMutableAttributedString *s = [NSMutableAttributedString new];
        if (_off) [s appendAttributedString:[[NSAttributedString alloc] initWithString:_failed ? [NSString stringWithFormat:@"iOS did not turn it off. You can do it in Settings, Notifications, %@.", g.lead.app] : [NSString stringWithFormat:@"Its notifications stop everywhere, not only on the Lock Screen. To turn them on again, go to Settings, Notifications, %@.", g.lead.app] attributes:@{NSFontAttributeName: plain}]];
        if (!_off && !same && n.title.length) [s appendAttributedString:[[NSAttributedString alloc] initWithString:n.body.length ? [n.title stringByAppendingString:@"\n"] : n.title attributes:@{NSFontAttributeName: strong}]];
        if (!_off && n.body.length) [s appendAttributedString:[[NSAttributedString alloc] initWithString:n.body attributes:@{NSFontAttributeName: plain}]];
        [s addAttributes:@{NSForegroundColorAttributeName: ink, NSParagraphStyleAttributeName: air} range:NSMakeRange(0, s.length)];
        _texts[i].attributedText = s; _times[i].text = NALClock(n.date); _times[i].font = NALFont(15, UIFontWeightSemibold, c, NO); _times[i].textColor = _card.soft;
    }
    _field.font = NALFont(17, UIFontWeightMedium, c, NO); _field.textColor = _field.tintColor = ink; _field.layer.borderWidth = 1.5; _field.layer.borderColor = [ink colorWithAlphaComponent:0.75].CGColor; _field.layer.cornerRadius = 23;
    _field.attributedPlaceholder = [[NSAttributedString alloc] initWithString:@"Message" attributes:@{NSForegroundColorAttributeName: [ink colorWithAlphaComponent:0.7]}];
    [self readActs]; [self dressButtons];
    while (_drops.count < others.count) {
        NALPlate *d = [[NALPlate alloc] initWithFrame:CGRectMake(14, self.bounds.size.height, 46, 46)]; UIImageView *i = [[UIImageView alloc] initWithFrame:CGRectMake(7, 7, 32, 32)]; i.clipsToBounds = YES; i.layer.cornerRadius = 16; i.contentMode = UIViewContentModeScaleAspectFill; i.tag = 5; [d addSubview:i];
        [d addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(dropTap:)]]; d.isAccessibilityElement = YES; d.accessibilityTraits = UIAccessibilityTraitButton; [self addSubview:d]; [_drops addObject:d];
    }
    for (NSUInteger i = 0; i < _drops.count; i++) { _drops[i].hidden = i >= others.count; if (i < others.count) { [_drops[i] paint:[others[i] tone:c] config:c corner:23]; ((UIImageView *)[_drops[i] viewWithTag:5]).image = others[i].lead.icon; _drops[i].accessibilityLabel = others[i].lead.app; NALSetKey(_drops[i], others[i].key); } }
    if (other || first) _scroll.contentOffset = CGPointZero;
    if (other && self.window && !UIAccessibilityIsReduceMotionEnabled()) { CATransition *t = [CATransition animation]; t.type = kCATransitionFade; t.duration = 0.22; [_card.layer addAnimation:t forKey:@"nal.swap"]; }
    [self lay:animated && !first];
}

#pragma mark Layout

- (CGFloat)top { return 14 + 32 + 10 + ceil(_big.font.lineHeight) + 8; }
- (CGFloat)foot { NSUInteger rows = 1 + (_typing ? 0 : (_moreActs.count + 1) / 2); return 12 + rows * 46 + (rows - 1) * 8 + 16; }
- (CGFloat)measure:(CGFloat)w {
    BOOL times = _group.items.count > 1 && !_off; CGFloat clock = 0, y = 0;
    if (times) for (NSUInteger i = 0; i < _texts.count; i++) if (!_times[i].hidden) clock = MAX(clock, ceil([_times[i] sizeThatFits:CGSizeMake(200, 40)].width));
    CGFloat tw = w - 36 - (times ? clock + 14 : 0);
    for (NSUInteger i = 0; i < _texts.count; i++) {
        if (_texts[i].hidden) continue;
        CGFloat h = _texts[i].attributedText.length ? ceil([_texts[i] sizeThatFits:CGSizeMake(tw, CGFLOAT_MAX)].height) : 0;
        _texts[i].frame = CGRectMake(18, y, tw, h); _times[i].frame = CGRectMake(w - 18 - clock, y + 1, clock, 22); y += h + 14;
    }
    return MAX(0, y - 14) + 4;
}
- (void)layCard {
    CGFloat w = _card.bounds.size.width, h = _card.bounds.size.height, time = ceil([_time sizeThatFits:CGSizeMake(200, 40)].width), by = h - 16 - 46, x = 16, end = w - 16 - 46 - 8;
    _icon.frame = CGRectMake(16, 14, 32, 32); _time.frame = CGRectMake(w - 18 - time, 14, time, 32); _app.frame = CGRectMake(58, 14, MAX(0, w - 58 - 18 - time - 8), 32);
    _big.frame = CGRectMake(18, 56, MAX(0, w - 36), ceil(_big.font.lineHeight)); _scroll.frame = CGRectMake(0, self.top, w, MAX(0, h - self.top - self.foot));
    _back.frame = CGRectMake(w - 16 - 46, by, 46, 46); _back.layer.cornerRadius = 23;
    if (_typing) { _send.frame = CGRectMake(end - 88, by, 88, 46); _send.layer.cornerRadius = 23; _field.frame = CGRectMake(16, by, MAX(0, end - 88 - 8 - 16), 46); return; }
    NSUInteger n = _mainActs.count; CGFloat rest = 0, wide[8] = {0};
    for (NSUInteger i = 1; i < n && i < 8; i++) { wide[i] = MAX(66, ceil([_mainActs[i].title sizeWithAttributes:@{NSFontAttributeName: _mains[i].titleLabel.font}].width) + 32); rest += wide[i] + 8; }
    CGFloat room = end - 16, one = MAX(room * 0.32, room - rest), k = rest > 0 ? MIN(1, (room - one) / rest) : 1;
    for (NSUInteger i = 0; i < n && i < 8; i++) { CGFloat bw = i ? wide[i] * k - 8 * (1 - k) : one; _mains[i].frame = CGRectMake(x, by, MAX(0, bw), 46); _mains[i].layer.cornerRadius = 23; x += bw + 8; }
    NSUInteger m = _moreActs.count, rows = (m + 1) / 2;
    for (NSUInteger i = 0; i < m; i++) { BOOL alone = i == m - 1 && m % 2; CGFloat half = (w - 32 - 8) / 2; _mores[i].frame = CGRectMake(16 + (i % 2) * (half + 8), by - (CGFloat)(rows - i / 2) * 54, MAX(0, alone ? w - 32 : half), 46); _mores[i].layer.cornerRadius = 23; }
}
- (void)lay:(BOOL)animated {
    CGFloat W = self.bounds.size.width, H = self.bounds.size.height, G = MAX(4, _config.gap), D = 46, w = W - 28; if (W < 100 || !_group) return;
    _content = [self measure:w]; _scroll.contentSize = CGSizeMake(w, _content);
    BOOL drops = _others.count && !_typing; CGFloat bottom = _typing ? MIN(H, _keys - 10) : H, top = _typing ? MIN(0, bottom - 260) : 0;   // room to read above the keyboard
    CGFloat tall = MIN(self.top + _content + self.foot, bottom - top - (drops ? D + G : 0)), used = tall + (drops ? D + G : 0);
    CGFloat y = _typing ? bottom - tall : _config.anchor == 0 ? 0 : MAX(0, _config.anchor == 1 ? (H - used) / 2 : H - used), step = _others.count > 1 ? MIN(D + 8, (w - D) / (_others.count - 1)) : 0;
    [_card paint:[_group tone:_config] config:_config corner:_config.corner];
    NALMove(animated, ^{
        self->_card.transform = CGAffineTransformIdentity; self->_card.alpha = 1; self->_card.frame = CGRectMake(14, y, w, tall); [self layCard];
        for (NSUInteger i = 0; i < self->_others.count; i++) { self->_drops[i].alpha = drops ? 1 : 0; self->_drops[i].frame = CGRectMake(14 + i * step, y + tall + G, D, D); }
    });
}
static BOOL NALWideEnough(CGRect r) { return !CGRectIsNull(r) && r.size.width > 200 && r.size.height > 30; }
- (void)openFrom:(CGRect)from {
    CGRect to = _card.frame; BOOL grow = NALWideEnough(from); if (!grow) from = CGRectOffset(to, 0, 40);
    NSArray *late = @[_scroll, _back]; NSArray *rows = [_mains arrayByAddingObjectsFromArray:_mores];
    [UIView performWithoutAnimation:^{
        self->_card.frame = from; [self layCard]; if (!grow) self->_card.alpha = 0;
        for (UIView *v in [late arrayByAddingObjectsFromArray:rows]) v.alpha = 0;
        for (UIView *d in self->_drops) { d.alpha = 0; d.transform = CGAffineTransformMakeTranslation(0, 40); }
    }];
    NALMove(YES, ^{
        self->_card.frame = to; [self layCard]; self->_card.alpha = 1;
        for (UIView *v in [late arrayByAddingObjectsFromArray:rows]) v.alpha = 1;
        for (UIView *d in self->_drops) { d.alpha = 1; d.transform = CGAffineTransformIdentity; }
    });
    if (_content > _scroll.bounds.size.height + 4) [_scroll flashScrollIndicators];
}
- (void)closeTo:(CGRect)to animated:(BOOL)animated {
    [self quitTyping]; self.userInteractionEnabled = NO; self.does = nil;
    if (!animated || !self.window) { [self removeFromSuperview]; return; }
    BOOL shrink = NALWideEnough(to);
    [UIView animateWithDuration:0.3 delay:0 options:UIViewAnimationOptionCurveEaseOut | UIViewAnimationOptionBeginFromCurrentState animations:^{
        if (shrink) { self->_card.transform = CGAffineTransformIdentity; self->_card.frame = to; [self layCard]; } else self->_card.transform = CGAffineTransformTranslate(self->_card.transform, 0, 40);
        self.alpha = 0;
    } completion:^(__unused BOOL z) { [self removeFromSuperview]; }];
}

#pragma mark Touch

- (void)run:(NALDo)what act:(NALAct *)a text:(NSString *)text { if (self.does) self.does(what, _group, a, text); }
- (void)tap:(UIButton *)b {
    NSArray<NALAct *> *acts = b.tag >= 100 ? _moreActs : _mainActs; NSUInteger i = b.tag % 100; if (i >= acts.count) return;
    NALAct *a = acts[i];
    if (a.typed) { [self type:a]; return; }
    if (a.what == NALDoOff) { [self askOff:NO]; return; }
    if (a.what == NALDoNothing) { [self back]; return; }
    if (a.what == NALDoOffNow) [b setTitle:@"One moment" forState:UIControlStateNormal];
    if (a.what == NALDoCopy) { _copied = YES; [self readActs]; [self dressButtons]; [self layCard]; }
    [self run:a.what act:a text:nil];
}
- (void)dropTap:(UITapGestureRecognizer *)r { NSString *key = NALKeyOf(r.view); for (NALGroup *g in _others) if ([g.key isEqualToString:key]) { _copied = NO; self.item = g.lead.key; self.key = nil; if (self.does) self.does(NALDoView, g, nil, nil); return; } }
- (void)redo { if (_group) [self fill:_group others:_others config:_config animated:YES]; }
- (void)askOff:(BOOL)direct { [self quitTyping]; _off = direct ? 1 : 2; _failed = NO; [self redo]; }
- (void)offFailed { _failed = YES; [self redo]; }
- (void)back { if (_typing) { [self quitTyping]; [self lay:YES]; } else if (_off == 2) { _off = 0; [self redo]; } else [self run:NALDoNothing act:nil text:nil]; }
- (UIView *)hitTest:(CGPoint)p withEvent:(UIEvent *)e { UIView *v = [super hitTest:p withEvent:e]; return v == self ? nil : v; }
- (BOOL)pointInside:(CGPoint)p withEvent:(UIEvent *)e { if (_typing && CGRectContainsPoint(_card.frame, p)) return YES; return [super pointInside:p withEvent:e]; }   // the card may stand higher than its area while typing
- (BOOL)gestureRecognizerShouldBegin:(UIGestureRecognizer *)r {
    if (r != _pan) return YES;
    CGPoint v = [_pan velocityInView:self], p = [_pan locationInView:_card]; if (CGPointEqualToPoint(v, CGPointZero)) v = [_pan translationInView:self];
    _inField = _typing && CGRectContainsPoint(_field.frame, p);
    return fabs(v.x) > fabs(v.y) || !CGRectContainsPoint(_scroll.frame, p);        // up and down inside the text scrolls it
}
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)a shouldBeRequiredToFailByGestureRecognizer:(UIGestureRecognizer *)b { return a == _pan && NALBehind(self, b); }
- (void)swiped:(UIPanGestureRecognizer *)r {
    CGPoint t = [r translationInView:self], v = [r velocityInView:self];
    if (r.state == UIGestureRecognizerStateBegan) { NALHoldPages(self); _downTo = fabs(v.x) > fabs(v.y) ? 1 : 0; }
    if (_inField || !_downTo) return;
    if (r.state == UIGestureRecognizerStateBegan || r.state == UIGestureRecognizerStateChanged) { _card.transform = CGAffineTransformMakeTranslation(NALGive(t.x, t.x < 0 ? 90 : 14), 0); return; }
    if (r.state == UIGestureRecognizerStateEnded && t.x < 0 && (t.x < -48 || v.x < -650) && v.x < 200) { [self back]; return; }
    CGAffineTransform none = CGAffineTransformIdentity; NALMove(YES, ^{ self->_card.transform = none; });
}

#pragma mark Reply

- (void)type { for (NALAct *a in _group.lead.acts) if (a.typed) { [self type:a]; return; } }
- (void)type:(NALAct *)a {
    if (_typing) return;
    _typing = a; _field.text = gDrafts[_group.key]; _field.hidden = _send.hidden = NO; _send.enabled = YES; [self dressButtons];
    [UIView performWithoutAnimation:^{ self->_field.alpha = self->_send.alpha = 0; }];
    [self lay:YES]; NALMove(YES, ^{ self->_field.alpha = self->_send.alpha = 1; });
    UIWindow *w = self.window; if (!w.isKeyWindow) { for (UIWindow *o in UIApplication.sharedApplication.windows) if (o.isKeyWindow) _before = o; [w makeKeyWindow]; }
    _keyed = NO; BOOL first = [_field becomeFirstResponder]; NALAct *mine = a;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (first ? 1800 : 100) * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{ if (self->_typing == mine && !self->_keyed) { [self quitTyping]; [self run:NALDoReply act:nil text:nil]; } });   // no keyboard came up here
}
- (void)quitTyping {
    if (!_typing) return;
    _typing = nil; if (_group.key) { if (!gDrafts) gDrafts = [NSMutableDictionary dictionary]; gDrafts[_group.key] = _field.text.length ? _field.text : nil; }
    [_field resignFirstResponder]; _field.hidden = _send.hidden = YES; _keys = CGFLOAT_MAX; [self dressButtons];
    if (_before) { [_before makeKeyWindow]; _before = nil; }
}
- (void)keys:(NSNotification *)n {
    if (!_typing || !self.window) return;
    CGRect f = [n.userInfo[UIKeyboardFrameEndUserInfoKey] CGRectValue]; BOOL up = ![n.name isEqualToString:UIKeyboardWillHideNotification] && f.size.height > 40;
    if (up) _keyed = YES;
    _keys = up ? [self convertPoint:[self.window convertPoint:f.origin fromWindow:nil] fromView:nil].y : CGFLOAT_MAX; [self lay:YES];
}
- (void)sendTap {
    NSString *text = [_field.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet]; if (!text.length || !_typing || !_send.enabled) return;
    NALAct *act = _typing; for (NALAct *a in _group.lead.acts) if (a.typed && [a.name isEqualToString:act.name]) act = a;   // the newest message, if one came in meanwhile
    _send.enabled = NO; [_send setTitle:@"Sending" forState:UIControlStateNormal];
    [self run:NALDoReply act:act text:text];
}
- (void)sent { _field.text = nil; if (_group.key) [gDrafts removeObjectForKey:_group.key]; }
- (BOOL)textFieldShouldReturn:(__unused UITextField *)f { [self sendTap]; return NO; }
@end
