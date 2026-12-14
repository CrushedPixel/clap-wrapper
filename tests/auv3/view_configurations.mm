#include "detail/auv3/auv3_view_configuration_ios.h"

#include <algorithm>
#include <cstdio>
#include <cstdlib>

using namespace Clap::AUv3;

/// Build a host proposal in points, optionally with its own control surface.
static AUAudioUnitViewConfiguration *view(CGFloat width, CGFloat height, BOOL controller = NO)
{
  return [[AUAudioUnitViewConfiguration alloc] initWithWidth:width
                                                      height:height
                                           hostHasController:controller];
}

/// Report failures even when assertions are disabled in release builds.
static void expect(bool passed, const char *description)
{
  if (passed) return;
  std::fprintf(stderr, "Failed: %s\n", description);
  std::exit(EXIT_FAILURE);
}

/// Exercise the iOS size negotiation with Core Audio objects and mock CLAP GUI callbacks.
int main()
{
  @autoreleasepool
  {
    clap_plugin_t plugin{};
    clap_plugin_gui_t gui{};
    const EditorSize current{640, 300};
    NSArray *modes = @[ view(667, 202, YES), view(667, 315), view(667, 202), view(640, 300) ];

    // A fixed editor must fit in both dimensions, without an adjust_size callback.
    gui.can_resize = [](const clap_plugin_t *) { return false; };
    NSIndexSet *fixed = supportedViewConfigurations(modes, &plugin, &gui, current);
    expect(fixed.count == 2 && [fixed containsIndex:1] && [fixed containsIndex:3],
           "fixed editor preserves sparse host indices");
    expect(!sizeForViewConfiguration(view(639, 315), &plugin, &gui, current), "fixed editor too wide");
    expect(supportedViewConfigurations(@[], &plugin, &gui, current).count == 0, "empty list");

    expect(selectedConfiguration(modes, fixed, view(667, 202)) == modes[1],
           "unsupported host mode must fall back to largest");
    expect(selectedConfiguration(modes, fixed, view(640, 300)) == modes[3],
           "equivalent configuration object was rejected");
    expect(selectedConfiguration(modes, [NSIndexSet indexSet], modes[3]) == modes[1],
           "empty response must fall back to largest");

    // A flexible editor can use compact and expanded modes with or without a keyboard.
    gui.can_resize = [](const clap_plugin_t *) { return true; };
    gui.adjust_size = [](const clap_plugin_t *, uint32_t *, uint32_t *) { return true; };
    expect(supportedViewConfigurations(modes, &plugin, &gui, current).count == modes.count,
           "both controller modes and both GarageBand sizes");
    // Restrict advertised sizes independently of the editor's live resize range.
    auto *expanded = supportedViewConfigurations(modes, &plugin, &gui, current, true, 256);
    expect([expanded isEqualToIndexSet:[NSIndexSet indexSetWithIndex:1]], "only the expanded frame");
    expect(supportedViewConfigurations(@[ modes[0] ], &plugin, &gui, current, true, 256).count == 0,
           "a compact-only query does not advertise a compact view");
    expect(sizeForViewConfiguration(modes[0], &plugin, &gui, current).has_value(),
           "the DAW can still assign a short frame");
    NSArray *tablet = @[ view(1024, 600), view(1024, 350), view(1024, 600, YES), view(0, 0) ];
    auto *large = supportedViewConfigurations(tablet, &plugin, &gui, {1024, 900}, true, 256);
    expect(large.count == 2 && [large containsIndex:0] && [large containsIndex:2],
           "concrete full-size modes precede wildcards and smaller tablet modes");
    expect(supportedViewConfigurations(@[ view(0, 315) ], &plugin, &gui, current, true, 256).count == 1,
           "unconstrained width remains usable");
    auto size = sizeForViewConfiguration(view(0, 315.5), &plugin, &gui, current);
    expect(size && size->width == 640 && size->height == 315, "wildcard width and fractional height");
    size = sizeForViewConfiguration(view(667, 0), &plugin, &gui, current);
    expect(size && size->width == 667 && size->height == 300, "wildcard height");
    size = sizeForViewConfiguration(view(0, 0), &plugin, &gui, current);
    expect(size && size->width == 640 && size->height == 300, "both axes unconstrained");

    gui.get_resize_hints = [](const clap_plugin_t *, clap_gui_resize_hints_t *hints)
    {
      *hints = {true, true, true, 2, 1};
      return true;
    };
    gui.adjust_size = [](const clap_plugin_t *, uint32_t *width, uint32_t *height)
    {
      *height = std::min(*height, *width / 2);
      *width = *height * 2;
      return true;
    };
    size = sizeForViewConfiguration(view(667, 0), &plugin, &gui, {600, 300});
    expect(size && size->width == 666 && size->height == 333, "aspect ratio limited by old height");
    size = sizeForViewConfiguration(view(0, 360), &plugin, &gui, {600, 300});
    expect(size && size->width == 720 && size->height == 360, "aspect ratio limited by old width");
    gui.get_resize_hints = nullptr;

    gui.adjust_size = [](const clap_plugin_t *, uint32_t *width, uint32_t *)
    {
      *width = (*width + 15) / 16 * 16;
      return true;
    };
    size = sizeForViewConfiguration(modes[1], &plugin, &gui, current);
    expect(size && size->width == 640 && size->height == 315, "rounded-up width needs smaller retry");
    expect(!sizeForViewConfiguration(view(0.5, 315), &plugin, &gui, current), "sub-point wildcard");

    // The editor rounds its width down and enforces a minimum height.
    gui.adjust_size = [](const clap_plugin_t *, uint32_t *width, uint32_t *height)
    {
      *width -= *width % 16;
      *height = std::max(*height, 240u);
      return true;
    };
    expect(!sizeForViewConfiguration(modes[0], &plugin, &gui, current),
           "minimum height exceeds proposal");
    size = sizeForViewConfiguration(modes[1], &plugin, &gui, current);
    expect(size && size->width == 656 && size->height == 315, "snapped size fits with room to spare");

    gui.adjust_size = [](const clap_plugin_t *, uint32_t *, uint32_t *) { return false; };
    expect(supportedViewConfigurations(modes, &plugin, &gui, current).count == 0,
           "editor refuses all sizes");
    expect(supportedViewConfigurations(modes, &plugin, &gui, current, true, 256).count == 0,
           "largest mode must also fit");
  }
  return EXIT_SUCCESS;
}
