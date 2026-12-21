// Next Notify - card outline shared by the SpringBoard engine and the Settings preview.
// Shapes: 0 Classic, 1 Fluid, 2 Capsule, 3 Floating, 4 Full Cover.
#pragma once
#import <UIKit/UIKit.h>

// Outline of a card docked to the Dynamic Island. `reserve` is the height kept
// clear for the camera cutout; `rounding` is the user's Corner rounding (16-40).
static inline UIBezierPath *NNDockPath(CGRect b, CGFloat reserve, NSInteger shape, CGFloat rounding) {
    CGFloat w = CGRectGetWidth(b), h = CGRectGetHeight(b);
    if (shape == 4) {
        CGFloat radius = MIN(rounding, MIN(w * .5, h * .5));
        return [UIBezierPath bezierPathWithRoundedRect:b cornerRadius:radius];
    }
    if (shape == 1) {
        CGFloat center = w * .5, half = MIN(75.0, center - 18.0);
        CGFloat l = center - half, r = center + half;
        CGFloat shoulder = MAX(25.0, reserve - 17.0);
        CGFloat bottom = MIN(rounding, MIN(w * .25, (h - reserve) * .45));
        CGFloat side = MIN(32.0, MAX(7.0, (l - 3.0) * .72));
        CGFloat y = MIN(h - bottom, shoulder + side);
        CGFloat cap = MIN(21.0, half * .45);
        UIBezierPath *p = [UIBezierPath bezierPath];
        [p moveToPoint:CGPointMake(l + cap, 0)];
        [p addLineToPoint:CGPointMake(r - cap, 0)];
        [p addCurveToPoint:CGPointMake(r, cap) controlPoint1:CGPointMake(r, 0) controlPoint2:CGPointMake(r, cap * .45)];
        [p addLineToPoint:CGPointMake(r, MAX(cap, shoulder - 13))];
        [p addCurveToPoint:CGPointMake(w - side, shoulder) controlPoint1:CGPointMake(r, shoulder + 1) controlPoint2:CGPointMake(w - side, shoulder)];
        [p addCurveToPoint:CGPointMake(w, y) controlPoint1:CGPointMake(w - side * .25, shoulder) controlPoint2:CGPointMake(w, y - side * .35)];
        [p addLineToPoint:CGPointMake(w, h - bottom)];
        [p addCurveToPoint:CGPointMake(w - bottom, h) controlPoint1:CGPointMake(w, h - bottom * .35) controlPoint2:CGPointMake(w - bottom * .35, h)];
        [p addLineToPoint:CGPointMake(bottom, h)];
        [p addCurveToPoint:CGPointMake(0, h - bottom) controlPoint1:CGPointMake(bottom * .35, h) controlPoint2:CGPointMake(0, h - bottom * .35)];
        [p addLineToPoint:CGPointMake(0, y)];
        [p addCurveToPoint:CGPointMake(side, shoulder) controlPoint1:CGPointMake(0, y - side * .35) controlPoint2:CGPointMake(side * .25, shoulder)];
        [p addCurveToPoint:CGPointMake(l, MAX(cap, shoulder - 13)) controlPoint1:CGPointMake(side, shoulder) controlPoint2:CGPointMake(l, shoulder + 1)];
        [p addLineToPoint:CGPointMake(l, cap)];
        [p addCurveToPoint:CGPointMake(l + cap, 0) controlPoint1:CGPointMake(l, cap * .45) controlPoint2:CGPointMake(l, 0)];
        [p closePath];
        return p;
    }
    CGFloat c = w * 0.5, half = MIN(78.0, w * 0.5 - 14.0);
    CGFloat l = c - half, r = c + half;
    CGFloat shoulder = MAX(26.0, reserve - 15.0);
    CGFloat topRadius = MIN(24.0, rounding), bottomRadius = MIN(rounding, MIN(w * .25, (h - reserve) * .45));
    CGFloat shoulderCurve = MIN(rounding, MIN(36.0, MAX(12.0, (w / 2 - half - 9) * .8)));
    UIBezierPath *path = [UIBezierPath bezierPath];
    [path moveToPoint:CGPointMake(l + topRadius, 0)];
    [path addLineToPoint:CGPointMake(r - topRadius, 0)];
    [path addQuadCurveToPoint:CGPointMake(r, topRadius) controlPoint:CGPointMake(r, 0)];
    [path addLineToPoint:CGPointMake(r, shoulder - 8)];
    [path addQuadCurveToPoint:CGPointMake(r + 9, shoulder) controlPoint:CGPointMake(r, shoulder)];
    [path addLineToPoint:CGPointMake(w - shoulderCurve, shoulder)];
    [path addQuadCurveToPoint:CGPointMake(w, shoulder + shoulderCurve) controlPoint:CGPointMake(w, shoulder)];
    [path addLineToPoint:CGPointMake(w, h - bottomRadius)];
    [path addQuadCurveToPoint:CGPointMake(w - bottomRadius, h) controlPoint:CGPointMake(w, h)];
    [path addLineToPoint:CGPointMake(bottomRadius, h)];
    [path addQuadCurveToPoint:CGPointMake(0, h - bottomRadius) controlPoint:CGPointMake(0, h)];
    [path addLineToPoint:CGPointMake(0, shoulder + shoulderCurve)];
    [path addQuadCurveToPoint:CGPointMake(shoulderCurve, shoulder) controlPoint:CGPointMake(0, shoulder)];
    [path addLineToPoint:CGPointMake(l - 9, shoulder)];
    [path addQuadCurveToPoint:CGPointMake(l, shoulder - 8) controlPoint:CGPointMake(l, shoulder)];
    [path addLineToPoint:CGPointMake(l, topRadius)];
    [path addQuadCurveToPoint:CGPointMake(l + topRadius, 0) controlPoint:CGPointMake(l, 0)];
    [path closePath];
    return path;
}
