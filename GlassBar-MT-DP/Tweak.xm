// ============================================================
//  GlassBar — 美团 / 大众点评 底部标签栏玻璃质感插件
//
//  功能思路参考 FishGlass-Native.dylib（闲鱼版），代码为独立重写。
//  仅做外观美化：毛玻璃、圆角、内缩、隐藏文字、隐藏/排序 Tab。
//
//  与原版的差异：
//   1. 不写死应用内部类名，运行时动态探测标签栏类（isKindOfClass
//      UITabBar 优先，失败时按类名关键词启发式匹配）；
//   2. 不含"卖闲置"中心按钮逻辑（美团/点评没有该 Tab），
//      相关功能以"隐藏/排序 Tab"替代；
//   3. 不注入应用自身的设置页（v1 只保留长按标签栏呼出面板）；
//   4. 不依赖 Substrate 的 hook API，全部用手工 method swizzle，
//      因此本 dylib 既可用于越狱注入，也可嵌入重签 IPA 的
//      Frameworks 目录（与原版相同的部署方式）。
// ============================================================

#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import "GlassSettings.h"

#ifndef GB_DEBUG_LOG
#define GB_DEBUG_LOG 0
#endif

#define GBLog(fmt, ...) do { if (GB_DEBUG_LOG) NSLog(@"[GlassBar] " fmt, ##__VA_ARGS__); } while (0)

// ---------------- 偏好键 ----------------
NSString * const kGBNoteChanged  = @"com.example.glassbar.changed";
NSString * const kPrefEnabled    = @"gb_enabled";
NSString * const kPrefStyle      = @"gb_style";
NSString * const kPrefRadius     = @"gb_radius";
NSString * const kPrefInset      = @"gb_inset";
NSString * const kPrefHideTitle  = @"gb_hide_title";
NSString * const kPrefDimBg      = @"gb_dim_bg";
NSString * const kPrefHiddenTabs = @"gb_hidden_tabs";
NSString * const kPrefOrder      = @"gb_order";

// ---------------- 适配提示（按需修改）----------------
// 若自动识别不到标签栏，在这里补充疑似标签栏类的类名关键词（小写）。
// 示例：static NSString * const kGBExtraBarHints[] = { @"bottomnav", @"mt_tabbar", nil };
static NSString * const kGBExtraBarHints[] = { nil };

// 若 Tab 项视图（按钮）没有被识别（表现为"Tab 管理"列表为空），
// 在这里补充疑似 Tab 项类的类名关键词（小写）。
// 示例：static NSString * const kGBExtraItemHints[] = { @"tabitem", nil };
static NSString * const kGBExtraItemHints[] = { nil };

// ---------------- 偏好读取 ----------------
static NSUserDefaults *GBDefaults(void) {
    return [NSUserDefaults standardUserDefaults];
}

static BOOL GBEnabled(void) {
    return [GBDefaults() boolForKey:kPrefEnabled];
}

static NSInteger GBStyleIdx(void) {
    if ([GBDefaults() objectForKey:kPrefStyle] == nil) return 1; // 默认"薄"
    NSInteger v = [GBDefaults() integerForKey:kPrefStyle];
    return MAX(0, MIN(4, v)); // 0-3 毛玻璃样式，4 纯渐变
}

static CGFloat GBRadius(void) {
    CGFloat v = [GBDefaults() doubleForKey:kPrefRadius];
    return MAX(0, MIN(28, v));
}

static CGFloat GBInset(void) {
    CGFloat v = [GBDefaults() doubleForKey:kPrefInset];
    return MAX(0, MIN(32, v));
}

static BOOL GBHideTitle(void) {
    return [GBDefaults() boolForKey:kPrefHideTitle];
}

static BOOL GBDimBg(void) {
    if ([GBDefaults() objectForKey:kPrefDimBg] == nil) return YES; // 默认开启
    return [GBDefaults() boolForKey:kPrefDimBg];
}

static NSSet<NSString *> *GBHiddenTitles(void) {
    return [NSSet setWithArray:[GBDefaults() arrayForKey:kPrefHiddenTabs] ?: @[]];
}

static NSArray<NSString *> *GBOrderTitles(void) {
    return [GBDefaults() arrayForKey:kPrefOrder] ?: @[];
}

void GBPostChanged(void) {
    [[NSNotificationCenter defaultCenter] postNotificationName:kGBNoteChanged object:nil];
}

// ---------------- 关联对象 key ----------------
static const void *kGBGlassViewKey   = &kGBGlassViewKey;
static const void *kGBLPKey          = &kGBLPKey;
static const void *kGBItemViewsKey   = &kGBItemViewsKey;
static const void *kGBBgViewsKey     = &kGBBgViewsKey;
static const void *kGBOrigBGKey      = &kGBOrigBGKey;
static const void *kGBOrigShadowKey  = &kGBOrigShadowKey;
static const void *kGBSigKey         = &kGBSigKey;

// ---------------- 玻璃视图 ----------------
@interface GBGlassView : UIView
@property (nonatomic) NSInteger styleIdx;
@property (nonatomic) CGFloat cornerRadius;
@property (nonatomic, strong) UIVisualEffectView *effectView;
@property (nonatomic, strong) CAGradientLayer *sheen;
- (void)gb_sync;
@end

@implementation GBGlassView

- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.userInteractionEnabled = NO;
        self.clipsToBounds = YES;
        self.layer.masksToBounds = YES;
        self.layer.cornerCurve = kCACornerCurveContinuous;
        self.backgroundColor = [UIColor clearColor];

        _styleIdx = 1;
        _cornerRadius = 18;

        _effectView = [[UIVisualEffectView alloc] initWithEffect:
                       [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemThinMaterial]];
        _effectView.userInteractionEnabled = NO;
        [self addSubview:_effectView];

        _sheen = [CAGradientLayer layer];
        _sheen.startPoint = CGPointMake(0, 0);
        _sheen.endPoint = CGPointMake(1, 1);
        _sheen.locations = @[ @0.0, @1.0 ];
        [self.layer addSublayer:_sheen];

        [self gb_sync];
    }
    return self;
}

- (void)gb_sync {
    self.layer.cornerRadius = self.cornerRadius;

    static const UIBlurEffectStyle styles[] = {
        UIBlurEffectStyleSystemUltraThinMaterial, // 0 超薄
        UIBlurEffectStyleSystemThinMaterial,      // 1 薄（默认）
        UIBlurEffectStyleSystemMaterial,          // 2 标准
        UIBlurEffectStyleSystemChromeMaterial,    // 3 镀铬
    };

    if (self.styleIdx >= 0 && self.styleIdx < 4) {
        self.effectView.hidden = NO;
        self.effectView.effect = [UIBlurEffect effectWithStyle:styles[self.styleIdx]];
    } else {
        // 样式 4：纯渐变底（无模糊）
        self.effectView.hidden = YES;
        self.backgroundColor = [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *tc) {
            return (tc.userInterfaceStyle == UIUserInterfaceStyleDark)
                ? [UIColor colorWithWhite:1.0 alpha:0.08]
                : [UIColor colorWithWhite:0.0 alpha:0.30];
        }];
    }

    // 高光渐变：样式 1 和 4 更明显
    CGFloat topAlpha = (self.styleIdx == 1 || self.styleIdx == 4) ? 0.22 : 0.10;
    self.sheen.colors = @[
        (id)[UIColor colorWithWhite:1.0 alpha:topAlpha].CGColor,
        (id)[UIColor colorWithWhite:1.0 alpha:0.0].CGColor,
    ];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    self.effectView.frame = self.bounds;
    self.sheen.frame = self.bounds;
}

@end

// ---------------- 窗口 / 视图遍历 ----------------
static NSArray<UIWindow *> *GBAllWindows(void) {
    NSMutableArray<UIWindow *> *arr = [NSMutableArray array];
    if (@available(iOS 13.0, *)) {
        for (UIScene *scene in [UIApplication sharedApplication].connectedScenes) {
            if ([scene isKindOfClass:[UIWindowScene class]]) {
                [arr addObjectsFromArray:((UIWindowScene *)scene).windows];
            }
        }
    }
    if (arr.count == 0) {
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
        UIWindow *kw = [UIApplication sharedApplication].keyWindow;
#pragma clang diagnostic pop
        if (kw) [arr addObject:kw];
    }
    return arr;
}

static void GBWalkViews(UIView *root, void (^block)(UIView *v)) {
    if (!root) return;
    for (UIView *sub in root.subviews) {
        block(sub);
        GBWalkViews(sub, block);
    }
}

// ---------------- 标签栏 / Tab 项识别 ----------------
static BOOL GBNameContainsHints(NSString *className, NSString * const *hints) {
    if (!className.length) return NO;
    NSString *cn = className.lowercaseString;
    for (NSInteger i = 0; hints[i]; i++) {
        if ([cn containsString:hints[i]]) return YES;
    }
    return NO;
}

// 疑似"背景层"的子视图：压暗后玻璃效果才能透出来
static BOOL GBViewLooksLikeBackground(UIView *v) {
    NSString *cn = NSStringFromClass([v class]).lowercaseString;
    return [cn containsString:@"background"] || [cn containsString:@"bgimage"] ||
           [cn containsString:@"blureffect"] || [cn containsString:@"shadow"];
}

// 疑似"Tab 项按钮"的子视图
static BOOL GBViewLooksLikeItem(UIView *v, UIView *bar) {
    if (v == objc_getAssociatedObject(bar, kGBGlassViewKey)) return NO;

    NSString *cn = NSStringFromClass([v class]);
    if ([cn rangeOfString:@"TabBarButton"].location != NSNotFound) return YES;
    if (GBNameContainsHints(cn, kGBExtraItemHints)) return YES;

    // 兜底：内部含有非空 UILabel 的直接子视图，通常就是 Tab 项容器
    for (UIView *sub in v.subviews) {
        if ([sub isKindOfClass:[UILabel class]] && ((UILabel *)sub).text.length) return YES;
    }
    return NO;
}

static BOOL GBViewLooksLikeBar(UIView *v) {
    if ([v isKindOfClass:[UITabBar class]]) return YES;
    NSString *cn = NSStringFromClass([v class]);
    if (GBNameContainsHints(cn, kGBExtraBarHints)) return YES;

    // 启发式：包含 >= 3 个疑似 Tab 项的子视图
    NSInteger count = 0;
    for (UIView *sub in v.subviews) {
        if (GBViewLooksLikeItem(sub, v)) count++;
    }
    return count >= 3;
}

static NSArray<UIView *> *GBFindTabBars(void) {
    NSMutableArray<UIView *> *out = [NSMutableArray array];

    // 第一轮：严格匹配 UITabBar 子类
    for (UIWindow *w in GBAllWindows()) {
        GBWalkViews(w, ^(UIView *v) {
            if ([v isKindOfClass:[UITabBar class]] && ![out containsObject:v]) {
                [out addObject:v];
            }
        });
    }
    // 第二轮：启发式匹配（自定义标签栏类）
    if (out.count == 0) {
        for (UIWindow *w in GBAllWindows()) {
            GBWalkViews(w, ^(UIView *v) {
                if (GBViewLooksLikeBar(v) && ![out containsObject:v]) {
                    [out addObject:v];
                }
            });
        }
    }
    return out;
}

// 递归收集视图内的 UILabel
static void GBEnumerateLabels(UIView *v, void (^block)(UILabel *label)) {
    if ([v isKindOfClass:[UILabel class]]) {
        block((UILabel *)v);
        return;
    }
    for (UIView *sub in v.subviews) GBEnumerateLabels(sub, block);
}

// 取 Tab 项视图的标题（第一个非空 UILabel 的文本）
static NSString *GBTitleOfItemView(UIView *v) {
    __block NSString *found = nil;
    GBEnumerateLabels(v, ^(UILabel *label) {
        if (!found && label.text.length) found = label.text;
    });
    return found;
}

NSArray<NSString *> *GBTabTitles(UITabBar *bar) {
    NSMutableArray<NSString *> *out = [NSMutableArray array];
    NSMutableSet<NSString *> *seen = [NSMutableSet set];

    if ([bar respondsToSelector:@selector(items)]) {
        for (UITabBarItem *item in bar.items) {
            NSString *t = item.title ?: @"";
            if (t.length && ![seen containsObject:t]) {
                [out addObject:t];
                [seen addObject:t];
            }
        }
    }
    for (UIView *v in bar.subviews) {
        if (GBViewLooksLikeItem(v, bar)) {
            NSString *t = GBTitleOfItemView(v);
            if (t.length && ![seen containsObject:t]) {
                [out addObject:t];
                [seen addObject:t];
            }
        }
    }
    return out;
}

// ---------------- 布局钩子 ----------------
static IMP gOrigBarLayout = NULL;
static Class gHookedBarCls = NULL;
static BOOL gApplying = NO;

// 恢复上一轮施加的隐藏（在原始 layoutSubviews 之前调用，
// 让 App 自己的布局始终基于完整的一组按钮计算）
static void GBRestoreItemViews(UIView *bar) {
    NSHashTable<UIView *> *items = objc_getAssociatedObject(bar, kGBItemViewsKey);
    for (UIView *v in items) {
        v.hidden = NO;
        GBEnumerateLabels(v, ^(UILabel *label) {
            // 角标（小红点数字）不随"隐藏文字"处理
            NSString *scn = NSStringFromClass([label.superview class]);
            if ([scn rangeOfString:@"Badge"].location != NSNotFound) return;
            label.hidden = NO;
        });
    }
}

// 关闭效果时彻底还原
static void GBUndoEffects(UIView *bar) {
    GBGlassView *glass = objc_getAssociatedObject(bar, kGBGlassViewKey);
    if (glass) {
        [glass removeFromSuperview];
        objc_setAssociatedObject(bar, kGBGlassViewKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }

    NSMutableDictionary<UIView *, NSNumber *> *bg = objc_getAssociatedObject(bar, kGBBgViewsKey);
    if (bg) {
        for (UIView *v in bg) v.alpha = bg[v].floatValue;
        objc_setAssociatedObject(bar, kGBBgViewsKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }

    if ([bar respondsToSelector:@selector(setBackgroundImage:)]) {
        UIImage *obg = objc_getAssociatedObject(bar, kGBOrigBGKey);
        if (obg) {
            [bar performSelector:@selector(setBackgroundImage:) withObject:obg];
            objc_setAssociatedObject(bar, kGBOrigBGKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        UIImage *osh = objc_getAssociatedObject(bar, kGBOrigShadowKey);
        if (osh) {
            [bar performSelector:@selector(setShadowImage:) withObject:osh];
            objc_setAssociatedObject(bar, kGBOrigShadowKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
    }

    objc_setAssociatedObject(bar, kGBSigKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

// 每次布局都执行：压暗疑似背景子视图（视图可能被 App 重建）
static void GBDimPass(UIView *bar) {
    GBGlassView *glass = objc_getAssociatedObject(bar, kGBGlassViewKey);
    NSMutableDictionary<UIView *, NSNumber *> *bg = objc_getAssociatedObject(bar, kGBBgViewsKey);
    if (!bg) bg = [NSMutableDictionary dictionary];
    for (UIView *v in bar.subviews) {
        if (v == glass) continue;
        if (GBViewLooksLikeBackground(v)) {
            if (!bg[(id)v]) bg[(id)v] = @(v.alpha);
            v.alpha = 0;
        }
    }
    objc_setAssociatedObject(bar, kGBBgViewsKey, bg, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

// 当前状态签名：状态未变时跳过重应用，避免无效工作与布局抖动
static NSString *GBBarSignature(UIView *bar) {
    NSMutableString *s = [NSMutableString string];
    [s appendFormat:@"%.1fx%.1f|%d|%ld|%.1f|%.1f|%d|%d|",
     bar.bounds.size.width, bar.bounds.size.height,
     GBEnabled(), (long)GBStyleIdx(), GBRadius(), GBInset(),
     GBHideTitle(), GBDimBg()];
    NSArray<NSString *> *hidden = [GBHiddenTitles() allObjects];
    hidden = [hidden sortedArrayUsingSelector:@selector(compare:)];
    [s appendString:[hidden componentsJoinedByString:@","]];
    [s appendString:@"|"];
    [s appendString:[GBOrderTitles() componentsJoinedByString:@","]];
    return s;
}

// 应用玻璃效果与 Tab 隐藏/排序（重排使用本帧收集的 item 视图）
static void GBApplyBar(UIView *bar, NSArray<UIView *> *itemViews) {
    NSString *sig = GBBarSignature(bar);
    if ([sig isEqualToString:objc_getAssociatedObject(bar, kGBSigKey)]) return;
    objc_setAssociatedObject(bar, kGBSigKey, sig, OBJC_ASSOCIATION_RETAIN_NONATOMIC);

    // 1. 玻璃层（插入到最底层，位于所有按钮之下）
    GBGlassView *glass = objc_getAssociatedObject(bar, kGBGlassViewKey);
    if (!glass) {
        glass = [[GBGlassView alloc] initWithFrame:bar.bounds];
        [bar insertSubview:glass atIndex:0];
        objc_setAssociatedObject(bar, kGBGlassViewKey, glass, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        GBLog(@"inserted glass view into %@", NSStringFromClass([bar class]));
    }
    glass.styleIdx = GBStyleIdx();
    glass.cornerRadius = GBRadius();
    [glass gb_sync];

    CGFloat inset = GBInset();
    glass.frame = CGRectMake(inset, 0,
                             MAX(bar.bounds.size.width - inset * 2, 0),
                             bar.bounds.size.height);
    if (glass.superview != bar) [bar insertSubview:glass atIndex:0];

    // 2. 系统标签栏背景透明化（记录原值以便还原）
    if ([bar isKindOfClass:[UITabBar class]]) {
        UITabBar *tb = (UITabBar *)bar;
        if (!objc_getAssociatedObject(bar, kGBOrigBGKey)) {
            objc_setAssociatedObject(bar, kGBOrigBGKey, tb.backgroundImage,
                                     OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            objc_setAssociatedObject(bar, kGBOrigShadowKey, tb.shadowImage,
                                     OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        tb.translucent = YES;
        [tb setBackgroundImage:[UIImage new]];
        [tb setShadowImage:[UIImage new]];
    }

    // 3. 更新 item 视图登记（用于下次布局前的还原）
    NSHashTable<UIView *> *weakItems = [NSHashTable weakObjectsHashTable];
    for (UIView *v in itemViews) [weakItems addObject:v];
    objc_setAssociatedObject(bar, kGBItemViewsKey, weakItems, OBJC_ASSOCIATION_RETAIN_NONATOMIC);

    // 4. 隐藏 / 排序
    NSSet<NSString *> *hidden = GBHiddenTitles();
    NSArray<NSString *> *order = GBOrderTitles();

    NSMutableArray<UIView *> *visible = [NSMutableArray array];
    for (UIView *v in itemViews) {
        NSString *t = GBTitleOfItemView(v) ?: @"";
        BOOL hide = t.length > 0 && [hidden containsObject:t];
        if (!hide) [visible addObject:v];
    }

    [visible sortUsingComparator:^NSComparisonResult(UIView *a, UIView *b) {
        NSString *ta = GBTitleOfItemView(a) ?: @"";
        NSString *tb = GBTitleOfItemView(b) ?: @"";
        NSInteger ia = [order indexOfObject:ta];
        NSInteger ib = [order indexOfObject:tb];
        if (ia == NSNotFound) ia = NSIntegerMax;
        if (ib == NSNotFound) ib = NSIntegerMax;
        if (ia != ib) return ia < ib ? NSOrderedAscending : NSOrderedDescending;
        return [@(a.frame.origin.x) compare:@(b.frame.origin.x)];
    }];

    for (UIView *v in itemViews) {
        NSString *t = GBTitleOfItemView(v) ?: @"";
        v.hidden = (t.length > 0 && [hidden containsObject:t]);

        if (GBHideTitle()) {
            GBEnumerateLabels(v, ^(UILabel *label) {
                NSString *scn = NSStringFromClass([label.superview class]);
                if ([scn rangeOfString:@"Badge"].location != NSNotFound) return;
                label.hidden = YES;
            });
        }
    }

    // 重排可见项（视觉排序，不改变实际选中行为）
    CGFloat W = bar.bounds.size.width;
    NSUInteger n = visible.count;
    for (NSUInteger i = 0; i < n; i++) {
        UIView *v = visible[i];
        CGRect f = v.frame;
        f.origin.x = W * ((CGFloat)i + 0.5) / (CGFloat)n - f.size.width / 2;
        v.frame = f;
    }
}

static void gb_bar_layoutSubviews(id self, SEL _cmd) {
    if (gOrigBarLayout) ((void (*)(id, SEL))gOrigBarLayout)(self, _cmd);

    if (!gHookedBarCls || ![self isKindOfClass:gHookedBarCls]) return;
    if (gApplying) return;
    gApplying = YES;

    UIView *bar = (UIView *)self;

    // 还原上一轮的隐藏，让 App 自己的布局基于完整按钮集合计算
    GBRestoreItemViews(bar);

    if (!GBEnabled()) {
        GBUndoEffects(bar);
        gApplying = NO;
        return;
    }

    // 收集本帧的 Tab 项视图
    NSMutableArray<UIView *> *itemViews = [NSMutableArray array];
    for (UIView *v in bar.subviews) {
        if (GBViewLooksLikeItem(v, bar)) [itemViews addObject:v];
    }

    GBApplyBar(bar, itemViews);
    if (GBDimBg()) GBDimPass(bar);

    gApplying = NO;
}

static void GBHookBarClass(Class cls) {
    if (gHookedBarCls) return;
    SEL sel = @selector(layoutSubviews);
    Method m = class_getInstanceMethod(cls, sel);
    if (!m) return;

    const char *types = method_getTypeEncoding(m);
    if (!class_addMethod(cls, sel, (IMP)gb_bar_layoutSubviews, types)) {
        // 类自身已有实现，直接替换
        Method own = class_getInstanceMethod(cls, sel);
        gOrigBarLayout = method_setImplementation(own, (IMP)gb_bar_layoutSubviews);
    } else {
        gOrigBarLayout = method_getImplementation(m);
    }
    gHookedBarCls = cls;
    GBLog(@"hooked tab bar class: %@", NSStringFromClass(cls));
}

// ---------------- 长按呼出设置 ----------------
@interface GBGestureTarget : NSObject
@end

static GBGestureTarget *gGestureTarget = nil;

static UIViewController *GBTopViewController(void) {
    NSArray<UIWindow *> *ws = GBAllWindows();
    UIViewController *vc = ws.firstObject.rootViewController;
    NSInteger guard = 0;
    while (vc && guard++ < 32) {
        if (vc.presentedViewController) { vc = vc.presentedViewController; continue; }
        if ([vc isKindOfClass:[UITabBarController class]]) {
            UIViewController *sel = ((UITabBarController *)vc).selectedViewController;
            if (sel) { vc = sel; continue; }
        }
        if ([vc isKindOfClass:[UINavigationController class]]) {
            UIViewController *top = ((UINavigationController *)vc).topViewController;
            if (top) { vc = top; continue; }
        }
        break;
    }
    return vc;
}

@implementation GBGestureTarget

- (void)gb_longPress:(UILongPressGestureRecognizer *)gr {
    if (gr.state != UIGestureRecognizerStateBegan) return;

    UIView *bar = gr.view;
    if (!bar || ![bar isKindOfClass:[UIView class]]) return;

    UIViewController *top = GBTopViewController();
    if (!top) return;

    // 已打开设置面板时忽略
    UIViewController *p = top.presentedViewController;
    while (p.presentedViewController) p = p.presentedViewController;
    if (p && [p isKindOfClass:[GBSettingController class]]) return;

    GBSettingController *vc = [[GBSettingController alloc] initWithTabBar:(UITabBar *)bar];
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:vc];
    nav.modalPresentationStyle = UIModalPresentationFormSheet;
    [top presentViewController:nav animated:YES completion:nil];
}

@end

static void GBInstallLongPress(UIView *bar) {
    if (objc_getAssociatedObject(bar, kGBLPKey)) return;
    UILongPressGestureRecognizer *lp = [[UILongPressGestureRecognizer alloc]
                                        initWithTarget:gGestureTarget
                                        action:@selector(gb_longPress:)];
    lp.minimumPressDuration = 0.6;
    lp.allowableMovement = 24;
    lp.cancelsTouchesInView = YES;
    [bar addGestureRecognizer:lp];
    objc_setAssociatedObject(bar, kGBLPKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

// ---------------- 启动 ----------------
static NSTimer *gTimer = nil;

static BOOL GBTryAttach(void) {
    NSArray<UIView *> *bars = GBFindTabBars();
    if (bars.count == 0) return NO;

    UIView *first = bars.firstObject;
    if (!gHookedBarCls) GBHookBarClass(object_getClass(first));

    for (UIView *bar in bars) {
        GBInstallLongPress(bar);
        [bar setNeedsLayout];
    }
    return YES;
}

%ctor {
    @autoreleasepool {
        GBLog(@"loaded into %@", NSBundle.mainBundle.bundleIdentifier);

        dispatch_async(dispatch_get_main_queue(), ^{
            gGestureTarget = [GBGestureTarget new];

            static id noteTok = nil;
            static id activeTok = nil;

            noteTok = [[NSNotificationCenter defaultCenter]
                       addObserverForName:kGBNoteChanged object:nil
                       queue:[NSOperationQueue mainQueue]
                       usingBlock:^(NSNotification *n) {
                           for (UIView *bar in GBFindTabBars()) [bar setNeedsLayout];
                       }];

            activeTok = [[NSNotificationCenter defaultCenter]
                         addObserverForName:UIApplicationDidBecomeActiveNotification
                         object:nil queue:[NSOperationQueue mainQueue]
                         usingBlock:^(NSNotification *n) {
                             GBTryAttach();
                             for (UIView *bar in GBFindTabBars()) [bar setNeedsLayout];
                         }];

            if (!GBTryAttach()) {
                // 标签栏尚未创建（启动早期），轮询等待
                gTimer = [NSTimer scheduledTimerWithTimeInterval:0.5 repeats:YES
                                                           block:^(NSTimer *t) {
                    if (GBTryAttach()) {
                        [t invalidate];
                        gTimer = nil;
                    }
                }];
            }
        });
    }
}
