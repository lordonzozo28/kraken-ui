#include "view.h"

#import <AppKit/AppKit.h>
#import <CoreText/CoreText.h>
#import <IOSurface/IOSurface.h>
#import <ImageIO/ImageIO.h>
#import <Metal/Metal.h>
#import <QuartzCore/CAMetalLayer.h>
#include <SDL3/SDL.h>
#include <SDL3/SDL_metal.h>
#include <bsm/libbsm.h>
#include <mach/mach.h>
#include <servers/bootstrap.h>
#include <stdio.h>
#include <string.h>
#include <unistd.h>

#define SURFACES 96
#define SIDE_MAX 16384

struct view_picture {
	id<MTLTexture> tex; /* with smaller levels, for small tiles */
};

/* A picture's memory, in the game that sent it. */
struct surface {
	pid_t pid;
	uint32_t generation, index;
	id<MTLTexture> tex;
};

static id<MTLDevice> g_dev;
static id<MTLCommandQueue> g_queue;
static id<MTLRenderPipelineState> g_picture_pipe, g_fill_pipe;
static id<MTLSamplerState> g_samp;
static CAMetalLayer *g_layer;
static mach_port_t g_port = MACH_PORT_NULL;
static struct surface g_surfaces[SURFACES];
static NSMutableDictionary<NSString *, id<MTLTexture>> *g_texts;

/* the frame being drawn */
static id<MTLCommandBuffer> g_cmd;
static id<MTLRenderCommandEncoder> g_enc;
static id<CAMetalDrawable> g_drawable;
static id<MTLTexture> g_out;
static float g_w, g_h;

static NSString *const SHADER =
	@"#include <metal_stdlib>\n"
	 "using namespace metal;\n"
	 "struct V { float4 pos [[position]]; float2 uv; };\n"
	 "vertex V vs(uint i [[vertex_id]], constant float4 &r [[buffer(0)]]) {\n"
	 "  float2 c = float2(i & 1, i >> 1);\n"
	 "  V o; o.uv = c;\n"
	 "  float2 p = r.xy + c * r.zw;\n"
	 "  o.pos = float4(p.x * 2 - 1, 1 - p.y * 2, 0, 1);\n"
	 "  return o; }\n"
	 "fragment float4 picture(V v [[stage_in]], texture2d<float> t"
	 " [[texture(0)]], sampler s [[sampler(0)]], constant float4 &c"
	 " [[buffer(0)]]) { return float4(t.sample(s, v.uv).rgb * c.rgb, 1); }\n"
	 "fragment float4 fill(V v [[stage_in]], texture2d<float> t"
	 " [[texture(0)]], sampler s [[sampler(0)]], constant float4 &c"
	 " [[buffer(0)]]) { float a = is_null_texture(t) ? 1 :"
	 " t.sample(s, v.uv).a; return float4(c.rgb, c.a * a); }\n";

static id<MTLRenderPipelineState> make_pipe(id<MTLLibrary> lib, NSString *fs)
{
	MTLRenderPipelineDescriptor *d =
		[[MTLRenderPipelineDescriptor new] autorelease];
	MTLRenderPipelineColorAttachmentDescriptor *c = d.colorAttachments[0];
	NSError *err = nil;

	d.vertexFunction = [[lib newFunctionWithName:@"vs"] autorelease];
	d.fragmentFunction = [[lib newFunctionWithName:fs] autorelease];
	c.pixelFormat = MTLPixelFormatBGRA8Unorm;
	c.blendingEnabled = YES;
	c.sourceRGBBlendFactor = MTLBlendFactorSourceAlpha;
	c.destinationRGBBlendFactor = MTLBlendFactorOneMinusSourceAlpha;
	id<MTLRenderPipelineState> p =
		[g_dev newRenderPipelineStateWithDescriptor:d error:&err];

	if (!p)
		fprintf(stderr, "[wall] %s\n",
			err.localizedDescription.UTF8String);
	return p;
}

int view_init(void *window, const char *wall)
{
	char service[64];

	if (!wall_service(wall, service, sizeof(service)) ||
	    bootstrap_check_in(bootstrap_port, service, &g_port) !=
		    KERN_SUCCESS) {
		fprintf(stderr, "[wall] the name %s is taken\n", wall);
		return 0;
	}
	/* games send a set each when they connect: do not refuse any */
	mach_port_limits_t room = { MACH_PORT_QLIMIT_LARGE };

	mach_port_set_attributes(mach_task_self(), g_port,
				 MACH_PORT_LIMITS_INFO, (mach_port_info_t)&room,
				 MACH_PORT_LIMITS_INFO_COUNT);
	@autoreleasepool {
		NSError *err = nil;

		g_dev = MTLCreateSystemDefaultDevice();
		g_queue = [g_dev newCommandQueue];
		g_texts = [NSMutableDictionary new];
		id<MTLLibrary> lib =
			[[g_dev newLibraryWithSource:SHADER
					     options:nil
					       error:&err] autorelease];

		if (!lib) {
			fprintf(stderr, "[wall] %s\n",
				err.localizedDescription.UTF8String);
			return 0;
		}
		g_picture_pipe = make_pipe(lib, @"picture");
		g_fill_pipe = make_pipe(lib, @"fill");
		MTLSamplerDescriptor *sd =
			[[MTLSamplerDescriptor new] autorelease];

		sd.minFilter = sd.magFilter = MTLSamplerMinMagFilterLinear;
		sd.mipFilter = MTLSamplerMipFilterLinear;
		g_samp = [g_dev newSamplerStateWithDescriptor:sd];
		if (window) {
			SDL_MetalView v =
				SDL_Metal_CreateView((SDL_Window *)window);

			g_layer = v ? (CAMetalLayer *)SDL_Metal_GetLayer(v) :
				      nil;
			g_layer.device = g_dev;
			g_layer.pixelFormat = MTLPixelFormatBGRA8Unorm;
			g_layer.framebufferOnly = NO;
		}
	}
	return g_picture_pipe && g_fill_pipe && (!window || g_layer);
}

/* ---- the games' pictures ------------------------------------------------- */

struct port_msg {
	mach_msg_header_t head;
	mach_msg_body_t body;
	mach_msg_port_descriptor_t port;
	struct wall_surface s;
	mach_msg_audit_trailer_t trailer;
};

static struct surface *surface_find(pid_t pid, uint32_t generation,
				    uint32_t index)
{
	for (int i = 0; i < SURFACES; ++i)
		if (g_surfaces[i].tex && g_surfaces[i].pid == pid &&
		    g_surfaces[i].generation == generation &&
		    g_surfaces[i].index == index)
			return &g_surfaces[i];
	return NULL;
}

static void surface_clear(struct surface *s)
{
	[s->tex release];
	memset(s, 0, sizeof(*s));
}

static void surface_add(pid_t pid, const struct wall_surface *ws,
			mach_port_t port)
{
	IOSurfaceRef io = IOSurfaceLookupFromMachPort(port);
	struct surface *slot = NULL;

	if (!io)
		return;
	/* a game's older pictures end with the first of the new ones */
	for (int i = 0; i < SURFACES; ++i) {
		struct surface *s = &g_surfaces[i];

		if (s->tex && s->pid == pid &&
		    (s->generation != ws->generation || s->index == ws->index))
			surface_clear(s);
		if (!s->tex && !slot)
			slot = s;
	}
	size_t w = IOSurfaceGetWidth(io), h = IOSurfaceGetHeight(io);

	if (slot && w && h && w <= SIDE_MAX && h <= SIDE_MAX &&
	    IOSurfaceGetPixelFormat(io) == 'BGRA') {
		MTLTextureDescriptor *d = [MTLTextureDescriptor
			texture2DDescriptorWithPixelFormat:MTLPixelFormatBGRA8Unorm
						     width:w
						    height:h
						 mipmapped:NO];

		d.usage = MTLTextureUsageShaderRead;
		slot->tex = [g_dev newTextureWithDescriptor:d
						  iosurface:io
						      plane:0];
		slot->pid = pid;
		slot->generation = ws->generation, slot->index = ws->index;
	}
	CFRelease(io);
}

void view_surfaces(void)
{
	mach_msg_option_t opt =
		MACH_RCV_MSG | MACH_RCV_TIMEOUT |
		MACH_RCV_TRAILER_TYPE(MACH_MSG_TRAILER_FORMAT_0) |
		MACH_RCV_TRAILER_ELEMENTS(MACH_RCV_TRAILER_AUDIT);

	for (;;) {
		struct port_msg m;
		kern_return_t r;

		memset(&m, 0, sizeof(m));
		r = mach_msg(&m.head, opt, 0, sizeof(m), g_port, 0,
			     MACH_PORT_NULL);
		if (r == MACH_RCV_TOO_LARGE)
			continue;
		if (r != KERN_SUCCESS)
			return;
		if ((m.head.msgh_bits & MACH_MSGH_BITS_COMPLEX) &&
		    m.head.msgh_size == offsetof(struct port_msg, trailer) &&
		    m.body.msgh_descriptor_count == 1 &&
		    m.port.type == MACH_MSG_PORT_DESCRIPTOR &&
		    m.s.index < WALL_PICTURES &&
		    audit_token_to_euid(m.trailer.msgh_audit) == geteuid())
			surface_add(audit_token_to_pid(m.trailer.msgh_audit),
				    &m.s, m.port.name);
		mach_msg_destroy(&m.head);
	}
}

void view_forget(pid_t pid)
{
	for (int i = 0; i < SURFACES; ++i)
		if (g_surfaces[i].tex && g_surfaces[i].pid == pid)
			surface_clear(&g_surfaces[i]);
}

int view_take(struct view_picture **p, pid_t pid, uint32_t generation,
	      uint32_t index, void (*done)(void *arg), void *arg)
{
	struct surface *s = surface_find(pid, generation, index);

	if (!s)
		return 0;
	@autoreleasepool {
		NSUInteger w = s->tex.width, h = s->tex.height;

		if (!*p)
			*p = calloc(1, sizeof(**p));
		if (!*p)
			return 0;
		if (!(*p)->tex || (*p)->tex.width != w ||
		    (*p)->tex.height != h) {
			MTLTextureDescriptor *d = [MTLTextureDescriptor
				texture2DDescriptorWithPixelFormat:
					MTLPixelFormatBGRA8Unorm
							     width:w
							    height:h
							 mipmapped:YES];

			d.storageMode = MTLStorageModePrivate;
			[(*p)->tex release];
			(*p)->tex = [g_dev newTextureWithDescriptor:d];
		}
		id<MTLCommandBuffer> c = [g_queue commandBuffer];
		id<MTLBlitCommandEncoder> b = [c blitCommandEncoder];

		[b copyFromTexture:s->tex
			      sourceSlice:0
			      sourceLevel:0
			     sourceOrigin:MTLOriginMake(0, 0, 0)
			       sourceSize:MTLSizeMake(w, h, 1)
				toTexture:(*p)->tex
			 destinationSlice:0
			 destinationLevel:0
			destinationOrigin:MTLOriginMake(0, 0, 0)];
		if ((*p)->tex.mipmapLevelCount > 1)
			[b generateMipmapsForTexture:(*p)->tex];
		[b endEncoding];
		[c addCompletedHandler:^(id<MTLCommandBuffer> cb) {
			(void)cb;
			done(arg);
		}];
		[c commit];
	}
	return 1;
}

void view_drop(struct view_picture *p)
{
	if (!p)
		return;
	[p->tex release];
	free(p);
}

void view_size(const struct view_picture *p, float *w, float *h)
{
	*w = p ? (float)p->tex.width : 0;
	*h = p ? (float)p->tex.height : 0;
}

/* ---- drawing ------------------------------------------------------------- */

int view_begin(int w, int h)
{
	if (w <= 0 || h <= 0)
		return 0;
	if (g_layer) {
		if ((int)g_layer.drawableSize.width != w ||
		    (int)g_layer.drawableSize.height != h)
			g_layer.drawableSize = CGSizeMake(w, h);
		@autoreleasepool {
			g_drawable = [[g_layer nextDrawable] retain];
		}
		if (!g_drawable)
			return 0;
		g_out = [g_drawable.texture retain];
	} else {
		static id<MTLTexture> own;

		if (!own || (int)own.width != w || (int)own.height != h) {
			MTLTextureDescriptor *d = [MTLTextureDescriptor
				texture2DDescriptorWithPixelFormat:
					MTLPixelFormatBGRA8Unorm
							     width:(NSUInteger)w
							    height:(NSUInteger)h
							 mipmapped:NO];

			d.usage = MTLTextureUsageRenderTarget;
			d.storageMode = MTLStorageModePrivate;
			[own release];
			own = [g_dev newTextureWithDescriptor:d];
		}
		g_out = [own retain];
	}
	g_w = (float)w, g_h = (float)h;
	@autoreleasepool {
		MTLRenderPassDescriptor *p =
			[MTLRenderPassDescriptor renderPassDescriptor];

		p.colorAttachments[0].texture = g_out;
		p.colorAttachments[0].loadAction = MTLLoadActionClear;
		p.colorAttachments[0].storeAction = MTLStoreActionStore;
		p.colorAttachments[0].clearColor =
			MTLClearColorMake(0.03, 0.03, 0.04, 1);
		g_cmd = [[g_queue commandBuffer] retain];
		g_enc = [[g_cmd renderCommandEncoderWithDescriptor:p] retain];
	}
	[g_enc setFragmentSamplerState:g_samp atIndex:0];
	return 1;
}

static void quad(id<MTLRenderPipelineState> pipe, id<MTLTexture> tex,
		 struct rect r, const float colour[4])
{
	float at[4] = { r.x / g_w, r.y / g_h, r.w / g_w, r.h / g_h };

	[g_enc setRenderPipelineState:pipe];
	[g_enc setVertexBytes:at length:sizeof(at) atIndex:0];
	[g_enc setFragmentBytes:colour length:4 * sizeof(float) atIndex:0];
	[g_enc setFragmentTexture:tex atIndex:0];
	[g_enc drawPrimitives:MTLPrimitiveTypeTriangleStrip
		  vertexStart:0
		  vertexCount:4];
}

static void unpack(uint32_t rgba, float out[4])
{
	for (int i = 0; i < 4; ++i)
		out[i] = (float)(rgba >> (24 - 8 * i) & 255) / 255.0f;
}

void view_draw(const struct view_picture *p, struct rect r, float light)
{
	float c[4] = { light, light, light, 1 };

	if (p && p->tex)
		quad(g_picture_pipe, p->tex, r, c);
}

void view_fill(struct rect r, uint32_t rgba)
{
	float c[4];

	unpack(rgba, c);
	quad(g_fill_pipe, nil, r, c);
}

/* A line of text as a mask, kept: the wall has only a few. */
static id<MTLTexture> text_texture(const char *s, float px)
{
	NSString *key = [NSString stringWithFormat:@"%.1f %s", px, s];
	id<MTLTexture> t = key ? g_texts[key] : nil;

	if (t || !key)
		return t;
	NSString *str = [NSString stringWithUTF8String:s];
	NSFont *font = [NSFont systemFontOfSize:px * 0.75
					 weight:NSFontWeightSemibold];
	NSAttributedString *as = [[[NSAttributedString alloc]
		initWithString:str ? str : @""
		    attributes:@{
			    NSFontAttributeName: font,
			    NSForegroundColorAttributeName:
				    [NSColor whiteColor],
		    }] autorelease];
	CTLineRef line =
		CTLineCreateWithAttributedString((CFAttributedStringRef)as);
	CGFloat up = 0, down = 0;
	double width = CTLineGetTypographicBounds(line, &up, &down, NULL);
	size_t w = (size_t)ceil(width) + 2, h = (size_t)ceilf(px);

	if (w > SIDE_MAX)
		w = SIDE_MAX;
	CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
	CGContextRef ctx = CGBitmapContextCreate(
		NULL, w, h, 8, w * 4, cs,
		(CGBitmapInfo)kCGImageAlphaPremultipliedLast);

	if (ctx) {
		CGContextSetTextPosition(ctx, 1,
					 ((double)h - up - down) / 2 + down);
		CTLineDraw(line, ctx);
		MTLTextureDescriptor *d = [MTLTextureDescriptor
			texture2DDescriptorWithPixelFormat:MTLPixelFormatRGBA8Unorm
						     width:w
						    height:h
						 mipmapped:NO];

		t = [[g_dev newTextureWithDescriptor:d] autorelease];
		[t replaceRegion:MTLRegionMake2D(0, 0, w, h)
			mipmapLevel:0
			  withBytes:CGBitmapContextGetData(ctx)
			bytesPerRow:w * 4];
		CGContextRelease(ctx);
	}
	CGColorSpaceRelease(cs);
	CFRelease(line);
	if (g_texts.count > 200)
		[g_texts removeAllObjects];
	if (t)
		g_texts[key] = t;
	return t;
}

float view_text_width(const char *s, float px)
{
	@autoreleasepool {
		return (float)text_texture(s, px).width;
	}
}

float view_text(const char *s, float x, float y, float px, uint32_t rgba)
{
	@autoreleasepool {
		id<MTLTexture> t = text_texture(s, px);
		struct rect r = { roundf(x), roundf(y), (float)t.width,
				  (float)t.height };
		float c[4];

		if (!t)
			return 0;
		unpack(rgba, c);
		quad(g_fill_pipe, t, r, c);
		return r.w;
	}
}

static void save_png(id<MTLBuffer> b, size_t w, size_t h, const char *path)
{
	CGColorSpaceRef cs = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
	CGContextRef ctx = CGBitmapContextCreate(
		b.contents, w, h, 8, w * 4, cs,
		(CGBitmapInfo)kCGImageAlphaNoneSkipFirst |
			(CGBitmapInfo)kCGBitmapByteOrder32Little);
	CGImageRef img = ctx ? CGBitmapContextCreateImage(ctx) : NULL;
	NSURL *url = [NSURL fileURLWithPath:@(path)];
	CGImageDestinationRef out = CGImageDestinationCreateWithURL(
		(CFURLRef)url, CFSTR("public.png"), 1, NULL);

	if (img && out) {
		CGImageDestinationAddImage(out, img, NULL);
		CGImageDestinationFinalize(out);
	}
	if (out)
		CFRelease(out);
	CGImageRelease(img);
	CGContextRelease(ctx);
	CGColorSpaceRelease(cs);
}

void view_end(const char *save)
{
	@autoreleasepool {
		id<MTLBuffer> b = nil;
		size_t w = g_out.width, h = g_out.height;

		[g_enc endEncoding];
		if (save) {
			b = [[g_dev
				newBufferWithLength:w * h * 4
					    options:MTLResourceStorageModeShared]
				autorelease];
			id<MTLBlitCommandEncoder> e =
				[g_cmd blitCommandEncoder];

			[e copyFromTexture:g_out
					     sourceSlice:0
					     sourceLevel:0
					    sourceOrigin:MTLOriginMake(0, 0, 0)
					      sourceSize:MTLSizeMake(w, h, 1)
						toBuffer:b
				       destinationOffset:0
				  destinationBytesPerRow:w * 4
				destinationBytesPerImage:w * h * 4];
			[e endEncoding];
		}
		if (g_drawable)
			[g_cmd presentDrawable:g_drawable];
		[g_cmd commit];
		if (b) {
			[g_cmd waitUntilCompleted];
			save_png(b, w, h, save);
		}
		[g_enc release];
		[g_cmd release];
		[g_out release];
		[g_drawable release];
		g_enc = nil, g_cmd = nil, g_out = nil, g_drawable = nil;
	}
}
