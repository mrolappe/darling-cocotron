/*
 * Copyright (C) 2026 Marco Rolappe
 *
 * Darling shows a Metal layer on a native surface of its own only while the
 * drawables have that surface's size in pixels, and composites it with the
 * window's layers otherwise. The surface can come to fit the drawables without
 * another write of drawableSize: the layer is resized, or the window learns the
 * scale of its output after the application set the size. The layer has to move
 * to the surface then.
 *
 * This test sets a drawableSize of twice the view's size, resizes the view to
 * fit it, and checks the way the layer is shown before and after (the private
 * -presentsThroughSwapchain of Darling's CAMetalLayer).
 *
 * Needs a display (X11 or Wayland) and a Metal device. Prints SKIP and exits 0
 * without a device, or where no layer gets a surface at all.
 */
#import <AppKit/AppKit.h>
#import <Metal/Metal.h>
#import <QuartzCore/QuartzCore.h>
#include <stdio.h>

static id<MTLDevice> device;
static id<MTLCommandQueue> queue;

@interface MetalView : NSView
@end

@implementation MetalView
- (CALayer *)makeBackingLayer
{
	CAMetalLayer *layer = [CAMetalLayer layer];
	layer.device = device;
	return layer;
}
@end

static void present(CAMetalLayer *layer)
{
	// frames drive the render passes that decide how the layer is shown
	for (int i = 0; i < 4; i++) {
		@autoreleasepool {
			[[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.2]];
			id<CAMetalDrawable> drawable = [layer nextDrawable];
			if (drawable == nil)
				continue;
			MTLRenderPassDescriptor *pass = [MTLRenderPassDescriptor renderPassDescriptor];
			pass.colorAttachments[0].texture = drawable.texture;
			pass.colorAttachments[0].loadAction = MTLLoadActionClear;
			pass.colorAttachments[0].storeAction = MTLStoreActionStore;
			pass.colorAttachments[0].clearColor = MTLClearColorMake(1, 0, 0, 1);
			id<MTLCommandBuffer> buffer = [queue commandBuffer];
			[[buffer renderCommandEncoderWithDescriptor: pass] endEncoding];
			[buffer presentDrawable: drawable];
			[buffer commit];
		}
	}
	[[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.3]];
}

static BOOL onSurface(CAMetalLayer *layer)
{
	SEL sel = @selector(presentsThroughSwapchain);
	if (![layer respondsToSelector: sel])
		return NO;
	return ((BOOL (*)(id, SEL)) [layer methodForSelector: sel])(layer, sel);
}

static int check(const char *name, CAMetalLayer *layer, BOOL expected)
{
	BOOL seen = onSurface(layer);
	printf("%s %s: path %s (expected %s)\n", seen == expected ? "PASS" : "FAIL", name,
	       seen ? "surface" : "composited", expected ? "surface" : "composited");
	return seen != expected;
}

int main(void)
{
	setvbuf(stdout, NULL, _IONBF, 0);
	@autoreleasepool {
		device = MTLCreateSystemDefaultDevice();
		if (device == nil) {
			printf("SKIP: no Metal device\n");
			return 0;
		}
		queue = [device newCommandQueue];

		[NSApplication sharedApplication];
		if ([[NSUserDefaults standardUserDefaults] boolForKey: @"CAMetalLayerForceOpenGL"]) {
			printf("SKIP: CAMetalLayerForceOpenGL is set\n");
			return 0;
		}
		NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 400, 300)
		                                               styleMask: NSWindowStyleMaskBorderless
		                                                 backing: NSBackingStoreBuffered
		                                                   defer: NO];
		NSView *root = [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 400, 300)];
		root.wantsLayer = YES;
		window.contentView = root;
		MetalView *view = [[MetalView alloc] initWithFrame: NSMakeRect(20, 20, 120, 100)];
		view.wantsLayer = YES;
		[root addSubview: view];
		CAMetalLayer *layer = (CAMetalLayer *) view.layer;
		[window orderFront: nil];
		[[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 1]];

		CGFloat scale = window.backingScaleFactor;
		layer.drawableSize = CGSizeMake(120 * scale, 100 * scale);
		present(layer);
		if (!onSurface(layer)) {
			printf("SKIP: no layer gets a native surface here (scale %.2f)\n", scale);
			return 0;
		}

		layer.drawableSize = CGSizeMake(240 * scale, 200 * scale);
		present(layer);
		int failures = check("drawables twice the view", layer, NO);

		[view setFrameSize: NSMakeSize(240, 200)];
		present(layer);
		failures += check("view resized to the drawables", layer, YES);

		[window orderOut: nil];
		printf(failures ? "FAILED\n" : "OK\n");
		return failures ? 1 : 0;
	}
}
