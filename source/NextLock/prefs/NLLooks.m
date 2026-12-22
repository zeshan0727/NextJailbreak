// The 3D styles, each tile drawn by the same engine as the Lock Screen.
#import "NLPrefs.h"

static UIColor *NLRGBOf(uint32_t h) { return [UIColor colorWithRed:((h >> 16) & 255) / 255.0 green:((h >> 8) & 255) / 255.0 blue:(h & 255) / 255.0 alpha:1]; }
static const uint32_t kBack[NLLookCount][2] = {
    {0x4A3FA5, 0xC0739F}, {0xE8688A, 0x2B2F9E}, {0x141233, 0x5B1B86}, {0x7FD2FF, 0x1F86E3}, {0xFFF6E4, 0xFFDFAE}, {0xFFDCEC, 0xA3C8FF}, {0xFFF5D2, 0xFFCFA0}, {0x3A9A7A, 0x11463A},
    {0xFBE4D6, 0xEFB7A2}, {0x33296B, 0x0F4A70}, {0x16705A, 0x06302A}, {0x7A3B52, 0x220F1E}, {0x3A3C58, 0x12121C}, {0xB3202F, 0x33070D}, {0xF2A65A, 0x5A45E0}, {0x2C73AE, 0x08203E},
    {0x1D1338, 0x07070F}, {0x2A1512, 0x0B0706}, {0x3F6F78, 0x12242A}, {0xEAF2DA, 0xA5C596}, {0xEFD3AE, 0xBE9062}
};

@interface NLLookBack : UIView @end
@implementation NLLookBack + (Class)layerClass { return CAGradientLayer.class; } @end

@interface NLLookTile : UICollectionViewCell
@property(nonatomic) int look;
@property(nonatomic) BOOL chosen;
@property(nonatomic, strong) UIImageView *picture;
@property(nonatomic, strong) UILabel *name;
@end
@implementation NLLookTile { UIView *_card; UIImageView *_tick; }
- (instancetype)initWithFrame:(CGRect)f {
    if (!(self = [super initWithFrame:f])) return nil;
    _card = [NLLookBack new]; _card.layer.cornerRadius = 18; _card.layer.cornerCurve = kCACornerCurveContinuous; _card.clipsToBounds = YES;
    _picture = [UIImageView new]; _picture.contentMode = UIViewContentModeCenter; [_card addSubview:_picture];
    _name = [UILabel new]; _name.font = [UIFont systemFontOfSize:14 weight:UIFontWeightMedium]; _name.textAlignment = NSTextAlignmentCenter;
    _tick = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"checkmark.circle.fill" withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:19 weight:UIImageSymbolWeightBold]]];
    _tick.tintColor = UIColor.whiteColor; _tick.backgroundColor = NLTint(); _tick.layer.cornerRadius = 11;
    for (UIView *v in @[_card, _name, _tick]) [self.contentView addSubview:v];
    self.isAccessibilityElement = YES;
    return self;
}
- (void)setLook:(int)look { _look = look; ((CAGradientLayer *)_card.layer).colors = @[(id)NLRGBOf(kBack[look][0]).CGColor, (id)NLRGBOf(kBack[look][1]).CGColor]; _name.text = @(NLLookGet(look)->name); self.accessibilityLabel = _name.text; }
- (void)setChosen:(BOOL)on {
    _chosen = on; _tick.hidden = !on; _card.layer.borderWidth = on ? 3 : 0; _card.layer.borderColor = NLTint().CGColor;
    self.accessibilityTraits = UIAccessibilityTraitButton | (on ? UIAccessibilityTraitSelected : 0);
}
- (void)setHighlighted:(BOOL)on { [super setHighlighted:on]; [UIView animateWithDuration:0.16 animations:^{ self.contentView.transform = on ? CGAffineTransformMakeScale(0.96, 0.96) : CGAffineTransformIdentity; }]; }
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = self.contentView.bounds.size.width, h = self.contentView.bounds.size.height;
    _card.frame = CGRectMake(0, 0, w, h - 26); _picture.frame = _card.bounds; _name.frame = CGRectMake(0, h - 22, w, 20); _tick.frame = CGRectMake(w - 30, 8, 22, 22);
}
@end

@interface NLLookController () <UICollectionViewDataSource, UICollectionViewDelegateFlowLayout>
@end
@implementation NLLookController { UICollectionView *_grid; UISegmentedControl *_fonts; UILabel *_hint; NSString *_prefix; NSMutableDictionary<NSNumber *, UIImage *> *_drawn; NSUInteger _turn; }
- (NSString *)k:(NSString *)s { return [_prefix stringByAppendingString:s]; }
- (int)current { return MAX(0, MIN(NLLookCount - 1, [NLRead([self k:@"Look"]) intValue])); }
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"3D Style"; self.view.backgroundColor = UIColor.systemGroupedBackgroundColor;
    _prefix = [self.specifier propertyForKey:@"nlPrefix"] ?: @"time"; _drawn = [NSMutableDictionary dictionary];
    NSString *font = NLRead([self k:@"Font"]);
    BOOL own = [font isEqualToString:@"Original"] || (self.current && [font isEqualToString:@(NLLookGet(self.current)->font)]);
    _fonts = [[UISegmentedControl alloc] initWithItems:@[@"Style's Font", @"My Font"]]; _fonts.selectedSegmentIndex = own ? 0 : 1;
    [_fonts addTarget:self action:@selector(fontsChanged) forControlEvents:UIControlEventValueChanged];
    _hint = [UILabel new]; _hint.font = [UIFont systemFontOfSize:13]; _hint.textColor = UIColor.secondaryLabelColor; _hint.numberOfLines = 0; [self describe];
    UICollectionViewFlowLayout *l = [UICollectionViewFlowLayout new]; l.minimumLineSpacing = 14; l.minimumInteritemSpacing = 12; l.sectionInset = UIEdgeInsetsMake(12, 16, 28, 16);
    _grid = [[UICollectionView alloc] initWithFrame:self.view.bounds collectionViewLayout:l];
    _grid.backgroundColor = UIColor.clearColor; _grid.dataSource = self; _grid.delegate = self; _grid.alwaysBounceVertical = YES;
    [_grid registerClass:NLLookTile.class forCellWithReuseIdentifier:@"tile"];
    [self.view addSubview:_grid]; [self.view addSubview:_fonts]; [self.view addSubview:_hint];
}
- (void)describe { _hint.text = _fonts.selectedSegmentIndex == 0 ? @"Each style also sets the font it looks best in." : @"Keeps the font you chose. Thick fonts show the depth best."; }
- (void)fontsChanged { [self describe]; [_drawn removeAllObjects]; _turn++; [_grid reloadData]; [self.view setNeedsLayout]; }
- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGFloat top = self.view.safeAreaInsets.top, w = self.view.bounds.size.width;
    _fonts.frame = CGRectMake(16, top + 10, w - 32, 34);
    CGFloat text = ceil([_hint sizeThatFits:CGSizeMake(w - 40, 200)].height); _hint.frame = CGRectMake(20, top + 51, w - 40, text);
    CGFloat y = top + 51 + text + 4; _grid.frame = CGRectMake(0, y, w, self.view.bounds.size.height - y);
    _grid.contentInset = UIEdgeInsetsMake(0, 0, self.view.safeAreaInsets.bottom, 0);
}
- (NSInteger)collectionView:(__unused UICollectionView *)c numberOfItemsInSection:(__unused NSInteger)s { return NLLookCount; }
- (CGSize)collectionView:(UICollectionView *)c layout:(__unused UICollectionViewLayout *)l sizeForItemAtIndexPath:(__unused NSIndexPath *)p {
    CGFloat room = c.bounds.size.width - 32; int columns = room > 560 ? 4 : 2; CGFloat w = floor((room - 12 * (columns - 1)) / columns); return CGSizeMake(w, 108 + 26);
}
- (NLText *)styleFor:(int)look {
    NLText *t = [NLText new]; const NLLookInfo *i = NLLookGet(look); BOOL own = _fonts.selectedSegmentIndex == 0 && look > 0;
    t.font = own ? @(i->font) : NLRead([self k:@"Font"]); t.weight = own ? i->weight : [NLRead([self k:@"FontWeight"]) integerValue];
    if (!own) { t.face = NLRead([self k:@"FontFace"]); t.italic = [NLRead([self k:@"Italic"]) boolValue]; }
    t.look = look; t.lookDepth = 1; t.lookLight = -40; t.lookShadow = 0.45;
    return t;
}
- (UICollectionViewCell *)collectionView:(UICollectionView *)c cellForItemAtIndexPath:(NSIndexPath *)p {
    NLLookTile *cell = [c dequeueReusableCellWithReuseIdentifier:@"tile" forIndexPath:p];
    int look = (int)p.item; cell.look = look; cell.chosen = look == self.current;
    cell.picture.image = _drawn[@(look)];
    if (cell.picture.image) return cell;
    BOOL date = [_prefix isEqualToString:@"date"]; NLText *t = [self styleFor:look]; NSString *text = date ? @"Tue 22" : @"9:41";
    CGFloat width = [self collectionView:c layout:c.collectionViewLayout sizeForItemAtIndexPath:p].width, size = date ? 44 : 64;
    NSMutableParagraphStyle *para = [NSMutableParagraphStyle new]; para.alignment = NSTextAlignmentCenter;
    NSAttributedString *(^make)(CGFloat) = ^(CGFloat z) { return [[NSAttributedString alloc] initWithString:text attributes:@{NSFontAttributeName: NLResolveFont(t, nil, z, NO), NSForegroundColorAttributeName: UIColor.whiteColor, NSParagraphStyleAttributeName: para}]; };
    NSAttributedString *s = make(size); CGFloat wide = s.size.width; if (wide > width - 44) { size *= (width - 44) / wide; s = make(size); }
    CGSize box = CGSizeMake(ceil(s.size.width) + 2, ceil(s.size.height)); NSUInteger turn = _turn; __weak NLLookController *me = self;
    void (^show)(UIImage *) = ^(UIImage *i) {
        NLLookController *it = me; if (!it || it->_turn != turn || !i) return;
        it->_drawn[@(look)] = i;
        for (NLLookTile *v in it->_grid.visibleCells) if (v.look == look) v.picture.image = i;
    };
    if (look) [[NLLookArt art:s box:box size:size style:t scale:UIScreen.mainScreen.scale] prepare:show];
    else show([[[UIGraphicsImageRenderer alloc] initWithSize:box] imageWithActions:^(__unused UIGraphicsImageRendererContext *x) { [s drawInRect:(CGRect){CGPointZero, box}]; }]);
    if (_drawn[@(look)]) cell.picture.image = _drawn[@(look)];
    return cell;
}
- (void)collectionView:(__unused UICollectionView *)c didSelectItemAtIndexPath:(NSIndexPath *)p {
    int look = (int)p.item; const NLLookInfo *i = NLLookGet(look);
    // A preset starts as designed; its own controls wait on the page before this one.
    for (NSString *key in @[@"LookColor", @"LookColor2", @"LookDepth", @"LookLight", @"LookShadow"]) NLWrite([self k:key], nil);
    if (look && _fonts.selectedSegmentIndex == 0) { NLWrite([self k:@"Font"], @(i->font)); NLWrite([self k:@"FontWeight"], @(i->weight)); NLWrite([self k:@"FontFace"], nil); NLWrite([self k:@"Italic"], @NO); }
    NLWrite([_prefix isEqualToString:@"date"] ? @"customDateEnabled" : @"customTimeEnabled", @YES);
    NLSet([self k:@"Look"], @(look));
    for (NLLookTile *v in _grid.visibleCells) v.chosen = v.look == look;
    [[UIImpactFeedbackGenerator new] impactOccurred];
}
@end
