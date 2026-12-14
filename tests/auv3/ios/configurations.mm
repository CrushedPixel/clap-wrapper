#include "application.h"

/// Build a proposal with no host keyboard.
static AUAudioUnitViewConfiguration *proposal(CGFloat w, CGFloat h)
{
  return [[AUAudioUnitViewConfiguration alloc] initWithWidth:w height:h hostHasController:NO];
}

/// Exercise initial selection, worker fallback and negotiation across presentations.
static void runTest(ClapAUv3ViewController *view, UIWindow *window)
{
  auto unit = view.audioUnit;
  auto small = proposal(335, 170);
  auto large = proposal(380, 250);
  [unit selectViewConfiguration:small];
  expect(!view.isViewLoaded && width == 0, "selection created the editor");
  expect(CGSizeEqualToSize(view.preferredContentSize, CGSizeMake(335, 170)), "early selection was lost");
  expect(width == 335 && height == 170, "initial CLAP size was not committed");
  expect([unit supportedViewConfigurations:@[ large, small ]].count == 2, "missing proposal");
  [unit selectViewConfiguration:proposal(211, 111)];
  expect(width == 380 && height == 250, "unadvertised selection did not fall back");
  acceptParent = true;
  [window.rootViewController.view addSubview:view.view];
  [view viewDidAppear:NO];
  const CGRect frame = view.view.frame;
  [unit selectViewConfiguration:small];
  expect(CGRectEqualToRect(frame, view.view.frame), "selection rewrote the attached frame");

  // Wait on main to detect any synchronous dispatch from the default worker path.
  auto done = dispatch_semaphore_create(0);
  dispatch_async(dispatch_get_global_queue(QOS_CLASS_DEFAULT, 0), ^{
    expect(![unit supportedViewConfigurations:@[ small, large ]].count, "worker fallback");
    [unit selectViewConfiguration:small];
    dispatch_semaphore_signal(done);
  });
  expect(dispatch_semaphore_wait(done, dispatch_time(DISPATCH_TIME_NOW, 2 * NSEC_PER_SEC)) == 0,
         "worker waited for main");
  dispatch_async(dispatch_get_main_queue(), ^{
    expect(CGSizeEqualToSize(view.preferredContentSize, CGSizeMake(380, 250)),
           "empty response did not select largest");
    expect(CGRectEqualToRect(frame, view.view.frame), "worker resize changed host frame");
    gui.adjust_size = [](const clap_plugin_t *, uint32_t *w, uint32_t *)
    {
      *w = (*w + 9) / 10 * 10;
      return true;
    };
    view.view.frame = CGRectMake(0, 0, 389, 280);
    [view viewDidLayoutSubviews];
    expect(width == 380 && height == 280, "rounded-up layout exceeded the host frame");
    [view viewDidDisappear:NO];
    gui.create = [](const clap_plugin_t *, const char *, bool)
    {
      expect(false, "query recreated a hidden editor");
      return false;
    };
    // Repeat the proposals separately and in a new order before reattaching the view.
    auto other = [[AUAudioUnitViewConfiguration alloc] initWithWidth:335
                                                              height:170
                                                   hostHasController:YES];
    expect([unit supportedViewConfigurations:@[ proposal(335, 170) ]].count == 1,
           "lost compact on reopen");
    expect([unit supportedViewConfigurations:@[ proposal(380, 250) ]].count == 1,
           "lost expanded on reopen");
    auto modes = [unit supportedViewConfigurations:@[ small, other, large ]];
    expect(modes.count == 2 && [modes containsIndex:0] && [modes containsIndex:2],
           "wrong indices for reordered proposals");
    expect(![unit supportedViewConfigurations:@[ proposal(301, 141) ]].count, "unseen hidden proposal");
    [unit supportedViewConfigurations:@[ small, large ]];
    [unit selectViewConfiguration:large];

    // The new rounding rule rejects the old compact width once the GUI is live.
    gui.create = gui.is_api_supported;
    [view viewDidAppear:NO];
    expect(CGSizeEqualToSize(view.preferredContentSize, CGSizeMake(380, 250)),
           "lost selection made before reopening");
    expect(![unit supportedViewConfigurations:@[ small ]].count,
           "stale compact answer after reattachment");
    [view viewDidDisappear:NO];
    expect(![unit supportedViewConfigurations:@[ small ]].count, "rejected size survived dismissal");
    puts("PASS early selection, fallback, attached layout, worker calls and editor reopening");
    exit(0);
  });
}
