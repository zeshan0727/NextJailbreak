#import "Frames.h"
#import <math.h>
typedef struct { const char *key; double aspect, bezel, radius; int cutout; } SFTemplate;
// Original, resolution-independent vector templates. Aspect is display height/width.
static const SFTemplate models[] = {
 {"14pm",2796.0/1290,0.039,0.116,1}, {"14p",2556.0/1179,0.040,0.116,1},
 {"14",2532.0/1170,0.047,0.115,2}, {"14plus",2778.0/1284,0.046,0.114,2},
 {"13",2532.0/1170,0.047,0.115,2}, {"13mini",2340.0/1080,0.048,0.113,2},
 {"13pm",2778.0/1284,0.048,0.115,2}, {"12",2532.0/1170,0.05,0.111,3},
 {"12pm",2778.0/1284,0.05,0.111,3}, {"15pm",2796.0/1290,0.034,0.118,1},
 {"15p",2556.0/1179,0.034,0.118,1}, {"15",2556.0/1179,0.042,0.118,1},
 {"15plus",2796.0/1290,0.042,0.118,1}, {"16pm",2868.0/1320,0.029,0.116,1},
 {"16p",2622.0/1206,0.03,0.116,1}, {"16",2556.0/1179,0.042,0.118,1},
 {"16plus",2796.0/1290,0.042,0.118,1}, {"se",1334.0/750,0.055,0.035,4}
};
static UIColor *C(unsigned rgb) {
 return [UIColor colorWithRed:((rgb>>16)&255)/255.0 green:((rgb>>8)&255)/255.0 blue:(rgb&255)/255.0 alpha:1];
}
static void Fill(CGRect r, CGFloat radius, UIColor *color) {
 [color setFill]; [[UIBezierPath bezierPathWithRoundedRect:r cornerRadius:radius] fill];
}
static void Gradient(CGContextRef ctx, CGRect r, CGFloat radius, NSArray<UIColor *> *colors, BOOL vertical) {
 CGContextSaveGState(ctx);
 [[UIBezierPath bezierPathWithRoundedRect:r cornerRadius:radius] addClip];
 NSMutableArray *cg=[NSMutableArray array];
 for(UIColor *c in colors) [cg addObject:(__bridge id)c.CGColor];
 CGColorSpaceRef cs=CGColorSpaceCreateDeviceRGB();
 CGGradientRef g=CGGradientCreateWithColors(cs,(__bridge CFArrayRef)cg,NULL);
 if(g){ CGContextDrawLinearGradient(ctx,g,CGPointMake(CGRectGetMinX(r),CGRectGetMinY(r)),
 vertical?CGPointMake(CGRectGetMinX(r),CGRectGetMaxY(r)):CGPointMake(CGRectGetMaxX(r),CGRectGetMinY(r)),0); CGGradientRelease(g); }
 CGColorSpaceRelease(cs); CGContextRestoreGState(ctx);
}
static UIGraphicsImageRenderer *Renderer(CGSize size) {
 UIGraphicsImageRendererFormat *f=[UIGraphicsImageRendererFormat defaultFormat];
 f.scale=1; f.opaque=NO; f.preferredRange=UIGraphicsImageRendererFormatRangeStandard;
 return [[UIGraphicsImageRenderer alloc] initWithSize:size format:f];
}
static UIImage *Rotate(UIImage *image, BOOL clockwise) {
 CGSize size=CGSizeMake(image.size.height,image.size.width);
 return [Renderer(size) imageWithActions:^(UIGraphicsImageRendererContext *r){
 CGContextRef ctx=r.CGContext;
 CGContextTranslateCTM(ctx,size.width/2,size.height/2);
 CGContextRotateCTM(ctx,clockwise?M_PI_2:-M_PI_2);
 [image drawInRect:CGRectMake(-image.size.width/2,-image.size.height/2,image.size.width,image.size.height)];
 }];
}
static UIImage *SFRender(UIImage *source, CGSize sourceSize, NSDictionary *settings, BOOL overlay, CGRect *placement) {
 if(sourceSize.width<1 || sourceSize.height<1) return nil;
 BOOL landscape=sourceSize.width>sourceSize.height;
 UIImage *shot=source&&landscape?Rotate(source,NO):source;
 CGSize shotSize=landscape?CGSizeMake(sourceSize.height,sourceSize.width):sourceSize;
 NSString *model=[settings[@"model"] isKindOfClass:NSString.class]?settings[@"model"]:@"14pm";
 SFTemplate t=models[0];
 for(NSUInteger i=0;i<sizeof(models)/sizeof(models[0]);i++) if([model isEqualToString:@(models[i].key)]) {t=models[i];break;}
 NSString *tone=settings[@"tone"]?:@"purple";
 NSDictionary *palette=@{@"purple":@[@0x393240,@0xb7a3c4,@0x4c405b,@0x86778e],
 @"black":@[@0x222326,@0x8a8c91,@0x151619,@0x595a60],
 @"silver":@[@0x7e8288,@0xf7f8fb,@0x999da2,@0xe6e8ed],
 @"gold":@[@0x907652,@0xffe9c5,@0xaa9168,@0xe5cba1],
 @"blue":@[@0x233d5a,@0xadc9df,@0x2c4c6a,@0x7296b4],
 @"natural":@[@0x77706a,@0xe4dcd1,@0x998f86,@0xc9c2b7]};
 NSArray *p=palette[tone]?:palette[@"purple"];
 CGFloat w=MIN(shotSize.width*(source?source.scale:1),overlay?900.0:1500.0);
 CGFloat h=round(w*t.aspect);
 CGFloat b=round(w*t.bezel), rad=w*t.radius;
 CGFloat top=t.cutout==4?w*.19:b, bottom=t.cutout==4?w*.19:b;
 CGFloat bw=w+2*b, bh=h+top+bottom;
 CGFloat padding=[settings[@"padding"] respondsToSelector:@selector(doubleValue)]?[settings[@"padding"] doubleValue]:0.065;
 padding=isfinite(padding)?MIN(.25,MAX(.018,padding)):.065;
 CGFloat margin=ceil(bw*padding);
 CGSize out=CGSizeMake(ceil((bw+2*margin)/2)*2,ceil((bh+2*margin)/2)*2);
 CGRect screen=CGRectMake(margin+b,margin+top,w,h);
 CGFloat s=MIN(w/shotSize.width,h/shotSize.height);
 CGSize fitted=CGSizeMake(shotSize.width*s,shotSize.height*s);
 CGRect destination=CGRectMake(CGRectGetMidX(screen)-fitted.width/2,CGRectGetMidY(screen)-fitted.height/2,fitted.width,fitted.height);
 if(placement) *placement=landscape?CGRectMake(out.height-CGRectGetMaxY(destination),destination.origin.x,destination.size.height,destination.size.width):destination;
 UIImage *result=[Renderer(out) imageWithActions:^(UIGraphicsImageRendererContext *r){
 CGContextRef ctx=r.CGContext; CGRect all=(CGRect){CGPointZero,out};
 NSString *bg=settings[@"background"]?:@"transparent";
 if(overlay&&[bg isEqualToString:@"transparent"]) bg=@"black";
 if([bg isEqualToString:@"white"]) Fill(all,0,UIColor.whiteColor);
 else if([bg isEqualToString:@"black"]) Fill(all,0,C(0x101114));
 else if([bg isEqualToString:@"gradient"]) Gradient(ctx,all,0,@[C(0x34314d),C(0x141821)],YES);
 CGRect body=CGRectMake(margin,margin,bw,bh);
 CGFloat br=rad+b;
 if(!settings[@"shadow"]||[settings[@"shadow"] boolValue]){
 CGContextSaveGState(ctx); CGContextSetShadowWithColor(ctx,CGSizeMake(0,w*.014),w*.022,[UIColor colorWithWhite:0 alpha:.30].CGColor);
 Fill(body,br,C(0x16161a)); CGContextRestoreGState(ctx);
 }
 CGFloat key=MAX(3,w*.007);
 // Side controls are part of the vector template, outside the display.
 Fill(CGRectMake(body.origin.x-key,body.origin.y+bh*.18,key*2,bh*.033),key,C([p[0] unsignedIntValue]));
 Fill(CGRectMake(body.origin.x-key,body.origin.y+bh*.235,key*2,bh*.060),key,C([p[2] unsignedIntValue]));
 Fill(CGRectMake(body.origin.x-key,body.origin.y+bh*.31,key*2,bh*.060),key,C([p[2] unsignedIntValue]));
 Fill(CGRectMake(CGRectGetMaxX(body)-key,body.origin.y+bh*.26,key*2,bh*.10),key,C([p[0] unsignedIntValue]));
 if([model hasPrefix:@"16"] && t.cutout==1) Fill(CGRectMake(CGRectGetMaxX(body)-key,body.origin.y+bh*.62,key*2,bh*.07),key,C([p[2] unsignedIntValue]));
 Gradient(ctx,body,br,@[C([p[0] unsignedIntValue]),C([p[1] unsignedIntValue]),C([p[2] unsignedIntValue]),C([p[3] unsignedIntValue]),C([p[0] unsignedIntValue])],NO);
 CGFloat rim=MAX(2,w*.006);
 Fill(CGRectInset(body,rim,rim),br-rim,C(0x08090b));
 CGContextSaveGState(ctx);
 [[UIBezierPath bezierPathWithRoundedRect:screen cornerRadius:rad] addClip];
 if(overlay) CGContextClearRect(ctx,screen);
 else { Fill(screen,rad,UIColor.blackColor); [shot drawInRect:destination]; }
 if(t.cutout==1){
 CGFloat islandW=w*.316, islandH=w*.095;
 CGRect island=CGRectMake(CGRectGetMidX(screen)-islandW/2,screen.origin.y+w*.031,islandW,islandH);
 Fill(island,islandH/2,C(0x050507));
 CGFloat lens=w*.031;
 Fill(CGRectMake(CGRectGetMaxX(island)-lens*1.65,CGRectGetMidY(island)-lens/2,lens,lens),lens/2,C(0x101722));
 Fill(CGRectMake(CGRectGetMaxX(island)-lens*1.46,CGRectGetMidY(island)-lens*.30,lens*.45,lens*.45),lens*.22,C(0x283449));
 } else if(t.cutout==2||t.cutout==3){
 CGFloat nw=w*(t.cutout==2?.40:.53), nh=w*.082;
 Fill(CGRectMake(CGRectGetMidX(screen)-nw/2,screen.origin.y-nh*.4,nw,nh*1.4),w*.045,C(0x050507));
 }
 CGContextRestoreGState(ctx);
 if(t.cutout==4){
 CGFloat d=w*.10;
 CGRect home=CGRectMake(CGRectGetMidX(body)-d/2,CGRectGetMaxY(screen)+(bottom-d)/2,d,d);
 Fill(home,d/2,C([p[0] unsignedIntValue])); Fill(CGRectInset(home,3,3),(d-6)/2,C(0x101113));
 Fill(CGRectMake(CGRectGetMidX(body)-w*.08,margin+top*.46,w*.16,w*.012),w*.006,C(0x282a2e));
 }
 }];
 return landscape?Rotate(result,YES):result;
}

UIImage *SFRenderFrame(UIImage *source, NSDictionary *settings) {
 if(!source) return nil;
 return SFRender(source,source.size,settings,NO,NULL);
}
UIImage *SFVideoOverlay(CGSize size, NSDictionary *settings, CGRect *placement) {
 return SFRender(nil,size,settings,YES,placement);
}
