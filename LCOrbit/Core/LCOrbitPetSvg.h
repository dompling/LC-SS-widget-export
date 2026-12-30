#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>

NS_ASSUME_NONNULL_BEGIN

@interface LCOrbitPetSvgDocument : NSObject
@property(nonatomic,readonly) double duration;
@property(nonatomic,readonly) NSUInteger frameCount;
- (nullable instancetype)initWithData:(NSData *)data;
- (nullable CGImageRef)copyImageAtTime:(double)seconds pixels:(size_t)pixels CF_RETURNS_RETAINED;
@end

NS_ASSUME_NONNULL_END
