#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// 侧载信息备份（SideStore 账户 / 签名证书 / Anisette 服务器）。
/// 只做「我们能拿到的部分」：偏好键 + 备份目录里的 SideStoreInfoBackup-<时间>.json。
/// 钥匙串扫描不在这里做（需要 SecItemCopyMatching 全量扫描，权限与安全边界都过不去），
/// 因此账户 / 证书两类在导出里固定写成 unavailable，绝不编造数据。
@interface LCOrbitSideloadBackup : NSObject
+ (nullable NSData *)exportDataWithError:(NSError **)error;
+ (NSArray<NSString *> *)categories;
+ (BOOL)isKnownCategory:(NSString *)category;
/// 当前选中的类别，恒为 categories 的子集，顺序固定。
+ (NSArray<NSString *> *)selectedCategories;
+ (void)setCategory:(NSString *)category selected:(BOOL)selected;
+ (BOOL)categorySelected:(NSString *)category;
/// 在备份目录里生成 SideStoreInfoBackup-<yyyyMMdd-HHmmss>.json。
+ (nullable NSURL *)exportToFolder:(NSURL *)folder error:(NSError **)error;
/// 读回 SideStoreInfoBackup-*.json，把能落到偏好上的那几项写回去。
+ (BOOL)restoreFromURL:(NSURL *)archive error:(NSError **)error;
@end

NS_ASSUME_NONNULL_END
