#pragma once

#include <clap/ext/gui.h>
#import <CoreAudioKit/CoreAudioKit.h>
#include <optional>

namespace Clap::AUv3
{
/// Size of the embedded CLAP editor in whole UIKit points.
struct EditorSize
{
  /// Horizontal extent of the editor.
  uint32_t width;
  /// Vertical extent of the editor.
  uint32_t height;
};

/// Find a size the editor accepts without changing the live view. Both host
/// controller modes use the same CLAP editor, so only the available space matters.
inline std::optional<EditorSize> sizeForViewConfiguration(AUAudioUnitViewConfiguration *config,
                                                          const clap_plugin_t *plugin,
                                                          const clap_plugin_gui_t *gui, EditorSize size)
{
  const auto width = config.width;
  const auto height = config.height;
  if (gui->can_resize(plugin))
  {
    // Check the host's point values before converting to CLAP's unsigned dimensions.
    if (!(width >= 0 && width <= UINT32_MAX && height >= 0 && height <= UINT32_MAX)) return std::nullopt;

    // Zero matches any size on that axis. Start with the current dimension
    // and let adjust_size apply the plugin's aspect ratio and size limits.
    if (width != 0) size.width = static_cast<uint32_t>(width);
    if (height != 0) size.height = static_cast<uint32_t>(height);
    if (!gui->adjust_size(plugin, &size.width, &size.height)) return std::nullopt;
  }

  // Fixed or constrained editors can leave unused space on either axis.
  if (!size.width || !size.height || (width != 0 && size.width > width) ||
      (height != 0 && size.height > height))
    return std::nullopt;
  return size;
}

/// Preserve the original host indices, including repeated sizes.
inline NSIndexSet *supportedViewConfigurations(NSArray<AUAudioUnitViewConfiguration *> *configs,
                                               const clap_plugin_t *plugin, const clap_plugin_gui_t *gui,
                                               EditorSize current)
{
  return [configs
      indexesOfObjectsPassingTest:^BOOL(AUAudioUnitViewConfiguration *config, NSUInteger, BOOL *) {
        return sizeForViewConfiguration(config, plugin, gui, current).has_value();
      }];
}
}  // namespace Clap::AUv3
