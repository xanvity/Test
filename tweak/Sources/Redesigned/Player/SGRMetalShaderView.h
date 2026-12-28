#import <UIKit/UIKit.h>
@interface SGRMetalShaderView : UIView
@property (nonatomic, readonly, getter=isReady) BOOL ready;
- (void)renderBands:(const float *)bands count:(NSUInteger)count time:(CFTimeInterval)time colors:(NSArray<UIColor *> *)colors;
@end
