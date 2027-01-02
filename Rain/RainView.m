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
        self.layer.backgroundColor = [[NSColor blackColor] CGColor];
        [self setAnimationTimeInterval:1.0 / 60.0];
        [self setupMetal];
    }
    return self;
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
        : NSMakeRect(0, 0, 1280, 800);
    
    self.metalView = [[MTKView alloc] initWithFrame:initialFrame device:device];
    self.metalView.wantsLayer = YES;
    self.metalView.layer.backgroundColor = [[NSColor blackColor] CGColor];
    self.metalView.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    self.metalView.autoResizeDrawable = YES;
    self.metalView.colorPixelFormat = MTLPixelFormatBGRA8Unorm;
    self.metalView.clearColor = MTLClearColorMake(0.0, 0.0, 0.0, 1.0);
    
    self.metalView.enableSetNeedsDisplay = NO;
    self.metalView.paused = YES;
    
    NSBundle *saverBundle = [NSBundle bundleForClass:[self class]];
    self.renderer = [[RainRenderer alloc] initWithMetalKitView:self.metalView bundle:saverBundle];
    
    if (self.renderer) {
        self.metalView.delegate = self.renderer;
        [self addSubview:self.metalView];
    }
}

- (void)syncMetalFrameAndDraw
{
    if (!self.metalView) {
        [self setupMetal];
    }
    
    if (self.bounds.size.width > 0 && self.bounds.size.height > 0) {
        if (!NSEqualRects(self.metalView.frame, self.bounds)) {
            self.metalView.frame = self.bounds;
        }
        
        CGFloat scale = self.window.backingScaleFactor ?: 2.0;
        CGSize targetDrawableSize = CGSizeMake(self.bounds.size.width * scale, self.bounds.size.height * scale);
        if (!CGSizeEqualToSize(self.metalView.drawableSize, targetDrawableSize)) {
            self.metalView.drawableSize = targetDrawableSize;
        }
        
        if (self.window) {
            [self.metalView draw];
        }
    }
}

- (void)layout
{
    [super layout];
    [self syncMetalFrameAndDraw];
}

- (void)setFrameSize:(NSSize)newSize
{
    [super setFrameSize:newSize];
    [self syncMetalFrameAndDraw];
}

- (void)viewDidMoveToWindow
{
    [super viewDidMoveToWindow];
    if (self.window) {
        [self syncMetalFrameAndDraw];
    }
}

- (void)startAnimation
{
    [super startAnimation];
    [self.renderer reloadSettings];
    [self syncMetalFrameAndDraw];
}

- (void)animateOneFrame
{
    [self syncMetalFrameAndDraw];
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

