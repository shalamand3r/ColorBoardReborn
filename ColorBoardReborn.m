#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <CoreGraphics/CoreGraphics.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <math.h>

static const NSInteger kCBOverlayTag = 0x43423137; // 'CB17'

static UIColor *gCBColor = nil;
static BOOL gCBComputed = NO;
static BOOL gCBEnabled = NO;

static void cb_rgb_to_hsv(CGFloat r, CGFloat g, CGFloat b, CGFloat *h, CGFloat *s, CGFloat *v) {
    CGFloat maxC = fmax(r, fmax(g, b));
    CGFloat minC = fmin(r, fmin(g, b));
    CGFloat delta = maxC - minC;
    *v = maxC;
    *s = (maxC > 0.0001) ? (delta / maxC) : 0.0;
    if (delta < 0.0001) {
        *h = 0.0;
    } else if (maxC == r) {
        *h = fmod((g - b) / delta, 6.0);
        if (*h < 0.0) *h += 6.0;
        *h /= 6.0;
    } else if (maxC == g) {
        *h = ((b - r) / delta + 2.0) / 6.0;
    } else {
        *h = ((r - g) / delta + 4.0) / 6.0;
    }
}

static UIImage *cb_current_app_icon(void) {
    NSString *bundleID = [NSBundle mainBundle].bundleIdentifier;
    if (!bundleID.length) return nil;

    SEL sel = NSSelectorFromString(@"_applicationIconImageForBundleIdentifier:format:scale:");
    if ([UIImage respondsToSelector:sel]) {
        typedef UIImage *(*IconFn)(id, SEL, NSString *, int, CGFloat);
        IconFn fn = (IconFn)objc_msgSend;
        CGFloat scale = [UIScreen mainScreen].scale;
        UIImage *img = fn([UIImage class], sel, bundleID, 2, scale);
        if (img && img.CGImage) return img;
    }

    NSDictionary *info = [NSBundle mainBundle].infoDictionary;
    NSArray *files = info[@"CFBundleIcons"][@"CFBundlePrimaryIcon"][@"CFBundleIconFiles"];
    if (!files.count) files = info[@"CFBundleIconFiles"];
    if ([files isKindOfClass:[NSArray class]] && files.lastObject) {
        UIImage *img = [UIImage imageNamed:files.lastObject];
        if (img && img.CGImage) return img;
    }
    return nil;
}

static UIColor *cb_dominant_color(UIImage *image) {
    CGImageRef cgImage = image.CGImage;
    if (!cgImage) return nil;

    const size_t w = 32, h = 32;
    const size_t bytesPerRow = w * 4;
    uint8_t *pixels = (uint8_t *)calloc(w * h * 4, 1);
    if (!pixels) return nil;

    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx = CGBitmapContextCreate(pixels, w, h, 8, bytesPerRow, cs,
                                             kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
    CGColorSpaceRelease(cs);
    if (!ctx) {
        free(pixels);
        return nil;
    }

    CGContextDrawImage(ctx, CGRectMake(0, 0, w, h), cgImage);
    CGContextRelease(ctx);

    enum { kBins = 24 };
    double binWeight[kBins] = {0};
    double binR[kBins] = {0}, binG[kBins] = {0}, binB[kBins] = {0};
    double binCount[kBins] = {0};
    double allR = 0, allG = 0, allB = 0, allCount = 0;

    for (size_t i = 0; i < w * h; i++) {
        uint8_t a = pixels[i * 4 + 3];
        if (a < 180) continue;
        double af = a / 255.0;
        double r = fmin(1.0, (pixels[i * 4 + 0] / 255.0) / af);
        double g = fmin(1.0, (pixels[i * 4 + 1] / 255.0) / af);
        double b = fmin(1.0, (pixels[i * 4 + 2] / 255.0) / af);

        allR += r;
        allG += g;
        allB += b;
        allCount += 1.0;

        CGFloat hv, sv, vv;
        cb_rgb_to_hsv(r, g, b, &hv, &sv, &vv);
        // Skip near-black and all gray/white pixels: they have no real hue (it reads as 0, i.e. red).
        if (vv < 0.14 || sv < 0.15) continue;

        // Offset by half a bin so pure red sits mid-bin instead of splitting across the hue wrap.
        int bin = (int)(hv * kBins + 0.5) % kBins;
        double weight = 0.25 + sv * 1.5;
        binWeight[bin] += weight;
        binR[bin] += r * weight;
        binG[bin] += g * weight;
        binB[bin] += b * weight;
        binCount[bin] += 1.0;
    }
    free(pixels);

    int best = -1;
    double bestW = 0.0;
    double totalColorful = 0.0;
    for (int b = 0; b < kBins; b++) {
        totalColorful += binCount[b];
        if (binWeight[b] > bestW) {
            bestW = binWeight[b];
            best = b;
        }
    }

    CGFloat outR, outG, outB;
    if (best >= 0 && totalColorful >= 20.0 && bestW > 0.0) {
        outR = binR[best] / bestW;
        outG = binG[best] / bestW;
        outB = binB[best] / bestW;
    } else if (allCount > 0.0) {
        outR = allR / allCount;
        outG = allG / allCount;
        outB = allB / allCount;
    } else {
        return nil;
    }

    return [UIColor colorWithRed:outR green:outG blue:outB alpha:1.0];
}

static void cb_compute_palette_if_needed(void) {
    if (gCBComputed) return;
    gCBComputed = YES;

    UIImage *icon = cb_current_app_icon();
    UIColor *base = icon ? cb_dominant_color(icon) : nil;
    if (!base) return;

    CGFloat h = 0, s = 0, v = 0, a = 1;
    if (![base getHue:&h saturation:&s brightness:&v alpha:&a]) return;

    // Rich, slightly toned-down tint layered over dark frosted blur so keys stay legible and glassy.
    gCBColor = [UIColor colorWithHue:h
                          saturation:fmin(0.88, s * 0.92)
                          brightness:fmin(0.62, fmax(0.20, v * 0.72))
                               alpha:0.72];
}

static BOOL cb_is_in_keyboard(UIView *view) {
    Class kbClass = objc_getClass("UIKeyboard");
    Class implClass = objc_getClass("UIKeyboardImpl");
    Class hostClass = objc_getClass("UIInputSetHostView");
    Class dockClass = objc_getClass("UIKeyboardDockView");
    Class predClass = objc_getClass("TUIPredictionView");
    UIView *cur = view;
    for (int i = 0; cur && i < 12; i++) {
        if ((kbClass && [cur isKindOfClass:kbClass]) ||
            (implClass && [cur isKindOfClass:implClass]) ||
            (hostClass && [cur isKindOfClass:hostClass]) ||
            (dockClass && [cur isKindOfClass:dockClass]) ||
            (predClass && [cur isKindOfClass:predClass])) {
            return YES;
        }
        cur = cur.superview;
    }
    return NO;
}

static void cb_apply_backdrop_tint(UIView *view) {
    if (!view || !gCBColor) return;
    UIView *target = [view isKindOfClass:[UIVisualEffectView class]]
        ? ((UIVisualEffectView *)view).contentView
        : view;
    if (!target) return;

    UIView *overlay = [target viewWithTag:kCBOverlayTag];
    if (!overlay) {
        overlay = [[UIView alloc] initWithFrame:target.bounds];
        overlay.tag = kCBOverlayTag;
        overlay.userInteractionEnabled = NO;
        overlay.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        [target addSubview:overlay];
    } else {
        overlay.frame = target.bounds;
    }
    overlay.backgroundColor = gCBColor;
}

static void cb_clear_overlay(UIView *view) {
    if (!view) return;
    UIView *target = [view isKindOfClass:[UIVisualEffectView class]]
        ? ((UIVisualEffectView *)view).contentView
        : view;
    UIView *overlay = [target viewWithTag:kCBOverlayTag];
    if (overlay) [overlay removeFromSuperview];
}

// Keep UIKeyboard, dock, and prediction bar clear so the single backdrop tint spans seamlessly.
static void (*orig_kb_layoutSubviews)(id, SEL) = NULL;
static void hook_kb_layoutSubviews(UIView *self, SEL _cmd) {
    if (orig_kb_layoutSubviews) orig_kb_layoutSubviews(self, _cmd);
    if (!gCBEnabled) return;
    cb_compute_palette_if_needed();
    if (gCBColor) self.backgroundColor = [UIColor clearColor];
}

static void (*orig_dock_layoutSubviews)(id, SEL) = NULL;
static void hook_dock_layoutSubviews(UIView *self, SEL _cmd) {
    if (orig_dock_layoutSubviews) orig_dock_layoutSubviews(self, _cmd);
    if (!gCBEnabled) return;
    cb_compute_palette_if_needed();
    if (gCBColor) {
        self.backgroundColor = [UIColor clearColor];
        cb_clear_overlay(self);
    }
}

static void (*orig_pred_layoutSubviews)(id, SEL) = NULL;
static void hook_pred_layoutSubviews(UIView *self, SEL _cmd) {
    if (orig_pred_layoutSubviews) orig_pred_layoutSubviews(self, _cmd);
    if (!gCBEnabled) return;
    cb_compute_palette_if_needed();
    if (gCBColor) self.backgroundColor = [UIColor clearColor];
}

static void (*orig_backdrop_layoutSubviews)(id, SEL) = NULL;
static void hook_backdrop_layoutSubviews(UIView *self, SEL _cmd) {
    if (orig_backdrop_layoutSubviews) orig_backdrop_layoutSubviews(self, _cmd);
    if (!gCBEnabled || !cb_is_in_keyboard(self)) return;
    cb_compute_palette_if_needed();
    if (gCBColor) cb_apply_backdrop_tint(self);
}

static void (*orig_backdrop_transition)(id, SEL, NSInteger) = NULL;
static void hook_backdrop_transition(UIView *self, SEL _cmd, NSInteger style) {
    // Force dark frosted backdrop style (2030 = UIKeyboardBackdropStyleDark) for glassy keys.
    if (gCBEnabled && cb_is_in_keyboard(self)) {
        cb_compute_palette_if_needed();
        if (gCBColor) style = 2030;
    }
    if (orig_backdrop_transition) orig_backdrop_transition(self, _cmd, style);
    if (gCBEnabled && cb_is_in_keyboard(self) && gCBColor) {
        cb_apply_backdrop_tint(self);
    }
}

// Force Dark keyboard appearance so modifier keys render as translucent glass instead of flat grey.
static BOOL (*orig_rc_lightKeyboard)(id, SEL) = NULL;
static BOOL hook_rc_lightKeyboard(id self, SEL _cmd) {
    if (!gCBEnabled) return orig_rc_lightKeyboard ? orig_rc_lightKeyboard(self, _cmd) : YES;
    cb_compute_palette_if_needed();
    if (!gCBColor) return orig_rc_lightKeyboard ? orig_rc_lightKeyboard(self, _cmd) : YES;
    return NO;
}

static NSInteger (*orig_rc_backdropStyle)(id, SEL) = NULL;
static NSInteger hook_rc_backdropStyle(id self, SEL _cmd) {
    if (!gCBEnabled) return orig_rc_backdropStyle ? orig_rc_backdropStyle(self, _cmd) : 2020;
    cb_compute_palette_if_needed();
    if (!gCBColor) return orig_rc_backdropStyle ? orig_rc_backdropStyle(self, _cmd) : 2020;
    return 2030;
}

static UIKeyboardAppearance hook_dark_appearance(id self, SEL _cmd) {
    (void)self;
    (void)_cmd;
    return UIKeyboardAppearanceDark;
}

static id (*orig_toggle_init)(id, SEL, CGRect) = NULL;
static id hook_toggle_init(UIView *self, SEL _cmd, CGRect frame) {
    UIView *ret = orig_toggle_init ? orig_toggle_init(self, _cmd, frame) : self;
    if (ret && gCBEnabled) {
        cb_compute_palette_if_needed();
        if (gCBColor) ret.backgroundColor = [UIColor clearColor];
    }
    return ret;
}

static void cb_hook(const char *clsName, const char *selName, IMP newIMP, IMP *origOut) {
    Class cls = objc_getClass(clsName);
    if (!cls) return;
    Method m = class_getInstanceMethod(cls, sel_registerName(selName));
    if (!m) return;
    IMP old = method_getImplementation(m);
    if (origOut) *origOut = old;
    // If the method is only inherited, override it on this class so the parent class stays untouched.
    if (!class_addMethod(cls, method_getName(m), newIMP, method_getTypeEncoding(m))) {
        method_setImplementation(m, newIMP);
    }
}

__attribute__((constructor))
static void colorboard_reborn_init(void) {
    NSBundle *main = [NSBundle mainBundle];
    NSString *bid = main.bundleIdentifier;
    if (!bid.length || ![main.bundlePath hasSuffix:@".app"]) return;
    if ([bid isEqualToString:@"com.apple.springboard"]) return;

    gCBEnabled = YES;
    cb_hook("UIKeyboard", "layoutSubviews", (IMP)hook_kb_layoutSubviews, (IMP *)&orig_kb_layoutSubviews);
    cb_hook("UIKeyboardDockView", "layoutSubviews", (IMP)hook_dock_layoutSubviews, (IMP *)&orig_dock_layoutSubviews);
    cb_hook("TUIPredictionView", "layoutSubviews", (IMP)hook_pred_layoutSubviews, (IMP *)&orig_pred_layoutSubviews);
    cb_hook("UIKBBackdropView", "layoutSubviews", (IMP)hook_backdrop_layoutSubviews, (IMP *)&orig_backdrop_layoutSubviews);
    cb_hook("UIKBBackdropView", "transitionToStyle:", (IMP)hook_backdrop_transition, (IMP *)&orig_backdrop_transition);
    cb_hook("UIKBRenderConfig", "lightKeyboard", (IMP)hook_rc_lightKeyboard, (IMP *)&orig_rc_lightKeyboard);
    cb_hook("UIKBRenderConfig", "backdropStyle", (IMP)hook_rc_backdropStyle, (IMP *)&orig_rc_backdropStyle);
    cb_hook("UITextInputTraits", "keyboardAppearance", (IMP)hook_dark_appearance, NULL);
    cb_hook("UITextField", "keyboardAppearance", (IMP)hook_dark_appearance, NULL);
    cb_hook("UITextView", "keyboardAppearance", (IMP)hook_dark_appearance, NULL);
    cb_hook("UIKeyboardCandidateToggleButton", "initWithFrame:", (IMP)hook_toggle_init, (IMP *)&orig_toggle_init);
}
