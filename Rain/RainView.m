#import "RainView.h"
#import <MetalKit/MetalKit.h>
#import <IOKit/ps/IOPowerSources.h>
#import <IOKit/ps/IOPSKeys.h>
#import "Rain-Swift.h"

@interface RainView ()
@property (nonatomic, strong) MTKView *metalView;
@property (nonatomic, strong) RainRenderer *renderer;
@end

@implementation RainView

- (instancetype)initWithFrame:(NSRect)frame isPreview:(BOOL)isPreview
{
    self = [super initWithFrame:frame isPreview:isPreview];
    if (self) {
        self.wantsLayer = YES;
        self.layer.backgroundColor = [[NSColor blackColor] CGColor];
        [self setAnimationTimeInterval:1.0 / 30.0];
        [self setupMetal];
    }
    return self;
}

- (BOOL)isOnBatteryPower
{
    CFTypeRef blob = IOPSCopyPowerSourcesInfo();
    if (!blob) return NO;
    
    CFStringRef source = IOPSGetProvidingPowerSourceType(blob);
    BOOL onBattery = (source != NULL && CFEqual(source, CFSTR(kIOPSBatteryPowerValue)));
    CFRelease(blob);
    return onBattery;
}

- (NSInteger)targetFPS
{
    if (self.isPreview) {
        return 30;
    }
    return [self isOnBatteryPower] ? 30 : 60;
}

- (void)setupMetal
{
    if (self.metalView) {
        return;
    }
    
    id<MTLDevice> device = MTLCreateSystemDefaultDevice();
    if (!device) {
        return;
    }
    
    NSRect initialFrame = (self.bounds.size.width > 0 && self.bounds.size.height > 0)
        ? self.bounds
        : NSMakeRect(0, 0, 320, 200);
    
    self.metalView = [[MTKView alloc] initWithFrame:initialFrame device:device];
    self.metalView.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    self.metalView.autoResizeDrawable = NO;
    self.metalView.colorPixelFormat = MTLPixelFormatBGRA8Unorm;
    self.metalView.clearColor = MTLClearColorMake(0.0, 0.0, 0.0, 1.0);
    self.metalView.preferredFramesPerSecond = [self targetFPS];
    self.metalView.enableSetNeedsDisplay = NO;
    self.metalView.paused = YES;
    
    NSBundle *saverBundle = [NSBundle bundleForClass:[self class]];
    self.renderer = [[RainRenderer alloc] initWithMetalKitView:self.metalView
                                                        bundle:saverBundle
                                                     isPreview:self.isPreview];
    
    if (self.renderer) {
        self.metalView.delegate = self.renderer;
        [self addSubview:self.metalView];
        [self updateDrawableSize];
    }
}

- (void)updateDrawableSize
{
    if (!self.metalView) return;
    
    CGFloat w = self.bounds.size.width;
    CGFloat h = self.bounds.size.height;
    if (w <= 0 || h <= 0) return;
    
    if (!NSEqualRects(self.metalView.frame, self.bounds)) {
        self.metalView.frame = self.bounds;
    }
    
    // U preview prozoru koristimo 1x skalu radi uštede memorije i baterije
    CGFloat scale = self.isPreview ? 1.0 : (self.window.backingScaleFactor ?: 2.0);
    CGSize targetSize = CGSizeMake(floor(w * scale), floor(h * scale));
    
    if (targetSize.width > 0 && targetSize.height > 0 &&
        !CGSizeEqualToSize(self.metalView.drawableSize, targetSize)) {
        self.metalView.drawableSize = targetSize;
    }
}

- (void)layout
{
    [super layout];
    [self updateDrawableSize];
}

- (void)viewDidMoveToWindow
{
    [super viewDidMoveToWindow];
    [self updateDrawableSize];
    if (self.window && self.isAnimating) {
        self.metalView.paused = NO;
    }
}

- (void)startAnimation
{
    [super startAnimation];
    if (!self.metalView) {
        [self setupMetal];
    }
    self.metalView.preferredFramesPerSecond = [self targetFPS];
    [self updateDrawableSize];
    [self.renderer reloadSettings];
    self.metalView.paused = NO;
}

- (void)stopAnimation
{
    self.metalView.paused = YES;
    [super stopAnimation];
}

- (void)animateOneFrame
{
    // Provjeri da drawableSize nije ostao na 0 ako je prozor naknadno dobio dimenzije
    if (self.metalView.drawableSize.width <= 0 || self.metalView.drawableSize.height <= 0) {
        [self updateDrawableSize];
    }
}

- (BOOL)hasConfigureSheet
{
    return YES;
}

- (NSWindow *)configureSheet
{
    return [RainConfigureController createSheetWindow];
}

@end

