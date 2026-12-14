#pragma once

#import <AudioToolbox/AudioToolbox.h>
#include "detail/clap/preset_discovery.h"
#include <clap/ext/state-context.h>

namespace Clap::AUv3
{
/// Bind synchronous callbacks to the initiating plugin on this thread.
/// Other instances and concurrent project saves must retain their own contexts.
struct PresetOperation
{
  /// Operation that was interrupted by a nested AU call.
  PresetOperation *previous = current;
  /// Plugin whose state is being read or replaced.
  const clap_plugin_t *plugin;
  /// True only while AudioToolbox asks for a reusable user preset.
  bool saving;
  /// Slot identified by CLAP loaded() while the restore is in progress.
  AUAudioUnitPreset *reported = nil;
  /// Innermost operation on the current thread.
  inline static thread_local PresetOperation *current = nullptr;

  /// Limit the scope to the synchronous AU or CLAP call.
  explicit PresetOperation(const clap_plugin_t *plugin, bool saving = false)
      : plugin(plugin), saving(saving)
  {
    current = this;
  }

  /// Restore any outer operation before sending host notifications.
  ~PresetOperation() { current = previous; }

  /// Only the active instance can claim the callback.
  static PresetOperation *forPlugin(const clap_plugin_t *plugin)
  {
    return current && current->plugin == plugin ? current : nullptr;
  }
};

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
inline AUAudioUnitPreset *factoryPreset(const PresetEntry &entry, NSInteger number)
{
  if (number < 0 || !entry.isFactoryContent()) return nil;
  auto name = [NSString stringWithUTF8String:entry.displayName().c_str()];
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
