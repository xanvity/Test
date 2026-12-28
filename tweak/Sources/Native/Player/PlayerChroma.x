#import "Core/SGCore.h"
#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>

// A lightweight artwork finish for the native Spotify player.
// This deliberately leaves Spotify's CoverArtTiltKit gesture and transform handling alone.

static char kSGChromaArtworkSheenKey;

static UIImageView *SGChromaArtworkImageView(UIView *root) {
    __block UIImageView *best = nil;
    __block CGFloat bestArea = 0;

    void (^visit)(UIView *) = ^(UIView *view) {
        if (![view isKindOfClass:UIImageView.class]) return;
        UIImageView *imageView = (UIImageView *)view;
        if (!imageView.image || imageView.hidden || imageView.alpha < 0.05) return;
        CGFloat area = CGRectGetWidth(imageView.bounds) * CGRectGetHeight(imageView.bounds);
        if (area > bestArea) {
            bestArea = area;
            best = imageView;
        }
    };

    NSMutableArray<UIView *> *pending = [NSMutableArray arrayWithObject:root];
    while (pending.count) {
        UIView *view = pending.lastObject;
        [pending removeLastObject];
        visit(view);
        [pending addObjectsFromArray:view.subviews];
    }
    return best;
}

static CAGradientLayer *SGChromaSheenForArtwork(UIImageView *artwork) {
    CAGradientLayer *sheen = objc_getAssociatedObject(artwork, &kSGChromaArtworkSheenKey);
    if (sheen) return sheen;

    sheen = [CAGradientLayer layer];
    sheen.colors = @[
        (id)[UIColor colorWithWhite:1 alpha:0].CGColor,
        (id)[UIColor colorWithRed:0.40 green:0.88 blue:1.0 alpha:0.12].CGColor,
        (id)[UIColor colorWithRed:0.78 green:0.70 blue:1.0 alpha:0.23].CGColor,
        (id)[UIColor colorWithWhite:1 alpha:0].CGColor
    ];
    sheen.locations = @[@0.0, @0.43, @0.57, @1.0];
    sheen.startPoint = CGPointMake(-1.0, 0.22);
    sheen.endPoint = CGPointMake(0.0, 0.78);
    sheen.opacity = 0.72;
    sheen.actions = @{
        @"bounds": NSNull.null,
        @"position": NSNull.null,
        @"cornerRadius": NSNull.null,
        @"opacity": NSNull.null
    };

    objc_setAssociatedObject(artwork, &kSGChromaArtworkSheenKey, sheen, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return sheen;
}

static void SGUpdateChromaArtworkSheen(UIView *tiltView) {
    if (!tiltView || tiltView.bounds.size.width < 180 || tiltView.bounds.size.height < 180) return;

    UIImageView *artwork = SGChromaArtworkImageView(tiltView);
    if (!artwork) return;

    CAGradientLayer *sheen = SGChromaSheenForArtwork(artwork);
    sheen.frame = artwork.bounds;
    sheen.cornerRadius = artwork.layer.cornerRadius;
    if (sheen.superlayer != artwork.layer) [artwork.layer addSublayer:sheen];

    if (UIAccessibilityIsReduceMotionEnabled()) {
        [sheen removeAnimationForKey:@"taurus.chroma.artwork-sweep"];
        sheen.startPoint = CGPointMake(-1.0, 0.22);
        sheen.endPoint = CGPointMake(0.0, 0.78);
        return;
    }

    if ([sheen animationForKey:@"taurus.chroma.artwork-sweep"]) return;

    CABasicAnimation *start = [CABasicAnimation animationWithKeyPath:@"startPoint"];
    start.fromValue = [NSValue valueWithCGPoint:CGPointMake(-1.0, 0.22)];
    start.toValue = [NSValue valueWithCGPoint:CGPointMake(1.0, 0.22)];

    CABasicAnimation *end = [CABasicAnimation animationWithKeyPath:@"endPoint"];
    end.fromValue = [NSValue valueWithCGPoint:CGPointMake(0.0, 0.78)];
    end.toValue = [NSValue valueWithCGPoint:CGPointMake(2.0, 0.78)];

    CAAnimationGroup *sweep = [CAAnimationGroup animation];
    sweep.animations = @[start, end];
    sweep.duration = 9.0;
    sweep.repeatCount = HUGE_VALF;
    sweep.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
    [sheen addAnimation:sweep forKey:@"taurus.chroma.artwork-sweep"];
}

%hook _TtC35CreativeWorkCommons_CoverArtTiltKit16CoverArtTiltView
- (void)layoutSubviews {
    %orig;
    SGUpdateChromaArtworkSheen((UIView *)self);
}
%end

%ctor {
    if (!SGNativeUI()) return;
    %init;
    SGRequireClasses(@[
        @"_TtC35CreativeWorkCommons_CoverArtTiltKit16CoverArtTiltView",
    ]);
}
