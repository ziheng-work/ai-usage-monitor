#import "UsageCollector.h"

@implementation UsageSnapshot
@end

@implementation UsageCollector

+ (NSMutableDictionary<NSString *, NSDictionary *> *)codexFileCache {
    static NSMutableDictionary<NSString *, NSDictionary *> *cache = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        cache = [NSMutableDictionary dictionary];
    });
    return cache;
}

+ (NSDateFormatter *)todayFormatter {
    static NSDateFormatter *fmt = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        fmt = [[NSDateFormatter alloc] init];
        fmt.dateFormat = @"yyyy-MM-dd";
        fmt.timeZone = [NSTimeZone localTimeZone];
    });
    return fmt;
}

+ (nullable NSDate *)parseISO8601:(NSString *)str {
    if (![str isKindOfClass:[NSString class]] || str.length == 0) return nil;
    static NSISO8601DateFormatter *fmtWithFrac = nil;
    static NSISO8601DateFormatter *fmtBasic = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        fmtWithFrac = [[NSISO8601DateFormatter alloc] init];
        fmtWithFrac.formatOptions = NSISO8601DateFormatWithInternetDateTime | NSISO8601DateFormatWithFractionalSeconds;
        fmtBasic = [[NSISO8601DateFormatter alloc] init];
        fmtBasic.formatOptions = NSISO8601DateFormatWithInternetDateTime;
    });
    NSDate *d = [fmtWithFrac dateFromString:str];
    if (!d) d = [fmtBasic dateFromString:str];
    return d;
}

+ (nullable id)readJSONAtPath:(NSString *)path {
    NSData *data = [NSData dataWithContentsOfFile:path];
    if (!data) return nil;
    return [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
}

+ (NSString *)poolKeyForModelLabel:(NSString *)label {
    NSString *lower = label.lowercaseString;
    if ([lower containsString:@"gemini"] || [lower containsString:@"orchestrator"]) {
        return @"Gemini 4";
    }
    if ([lower containsString:@"claude"]) {
        return @"Claude 5.5";
    }
    NSArray<NSString *> *parts = [label componentsSeparatedByString:@" "];
    if (parts.count >= 2) {
        return [NSString stringWithFormat:@"%@ %@", parts[0], parts[1]];
    }
    return label.length > 0 ? label : @"Other";
}

+ (NSDictionary *)collectAntigravity {
    NSString *home = NSHomeDirectory();
    NSString *baseDir = [home stringByAppendingPathComponent:@"Library/Application Support/Antigravity Context Monitor"];
    NSString *statePath = [baseDir stringByAppendingPathComponent:@"state-v1.json"];

    NSDictionary *state = [self readJSONAtPath:statePath];
    if (![state isKindOfClass:[NSDictionary class]]) {
        return @{
            @"available": @NO,
            @"status": @"未检测到 Antigravity Context Monitor 数据",
            @"pools": @[]
        };
    }

    NSDictionary *global = [state[@"global"] isKindOfClass:[NSDictionary class]] ? state[@"global"] : @{};
    NSString *tier = [global[@"cachedTierName"] isKindOfClass:[NSString class]] ? global[@"cachedTierName"] : @"";
    NSString *plan = [global[@"cachedPlanName"] isKindOfClass:[NSString class]] ? global[@"cachedPlanName"] : @"";
    NSString *planDisplay = tier.length > 0 ? tier : (plan.length > 0 ? plan : @"Antigravity");

    // Group cachedModelConfigs into pools
    NSArray *configs = [global[@"cachedModelConfigs"] isKindOfClass:[NSArray class]] ? global[@"cachedModelConfigs"] : @[];
    NSMutableArray<NSString *> *poolOrder = [NSMutableArray array];
    NSMutableDictionary<NSString *, NSMutableDictionary *> *poolMap = [NSMutableDictionary dictionary];

    for (id item in configs) {
        if (![item isKindOfClass:[NSDictionary class]]) continue;
        NSString *label = [item[@"label"] isKindOfClass:[NSString class]] ? item[@"label"] : @"";
        NSDictionary *qi = [item[@"quotaInfo"] isKindOfClass:[NSDictionary class]] ? item[@"quotaInfo"] : nil;
        if (!qi) continue;

        NSNumber *remFracNum = [qi[@"remainingFraction"] isKindOfClass:[NSNumber class]] ? qi[@"remainingFraction"] : nil;
        if (!remFracNum) continue;

        double remPct = MAX(0.0, MIN(100.0, remFracNum.doubleValue * 100.0));
        NSString *resetStr = [qi[@"resetTime"] isKindOfClass:[NSString class]] ? qi[@"resetTime"] : @"";
        NSDate *resetDate = [self parseISO8601:resetStr];
        double resetEpoch = resetDate ? resetDate.timeIntervalSince1970 : 0;

        NSString *poolName = [self poolKeyForModelLabel:label];
        NSMutableDictionary *existing = poolMap[poolName];
        if (!existing) {
            [poolOrder addObject:poolName];
            poolMap[poolName] = [@{
                @"name": poolName,
                @"remainingPct": @(round(remPct * 10.0) / 10.0),
                @"usedPct": @(round((100.0 - remPct) * 10.0) / 10.0),
                @"resetAt": @(resetEpoch),
                @"modelCount": @1
            } mutableCopy];
        } else {
            double cur = [existing[@"remainingPct"] doubleValue];
            if (remPct < cur) {
                existing[@"remainingPct"] = @(round(remPct * 10.0) / 10.0);
                existing[@"usedPct"] = @(round((100.0 - remPct) * 10.0) / 10.0);
            }
            if ([existing[@"resetAt"] doubleValue] == 0 && resetEpoch > 0) {
                existing[@"resetAt"] = @(resetEpoch);
            }
            existing[@"modelCount"] = @([existing[@"modelCount"] integerValue] + 1);
        }
    }

    NSMutableArray *pools = [NSMutableArray array];
    for (NSString *key in poolOrder) {
        [pools addObject:poolMap[key]];
    }

    // Read telemetry-v2/manifest.json + daily-ledger-active for today's usage
    NSString *telemetryDir = [baseDir stringByAppendingPathComponent:@"telemetry-v2"];
    NSString *manifestPath = [telemetryDir stringByAppendingPathComponent:@"manifest.json"];
    NSDictionary *manifest = [self readJSONAtPath:manifestPath];

    NSInteger todayCalls = 0;
    long long todayInput = 0;
    long long todayOutput = 0;
    long long todayThinking = 0;
    long long todayCacheRead = 0;
    double todayCost = 0.0;
    double lastUpdatedEpoch = 0;

    if ([manifest isKindOfClass:[NSDictionary class]]) {
        NSNumber *committedMs = [manifest[@"committedAtMs"] isKindOfClass:[NSNumber class]] ? manifest[@"committedAtMs"] : nil;
        if (committedMs) {
            lastUpdatedEpoch = committedMs.doubleValue / 1000.0;
        }
        NSDictionary *shards = [manifest[@"shardPaths"] isKindOfClass:[NSDictionary class]] ? manifest[@"shardPaths"] : @{};
        NSString *dlRel = [shards[@"telemetry-v2/daily-ledger-active.json"] isKindOfClass:[NSString class]] ? shards[@"telemetry-v2/daily-ledger-active.json"] : nil;
        if (dlRel.length > 0) {
            NSDictionary *dl = [self readJSONAtPath:[telemetryDir stringByAppendingPathComponent:dlRel]];
            NSDictionary *val = [dl[@"value"] isKindOfClass:[NSDictionary class]] ? dl[@"value"] : nil;
            NSDictionary *dls = [val[@"dailyLedgerState"] isKindOfClass:[NSDictionary class]] ? val[@"dailyLedgerState"] : nil;
            NSString *dateKey = [dls[@"dateKey"] isKindOfClass:[NSString class]] ? dls[@"dateKey"] : @"";
            NSString *todayKey = [[self todayFormatter] stringFromDate:[NSDate date]];
            if ([dateKey isEqualToString:todayKey]) {
                NSDictionary *accounts = [dls[@"accounts"] isKindOfClass:[NSDictionary class]] ? dls[@"accounts"] : @{};
                for (id acctVal in accounts.allValues) {
                    if (![acctVal isKindOfClass:[NSDictionary class]]) continue;
                    todayCalls += [acctVal[@"totalCalls"] integerValue];
                    todayInput += [acctVal[@"totalInputTokens"] longLongValue];
                    todayOutput += [acctVal[@"totalOutputTokens"] longLongValue];
                    todayThinking += [acctVal[@"totalThinkingTokens"] longLongValue];
                    todayCacheRead += [acctVal[@"totalCacheRead"] longLongValue];
                    todayCost += [acctVal[@"totalEstimatedCost"] doubleValue];
                }
            }
        }
    }

    if (lastUpdatedEpoch == 0) {
        NSDictionary *attrs = [[NSFileManager defaultManager] attributesOfItemAtPath:statePath error:nil];
        NSDate *mtime = attrs[NSFileModificationDate];
        if (mtime) lastUpdatedEpoch = mtime.timeIntervalSince1970;
    }

    long long todayTotalTokens = todayInput + todayOutput + todayCacheRead;

    return @{
        @"available": @YES,
        @"plan": planDisplay,
        @"pools": pools,
        @"todayCalls": @(todayCalls),
        @"todayTotalTokens": @(todayTotalTokens),
        @"todayInputTokens": @(todayInput),
        @"todayOutputTokens": @(todayOutput),
        @"todayThinkingTokens": @(todayThinking),
        @"todayCacheRead": @(todayCacheRead),
        @"todayCostUsd": @(round(todayCost * 100.0) / 100.0),
        @"updatedAt": @(lastUpdatedEpoch)
    };
}

+ (nullable NSDictionary *)scanLastTokenCountInData:(NSData *)data {
    if (!data || data.length == 0) return nil;
    NSString *content = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
    if (!content) return nil;

    NSArray<NSString *> *lines = [content componentsSeparatedByCharactersInSet:[NSCharacterSet newlineCharacterSet]];
    for (NSInteger i = (NSInteger)lines.count - 1; i >= 0; i--) {
        NSString *line = lines[i];
        if (line.length < 20) continue;
        if ([line rangeOfString:@"\"token_count\""].location == NSNotFound) continue;
        NSData *ld = [line dataUsingEncoding:NSUTF8StringEncoding];
        if (!ld) continue;
        NSDictionary *obj = [NSJSONSerialization JSONObjectWithData:ld options:0 error:nil];
        if (![obj isKindOfClass:[NSDictionary class]]) continue;
        if (![obj[@"type"] isEqualToString:@"event_msg"]) continue;
        NSDictionary *payload = [obj[@"payload"] isKindOfClass:[NSDictionary class]] ? obj[@"payload"] : nil;
        if (![payload[@"type"] isEqualToString:@"token_count"]) continue;
        return obj;
    }
    return nil;
}

+ (nullable NSDictionary *)extractLastTokenCountFromFile:(NSString *)path mtime:(NSDate *)mtime size:(unsigned long long)fileSize {
    NSMutableDictionary *cache = [self codexFileCache];
    NSDictionary *cached = cache[path];
    double mtimeSec = mtime ? mtime.timeIntervalSince1970 : 0;

    if (cached &&
        [cached[@"size"] unsignedLongLongValue] == fileSize &&
        fabs([cached[@"mtime"] doubleValue] - mtimeSec) < 0.001) {
        id ev = cached[@"event"];
        return [ev isKindOfClass:[NSDictionary class]] ? ev : nil;
    }

    NSDictionary *result = nil;
    // Fast path: for files > 512 KB, read only the last 512 KB tail first
    const unsigned long long tailLimit = 512ULL * 1024ULL;
    if (fileSize > tailLimit) {
        NSFileHandle *fh = [NSFileHandle fileHandleForReadingAtPath:path];
        if (fh) {
            @try {
                [fh seekToFileOffset:(fileSize - tailLimit)];
                NSData *tailData = [fh readDataToEndOfFile];
                result = [self scanLastTokenCountInData:tailData];
            } @catch (NSException *ex) {
                result = nil;
            }
            [fh closeFile];
        }
    }
    if (!result) {
        NSData *fullData = [NSData dataWithContentsOfFile:path];
        result = [self scanLastTokenCountInData:fullData];
    }

    // Keep cache bounded
    if (cache.count > 200) {
        [cache removeAllObjects];
    }
    cache[path] = @{
        @"mtime": @(mtimeSec),
        @"size": @(fileSize),
        @"event": result ?: [NSNull null]
    };
    return result;
}

+ (NSDictionary *)collectCodex {
    NSString *home = NSHomeDirectory();
    NSString *sessionsDir = [home stringByAppendingPathComponent:@".codex/sessions"];
    NSFileManager *fm = [NSFileManager defaultManager];

    BOOL isDir = NO;
    if (![fm fileExistsAtPath:sessionsDir isDirectory:&isDir] || !isDir) {
        return @{
            @"available": @NO,
            @"status": @"未检测到 Codex 会话目录 (~/.codex/sessions)"
        };
    }

    // Enumerate .jsonl files with mtime and fileSize
    NSMutableArray<NSDictionary *> *files = [NSMutableArray array];
    NSDirectoryEnumerator *en = [fm enumeratorAtURL:[NSURL fileURLWithPath:sessionsDir]
                         includingPropertiesForKeys:@[NSURLContentModificationDateKey, NSURLFileSizeKey, NSURLIsRegularFileKey]
                                            options:NSDirectoryEnumerationSkipsHiddenFiles
                                       errorHandler:nil];
    for (NSURL *url in en) {
        if (![url.pathExtension isEqualToString:@"jsonl"]) continue;
        NSNumber *isReg = nil;
        [url getResourceValue:&isReg forKey:NSURLIsRegularFileKey error:nil];
        if (!isReg.boolValue) continue;
        NSDate *mtime = nil;
        NSNumber *fsize = nil;
        [url getResourceValue:&mtime forKey:NSURLContentModificationDateKey error:nil];
        [url getResourceValue:&fsize forKey:NSURLFileSizeKey error:nil];
        [files addObject:@{
            @"path": url.path,
            @"mtime": mtime ?: [NSDate distantPast],
            @"size": fsize ?: @0
        }];
    }

    if (files.count == 0) {
        return @{
            @"available": @NO,
            @"status": @"暂无 Codex 使用记录"
        };
    }

    // Sort newest first
    [files sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
        return [b[@"mtime"] compare:a[@"mtime"]];
    }];

    // Today's date directory prefix: ~/.codex/sessions/YYYY/MM/DD/
    NSCalendar *cal = [NSCalendar currentCalendar];
    NSDate *now = [NSDate date];
    NSDateComponents *comps = [cal components:(NSCalendarUnitYear | NSCalendarUnitMonth | NSCalendarUnitDay) fromDate:now];
    NSString *todayPrefix = [sessionsDir stringByAppendingPathComponent:
        [NSString stringWithFormat:@"%04ld/%02ld/%02ld/", (long)comps.year, (long)comps.month, (long)comps.day]];
    NSString *todayKey = [[self todayFormatter] stringFromDate:now];

    // Always scan ALL files from today's directory + top 20 most recently modified files overall
    NSMutableSet<NSString *> *candidatePaths = [NSMutableSet set];
    NSMutableArray<NSDictionary *> *candidates = [NSMutableArray array];
    NSInteger topCount = 0;
    for (NSDictionary *f in files) {
        NSString *path = f[@"path"];
        BOOL isTodayDir = [path hasPrefix:todayPrefix];
        if (isTodayDir || topCount < 20) {
            if (![candidatePaths containsObject:path]) {
                [candidatePaths addObject:path];
                [candidates addObject:f];
            }
            if (!isTodayDir) topCount++;
        }
    }

    NSDictionary *latestEvent = nil;
    NSDate *latestEventDate = nil;
    NSInteger todaySessions = 0;
    long long todayTotalTokens = 0;
    long long todayCachedTokens = 0;

    for (NSDictionary *f in candidates) {
        NSString *path = f[@"path"];
        NSDictionary *ev = [self extractLastTokenCountFromFile:path
                                                         mtime:f[@"mtime"]
                                                          size:[f[@"size"] unsignedLongLongValue]];
        if (!ev) continue;

        NSDate *evDate = [self parseISO8601:ev[@"timestamp"]] ?: f[@"mtime"];
        NSDictionary *payload = ev[@"payload"];
        NSDictionary *rl = [payload[@"rate_limits"] isKindOfClass:[NSDictionary class]] ? payload[@"rate_limits"] : nil;

        if (rl != nil && (latestEvent == nil || [evDate compare:latestEventDate] == NSOrderedDescending)) {
            latestEvent = ev;
            latestEventDate = evDate;
        }

        BOOL isTodayEvent = [path hasPrefix:todayPrefix] || [[[self todayFormatter] stringFromDate:evDate] isEqualToString:todayKey];
        if (isTodayEvent) {
            NSDictionary *info = [payload[@"info"] isKindOfClass:[NSDictionary class]] ? payload[@"info"] : nil;
            NSDictionary *tot = [info[@"total_token_usage"] isKindOfClass:[NSDictionary class]] ? info[@"total_token_usage"] : nil;
            if (tot) {
                todaySessions++;
                todayTotalTokens += [tot[@"total_tokens"] longLongValue];
                todayCachedTokens += [tot[@"cached_input_tokens"] longLongValue];
            }
        }
    }

    if (!latestEvent) {
        return @{
            @"available": @NO,
            @"status": @"未在会话中找到用量事件"
        };
    }

    NSDictionary *payload = latestEvent[@"payload"];
    NSDictionary *rl = [payload[@"rate_limits"] isKindOfClass:[NSDictionary class]] ? payload[@"rate_limits"] : @{};
    NSDictionary *pri = [rl[@"primary"] isKindOfClass:[NSDictionary class]] ? rl[@"primary"] : nil;
    NSDictionary *sec = [rl[@"secondary"] isKindOfClass:[NSDictionary class]] ? rl[@"secondary"] : nil;

    double nowEpoch = [[NSDate date] timeIntervalSince1970];

    NSDictionary *(^buildWindow)(NSDictionary *, NSString *) = ^NSDictionary *(NSDictionary *w, NSString *fallbackName) {
        if (!w) return nil;
        double usedPct = [w[@"used_percent"] doubleValue];
        double resetsAt = [w[@"resets_at"] doubleValue];
        NSInteger winMin = [w[@"window_minutes"] integerValue];
        BOOL expired = (resetsAt > 0 && resetsAt <= nowEpoch);
        double effectiveUsed = expired ? 0.0 : MAX(0.0, MIN(100.0, usedPct));
        double effectiveRem = round((100.0 - effectiveUsed) * 10.0) / 10.0;
        return @{
            @"name": fallbackName,
            @"remainingPct": @(effectiveRem),
            @"usedPct": @(round(effectiveUsed * 10.0) / 10.0),
            @"resetAt": @(resetsAt),
            @"windowMinutes": @(winMin),
            @"expired": @(expired)
        };
    };

    NSMutableArray *windows = [NSMutableArray array];
    NSDictionary *w1 = buildWindow(pri, @"5h 窗口");
    if (w1) [windows addObject:w1];
    NSDictionary *w2 = buildWindow(sec, @"7天周限额");
    if (w2) [windows addObject:w2];

    // Latest context window
    NSDictionary *info = [payload[@"info"] isKindOfClass:[NSDictionary class]] ? payload[@"info"] : @{};
    NSDictionary *lastUsage = [info[@"last_token_usage"] isKindOfClass:[NSDictionary class]] ? info[@"last_token_usage"] : @{};
    long long lastInput = [lastUsage[@"input_tokens"] longLongValue];
    long long ctxWindow = [info[@"model_context_window"] longLongValue];
    double ctxPct = (ctxWindow > 0) ? MIN(100.0, round(((double)lastInput / (double)ctxWindow) * 1000.0) / 10.0) : 0.0;

    return @{
        @"available": @YES,
        @"windows": windows,
        @"todaySessions": @(todaySessions),
        @"todayTotalTokens": @(todayTotalTokens),
        @"todayCachedTokens": @(todayCachedTokens),
        @"contextUsedTokens": @(lastInput),
        @"contextWindowTokens": @(ctxWindow),
        @"contextPct": @(ctxPct),
        @"updatedAt": @(latestEventDate ? latestEventDate.timeIntervalSince1970 : 0)
    };
}

+ (NSArray<NSDictionary *> *)collectExternalProviders {
    NSString *home = NSHomeDirectory();
    NSString *configDir = [home stringByAppendingPathComponent:@".config/ai-usage-monitor"];
    NSString *providersDir = [configDir stringByAppendingPathComponent:@"providers"];
    NSFileManager *fm = [NSFileManager defaultManager];

    BOOL isDir = NO;
    if (![fm fileExistsAtPath:providersDir isDirectory:&isDir] || !isDir) {
        return @[];
    }

    NSArray<NSString *> *entries = [[fm contentsOfDirectoryAtPath:providersDir error:nil]
                                    sortedArrayUsingSelector:@selector(localizedStandardCompare:)];
    if (entries.count == 0) return @[];

    double nowEpoch = [[NSDate date] timeIntervalSince1970];
    NSMutableArray<NSDictionary *> *result = [NSMutableArray array];

    for (NSString *filename in entries) {
        if (![filename hasSuffix:@".provider.json"]) continue;
        NSString *fullPath = [providersDir stringByAppendingPathComponent:filename];
        NSDictionary *raw = [self readJSONAtPath:fullPath];
        if (![raw isKindOfClass:[NSDictionary class]]) continue;

        NSString *pid = [raw[@"id"] isKindOfClass:[NSString class]] ? raw[@"id"] : [filename stringByReplacingOccurrencesOfString:@".provider.json" withString:@""];
        NSString *name = [raw[@"name"] isKindOfClass:[NSString class]] ? raw[@"name"] : pid;
        NSString *badge = [raw[@"badge"] isKindOfClass:[NSString class]] ? raw[@"badge"] : @"Custom";
        NSString *accent = [raw[@"accent"] isKindOfClass:[NSString class]] ? raw[@"accent"] : @"#a78bfa";
        BOOL available = [raw[@"available"] isKindOfClass:[NSNumber class]] ? [raw[@"available"] boolValue] : YES;
        NSString *status = [raw[@"status"] isKindOfClass:[NSString class]] ? raw[@"status"] : @"";
        NSString *footerLeft = [raw[@"footerLeft"] isKindOfClass:[NSString class]] ? raw[@"footerLeft"] : @"";
        NSString *footerRight = [raw[@"footerRight"] isKindOfClass:[NSString class]] ? raw[@"footerRight"] : @"";
        double updatedAt = [raw[@"updatedAt"] isKindOfClass:[NSNumber class]] ? [raw[@"updatedAt"] doubleValue] : 0;

        if (updatedAt == 0) {
            NSDictionary *attrs = [fm attributesOfItemAtPath:fullPath error:nil];
            NSDate *mtime = attrs[NSFileModificationDate];
            if (mtime) updatedAt = mtime.timeIntervalSince1970;
        }

        NSMutableArray<NSDictionary *> *meters = [NSMutableArray array];
        NSArray *rawMeters = [raw[@"meters"] isKindOfClass:[NSArray class]] ? raw[@"meters"] : @[];
        for (id m in rawMeters) {
            if (![m isKindOfClass:[NSDictionary class]]) continue;
            NSString *mName = [m[@"name"] isKindOfClass:[NSString class]] ? m[@"name"] : @"配额";
            double remPct = [m[@"remainingPct"] isKindOfClass:[NSNumber class]] ? [m[@"remainingPct"] doubleValue] : 0.0;
            double resetAt = [m[@"resetAt"] isKindOfClass:[NSNumber class]] ? [m[@"resetAt"] doubleValue] : 0.0;
            BOOL expired = (resetAt > 0 && resetAt <= nowEpoch);
            double effectiveRem = expired ? 100.0 : MAX(0.0, MIN(100.0, remPct));
            [meters addObject:@{
                @"name": mName,
                @"remainingPct": @(round(effectiveRem * 10.0) / 10.0),
                @"resetAt": @(resetAt),
                @"expired": @(expired)
            }];
        }

        [result addObject:@{
            @"id": pid,
            @"name": name,
            @"badge": badge,
            @"accent": accent,
            @"available": @(available),
            @"status": status,
            @"meters": meters,
            @"footerLeft": footerLeft,
            @"footerRight": footerRight,
            @"updatedAt": @(updatedAt)
        }];
    }
    return result;
}

+ (UsageSnapshot *)collectSnapshot {
    NSDictionary *ag = [self collectAntigravity];
    NSDictionary *cx = [self collectCodex];
    NSArray<NSDictionary *> *ext = [self collectExternalProviders];

    NSString *agStr = @"--";
    if ([ag[@"available"] boolValue]) {
        NSArray *pools = ag[@"pools"];
        if (pools.count > 0) {
            double minRem = 100.0;
            for (NSDictionary *p in pools) {
                minRem = MIN(minRem, [p[@"remainingPct"] doubleValue]);
            }
            agStr = [NSString stringWithFormat:@"%.0f%%", minRem];
        }
    }

    NSString *cxStr = @"--";
    if ([cx[@"available"] boolValue]) {
        NSArray *wins = cx[@"windows"];
        if (wins.count > 0) {
            double priRem = [wins[0][@"remainingPct"] doubleValue];
            cxStr = [NSString stringWithFormat:@"%.0f%%", priRem];
        }
    }

    UsageSnapshot *snap = [[UsageSnapshot alloc] init];
    snap.payload = @{
        @"collectedAt": @([[NSDate date] timeIntervalSince1970]),
        @"antigravity": ag,
        @"codex": cx,
        @"providers": ext
    };
    snap.menuBarTitle = [NSString stringWithFormat:@"AG %@ · CX %@", agStr, cxStr];
    return snap;
}

@end
