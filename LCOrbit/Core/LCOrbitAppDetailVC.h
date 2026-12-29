#import <UIKit/UIKit.h>
#import "LCOrbitSettingsViews.h"

NS_ASSUME_NONNULL_BEGIN

/// 应用管理 → App 详情：信息、收藏 / 画中画 / 兼容性、更新分组、独立设置。
@interface LCOrbitAppDetailVC : UIViewController <LCOrbitThemedPage>
@property(nonatomic,strong,nullable) UIView *appIconView;

/// guest：LCOrbitGuestService 列出的应用字典（title / bundle / folder / identity …）。
- (instancetype)initWithApp:(NSDictionary *)guest
                      theme:(LCOrbitSettingsTheme *)theme;

/// 收藏 / 画中画 / 兼容性 / 独立设置 发生变化后回调，供上层刷新。
@property(nonatomic,copy,nullable) void (^onAppChanged)(void);
@end

NS_ASSUME_NONNULL_END
