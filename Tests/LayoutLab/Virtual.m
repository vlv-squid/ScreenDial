#import <AppKit/AppKit.h>
@interface NSObject (LabDisplay)
-(id)initWithDescriptor:(id)descriptor;
-(id)initWithWidth:(unsigned)w height:(unsigned)h refreshRate:(double)hz;
-(BOOL)applySettings:(id)settings;
@end
static id screen;
int attachScreen(void){
  id d=[NSClassFromString(@"CGVirtualDisplayDescriptor") new];
  [d setValue:@"ScreenDial Lab" forKey:@"name"];
  [d setValue:@3113 forKey:@"vendorID"];
  [d setValue:@312 forKey:@"productID"];
  [d setValue:@123112 forKey:@"serialNum"];
  [d setValue:@1280 forKey:@"maxPixelsWide"];
  [d setValue:@800 forKey:@"maxPixelsHigh"];
  [d setValue:[NSValue valueWithSize:NSMakeSize(310,195)] forKey:@"sizeInMillimeters"];
  [d setValue:dispatch_get_main_queue() forKey:@"queue"];
  screen=[[NSClassFromString(@"CGVirtualDisplay") alloc] initWithDescriptor:d];
  id mode=[[NSClassFromString(@"CGVirtualDisplayMode") alloc] initWithWidth:1280 height:800 refreshRate:60];
  id s=[NSClassFromString(@"CGVirtualDisplaySettings") new];
  if(!mode || !screen) return 0;
  [s setValue:@[mode] forKey:@"modes"];
  return [screen applySettings:s];
}
void detachScreen(void){screen=nil;}
