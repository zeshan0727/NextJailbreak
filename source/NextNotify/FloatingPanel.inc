// Next Notify - building blocks for the panel that opens from a floating icon.
static UIColor *NNTone(uint32_t light,uint32_t dark) {
    UIColor *(^make)(uint32_t)=^(uint32_t v){return [UIColor colorWithRed:((v>>16)&255)/255.0 green:((v>>8)&255)/255.0 blue:(v&255)/255.0 alpha:1];};
    UIColor *a=make(light),*b=make(dark);
    return [UIColor colorWithDynamicProvider:^(UITraitCollection *t){return t.userInterfaceStyle==UIUserInterfaceStyleDark?b:a;}];
}
static UILabel *NNPanelLabel(NSString *text,CGFloat size,UIFontWeight weight,UIColor *color,NSInteger lines) {
    UILabel *l=[UILabel new];l.text=text;l.font=[UIFont systemFontOfSize:size weight:weight];l.textColor=color;l.numberOfLines=lines;return l;
}
static UIStackView *NNPanelStack(UILayoutConstraintAxis axis,CGFloat spacing,NSArray<UIView *> *views) {
    UIStackView *s=[[UIStackView alloc]initWithArrangedSubviews:views];s.axis=axis;s.spacing=spacing;return s;
}
static UIButton *NNPanelButton(NSString *title,NSString *symbol,UIColor *fill,UIColor *text,CGFloat height,CGFloat corner,NSInteger tag,id target,SEL action) {
    UIButtonConfiguration *c=[UIButtonConfiguration plainButtonConfiguration];
    c.title=title;c.baseForegroundColor=text;c.background.backgroundColor=fill;c.background.cornerRadius=corner;
    c.contentInsets=NSDirectionalEdgeInsetsMake(4,4,4,4);c.titleLineBreakMode=NSLineBreakByTruncatingTail;
    if(symbol){
        c.image=[UIImage systemImageNamed:symbol withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:17 weight:UIImageSymbolWeightSemibold]];
        c.imagePlacement=NSDirectionalRectEdgeTop;c.imagePadding=6;
    }
    CGFloat size=symbol?13:14;
    c.titleTextAttributesTransformer=^(NSDictionary *old){NSMutableDictionary *d=[old mutableCopy];d[NSFontAttributeName]=[UIFont systemFontOfSize:size weight:UIFontWeightSemibold];return d;};
    UIButton *b=[UIButton buttonWithConfiguration:c primaryAction:nil];b.tag=tag;
    [b.heightAnchor constraintEqualToConstant:height].active=YES;
    [b addTarget:target action:action forControlEvents:UIControlEventTouchUpInside];return b;
}
static NSString *NNPanelTime(NSDate *date) {
    static NSDateFormatter *today,*older;static dispatch_once_t once;
    dispatch_once(&once,^{
        today=[NSDateFormatter new];today.dateStyle=NSDateFormatterNoStyle;today.timeStyle=NSDateFormatterShortStyle;
        older=[NSDateFormatter new];older.dateStyle=NSDateFormatterShortStyle;older.timeStyle=NSDateFormatterShortStyle;
    });
    return [([NSCalendar.currentCalendar isDateInToday:date]?today:older) stringFromDate:date];
}
// Rounded message card. Tapping a collapsed one expands it.
@interface NNMessageCard : UIControl
@end
@implementation NNMessageCard
- (instancetype)initWithTitle:(NSString *)title body:(NSString *)body time:(NSString *)time lines:(NSInteger)lines width:(CGFloat)width buttons:(UIView *)buttons {
    if(!(self=[super initWithFrame:CGRectZero]))return nil;
    self.backgroundColor=NNTone(0xffffff,0x2a323e);self.layer.cornerRadius=18;self.layer.cornerCurve=kCACornerCurveContinuous;
    UILabel *name=NNPanelLabel(title,15,UIFontWeightSemibold,UIColor.labelColor,1),*when=NNPanelLabel(time,12,UIFontWeightRegular,NNTone(0x5c6169,0xa9b2be),1);
    [when setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [when setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    UIStackView *top=NNPanelStack(UILayoutConstraintAxisHorizontal,10,@[name,when]);top.alignment=UIStackViewAlignmentFirstBaseline;
    UIStackView *text=NNPanelStack(UILayoutConstraintAxisVertical,3,@[top]);
    if(body.length){
        UILabel *message=NNPanelLabel(body,15,UIFontWeightRegular,NNTone(0x33373d,0xdde3ea),lines);
        message.preferredMaxLayoutWidth=width-28; // the panel is measured before it is laid out
        [text addArrangedSubview:message];
    }
    text.userInteractionEnabled=NO;
    UIStackView *all=NNPanelStack(UILayoutConstraintAxisVertical,11,@[text]);
    if(buttons)[all addArrangedSubview:buttons];
    all.translatesAutoresizingMaskIntoConstraints=NO;[self addSubview:all];
    [NSLayoutConstraint activateConstraints:@[
        [all.topAnchor constraintEqualToAnchor:self.topAnchor constant:12],[all.bottomAnchor constraintEqualToAnchor:self.bottomAnchor constant:-13],
        [all.leadingAnchor constraintEqualToAnchor:self.leadingAnchor constant:14],[all.trailingAnchor constraintEqualToAnchor:self.trailingAnchor constant:-14]]];
    if(!buttons)all.userInteractionEnabled=NO;
    self.isAccessibilityElement=!buttons;self.accessibilityLabel=[NSString stringWithFormat:@"%@, %@, %@",title,body?:@"",time];
    return self;
}
- (void)setHighlighted:(BOOL)h {[super setHighlighted:h];self.alpha=h?.6:1;}
@end
