#pragma once

#import "detail/auv3/auv3_audiounit.h"
#include <clap/clap.h>
#include <cstdio>
#include <cstring>

/// Counts callbacks during a real AU view's lifetime.
static unsigned parents, shows, hides, destroys, width, height;
/// Whether the CLAP allows attachment on this attempt.
static bool acceptParent = false;
/// Host callbacks used to exercise plugin-initiated resizing.
static const clap_host_t *testHost;
#if TARGET_OS_IPHONE
/// UIKit container received by the test plugin.
static __weak UIView *parent;
#endif
/// Descriptor for the only test plugin.
static const clap_plugin_descriptor_t descriptor = {
    CLAP_VERSION, "test.attachment", "Attachment", "Test", "", "", "", "1", ""};
/// Test implementation of the embedded CLAP GUI.
static clap_plugin_gui_t gui;
/// Single instance owned by this executable.
static clap_plugin_t plugin;

/// Report a specific broken lifecycle guarantee.
static void expect(bool ok, const char *why)
{
  if (!ok)
  {
    fprintf(stderr, "FAIL %s\n", why);
    exit(1);
  }
}

/// A plugin that embeds its view during parenting and has no separate show operation.
static const clap_plugin_t *makePlugin(const clap_plugin_factory_t *, const clap_host_t *host,
                                       const char *)
{
  testHost = host;
  gui.is_api_supported = [](const clap_plugin_t *, const char *, bool) { return true; };
  gui.create = gui.is_api_supported;
  gui.destroy = [](const clap_plugin_t *) { ++destroys; };
  gui.set_scale = [](const clap_plugin_t *, double) { return true; };
  gui.can_resize = [](const clap_plugin_t *) { return true; };
  gui.adjust_size = [](const clap_plugin_t *, uint32_t *, uint32_t *) { return true; };
  gui.get_size = [](const clap_plugin_t *, uint32_t *w, uint32_t *h)
  {
    *w = 600;
    *h = 300;
    return true;
  };
  gui.set_size = [](const clap_plugin_t *, uint32_t w, uint32_t h)
  {
    width = w;
    height = h;
    return true;
  };
  gui.set_parent = [](const clap_plugin_t *, const clap_window_t *window)
  {
#if TARGET_OS_IPHONE
    expect(!strcmp(window->api, CLAP_WINDOW_API_UIKIT), "wrong window API");
    parent = (__bridge UIView *)window->uikit;
#else
    (void)window;
#endif
    ++parents;
    return acceptParent;
  };
  gui.show = [](const clap_plugin_t *)
  {
    ++shows;
    return false;
  };
  gui.hide = [](const clap_plugin_t *)
  {
    ++hides;
    return true;
  };
  plugin.desc = &descriptor;
  plugin.init = [](const clap_plugin_t *) { return true; };
  plugin.destroy = [](const clap_plugin_t *) {};
  plugin.get_extension = [](const clap_plugin_t *, const char *id) -> const void *
  { return !strcmp(id, CLAP_EXT_GUI) ? &gui : nullptr; };
  plugin.on_main_thread = [](const clap_plugin_t *) {};
  return &plugin;
}

/// Expose one statically linked plugin to the wrapper.
static const clap_plugin_factory_t factory = {[](const clap_plugin_factory_t *) { return 1u; },
                                              [](const clap_plugin_factory_t *, uint32_t)
                                              { return &descriptor; }, makePlugin};

/// Entry symbol loaded by the statically linked AUv3.
extern "C" const clap_plugin_entry_t clap_entry = {
    CLAP_VERSION, [](const char *) { return true; }, []() {}, [](const char *id) -> const void *
    { return !strcmp(id, CLAP_PLUGIN_FACTORY_ID) ? &factory : nullptr; }};

/// Create an unparented editor bound to a real AUv3 instance.
static ClapAUv3ViewController *makeEditor()
{
  AudioComponentDescription desc = {'aufx', 'Test', 'Test', 0, 0};
  NSError *error = nil;
  auto unit = [[ClapAUv3AudioUnit alloc] initWithComponentDescription:desc
                                                              options:0
                                                                error:&error
                                                             clapName:@"Attachment"
                                                               clapId:@"test.attachment"
                                                            clapIndex:0];
  expect(unit != nil, error ? error.description.UTF8String : "AU initialization failed");
  auto view = [ClapAUv3ViewController new];
  view.audioUnit = unit;
  return view;
}
