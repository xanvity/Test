#import "Core/SGCore.h"
#import "Redesigned/Kit/SGRKit.h"
#import "Home.h"

static char kParallaxImageKey, kParallaxBaseTransformKey;
static NSHashTable<UIView *> *parallaxCards(void) {
    static NSHashTable<UIView *> *cards;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ cards = [NSHashTable weakObjectsHashTable]; });
    return cards;
}

static UIImageView *coverImageView(UIView *card) {
    UIView *holder = SGRFindByIdentifier(card, @"Encore.ImageView", &kImageKey);
    for (UIView *sub in holder.subviews) {
        if ([sub isKindOfClass:UIImageView.class]) return (UIImageView *)sub;
    }
    return nil;
}

static void registerParallaxCard(UIView *card, UIView *holder, UIImageView *image) {
    if (!card || !holder || !image) return;
    if (!objc_getAssociatedObject(image, &kParallaxBaseTransformKey)) {
        objc_setAssociatedObject(image, &kParallaxBaseTransformKey,
                                 [NSValue valueWithCGAffineTransform:image.transform], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    objc_setAssociatedObject(card, &kParallaxImageKey, image, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (!holder.layer.masksToBounds) holder.layer.masksToBounds = YES;
    [parallaxCards() addObject:card];
}

// The image moves a few points against the feed's scroll direction, while the card itself stays put.
// A tiny overscan prevents the image edges showing through the clipped cover.
void SGRHomeArtworkDidScroll(UIScrollView *scrollView) {
    if (!scrollView || (!scrollView.isTracking && !scrollView.isDecelerating) ||
        scrollView.bounds.size.height <= 0 ||
        scrollView.contentSize.height <= scrollView.bounds.size.height + 32 ||
        scrollView.contentSize.width > scrollView.bounds.size.width * 1.5) return;
    BOOL reduceMotion = UIAccessibilityIsReduceMotionEnabled();

    BOOL isHome = NO;
    for (UIResponder *responder = scrollView; responder; responder = responder.nextResponder) {
        if ([NSStringFromClass(responder.class) isEqualToString:@"_TtC19Home_FunkisPageImpl20FunkisViewController"]) {
            isHome = YES;
            break;
        }
    }
    if (!isHome) return;

    CGFloat midpoint = CGRectGetMidY(scrollView.bounds);
    CGFloat halfHeight = MAX(1, scrollView.bounds.size.height / 2);
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    for (UIView *card in parallaxCards()) {
        if (!card || !card.window || ![card isDescendantOfView:scrollView]) continue;
        UIImageView *image = objc_getAssociatedObject(card, &kParallaxImageKey);
        NSValue *saved = image ? objc_getAssociatedObject(image, &kParallaxBaseTransformKey) : nil;
        if (!image || !saved || !image.image.CGImage) continue;

        CGRect frame = [card convertRect:card.bounds toView:scrollView];
        CGFloat position = (CGRectGetMidY(frame) - midpoint) / halfHeight;
        CGAffineTransform base = saved.CGAffineTransformValue;
        CGAffineTransform transform = base;
        if (!reduceMotion) {
            CGFloat visibility = MIN(1, MAX(-1, position));
            CGFloat offset = -visibility * 5.0;
            transform = CGAffineTransformScale(base, 1.045, 1.045);
            transform = CGAffineTransformTranslate(transform, 0, offset);
        }
        if (!CGAffineTransformEqualToTransform(image.transform, transform)) image.transform = transform;
    }
    [CATransaction commit];
}

// Below this a card's picture is a glyph or a placeholder, not a cover.
static const CGFloat kCoverMinWidth = 80;

static char kImageKey, kRetryKey;

BOOL SGRHomeGlassStyle(void) {
    static BOOL glass;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ glass = SGRedesignedUI() && SGFlag(SGRKeyHomeGlass, YES); });
    return glass;
}

SGModRow *SGRHomeStyleRow(void) {
    return SGWithSymbol(SGSwitchRow(@"Home page", @"Glass playlists and a gradient. Set the first shelf size separately.", SGRKeyHomeGlass), @"house");
}

static void roundCorners(UIView *view, CGFloat radius) {
    CALayer *layer = view.layer;
    if (layer.cornerRadius != radius) layer.cornerRadius = radius;
    if (layer.cornerCurve != kCACornerCurveContinuous) layer.cornerCurve = kCACornerCurveContinuous;
}

static char kBackingKey, kCardArtworkKey, kCardGlowKey;

// Top picks' cards sit on a translucent glass card as a whole: the cover at its top, Spotify's text below.
static const CGFloat kCardRadius = 26;

// The lower edge of the cover softly lights the glass beneath the card's text.
// Palette extraction is cached by SGRPalette and only requested when this card's image changes.
static void tintCardBacking(UIView *card, UIView *back) {
    UIView *holder = SGRFindByIdentifier(card, @"Encore.ImageView", &kImageKey);
    UIImage *image = nil;
    for (UIView *sub in holder.subviews) {
        if ([sub isKindOfClass:UIImageView.class]) { image = ((UIImageView *)sub).image; break; }
    }
    CAGradientLayer *glow = objc_getAssociatedObject(back, &kCardGlowKey);
    if (!image.CGImage) {
        objc_setAssociatedObject(card, &kCardArtworkKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        if (glow) glow.colors = @[(id)[UIColor colorWithWhite:1 alpha:0].CGColor, (id)[UIColor colorWithWhite:1 alpha:0].CGColor];
        return;
    }
    UIView *content = [back isKindOfClass:UIVisualEffectView.class] ? ((UIVisualEffectView *)back).contentView : back;
    if (!glow) {
        glow = [CAGradientLayer layer];
        glow.type = kCAGradientLayerRadial;
        glow.startPoint = CGPointMake(0.50, 0.42);
        glow.endPoint = CGPointMake(0.96, 1.0);
        glow.locations = @[@0, @1];
        glow.colors = @[(id)[UIColor colorWithWhite:1 alpha:0].CGColor, (id)[UIColor colorWithWhite:1 alpha:0].CGColor];
        [content.layer insertSublayer:glow atIndex:0];
        objc_setAssociatedObject(back, &kCardGlowKey, glow, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (!CGRectEqualToRect(glow.frame, content.bounds)) glow.frame = content.bounds;

    if (objc_getAssociatedObject(card, &kCardArtworkKey) == image) return;
    objc_setAssociatedObject(card, &kCardArtworkKey, image, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    __weak UIView *weakCard = card;
    __weak UIView *weakBack = back;
    [SGRPalette paletteForImage:image request:(SGRPaletteRequest){0} completion:^(SGRPalette *palette) {
        UIView *strongCard = weakCard;
        UIView *strongBack = weakBack;
        if (!strongCard || !strongBack || objc_getAssociatedObject(strongCard, &kCardArtworkKey) != image ||
            objc_getAssociatedObject(strongCard, &kBackingKey) != strongBack || !palette.edgeColor) return;
        CAGradientLayer *layer = objc_getAssociatedObject(strongBack, &kCardGlowKey);
        if (!layer) return;
        UIColor *edge = [palette.edgeColor colorWithAlphaComponent:0.30];
        NSArray *colors = @[(id)edge.CGColor, (id)[edge colorWithAlphaComponent:0].CGColor];
        if (SGRReduceMotion() || !strongBack.window) {
            layer.colors = colors;
            return;
        }
        NSArray *from = layer.presentationLayer ? ((CAGradientLayer *)layer.presentationLayer).colors : layer.colors;
        CABasicAnimation *change = [CABasicAnimation animationWithKeyPath:@"colors"];
        change.fromValue = from;
        change.toValue = colors;
        change.duration = SGRCrossfade;
        change.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
        layer.colors = colors;
        [layer addAnimation:change forKey:@"sgr.homeCardArtworkGlow"];
    }];
}

static void backing(UIView *card, BOOL large) {
    UIView *back = objc_getAssociatedObject(card, &kBackingKey);
    if (!large) { back.hidden = YES; return; }

    // Use the shared system material instead of a flat translucent UIView. Spotify's card remains
    // the interactive control; this view is only its non-interactive visual backing.
    back = SGRGlassRoundedInside(card, &kBackingKey, card.bounds.size, kCardRadius, NO);
    back.layer.borderWidth = 1.0 / MAX(1, UIScreen.mainScreen.scale);
    back.layer.borderColor = SGRHairline().CGColor;
    back.layer.cornerCurve = kCACornerCurveContinuous;
    tintCardBacking(card, back);
}

// A large card's text sits a little in from the glass card's edges, rather than on them.
static const CGFloat kTextInset = 10;

static void centerText(UIView *card, UIView *holder, BOOL large) {
    SGForEachView(card, ^(UIView *v) {
        if (![v isKindOfClass:UILabel.class] || [v isDescendantOfView:holder]) return;
        CGFloat shift = large ? kTextInset : 0;
        if (v.transform.tx == shift) return;
        v.transform = CGAffineTransformMakeTranslation(shift, 0);
    });
}

static void roundCover(UIView *card) {
    UIView *holder = SGRFindByIdentifier(card, @"Encore.ImageView", &kImageKey);
    if (holder.bounds.size.width < kCoverMinWidth) return;
    BOOL glass = SGRHomeGlassStyle();
    BOOL large = glass && SGRHomeShelfIsLarge(card);
    if (glass) backing(card, large);
    if (glass) centerText(card, holder, large);
    UIImageView *cover = nil;
    for (UIView *sub in holder.subviews) {
        if (![sub isKindOfClass:UIImageView.class]) continue;
        cover = (UIImageView *)sub;
        roundCorners(sub, large ? kCardRadius : SGRRadiusCover);
        CACornerMask corners = large ? (kCALayerMinXMinYCorner | kCALayerMaxXMinYCorner) : (kCALayerMinXMinYCorner | kCALayerMaxXMinYCorner | kCALayerMinXMaxYCorner | kCALayerMaxXMaxYCorner);
        if (sub.layer.maskedCorners != corners) sub.layer.maskedCorners = corners;
        if (!sub.layer.masksToBounds) sub.layer.masksToBounds = YES;
    }
    registerParallaxCard(card, holder, cover);
}

static void calmDJ(UIView *card) {
    for (UIView *sub in card.subviews) {
        NSString *name = NSStringFromClass(sub.class);
        if (![name containsString:@"TranscriptView"] && ![name containsString:@"BetaBadge"]) continue;
        if (sub.alpha != 0) sub.alpha = 0;
        sub.accessibilityElementsHidden = YES;
        SGForEachView(sub, ^(UIView *v) {
            if ([v isKindOfClass:UILabel.class]) SGRSuppress(v);
        });
    }
}

static void style(UIView *button) {
    NSString *identifier = button.accessibilityIdentifier;
    if ([identifier isEqualToString:@"Shortcut.Card.Home"]) {
        CGFloat pill = SGRHomeGlassStyle() ? MIN(18, button.bounds.size.height / 2) : SGRRadiusCover;
        roundCorners(button, pill);
        if (button.superview.layer.cornerRadius > 0) roundCorners(button.superview, pill);
        SGRHomeStyleTile(button);
        // The first pass can come before the tile has its size: lay it out once more a moment later.
        if (SGRHomeGlassStyle() && !objc_getAssociatedObject(button, &kRetryKey)) {
            objc_setAssociatedObject(button, &kRetryKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            __weak UIView *weak = button;
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.4 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ [weak setNeedsLayout]; });
        }
        return;
    }
    if ([identifier isEqualToString:@"Components.UI.HomeCard"]) {
        roundCover(button);
        return;
    }
    static Class dj;
    if (!dj) dj = NSClassFromString(@"_TtC30Discovery_MediumDensityCardKit9DJMDCView");
    if (dj && [button.superview isKindOfClass:dj]) {
        roundCorners(button, SGRRadiusCard);
        calmDJ(button);
        static dispatch_once_t once;
        dispatch_once(&once, ^{ SGLog(@"redesign home: DJ card at the card radius, transcript gone"); });
    }
}

%hook _TtC19LegacyUI_ECMCoreKit31InteractableLayoutBackingButton
- (void)layoutSubviews {
    %orig;
    CFTimeInterval began = SGRHomeProbeBegin();
    style((UIView *)self);
    SGRHomeProbeEnd(SGRHomeProbeCards, began);
}
%end

%ctor {
    if (!SGRedesignedUI()) return;
    %init;
    SGRequireClasses(@[
        @"_TtC19LegacyUI_ECMCoreKit31InteractableLayoutBackingButton",
        @"_TtC30Discovery_MediumDensityCardKit9DJMDCView",
    ]);
}
