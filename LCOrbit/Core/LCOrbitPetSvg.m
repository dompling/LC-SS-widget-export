#import "LCOrbitPetSvg.h"
#import "LCOrbitPetSvgAnim.h"
#import <ImageIO/ImageIO.h>
#import <dlfcn.h>
#import <math.h>

static BOOL SvgExternalURL(NSString *val) {
    return [val localizedCaseInsensitiveContainsString:@"url("] &&
        [val rangeOfString:@"url\\((?!\\s*['\"]?#)" options:NSRegularExpressionSearch | NSCaseInsensitiveSearch].location != NSNotFound;
}

static NSString *SvgEscape(NSString *val) {
    NSString *esc = [val stringByReplacingOccurrencesOfString:@"&" withString:@"&amp;"];
    esc = [esc stringByReplacingOccurrencesOfString:@"<" withString:@"&lt;"];
    return [esc stringByReplacingOccurrencesOfString:@"\"" withString:@"&quot;"];
}

static NSDictionary *SvgDeclarations(NSString *body) {
    NSMutableDictionary *res = [NSMutableDictionary dictionary];
    NSCharacterSet *sp = NSCharacterSet.whitespaceAndNewlineCharacterSet;
    for (NSString *part in [body componentsSeparatedByString:@";"]) {
        NSRange col = [part rangeOfString:@":"];
        if (col.location == NSNotFound) continue;
        NSString *k = [[part substringToIndex:col.location] stringByTrimmingCharactersInSet:sp];
        NSString *v = [[part substringFromIndex:NSMaxRange(col)] stringByTrimmingCharactersInSet:sp];
        if (k.length && v.length) res[k] = v;
    }
    return res;
}

static NSArray *SvgStyleRules(NSString *css) {
    NSMutableArray *rules = [NSMutableArray array];
    NSRegularExpression *blocks = [NSRegularExpression regularExpressionWithPattern:@"([^{}]+)\\{([^{}]*)\\}" options:0 error:NULL];
    NSRegularExpression *tokens = [NSRegularExpression regularExpressionWithPattern:
        @"([.#]?[\\w-]+|\\*|\\[([\\w:-]+)(?:\\s*=\\s*['\"]?([^'\"\\]]+)['\"]?)?\\])" options:0 error:NULL];
    NSCharacterSet *sp = NSCharacterSet.whitespaceAndNewlineCharacterSet;
    for (NSTextCheckingResult *blk in [blocks matchesInString:css options:0 range:NSMakeRange(0, css.length)]) {
        NSDictionary *style = SvgDeclarations([css substringWithRange:[blk rangeAtIndex:2]]);
        NSString *sels = [css substringWithRange:[blk rangeAtIndex:1]];
        for (NSString *sel in [sels componentsSeparatedByString:@","]) {
            NSMutableArray *chain = [NSMutableArray array];
            NSUInteger rank = 0, end = 0;
            for (NSTextCheckingResult *tok in [tokens matchesInString:sel options:0 range:NSMakeRange(0, sel.length)]) {
                NSRange gap = NSMakeRange(end, tok.range.location - end);
                if ([[sel substringWithRange:gap] stringByTrimmingCharactersInSet:sp].length) break;
                if (!chain.count || gap.length) [chain addObject:[NSMutableArray array]];
                end = NSMaxRange(tok.range);
                NSString *w = [sel substringWithRange:tok.range];
                if ([w isEqual:@"*"]) continue;
                NSString *k = @"", *v = w;
                if ([w hasPrefix:@"["]) {
                    k = [sel substringWithRange:[tok rangeAtIndex:2]];
                    v = [tok rangeAtIndex:3].location == NSNotFound ? nil : [sel substringWithRange:[tok rangeAtIndex:3]];
                    rank += 256;
                } else if ([w hasPrefix:@"#"] || [w hasPrefix:@"."]) {
                    k = [w hasPrefix:@"#"] ? @"id" : @"class";
                    v = [w substringFromIndex:1];
                    rank += [k isEqual:@"id"] ? 65536 : 256;
                } else rank++;
                [chain.lastObject addObject:@[k, v ?: NSNull.null]];
            }
            if (!chain.count || [[sel substringFromIndex:end] stringByTrimmingCharactersInSet:sp].length) continue;
            [rules addObject:@{@"chain":chain, @"style":style, @"rank":@(rank)}];
        }
    }
    return [rules sortedArrayWithOptions:NSSortStable usingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
        return [a[@"rank"] compare:b[@"rank"]];
    }];
}

static BOOL SvgRuleMatches(NSArray *chain, NSArray *stack) {
    NSInteger idx = (NSInteger)stack.count - 1;
    for (NSArray *comp in chain.reverseObjectEnumerator) {
        BOOL match = NO;
        while (idx >= 0) {
            NSDictionary *node = stack[(NSUInteger)idx--];
            match = YES;
            for (NSArray *test in comp) {
                NSString *act = node[test[0]];
                if (test[1] == NSNull.null) match = act != nil;
                else if ([test[0] isEqual:@"class"])
                    match = [[act componentsSeparatedByCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] containsObject:test[1]];
                else match = [act isEqual:test[1]];
                if (!match) break;
            }
            if (match || comp == chain.lastObject) break;
        }
        if (!match) return NO;
    }
    return YES;
}

@interface LCOrbitPetSvgDocument () <NSXMLParserDelegate>
@end

@implementation LCOrbitPetSvgDocument {
    NSMutableArray *_events;
    NSMutableString *_css;
    NSUInteger _depth;
    BOOL _inStyle, _hasShape;
    NSMutableArray *_parts;
}

- (instancetype)initWithData:(NSData *)data {
    if (!(self = [super init]) || !data.length || data.length > 2 * 1024 * 1024) return nil;
    NSString *src = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
    if (!src || [src containsString:@"<!DOCTYPE"] || [src containsString:@"<!ENTITY"]) return nil;
    NSXMLParser *parser = [[NSXMLParser alloc] initWithData:data];
    parser.delegate = self;
    parser.shouldResolveExternalEntities = NO;
    _events = [NSMutableArray array];
    _css = [NSMutableString string];
    if (![parser parse] || parser.parserError || !_hasShape || _depth || _css.length > 131072 || SvgExternalURL(_css)) return nil;

    NSMutableString *cleanCSS = [_css mutableCopy];
    NSDictionary *kfMap = LCOrbitSvgExtractKeyframesFromCSS(cleanCSS);
    NSArray *rules = SvgStyleRules(cleanCSS);
    if (rules.count * _events.count > 2000000) return nil;
    _parts = [NSMutableArray array];
    double longest = 0;
    NSMutableArray *stack = [NSMutableArray array];
    NSMutableString *xml = [NSMutableString string];
    for (id ev in _events) {
        if ([ev isKindOfClass:NSString.class]) {
            if ([ev hasPrefix:@"</"]) [stack removeLastObject];
            [xml appendString:ev];
            continue;
        }
        [stack addObject:ev];
        NSMutableDictionary *attrs = [ev mutableCopy], *style = [NSMutableDictionary dictionary];
        for (NSDictionary *r in rules) if (SvgRuleMatches(r[@"chain"], stack)) [style addEntriesFromDictionary:r[@"style"]];
        [style addEntriesFromDictionary:SvgDeclarations(attrs[@"style"])];
        [attrs removeObjectsForKeys:@[@"", @"style", @"transform-origin", @"transform-box"]];
        for (NSString *k in @[@"opacity", @"fill", @"stroke", @"stroke-width", @"fill-opacity", @"stroke-opacity",
                              @"display", @"visibility", @"stroke-linecap", @"stroke-linejoin", @"color", @"clip-path"])
            if (style[k]) attrs[k] = style[k];
        if (style[@"transform"]) {
            attrs[@"transform"] = LCOrbitSvgStaticTransformMatrix(style[@"transform"], style[@"transform-origin"]);
        }
        NSMutableDictionary *merged = [ev mutableCopy];
        [merged addEntriesFromDictionary:style];
        NSArray<LCOrbitSvgSampleBlock> *track = LCOrbitSvgBuildTracks(merged, kfMap, &longest);
        [xml appendFormat:@"<%@", ev[@""]];
        if (track.count) {
            [_parts addObject:xml];
            [_parts addObject:@[track, attrs]];
            xml = [NSMutableString string];
        } else {
            for (NSString *k in attrs) [xml appendFormat:@" %@=\"%@\"", k, SvgEscape(attrs[k])];
        }
        [xml appendString:@">"];
    }
    [_parts addObject:xml];
    _duration = MIN(120.0, longest);
    _frameCount = _duration > 0 ? MAX(2, (NSUInteger)ceil(_duration * 24.0)) : 1;
    _events = nil; _css = nil;
    return self;
}

- (void)parser:(NSXMLParser *)p didStartElement:(NSString *)name namespaceURI:(NSString *)u qualifiedName:(NSString *)q attributes:(NSDictionary *)attrs {
    if ((!_depth && ![name isEqual:@"svg"]) || ++_depth > 64 || _events.count > 20000 || _inStyle ||
        [name isEqual:@"script"] || [name isEqual:@"foreignObject"]) { [p abortParsing]; return; }
    if ([name isEqual:@"style"]) { _inStyle = YES; return; }
    if ([@[@"path", @"circle", @"rect", @"ellipse", @"polygon", @"polyline", @"line", @"text", @"image"] containsObject:name]) _hasShape = YES;
    for (NSString *k in attrs) {
        NSString *v = attrs[k];
        if (([k hasSuffix:@"href"] && ![v hasPrefix:@"#"] && ![v hasPrefix:@"data:image/png;base64,"]) ||
            SvgExternalURL(v) || [k.lowercaseString hasPrefix:@"on"] || [k isEqual:@"xml:base"]) { [p abortParsing]; return; }
    }
    NSMutableDictionary *node = [attrs mutableCopy]; node[@""] = name;
    [_events addObject:node];
}
- (void)parser:(NSXMLParser *)p foundCharacters:(NSString *)s {
    if (_inStyle) [_css appendString:s];
    else if ([s stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet].length) [_events addObject:SvgEscape(s)];
}
- (void)parser:(NSXMLParser *)p foundCDATA:(NSData *)d {
    NSString *s = [[NSString alloc] initWithData:d encoding:NSUTF8StringEncoding];
    if (s) [self parser:p foundCharacters:s];
}
- (void)parser:(NSXMLParser *)p didEndElement:(NSString *)name namespaceURI:(NSString *)u qualifiedName:(NSString *)q {
    _depth--;
    if (_inStyle) { _inStyle = NO; [_css appendString:@"\n"]; }
    else [_events addObject:[NSString stringWithFormat:@"</%@>", name]];
}

- (CGImageRef)copyImageAtTime:(double)seconds pixels:(size_t)pixels {
    NSMutableString *xml = [NSMutableString string];
    for (id part in _parts) {
        if ([part isKindOfClass:NSString.class]) [xml appendString:part];
        else {
            NSMutableDictionary *attrs = [part[1] mutableCopy];
            if (isfinite(seconds)) for (LCOrbitSvgSampleBlock smp in part[0]) smp(seconds, attrs);
            for (NSString *k in attrs) [xml appendFormat:@" %@=\"%@\"", k, SvgEscape(attrs[k])];
        }
    }
    NSData *data = [xml dataUsingEncoding:NSUTF8StringEncoding];
    if (!data.length) return NULL;
    static void *(*createDoc)(CFDataRef, CFDictionaryRef);
    static CGSize (*docSize)(void *);
    static void (*drawDoc)(CGContextRef, void *);
    static void (*relDoc)(void *);
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        void *fw = dlopen("/System/Library/PrivateFrameworks/CoreSVG.framework/CoreSVG", RTLD_LAZY | RTLD_LOCAL);
        if (!fw) return;
        createDoc = dlsym(fw, "CGSVGDocumentCreateFromData");
        docSize = dlsym(fw, "CGSVGDocumentGetCanvasSize");
        drawDoc = dlsym(fw, "CGContextDrawSVGDocument");
        relDoc = dlsym(fw, "CGSVGDocumentRelease");
    });
    pixels = MAX(1, MIN(720, pixels));
    if (!createDoc || !docSize || !drawDoc || !relDoc) {
        CGImageSourceRef src = CGImageSourceCreateWithData((__bridge CFDataRef)data, NULL);
        if (!src) return NULL;
        NSDictionary *opts = @{(id)kCGImageSourceCreateThumbnailFromImageAlways:@YES, (id)kCGImageSourceThumbnailMaxPixelSize:@(pixels)};
        CGImageRef img = CGImageSourceCreateThumbnailAtIndex(src, 0, (__bridge CFDictionaryRef)opts);
        CFRelease(src);
        return img;
    }
    void *doc = createDoc((__bridge CFDataRef)data, NULL);
    if (!doc) return NULL;
    CGSize sz = docSize(doc);
    CGImageRef img = NULL;
    if (isfinite(sz.width) && isfinite(sz.height) && sz.width > 0 && sz.height > 0) {
        double sc = (double)pixels / MAX(sz.width, sz.height);
        size_t w = MAX(1, (size_t)lround(sz.width * sc)), h = MAX(1, (size_t)lround(sz.height * sc));
        CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
        CGContextRef ctx = CGBitmapContextCreate(NULL, w, h, 8, 0, cs, (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
        CGColorSpaceRelease(cs);
        if (ctx) {
            CGContextScaleCTM(ctx, (CGFloat)w / sz.width, (CGFloat)h / sz.height);
            drawDoc(ctx, doc);
            img = CGBitmapContextCreateImage(ctx);
            CGContextRelease(ctx);
        }
    }
    relDoc(doc);
    return img;
}
@end
