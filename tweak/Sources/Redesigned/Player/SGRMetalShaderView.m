#import "SGRMetalShaderView.h"
#import <Metal/Metal.h>
#import <QuartzCore/CAMetalLayer.h>
#import <simd/simd.h>
#import <math.h>
#import "Core/SGCore.h"

typedef struct {
    simd_float2 size;
    float time;
    float intensity;
    simd_float4 palette[5];
    simd_float4 bands[6];
} SGRShaderUniforms;

@interface SGRMetalShaderView ()
@property (nonatomic, readwrite, getter=isReady) BOOL ready;
@end

@implementation SGRMetalShaderView {
    id<MTLDevice> _device;
    id<MTLCommandQueue> _queue;
    id<MTLRenderPipelineState> _pipeline;
}
+ (Class)layerClass { return CAMetalLayer.class; }

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.userInteractionEnabled = NO;
    self.backgroundColor = UIColor.clearColor;
    CAMetalLayer *metalLayer = (CAMetalLayer *)self.layer;
    _device = MTLCreateSystemDefaultDevice();
    if (!_device) {
        SGLog(@"player shader: Metal unavailable; retaining Core Animation fallback");
        return self;
    }
    metalLayer.device = _device;
    metalLayer.pixelFormat = MTLPixelFormatBGRA8Unorm;
    metalLayer.framebufferOnly = YES;
    metalLayer.opaque = NO;
    metalLayer.backgroundColor = UIColor.clearColor.CGColor;
    metalLayer.presentsWithTransaction = NO;

    NSString *source =
        @"#include <metal_stdlib>\n"
        @"using namespace metal;\n"
        @"struct Uniforms { float2 size; float time; float intensity; float4 palette[5]; float4 bands[6]; };\n"
        @"struct VertexOut { float4 position [[position]]; float2 uv; };\n"
        @"vertex VertexOut shader_vertex(uint id [[vertex_id]]) {\n"
        @" float2 p[3] = { float2(-1.0,-1.0), float2(3.0,-1.0), float2(-1.0,3.0) };\n"
        @" VertexOut o; o.position=float4(p[id],0.0,1.0); o.uv=float2((p[id].x+1.0)*0.5,1.0-(p[id].y+1.0)*0.5); return o;\n"
        @"}\n"
        @"float bandAt(constant Uniforms& u,int i) { return u.bands[i/4][i%4]; }\n"
        @"float3 paletteAt(constant Uniforms& u,float x) { float p=clamp(x,0.0,0.9999)*4.0; int i=int(p); return mix(u.palette[i].rgb,u.palette[i+1].rgb,fract(p)); }\n"
        @"fragment float4 shader_fragment(VertexOut in [[stage_in]],constant Uniforms& u [[buffer(0)]]) {\n"
        @" float x=clamp(in.uv.x,0.0,1.0), y=clamp(in.uv.y,0.0,1.0); int bi=clamp(int(x*23.0),0,23); float a=clamp(bandAt(u,bi),0.0,1.0); float t=u.time;\n"
        @" float wa=0.765+sin(x*8.0+t*0.34)*0.025-a*0.105; float wb=0.845+sin(x*5.1-t*0.22+1.2)*0.030-a*0.060;\n"
        @" float da=abs(y-wa), db=abs(y-wb); float ga=exp(-da*19.0), gb=exp(-db*15.0); float la=exp(-da*78.0), lb=exp(-db*60.0);\n"
        @" float gate=smoothstep(0.48,0.96,y); float shimmer=0.82+0.18*sin(x*31.0-t*0.8+a*5.0);\n"
        @" float alpha=clamp((ga*0.13+gb*0.10+la*0.30+lb*0.22)*gate*shimmer*(0.38+a*1.15),0.0,0.82);\n"
        @" float3 color=paletteAt(u,x)*(0.78+0.22*sin(x*6.0+t*0.18)); color+=paletteAt(u,1.0-x)*ga*0.12; return float4(color,alpha);\n"
        @"}\n";

    NSError *error = nil;
    id<MTLLibrary> library = [_device newLibraryWithSource:source options:nil error:&error];
    id<MTLFunction> vertex = [library newFunctionWithName:@"shader_vertex"];
    id<MTLFunction> fragment = [library newFunctionWithName:@"shader_fragment"];
    if (!library || !vertex || !fragment) {
        SGLog(@"player shader: Metal source compile failed: %@", error.localizedDescription ?: @"missing shader function");
        _device = nil; return self;
    }
    MTLRenderPipelineDescriptor *descriptor = [MTLRenderPipelineDescriptor new];
    descriptor.vertexFunction = vertex; descriptor.fragmentFunction = fragment;
    descriptor.colorAttachments[0].pixelFormat = MTLPixelFormatBGRA8Unorm;
    MTLRenderPipelineColorAttachmentDescriptor *attachment = descriptor.colorAttachments[0];
    attachment.blendingEnabled = YES;
    attachment.sourceRGBBlendFactor = MTLBlendFactorSourceAlpha;
    attachment.destinationRGBBlendFactor = MTLBlendFactorOneMinusSourceAlpha;
    attachment.sourceAlphaBlendFactor = MTLBlendFactorOne;
    attachment.destinationAlphaBlendFactor = MTLBlendFactorOneMinusSourceAlpha;
    _pipeline = [_device newRenderPipelineStateWithDescriptor:descriptor error:&error];
    _queue = [_device newCommandQueue];
    if (!_pipeline || !_queue) {
        SGLog(@"player shader: Metal pipeline creation failed: %@", error.localizedDescription ?: @"unknown error");
        _device = nil; return self;
    }
    self.ready = YES;
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CAMetalLayer *metalLayer = (CAMetalLayer *)self.layer;
    CGFloat scale = self.window.screen.scale ?: UIScreen.mainScreen.scale;
    metalLayer.contentsScale = scale;
    metalLayer.drawableSize = CGSizeMake(MAX(1,self.bounds.size.width*scale),MAX(1,self.bounds.size.height*scale));
}

- (void)renderBands:(const float *)bands count:(NSUInteger)count time:(CFTimeInterval)time colors:(NSArray<UIColor *> *)colors {
    if (!self.ready || !bands || !self.window) return;
    CAMetalLayer *metalLayer = (CAMetalLayer *)self.layer;
    id<CAMetalDrawable> drawable = [metalLayer nextDrawable];
    if (!drawable) return;
    SGRShaderUniforms uniforms = {0};
    uniforms.size = simd_make_float2(drawable.texture.width,drawable.texture.height);
    uniforms.time = (float)time; uniforms.intensity = 1.0f;
    for (NSUInteger i=0;i<5;i++) {
        UIColor *color = i<colors.count ? colors[i] : UIColor.whiteColor;
        CGFloat r=1,g=1,b=1,a=1; [color getRed:&r green:&g blue:&b alpha:&a];
        uniforms.palette[i] = simd_make_float4(r,g,b,1);
    }
    for (NSUInteger i=0;i<24;i++) {
        float value = i<count ? bands[i] : 0;
        uniforms.bands[i/4][i%4] = fmaxf(0,fminf(1,value));
    }
    MTLRenderPassDescriptor *pass = [MTLRenderPassDescriptor renderPassDescriptor];
    pass.colorAttachments[0].texture = drawable.texture;
    pass.colorAttachments[0].loadAction = MTLLoadActionClear;
    pass.colorAttachments[0].storeAction = MTLStoreActionStore;
    pass.colorAttachments[0].clearColor = MTLClearColorMake(0,0,0,0);
    id<MTLCommandBuffer> command = [_queue commandBuffer];
    id<MTLRenderCommandEncoder> encoder = [command renderCommandEncoderWithDescriptor:pass];
    [encoder setRenderPipelineState:_pipeline];
    [encoder setFragmentBytes:&uniforms length:sizeof(uniforms) atIndex:0];
    [encoder drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:3];
    [encoder endEncoding];
    [command presentDrawable:drawable];
    [command commit];
}
@end
