#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>

NS_ASSUME_NONNULL_BEGIN

typedef void (^LCOrbitSvgSampleBlock)(double seconds, NSMutableDictionary *outAttributes);

FOUNDATION_EXPORT NSString * _Nullable LCOrbitSvgStaticTransformMatrix(NSString *transform, NSString * _Nullable origin);
FOUNDATION_EXPORT NSDictionary<NSString *, id> *LCOrbitSvgExtractKeyframesFromCSS(NSMutableString *mutableCSS);
FOUNDATION_EXPORT NSArray<LCOrbitSvgSampleBlock> * _Nullable LCOrbitSvgBuildTracks(NSDictionary *mergedStyle,
                                                                                   NSDictionary *keyframesMap,
                                                                                   double *inoutLongestDuration);

NS_ASSUME_NONNULL_END
