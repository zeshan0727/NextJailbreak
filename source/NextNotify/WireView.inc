// Next Notify - flexible wire between a floating icon and its panel, and icon analysis.

// Main color of an app icon, and how much of its square the artwork really fills
// (themed icons often carry transparent margins).
static UIColor *NNIconColor(UIImage *image,UIColor *fallback,CGFloat *fill) {
    if(fill)*fill=1;
    if(!image||image.renderingMode==UIImageRenderingModeAlwaysTemplate||image.isSymbolImage)return fallback;
    enum{N=32};unsigned char px[N*N*4]={0};
    CGColorSpaceRef space=CGColorSpaceCreateDeviceRGB();
    CGContextRef c=CGBitmapContextCreate(px,N,N,8,N*4,space,(CGBitmapInfo)kCGImageAlphaPremultipliedLast);CGColorSpaceRelease(space);
    if(!c)return fallback;
    UIGraphicsPushContext(c);CGContextTranslateCTM(c,0,N);CGContextScaleCTM(c,1,-1);[image drawInRect:CGRectMake(0,0,N,N)];UIGraphicsPopContext();CGContextRelease(c);
    CGFloat weight[12]={0},red[12]={0},green[12]={0},blue[12]={0},total=0;int x0=N,x1=-1,y0=N,y1=-1,solid=0;
    for(int i=0;i<N*N;i++){
        CGFloat a=px[i*4+3]/255.0;if(a<.5)continue;
        int x=i%N,y=i/N;x0=MIN(x0,x);x1=MAX(x1,x);y0=MIN(y0,y);y1=MAX(y1,y);solid++;
        CGFloat r=px[i*4]/255.0/a,g=px[i*4+1]/255.0/a,b=px[i*4+2]/255.0/a,h=0,s=0,v=0;
        [[UIColor colorWithRed:MIN(1,r) green:MIN(1,g) blue:MIN(1,b) alpha:1] getHue:&h saturation:&s brightness:&v alpha:NULL];
        CGFloat w=s*s*v;if(s<.18||v<.15)continue;
        int k=((int)floor(h*12+.5))%12;weight[k]+=w;red[k]+=r*w;green[k]+=g*w;blue[k]+=b*w;total+=w;
    }
    if(!solid)return fallback;
    if(fill)*fill=MAX(.5,MAX(x1-x0+1,y1-y0+1)/(CGFloat)N);
    if(total<solid*.03)return [UIColor colorWithWhite:.86 alpha:1]; // black, white or grey icon
    int best=0;for(int k=1;k<12;k++)if(weight[k]>weight[best])best=k;
    CGFloat h=0,s=0,v=0;
    [[UIColor colorWithRed:MIN(1,red[best]/weight[best]) green:MIN(1,green[best]/weight[best]) blue:MIN(1,blue[best]/weight[best]) alpha:1] getHue:&h saturation:&s brightness:&v alpha:NULL];
    return [UIColor colorWithHue:h saturation:MIN(.92,s) brightness:MAX(.82,v) alpha:1]; // stays visible on a dark wallpaper
}

enum{NNWireNodes=18};
@interface NNWireView : UIView
- (instancetype)initWithFrame:(CGRect)frame color:(UIColor *)color;
- (void)linkCard:(CGRect)card icon:(CGPoint)icon half:(CGFloat)half elapsed:(CGFloat)dt still:(BOOL)still;
@end
@implementation NNWireView {
    CGPoint _now[NNWireNodes],_was[NNWireNodes],_rel;BOOL _ready;CGFloat _clock;
    NSArray<CAShapeLayer *> *_strands;CAShapeLayer *_plug,*_core;
}
- (instancetype)initWithFrame:(CGRect)frame color:(UIColor *)color {
    if(!(self=[super initWithFrame:frame]))return nil;
    self.userInteractionEnabled=NO;self.isAccessibilityElement=NO;
    NSMutableArray *strands=[NSMutableArray new];
    UIColor *shell=[UIColor colorWithRed:.03 green:.06 blue:.1 alpha:1];
    CGFloat h=0,s=0,v=0;[color getHue:&h saturation:&s brightness:&v alpha:NULL];
    UIColor *shine=[UIColor colorWithHue:h saturation:s*.25 brightness:1 alpha:.9];
    for(NSArray *part in @[@[[color colorWithAlphaComponent:.22],@14],@[shell,@7.5],@[color,@5],@[shine,@1.4]]){
        CAShapeLayer *l=[CAShapeLayer layer];l.fillColor=UIColor.clearColor.CGColor;l.strokeColor=[part[0] CGColor];l.lineWidth=[part[1] doubleValue];
        l.lineCap=kCALineCapRound;l.lineJoin=kCALineJoinRound;[self.layer addSublayer:l];[strands addObject:l];
    }
    _strands=strands;
    // Socket on the card's edge only. The other end disappears behind the icon.
    _plug=[CAShapeLayer layer];_plug.path=[UIBezierPath bezierPathWithOvalInRect:CGRectMake(-8,-8,16,16)].CGPath;
    _plug.fillColor=[UIColor colorWithWhite:.97 alpha:1].CGColor;_plug.strokeColor=shell.CGColor;_plug.lineWidth=1.5;
    _core=[CAShapeLayer layer];_core.path=[UIBezierPath bezierPathWithOvalInRect:CGRectMake(-3.5,-3.5,7,7)].CGPath;_core.fillColor=color.CGColor;
    [self.layer addSublayer:_plug];[self.layer addSublayer:_core];
    return self;
}
- (void)linkCard:(CGRect)card icon:(CGPoint)icon half:(CGFloat)half elapsed:(CGFloat)dt still:(BOOL)still {
    CGFloat cx=CGRectGetMidX(card),cy=CGRectGetMidY(card),w=CGRectGetWidth(card),h=CGRectGetHeight(card),dx=icon.x-cx,dy=icon.y-cy;
    BOOL covered=fabs(dx)<w/2+half*.4&&fabs(dy)<h/2+half*.4;
    // Leave from the edge that faces the icon, clear of the rounded corners.
    BOOL vertical=fabs(dx)*h<fabs(dy)*w;
    CGPoint want;
    if(vertical){CGFloat m=MAX(0,w/2-36),t=h/2/MAX(1,fabs(dy));want=CGPointMake(MIN(m,MAX(-m,dx*t)),dy<0?-h/2:h/2);}
    else{CGFloat m=MAX(0,h/2-36),t=w/2/MAX(1,fabs(dx));want=CGPointMake(dx<0?-w/2:w/2,MIN(m,MAX(-m,dy*t)));}
    if(!_ready)_rel=want;
    CGFloat ease=still?1:1-exp(-15*dt);
    _rel.x+=(want.x-_rel.x)*ease;_rel.y+=(want.y-_rel.y)*ease;
    CGPoint a=CGPointMake(cx+_rel.x,cy+_rel.y),b=icon;
    CGFloat span=hypot(a.x-b.x,a.y-b.y),link=MAX(half+20,span*1.03+6)/(NNWireNodes-1);
    if(!_ready){
        for(int i=0;i<NNWireNodes;i++){CGFloat k=i/(CGFloat)(NNWireNodes-1);_now[i]=_was[i]=CGPointMake(a.x+(b.x-a.x)*k,a.y+(b.y-a.y)*k+sin(k*M_PI)*14);}
        _ready=YES;
    }
    // Fixed 120 Hz steps, so the swing looks the same at any frame rate.
    const CGFloat tick=1.0/120;_clock=MIN(_clock+dt,tick*4);int steps=0;
    while(_clock>=tick){_clock-=tick;steps++;}
    if(still)steps=24;
    CGFloat keep=still?.3:.977;
    for(int s=0;s<steps;s++){
        for(int i=1;i<NNWireNodes-1;i++){
            CGPoint p=_now[i];_now[i]=CGPointMake(p.x+(p.x-_was[i].x)*keep,p.y+(p.y-_was[i].y)*keep+.16);_was[i]=p;
        }
        for(int pass=0;pass<16;pass++){
            _now[0]=a;_now[NNWireNodes-1]=b;
            for(int i=0;i<NNWireNodes-1;i++){
                CGFloat ex=_now[i+1].x-_now[i].x,ey=_now[i+1].y-_now[i].y,d=MAX(.001,hypot(ex,ey)),f=(d-link)/d/2;
                _now[i].x+=ex*f;_now[i].y+=ey*f;_now[i+1].x-=ex*f;_now[i+1].y-=ey*f;
            }
        }
    }
    _now[0]=a;_now[NNWireNodes-1]=b;
    for(int i=0;i<NNWireNodes;i++)if(!isfinite(_now[i].x)||!isfinite(_now[i].y)){_ready=NO;return;}
    UIBezierPath *path=[UIBezierPath bezierPath];[path moveToPoint:_now[0]];
    for(int i=1;i<NNWireNodes-1;i++){
        CGPoint end=i<NNWireNodes-2?CGPointMake((_now[i].x+_now[i+1].x)/2,(_now[i].y+_now[i+1].y)/2):_now[NNWireNodes-1];
        [path addQuadCurveToPoint:end controlPoint:_now[i]];
    }
    [CATransaction begin];[CATransaction setDisableActions:YES];
    for(CAShapeLayer *l in _strands)l.path=path.CGPath;
    _plug.position=a;_core.position=a;self.layer.opacity=covered?0:1;
    [CATransaction commit];
}
@end
