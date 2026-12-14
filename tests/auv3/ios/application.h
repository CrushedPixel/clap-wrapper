#pragma once

#include "../editor_fixture.h"

/// Runs a single test after UIKit has started.
static void runTest(ClapAUv3ViewController *view, UIWindow *window);

/// Simulator host for the real UIKit view controller.
@interface TestApp : UIResponder <UIApplicationDelegate>
/// Root window retained for the duration of the test.
@property(nonatomic, strong) UIWindow *window;
@end

@implementation TestApp
/// Schedule the test and time out if the main queue stops responding.
- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)options
{
  self.window = [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
  self.window.rootViewController = [UIViewController new];
  [self.window makeKeyAndVisible];
  dispatch_async(dispatch_get_main_queue(), ^{
    runTest(makeEditor(), self.window);
  });
  dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 10 * NSEC_PER_SEC),
                 dispatch_get_global_queue(QOS_CLASS_DEFAULT, 0), ^{
                   expect(false, "UI test timed out");
                 });
  return YES;
}
@end

/// Enter the simulator application's event loop.
int main(int argc, char **argv)
{
  @autoreleasepool
  {
    return UIApplicationMain(argc, argv, nil, NSStringFromClass(TestApp.class));
  }
}
