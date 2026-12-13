#pragma once

#import <AudioToolbox/AudioToolbox.h>
#include "detail/clap/preset_discovery.h"
#include <clap/ext/state-context.h>
#include <algorithm>

namespace Clap::AUv3
{
/// Builds the immutable factory bank from a completed CLAP discovery snapshot.
inline std::vector<PresetEntry> factoryBank(std::vector<PresetEntry> entries)
{
  entries.erase(std::remove_if(entries.begin(), entries.end(),
                               [](const PresetEntry &entry) { return !entry.isFactoryContent(); }),
                entries.end());
  return entries;
}

/// AUAudioUnitPreset is mutable and does not implement NSCopying.
inline AUAudioUnitPreset *copyPreset(AUAudioUnitPreset *source)
{
  if (!source) return nil;
  auto copy = [AUAudioUnitPreset new];
  copy.number = source.number;
  copy.name = source.name;
  return copy;
}

/// Converts a bank slot into a host-facing preset without exposing file paths.
inline AUAudioUnitPreset *factoryPreset(const std::vector<PresetEntry> &bank, NSInteger number)
{
  if (number < 0 || static_cast<size_t>(number) >= bank.size()) return nil;
  auto name = [NSString stringWithUTF8String:bank[number].displayName().c_str()];
  if (!name) return nil;
  auto preset = [AUAudioUnitPreset new];
  preset.number = number;
  preset.name = name;
  return preset;
}

/// Keeps the two optional CLAP state interfaces paired with the same instance.
struct PresetState
{
  /// Instance owning both extension tables.
  const clap_plugin_t *plugin = nullptr;
  /// Required for user presets, and used by plugins without state context.
  const clap_plugin_state_t *state = nullptr;
  /// Plugins may omit document-only information from reusable sounds.
  const clap_plugin_state_context_t *context = nullptr;

  /// Writes one snapshot using the host's intended use of the state.
  bool save(const clap_ostream_t *stream, uint32_t purpose) const
  {
    return context ? context->save(plugin, stream, purpose) : state->save(plugin, stream);
  }

  /// Restores the snapshot without retrying a failed contextual load as a project.
  bool load(const clap_istream_t *stream, uint32_t purpose) const
  {
    return context ? context->load(plugin, stream, purpose) : state->load(plugin, stream);
  }
};
}  // namespace Clap::AUv3
