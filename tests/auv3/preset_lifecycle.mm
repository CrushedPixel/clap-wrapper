#import "detail/auv3/auv3_audiounit.h"
#import <objc/runtime.h>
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
static const clap_preset_discovery_provider_descriptor_t providerDesc = {CLAP_VERSION, "test.bank",
                                                                         "Bank", "Test"};
/// The indexer is valid for the lifetime of the test provider.
static const clap_preset_discovery_indexer_t *indexer;

/// Declare one mixed-content bank so the two AU numbers have a gap.
static const clap_preset_discovery_provider_t provider = {
    &providerDesc,
    nullptr,
    [](const auto *)
    {
      clap_preset_discovery_location_t bank{CLAP_PRESET_DISCOVERY_IS_FACTORY_CONTENT, "Bank", location,
                                            nullptr};
      return indexer->declare_location(indexer, &bank);
    },
    [](const auto *) {},
    [](const auto *, uint32_t, const char *, const clap_preset_discovery_metadata_receiver_t *r)
    {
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
    [](const auto *) { return 1u; }, [](const auto *, uint32_t) { return &providerDesc; },
    [](const auto *, const clap_preset_discovery_indexer_t *host, const char *)
    {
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

/// Count parameter events delivered to the CLAP through either path.
static unsigned parameterWrites;
/// Count flush requests serviced while the unit is stopped.
static unsigned flushes;
/// Parameter value at the start of the most recent CLAP load.
static double valueAtLoad;

/// Apply explicitly delivered host edits so a late flush is observable.
static void consumeChanges(const clap_input_events_t *events)
{
  for (uint32_t i = 0; i < events->size(events); ++i)
  {
    auto event = events->get(events, i);
    if (event->space_id != CLAP_CORE_EVENT_SPACE_ID || event->type != CLAP_EVENT_PARAM_VALUE) continue;
    value = reinterpret_cast<const clap_event_param_value_t *>(event)->value;
    ++parameterWrites;
  }
}

/// Report a selection before changing the parameter to catch premature KVO.
static void report(const char *key)
{
  auto ext =
      static_cast<const clap_host_preset_load_t *>(host->get_extension(host, CLAP_EXT_PRESET_LOAD));
  reporting = true;
  ext->loaded(host, location, nullptr, key);
  reporting = false;
}

/// Report a factory slot from both kinds of state restore before updating Mix.
static bool restoreSound()
{
  valueAtLoad = value;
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
  params.get_info = [](const auto *, uint32_t, clap_param_info_t *info)
  {
    *info = {};
    info->id = 1;
    strcpy(info->name, "Mix");
    info->max_value = 1;
    info->flags = CLAP_PARAM_IS_AUTOMATABLE;
    return true;
  };
  params.get_value = [](const auto *, clap_id, double *out)
  {
    *out = value;
    return true;
  };
  params.value_to_text = [](const auto *, clap_id, double, char *, uint32_t) { return false; };
  params.text_to_value = [](const auto *, clap_id, const char *, double *) { return false; };
  params.flush = [](const auto *, const clap_input_events_t *events, const clap_output_events_t *)
  {
    ++flushes;
    consumeChanges(events);
  };
  static const clap_plugin_audio_ports_t ports = {
      [](const auto *, bool) { return 1u; },
      [](const auto *, uint32_t, bool, clap_audio_port_info_t *info)
      {
        *info = {};
        info->id = 0;
        info->channel_count = 2;
        info->port_type = CLAP_PORT_STEREO;
        info->flags = CLAP_AUDIO_PORT_IS_MAIN;
        info->in_place_pair = CLAP_INVALID_ID;
        strcpy(info->name, "Stereo");
        return true;
      }};
  static const clap_plugin_preset_load_t load = {
      [](const auto *, uint32_t, const char *, const char *key)
      {
        valueAtLoad = value;
        report(key);
        if (rejectLoad) return false;
        value = !strcmp(key, "A") ? 0.25 : 0.75;
        return true;
      }};
  static const clap_plugin_state_t state = {
      [](const auto *, const clap_ostream_t *stream)
      { return !rejectSave && stream->write(stream, "song", 4) == 4; },
      [](const auto *, const clap_istream_t *)
      {
        ++projectLoads;
        return restoreSound();
      }};
  static const clap_plugin_state_context_t context = {
      [](const auto *, const clap_ostream_t *stream, uint32_t purpose)
      {
        expect(purpose == CLAP_STATE_CONTEXT_FOR_PRESET, "project saved through state-context");
        return !rejectSave && stream->write(stream, "user", 4) == 4;
      },
      [](const auto *, const clap_istream_t *, uint32_t purpose)
      {
        expect(purpose == CLAP_STATE_CONTEXT_FOR_PRESET, "project loaded through state-context");
        ++presetLoads;
        return restoreSound();
      }};
  static clap_plugin_t p{};
  p.desc = &descriptor;
  p.init = [](const auto *) { return true; };
  p.destroy = [](const auto *) {};
  p.activate = [](const auto *, double, uint32_t, uint32_t) { return true; };
  p.start_processing = [](const auto *) { return true; };
  p.stop_processing = p.deactivate = p.reset = [](const auto *) {};
  p.process = [](const auto *, const clap_process_t *block) -> clap_process_status
  {
    consumeChanges(block->in_events);
    for (uint32_t c = 0; c < 2; ++c)
      memset(block->audio_outputs[0].data32[c], 0, block->frames_count * sizeof(float));
    return CLAP_PROCESS_CONTINUE;
  };
  p.on_main_thread = [](const auto *) {};
  p.get_extension = [](const auto *, const char *id) -> const void *
  {
    if (!strcmp(id, CLAP_EXT_AUDIO_PORTS)) return &ports;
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
extern "C" const clap_plugin_entry_t clap_entry = {CLAP_VERSION, [](const char *) { return true; },
                                                   []() {},
                                                   [](const char *id) -> const void *
                                                   {
                                                     if (!strcmp(id, CLAP_PLUGIN_FACTORY_ID))
                                                       return &factory;
                                                     if (!strcmp(id, CLAP_PRESET_DISCOVERY_FACTORY_ID))
                                                       return &discovery;
                                                     return nullptr;
                                                   }};

/// Optional observer action for the reentrant notification test.
static void (^observeSelection)(AUAudioUnit *);

/// Supply a user snapshot without modifying the developer's AudioToolbox library.
@interface TestUnit : ClapAUv3AudioUnit
@end

@implementation TestUnit
/// Only objects from the native library have an associated file.
- (NSArray<AUAudioUnitPreset *> *)userPresets
{
  auto user = [AUAudioUnitPreset new];
  user.name = @"User";
  user.number = -1;
  auto missing = [AUAudioUnitPreset new];
  missing.name = @"Missing";
  missing.number = -2;
  // Simulate file metadata on the objects returned by the library.
  for (auto item in @[ user, missing ])
    objc_setAssociatedObject(item, @selector(userPresets), @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
  return @[ user, missing ];
}

/// Simulate one accessible user preset and one missing preset.
- (NSDictionary *)presetStateFor:(AUAudioUnitPreset *)preset error:(NSError **)error
{
  expect(objc_getAssociatedObject(preset, @selector(userPresets)) != nil,
         "lookup without a backing file");
  if (preset.number == -1) return @{@"clapState" : [NSData dataWithBytes:"x" length:1]};
  if (error)
    *error = [NSError errorWithDomain:NSCocoaErrorDomain code:NSFileNoSuchFileError userInfo:nil];
  return nil;
}

/// KVO observers must see the final CLAP value at publication time.
- (void)observeValueForKeyPath:(NSString *)path
                      ofObject:(id)object
                        change:(NSDictionary *)change
                       context:(void *)context
{
  expect(!reporting, "KVO during a synchronous loaded callback");
  ++notifications;
  if (observeSelection) observeSelection(self);
  expect([self.parameterTree parameterWithAddress:1].value == value, "KVO preceded cache refresh");
}
@end

/// Validate the public sparse bank, including a non-factory entry between two factory slots.
static void checkSparseBank(TestUnit *unit)
{
  auto bank = unit.factoryPresets;
  unit.currentPreset = bank[1];
  expect(unit.currentPreset.number == 2 && value == 0.75, "second factory slot did not resolve");
  auto unknown = [AUAudioUnitPreset new];
  unknown.name = @"Unknown";
  const auto count = notifications;
  for (NSInteger number : {1, 999})
  {
    unknown.number = number;
    unit.currentPreset = unknown;
    expect(notifications == count && unit.currentPreset.number == 2 && value == 0.75,
           "unknown slot changed the selection");
  }
}

/// Let a second thread read during delivery, then request overlapping selections and a clear.
static void checkNotifications(TestUnit *unit)
{
  auto bank = unit.factoryPresets;
  NSMutableArray *seen = [NSMutableArray array];
  __block bool inside = false;
  observeSelection = ^(AUAudioUnit *au) {
    expect(!inside, "nested currentPreset notification");
    inside = true;
    auto done = dispatch_semaphore_create(0);
    __block AUAudioUnitPreset *read;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_DEFAULT, 0), ^{
      read = au.currentPreset;
      dispatch_semaphore_signal(done);
    });
    expect(!dispatch_semaphore_wait(done, dispatch_time(DISPATCH_TIME_NOW, 2 * NSEC_PER_SEC)),
           "currentPreset reader blocked by observer");
    [seen addObject:read ? @(read.number) : NSNull.null];
    if (seen.count == 1)
    {
      au.currentPreset = bank[1];
      au.currentPreset = bank[1];
      au.currentPreset = nil;
      au.currentPreset = nil;
    }
    inside = false;
  };
  unit.currentPreset = bank[0];
  observeSelection = nil;
  expect([seen isEqual:@[ @0, @2, NSNull.null ]] && !unit.currentPreset, "incorrect publication order");
}

/// Substitute only the system store for this isolated executable. AudioToolbox
/// can read fullState and select the saved object from inside saveUserPreset.
static void checkNativeSave(TestUnit *unit) API_AVAILABLE(macos(10.15))
{
  auto item = [AUAudioUnitPreset new];
  item.number = -1;
  item.name = @"User";
  unit.currentPreset = unit.factoryPresets[0];
  const auto loads = presetLoads;
  auto method = class_getInstanceMethod(AUAudioUnit.class, @selector(saveUserPreset:error:));
  __block BOOL acceptSave = NO;
  IMP store = imp_implementationWithBlock(^BOOL(AUAudioUnit *au, AUAudioUnitPreset *saved, NSError **) {
    NSData *sound = au.fullState[@"clapState"];
    expect([sound isEqual:[NSData dataWithBytes:"user" length:4]],
           "native save bypassed preset context");
    au.currentPreset = saved;
    return acceptSave;
  });
  IMP original = method_setImplementation(method, store);
  NSError *error = nil;
  expect(![unit saveUserPreset:item error:&error] && unit.currentPreset.number == 0 &&
             presetLoads == loads && value == 0.25,
         "failed save changed the live selection");
  acceptSave = YES;
  const BOOL success = [unit saveUserPreset:item error:&error];
  method_setImplementation(method, original);
  imp_removeBlock(store);
  expect(success && !error && presetLoads == loads && value == 0.25, "save reloaded the live sound");
  expect([unit.currentPreset.name isEqualToString:item.name], "successful store selection lost");
  expect([unit.fullState[@"clapState"] isEqual:[NSData dataWithBytes:"song" length:4]],
         "preset context escaped the save");
  unit.currentPreset = item;
  unit.currentPreset = item;
  expect(presetLoads == loads + 2 && value == 0.5, "explicit user reselection ignored");
}

/// Verify the base AU parameter snapshot is applied before CLAP state and never echoed into it.
static void checkSuperclassRestore(TestUnit *unit)
{
  auto mix = [unit.parameterTree parameterWithAddress:1];
  mix.value = 0.125;
  auto state = unit.fullState;
  NSMutableDictionary *parameters = [state mutableCopy];
  [parameters removeObjectForKey:@"clapState"];
  mix.value = 0.75;
  unit.fullState = parameters;
  expect(value == 0.125, "base parameter-only snapshot not restored");
  mix.value = 0.75;
  const auto writes = parameterWrites;
  auto original = unit.parameterTree.implementorValueObserver;
  __block unsigned baseWrites = 0;
  unit.parameterTree.implementorValueObserver = ^(AUParameter *param, AUValue v) {
    if (v == 0.125) ++baseWrites;
    original(param, v);
  };
  unit.fullState = state;
  unit.parameterTree.implementorValueObserver = original;
  expect(baseWrites && valueAtLoad == 0.75 && value == 0.5, "missing base restore or wrong order");
  expect(parameterWrites == writes, "base parameter writes leaked to CLAP");
}

/// Use a real render and the idle flush handshake to cover both pending-edit paths.
static void checkQueuedEdits(TestUnit *unit)
{
  auto mix = [unit.parameterTree parameterWithAddress:1];
  auto project = unit.fullState;
  NSError *error = nil;
  unit.maximumFramesToRender = 64;
  expect([unit allocateRenderResourcesAndReturnError:&error], "render allocation failed");
  auto params = static_cast<const clap_host_params_t *>(host->get_extension(host, CLAP_EXT_PARAMS));
  auto start = flushes;
  params->request_flush(host);
  NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:3];
  while (flushes == start && deadline.timeIntervalSinceNow > 0)
    [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
  expect(flushes > start, "idle flush timed out");
  mix.value = 0.375;
  unit.currentPreset = unit.factoryPresets[0];
  expect(valueAtLoad == 0.375 && value == 0.25, "stopped edit must precede factory load");
  mix.value = 0.625;
  unit.fullState = project;
  expect(valueAtLoad == 0.625 && value == 0.5, "stopped edit must precede project load");

  auto buffer = [[AVAudioPCMBuffer alloc] initWithPCMFormat:unit.outputBusses[0].format
                                              frameCapacity:64];
  buffer.frameLength = 64;
  auto render = unit.renderBlock;
  AudioTimeStamp time{};
  time.mFlags = kAudioTimeStampSampleTimeValid;
  auto renderBlock = [&]
  {
    AudioUnitRenderActionFlags flags = 0;
    expect(render(&flags, &time, 64, 0, buffer.mutableAudioBufferList, nil) == noErr, "render failed");
    time.mSampleTime += 64;
  };
  renderBlock();
  const auto writes = parameterWrites;
  mix.value = 0.125;
  unit.currentPreset = unit.factoryPresets[1];
  renderBlock();
  expect(parameterWrites == writes && value == 0.75, "active edit survived factory recall");
  mix.value = 0.125;
  unit.fullState = project;
  renderBlock();
  expect(parameterWrites == writes && value == 0.5, "active edit survived project recall");
  [unit deallocateRenderResources];
}

/// Exercise the real setters, callback ordering, context and failure behavior.
int main()
{
  @autoreleasepool
  {
    AudioComponentDescription desc = {'aufx', 'Prst', 'Test', 0, 0};
    NSError *error = nil;
    auto unit = [[TestUnit alloc] initWithComponentDescription:desc
                                                       options:0
                                                         error:&error
                                                      clapName:@"Presets"
                                                        clapId:@"test.presets"
                                                     clapIndex:0];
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
      expect(
          presetLoads == 1 && projectLoads == 2 && notifications == 3 && unit.currentPreset.number == -1,
          "user restore bypassed the preset context or lost its selection");
      // Host settings can share a number or a name with a stored sound.
      preset.name = @"Host setting";
      unit.currentPreset = preset;
      preset.name = @"User";
      preset.number = -2;
      unit.currentPreset = preset;
      preset.name = @"Missing";
      unit.currentPreset = preset;
      expect(notifications == 3 && unit.currentPreset.number == -1 && value == 0.5 && presetLoads == 1,
             "failed user lookup changed selection or sound");
    }
    checkSparseBank(unit);
    checkNotifications(unit);
    if (@available(macOS 10.15, *)) checkNativeSave(unit);
    checkSuperclassRestore(unit);
    checkQueuedEdits(unit);
    [unit removeObserver:unit forKeyPath:@"currentPreset"];
    puts("PASS factory, state and user selection ordering");
  }
}
