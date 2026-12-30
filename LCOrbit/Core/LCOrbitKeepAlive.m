#import "LCOrbitKeepAlive.h"
#import "LCOrbitHost.h"
#import "LCOrbitMultitask.h"
#import "LCOrbitStorage.h"
#import <AVFoundation/AVFoundation.h>
#import <UIKit/UIKit.h>
#import <math.h>

/// 后台音频保活（移植自 LC-iOSNative / LC三合一）。
///
/// 参考实现的关键经验（踩过的坑，别退回去）：
/// 1. 只在 DidEnterBackground 才开播太晚 —— 此时进程已在被挂起路上，
///    Guest 自己收尾（暂停视频、deactivate 音频会话）还可能排在我们后面，
///    把刚开的保活一起掐掉。所以在 WillResignActive 就提前开播。
/// 2. 信号要够强：采样 ±1 再乘 0.01 等于数字静音，系统可判定无有效音频照样挂起。
///    改用 44.1kHz 单声道 100Hz 低幅正弦（幅值 600，约 -35dB），音量 0.02，
///    耳朵听不见，但信号明确非零。
/// 3. setCategory/setActive/play 每步查返回值，失败换无 Mix 选项再试；
///    播放器坏了（媒体服务重置）就扔掉重建。
/// 4. 进后台借后台任务断言在 0.5/2/5/12 秒复查补播，盖过 Guest 自己的收尾。
/// 5. 中断开始、路由变化、媒体服务重置都触发补播。
/// 6. 10 秒看门狗复查会话与播放状态（保活时长到时停播、
///    被系统打断或被 Guest 改走会话时原地续播）。

/// 与现有「后台保活」开关共用同一个键：打开就同时包含音频保活（防系统回收）。
/// 保活时长单独一个键（0 = 无限）。
static NSString *const kKeepAliveEnabledKey    = @"LCFloatingMenu.multitaskKeepAlive";
static NSString *const kKeepAliveMinutesKey    = @"LCFloatingMenu.keepAliveMinutes";

static AVAudioPlayer *gPlayer = nil;
static NSTimer *gWatchdog = nil;
static NSString *gSavedCategory = nil;
static AVAudioSessionCategoryOptions gSavedOptions = 0;
static BOOL gOtherAudioWasPlaying = NO;
static BOOL gInstalled = NO;
static NSDate *gStartedAt = nil;
static BOOL gExpired = NO;
static UIBackgroundTaskIdentifier gBGTask;
static BOOL gBGTaskInitialized = NO;
static NSInteger gRetryGeneration = 0;

static void EnsureBGTaskInitialized(void) {
    if (!gBGTaskInitialized) {
        gBGTask = UIBackgroundTaskInvalid;
        gBGTaskInitialized = YES;
    }
}

/// 44.1kHz 单声道 2 秒、100Hz 低幅正弦：采样幅值 600（约 -35dB）再乘音量 0.02，
/// 耳朵听不见，但信号明确非零。整数周期拼接无咔哒声。
static NSData *SilentWAV(void) {
    const int rate = 44100, seconds = 2, bytes = rate * seconds * 2;
    NSMutableData *data = [NSMutableData dataWithLength:44 + bytes];
    unsigned char *b = data.mutableBytes;
    memcpy(b, "RIFF", 4);
    uint32_t riff = 36 + bytes; memcpy(b + 4, &riff, 4);
    memcpy(b + 8, "WAVEfmt ", 8);
    uint32_t fmt = 16; memcpy(b + 16, &fmt, 4);
    uint16_t audioFmt = 1, channels = 1, bits = 16;
    memcpy(b + 20, &audioFmt, 2); memcpy(b + 22, &channels, 2);
    uint32_t r = rate, byteRate = rate * 2;
    memcpy(b + 24, &r, 4); memcpy(b + 28, &byteRate, 4);
    uint16_t blockAlign = 2; memcpy(b + 32, &blockAlign, 2);
    memcpy(b + 34, &bits, 2);
    memcpy(b + 36, "data", 4);
    uint32_t dataSize = bytes; memcpy(b + 40, &dataSize, 4);
    int16_t *samples = (int16_t *)(b + 44);
    for (int i = 0; i < rate * seconds; i++) {
        samples[i] = (int16_t)(600.0 * sin(2.0 * M_PI * 100.0 * i / rate));
    }
    return data;
}

/// 最小化省电保护（内置，不可关）：只在 LC 本体判定 —— 本体里没有运行任务就不保活；
/// 客体进程里它自己就是那个任务，不按任务数停。
static BOOL PowerSaveShouldStop(void) {
    if (![LCOrbitHost isHostUI]) return NO;
    return [LCOrbitMultitask windows].count == 0;
}

static BOOL ShouldRun(void) {
    if (![LCOrbitKeepAlive enabled]) return NO;
    if (gExpired) return NO;
    if (PowerSaveShouldStop()) return NO;
    // Active 时不播（回前台停播）；Inactive（切后台途中、来电横幅等）就提前开播。
    return UIApplication.sharedApplication.applicationState != UIApplicationStateActive;
}

static void EndBGTask(void) {
    EnsureBGTaskInitialized();
    if (gBGTask != UIBackgroundTaskInvalid) {
        [UIApplication.sharedApplication endBackgroundTask:gBGTask];
        gBGTask = UIBackgroundTaskInvalid;
    }
}

static void Stop(void) {
    gRetryGeneration += 1;
    [gWatchdog invalidate];
    gWatchdog = nil;
    gStartedAt = nil;
    EndBGTask();
    // 播放器已没（媒体服务重置等）也不能早退：保存的类别/otherAudio 判定
    // 必须清掉，下次开播重新保存，不恢复旧值。
    BOOL hadPlayer = gPlayer != nil;
    BOOL hadSavedCategory = gSavedCategory.length > 0;
    if (gPlayer.isPlaying) [gPlayer stop];
    gPlayer = nil;
    AVAudioSession *session = [AVAudioSession sharedInstance];
    BOOL savedWasPlayback = [gSavedCategory isEqualToString:AVAudioSessionCategoryPlayback];
    if (hadSavedCategory) {
        [session setCategory:gSavedCategory withOptions:gSavedOptions error:nil];
    }
    gSavedCategory = nil;
    gSavedOptions = 0;
    // 进后台前类别已是 Playback 的（客体自己在放音乐/视频），不 deactivate，
    // 免得回前台把客体自己的播放一起掐了。从没开播过也不 deactivate 误伤。
    if ((hadPlayer || hadSavedCategory) && !gOtherAudioWasPlaying && !savedWasPlayback) {
        [session setActive:NO
               withOptions:AVAudioSessionSetActiveOptionNotifyOthersOnDeactivation
                     error:nil];
    }
    gOtherAudioWasPlaying = NO;
}

static BOOL ActivateSession(void) {
    AVAudioSession *session = [AVAudioSession sharedInstance];
    NSError *error = nil;
    BOOL ok = [session setCategory:AVAudioSessionCategoryPlayback
                       withOptions:AVAudioSessionCategoryOptionMixWithOthers
                             error:&error];
    if (ok) ok = [session setActive:YES error:&error];
    if (!ok) {
        // Mix 被拒（客体占着独占会话等）：退一步不带 Mix 再试，
        // 保活优先于不打断 —— 真失败时进程会被系统回收。
        error = nil;
        ok = [session setCategory:AVAudioSessionCategoryPlayback error:&error];
        if (ok) ok = [session setActive:YES error:&error];
    }
    return ok;
}

static void Start(void) {
    @try {
        if (!ShouldRun()) return;
        AVAudioSession *session = [AVAudioSession sharedInstance];
        if (gPlayer.isPlaying) {
            // 播放器还在播，但客体可能已把会话类别改走/deactivate 掉
            // （isPlaying 未必立刻变假）：类别不是 Playback 就重新激活，防假活。
            if (![session.category isEqualToString:AVAudioSessionCategoryPlayback]) {
                ActivateSession();
            }
            return;
        }
        if (gSavedCategory == nil) {
            gSavedCategory = session.category;
            gSavedOptions = session.categoryOptions;
            gOtherAudioWasPlaying = session.isOtherAudioPlaying;
        }
        if (!ActivateSession()) return;
        if (gPlayer == nil) {
            NSError *error = nil;
            gPlayer = [[AVAudioPlayer alloc] initWithData:SilentWAV() error:&error];
            if (gPlayer == nil) return;
            gPlayer.numberOfLoops = -1;
            gPlayer.volume = 0.02;
            [gPlayer prepareToPlay];
        }
        if (![gPlayer play]) {
            // 播放器已坏（媒体服务重置等）：扔掉，下轮重建。
            gPlayer = nil;
            return;
        }
        if (gStartedAt == nil) gStartedAt = [NSDate date];
        [gWatchdog invalidate];
        gWatchdog = [NSTimer timerWithTimeInterval:10.0 repeats:YES block:^(NSTimer *timer) {
            // 看门狗：保活时长到时自动停播（0=无限）；
            // 开关被关、已回前台也停播；
            // 播放被系统打断停了或会话被客体改走：原地续播。
            NSInteger minutes = [LCOrbitKeepAlive minutes];
            if (minutes > 0 && gStartedAt != nil &&
                [[NSDate date] timeIntervalSinceDate:gStartedAt] >= minutes * 60) {
                gExpired = YES;
                Stop();
            } else if (!ShouldRun()) {
                Stop();
            } else {
                Start();
            }
        }];
        [[NSRunLoop mainRunLoop] addTimer:gWatchdog forMode:NSRunLoopCommonModes];
    } @catch (NSException *exception) {
        // 保活失败绝不带崩宿主/客体。
    }
}

/// 进后台后客体自己的收尾可能晚于我们开播并掐掉会话：
/// 借后台任务断言争取执行窗口，在几个时间点复查补播。
/// 回前台/停播时代次递增，旧复查自动作废。
static void ScheduleRetries(void) {
    if (!ShouldRun()) return;
    EnsureBGTaskInitialized();
    if (gBGTask == UIBackgroundTaskInvalid) {
        gBGTask = [UIApplication.sharedApplication
            beginBackgroundTaskWithName:@"LCOrbitKeepAlive"
                      expirationHandler:^{ EndBGTask(); }];
    }
    NSInteger generation = ++gRetryGeneration;
    for (NSNumber *delay in @[@0.5, @2.0, @5.0, @12.0]) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay.doubleValue * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{
            if (generation != gRetryGeneration) return;
            if (!ShouldRun()) return;
            Start();
            if (delay.doubleValue >= 12.0) {
                // 复查完释放断言，之后靠音频本身保活。
                EndBGTask();
            }
        });
    }
}

@implementation LCOrbitKeepAlive

+ (BOOL)enabled {
    id value = [[LCOrbitStorage preferences] objectForKey:kKeepAliveEnabledKey];
    return value ? [value boolValue] : NO;
}
+ (NSInteger)minutes {
    id value = [[LCOrbitStorage preferences] objectForKey:kKeepAliveMinutesKey];
    NSInteger minutes = [value respondsToSelector:@selector(integerValue)] ? [value integerValue] : 0;
    return minutes >= 0 ? minutes : 0;
}
+ (void)setMinutes:(NSInteger)minutes {
    [[LCOrbitStorage preferences] setObject:@(MAX(0, minutes)) forKey:kKeepAliveMinutesKey];
}

+ (void)start {
    if (gInstalled) return;
    gInstalled = YES;
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    // 失去活跃就提前开播：此时还在前台，音频会话最容易激活，
    // 也赶在客体收尾之前把播放立起来。
    [center addObserverForName:UIApplicationWillResignActiveNotification
                        object:nil queue:NSOperationQueue.mainQueue
                    usingBlock:^(NSNotification *note) {
        Start();
        ScheduleRetries();
    }];
    [center addObserverForName:UIApplicationDidEnterBackgroundNotification
                        object:nil queue:NSOperationQueue.mainQueue
                    usingBlock:^(NSNotification *note) {
        Start();
        ScheduleRetries();
    }];
    [center addObserverForName:UIApplicationDidBecomeActiveNotification
                        object:nil queue:NSOperationQueue.mainQueue
                    usingBlock:^(NSNotification *note) {
        Stop();          // 回前台停播，不打断音乐
        gExpired = NO;   // 下次进后台重新计时
    }];
    [center addObserverForName:AVAudioSessionInterruptionNotification
                        object:nil queue:NSOperationQueue.mainQueue
                    usingBlock:^(NSNotification *note) {
        // 中断开始（来电/其他应用抢音频）播放会被暂停；
        // 结束时系统未必自动恢复，两头都补播一次。
        Start();
        ScheduleRetries();
    }];
    [center addObserverForName:AVAudioSessionRouteChangeNotification
                        object:nil queue:NSOperationQueue.mainQueue
                    usingBlock:^(NSNotification *note) {
        // 耳机拔出等路由变化会暂停播放：补播。
        Start();
    }];
    [center addObserverForName:AVAudioSessionMediaServicesWereResetNotification
                        object:nil queue:NSOperationQueue.mainQueue
                    usingBlock:^(NSNotification *note) {
        // 媒体服务重置后旧播放器必坏：扔掉重建。
        gPlayer = nil;
        Start();
        ScheduleRetries();
    }];
    // 装载时已在后台（客体后台拉起等）：直接开播。
    Start();
    ScheduleRetries();
}

+ (void)sync {
    gExpired = NO;
    if (ShouldRun()) {
        Start();
        ScheduleRetries();
    } else {
        Stop();
    }
}

@end
