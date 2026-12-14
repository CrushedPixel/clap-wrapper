#include "editor_fixture.h"

/// Exercise the wrapper through the public AU and AppKit view methods.
int main()
{
  @autoreleasepool
  {
    [NSApplication sharedApplication];
    auto view = makeEditor();
    // The view controller waits for a window before parenting the plugin.
    auto window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 600, 300)
                                              styleMask:NSWindowStyleMaskBorderless
                                                backing:NSBackingStoreBuffered
                                                  defer:NO];
    window.contentView = view.view;
    [view viewDidAppear];
    expect(parents > 0 && !shows, "refused set_parent must suppress show");
    // A failed set_parent must leave the controller free to try again.
    unsigned refused = parents;
    acceptParent = true;
    [view viewDidAppear];
    [view viewDidAppear];
    expect(parents == refused + 1 && shows == 1, "false show caused repeated parenting");
    [view.view setBoundsSize:NSMakeSize(750, 430)];
    [view viewDidLayout];
    expect(width == 750 && height == 430, "host resize not delivered");
    [view viewDidDisappear];
    expect(hides == 1 && destroys == 1, "missing hide or teardown");
    puts("PASS rejected parent, show=false, repeat appearance, resize, hide, destroy");
  }
}
