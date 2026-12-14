#include "application.h"

/// Check the first UIKit attachment and an asynchronous CLAP resize request.
static void runTest(ClapAUv3ViewController *view, UIWindow *window)
{
  const CGRect frame = CGRectMake(12, 21, 350, 240);
  acceptParent = true;
  view.view.frame = frame;
  [window.rootViewController.view addSubview:view.view];
  [view viewDidAppear:NO];
  expect(parent == view.view && parents == 1 && shows == 1, "wrong UIKit parent");
  expect(width == 350 && height == 240, "initial size ignored the host bounds");
  auto hostGUI = static_cast<const clap_host_gui_t *>(testHost->get_extension(testHost, CLAP_EXT_GUI));
  expect(hostGUI && hostGUI->request_resize(testHost, 700, 500), "resize request rejected");
  dispatch_async(dispatch_get_main_queue(), ^{
    expect(CGRectEqualToRect(frame, view.view.frame), "request overwrote the host frame");
    expect(CGSizeEqualToSize(view.preferredContentSize, CGSizeMake(700, 500)), "lost preference");
    uint32_t w = 0, h = 0;
    [view.audioUnit prepareGUIAndReturnWidth:&w height:&h];
    expect(w == 350 && h == 240, "unconfirmed size cached");
    view.view.frame = CGRectMake(12, 21, 325, 210);
    [view viewDidLayoutSubviews];
    expect(width == 325 && height == 210, "host resize not delivered");
    [view viewDidDisappear:NO];
    expect(hides == 1 && destroys == 1, "missing teardown");
    puts("PASS UIKit attachment, preferred size, host bounds and teardown");
    exit(0);
  });
}
