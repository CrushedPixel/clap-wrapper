#include "detail/auv3/auv3_presets_ios.h"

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

/// Check that host numbers refer to the filtered bank and preserve the CLAP load key.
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
  auto bank = factoryBank({user, first, user, second});
  expect(bank.size() == 2, "User content leaked into the factory bank");
  expect(!factoryPreset(bank, -1) && !factoryPreset(bank, 2), "Invalid bank slot accepted");
  auto preset = factoryPreset(bank, 0);
  expect(preset.number == 0 && [preset.name isEqualToString:@"First"], "Wrong first preset");
  auto snapshot = copyPreset(preset);
  preset.name = @"Edited";
  expect([snapshot.name isEqualToString:@"First"], "Selection is mutable through the caller");
  expect([factoryPreset(bank, 1).name isEqualToString:@"02"], "Missing load-key fallback");
  expect(bank[1].loadKey == "02" && !copyPreset(nil), "Incorrect bank mapping");
}

/// Verify purpose forwarding and the ordinary state fallback without an AU host.
static void testState()
{
  clap_plugin_state_t state{
      [](const clap_plugin_t *, const clap_ostream_t *) { return true; },
      [](const clap_plugin_t *, const clap_istream_t *) { return true; }};
  clap_plugin_state_context_t context{
      [](const clap_plugin_t *, const clap_ostream_t *, uint32_t type)
      { return type == CLAP_STATE_CONTEXT_FOR_PRESET; },
      [](const clap_plugin_t *, const clap_istream_t *, uint32_t type)
      { return type == CLAP_STATE_CONTEXT_FOR_PROJECT; }};
  PresetState storage{nullptr, &state, nullptr};
  expect(storage.save(nullptr, CLAP_STATE_CONTEXT_FOR_PROJECT) &&
             storage.load(nullptr, CLAP_STATE_CONTEXT_FOR_PRESET),
         "Ordinary state fallback failed");
  storage.context = &context;
  expect(storage.save(nullptr, CLAP_STATE_CONTEXT_FOR_PRESET) &&
             storage.load(nullptr, CLAP_STATE_CONTEXT_FOR_PROJECT),
         "Wrong CLAP state context");
  expect(!storage.save(nullptr, CLAP_STATE_CONTEXT_FOR_PROJECT) &&
             !storage.load(nullptr, CLAP_STATE_CONTEXT_FOR_PRESET),
         "A failed operation was retried with ordinary state");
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
