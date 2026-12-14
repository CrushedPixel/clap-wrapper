#pragma once

#include <clap/ext/gui.h>
#import <CoreAudioKit/CoreAudioKit.h>
#include <algorithm>
#include <optional>
#include <tuple>
#include <utility>
#include <vector>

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

/// Check both the proposed editor size and any host constraints.
inline bool fitsView(EditorSize size, uint32_t width, uint32_t height)
{
  return size.width && size.height && (!width || size.width <= width) && (!height || size.height <= height);
}

/// Use the same negotiation for advertised sizes and subsequent UIKit layout.
inline std::optional<EditorSize> adjustedViewSize(uint32_t width, uint32_t height,
                                                  const clap_plugin_t *plugin,
                                                  const clap_plugin_gui_t *gui, EditorSize current)
{
  EditorSize size{width ? width : current.width, height ? height : current.height};
  // Give a fixed-aspect plugin room to grow along an unconstrained axis.
  clap_gui_resize_hints_t hints{};
  if (((width == 0) != (height == 0)) && gui->get_resize_hints && gui->get_resize_hints(plugin, &hints) &&
      hints.can_resize_horizontally && hints.can_resize_vertically && hints.preserve_aspect_ratio &&
      hints.aspect_ratio_width && hints.aspect_ratio_height)
  {
    const uint64_t numerator = width ? uint64_t(width) * hints.aspect_ratio_height
                                     : uint64_t(height) * hints.aspect_ratio_width;
    const auto denominator = width ? hints.aspect_ratio_width : hints.aspect_ratio_height;
    const auto extent = (numerator + denominator - 1) / denominator;
    if (extent > UINT32_MAX) return std::nullopt;
    if (width)
      size.height = static_cast<uint32_t>(extent);
    else
      size.width = static_cast<uint32_t>(extent);
  }

  if (!gui->adjust_size || !gui->adjust_size(plugin, &size.width, &size.height)) return std::nullopt;
  if (fitsView(size, width, height)) return size;

  // A step-based editor can round up past the container. Try its known size
  // once on each overflowing axis, keeping the other dimension available.
  if (width && size.width > width) size.width = current.width;
  if (height && size.height > height) size.height = current.height;
  if (!fitsView(size, width, height) || !gui->adjust_size(plugin, &size.width, &size.height) ||
      !fitsView(size, width, height))
    return std::nullopt;
  return size;
}

/// Find a size the editor accepts without changing the live view.
inline std::optional<EditorSize> sizeForViewConfiguration(AUAudioUnitViewConfiguration *config,
                                                          const clap_plugin_t *plugin,
                                                          const clap_plugin_gui_t *gui, EditorSize current)
{
  // Reject invalid proposals before narrowing to whole UIKit points. Only a
  // literal zero represents an unconstrained axis.
  const auto valid = [](CGFloat extent) { return extent == 0 || (extent >= 1 && extent <= UINT32_MAX); };
  if (!valid(config.width) || !valid(config.height)) return std::nullopt;
  const auto width = static_cast<uint32_t>(config.width);
  const auto height = static_cast<uint32_t>(config.height);
  if (gui->can_resize(plugin)) return adjustedViewSize(width, height, plugin, gui, current);
  if (!fitsView(current, width, height)) return std::nullopt;
  return current;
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

/// Recently validated sizes for one AU, queried only on the main thread.
/// GarageBand can ask about compact and fullscreen sizes separately. The last
/// index set then describes only one mode, so remember both proposals by value
/// and return indices into the array supplied with each new query.
class ViewSizeHistory
{
  /// Hosts can recreate and reorder the proposals on each presentation.
  using Proposal = std::tuple<CGFloat, CGFloat, bool>;
  /// Keep the adjusted dimensions for proposals with an unconstrained axis.
  std::vector<std::pair<Proposal, EditorSize>> _sizes;

 public:
  /// Reuse a known size while the CLAP GUI is closed. A live GUI always revalidates it.
  std::optional<EditorSize> resolve(AUAudioUnitViewConfiguration *config, const clap_plugin_t *plugin,
                                    const clap_plugin_gui_t *gui, EditorSize current)
  {
    const Proposal key{config.width, config.height, config.hostHasController != NO};
    const auto found = std::find_if(_sizes.begin(), _sizes.end(),
                                    [&](const auto &entry) { return entry.first == key; });
    if (!gui)
    {
      if (found == _sizes.end()) return std::nullopt;
      return found->second;
    }

    // Drop stale answers even when the editor now rejects a previously valid size.
    if (found != _sizes.end()) _sizes.erase(found);
    auto size = sizeForViewConfiguration(config, plugin, gui, current);
    if (size)
    {
      // Bound the history even if a resizable host proposes every intermediate frame.
      if (_sizes.size() == 16) _sizes.erase(_sizes.begin());
      _sizes.emplace_back(key, *size);
    }
    return size;
  }
};

/// Filter the current proposals, ranking known sizes again if the GUI is closed.
/// A closed editor supplies its history and a null GUI.
inline NSIndexSet *supportedViewConfigurations(NSArray<AUAudioUnitViewConfiguration *> *configs,
                                               const clap_plugin_t *plugin, const clap_plugin_gui_t *gui,
                                               EditorSize current, bool largestOnly = false,
                                               uint32_t minimumHeight = 0,
                                               ViewSizeHistory *history = nullptr)
{
  NSMutableIndexSet *supported = [NSMutableIndexSet indexSet];
  std::pair<bool, CGFloat> largest{};
  for (NSUInteger index = 0; index < configs.count; ++index)
  {
    auto *config = configs[index];
    if (config.height != 0 && config.height < minimumHeight) continue;
    const auto size = history ? history->resolve(config, plugin, gui, current)
                              : sizeForViewConfiguration(config, plugin, gui, current);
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
