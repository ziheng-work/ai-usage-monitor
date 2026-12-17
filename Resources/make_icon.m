#import <Cocoa/Cocoa.h>

static NSImage *renderIcon(int px) {
    CGFloat s = (CGFloat)px;
    NSImage *img = [[NSImage alloc] initWithSize:NSMakeSize(s, s)];
    [img lockFocus];
    CGContextRef ctx = [[NSGraphicsContext currentContext] CGContext];

    CGRect rect = CGRectMake(0, 0, s, s);
    CGFloat pad = s * 0.08;
    CGRect cardRect = CGRectInset(rect, pad, pad);
    CGFloat radius = s * 0.22;

    CGPathRef path = CGPathCreateWithRoundedRect(cardRect, radius, radius, NULL);
    CGContextSaveGState(ctx);
    CGContextAddPath(ctx, path);
    CGContextClip(ctx);

    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGFloat bgComps[] = {
        0.06, 0.08, 0.15, 1.0,
        0.11, 0.16, 0.27, 1.0
    };
    CGFloat locs[] = {0.0, 1.0};
    CGGradientRef grad = CGGradientCreateWithColorComponents(cs, bgComps, locs, 2);
    CGContextDrawLinearGradient(ctx, grad, CGPointMake(0, s), CGPointMake(s, 0), 0);
    CGGradientRelease(grad);

    CGFloat glowComps[] = {
        0.24, 0.56, 0.98, 0.28,
        0.06, 0.08, 0.15, 0.0
    };
    CGGradientRef rgrad = CGGradientCreateWithColorComponents(cs, glowComps, locs, 2);
    CGContextDrawRadialGradient(ctx, rgrad, CGPointMake(s * 0.35, s * 0.65), 0, CGPointMake(s * 0.35, s * 0.65), s * 0.55, 0);
    CGGradientRelease(rgrad);
    CGColorSpaceRelease(cs);
    CGContextRestoreGState(ctx);

    // Border
    CGContextSetRGBStrokeColor(ctx, 1, 1, 1, 0.15);
    CGContextSetLineWidth(ctx, MAX(1.0, s * 0.012));
    CGContextAddPath(ctx, path);
    CGContextStrokePath(ctx);
    CGPathRelease(path);

    CGPoint center = CGPointMake(s / 2.0, s / 2.0);
    CGFloat outerR = s * 0.28;
    CGFloat innerR = s * 0.175;
    CGFloat lw = s * 0.068;

    CGContextSetLineCap(ctx, kCGLineCapRound);

    // Outer track & arc (Antigravity - Cyan/Blue)
    CGContextSetRGBStrokeColor(ctx, 0.35, 0.68, 1.0, 0.18);
    CGContextSetLineWidth(ctx, lw);
    CGContextAddArc(ctx, center.x, center.y, outerR, 0, M_PI * 2, 0);
    CGContextStrokePath(ctx);

    CGContextSetRGBStrokeColor(ctx, 0.30, 0.72, 1.0, 1.0);
    CGContextSetLineWidth(ctx, lw);
    CGContextAddArc(ctx, center.x, center.y, outerR, M_PI * 0.5, M_PI * 0.5 - M_PI * 1.65, 1);
    CGContextStrokePath(ctx);

    // Inner track & arc (Codex - Emerald)
    CGContextSetRGBStrokeColor(ctx, 0.20, 0.86, 0.62, 0.18);
    CGContextSetLineWidth(ctx, lw * 0.88);
    CGContextAddArc(ctx, center.x, center.y, innerR, 0, M_PI * 2, 0);
    CGContextStrokePath(ctx);

    CGContextSetRGBStrokeColor(ctx, 0.20, 0.88, 0.62, 1.0);
    CGContextSetLineWidth(ctx, lw * 0.88);
    CGContextAddArc(ctx, center.x, center.y, innerR, M_PI * 0.5, M_PI * 0.5 - M_PI * 1.25, 1);
    CGContextStrokePath(ctx);

    // Center dot
    CGFloat dotR = s * 0.045;
    CGContextSetRGBFillColor(ctx, 0.95, 0.98, 1.0, 0.95);
    CGContextFillEllipseInRect(ctx, CGRectMake(center.x - dotR, center.y - dotR, dotR * 2, dotR * 2));

    [img unlockFocus];
    return img;
}

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        NSString *outDir = argc > 1 ? [NSString stringWithUTF8String:argv[1]] : @"AppIcon.iconset";
        [[NSFileManager defaultManager] createDirectoryAtPath:outDir withIntermediateDirectories:YES attributes:nil error:nil];

        struct { int px; const char *name; } specs[] = {
            {16, "icon_16x16.png"}, {32, "icon_16x16@2x.png"},
            {32, "icon_32x32.png"}, {64, "icon_32x32@2x.png"},
            {128, "icon_128x128.png"}, {256, "icon_128x128@2x.png"},
            {256, "icon_256x256.png"}, {512, "icon_256x256@2x.png"},
            {512, "icon_512x512.png"}, {1024, "icon_512x512@2x.png"}
        };
        for (int i = 0; i < 10; i++) {
            NSImage *img = renderIcon(specs[i].px);
            NSBitmapImageRep *rep = [NSBitmapImageRep imageRepWithData:[img TIFFRepresentation]];
            NSData *png = [rep representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
            NSString *path = [outDir stringByAppendingPathComponent:[NSString stringWithUTF8String:specs[i].name]];
            [png writeToFile:path atomically:YES];
        }
    }
    return 0;
}
