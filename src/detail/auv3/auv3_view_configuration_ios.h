#pragma once

#include <clap/ext/gui.h>
#import <CoreAudioKit/CoreAudioKit.h>
#include <optional>
#include <utility>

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
    if (!gui->adjust_size || !gui->adjust_size(plugin, &size.width, &size.height)) return std::nullopt;
  }

  // Fixed or constrained editors can leave unused space on either axis.
  if (!size.width || !size.height || (width != 0 && size.width > width) ||
      (height != 0 && size.height > height))
    return std::nullopt;
  return size;
}

/// Use the host's largest presentation when it selects an unadvertised mode.
/// The host may pass a fresh object with the same dimensions and controller.
inline AUAudioUnitViewConfiguration *selectedConfiguration(
    NSArray<AUAudioUnitViewConfiguration *> *proposals, NSIndexSet *supported,
    AUAudioUnitViewConfiguration *requested)
{
  if (!proposals.count) return requested;
  AUAudioUnitViewConfiguration *largest = nil;
  double bestArea = -1;
  for (NSUInteger i = 0; i < proposals.count; ++i)
  {
    auto item = proposals[i];
    if ([supported containsIndex:i] && item.width == requested.width &&
        item.height == requested.height && item.hostHasController == requested.hostHasController)
      return item;

    // Unconstrained axes impose no limit on the editor.
    if (!(item.width >= 0 && item.width <= UINT32_MAX && item.height >= 0 && item.height <= UINT32_MAX))
      continue;
    const double area = (item.width > 0 ? item.width : UINT32_MAX) *
                        (item.height > 0 ? item.height : UINT32_MAX);
    if (area > bestArea)
    {
      bestArea = area;
      largest = item;
    }
  }
  return largest;
}

/// Filter the host's proposals without constraining subsequent UIKit layout.
inline NSIndexSet *supportedViewConfigurations(NSArray<AUAudioUnitViewConfiguration *> *configs,
                                               const clap_plugin_t *plugin, const clap_plugin_gui_t *gui,
                                               EditorSize current, bool largestOnly = false,
                                               uint32_t minimumHeight = 0)
{
  NSMutableIndexSet *supported = [NSMutableIndexSet indexSet];
  std::pair<bool, CGFloat> largest{};
  for (NSUInteger index = 0; index < configs.count; ++index)
  {
    auto *config = configs[index];
    if (config.height != 0 && config.height < minimumHeight) continue;
    const auto size = sizeForViewConfiguration(config, plugin, gui, current);
    if (!size) continue;

    if (largestOnly)
    {
      // Prefer explicit frames over wildcard proposals. A wildcard based on
      // the previous viewport must not displace a concrete full-screen size.
      const auto width = config.width != 0 ? config.width : size->width;
      const auto height = config.height != 0 ? config.height : size->height;
      const auto rank = std::make_pair(config.width != 0 && config.height != 0, width * height);
      if (rank < largest) continue;
      if (rank > largest) [supported removeAllIndexes];
      largest = rank;
    }
    // Equal-size modes can differ in the host's own control surface.
    [supported addIndex:index];
  }
  return supported;
}
}  // namespace Clap::AUv3
