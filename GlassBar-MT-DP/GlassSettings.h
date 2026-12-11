// GlassBar 公共头文件：Tweak.xm 与 GlassSettings.xm 共享

#import <UIKit/UIKit.h>

// 偏好键（定义见 Tweak.xm）
UIKIT_EXTERN NSString * const kGBNoteChanged;
UIKIT_EXTERN NSString * const kPrefEnabled;
UIKIT_EXTERN NSString * const kPrefStyle;
UIKIT_EXTERN NSString * const kPrefRadius;
UIKIT_EXTERN NSString * const kPrefInset;
UIKIT_EXTERN NSString * const kPrefHideTitle;
UIKIT_EXTERN NSString * const kPrefDimBg;
UIKIT_EXTERN NSString * const kPrefHiddenTabs;
UIKIT_EXTERN NSString * const kPrefOrder;

// 收集某个标签栏的所有 Tab 标题（去重、保序）
UIKIT_EXTERN NSArray<NSString *> *GBTabTitles(UITabBar *bar);

// 广播设置变更，让所有标签栏立即重新应用
UIKIT_EXTERN void GBPostChanged(void);

// 应用内设置面板
@interface GBSettingController : UITableViewController
- (instancetype)initWithTabBar:(UITabBar *)bar;
@end
