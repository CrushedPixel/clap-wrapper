#import "detail/auv3/auv3_audiounit.h"
#include <clap/clap.h>
#include <clap/ext/state-context.h>
#include <initializer_list>
#include <cstdio>
#include <cstdlib>
#include <cstring>

/// Fail visibly even in a Release build.
static void expect(bool ok, const char *why)
{
  if (ok) return;
  fprintf(stderr, "FAIL %s\n", why);
  exit(1);
}

/// Single test plugin with one parameter and two factory sounds.
static const clap_plugin_descriptor_t descriptor = {
    CLAP_VERSION, "test.presets", "Presets", "Test", "", "", "", "1", ""};
/// Location of the in-plugin preset container.
static constexpr auto location = CLAP_PRESET_DISCOVERY_LOCATION_PLUGIN;
/// Discovery provider identity.
static const clap_preset_discovery_provider_descriptor_t providerDesc = {
    CLAP_VERSION, "test.bank", "Bank", "Test"};
/// The indexer is valid for the lifetime of the test provider.
static const clap_preset_discovery_indexer_t *indexer;

/// Declare one mixed-content bank so the two AU numbers have a gap.
static const clap_preset_discovery_provider_t provider = {
    &providerDesc, nullptr,
    [](const auto *) {
      clap_preset_discovery_location_t bank{CLAP_PRESET_DISCOVERY_IS_FACTORY_CONTENT, "Bank",
                                             location, nullptr};
      return indexer->declare_location(indexer, &bank);
    },
    [](const auto *) {},
    [](const auto *, uint32_t, const char *, const clap_preset_discovery_metadata_receiver_t *r) {
      const clap_universal_plugin_id_t id{"clap", descriptor.id};
      for (const auto *key : {"A", "B", "C"})
      {
        if (!r->begin_preset(r, key, key)) return false;
        r->add_plugin_id(r, &id);
        if (!strcmp(key, "B")) r->set_flags(r, CLAP_PRESET_DISCOVERY_IS_USER_CONTENT);
      }
      return true;
    },
    nullptr};

/// Provide synchronous metadata to the real asynchronous CLAP indexer.
static const clap_preset_discovery_factory_t discovery = {
    [](const auto *) { return 1u; },
    [](const auto *, uint32_t) { return &providerDesc; },
    [](const auto *, const clap_preset_discovery_indexer_t *host, const char *) {
      indexer = host;
      return &provider;
    }};

/// Host that receives synchronous CLAP loaded notifications.
static const clap_host_t *host;
/// Live value reported by get_value.
static double value;
/// Simulate refused loads after a plugin callback.
static bool rejectLoad;
/// Simulate a failed CLAP state save.
static bool rejectSave;
/// Number of restores attempted through ordinary clap.state.
static unsigned projectLoads;
/// Number of restores attempted through the user preset context.
static unsigned presetLoads;
/// Number of notifications the host observed.
static int notifications;
/// True during a reentrant loaded callback from the CLAP plugin.
static bool reporting;

/// Report a selection before changing the parameter to catch premature KVO.
static void report(const char *key)
{
  auto ext = static_cast<const clap_host_preset_load_t *>(host->get_extension(host, CLAP_EXT_PRESET_LOAD));
  reporting = true;
  ext->loaded(host, location, nullptr, key);
  reporting = false;
}

/// Report a factory slot from both kinds of state restore before updating Mix.
static bool restoreSound()
{
  report("C");
  if (rejectLoad) return false;
  value = 0.5;
  return true;
}

/// Minimal CLAP exposing real parameter, preset and state extensions.
static const clap_plugin_t *makePlugin(const clap_plugin_factory_t *, const clap_host_t *h, const char *)
{
  host = h;
  static clap_plugin_params_t params{};
  params.count = [](const auto *) { return 1u; };
  params.get_info = [](const auto *, uint32_t, clap_param_info_t *info) {
    *info = {};
    info->id = 1;
    strcpy(info->name, "Mix");
    info->max_value = 1;
    info->flags = CLAP_PARAM_IS_AUTOMATABLE;
    return true;
  };
  params.get_value = [](const auto *, clap_id, double *out) { *out = value; return true; };
  params.value_to_text = [](const auto *, clap_id, double, char *, uint32_t) { return false; };
  params.text_to_value = [](const auto *, clap_id, const char *, double *) { return false; };
  params.flush = [](const auto *, const clap_input_events_t *, const clap_output_events_t *) {};
  static const clap_plugin_preset_load_t load = {
      [](const auto *, uint32_t, const char *, const char *key) {
        report(key);
        if (rejectLoad) return false;
        value = !strcmp(key, "A") ? 0.25 : 0.75;
        return true;
      }};
  static const clap_plugin_state_t state = {
      [](const auto *, const clap_ostream_t *stream) {
        return !rejectSave && stream->write(stream, "song", 4) == 4;
      },
      [](const auto *, const clap_istream_t *) {
        ++projectLoads;
        return restoreSound();
      }};
  static const clap_plugin_state_context_t context = {
      [](const auto *, const clap_ostream_t *stream, uint32_t purpose) {
        expect(purpose == CLAP_STATE_CONTEXT_FOR_PRESET, "project saved through state-context");
        return !rejectSave && stream->write(stream, "user", 4) == 4;
      },
      [](const auto *, const clap_istream_t *, uint32_t purpose) {
        expect(purpose == CLAP_STATE_CONTEXT_FOR_PRESET, "project loaded through state-context");
        ++presetLoads;
        return restoreSound();
      }};
  static clap_plugin_t p{};
  p.desc = &descriptor;
  p.init = [](const auto *) { return true; };
  p.destroy = [](const auto *) {};
  p.on_main_thread = [](const auto *) {};
  p.get_extension = [](const auto *, const char *id) -> const void * {
    if (!strcmp(id, CLAP_EXT_PARAMS)) return &params;
    if (!strcmp(id, CLAP_EXT_PRESET_LOAD)) return &load;
    if (!strcmp(id, CLAP_EXT_STATE)) return &state;
    if (!strcmp(id, CLAP_EXT_STATE_CONTEXT)) return &context;
    return nullptr;
  };
  return &p;
}

/// Make the single plugin available to AUv3.
static const clap_plugin_factory_t factory = {
    [](const auto *) { return 1u; }, [](const auto *, uint32_t) { return &descriptor; }, makePlugin};

/// The test executable statically links both CLAP factories.
extern "C" const clap_plugin_entry_t clap_entry = {
    CLAP_VERSION, [](const char *) { return true; }, []() {},
    [](const char *id) -> const void * {
      if (!strcmp(id, CLAP_PLUGIN_FACTORY_ID)) return &factory;
      if (!strcmp(id, CLAP_PRESET_DISCOVERY_FACTORY_ID)) return &discovery;
      return nullptr;
    }};

/// Supply a user snapshot without modifying the developer's AudioToolbox library.
@interface TestUnit : ClapAUv3AudioUnit
@end

@implementation TestUnit
/// Simulate one accessible user preset and one missing preset.
- (NSDictionary *)presetStateFor:(AUAudioUnitPreset *)preset error:(NSError **)error
{
  if (preset.number == -1) return @{@"clapState": [NSData dataWithBytes:"x" length:1]};
  if (error) *error = [NSError errorWithDomain:NSCocoaErrorDomain code:NSFileNoSuchFileError userInfo:nil];
  return nil;
}

/// KVO observers must see the final CLAP value at publication time.
- (void)observeValueForKeyPath:(NSString *)path ofObject:(id)object
                       change:(NSDictionary *)change context:(void *)context
{
  expect(!reporting, "KVO during a synchronous loaded callback");
  ++notifications;
  expect([self.parameterTree parameterWithAddress:1].value == value, "KVO preceded cache refresh");
}
@end

/// Exercise the real setters, callback ordering, context and failure behavior.
int main()
{
  @autoreleasepool
  {
    AudioComponentDescription desc = {'aufx', 'Prst', 'Test', 0, 0};
    NSError *error = nil;
    auto unit = [[TestUnit alloc] initWithComponentDescription:desc options:0 error:&error
                                                    clapName:@"Presets" clapId:@"test.presets" clapIndex:0];
    expect(unit != nil, error.description.UTF8String);
    auto bank = unit.factoryPresets;
    expect(bank.count == 2 && bank[0].number == 0 && bank[1].number == 2, "wrong AU slots");
    [unit addObserver:unit forKeyPath:@"currentPreset" options:0 context:nil];
    unit.currentPreset = bank[0];
    expect(notifications == 1 && value == 0.25, "missing or duplicate factory notification");
    rejectLoad = true;
    unit.currentPreset = bank[1];
    expect(notifications == 1 && unit.currentPreset.number == 0, "failed load published a slot");
    rejectLoad = false;
    auto project = unit.fullState;
    auto bytes = [NSData dataWithBytes:"song" length:4];
    expect([bytes isEqual:project[@"clapState"]], "fullState bypassed clap.state");
    expect([bytes isEqual:unit.fullStateForDocument[@"clapState"]], "document bypassed clap.state");
    rejectLoad = true;
    unit.fullState = project;
    expect(projectLoads == 1 && notifications == 1 && unit.currentPreset.number == 0,
           "failed project restore changed the selection or retried");
    rejectLoad = false;
    unit.fullStateForDocument = project;
    expect(projectLoads == 2 && notifications == 2 && unit.currentPreset.number == 2 && value == 0.5,
           "document restore bypassed clap.state or lost the reported slot");
    rejectSave = true;
    auto fallback = unit.fullState;
    expect(fallback && !fallback[@"clapState"], "missing superclass fallback");
    rejectSave = false;
    if (@available(macOS 10.15, *))
    {
      auto preset = [AUAudioUnitPreset new];
      preset.number = -1;
      preset.name = @"User";
      unit.currentPreset = preset;
      expect(presetLoads == 1 && projectLoads == 2 && notifications == 3 && unit.currentPreset.number == -1,
             "user restore bypassed the preset context or lost its selection");
      preset.number = -2;
      unit.currentPreset = preset;
      expect(notifications == 3 && unit.currentPreset.number == -1, "failed user lookup changed selection");
    }
    [unit removeObserver:unit forKeyPath:@"currentPreset"];
    puts("PASS factory, state and user selection ordering");
  }
}
