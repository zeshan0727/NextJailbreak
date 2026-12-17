#ifndef NEXTWATCH_POLICY_H
#define NEXTWATCH_POLICY_H
#include <stdbool.h>
#include <stdint.h>
#include <string.h>

// Monotonic and wall clocks must both agree. No device identifier is stored.
typedef struct {
    uint64_t tick, wall;
    uint32_t cameraRequest, claimed;
} NWWindow;
enum { NWArmMS = 2500, NWObserveMS = 900000 };
static inline bool NWFresh(NWWindow w, uint64_t now, uint64_t wall, uint64_t max) {
    if (!w.tick || !w.wall || now < w.tick || wall < w.wall) return false;
    uint64_t a = now - w.tick, b = wall - w.wall;
    return a <= max && b <= max && a <= b + 250 && b <= a + 250;
}

typedef struct {
    bool daemon, supportedBuild, master, experiment, nativeOwner, powered, idle;
    bool exactSingleService, optionsValid, alreadySoliciting, hasStopHook, canObserve;
} NWContext;
static inline bool NWEligible(NWContext c, NWWindow w, uint64_t now, uint64_t wall) {
    return c.daemon && c.supportedBuild && c.master && c.experiment &&
        c.nativeOwner && c.powered && c.idle && c.exactSingleService &&
        c.optionsValid && !c.alreadySoliciting && c.hasStopHook && c.canObserve &&
        w.cameraRequest == 1 && !w.claimed && NWFresh(w, now, wall, NWArmMS);
}

typedef enum { NWPass, NWFailed, NWNotReached, NWNotObserved, NWUnavailable } NWStatus;
enum {
    NWInjection, NWFeature, NWCamera, NWBluetooth, NWScan, NWCandidate, NWCallback,
    NWRequest, NWHandshake, NWCompatibility, NWRegistration, NWCompletion, NWPersistent,
    NWStageCount
};
static inline const char *NWStatusName(NWStatus s) {
    static const char *const names[]={"PASS","FAILED","NOT REACHED","NOT OBSERVED","UNAVAILABLE"};
    return names[s];
}

// All inputs are fixed event codes. Never infer identity from an advertisement,
// a temporary registry entry, a method installation or a successful self-test.
typedef struct {
    uint64_t attempt;
    bool live, unsupported, feature, featureFailed, featureMissing, camera;
    bool powered, powerFailure, scanning, scanFailed, callback, callbackMissing;
    bool request, forwarded, transaction, candidate, epSuccess, epFailure, incompatible;
    bool paired, active, setup, completed, transportAvailable, linked, disconnected;
    bool connectionGetter, experiment, unchanged, warning, stopped, solicitation;
    uint64_t connectedAt;
} NWEvidence;
static inline void NWConsume(NWEvidence *e, uint64_t id, uint64_t ms, const char *code) {
#define IS(x) (strcmp(code, #x)==0)
    if (IS(BRIDGE_LIVE)) { *e=(NWEvidence){.live=true}; return; }
    if (IS(UNSUPPORTED)) { *e=(NWEvidence){.unsupported=true}; return; }
    if (IS(FEATURE_QUERY)) e->feature=true;
    if (IS(FEATURE_FAILED)) e->featureFailed=true;
    if (IS(FEATURE_MISSING)) e->featureMissing=true;
    if (IS(CAMERA_VISIBLE)) e->camera=true;
    if (id && (IS(CAMERA_REQUEST) || IS(MANUAL_BEGIN) || IS(MANUAL_REQUEST))) {
        NWEvidence prev=*e;
        *e=(NWEvidence){.live=prev.live, .feature=prev.feature, .camera=prev.camera,
           .featureFailed=prev.featureFailed, .featureMissing=prev.featureMissing,
           .attempt=id, .request=!IS(MANUAL_BEGIN)};
        return;
    }
    if (!id || id!=e->attempt) return;
    if (IS(REQUEST_RETURNED)) e->forwarded=true;
    if (IS(EP_TRANSACTION)) e->transaction=true;
    if (IS(BT_POWERED)) e->powered=true;
    if (IS(BT_OFF_OR_DENIED)) e->powerFailure=true;
    if (IS(SCAN_ACTIVE)) e->scanning=true;
    if (IS(SCAN_REJECTED)) e->scanFailed=true;
    if (IS(SCAN_STOPPED)) e->stopped=true;
    if (IS(SOLICITATION_ADDED)) e->experiment=true;
    if (IS(NATIVE_OPTIONS)) e->unchanged=true;
    if (IS(EP_WARNING)) e->warning=true;
    if (IS(EP_RESULT)) e->callback=true;
    if (IS(EP_HOOK_MISSING)) e->callbackMissing=true;
    if (IS(SOLICITED_MATCH)) e->solicitation=true;
    if (IS(NATIVE_WATCH_MATCH)) e->candidate=true;
    if (IS(EP_OUTCOME_AVAILABLE)) e->transportAvailable=true;
    if (IS(EP_SUCCESS)) e->epSuccess=true;
    if (IS(EP_FAILURE)) e->epFailure=true;
    if (IS(COMPANION_TOO_OLD)) e->incompatible=true;
    if (IS(MATCH_PAIRED)) e->paired=true;
    if (IS(MATCH_ACTIVE)) e->active=true;
    if (IS(MATCH_SETUP_COMPLETE)) e->setup=true;
    if (IS(EP_COMPLETED)) e->completed=true;
    if (IS(CONNECTION_HOOK)) e->connectionGetter=true;
    if (IS(MATCH_ONLINE)) {
        e->connectionGetter=true;
        if (e->paired && e->active && e->setup && !e->epFailure && !e->incompatible) {
            if (!e->connectedAt) e->connectedAt=ms;
            if (ms>=e->connectedAt && ms-e->connectedAt>=60000) e->linked=true;
            e->disconnected=false;
        }
    }
    if (IS(MATCH_OFFLINE)) {
        e->disconnected=e->connectedAt!=0 || e->disconnected;
        e->connectedAt=0;
        e->linked=false;
    }
#undef IS
}
static inline void NWStages(const NWEvidence *e, NWStatus s[NWStageCount]) {
    for (unsigned i=0;i<NWStageCount;i++) s[i]=e->unsupported?NWUnavailable:NWNotReached;
    if (e->unsupported) return;
    s[NWInjection]=e->live?NWPass:NWNotObserved;
    if (!e->live) return;
    s[NWFeature]=e->featureFailed?NWFailed:e->featureMissing?NWUnavailable:e->feature?NWPass:NWNotObserved;
    s[NWCamera]=e->camera?NWPass:NWNotObserved;
    if (!e->attempt) return;
    s[NWBluetooth]=e->powered?NWPass:e->powerFailure?NWFailed:NWNotObserved;
    s[NWScan]=e->scanFailed?NWFailed:e->scanning?NWPass:NWNotObserved;
    if (e->scanning || e->callback) {
        s[NWCallback]=e->callback?NWPass:e->callbackMissing?NWUnavailable:NWNotObserved;
        s[NWCandidate]=e->candidate && e->callback?NWPass:NWNotObserved;
    }
    if (!e->request) return;
    // A returned Bridge request needs independent native activity on the daemon.
    s[NWRequest]=e->forwarded && (e->transaction || e->scanning)?NWPass:NWNotObserved;
    if (e->incompatible) s[NWCompatibility]=NWFailed;
    if (e->epFailure) s[NWCompletion]=NWFailed;
    if (!e->callback || !e->candidate) return;
    const bool accepted=e->forwarded && e->transaction && e->epSuccess && !e->epFailure && !e->incompatible;
    const bool registered=accepted && e->paired && e->active;
    const bool paired=registered && e->completed && e->setup;
    s[NWHandshake]=accepted?NWPass:e->transportAvailable?NWNotObserved:NWUnavailable;
    s[NWCompatibility]=e->incompatible?NWFailed:paired?NWPass:NWNotObserved;
    s[NWRegistration]=registered?NWPass:NWNotObserved;
    s[NWCompletion]=e->epFailure || e->incompatible?NWFailed:paired?NWPass:NWNotObserved;
    if (paired) s[NWPersistent]=e->disconnected?NWFailed:e->linked?NWPass:
                                 e->connectionGetter?NWNotObserved:NWUnavailable;
}
#endif
