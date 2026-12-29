#import "LCOrbitPetSvgAnim.h"
#import <math.h>

typedef double (^OrbitSvgEasing)(double);
typedef NSString *(^OrbitSvgChannel)(double);
typedef OrbitSvgChannel (^OrbitSvgBind)(NSDictionary *, OrbitSvgEasing, CGPoint);

static NSString *SvgTrim(NSString *value) {
    return [value stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
}

static NSArray<NSString *> *SvgTokens(NSString *value, NSString *pattern) {
    NSMutableArray<NSString *> *tokens = [NSMutableArray array];
    NSRegularExpression *regex = [NSRegularExpression regularExpressionWithPattern:pattern options:0 error:nil];
    for (NSTextCheckingResult *m in [regex matchesInString:value options:0 range:NSMakeRange(0, value.length)]) {
        [tokens addObject:SvgTrim([value substringWithRange:m.range])];
    }
    return tokens;
}

static NSArray<NSString *> *SvgList(NSString *value) {
    return SvgTokens(value ?: @"", @"(?:[^,()]|\\([^()]*\\))+");
}

static double SvgBezier(double p1, double p2, double t) {
    double r = 1.0 - t;
    return t * (3.0 * r * (r * p1 + t * p2) + t * t);
}

static OrbitSvgEasing SvgEase(NSString *name) {
    if ([name isEqual:@"linear"]) return ^double(double t) { return t; };
    if ([name hasPrefix:@"step"]) {
        NSArray<NSString *> *parts = SvgTokens(name, @"[\\w-]+");
        double count = parts.count > 1 ? MAX(1, [parts[1] integerValue]) : 1;
        BOOL start = [parts.lastObject hasSuffix:@"start"] || [parts.lastObject isEqual:@"jump-both"];
        double jumps = count + [parts.lastObject isEqual:@"jump-both"] - [parts.lastObject isEqual:@"jump-none"];
        return ^double(double t) { return fmin(1.0, (floor(t * count) + start) / fmax(1.0, jumps)); };
    }
    double x1 = 0.25, y1 = 0.1, x2 = 0.25, y2 = 1.0;
    if ([name hasPrefix:@"ease-"]) {
        x1 = [name isEqual:@"ease-out"] ? 0.0 : 0.42; y1 = 0.0;
        x2 = [name isEqual:@"ease-in"] ? 1.0 : 0.58; y2 = 1.0;
    } else if ([name hasPrefix:@"cubic-bezier("]) {
        NSArray<NSString *> *args = SvgTokens([name substringFromIndex:13], @"[^,\\s)]+");
        if (args.count == 4) {
            x1 = [args[0] doubleValue]; y1 = [args[1] doubleValue];
            x2 = [args[2] doubleValue]; y2 = [args[3] doubleValue];
        }
    }
    return ^double(double t) {
        if (t <= 0.0 || t >= 1.0) return t;
        double lo = 0.0, hi = 1.0;
        for (int i = 0; i < 20; i++) {
            double mid = (lo + hi) * 0.5;
            if (SvgBezier(x1, x2, mid) < t) lo = mid; else hi = mid;
        }
        return SvgBezier(y1, y2, (lo + hi) * 0.5);
    };
}

static double SvgCoord(NSString *token, double offset, double extent) {
    if ([token isEqual:@"center"]) return offset + extent * 0.5;
    if ([token isEqual:@"right"] || [token isEqual:@"bottom"]) return offset + extent;
    return offset + token.doubleValue * ([token hasSuffix:@"%"] ? extent / 100.0 : 1.0);
}

static CGPoint SvgOrigin(NSDictionary *style) {
    if (!style[@"transform-origin"]) return CGPointZero;
    NSArray<NSString *> *tokens = SvgTokens(style[@"transform-origin"], @"\\S+");
    NSString *h = tokens.firstObject, *v = tokens.count > 1 ? tokens[1] : @"center";
    if ([@[@"top", @"bottom"] containsObject:h] || [@[@"left", @"right"] containsObject:v]) {
        NSString *tmp = h; h = v; v = tmp;
    }
    BOOL fillBox = [style[@"transform-box"] isEqual:@"fill-box"];
    double w = [style[@"width"] doubleValue], ht = [style[@"height"] doubleValue];
    double r = [style[@"r"] doubleValue];
    double rx = [style[@"rx"] doubleValue] ?: r, ry = [style[@"ry"] doubleValue] ?: r;
    double left = w ? [style[@"x"] doubleValue] : [style[@"cx"] doubleValue] - rx;
    double top = ht ? [style[@"y"] doubleValue] : [style[@"cy"] doubleValue] - ry;
    return CGPointMake(SvgCoord(h, fillBox ? left : 0, w ?: 2 * rx),
                       SvgCoord(v, fillBox ? top : 0, ht ?: 2 * ry));
}

static NSArray *SvgTransformOps(NSString *value) {
    NSMutableArray *ops = [NSMutableArray array];
    for (NSString *fn in SvgTokens(value ?: @"", @"[a-zA-Z]+\\([^()]*\\)")) {
        NSUInteger open = [fn rangeOfString:@"("].location;
        NSString *name = [fn substringToIndex:open].lowercaseString;
        NSArray<NSString *> *args = SvgTokens([fn substringFromIndex:open + 1], @"[^,\\s)]+");
        if (!args.count) continue;
        NSString *first = args[0];
        double a = first.doubleValue, b = args.count > 1 ? [args[1] doubleValue] : 0;
        if ([name hasPrefix:@"translate"] || [name hasPrefix:@"scale"]) {
            BOOL sc = [name hasPrefix:@"scale"];
            double idv = sc ? 1.0 : 0.0;
            if ([name hasSuffix:@"y"]) { b = a; a = idv; }
            else if ([name hasSuffix:@"x"]) b = idv;
            else if (args.count == 1 && sc) b = a;
            [ops addObject:@[sc ? @"scale" : @"translate", @(a), @(b)]];
        } else if ([@[@"rotate", @"skewx", @"skewy"] containsObject:name]) {
            double ang = a * ([first hasSuffix:@"rad"] ? 1.0 : [first hasSuffix:@"turn"] ? 2 * M_PI : M_PI / 180.0);
            if (args.count == 3) [ops addObject:@[@"translate", @(b), @([args[2] doubleValue])]];
            [ops addObject:@[name, @(ang), @0]];
            if (args.count == 3) [ops addObject:@[@"translate", @(-b), @(-[args[2] doubleValue])]];
        } else if ([name isEqual:@"matrix"] && args.count == 6) {
            [ops addObject:[@[name] arrayByAddingObjectsFromArray:args]];
        }
    }
    return ops;
}

static NSString *SvgMatrixString(NSArray *from, NSArray *to, double frac, CGPoint origin) {
    CGAffineTransform m = CGAffineTransformMakeTranslation(origin.x, origin.y);
    NSUInteger count = MAX(from.count, to.count);
    for (NSUInteger i = 0; i < count; i++) {
        NSArray *bef = i < from.count ? from[i] : nil;
        NSArray *aft = i < to.count ? to[i] : nil;
        if (bef && aft && ![bef[0] isEqual:aft[0]]) {
            if (frac < 0.5) aft = bef; else bef = aft;
        }
        NSString *name = bef[0] ?: aft[0];
        BOOL sc = [name isEqual:@"scale"], aff = [name isEqual:@"matrix"];
        double vals[6];
        for (NSUInteger c = 0; c < (aff ? 6 : 2); c++) {
            double neu = sc || (aff && (c == 0 || c == 3));
            double s = bef ? [bef[c + 1] doubleValue] : neu;
            double e = aft ? [aft[c + 1] doubleValue] : neu;
            vals[c] = s + (e - s) * frac;
        }
        if (sc) m = CGAffineTransformScale(m, vals[0], vals[1]);
        else if ([name isEqual:@"translate"]) m = CGAffineTransformTranslate(m, vals[0], vals[1]);
        else if ([name isEqual:@"rotate"]) m = CGAffineTransformRotate(m, vals[0]);
        else {
            CGAffineTransform op = aff
                ? CGAffineTransformMake(vals[0], vals[1], vals[2], vals[3], vals[4], vals[5])
                : CGAffineTransformMake(1, [name isEqual:@"skewy"] ? tan(vals[0]) : 0,
                                        [name isEqual:@"skewx"] ? tan(vals[0]) : 0, 1, 0, 0);
            m = CGAffineTransformConcat(op, m);
        }
    }
    m = CGAffineTransformTranslate(m, -origin.x, -origin.y);
    if (!isfinite(m.a + m.b + m.c + m.d + m.tx + m.ty)) return nil;
    return [NSString stringWithFormat:@"matrix(%.9g %.9g %.9g %.9g %.9g %.9g)", m.a, m.b, m.c, m.d, m.tx, m.ty];
}

NSString *LCOrbitSvgStaticTransformMatrix(NSString *transform, NSString *origin) {
    NSArray *ops = SvgTransformOps(transform);
    CGPoint piv = origin.length ? SvgOrigin(@{@"transform-origin": origin}) : CGPointZero;
    return SvgMatrixString(ops, ops, 0, piv);
}

static NSArray *SvgParseColor(NSString *color) {
    if ([color hasPrefix:@"rgb("]) {
        NSArray *ch = SvgTokens([color substringFromIndex:4], @"[^,\\s)]+");
        if (ch.count == 3) return ch;
    }
    if (![color hasPrefix:@"#"] || (color.length != 4 && color.length != 7)) return nil;
    unsigned int rgb = 0;
    NSScanner *sc = [NSScanner scannerWithString:[color substringFromIndex:1]];
    if (![sc scanHexInt:&rgb] || !sc.isAtEnd) return nil;
    if (color.length == 4) return @[@(((rgb >> 8) & 15) * 17), @(((rgb >> 4) & 15) * 17), @((rgb & 15) * 17)];
    return @[@((rgb >> 16) & 255), @((rgb >> 8) & 255), @(rgb & 255)];
}

static id SvgAnimVal(NSString *prop, NSString *val) {
    if ([prop isEqual:@"transform"]) return SvgTransformOps(val);
    if ([prop isEqual:@"fill"] || [prop isEqual:@"stroke"]) return SvgParseColor(val) ?: val;
    if ([prop isEqual:@"visibility"]) return val;
    return @(val.doubleValue / ([val hasSuffix:@"%"] ? 100.0 : 1.0));
}

static NSString *SvgBlend(NSString *prop, id from, id to, double frac, CGPoint origin) {
    if ([prop isEqual:@"transform"]) return SvgMatrixString(from, to, frac, origin);
    if ([prop isEqual:@"visibility"] && frac > 0 && frac < 1 &&
        ([from isEqual:@"visible"] || [to isEqual:@"visible"])) return @"visible";
    if ([from isKindOfClass:NSNumber.class]) {
        double v = [from doubleValue] + ([to doubleValue] - [from doubleValue]) * frac;
        if ([prop hasSuffix:@"opacity"]) v = fmin(1.0, fmax(0.0, v));
        return isfinite(v) ? [NSString stringWithFormat:@"%.9g", v] : nil;
    }
    if ([from isKindOfClass:NSString.class] || [to isKindOfClass:NSString.class]) {
        id chosen = frac < 0.5 ? from : to;
        if ([chosen isKindOfClass:NSString.class]) return chosen;
        from = to = chosen;
    }
    unsigned rgb = 0;
    for (NSUInteger c = 0; c < 3; c++) {
        double s = [from[c] doubleValue], e = [to[c] doubleValue];
        rgb = (rgb << 8) | (unsigned)round(fmin(255.0, fmax(0.0, s + (e - s) * frac)));
    }
    return [NSString stringWithFormat:@"#%06X", rgb];
}

static NSDictionary *SvgKeyframes(NSString *body) {
    NSDictionary *defaults = @{@"transform":@"none", @"opacity":@"1", @"fill":@"#000", @"stroke":@"none",
                               @"fill-opacity":@"1", @"stroke-opacity":@"1", @"stroke-dashoffset":@"0",
                               @"stroke-width":@"1", @"visibility":@"visible"};
    NSMutableDictionary *props = [NSMutableDictionary dictionary], *easings = [NSMutableDictionary dictionary];
    for (NSString *frame in SvgTokens(body, @"[^{}]+\\{[^{}]*\\}")) {
        NSArray<NSString *> *parts = [[frame substringToIndex:frame.length - 1] componentsSeparatedByString:@"{"];
        NSMutableArray<NSNumber *> *offsets = [NSMutableArray array];
        for (NSString *lbl in SvgList(parts[0])) {
            double off = [lbl isEqual:@"to"] ? 1 : [lbl isEqual:@"from"] ? 0 : [lbl hasSuffix:@"%"] ? lbl.doubleValue / 100.0 : -1;
            if (off >= 0 && off <= 1) [offsets addObject:@(off)];
        }
        for (NSString *decl in [parts[1] componentsSeparatedByString:@";"]) {
            NSArray<NSString *> *pair = [decl componentsSeparatedByString:@":"];
            if (pair.count != 2) continue;
            NSString *k = SvgTrim(pair[0]).lowercaseString, *v = SvgTrim(pair[1]);
            if (!v.length) continue;
            if ([k isEqual:@"animation-timing-function"]) {
                OrbitSvgEasing e = SvgEase(v);
                for (NSNumber *o in offsets) easings[o] = e;
            } else if (defaults[k]) {
                if (!props[k]) props[k] = [NSMutableDictionary dictionary];
                id parsed = SvgAnimVal(k, v);
                for (NSNumber *o in offsets) props[k][o] = parsed;
            }
        }
    }
    NSMutableDictionary *channels = [NSMutableDictionary dictionary];
    for (NSString *k in props) {
        NSDictionary *vals = props[k];
        NSArray<NSNumber *> *offs = [vals.allKeys sortedArrayUsingSelector:@selector(compare:)];
        channels[k] = ^OrbitSvgChannel(NSDictionary *style, OrbitSvgEasing easing, CGPoint origin) {
            id base = SvgAnimVal(k, [style[k] description] ?: defaults[k]);
            return ^NSString *(double prog) {
                NSUInteger nxt = [offs indexOfObject:@(prog) inSortedRange:NSMakeRange(0, offs.count)
                    options:NSBinarySearchingInsertionIndex usingComparator:^NSComparisonResult(NSNumber *a, NSNumber *b) {
                        return [a compare:b];
                    }];
                if (nxt < offs.count && offs[nxt].doubleValue == prog && prog < 1.0) nxt++;
                NSNumber *lo = nxt ? offs[nxt - 1] : @0, *hi = nxt < offs.count ? offs[nxt] : @1;
                double span = hi.doubleValue - lo.doubleValue;
                OrbitSvgEasing curve = (OrbitSvgEasing)easings[lo] ?: easing;
                double frac = span ? curve((prog - lo.doubleValue) / span) : 1.0;
                return SvgBlend(k, vals[lo] ?: base, vals[hi] ?: base, frac, origin);
            };
        };
    }
    return channels;
}

static double SvgSeconds(NSString *tok, NSDictionary *style) {
    if ([tok hasPrefix:@"var("] && [tok hasSuffix:@")"]) {
        NSArray<NSString *> *p = [[tok substringWithRange:NSMakeRange(4, tok.length - 5)] componentsSeparatedByString:@","];
        tok = style[SvgTrim(p[0])] ?: (p.count > 1 ? SvgTrim(p[1]) : nil);
    }
    return tok.doubleValue / ([tok hasSuffix:@"ms"] ? 1000.0 : 1.0);
}

static NSDictionary *SvgAnimOptions(NSString *shorthand) {
    NSMutableDictionary *opts = [NSMutableDictionary dictionary];
    for (NSString *tok in SvgTokens(shorthand, @"[\\w.-]+(?:\\([^()]*\\))?")) {
        NSScanner *sc = [NSScanner scannerWithString:tok];
        if ([sc scanDouble:NULL] && [tok hasSuffix:@"s"]) opts[opts[@"duration"] ? @"delay" : @"duration"] = tok;
        else if (sc.isAtEnd || [tok isEqual:@"infinite"]) opts[@"iteration-count"] = tok;
        else if ([@[@"reverse", @"alternate", @"alternate-reverse", @"normal"] containsObject:tok]) opts[@"direction"] = tok;
        else if ([@[@"both", @"backwards", @"forwards", @"none"] containsObject:tok]) opts[@"fill-mode"] = tok;
        else if ([@[@"paused", @"running"] containsObject:tok]) opts[@"play-state"] = tok;
        else if ([@[@"linear", @"ease", @"ease-in", @"ease-out", @"ease-in-out", @"step-start", @"step-end"] containsObject:tok]
                 || [tok hasPrefix:@"steps("] || [tok hasPrefix:@"cubic-bezier("]) opts[@"timing-function"] = tok;
        else opts[@"name"] = tok;
    }
    return opts;
}

NSDictionary<NSString *, id> *LCOrbitSvgExtractKeyframesFromCSS(NSMutableString *cleanCSS) {
    NSRegularExpression *comments = [NSRegularExpression regularExpressionWithPattern:@"/\\*.*?\\*/"
        options:NSRegularExpressionDotMatchesLineSeparators error:nil];
    [comments replaceMatchesInString:cleanCSS options:0 range:NSMakeRange(0, cleanCSS.length) withTemplate:@""];
    NSRegularExpression *kfRe = [NSRegularExpression regularExpressionWithPattern:
        @"@(?:-webkit-)?keyframes\\s+([\\w-]+)\\s*\\{((?:[^{}]|\\{[^{}]*\\})*)\\}" options:0 error:nil];
    NSMutableDictionary *kfMap = [NSMutableDictionary dictionary];
    for (NSTextCheckingResult *m in [kfRe matchesInString:cleanCSS options:0 range:NSMakeRange(0, cleanCSS.length)]) {
        kfMap[[cleanCSS substringWithRange:[m rangeAtIndex:1]]] = SvgKeyframes([cleanCSS substringWithRange:[m rangeAtIndex:2]]);
    }
    [kfRe replaceMatchesInString:cleanCSS options:0 range:NSMakeRange(0, cleanCSS.length) withTemplate:@""];
    return kfMap;
}

NSArray<LCOrbitSvgSampleBlock> *LCOrbitSvgBuildTracks(NSDictionary *merged,
                                                      NSDictionary *kfMap,
                                                      double *inoutLongest) {
    if (!merged[@"animation"] && !merged[@"animation-name"]) return nil;
    NSString *(^resVar)(NSString *) = ^NSString *(NSString *val) {
        if (![val containsString:@"var("]) return val;
        NSRegularExpression *vr = [NSRegularExpression regularExpressionWithPattern:@"var\\(\\s*--delay\\s*(?:,\\s*([^()]+))?\\)" options:0 error:NULL];
        NSString *rep = merged[@"--delay"] ? [NSRegularExpression escapedTemplateForString:merged[@"--delay"]] : @"$1";
        return [vr stringByReplacingMatchesInString:val options:0 range:NSMakeRange(0, val.length) withTemplate:rep];
    };
    NSArray *sh = SvgList(resVar(merged[@"animation"]));
    NSMutableDictionary *ov = [NSMutableDictionary dictionary];
    for (NSString *k in merged) if ([k hasPrefix:@"animation-"]) {
        NSArray *it = SvgList(resVar(merged[k]));
        if (it.count) ov[[k substringFromIndex:10]] = it;
    }
    NSUInteger cnt = [ov[@"name"] count] ?: sh.count;
    NSMutableArray<LCOrbitSvgSampleBlock> *track = [NSMutableArray array];
    for (NSUInteger i = 0; i < cnt; i++) {
        NSMutableDictionary *opts = [SvgAnimOptions(sh.count ? sh[i % sh.count] : @"") mutableCopy];
        for (NSString *k in ov) { NSArray *it = ov[k]; opts[k] = it[i % it.count]; }
        NSDictionary *fr = kfMap[opts[@"name"] ?: @""];
        if (!fr.count) continue;
        double dur = SvgSeconds(opts[@"duration"], merged), del = SvgSeconds(opts[@"delay"], merged);
        NSString *iter = opts[@"iteration-count"] ?: @"1";
        double ic = [iter isEqual:@"infinite"] ? INFINITY : iter.doubleValue;
        if (!isfinite(dur) || !isfinite(del) || dur < 0 || ic < 0 || !isfinite(dur + fmax(0, del))) continue;
        if (inoutLongest) *inoutLongest = fmax(*inoutLongest, dur + fmax(0, del));
        BOOL back = [opts[@"fill-mode"] isEqual:@"both"] || [opts[@"fill-mode"] isEqual:@"backwards"];
        BOOL fwd = [opts[@"fill-mode"] isEqual:@"both"] || [opts[@"fill-mode"] isEqual:@"forwards"];
        BOOL alt = [opts[@"direction"] hasPrefix:@"alternate"], rev = [opts[@"direction"] hasSuffix:@"reverse"];
        BOOL paused = [opts[@"play-state"] isEqual:@"paused"];
        OrbitSvgEasing eas = SvgEase(opts[@"timing-function"]);
        CGPoint orig = SvgOrigin(merged);
        NSMutableDictionary *chs = [NSMutableDictionary dictionary];
        for (NSString *p in fr) chs[p] = ((OrbitSvgBind)fr[p])(merged, eas, orig);
        [track addObject:^(double time, NSMutableDictionary *outA) {
            double el = (paused ? 0 : time) - del;
            double cyc = dur > 0 ? el / dur : 0;
            BOOL fin = el >= 0 && (!dur || cyc >= ic);
            if ((el < 0 && !back) || (fin && !fwd)) return;
            if (el < 0) cyc = 0;
            if (fin) cyc = isfinite(ic) ? ic : 1;
            if (!isfinite(cyc)) return;
            double itn = fin && cyc > 0 ? ceil(cyc) - 1 : floor(cyc);
            double pr = cyc - itn;
            if (rev != (alt && fmod(itn, 2) == 1)) pr = 1.0 - pr;
            for (NSString *p in chs) { NSString *v = ((OrbitSvgChannel)chs[p])(pr); if (v) outA[p] = v; }
        }];
    }
    return track.count ? track.copy : nil;
}
