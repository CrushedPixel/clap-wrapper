#include "detail/auv3/auv3_presets.h"

#include <cstdio>
#include <cstdlib>

using namespace Clap::AUv3;

/// Keep failures visible in release builds.
static void expect(bool ok, const char *description)
{
  if (ok) return;
  std::fprintf(stderr, "%s\n", description);
  std::exit(1);
}

/// Check that host numbers refer to the full index and preserve the CLAP load key.
static void testFactoryBank()
{
  Clap::PresetEntry first;
  first.name = "First";
  first.flags = CLAP_PRESET_DISCOVERY_IS_FACTORY_CONTENT;
  first.locationKind = CLAP_PRESET_DISCOVERY_LOCATION_PLUGIN;
  first.loadKey = "01";
  Clap::PresetEntry user;
  user.name = "Personal";
  auto second = first;
  second.name = "";
  second.loadKey = "02";
  expect(!factoryPreset(user, 0) && !factoryPreset(first, -1), "Invalid factory slot accepted");
  auto preset = factoryPreset(first, 1);
  expect(preset.number == 1 && [preset.name isEqualToString:@"First"], "Wrong first preset");
  auto snapshot = copyPreset(preset);
  preset.name = @"Edited";
  expect([snapshot.name isEqualToString:@"First"], "Selection is mutable through the caller");
  expect([factoryPreset(second, 3).name isEqualToString:@"02"], "Missing load-key fallback");
  expect(factoryPreset(second, 3).number == 3 && !copyPreset(nil), "Incorrect bank mapping");
}

/// Check project routing, optional preset support and propagation of preset errors.
static void testState()
{
  constexpr bool project = false;
  constexpr bool userPreset = true;
  clap_plugin_state_t state{[](const clap_plugin_t *, const clap_ostream_t *) { return true; },
                            [](const clap_plugin_t *, const clap_istream_t *) { return true; }};
  PresetState storage{nullptr, &state, nullptr};
  expect(storage.save(nullptr, userPreset) && storage.load(nullptr, userPreset),
         "Missing preset extension did not fall back to clap.state");

  // Model a plugin that can accept or reject a user preset operation.
  static bool acceptPreset = true;
  clap_plugin_state_context_t context{
      [](const clap_plugin_t *, const clap_ostream_t *, uint32_t type)
      {
        expect(type == CLAP_STATE_CONTEXT_FOR_PRESET, "Wrong save context");
        return acceptPreset;
      },
      [](const clap_plugin_t *, const clap_istream_t *, uint32_t type)
      {
        expect(type == CLAP_STATE_CONTEXT_FOR_PRESET, "Wrong load context");
        return acceptPreset;
      }};
  storage.context = &context;
  expect(storage.save(nullptr, userPreset) && storage.load(nullptr, userPreset),
         "A successful user preset operation failed");

  // A contextual failure must be returned even when ordinary state would succeed.
  acceptPreset = false;
  expect(storage.save(nullptr, project) && storage.load(nullptr, project),
         "Project operations bypassed clap.state");
  expect(!storage.save(nullptr, userPreset) && !storage.load(nullptr, userPreset),
         "A failed user preset operation was retried with ordinary state");
}

/// Exercise the iOS adapter using the build Mac's AudioToolbox types.
int main()
{
  @autoreleasepool
  {
    testFactoryBank();
    testState();
  }
}
