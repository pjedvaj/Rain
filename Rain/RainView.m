#import "RainView.h"
#import <MetalKit/MetalKit.h>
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
        [self setAnimationTimeInterval:1.0 / 60.0];
        [self setupMetal];
    }
    return self;
}

- (void)setupMetal
{
    id<MTLDevice> device = MTLCreateSystemDefaultDevice();
    if (!device) {
        return;
    }
    
    // Početni okvir nikad ne smije biti 0x0 pri automatskom pokretanju nakon 1 minute
    NSRect initialFrame = (self.bounds.size.width > 0 && self.bounds.size.height > 0)
        ? self.bounds
        : NSMakeRect(0, 0, 800, 600);
    
    self.metalView = [[MTKView alloc] initWithFrame:initialFrame device:device];
    self.metalView.wantsLayer = YES;
    self.metalView.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    self.metalView.autoResizeDrawable = YES;
    self.metalView.colorPixelFormat = MTLPixelFormatBGRA8Unorm;
    self.metalView.clearColor = MTLClearColorMake(0.0, 0.0, 0.0, 1.0);
    self.metalView.preferredFramesPerSecond = 60;
    
    // Prirodni Metal render loop (CVDisplayLink)
    self.metalView.enableSetNeedsDisplay = NO;
    self.metalView.paused = NO;
    
    NSBundle *saverBundle = [NSBundle bundleForClass:[self class]];
    self.renderer = [[RainRenderer alloc] initWithMetalKitView:self.metalView bundle:saverBundle];
    
    if (self.renderer) {
        self.metalView.delegate = self.renderer;
        [self addSubview:self.metalView];
    }
}

- (void)layout
{
    [super layout];
    if (self.bounds.size.width > 0 && self.bounds.size.height > 0) {
        self.metalView.frame = self.bounds;
    }
}

- (void)setFrameSize:(NSSize)newSize
{
    [super setFrameSize:newSize];
    if (newSize.width > 0 && newSize.height > 0) {
        self.metalView.frame = self.bounds;
    }
}

- (void)viewDidMoveToWindow
{
    [super viewDidMoveToWindow];
    if (self.window) {
        if (self.bounds.size.width > 0 && self.bounds.size.height > 0) {
            self.metalView.frame = self.bounds;
        }
        self.metalView.paused = NO;
    } else {
        self.metalView.paused = YES;
    }
}

- (void)startAnimation
{
    [super startAnimation];
    if (self.bounds.size.width > 0 && self.bounds.size.height > 0) {
        self.metalView.frame = self.bounds;
    }
    [self.renderer reloadSettings];
    self.metalView.paused = NO;
}

- (void)stopAnimation
{
    self.metalView.paused = YES;
    [super stopAnimation];
}

- (void)drawRect:(NSRect)rect
{
    [super drawRect:rect];
}

- (void)animateOneFrame
{
    // Osigurava da okvir prati puni ekran ako ga macOS naknadno poveća
    if (self.bounds.size.width > 0 && self.bounds.size.height > 0) {
        if (!NSEqualSizes(self.metalView.frame.size, self.bounds.size)) {
            self.metalView.frame = self.bounds;
        }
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

